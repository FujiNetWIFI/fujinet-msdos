; FujiNet ISA card option ROM: INT F5h, INT 13h, INT 17h and the CONFIG
; boot prompt, over the card's two-port pipe. 8086 code; runs at any segment.

        cpu     8086
        bits    16

ROM_BLOCKS      equ     16                      ; 8 KB
ROM_SIZE        equ     ROM_BLOCKS * 512
ROM_VERSION     equ     2

; Card ports, from the jumpered base
PORT_DATA       equ     0
PORT_CTRL       equ     1
ST_AVAIL        equ     80h
ST_PCJR         equ     08h
ST_BOOT         equ     04h
ST_LINK         equ     02h
ST_TXRDY        equ     01h
CTL_BOOT_SET    equ     10h
CTL_BOOT_CLEAR  equ     20h
CTL_DROP_RX     equ     40h

; Patch table flags the card writes
PF_PCJR         equ     01h
PF_FD4          equ     02h

; FujiBus
SLIP_END        equ     0C0h
SLIP_ESC        equ     0DBh
SLIP_ESC_END    equ     0DCh
SLIP_ESC_ESC    equ     0DDh
PKT_ACK         equ     06h
DEV_DISK        equ     31h
DEV_DISK_LAST   equ     38h
DEV_PRINTER     equ     40h
DEV_FUJI        equ     70h
DEV_CARD        equ     0FFh                    ; answered by this ROM
CMD_DISK_READ   equ     52h
CMD_DISK_WRITE  equ     57h
CMD_PERCOM      equ     4Eh
CMD_READ_SLOTS  equ     0F2h
CMD_BOOT_MODE   equ     0D6h
CMD_COPY_FILE   equ     0D8h
CMD_PRN_WRITE   equ     57h
FIELD_NONE      equ     0
FIELD_A1        equ     1
FIELD_C1234     equ     7
HDR_LEN         equ     6

; BIOS data area (segment 40h)
BDA             equ     40h
BDA_LPT         equ     08h
BDA_EQUIP       equ     10h
BDA_MEMSIZE     equ     13h
BDA_TRUE_MEM    equ     15h                     ; PCjr: all RAM POST found, in KB
BDA_FD_STATUS   equ     41h
BDA_TICKS       equ     6Ch
BDA_RESET_FLAG  equ     72h
BDA_HD_COUNT    equ     75h

; Timeouts in 55 ms ticks
TMO_REPLY       equ     273                     ; 15 s, as FUJINET.SYS
TMO_COPY        equ     2184                    ; 120 s for COPY_FILE
TMO_GAP         equ     18                      ; between the bytes of a reply
TMO_TX          equ     36
TMO_PROMPT      equ     36                      ; the CONFIG prompt
TMO_LINK        equ     273
TMO_MOUNT_POLL  equ     18                      ; device slots read at most this often
TMO_PRN_IDLE    equ     36                      ; printer output sent after this quiet

BOOT_LOCAL      equ     0
BOOT_CONFIG     equ     1
BOOT_SLOT       equ     2

MAX_FD          equ     4
EQ_FLOPPIES     equ     00C1h                   ; equipment word: drives fitted, count - 1
MODEL_PCJR      equ     0FDh                    ; F000:FFFE
PCJR_SCREEN_KB  equ     32                      ; modes 9 and A: the top 32K of on-board RAM
SECTOR          equ     512
PRN_BUF         equ     128
UNIT_NONE       equ     0FFh

; The 2 KB taken from the top of conventional memory. It starts with the
; copied template (device header, then the vector trampolines), so a vector
; segment is this block's, and it ends with the stack the ROM runs on: the
; XT's POST stack at 30:100 overlaps vectors C0h-FFh, INT F5h among them.
RAM_KB          equ     2
RAM_BYTES       equ     RAM_KB * 1024
STACK_TOP       equ     RAM_BYTES
STACK_MIN       equ     768
TMPL_RESERVE    equ     1C0h
SLOT_SIZE       equ     38                      ; FUJI_READ_DEVICE_SLOTS entry

struc ram
.tmpl           resb    TMPL_RESERVE
.h13            resd    1
.hF5            resd    1
.h17            resd    1
.h19            resd    1
.h08            resd    1
.old13          resd    1
.old17          resd    1
.old19          resd    1
.old08          resd    1
.io_base        resw    1
.rom_seg        resw    1
.flags          resb    1
.busy           resb    1
.phys_fd        resb    1
.total_fd       resb    1
.boot           resb    1
.boot_dx        resw    1                       ; DL: some BIOSes' (GLaBIOS) boot drive
.lpt            resb    1
.eq_found       resw    1
.eq_written     resw    1
.unit_dev       resb    MAX_FD                  ; physical unit, FujiNet device, or none
.geo_ok         resb    MAX_FD
.geo_spt        resb    MAX_FD
.geo_heads      resb    MAX_FD
.geo_cyls       resw    MAX_FD
.changed        resb    MAX_FD
.slot_hash      resw    8
.mt_tick        resw    1
.mt_valid       resb    1
.last_st        resb    1
.prn_len        resb    1
.prn_tick       resw    1
.prn_buf        resb    PRN_BUF
.fc_dev         resb    1
.fc_cmd         resb    1
.fc_fields      resb    1
.fc_aux         resb    4
.fc_data        resd    1
.fc_dlen        resw    1
.fc_reply       resd    1
.fc_rmax        resw    1
.fc_rlen        resw    1
.fc_tmo         resw    1
.fc_naux        resb    1
.fc_nak         resb    1
.pkt            resb    HDR_LEN + 4
.rxh            resb    HDR_LEN
.slots          resb    8 * SLOT_SIZE
.percom         resb    12
.xfer_seg       resw    1
.xfer_off       resw    1
.xfer_lba       resw    1
.xfer_count     resb    1
.xfer_done      resb    1
.xfer_cmd       resb    1
.unit           resb    1
.dev            resb    1
.saved_dx       resw    1
.h21            resd    1
.dta            resd    1
.psp            resw    1
.mem_top        resw    1
.mem_end        resw    1
.unk21          resb    1
.scratch        resw    1
.bpb_spc        resb    1
.bpb_fat        resw    1
.bpb_root       resw    1
.bpb_rootsecs   resw    1
.bpb_data       resw    1
.ld_seg         resw    1
.ld_left        resw    2
.cluster        resw    1
.armed          resb    1
.model          resb    1
.depth          resb    1
.drv_letter     resb    8                       ; DOS letter a driver gave each slot
.old_ss         resw    1
.old_sp         resw    1
.ret_flags      resw    1
endstruc

%if ram_size > RAM_BYTES - STACK_MIN
%error RAM block leaves the stack too little room
%endif

        org     0

; ---------------------------------------------------------------------------
; Header. Bytes 3-5 must be the JMP and byte 6 zero: PC-DOS 2.1 on the PCjr
; reads cartridge command names from byte 6.

        db      55h, 0AAh, ROM_BLOCKS
        jmp     near init
        db      0
        times   10h - ($ - $$) db 0

patch:  db      'FNISA'
p_io    dw      2C0h
p_flags db      0
p_ver   db      0

        db      'FujiNet ISA ROM', 0

; ---------------------------------------------------------------------------
; Template copied to offset 0 of the RAM block. The device header is what
; FujiBlast, FujiBarrage and M.U.L.E. check at INT F5h's segment; "FUJIROM"
; at offset 0Bh is how a program finds this ROM without calling INT F5h.

tmpl:
        dd      -1
        dw      2000h
        dw      tmpl_stub - tmpl
        dw      tmpl_stub - tmpl
        db      8
        db      'FUJIROM'
tmpl_stub:
        retf

; A vector's way in: DS = this block, the caller's DS kept on the caller's
; stack, and the handler run on this block's stack unless already on it.
; %1 = the handler's pointer field, %2 = 1 to return the handler's flags.
%macro TRAMPOLINE 2
        push    ds
        push    cs
        pop     ds
        cmp     byte [ram.depth], 0
        jne     %%nested
        mov     [ram.old_ss], ss
        mov     [ram.old_sp], sp
        cli
        push    cs
        pop     ss
        mov     sp, STACK_TOP
        sti
        inc     byte [ram.depth]
        call    far [ram.%1]
        pushf
        pop     word [ram.ret_flags]
        cli
        dec     byte [ram.depth]
        mov     ss, [ram.old_ss]
        mov     sp, [ram.old_sp]
        push    word [ram.ret_flags]
        popf
        jmp     short %%out
%%nested:
        call    far [ram.%1]
%%out:  pop     ds
%if %2
        retf    2
%else
        iret
%endif
%endmacro

; INT 13h: hard disks go straight on.
tmpl_13:
        cmp     dl, 80h
        jae     .chain
        TRAMPOLINE h13, 1
.chain: jmp     far [cs:ram.old13]

tmpl_F5:
        TRAMPOLINE hF5, 0
tmpl_17:
        TRAMPOLINE h17, 0
tmpl_19:
        TRAMPOLINE h19, 0
tmpl_08:
        TRAMPOLINE h08, 0
; INT 21h while the ROM runs CONFIG.EXE with no DOS loaded.
tmpl_21:
        TRAMPOLINE h21, 1
tmpl_iret:
        iret
