/**
 * #FUJINET Low Level Routines
 */

#undef DEBUG
#define INIT_INFO

#include "fujicom.h"
#include "portio.h"
#include <dos.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>

#if defined(DEBUG) || defined(INIT_INFO)
#include "../sys/print.h" // debug
#endif

#include <env.h>

#define TIMEOUT         100
#define TIMEOUT_SLOW	15 * 1000
/* A reply's bytes come back to back: one more than TIMEOUT_GAP after the
 * last is lost (the PCjr's keyboard NMI stops the poll ~9 ms a key, and
 * the 8250 holds one byte). Two BIOS ticks, with the tick's 55 ms grain. */
#define TIMEOUT_GAP	110
/* FUJICMD_COPY_FILE runs entirely on the FujiNet side (source read + dest
 * write against TNFS/SD) and sends nothing on the wire until it is done, so
 * it needs a much longer receive timeout than every other command. Keep
 * this in sync with FUJICMD_COPY_FILE in fujinet-commands.h. */
#define FUJICMD_COPY_FILE 0xD8
#define TIMEOUT_COPY	120 * 1000
#define MAX_RETRIES	2	/* resends asked for a reply that came garbled */
#define FUJICMD_RESEND	0x05	/* send your last reply again (fujinet-pc-rs232) */
#ifndef SERIAL_BPS
#define SERIAL_BPS      115200
#endif /* SERIAL_BPS */

union REGS f5regs;
struct SREGS f5status;

enum {
  SLIP_END     = 0xC0,
  SLIP_ESCAPE  = 0xDB,
  SLIP_ESC_END = 0xDC,
  SLIP_ESC_ESC = 0xDD,
};

enum {
  PACKET_ACK = 6, // ASCII ACK
  PACKET_NAK = 21, // ASCII NAK
};

typedef struct {
  uint8_t device;   /* Destination Device */
  uint8_t command;  /* Command */
  uint16_t length;  /* Total length of packet including header */
  uint8_t checksum; /* Checksum of entire packet */
  uint8_t fields;   /* Describes the fields that follow */
} fujibus_header;

typedef struct {
  fujibus_header header;
  uint8_t far *data;
} fujibus_packet;

#define MAX_PACKET (sizeof(fujibus_header) + 4) // header + aux
static uint8_t fb_buffer[MAX_PACKET];
static fujibus_packet *fb_packet = (fujibus_packet *) fb_buffer;

// Not worth making these into functions, I'm sure they'd eat more bytes
const uint8_t fuji_field_numbytes_table[] = {0, 1, 2, 3, 4, 2, 4, 4};
#define fuji_field_numbytes(descr) fuji_field_numbytes_table[descr]

uint16_t fuji_bus_call_rlen;

/* Set at init when the ISA card's option ROM is present: its INT F5h carries
   the calls, no serial port is touched. */
static uint8_t fuji_rom_mode;

void fujicom_use_rom(uint8_t on)
{
  fuji_rom_mode = on;
}

static bool rom_bus_call(uint8_t device, uint8_t fuji_cmd, uint8_t fields,
                         uint8_t aux1, uint8_t aux2, uint8_t aux3, uint8_t aux4,
                         const void far *data, size_t data_length,
                         void far *reply, size_t reply_length)
{
  void far *buf = NULL;
  uint8_t dir = 0;
  uint16_t len = 0;


  /* One direction per call: no command here sends data and takes a reply */
  if (data) {
    dir = 0x80;
    buf = (void far *) data;
    len = data_length;
  }
  else if (reply) {
    dir = 0x40;
    buf = reply;
    len = reply_length;
  }

  fuji_bus_call_rlen = reply_length;
  return rom_f5(dir | ((uint16_t) fields << 8), device | ((uint16_t) fuji_cmd << 8),
                aux1 | ((uint16_t) aux2 << 8), aux3 | ((uint16_t) aux4 << 8),
                buf, len) == 'C';
}

