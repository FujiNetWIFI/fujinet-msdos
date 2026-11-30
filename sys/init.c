#include "commands.h"
#include "fujinet.h"
#include "fujicom.h"
#include "portio.h"
#include "id8250.h"
#include "print.h"
#include "dispatch.h"
#include <fuji_f5.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>
#include <dos.h>

#ifndef VERSION
#define VERSION "0.8"
#endif

#include <stdio.h>

#if defined(__WATCOMC__)

#define CC_VERSION_MINOR	(__WATCOMC__ % 100)
#if __WATCOMC__ > 1100
#define CC_VERSION_MAJOR	(__WATCOMC__ / 100 - 11)
#define CC_VERSION_NAME		"Open Watcom"
#else /* __WATCOMC__ > 1100 */
#define CC_VERSION_MAJOR	(__WATCOMC__ / 100)
#define CC_VERSION_NAME		"Watcom"
#endif /* __WATCOMC__ > 1100 */

#elif defined(__TURBOC__)

#define CC_VERSION_MAJOR	(__TURBOC__ / 0x100)
#define CC_VERSION_MINOR	(__TURBOC__ % 0x100)
#define CC_VERSION_NAME		"Turbo C"

#endif /* __WATCOMC__ */

// FIXME - use SIMPLE with year + century, not APETIME
struct _tm {
  char tm_mday;
  char tm_month;
  char tm_year;
  char tm_hour;
  char tm_min;
  char tm_sec;
};

union REGS regs;
extern void *config_env, *driver_end;

extern void setf5(void);
static uint8_t fuji_rom_mode;

#pragma data_seg("_CODE")

uint8_t get_fujinet_version();
uint8_t get_set_time(uint8_t set_flag);
void check_uart();
uint16_t parse_config(const uint8_t far *config_sys);
int find_drive_letter(SYSREQ far *req, uint8_t dos_major);
static void tell_rom_letters(int first_unit, int num_units);

/* The ISA card's option ROM does this driver's work. It points INT F5h at
   a block that starts with a device header named "FUJIROM". */
static int isa_rom_present(void)
{
  const char *name = "FUJIROM";
  uint16_t segment = *(uint16_t far *) MK_FP(0, 0xF5 * 4 + 2);
  const char far *header = MK_FP(segment, 0x0B);
  int idx;

  if (!segment)
    return 0;
  for (idx = 0; idx < 7; idx++)
    if (header[idx] != name[idx])
      return 0;
  return 1;
}

uint16_t Init_cmd(SYSREQ far *req)
{
  uint8_t err;
  uint8_t dos_major;
  uint16_t unused;


  regs.h.ah = 0x30;
  intdos(&regs, &regs);
  dos_major = regs.h.al;
  consolef("\nFujiNet driver " VERSION
	   " " CC_VERSION_NAME " %i.%i"
	   " on MS-DOS %i.%i\n",
	   CC_VERSION_MAJOR, CC_VERSION_MINOR,
	   regs.h.al, regs.h.ah);

  /* The card's ROM carries the calls over INT F5h instead of a serial port,
     and keeps INT F5h for itself. */
  fuji_rom_mode = isa_rom_present();
  fujicom_use_rom(fuji_rom_mode);
  if (fuji_rom_mode)
    consolef("Using the FujiNet ISA card's ROM.\n");

  unused = parse_config(req->init.bpb_ptr);
  environ = (char **) &config_env;

  req->init.end_ptr = MK_FP(getCS(), (uint8_t *) &driver_end - unused);

  if (!fuji_rom_mode) {
    fujicom_init();
    check_uart();
  }

  err = get_fujinet_version();
  if (!err)
    err = get_set_time(!getenv("NOTIME"));

  // If get_ returned error, FujiNet is probably not connected
  if (err) {
    req->init.num_units = 0;
    req->init.end_ptr = 0;
    fujicom_done();
    return ERROR_BIT;
  }

  /* Construct BPB table and pointers */
  {
    int idx;


    req->init.num_units = FN_MAX_DEV;

    for (idx = 0; idx < req->init.num_units; idx++) {
      /* 5.25" 360k BPB */
      fn_bpb_table[idx].bps = 512;
      fn_bpb_table[idx].spau = 2;
      fn_bpb_table[idx].rs = 1;
      fn_bpb_table[idx].num_FATs = 2;
      fn_bpb_table[idx].root_entries = 0x0070;
      fn_bpb_table[idx].num_sectors = 0x02d0;
      fn_bpb_table[idx].media_descriptor = 0xfd;
      fn_bpb_table[idx].spfat = 2;
      fn_bpb_table[idx].spt = 9;
      fn_bpb_table[idx].heads = 2;
      fn_bpb_table[idx].hidden = 0;
      fn_bpb_table[idx].num_sectors_32 = 0;

      fn_bpb_pointers[idx] = &fn_bpb_table[idx];
    }

    fn_bpb_pointers[idx] = NULL;
    req->bpb.table = MK_FP(getCS(), fn_bpb_pointers);
  }

  {
    int first_unit = find_drive_letter(req, dos_major);

    if (fuji_rom_mode)
      tell_rom_letters(first_unit, req->init.num_units);
  }

  if (!fuji_rom_mode) {
    setf5();
    consolef("INT F5 Functions installed.\n");
  }

  return OP_COMPLETE;
}