tmpl_20:
        mov     ax, 4C00h
        int     21h
; INT 19h's way out to the BIOS bootstrap, on the BIOS's stack again.
tmpl_boot:
        pop     ds
        jmp     far [cs:ram.old19]
tmpl_end:

T13     equ     tmpl_13 - tmpl
TF5     equ     tmpl_F5 - tmpl
T17     equ     tmpl_17 - tmpl
T19     equ     tmpl_19 - tmpl
T08     equ     tmpl_08 - tmpl
T21     equ     tmpl_21 - tmpl
TIRET   equ     tmpl_iret - tmpl
T20     equ     tmpl_20 - tmpl
TBOOT   equ     tmpl_boot - tmpl
        times   TMPL_RESERVE - (tmpl_end - tmpl) db 0  ; fails if it outgrows

; ---------------------------------------------------------------------------
; POST calls this far, once per boot (warm boots too).

init:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    bp
        push    ds
        push    es
        cld

        mov     ax, BDA
        mov     ds, ax
        call    take_ram
        mov     cl, 6
        shl     ax, cl
        mov     es, ax                          ; ES = RAM block

        xor     di, di
        mov     cx, RAM_BYTES / 2
        xor     ax, ax
        rep     stosw

        push    cs
        pop     ds
        mov     si, tmpl
        xor     di, di
        mov     cx, tmpl_end - tmpl
        rep     movsb

        push    es
        pop     ds                              ; DS = RAM block from here on

        mov     ax, cs
        mov     [ram.rom_seg], ax
        mov     [ram.h13 + 2], ax
        mov     [ram.hF5 + 2], ax
        mov     [ram.h17 + 2], ax
        mov     [ram.h19 + 2], ax
        mov     word [ram.h13], int13
        mov     word [ram.hF5], intF5
        mov     word [ram.h17], int17
        mov     word [ram.h19], int19
        mov     [ram.h08 + 2], ax
        mov     word [ram.h08], int08
        mov     [ram.h21 + 2], ax
        mov     word [ram.h21], int21
        mov     ax, [cs:p_io]
        mov     [ram.io_base], ax
        mov     al, [cs:p_flags]
        mov     [ram.flags], al
        push    es
        mov     ax, 0F000h
        mov     es, ax
        mov     al, [es:0FFFEh]
        mov     [ram.model], al
        pop     es
        mov     byte [ram.lpt], UNIT_NONE

        ; Until INT 19h every floppy unit is the BIOS's own: POST still tests
        ; the drives, and the PCjr rewrites the equipment word after the scan.
        mov     word [ram.unit_dev], 0100h
        mov     word [ram.unit_dev + 2], 0302h
        call    hook_vectors

        mov     si, msg_banner
        call    print
        call    print_where
        mov     si, msg_crlf
        call    print

        pop     es
        pop     ds
        pop     bp
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        retf

; Points INT 13h, 17h and 19h at the trampolines, keeping the old ones.
hook_vectors:
        xor     ax, ax
        mov     es, ax
        cli
        mov     ax, [es:13h * 4]
        mov     [ram.old13], ax
        mov     ax, [es:13h * 4 + 2]
        mov     [ram.old13 + 2], ax
        mov     ax, [es:17h * 4]
        mov     [ram.old17], ax
        mov     ax, [es:17h * 4 + 2]
        mov     [ram.old17 + 2], ax
        mov     ax, [es:19h * 4]
        mov     [ram.old19], ax
        mov     ax, [es:19h * 4 + 2]
        mov     [ram.old19 + 2], ax
        mov     ax, ds
        mov     word [es:13h * 4], T13
        mov     [es:13h * 4 + 2], ax
        mov     word [es:17h * 4], T17
        mov     [es:17h * 4 + 2], ax
        mov     word [es:19h * 4], T19
        mov     [es:19h * 4 + 2], ax
        sti
        ret

; Physical floppies, from the equipment word the BIOS built (DIP switches on
; a PC or XT, CMOS on an AT, its own diskette test on a PCjr).
find_floppies:
        push    es
        mov     ax, BDA
        mov     es, ax
        mov     ax, [es:BDA_EQUIP]
        mov     [ram.eq_found], ax
        xor     bl, bl
        test    al, 01h
        jz      .none
        mov     bl, al
        mov     cl, 6
        shr     bl, cl
        inc     bl
.none:  mov     [ram.phys_fd], bl
        pop     es
        ret

; Takes RAM_KB for the block; AX = its address in KB. A PC gives up the top
; of conventional memory. On a PCjr that is inside the 16-colour screen, so the
; block goes to the top of expansion RAM, which jrConfig hands DOS without it,
; or else below the screen.
take_ram:
        push    es
        mov     ax, 0F000h
        mov     es, ax
        cmp     byte [es:0FFFEh], MODEL_PCJR
        pop     es
        mov     ax, [BDA_MEMSIZE]
        jne     .low
        mov     bx, [BDA_TRUE_MEM]
        cmp     bx, 128
        jbe     .screen
        sub     bx, RAM_KB
        mov     [BDA_TRUE_MEM], bx
        mov     ax, bx
        ret
.screen:
        sub     bx, PCJR_SCREEN_KB
        cmp     ax, bx
        jbe     .low
        mov     ax, bx
.low:   sub     ax, RAM_KB
        mov     [BDA_MEMSIZE], ax
        ret

; INT F5h, set only once POST is done with its stack (see RAM_KB), and the
; timer hook that sends a printer line nobody ended.
install_f5:
        push    ax
        push    es
        xor     ax, ax
        mov     es, ax
        cli
        mov     word [es:0F5h * 4], TF5
        mov     [es:0F5h * 4 + 2], ds
        cmp     word [ram.old08 + 2], 0
        jne     .timer_done
        mov     ax, [es:08h * 4]
        mov     [ram.old08], ax
        mov     ax, [es:08h * 4 + 2]
        mov     [ram.old08 + 2], ax
        mov     word [es:08h * 4], T08
        mov     [es:08h * 4 + 2], ds
.timer_done:
        sti
        pop     es
        pop     ax
        ret

; Builds the BIOS unit map and writes the equipment word to match. With a
; hard disk at most 2 floppy units, unless FD4 is fitted: DOS 2.x letters
; floppy units 2-3 ahead of the hard disk.
assign_units:
        push    es
        mov     ax, BDA
        mov     es, ax
        mov     cx, MAX_FD
        cmp     byte [ram.model], MODEL_PCJR    ; 40:75 is TRACK1 there
        je      .max_ok
        cmp     byte [es:BDA_HD_COUNT], 0
        je      .max_ok
        test    byte [ram.flags], PF_FD4
        jnz     .max_ok
        mov     cx, 2
.max_ok:
        xor     bx, bx                          ; next unit
        mov     dl, DEV_DISK                    ; next FujiNet device
        cmp     byte [ram.boot], BOOT_LOCAL
        je      .phys
        mov     [ram.unit_dev + bx], dl
        inc     dl
        inc     bx
.phys:  xor     ah, ah                          ; next physical unit
.phys_next:
        cmp     ah, [ram.phys_fd]
        jae     .fuji
        cmp     bx, cx
        jae     .fill
        mov     [ram.unit_dev + bx], ah
        inc     ah
        inc     bx
        jmp     .phys_next
.fuji:  cmp     bx, cx
        jae     .fill
        cmp     dl, DEV_DISK_LAST
        ja      .fill
        mov     [ram.unit_dev + bx], dl
        inc     dl
        inc     bx
        jmp     .fuji
.fill:  mov     [ram.total_fd], bl
        mov     si, bx
.fill_next:
        cmp     si, MAX_FD
        jae     .equip
        mov     byte [ram.unit_dev + si], UNIT_NONE
        inc     si
        jmp     .fill_next
.equip: mov     ax, [es:BDA_EQUIP]
        and     ax, 0FF3Eh
        or      bl, bl
        jz      .write
        dec     bl
        mov     cl, 6
        shl     bl, cl
        or      al, bl
        or      al, 01h
.write: mov     [es:BDA_EQUIP], ax
        mov     [ram.eq_written], ax
        xor     ax, ax
        mov     [ram.geo_ok], ax
        mov     [ram.geo_ok + 2], ax
        pop     es
        ret

; One printer after the physical LPT ports, if there is room for it.
add_printer:
        push    es
        mov     ax, BDA
        mov     es, ax
        mov     ax, [es:BDA_EQUIP]
        mov     bl, ah
        mov     cl, 6
        shr     bl, cl                          ; LPT count, bits 14-15
        cmp     bl, 3
        jae     .done
        mov     [ram.lpt], bl
        inc     bl
        shl     bl, cl
        and     ah, 3Fh
        or      ah, bl
        mov     [es:BDA_EQUIP], ax
        mov     [ram.eq_written], ax
.done:  pop     es
        ret

; ---------------------------------------------------------------------------
; Text output through the BIOS.

; Prints the ASCIIZ string at CS:SI.
print:
        push    ax
        push    bx
        push    si
.next:  mov     al, [cs:si]
        or      al, al
        jz      .done
        mov     ah, 0Eh
        mov     bx, 0007h
        int     10h
        inc     si
        jmp     .next
.done:  pop     si
        pop     bx
        pop     ax
        ret

