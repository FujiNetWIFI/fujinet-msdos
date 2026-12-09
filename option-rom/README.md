# option-rom

BIOS option ROM for the FujiNet ISA card (PC 8-bit ISA, and the PCjr side bus through an
adapter). It does FUJINET.SYS's and FUJIPRN.SYS's work itself, INT F5h, INT 13h and INT 17h,
so no DOS driver is needed, and it offers CONFIG before the machine boots. A hard-disk AT has
no BIOS unit left for a FujiNet slot; there, `DEVICE=FUJINET.SYS` still loads: it sees the ROM and
carries its calls over INT F5h, so every slot gets a letter after the hard disk.

## How it fits

The card's RP2350 serves this ROM in a memory window and two I/O ports. Bytes written to the
data port go to the FujiNet ESP32 as they are: the ROM speaks the same FujiBus SLIP frames
FUJINET.SYS sends over a serial port. The card firmware is the `isa_proto_260402` board in
fujinet-bus-controller-firmware, which carries a built copy of this ROM.

## Build

`make` (NASM; 8086 instructions only). The 8 KB image works at any segment: the card patches
it at power-on (see below).

## Card registers

| Port | Read | Write |
|---|---|---|
| base+0 | GETC: next byte from FujiNet | PUTC: next byte to FujiNet |
| base+1 | STATUS | CONTROL |

STATUS: 80h AVAIL (GETC has a byte), 08h PCJR, 04h BOOT (boot FujiNet slot 1 at the next
INT 19h), 02h LINK (the ESP32 is attached), 01h TXRDY (PUTC has room). CONTROL: 10h set BOOT,
20h clear BOOT, 40h drop unread GETC bytes. RESET DRV clears BOOT; Ctrl-Alt-Del does not.

## Jumpers (J3, to ground)

| Fitted | I/O base | ROM segment |
|---|---|---|
| none | 2C0h | CC00h |
| IO0 / ROM0 | 2A0h | C800h |
| IO1 / ROM1 | 280h | D000h |
| both | 300h | D800h |

FD4 allows four BIOS floppy units with a hard disk present.

## Patch table

At offset 10h: `"FNISA"`, the I/O base (word), flags (01h PCjr, 02h FD4) and the card
version. The card fills them in and fixes the last byte so the image sums to 0; on a PCjr at
D000h and up it writes the cartridge CRC there instead. Byte 6 is 0: PC-DOS 2.1 on the PCjr
reads cartridge command names from there.

## RAM

The ROM takes 2 KB from the top of conventional memory. It holds the vector trampolines and
the stack the ROM runs on: the XT's POST stack overlaps vectors C0h-FFh, so INT F5h is set
only at the end of INT 19h.

A PCjr's top 32 KB of its first 128 KB is the 16-colour screen, so there the ROM takes:

- with expansion RAM above 128 KB, the top of it (40:15 drops by 2; 40:13 stays). A memory
  manager such as jrConfig gives DOS the RAM 40:15 counts, so the block stays clear of DOS,
  the moved screen and jrConfig's RAM disk. jrConfig's /L clears the RAM above 40:15 and
  wipes the block; a PCjr with 640 KB has nothing there for it to find.
- otherwise 2 KB below the screen: 40:13 is 94 on a 128 KB PCjr.

## INT F5h

The FUJINET.SYS call: AL, AH device and command; DL 00h no payload, 40h read, 80h write; DH
field descriptor; CL, CH aux1, aux2; SI aux3, aux4; ES:BX, DI buffer and length. AX returns
'C' or 'E'; every other register is kept, DX included, as FUJINET.SYS does.

INT F5h's segment starts with a DOS device header named `"FUJIROM"` (FujiBlast, FujiBarrage
and M.U.L.E. check for a header there). A program finds the ROM by reading those bytes at
offset 0Bh, never by calling INT F5h: over serial, FUJINET.SYS would time out on the call.

Device FFh is answered by the ROM itself:

| AH | Call | Reply at ES:BX |
|---|---|---|
| 'i' | card info | I/O base, ROM segment (words), flags, version, floppy units, boot mode |
| 'd' | drive for slot CL (0-7) | BIOS unit (FFh: none), DOS letter (0: none) |
| 'b' | set BOOT and warm-reboot | (does not return) |
| 'l' | a driver gives slot CL the DOS letter CH (0: none) | (no reply) |

'd' answers with the ROM's own letter for a slot, else the one a driver gave it with 'l'.

## INT 13h

FujiNet slots 1.. become BIOS floppy units after the physical ones, at most four units in
all, two with a hard disk unless FD4 is fitted (DOS 2.x letters floppy units 2-3 ahead of
the hard disk). Booting CONFIG or slot 1 makes the FujiNet disk unit 0.

## INT 17h

One printer after the physical LPT ports. Output goes to FujiNet's printer a line at a time,
or after two idle seconds (from the timer interrupt, never during another call).

## CONFIG

At "Press SPACE for CONFIG" the ROM selects the CONFIG disk, loads CONFIG.EXE from it and runs
it with no DOS, answering the INT 21h calls it makes; the first call it doesn't know is kept
for debugging. CONFIG's exit boots FujiNet slot 1, or the local disks if that isn't bootable. The ROM starts
slot 1's boot sector itself (jump to 0000:7C00 with DL = 0), whatever the BIOS's boot order;
the local disks go through the BIOS's own INT 19h.

INT 19h run again without POST (jrConfig's restart, a boot sector's retry) boots the same as
before, without the prompt; Ctrl-Alt-Del brings the prompt back.