/* Returns non-zero on error */
uint8_t get_fujinet_version()
{
  char reply = 0;
  AdapterConfig config;
  unsigned int idx;


  if (!fuji_bus_call(FUJI_DEVICEID_FUJINET, FUJICMD_GET_ADAPTERCONFIG, FUJI_FIELD_NONE,
                     0, 0, 0, 0,
                     NULL, 0, &config, sizeof(config))) {
    consolef("Unable to get FujiNet version %i.\nAborted.\n", reply);
    return 1;
  }

  consolef("FujiNet firmware version ");
  for (idx = 0; idx < sizeof(config.fn_version) && config.fn_version[idx]; idx++)
    printChar(config.fn_version[idx]);
  consolef("\n");

  return 0;
}

/* Returns non-zero on error */
uint8_t get_set_time(uint8_t set_flag)
{
  char reply = 0;
  struct _tm cur_time;
  uint16_t year_wcen;


  if (!fuji_bus_call(FUJI_DEVICEID_CLOCK, FUJICMD_APETIME_GETTZTIME, FUJI_FIELD_NONE,
                     0, 0, 0, 0,
                     NULL, 0, &cur_time, sizeof(cur_time))) {
    consolef("Could not read time from FujiNet %i.\nAborted.\n", reply);
    return 1;
  }

  year_wcen = cur_time.tm_year + 2000;
  consolef("Current FujiNet date & time: %02i/%02i/%04i %02i:%02i:%02i\n",
	   cur_time.tm_month, cur_time.tm_mday, year_wcen,
	   cur_time.tm_hour, cur_time.tm_min, cur_time.tm_sec);

  if (set_flag) {
    regs.h.ah = 0x2B;
    regs.x.cx = year_wcen;
    regs.h.dh = cur_time.tm_month;
    regs.h.dl = cur_time.tm_mday;

    intdos(&regs, &regs);

    regs.h.ah = 0x2D;
    regs.h.ch = cur_time.tm_hour;
    regs.h.cl = cur_time.tm_min;
    regs.h.dh = cur_time.tm_sec;
    regs.h.dl = 0;

    intdos(&regs, &regs);

    consolef("MS-DOS Time now set from FujiNet\n");
  }

  return 0;
}

void check_uart()
{
  int uart;


  uart = port_identify_uart();
  switch (uart) {
  case UART_16550A:
    consolef("Serial port is 16550A w/FIFO\n");
    break;

  case UART_16550:
    consolef("Serial port is 16550\n");
    break;

  case UART_16450:
    consolef("Serial port is 16450\n");
    break;

  case UART_8250:
    consolef("Serial port is 8250\n");
    break;

  default:
    consolef("Unknown serial port\n");
    break;
  }

  return;
}