; Prints AX as four hex digits.
print_hex:
        push    ax
        push    bx
        push    cx
        push    dx
        mov     dx, ax
        mov     cx, 4
.next:  push    cx
        mov     cl, 4
        rol     dx, cl
        pop     cx
        mov     al, dl
        and     al, 0Fh
        add     al, '0'
        cmp     al, '9'
        jbe     .out
        add     al, 'A' - '9' - 1
.out:   mov     ah, 0Eh
        mov     bx, 0007h
        int     10h
        loop    .next
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; "I/O 02C0h  ROM CC00h", plus the mode on a PCjr.
print_where:
        mov     si, msg_io
        call    print
        mov     ax, [ram.io_base]
        call    print_hex
        mov     si, msg_rom
        call    print
        mov     ax, [ram.rom_seg]
        call    print_hex
        mov     si, msg_h
        call    print
        test    byte [ram.flags], PF_PCJR
        jz      .done
        mov     si, msg_pcjr
        call    print
.done:  ret

; ---------------------------------------------------------------------------
; The pipe. DX = the control/status port throughout.

; AX = the BIOS tick count.
ticks:
        push    ds
        mov     ax, BDA
        mov     ds, ax
        mov     ax, [BDA_TICKS]
        pop     ds
        ret

; Sends AL. CF set if the card never had room.
putc:
        push    ax
        in      al, dx
        test    al, ST_TXRDY
        jnz     .send
        push    bx
        call    ticks
        mov     bx, ax
.wait:  in      al, dx
        test    al, ST_TXRDY
        jnz     .send_bx
        call    ticks
        sub     ax, bx
        cmp     ax, TMO_TX
        jb      .wait
        pop     bx
        pop     ax
        stc
        ret
.send_bx:
        pop     bx
.send:  pop     ax
        dec     dx
        out     dx, al
        inc     dx
        clc
        ret

; Next byte into AL, waiting at most CX ticks. CF set on a timeout. Keeps AH.
getc:
        in      al, dx
        test    al, ST_AVAIL
        jnz     .read
        push    bx
        push    ax
        call    ticks
        mov     bx, ax
.wait:  in      al, dx
        test    al, ST_AVAIL
        jnz     .got
        call    ticks
        sub     ax, bx
        cmp     ax, cx
        jb      .wait
        pop     ax
        pop     bx
        stc
        ret
.got:   pop     ax
        pop     bx
.read:  dec     dx
        in      al, dx
        inc     dx
        clc
        ret

; Sends CX bytes at ES:SI, SLIP-escaped. CF set on failure.
slip_send:
        jcxz    .done
.next:  mov     al, [es:si]
        inc     si
        cmp     al, SLIP_END
        je      .end
        cmp     al, SLIP_ESC
        je      .esc
        call    putc
        jc      .fail
.loop:  loop    .next
.done:  clc
        ret
.end:   mov     al, SLIP_ESC
        call    putc
        jc      .fail
        mov     al, SLIP_ESC_END
        jmp     .two
.esc:   mov     al, SLIP_ESC
        call    putc
        jc      .fail
        mov     al, SLIP_ESC_ESC
.two:   call    putc
        jc      .fail
        jmp     .loop
.fail:  stc
        ret

; Adds CX bytes at ES:SI into the FujiBus checksum in BL.
cksum:
        jcxz    .done
.next:  mov     al, [es:si]
        inc     si
        add     bl, al
        adc     bl, 0
        loop    .next
.done:  ret

; One FujiBus request and its reply, from the fc_ fields. CF set unless the
; FujiNet answered ACK. Keeps every register.
fuji_call:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    bp
        push    es

        mov     byte [ram.fc_nak], 0
        mov     dx, [ram.io_base]
        inc     dx
        mov     al, CTL_DROP_RX
        out     dx, al

        ; Header and aux bytes
        mov     al, [ram.fc_dev]
        mov     [ram.pkt], al
        mov     al, [ram.fc_cmd]
        mov     [ram.pkt + 1], al
        mov     bl, [ram.fc_fields]
        and     bx, 7
        mov     cl, [cs:field_bytes + bx]
        mov     [ram.pkt + 5], bl
        mov     byte [ram.pkt + 4], 0
        xor     ch, ch
        mov     [ram.fc_naux], cl
        mov     si, ram.fc_aux
        mov     di, ram.pkt + HDR_LEN
        push    ds
        pop     es
        rep     movsb
        mov     al, [ram.fc_naux]
        xor     ah, ah
        add     ax, HDR_LEN
        add     ax, [ram.fc_dlen]
        mov     [ram.pkt + 2], ax

        ; Checksum over the header, aux and data
        xor     bl, bl
        mov     si, ram.pkt
        mov     cl, [ram.fc_naux]
        xor     ch, ch
        add     cx, HDR_LEN
        call    cksum
        mov     cx, [ram.fc_dlen]
        les     si, [ram.fc_data]
        call    cksum
        mov     [ram.pkt + 4], bl

        ; Send
        mov     al, SLIP_END
        call    putc
        jc      .fail
        push    ds
        pop     es
        mov     si, ram.pkt
        mov     cl, [ram.fc_naux]
        xor     ch, ch
        add     cx, HDR_LEN
        call    slip_send
        jc      .fail
        mov     cx, [ram.fc_dlen]
        les     si, [ram.fc_data]
        call    slip_send
        jc      .fail
        mov     al, SLIP_END
        call    putc
        jc      .fail

        ; Receive: skip ENDs, then decode up to the closing END. The header
        ; goes to rxh, the rest to the reply buffer as far as it holds.
        ; AH = checksum, BP = bytes decoded, ES:DI/SI = reply buffer/room.
        les     di, [ram.fc_reply]
        mov     si, [ram.fc_rmax]
        xor     bp, bp
        xor     ah, ah
        mov     cx, [ram.fc_tmo]
.first: call    getc
        jc      .fail
        cmp     al, SLIP_END
        je      .first
        mov     cx, TMO_GAP
.byte:  cmp     al, SLIP_END
        je      .end
        cmp     al, SLIP_ESC
        jne     .store
        call    getc
        jc      .fail
        cmp     al, SLIP_ESC_END
        mov     al, SLIP_END
        je      .store
        mov     al, SLIP_ESC
.store: cmp     bp, 4
        je      .no_sum
        add     ah, al
        adc     ah, 0
.no_sum:
        cmp     bp, HDR_LEN
        jae     .data
        mov     bx, bp
        mov     [ram.rxh + bx], al
        jmp     .stored
.data:  or      si, si
        jz      .stored
        mov     [es:di], al
        inc     di
        dec     si
.stored:
        inc     bp
        call    getc
        jc      .fail
        jmp     .byte

.end:   cmp     bp, HDR_LEN
        jb      .fail
        cmp     bp, [ram.rxh + 2]
        jne     .fail
        cmp     ah, [ram.rxh + 4]
        jne     .fail
        mov     al, [ram.fc_dev]
        cmp     al, [ram.rxh]
        jne     .fail
        cmp     byte [ram.rxh + 1], PKT_ACK
        jne     .nak
        sub     bp, HDR_LEN
        mov     [ram.fc_rlen], bp
        clc
        jmp     .out
.nak:   mov     byte [ram.fc_nak], 1
.fail:  mov     word [ram.fc_rlen], 0
        stc
.out:   pop     es
        pop     bp
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; Clears the fc_ fields for a request with no payload and no reply.
fc_reset:
        push    ax
        xor     ax, ax
        mov     [ram.fc_data], ax
        mov     [ram.fc_data + 2], ax
        mov     [ram.fc_dlen], ax
        mov     [ram.fc_reply], ax
        mov     [ram.fc_reply + 2], ax
        mov     [ram.fc_rmax], ax
        mov     [ram.fc_aux], ax
        mov     [ram.fc_aux + 2], ax
        mov     byte [ram.fc_fields], FIELD_NONE
        mov     word [ram.fc_tmo], TMO_REPLY
        pop     ax
        ret

field_bytes:
        db      0, 1, 2, 3, 4, 2, 4, 4

; ---------------------------------------------------------------------------
; INT F5h: the FUJINET.SYS call. Everything but AX comes back as it went in.

intF5:
        sti
        cld
        cmp     al, DEV_CARD
        je      card_call
        cmp     byte [ram.busy], 0
        jne     .busy
        mov     byte [ram.busy], 1
        call    fc_reset
        mov     [ram.fc_dev], al
        mov     [ram.fc_cmd], ah
        push    ax
        mov     al, dh
        and     al, 7
        mov     [ram.fc_fields], al
        mov     [ram.fc_aux], cx
        mov     [ram.fc_aux + 2], si
        cmp     ah, CMD_COPY_FILE
        jne     .tmo
        mov     word [ram.fc_tmo], TMO_COPY
.tmo:   cmp     dl, 40h
        jne     .write
        mov     [ram.fc_reply], bx
        mov     [ram.fc_reply + 2], es
        mov     [ram.fc_rmax], di
        jmp     .call
.write: cmp     dl, 80h
        jne     .call
        mov     [ram.fc_data], bx
        mov     [ram.fc_data + 2], es
        mov     [ram.fc_dlen], di
.call:  call    fuji_call
        pop     ax
        mov     byte [ram.busy], 0
        mov     ax, 'C'
        jnc     .done