void fujicom_init(void)
{
  unsigned divisor;
  const char *fuji_port, *comma;
  unsigned port_len;
  unsigned long bps = SERIAL_BPS;
  int comp = 1;
  unsigned base = COM1_UART, irq = COM1_INTERRUPT;


  if (getenv("FUJI_BPS"))
    bps = strtoul(getenv("FUJI_BPS"), NULL, 10);

  fuji_port = getenv("FUJI_PORT");
  if (fuji_port) {
    comma = strchr(fuji_port, ',');
    if (comma)
      port_len = comma - fuji_port;
    else
      port_len = strlen(fuji_port);

    if (!strncasecmp(fuji_port, "0x", 2))
      base = strtoul(fuji_port + 2, NULL, 16);
    else if (tolower(fuji_port[port_len - 1]) == 'h')
      base = strtoul(fuji_port, NULL, 16);
    else {
      comp = atoi(fuji_port);
      switch (comp) {
      case 2:
        base = COM2_UART;
        irq = COM2_INTERRUPT;
        break;
      case 3:
        base = COM3_UART;
        irq = COM3_INTERRUPT;
        break;
      case 4:
        base = COM4_UART;
        irq = COM4_INTERRUPT;
        break;
      }
    }

    if (comma)
      irq = atoi(comma + 1);
  }

  divisor = 115200UL / bps;
  port_init(base, divisor);
#if defined(DEBUG) || defined(INIT_INFO)
  consolef("Port: %xh  BPS: %ld/%d\n", port_uart_base, (int32_t) bps, divisor);
#endif

  return;
}

uint16_t fuji_calc_checksum(const void far *ptr, uint16_t len, uint16_t seed)
{
  uint16_t idx, chk;
  uint8_t far *buf = (uint8_t far *) ptr;


  for (idx = 0, chk = seed; idx < len; idx++)
    chk = ((chk + buf[idx]) >> 8) + ((chk + buf[idx]) & 0xFF);
  return chk;
}

void packet_fail(fujibus_packet *packet, uint16_t rlen, const char *message, ...)
{
  va_list args;
  uint16_t hlen = sizeof(packet->header);


#ifdef MEGA_DEBUG
  dumpHex(packet, hlen, 0);
  if (rlen > hlen)
    dumpHex(packet->data, rlen - hlen, hlen);
#endif // MEGA_DEBUG
  va_start(args, message);
  vconsolef(message, args);
  va_end(args);
  return;
}

void discard_input(void)
{
  int rcv;


  do {
    rcv = port_getc_timeout(TIMEOUT);
  } while (rcv >= 0);
  return;
}

/* The reply in fb_packet (rlen bytes of it): 1 an ACK, 0 a NAK (the
 * command failed: no point asking for it again), -1 not a whole reply. */
static int reply_check(uint8_t device, uint16_t rlen)
{
  uint16_t ck1, ck2;

  if (rlen < sizeof(fujibus_header) || rlen != fb_packet->header.length) {
#ifdef DEBUG
    packet_fail(fb_packet, rlen,
                "SHORT PACKET R:%d E:%d\n", rlen, fb_packet->header.length);
#endif
    return -1;
  }

  // FIXME - validate that fb_packet->fields is zero?

  // Need to zero out checksum in order to calculate
  ck1 = fb_packet->header.checksum;
  fb_packet->header.checksum = 0;

  // Data is spread across two buffers: ours and reply
  ck2 = fuji_calc_checksum(fb_packet, sizeof(fb_packet->header), 0);
  if (fb_packet->data)
    ck2 = fuji_calc_checksum(fb_packet->data, rlen - sizeof(fujibus_header), ck2);
  ck2 = (uint8_t) ck2;

  if (ck1 != ck2) {
#ifdef DEBUG
    packet_fail(fb_packet, rlen, "CHECKSUM MISMATCH C:%02x E:%02x\n", ck2, ck1);
#endif
    return -1;
  }

  if (fb_packet->header.device != device) {
#ifdef DEBUG
    packet_fail(fb_packet, rlen,
                "WRONG DEVICE %02x != %02x\n", fb_packet->header.device, device);
#endif
    return -1;
  }

  if (fb_packet->header.command != PACKET_ACK) {
#ifdef DEBUG
    packet_fail(fb_packet, rlen, "NOT ACK 0x%02x\n", fb_packet->header.command);
#endif
    return 0;
  }
  return 1;
}