/* Parse CONFIG.SYS command line, returns number of bytes remaining in config_env */
#define IS_CONFIG_EOL(c) (c == '\r' || c == '\n')
uint16_t parse_config(const uint8_t far *config_sys)
{
  int idx, count;
  const uint8_t far *cfg, far *bcfg;
  char **cfg_env = (char **) &config_env;
  char *buf, *buf_max;
  uint8_t eq_flag;


#ifdef CONFIG_SYS_DEBUG
  consolef("CONFIG.SYS: ");
  for (cfg = config_sys; cfg && !IS_CONFIG_EOL(*cfg); cfg++)
    printChar(*cfg);
  consolef("\n");
  dumpHex(config_sys, 64);
#endif /* CONFIG_SYS_DEBUG */
  *cfg_env = NULL;
  buf = (char *) &cfg_env[1];
  buf_max = (char *) cfg_env + ((uint16_t) &driver_end - (uint16_t) &config_env);

  // Driver filename is everything before the first space
  for (cfg = config_sys; cfg && *cfg > ' ' && !IS_CONFIG_EOL(*cfg); cfg++)
    ;

  if (*cfg && *cfg != ' ')
    goto done;

  cfg++;
  // Skip any extra spaces
  while (*cfg == ' ')
    cfg++;
  if (IS_CONFIG_EOL(*cfg))
    goto done;

  bcfg = cfg;

  // Count how many options we have
  count = 0;
  while (1) {
    // Find end of this config option
    for (; cfg && *cfg != ' ' && !IS_CONFIG_EOL(*cfg); cfg++)
      ;
    count++;
    if (*cfg != ' ')
      break;

    // Skip any trailing spaces
    while (*cfg == ' ')
      cfg++;
  }

  // Start strings after pointer table + NULL
  buf = ((char *) cfg_env) + sizeof(char *) * (count + 1);

  // Convert options to null terminated environment variables
  for (idx = 0, cfg = bcfg; idx < count && buf < buf_max; idx++) {
    cfg_env[idx] = buf;

    // Find end of this config option
    for (eq_flag = 0; cfg && *cfg != ' ' && !IS_CONFIG_EOL(*cfg); cfg++) {
      if (*cfg == '=')
	eq_flag = 1;
      *buf = *cfg;
      buf++;
      if (buf == buf_max)
	break;
    }
    if (buf == buf_max)
      break;

    if (!eq_flag) {
      *buf = '=';
      buf++;
      if (buf == buf_max)
	break;
    }
    *buf = 0;
    buf++;

    // Skip any trailing spaces
    while (*cfg == ' ')
      cfg++;
  }

  cfg_env[idx] = 0;

 done:
  return buf - (char *) &config_env;
}

int find_drive_letter(SYSREQ far *req, uint8_t dos_major)
{
  uint8_t num_units = req->init.num_units;
  uint8_t first_unit;

  if (dos_major >= 3)
    // DOS 3.0+ passes the first assigned drive number in the init packet
    first_unit = req->init.drive_num;
  else {
    // DOS 2.x init packet has no drive number. The List of Lists
    // (undocumented, INT 21h/52h) holds the number of logical drives
    // installed so far at offset 10h in the 2.x layout, and DEVICE=
    // drivers are assigned letters starting right after those.
    uint8_t far *lol;

    _asm {
      mov ah, 52h
	int 21h
	mov word ptr lol, bx
	mov word ptr lol+2, es
	}

    first_unit = lol[0x10];
  }

  if (first_unit + num_units > 26)
    // Whatever we read wasn't a drive number; don't print garbage letters
    consolef("FujiNet attached (%i drives)\n", num_units);
  else
    consolef("FujiNet attached to drives %c:-%c:\n",
	     'A' + first_unit, 'A' + first_unit + num_units - 1);

  return first_unit;
}

/* Tell the ROM which letter each slot got, so CONFIG and FMOUNT can show it.
   An older ROM answers 'E' and nobody is the wiser. */
static void tell_rom_letters(int first_unit, int num_units)
{
  int unit;


  if (first_unit + num_units > 26)
    return;
  for (unit = 0; unit < num_units; unit++)
    rom_f5(0, 0xFF | ((uint16_t) 'l' << 8),
           unit | ((uint16_t) ('A' + first_unit + unit) << 8), 0, NULL, 0);
}