.busy:  mov     ax, 'E'
.done:  retf

; Device FFh: calls this ROM answers itself.
card_call:
        cmp     ah, 'i'
        je      .info
        cmp     ah, 'd'
        je      .drive
        cmp     ah, 'b'
        je      .reboot
        cmp     ah, 'l'
        je      .letter
        mov     ax, 'E'
        retf

; A driver (FUJINET.SYS) tells which DOS letter it gave slot CL: CH, 0 for none.
.letter:
        push    bx
        cmp     cl, 8
        jae     .letter_bad
        mov     bl, cl
        xor     bh, bh
        mov     [ram.drv_letter + bx], ch
        pop     bx
        mov     ax, 'C'
        retf
.letter_bad:
        pop     bx
        mov     ax, 'E'
        retf

.info:  push    ax
        mov     ax, [ram.io_base]
        mov     [es:bx], ax
        mov     ax, [ram.rom_seg]
        mov     [es:bx + 2], ax
        mov     al, [ram.flags]
        mov     [es:bx + 4], al
        mov     byte [es:bx + 5], ROM_VERSION
        mov     al, [ram.total_fd]
        mov     [es:bx + 6], al
        mov     al, [ram.boot]
        mov     [es:bx + 7], al
        pop     ax
        mov     ax, 'C'
        retf

.drive: push    ax
        push    si
        mov     al, cl
        add     al, DEV_DISK
        xor     si, si
.find:  cmp     [ram.unit_dev + si], al
        je      .found
        inc     si
        cmp     si, MAX_FD
        jb      .find
        mov     byte [es:bx], UNIT_NONE
        call    driver_letter
        mov     [es:bx + 1], al
        jmp     .drive_done
.found: mov     ax, si
        mov     [es:bx], al
        call    dos_letter
        or      al, al
        jnz     .have_letter
        call    driver_letter
.have_letter:
        mov     [es:bx + 1], al
.drive_done:
        pop     si
        pop     ax
        mov     ax, 'C'
        retf

.reboot:
        mov     dx, [ram.io_base]
        inc     dx
        mov     al, CTL_BOOT_SET
        out     dx, al
        mov     ax, BDA
        mov     ds, ax
        mov     word [BDA_RESET_FLAG], 1234h
        jmp     0FFFFh:0000h

; AL = the letter a driver gave slot CL (0-7), or 0.
driver_letter:
        push    bx
        mov     bl, cl
        xor     bh, bh
        and     bl, 7
        mov     al, [ram.drv_letter + bx]
        pop     bx
        ret

; AL = the DOS drive letter of BIOS floppy unit AL, or 0 if DOS gave it none.
; DOS 3.3 and later list the drives with INT 2Fh AX=0803h; before that DOS
; letters the floppy units in order from A:, ahead of any hard disk.
dos_letter:
        push    bx
        push    cx
        push    dx
        push    di
        push    ds
        push    es
        mov     dl, al
        mov     ah, 30h
        int     21h
        xchg    al, ah
        cmp     ax, 031Eh                       ; DOS 3.30
        jb      .old
        push    dx
        xor     ax, ax
        mov     ds, ax
        mov     di, 0FFFFh
        mov     ax, 0803h
        int     2Fh
        pop     dx
        mov     ax, ds
        or      ax, ax
        jz      .old
.walk:  cmp     [di + 4], dl
        je      .hit
        cmp     word [di], 0FFFFh
        je      .none                           ; FreeDOS letters two floppies
        lds     di, [di]
        jmp     .walk
.hit:   mov     al, [di + 5]
        add     al, 'A'
        jmp     .out
.old:   mov     al, dl
        add     al, 'A'
        jmp     .out
.none:  xor     al, al
.out:   pop     es
        pop     ds
        pop     di
        pop     dx
        pop     cx
        pop     bx
        ret


; ---------------------------------------------------------------------------
; INT 13h for floppy units (DL < 80h; the trampoline sends the rest on).
; DS = RAM block. Physical drives keep their own BIOS and get their own unit
; number; FujiNet units are served here.

int13:
        sti
        cld
        mov     [ram.saved_dx], dx
        push    bx
        mov     bl, dl
        xor     bh, bh
        cmp     bx, MAX_FD
        jae     .raw
        mov     dl, [ram.unit_dev + bx]
        pop     bx
        cmp     dl, UNIT_NONE
        je      .none
        cmp     dl, DEV_DISK
        jae     fn_disk
        cmp     ah, 08h
        je      .params
        pushf
        call    far [ram.old13]
        mov     dx, [ram.saved_dx]
        retf
.params:
        pushf
        call    far [ram.old13]
        jc      .p_err
        mov     dl, [ram.total_fd]
        retf
.p_err: mov     dx, [ram.saved_dx]
        retf
.raw:   pop     bx
        pushf
        call    far [ram.old13]
        retf
.none:  mov     dx, [ram.saved_dx]
        mov     ah, 80h
        stc
        retf

; A FujiNet unit. DL = its FujiNet device; the caller's DX is in saved_dx.
fn_disk:
        push    si
        push    di
        push    bp
        mov     [ram.dev], dl
        mov     dx, [ram.saved_dx]
        mov     [ram.unit], dl
        mov     si, dx
        and     si, 00FFh                       ; SI = unit, for the tables
        cmp     ah, 00h
        je      fn_ok0
        cmp     ah, 01h
        je      fn_status
        cmp     ah, 02h
        je      fn_read
        cmp     ah, 03h
        je      fn_write
        cmp     ah, 04h
        je      fn_verify
        cmp     ah, 05h
        je      fn_ok0
        cmp     ah, 08h
        je      fn_params
        cmp     ah, 15h
        je      fn_type
        cmp     ah, 16h
        je      fn_change
        cmp     ah, 17h
        je      fn_ok0
        cmp     ah, 18h
        je      fn_ok0
        mov     ah, 01h
        jmp     fn_fail

fn_ok0: xor     ah, ah
fn_ok:  mov     byte [ram.last_st], 0
        call    set_bda_status
        clc
        jmp     fn_ret
fn_fail:
        mov     [ram.last_st], ah
        call    set_bda_status
        stc
fn_ret: pop     bp
        pop     di
        pop     si
        retf

; 40:41, where the BIOS keeps the last diskette status. Keeps the flags.
set_bda_status:
        push    ds
        push    ax
        mov     al, ah
        push    ax
        mov     ax, BDA
        mov     ds, ax
        pop     ax
        mov     [BDA_FD_STATUS], al
        pop     ax
        pop     ds
        ret

fn_status:
        mov     ah, [ram.last_st]
        or      ah, ah
        jz      .good
        stc
        jmp     fn_ret
.good:  clc
        jmp     fn_ret

fn_type:
        mov     ah, 02h                         ; floppy with change line
        clc
        jmp     fn_ret

fn_change:
        cmp     byte [ram.busy], 0
        jne     .same
        mov     byte [ram.busy], 1
        call    poll_mounts
        mov     byte [ram.busy], 0
        cmp     byte [ram.changed + si], 0
        je      .same
        mov     byte [ram.changed + si], 0
        mov     ah, 06h
        stc
        jmp     fn_ret
.same:  xor     ah, ah
        clc
        jmp     fn_ret

fn_read:
        mov     byte [ram.xfer_cmd], CMD_DISK_READ
        jmp     fn_xfer
fn_write:
        mov     byte [ram.xfer_cmd], CMD_DISK_WRITE
        jmp     fn_xfer
fn_verify:
        mov     byte [ram.xfer_cmd], 0

; AL sectors from CH/CL/DH, to or from ES:BX.
fn_xfer:
        mov     [ram.xfer_count], al
        mov     byte [ram.xfer_done], 0
        cmp     byte [ram.busy], 0
        jne     .busy
        mov     byte [ram.busy], 1
        call    ensure_geo
        jc      .not_ready
        ; LBA = (cylinder * heads + head) * sectors + sector - 1
        mov     al, cl
        and     al, 3Fh
        jz      .bad
        cmp     al, [ram.geo_spt + si]
        ja      .bad
        dec     al
        mov     [ram.xfer_lba], al              ; low byte for now
        mov     al, cl
        and     ax, 00C0h
        shl     ax, 1
        shl     ax, 1
        mov     al, ch                          ; AX = cylinder
        mov     di, si
        shl     di, 1
        cmp     ax, [ram.geo_cyls + di]
        jae     .bad
        cmp     dh, [ram.geo_heads + si]
        jae     .bad
        push    dx
        mov     dl, [ram.geo_heads + si]
        xor     dh, dh
        mul     dx                              ; AX = cylinder * heads
        pop     dx
        add     al, dh
        adc     ah, 0
        push    dx
        mov     dl, [ram.geo_spt + si]
        xor     dh, dh
        mul     dx
        pop     dx
        add     al, [ram.xfer_lba]
        adc     ah, 0
        mov     [ram.xfer_lba], ax
        mov     [ram.xfer_off], bx
        mov     ax, es
        mov     [ram.xfer_seg], ax