bool fuji_bus_call(uint8_t device, uint8_t fuji_cmd, uint8_t fields,
		   uint8_t aux1, uint8_t aux2, uint8_t aux3, uint8_t aux4,
		   const void far *data, size_t data_length,
		   void far *reply, size_t reply_length)
{
  int code;
  uint8_t tries;
  uint16_t ck1;
  uint16_t rlen;
  uint16_t idx, numbytes;
  uint8_t *ptr = &fb_buffer[sizeof(fujibus_header)];

  if (fuji_rom_mode)
    return rom_bus_call(device, fuji_cmd, fields, aux1, aux2, aux3, aux4,
                        data, data_length, reply, reply_length);


  fb_packet->header.device = device;
  fb_packet->header.command = fuji_cmd;
  fb_packet->header.length = sizeof(fujibus_header);
  fb_packet->header.checksum = 0;
  fb_packet->header.fields = fields;
  fb_packet->data = ptr;

  idx = 0;
  numbytes = fuji_field_numbytes(fields);
  if (numbytes) {
    ptr[idx++] = aux1;
    numbytes--;
  }
  if (numbytes) {
    ptr[idx++] = aux2;
    numbytes--;
  }
  if (numbytes) {
    ptr[idx++] = aux3;
    numbytes--;
  }
  if (numbytes) {
    ptr[idx++] = aux4;
    numbytes--;
  }

  fb_packet->header.length += idx + data_length;

  // Data is spread across two buffers: ours and data
  ck1 = fuji_calc_checksum(fb_packet, sizeof(fb_packet->header) + idx, 0);
  if (data)
    ck1 = fuji_calc_checksum(data, data_length, ck1);
  fb_packet->header.checksum = ck1;

  port_putc(SLIP_END);
  port_putbuf_slip(fb_buffer, idx + sizeof(fb_packet->header));
  if (data)
    port_putbuf_slip(data, data_length);
  port_putc(SLIP_END);

  fb_packet->data = reply;
  for (tries = 0; ; tries++) {
    rlen = port_getbuf_slip_dual(fb_packet, sizeof(fb_packet->header),
                                 fb_packet->data, reply_length,
                                 fuji_cmd == FUJICMD_COPY_FILE ? TIMEOUT_COPY : TIMEOUT_SLOW,
                                 TIMEOUT_GAP);
    code = reply_check(device, rlen);
    if (code > 0)
      break;
    /* Drop whatever is left of a bad reply before asking again */
    discard_input();
    if (!code || tries == MAX_RETRIES)
      return false;
    /* The reply came short or garbled: bytes lost on the line (a host
     * polling a FIFO-less UART while an interrupt it can't mask runs). The
     * FujiNet keeps the last reply it sent: ask for that again, rather
     * than run the command again (a network read has taken its bytes). */
    fb_packet->header.device = device;
    fb_packet->header.command = FUJICMD_RESEND;
    fb_packet->header.length = sizeof(fujibus_header);
    fb_packet->header.checksum = 0;
    fb_packet->header.fields = 0;
    fb_packet->header.checksum = fuji_calc_checksum(fb_packet, sizeof(fujibus_header), 0);
    port_putc(SLIP_END);
    port_putbuf_slip(fb_buffer, sizeof(fujibus_header));
    port_putc(SLIP_END);
  }

  fuji_bus_call_rlen = rlen - sizeof(fujibus_header);
  return true;
}

void fujicom_done(void)
{
  return;
}

#ifdef FUJIF5_AS_FUNCTION
int fujiF5(uint8_t direction, uint8_t device, uint8_t command, uint8_t descr,
	   uint16_t aux12, uint16_t aux34, void far *buffer, uint16_t length)
{
  int result;
  f5regs.x.dl = direction;
  f5regs.x.dh = descr;
  f5regs.h.al = device;
  f5regs.h.ah = command;
  f5regs.x.cx = aux12;
  f5regs.x.si = aux34;

  f5status.es  = FP_SEG(buffer);
  f5regs.x.bx = FP_OFF(buffer);
  f5regs.x.di = length;

  int86x(FUJINET_INT, &f5regs, &f5regs, &f5status);
  return f5regs.x.ax;
}
#endif