.next:  mov     al, [ram.xfer_done]
        cmp     al, [ram.xfer_count]
        jae     .done
        cmp     byte [ram.xfer_cmd], 0
        je      .advance
        call    fc_reset
        mov     al, [ram.dev]
        mov     [ram.fc_dev], al
        mov     al, [ram.xfer_cmd]
        mov     [ram.fc_cmd], al
        mov     byte [ram.fc_fields], FIELD_C1234
        mov     ax, [ram.xfer_lba]
        mov     [ram.fc_aux], ax
        mov     ax, [ram.xfer_off]
        mov     di, [ram.xfer_seg]
        cmp     byte [ram.xfer_cmd], CMD_DISK_READ
        jne     .write
        mov     [ram.fc_reply], ax
        mov     [ram.fc_reply + 2], di
        mov     word [ram.fc_rmax], SECTOR
        call    fuji_call
        jc      .error
        cmp     word [ram.fc_rlen], SECTOR
        jne     .error
        jmp     .advance
.write: mov     [ram.fc_data], ax
        mov     [ram.fc_data + 2], di
        mov     word [ram.fc_dlen], SECTOR
        call    fuji_call
        jc      .error
.advance:
        inc     byte [ram.xfer_done]
        inc     word [ram.xfer_lba]
        add     word [ram.xfer_seg], SECTOR / 16
        jmp     .next

.done:  mov     byte [ram.busy], 0
        mov     al, [ram.xfer_done]
        xor     ah, ah
        jmp     fn_ok
.bad:   mov     ah, 04h
        jmp     .fail
.not_ready:
        mov     ah, 80h
        jmp     .fail
.error: mov     ah, 80h                         ; no answer
        cmp     byte [ram.fc_nak], 0
        je      .fail
        mov     ah, 04h                         ; refused: sector not found,
        cmp     byte [ram.xfer_cmd], CMD_DISK_WRITE
        jne     .fail
        mov     ah, 03h                         ; or a read-only image
.fail:  mov     byte [ram.busy], 0
        mov     al, [ram.xfer_done]
        jmp     fn_fail
.busy:  mov     ah, 80h
        xor     al, al
        jmp     fn_fail

; AH=08h. Returns ES:DI, so it leaves through its own exit.
fn_params:
        mov     cx, 80                          ; nothing mounted: say 1.44M
        mov     dh, 2
        mov     al, 18
        cmp     byte [ram.busy], 0
        jne     .have
        mov     byte [ram.busy], 1
        call    ensure_geo
        mov     byte [ram.busy], 0
        jc      .have
        mov     di, si
        shl     di, 1
        mov     cx, [ram.geo_cyls + di]
        mov     dh, [ram.geo_heads + si]
        mov     al, [ram.geo_spt + si]
.have:  call    drive_type                      ; BL = type, DI = its DPT
        dec     cx
        mov     ah, cl                          ; low cylinder bits
        push    ax
        mov     ax, cx
        shr     ax, 1
        shr     ax, 1
        and     al, 0C0h
        pop     cx                              ; CH = cylinder, CL = sectors
        or      cl, al
        dec     dh
        mov     dl, [ram.total_fd]
        xor     bh, bh
        push    cs
        pop     es
        xor     ax, ax
        mov     byte [ram.last_st], 0
        pop     bp
        pop     si                              ; the caller's DI goes
        pop     si
        clc
        retf

; From AL sectors per track and CX cylinders: BL = the AH=08h drive type,
; DI = a diskette parameter table for it.
drive_type:
        mov     bl, 4
        mov     di, dpt_144
        cmp     al, 18
        je      .done
        mov     bl, 6
        mov     di, dpt_288
        cmp     al, 36
        je      .done
        mov     bl, 2
        mov     di, dpt_12
        cmp     al, 15
        je      .done
        mov     bl, 3
        mov     di, dpt_720
        cmp     cx, 42
        ja      .done
        mov     bl, 1
        mov     di, dpt_360
.done:  ret

dpt_360 db      0DFh, 02h, 25h, 02h, 09h, 2Ah, 0FFh, 50h, 0F6h, 0Fh, 08h
dpt_12  db      0DFh, 02h, 25h, 02h, 0Fh, 1Bh, 0FFh, 54h, 0F6h, 0Fh, 08h
dpt_720 db      0DFh, 02h, 25h, 02h, 09h, 2Ah, 0FFh, 50h, 0F6h, 0Fh, 08h
dpt_144 db      0AFh, 02h, 25h, 02h, 12h, 1Bh, 0FFh, 6Ch, 0F6h, 0Fh, 08h
dpt_288 db      0AFh, 02h, 25h, 02h, 24h, 1Bh, 0FFh, 50h, 0F6h, 0Fh, 08h

; Geometry of unit SI ([ram.dev]) from the FujiNet's PERCOM block. CF set if
; nothing is mounted there.
ensure_geo:
        push    ax
        push    di
        call    poll_mounts
        cmp     byte [ram.geo_ok + si], 0
        jne     .good
        call    fc_reset
        mov     al, [ram.dev]
        mov     [ram.fc_dev], al
        mov     byte [ram.fc_cmd], CMD_PERCOM
        mov     word [ram.fc_reply], ram.percom
        mov     [ram.fc_reply + 2], ds
        mov     word [ram.fc_rmax], 12
        call    fuji_call
        jc      .fail
        cmp     word [ram.fc_rlen], 12
        jb      .fail
        cmp     word [ram.percom + 6], 0002h    ; 512, big-endian
        jne     .fail
        mov     al, [ram.percom + 3]            ; sectors per track (low byte)
        or      al, al
        jz      .fail
        mov     [ram.geo_spt + si], al
        mov     al, [ram.percom + 4]
        inc     al
        mov     [ram.geo_heads + si], al
        mov     al, [ram.percom]
        xor     ah, ah
        or      al, al
        jz      .fail
        mov     di, si
        shl     di, 1
        mov     [ram.geo_cyls + di], ax
        mov     byte [ram.geo_ok + si], 1
.good:  clc
        pop     di
        pop     ax
        ret
.fail:  stc
        pop     di
        pop     ax
        ret

; Reads the device slots at most once a TMO_MOUNT_POLL; a slot whose host,
; mode or file changed marks its unit changed and forgets its geometry.
poll_mounts:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        call    ticks
        mov     bx, ax
        cmp     byte [ram.mt_valid], 0
        je      .ask
        sub     ax, [ram.mt_tick]
        cmp     ax, TMO_MOUNT_POLL
        jb      .done
.ask:   call    fc_reset
        mov     byte [ram.fc_dev], DEV_FUJI
        mov     byte [ram.fc_cmd], CMD_READ_SLOTS
        mov     byte [ram.fc_fields], FIELD_C1234
        mov     word [ram.fc_reply], ram.slots
        mov     [ram.fc_reply + 2], ds
        mov     word [ram.fc_rmax], 8 * SLOT_SIZE
        call    fuji_call
        jc      .done
        mov     [ram.mt_tick], bx
        mov     si, ram.slots
        xor     bx, bx                          ; slot * 2
.slot:  xor     dx, dx                          ; hash
        mov     cx, SLOT_SIZE
.byte:  mov     al, [si]
        inc     si
        xor     ah, ah
        rol     dx, 1
        add     dx, ax
        loop    .byte
        cmp     dx, [ram.slot_hash + bx]
        je      .next
        mov     [ram.slot_hash + bx], dx
        cmp     byte [ram.mt_valid], 0
        je      .next
        mov     al, bl
        shr     al, 1
        add     al, DEV_DISK
        push    si
        xor     si, si
.unit:  cmp     [ram.unit_dev + si], al
        jne     .unit_next
        mov     byte [ram.changed + si], 1
        mov     byte [ram.geo_ok + si], 0
.unit_next:
        inc     si
        cmp     si, MAX_FD
        jb      .unit
        pop     si
.next:  add     bx, 2
        cmp     bx, 16
        jb      .slot
        mov     byte [ram.mt_valid], 1
.done:  pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; ---------------------------------------------------------------------------
; INT 17h: the added LPT goes to FujiNet's printer; the others to the BIOS.

int17:
        sti
        cld
        cmp     byte [ram.lpt], UNIT_NONE
        je      .chain
        push    ax
        mov     al, [ram.lpt]
        xor     ah, ah
        cmp     dx, ax
        pop     ax
        jne     .chain
        cmp     ah, 00h
        je      .print
        cmp     ah, 01h
        jne     .status
        call    prn_flush
.status:
        mov     ah, 90h                         ; selected, not busy
        retf
.print: push    bx
        mov     bl, [ram.prn_len]
        xor     bh, bh
        cmp     bx, PRN_BUF
        jae     .full
        mov     [ram.prn_buf + bx], al
        inc     byte [ram.prn_len]
.full:  push    ax
        call    ticks
        mov     [ram.prn_tick], ax
        pop     ax
        pop     bx
        cmp     al, 0Ah
        je      .flush
        cmp     al, 0Ch
        je      .flush
        cmp     byte [ram.prn_len], PRN_BUF
        jb      .status
.flush: call    prn_flush
        mov     ah, 90h
        retf
.chain: pushf
        call    far [ram.old17]
        retf

prn_flush:
        cmp     byte [ram.prn_len], 0
        je      .done
        cmp     byte [ram.busy], 0
        jne     .done
        mov     byte [ram.busy], 1
        push    ax
        call    fc_reset
        mov     byte [ram.fc_dev], DEV_PRINTER
        mov     byte [ram.fc_cmd], CMD_PRN_WRITE
        mov     word [ram.fc_data], ram.prn_buf
        mov     [ram.fc_data + 2], ds
        mov     al, [ram.prn_len]
        xor     ah, ah
        mov     [ram.fc_dlen], ax
        call    fuji_call
        mov     byte [ram.prn_len], 0
        pop     ax
        mov     byte [ram.busy], 0
.done:  ret

; INT 08h: the BIOS tick first (it sends the EOI), then INT F5h put back if
; something wrote over it, then, if output has sat
; in the printer buffer for TMO_PRN_IDLE and no call is using the pipe,
; send it, with interrupts on so the tick keeps counting.
int08:
        pushf
        call    far [ram.old08]
        push    ax
        push    es
        xor     ax, ax
        mov     es, ax
        mov     ax, ds
        cmp     [es:0F5h * 4 + 2], ax           ; the BIOS bootstrap's stack
        jne     .f5                             ; is the POST stack and runs
        cmp     word [es:0F5h * 4], TF5         ; over INT F5h's vector
        je      .f5ok
.f5:    cli
        mov     word [es:0F5h * 4], TF5
        mov     [es:0F5h * 4 + 2], ax
        sti
.f5ok:  pop     es
        pop     ax
        cmp     byte [ram.prn_len], 0
        je      .done
        cmp     byte [ram.busy], 0
        jne     .done
        push    ax
        call    ticks
        sub     ax, [ram.prn_tick]
        cmp     ax, TMO_PRN_IDLE
        pop     ax
        jb      .done
        sti
        call    prn_flush
.done:  retf

; ---------------------------------------------------------------------------
; INT 19h: the CONFIG prompt, then the BIOS bootstrap.

int19:
        sti
        cld
        mov     [ram.boot_dx], dx               ; the BIOS's INT 19h may read DL
        ; The first time, take the drives and printers POST found.
        push    es
        mov     ax, BDA
        mov     es, ax
        mov     ax, [es:BDA_EQUIP]
        pop     es
        cmp     byte [ram.armed], 0
        jne     .again
        mov     byte [ram.armed], 1
        call    find_floppies
        call    add_printer
        jmp     .same
        ; Again without POST (jrConfig's restart, a boot sector's retry): boot
        ; the same as before, without asking. Re-read the drives only if their
        ; count changed: jrConfig's 80 columns change the video bits.
.again: mov     bx, [ram.eq_written]
        xor     bx, ax
        test    bx, EQ_FLOPPIES
        jz      .decided
        call    find_floppies
        jmp     .decided
.same:  cmp     byte [ram.model], MODEL_PCJR
        jne     .banner
        call    reset_video                     ; POST leaves its logo up
.banner:
        mov     si, msg_banner
        call    print
        call    print_where
        mov     si, msg_crlf
        call    print

        mov     byte [ram.boot], BOOT_LOCAL
        mov     dx, [ram.io_base]
        inc     dx
        in      al, dx
        mov     si, msg_prompt
        test    al, ST_BOOT
        jz      .ask
        mov     byte [ram.boot], BOOT_SLOT
        mov     si, msg_slot
.ask:   call    print
        call    ticks
        mov     bx, ax
.wait:  mov     ah, 01h
        int     16h
        jz      .tick
        xor     ah, ah
        int     16h
        cmp     al, ' '
        je      .config
        cmp     al, 1Bh
        je      .local
.tick:  call    ticks
        sub     ax, bx
        cmp     ax, TMO_PROMPT
        jb      .wait
        jmp     .decided
.config:
        mov     byte [ram.boot], BOOT_CONFIG
        jmp     .decided
.local: mov     byte [ram.boot], BOOT_LOCAL
        mov     al, CTL_BOOT_CLEAR
        out     dx, al
.decided:
        call    flush_keys
        mov     si, msg_crlf
        call    print
        cmp     byte [ram.boot], BOOT_LOCAL
        je      .boot_local

        call    wait_link
        jc      .give_up
        cmp     byte [ram.boot], BOOT_CONFIG
        jne     .slot
        call    fc_reset
        mov     byte [ram.fc_dev], DEV_FUJI
        mov     byte [ram.fc_cmd], CMD_BOOT_MODE
        mov     byte [ram.fc_fields], FIELD_A1
        mov     byte [ram.busy], 1
        call    fuji_call
        mov     byte [ram.busy], 0
        jc      .give_up
        call    assign_units                    ; slot 1 = unit 0, as after CONFIG's boot
        call    run_config                      ; returns only if it can't
        mov     si, msg_nocfg
        call    print
        jmp     .give_up                        ; boot the local disks
.slot:  call    assign_units
        call    boot_sector_ok
        jnc     .boot_slot
        mov     si, msg_noboot
        call    print
.give_up:
        mov     byte [ram.boot], BOOT_LOCAL
.boot_local:
        call    assign_units
.boot:  call    install_f5
        mov     dx, [ram.boot_dx]
        cli
        mov     byte [ram.depth], 0
        mov     ss, [ram.old_ss]
        mov     sp, [ram.old_sp]
        sti
        push    ds
        mov     ax, TBOOT
        push    ax
        retf

        ; Start slot 1's boot sector ourselves: the BIOS bootstrap follows its
        ; own boot order and would start the hard disk instead.
.boot_slot:
        call    install_f5
        mov     byte [ram.depth], 0
        cli
        xor     ax, ax
        mov     ss, ax
        mov     sp, 7C00h
        mov     ds, ax
        mov     es, ax
        xor     dx, dx                          ; unit 0, the FujiNet slot
        sti
        jmp     0000h:7C00h

; Sets the current video mode again: a clear screen in a known state.
reset_video:
        push    ax
        push    bx
        mov     ah, 0Fh
        int     10h
        xor     ah, ah
        int     10h
        pop     bx
        pop     ax
        ret

; Drops whatever keys are waiting, so a SPACE pressed twice doesn't reach
; CONFIG.
flush_keys:
        push    ax
.next:  mov     ah, 01h
        int     16h
        jz      .done
        xor     ah, ah
        int     16h
        jmp     .next
.done:  pop     ax
        ret

; Waits for the FujiNet to answer. CF set if it doesn't, or ESC is pressed.
wait_link:
        mov     si, msg_wait
        call    print
        call    ticks
        mov     bx, ax
        mov     dx, [ram.io_base]
        inc     dx
.again: mov     ah, 01h
        int     16h
        jz      .no_key
        xor     ah, ah
        int     16h
        cmp     al, 1Bh
        je      .fail
.no_key:
        in      al, dx
        test    al, ST_LINK
        jz      .later
        mov     byte [ram.busy], 1
        mov     byte [ram.mt_valid], 0
        call    poll_mounts
        mov     byte [ram.busy], 0
        cmp     byte [ram.mt_valid], 0
        jne     .good
.later: call    ticks
        sub     ax, bx
        cmp     ax, TMO_LINK
        jb      .again
.fail:  mov     si, msg_nolink
        call    print
        stc
        ret
.good:  mov     si, msg_crlf
        call    print
        clc
        ret

; Reads unit 0's first sector to 0:7C00. CF set unless it looks bootable.
boot_sector_ok:
        mov     byte [ram.busy], 1
        xor     si, si
        mov     al, [ram.unit_dev]
        mov     [ram.dev], al
        call    ensure_geo
        jc      .bad
        call    fc_reset
        mov     al, [ram.dev]
        mov     [ram.fc_dev], al
        mov     byte [ram.fc_cmd], CMD_DISK_READ
        mov     byte [ram.fc_fields], FIELD_C1234
        mov     word [ram.fc_reply], 7C00h
        mov     word [ram.fc_reply + 2], 0
        mov     word [ram.fc_rmax], SECTOR
        call    fuji_call
        jc      .bad
        push    es
        xor     ax, ax
        mov     es, ax
        cmp     word [es:7DFEh], 0AA55h
        je      .yes
        mov     al, [es:7C00h]
        cmp     al, 0EBh
        je      .yes
        cmp     al, 0E9h
        je      .yes
        pop     es
.bad:   mov     byte [ram.busy], 0
        stc
        ret
.yes:   pop     es
        mov     byte [ram.busy], 0
        clc
        ret

; ---------------------------------------------------------------------------
; Running CONFIG.EXE with no DOS: read it from the CONFIG disk (FujiNet
; device 31h, FAT12), relocate it at 0070h, give it a PSP and an environment,
; and answer its INT 21h calls. Returns, CF set, only if it can't be loaded.

LOAD_SEG        equ     0070h
ENV_SEG         equ     0050h
SCRATCH_PARAS   equ     6 * 64                  ; boot sector or directory, then FAT

run_config:
        push    es
        mov     ax, BDA
        mov     es, ax
        mov     ax, [es:BDA_MEMSIZE]
        pop     es
        mov     cl, 6
        shl     ax, cl
        mov     [ram.mem_top], ax
        sub     ax, SCRATCH_PARAS
        mov     [ram.scratch], ax
        mov     byte [ram.busy], 1

        ; Boot sector: the BPB
        xor     ax, ax
        mov     di, [ram.scratch]
        xor     bx, bx
        call    cfg_read
        jc      .fail
        mov     es, [ram.scratch]
        cmp     word [es:0Bh], SECTOR
        jne     .fail
        mov     al, [es:0Dh]
        or      al, al
        jz      .fail
        mov     [ram.bpb_spc], al
        mov     ax, [es:0Eh]
        mov     [ram.bpb_fat], ax
        mov     cx, [es:16h]                    ; sectors a FAT
        cmp     cx, 10
        ja      .fail
        mov     al, [es:10h]
        xor     ah, ah
        mul     cx
        add     ax, [ram.bpb_fat]
        mov     [ram.bpb_root], ax
        mov     ax, [es:11h]
        add     ax, 15
        mov     cl, 4
        shr     ax, cl
        mov     [ram.bpb_rootsecs], ax
        add     ax, [ram.bpb_root]
        mov     [ram.bpb_data], ax

        ; The first FAT, after the 512-byte buffer
        mov     cx, [es:16h]
        mov     ax, [ram.bpb_fat]
        mov     di, [ram.scratch]
        add     di, SECTOR / 16
.fat:   xor     bx, bx
        call    cfg_read
        jc      .fail
        inc     ax
        add     di, SECTOR / 16
        loop    .fat

        ; The root directory, a sector at a time
        mov     ax, [ram.bpb_root]
        mov     dx, [ram.bpb_rootsecs]
.dir:   or      dx, dx
        jz      .fail
        mov     di, [ram.scratch]
        xor     bx, bx
        call    cfg_read
        jc      .fail
        push    ds
        push    ax
        mov     es, [ram.scratch]
        xor     di, di
        push    cs
        pop     ds
.entry: cmp     byte [es:di], 0
        je      .end_dir
        push    di
        mov     si, cfg_name
        mov     cx, 11
        repe    cmpsb
        pop     di
        je      .found
        add     di, 32
        cmp     di, SECTOR
        jb      .entry
        pop     ax
        pop     ds
        inc     ax
        dec     dx
        jmp     .dir
.end_dir:
        pop     ax
        pop     ds
        jmp     .fail
.found: pop     ax
        pop     ds
        mov     ax, [es:di + 1Ah]
        mov     [ram.cluster], ax
        mov     ax, [es:di + 1Ch]
        mov     [ram.ld_left], ax
        mov     ax, [es:di + 1Eh]
        mov     [ram.ld_left + 2], ax

        ; The file, cluster by cluster, to LOAD_SEG
        mov     word [ram.ld_seg], LOAD_SEG
.clus:  mov     ax, [ram.cluster]
        cmp     ax, 2
        jb      .loaded
        cmp     ax, 0FF0h
        jae     .loaded
        sub     ax, 2
        mov     cl, [ram.bpb_spc]
        xor     ch, ch
        mul     cx
        add     ax, [ram.bpb_data]
.sect:  mov     bx, [ram.ld_left]
        or      bx, [ram.ld_left + 2]
        jz      .loaded
        mov     di, [ram.ld_seg]
        xor     bx, bx
        call    cfg_read
        jc      .fail
        add     word [ram.ld_seg], SECTOR / 16
        sub     word [ram.ld_left], SECTOR
        sbb     word [ram.ld_left + 2], 0
        jnc     .more
        mov     word [ram.ld_left], 0
        mov     word [ram.ld_left + 2], 0
.more:  inc     ax
        loop    .sect
        call    fat12_next
        jmp     .clus

.loaded:
        mov     byte [ram.busy], 0
        jmp     cfg_start
.fail:  mov     byte [ram.busy], 0
        stc
        ret

; One sector, LBA AX of the CONFIG disk, to DI:BX. CF set on failure.
cfg_read:
        call    fc_reset
        mov     byte [ram.fc_dev], DEV_DISK
        mov     byte [ram.fc_cmd], CMD_DISK_READ
        mov     byte [ram.fc_fields], FIELD_C1234
        mov     [ram.fc_aux], ax
        mov     [ram.fc_reply], bx
        mov     [ram.fc_reply + 2], di
        mov     word [ram.fc_rmax], SECTOR
        call    fuji_call
        jc      .done
        cmp     word [ram.fc_rlen], SECTOR
        je      .done
        stc
.done:  ret

; The next cluster after [ram.cluster], from the FAT in the scratch area.
fat12_next:
        push    ax
        push    bx
        push    es
        mov     ax, [ram.scratch]
        add     ax, SECTOR / 16
        mov     es, ax
        mov     bx, [ram.cluster]
        mov     ax, bx
        shr     bx, 1
        add     bx, ax                          ; cluster * 3 / 2
        test    al, 1
        mov     ax, [es:bx]
        jz      .even
        mov     cl, 4
        shr     ax, cl
.even:  and     ax, 0FFFh
        mov     [ram.cluster], ax
        pop     es
        pop     bx
        pop     ax
        ret

; Relocates the loaded image, builds its PSP and environment, and jumps in.
cfg_start:
        mov     ax, LOAD_SEG
        mov     es, ax
        cmp     word [es:0], 5A4Dh              ; 'MZ'
        jne     run_config.fail
        mov     bx, [es:8]                      ; header paragraphs
        add     bx, LOAD_SEG                    ; BX = the image's segment
        ; Entry point and stack, before the PSP covers the header
        mov     ax, [es:16h]
        add     ax, bx
        push    ax                              ; CS
        push    word [es:14h]                   ; IP
        mov     ax, [es:0Eh]
        add     ax, bx
        push    ax                              ; SS
        push    word [es:10h]                   ; SP

        mov     cx, [es:6]
        mov     si, [es:18h]
        jcxz    .relocated
.reloc: push    es
        mov     di, [es:si]
        mov     ax, [es:si + 2]
        add     ax, bx
        mov     es, ax
        add     [es:di], bx
        pop     es
        add     si, 4
        loop    .reloc
.relocated:

        ; Environment
        mov     ax, ENV_SEG
        mov     es, ax
        xor     di, di
        push    ds
        push    cs
        pop     ds
        mov     si, cfg_env
        mov     cx, cfg_env_len
        rep     movsb
        pop     ds

        ; PSP
        mov     ax, bx
        sub     ax, 10h
        mov     [ram.psp], ax
        mov     es, ax
        xor     di, di
        mov     cx, 128
        xor     ax, ax
        rep     stosw
        mov     word [es:0], 20CDh              ; INT 20h
        mov     ax, [ram.mem_top]
        mov     [es:2], ax
        mov     word [es:0Ah], T20              ; terminate address
        mov     [es:0Ch], ds
        mov     ax, [ram.psp]
        mov     [es:16h], ax                    ; parent: itself
        mov     word [es:18h], 0101h            ; handles: CON CON CON AUX PRN
        mov     word [es:1Ah], 0201h
        mov     di, 1Ch
        mov     cx, 15
        mov     al, 0FFh
        rep     stosb
        mov     word [es:2Ch], ENV_SEG
        mov     word [es:32h], 20
        mov     word [es:34h], 18h
        mov     ax, [ram.psp]
        mov     [es:36h], ax
        mov     word [es:50h], 21CDh            ; INT 21h; RETF
        mov     byte [es:52h], 0CBh
        mov     byte [es:81h], 0Dh

        mov     ax, [ram.mem_top]
        mov     [ram.mem_end], ax
        mov     word [ram.dta], 80h
        mov     ax, [ram.psp]
        mov     [ram.dta + 2], ax
        mov     byte [ram.unk21], 0

        ; Vectors a program expects DOS to have set
        xor     ax, ax
        mov     es, ax
        cli
        mov     word [es:21h * 4], T21
        mov     [es:21h * 4 + 2], ds
        mov     word [es:20h * 4], T20
        mov     [es:20h * 4 + 2], ds
        mov     word [es:22h * 4], T20
        mov     [es:22h * 4 + 2], ds
        mov     word [es:23h * 4], TIRET
        mov     [es:23h * 4 + 2], ds
        mov     word [es:24h * 4], TIRET
        mov     [es:24h * 4 + 2], ds
        mov     word [es:28h * 4], TIRET
        mov     [es:28h * 4 + 2], ds
        mov     word [es:2Fh * 4], TIRET
        mov     [es:2Fh * 4 + 2], ds

        call    install_f5
        call    reset_video
        mov     byte [ram.depth], 0
        pop     cx                              ; SP
        pop     dx                              ; SS
        pop     bx                              ; IP
        pop     ax                              ; CS
        mov     ss, dx
        mov     sp, cx
        sti
        push    ax
        push    bx
        mov     ax, [ram.psp]
        mov     ds, ax
        mov     es, ax
        xor     ax, ax
        retf

; ---------------------------------------------------------------------------
; INT 21h for CONFIG.EXE. DS = RAM block; caller_ds has the caller's. Unknown
; calls fail with AX=1 and the first is kept in unk21.

int21:
        sti
        cld
        push    bp
        mov     bp, sp
        cmp     ah, 00h
        je      .exit
        cmp     ah, 4Ch
        je      .exit
        cmp     ah, 01h
        je      .getche
        cmp     ah, 02h
        je      .putch
        cmp     ah, 06h
        je      .rawio
        cmp     ah, 07h
        je      .getch
        cmp     ah, 08h
        je      .getch
        cmp     ah, 09h
        je      .puts
        cmp     ah, 0Bh
        je      .kbhit
        cmp     ah, 0Ch
        je      .flushkb
        cmp     ah, 0Dh
        je      .good
        cmp     ah, 0Eh
        je      .setdrive
        cmp     ah, 19h
        je      .getdrive
        cmp     ah, 1Ah
        je      .setdta
        cmp     ah, 25h
        je      .setvec
        cmp     ah, 2Ah
        je      .date
        cmp     ah, 2Ch
        je      .time
        cmp     ah, 2Fh
        je      .getdta
        cmp     ah, 30h
        je      .version
        cmp     ah, 33h
        je      .brk
        cmp     ah, 35h
        je      .getvec
        cmp     ah, 3Bh
        je      .ok0
        cmp     ah, 3Eh
        je      .ok0
        cmp     ah, 3Fh
        je      .read
        cmp     ah, 40h
        je      .write
        cmp     ah, 44h
        je      .ioctl
        cmp     ah, 47h
        je      .getcwd
        cmp     ah, 48h
        je      .alloc
        cmp     ah, 49h
        je      .ok0
        cmp     ah, 4Ah
        je      .resize
        cmp     ah, 4Dh
        je      .ok0
        cmp     ah, 50h
        je      .good
        cmp     ah, 51h
        je      .getpsp
        cmp     ah, 62h
        je      .getpsp
        cmp     ah, 58h
        je      .ok0
        cmp     ah, 3Ch
        je      .nofile
        cmp     ah, 3Dh
        je      .nofile
        cmp     ah, 4Bh
        je      .nofile
        cmp     ah, 4Eh
        je      .nofile
        cmp     byte [ram.unk21], 0
        jne     .bad
        mov     [ram.unk21], ah
.bad:   mov     ax, 1
.err:   stc
        pop     bp
        retf
.nofile:
        mov     ax, 2
        jmp     .err
.ok0:   xor     ax, ax
.good:  clc
        pop     bp
        retf

.exit:  ; CONFIG is done: boot slot 1 from here. A reboot would lose the card's
        ; BOOT flag on a board that resets the ISA bus (the Pentium's), and the
        ; BIOS would boot the hard disk.
        cli
        mov     ax, ds                                  ; the stack is the RAM block's
        mov     ss, ax
        mov     sp, STACK_TOP
        sti                                             ; depth stays 1: a timer tick here must not reset SP
        mov     word [ram.old_ss], 0                    ; a local boot uses 0:7C00
        mov     word [ram.old_sp], 7C00h
        mov     byte [ram.boot], BOOT_SLOT
        call    reset_video
        jmp     int19.slot

.getche:
        xor     ah, ah
        int     16h
        push    ax
        call    tty
        pop     ax
        mov     ah, 01h
        jmp     .good
.getch: mov     dl, ah
        xor     ah, ah
        int     16h
        mov     ah, dl
        jmp     .good
.putch: mov     al, dl
        call    tty
        jmp     .good
.rawio: cmp     dl, 0FFh
        jne     .putch
        mov     ah, 01h
        int     16h
        jz      .rawnone
        xor     ah, ah
        int     16h
        mov     ah, 06h
        cmp     ah, 0
        clc
        pop     bp
        retf                                    ; ZF clear: a key
.rawnone:
        xor     al, al
        mov     ah, 06h
        clc
        pop     bp
        retf                                    ; ZF set: none
.puts:  push    es
        push    si
        call    caller_ds
        mov     es, ax
        mov     si, dx
.puts1: mov     al, [es:si]
        cmp     al, '$'
        je      .puts2
        call    tty
        inc     si
        jmp     .puts1
.puts2: pop     si
        pop     es
        mov     al, '$'
        jmp     .good
.kbhit: mov     ah, 01h
        int     16h
        mov     al, 0
        jz      .kb0
        mov     al, 0FFh
.kb0:   mov     ah, 0Bh
        jmp     .good
.flushkb:
        push    ax
.fl1:   mov     ah, 01h
        int     16h
        jz      .fl2
        xor     ah, ah
        int     16h
        jmp     .fl1
.fl2:   pop     ax
        mov     ah, al
        cmp     ah, 01h
        je      .getche
        cmp     ah, 06h
        je      .rawio
        cmp     ah, 07h
        je      .getch
        cmp     ah, 08h
        je      .getch
        jmp     .good
.setdrive:
        mov     al, 2
        jmp     .good
.getdrive:
        xor     al, al
        jmp     .good
.setdta:
        mov     [ram.dta], dx
        call    caller_ds
        mov     [ram.dta + 2], ax
        jmp     .good
.getdta:
        les     bx, [ram.dta]
        jmp     .good
.setvec:
        push    es
        push    bx
        xor     bx, bx
        mov     es, bx
        mov     bl, al
        shl     bx, 1
        shl     bx, 1
        cli
        mov     [es:bx], dx
        push    ax
        call    caller_ds
        mov     [es:bx + 2], ax
        pop     ax
        sti
        mov     dx, [es:bx]
        pop     bx
        pop     es
        jmp     .good
.getvec:
        push    si
        xor     bx, bx
        mov     es, bx
        mov     bl, al
        shl     bx, 1
        shl     bx, 1
        les     bx, [es:bx]
        pop     si
        jmp     .good
.date:  mov     cx, 1980
        mov     dx, 0101h
        mov     al, 2
        jmp     .good
.time:  xor     cx, cx
        xor     dx, dx
        jmp     .good
.version:
        mov     ax, 0A03h                       ; 3.10: older than INT 2Fh 0803h
        xor     bx, bx
        xor     cx, cx
        jmp     .good
.brk:   xor     dl, dl
        jmp     .good
.read:  xor     ax, ax                          ; end of file
        jmp     .good
.write: cmp     bx, 2
        ja      .badhandle
        cmp     bx, 1
        jb      .badhandle
        push    es
        push    si
        push    cx
        push    ax
        call    caller_ds
        mov     es, ax
        pop     ax
        mov     si, dx
        jcxz    .wr2
.wr1:   mov     al, [es:si]
        call    tty
        inc     si
        loop    .wr1
.wr2:   pop     cx
        pop     si
        pop     es
        mov     ax, cx
        jmp     .good
.badhandle:
        mov     ax, 6
        jmp     .err
.ioctl: cmp     al, 00h
        jne     .ioctl1
        cmp     bx, 4
        ja      .badhandle
        mov     dx, 80D3h                       ; a console character device
        jmp     .good
.ioctl1:
        cmp     al, 01h
        je      .good
        mov     ax, 1
        jmp     .err
.getcwd:
        push    es
        push    ax
        call    caller_ds
        mov     es, ax
        pop     ax
        mov     byte [es:si], 0
        pop     es
        mov     ax, 0100h
        jmp     .good
.getpsp:
        mov     bx, [ram.psp]
        jmp     .good
.alloc: mov     ax, [ram.mem_end]
        add     ax, bx
        jc      .nomem
        cmp     ax, [ram.mem_top]
        ja      .nomem
        xchg    ax, [ram.mem_end]
        jmp     .good
.nomem: mov     bx, [ram.mem_top]
        sub     bx, [ram.mem_end]
        mov     ax, 8
        jmp     .err
.resize:
        push    ax
        mov     ax, es
        add     ax, bx
        jc      .resize_no
        cmp     ax, [ram.mem_top]
        ja      .resize_no
        mov     [ram.mem_end], ax
        pop     ax
        jmp     .good
.resize_no:
        pop     ax
        mov     bx, [ram.mem_top]
        mov     ax, es
        sub     bx, ax
        mov     ax, 8
        jmp     .err

; AX = the DS the caller of the current vector had: the word the
; trampoline pushed on the caller's stack.
caller_ds:
        push    bx
        push    es
        mov     es, [ram.old_ss]
        mov     bx, [ram.old_sp]
        mov     ax, [es:bx]
        pop     es
        pop     bx
        ret

; AL to the screen through the BIOS.
tty:    push    ax
        push    bx
        mov     ah, 0Eh
        mov     bx, 0007h
        int     10h
        pop     bx
        pop     ax
        ret

; ---------------------------------------------------------------------------

msg_banner      db      'FujiNet ISA ROM ', '0' + ROM_VERSION, 0
msg_io          db      '  I/O ', 0
msg_rom         db      'h  ROM ', 0
msg_h           db      'h', 0
msg_pcjr        db      '  PCjr', 0
msg_crlf        db      13, 10, 0
msg_prompt      db      'Press SPACE for CONFIG', 0
msg_slot        db      'Booting FujiNet slot 1 (ESC: local disks)', 0
msg_wait        db      'Waiting for FujiNet...', 0
msg_nolink      db      ' no answer', 13, 10, 0
msg_noboot      db      'FujiNet disk is not bootable', 13, 10, 0
msg_nocfg       db      'No CONFIG.EXE on the CONFIG disk', 13, 10, 0
cfg_name        db      'CONFIG  EXE'
cfg_env         db      'COMSPEC=A:\COMMAND.COM', 0, 0, 1, 0, 'A:\CONFIG.EXE', 0
cfg_env_len     equ     $ - cfg_env

        times   ROM_SIZE - 1 - ($ - $$) db 0FFh
        db      0                               ; checksum, set by romsum.py
