; zxboot.asm -- the ZX Spectrum's boot and the FujiNet card's window (zx.h).
;
; The tape (tools/zx/mktap.py) is a BASIC loader, the program, then the
; blobs: each overlay, the art and the strings, cut into 4K blocks. The
; program loads each block with the ROM's LD-BYTES (zx_load_block: the card
; or the emulator serves the tape's blocks at once) and copies it into a
; card RAM page (zx_card_put). Then the window goes in for good: nothing
; calls the ROM again.
;
; The card: zx_model (what it found) and zx_reset_config (back to CONFIG),
; through its mailbox (fujinet-firmware pico/zxspectrum/firmware/include/
; fuji_mailbox.h), as FujiBarrage and the lobby have them.
;
; zsdcc's calls: arguments pushed right to left, a byte as one byte; the
; result in L; IX and IY kept.

        SECTION code_user

        PUBLIC  _zx_load_block, _zx_card_put, _zx_model, _zx_card_there
        PUBLIC  _zx_reset_config, _zx_win2, _zx_win_mail

        defc    PORT_PAGE_A = $283B
        defc    PORT_PAGE_B = $293B
        defc    PORT_CONTROL = $2A3B
        defc    PAGE_MAILBOX = $48
        defc    MB_MAGIC0 = $2409       ; 'F'
        defc    MB_MAGIC1 = $240A       ; 'N'
        defc    MB_MODEL = $2420        ; the mailbox's FN_R_MODEL (fuji_mailbox.h)
        defc    MB_CMD_SEQ = $2423      ; FN_R_CMD_SEQ: a card command's sequence, when done
        defc    MB_REGS = $2500         ; the platform registers
        defc    REG_CARD_ARG = $14
        defc    REG_CARD_CMD = $1C
        defc    REG_CARD_SEQ = $1D
        defc    CMD_RESET = 1
        defc    RESET_CONFIG = 1
        defc    STS_ID = $A0            ; set in the status of a card that is there
        defc    LD_BYTES = $0556

; uint8_t zx_load_block(void *to, uint16_t len): the tape's next data block
; (flag FFh), with the ROM in (as at boot): 1 if it loaded. The ROM's
; interrupt runs while it loads, so IY is the system variables' for it.
_zx_load_block:
        ld      hl,2
        add     hl,sp
        ld      c,(hl)
        inc     hl
        ld      b,(hl)          ; to
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)          ; len
        push    ix
        push    iy
        push    bc
        pop     ix
        ld      iy,$5C3A
        ld      a,$FF
        scf
        call    LD_BYTES
        di
        pop     iy
        pop     ix
        ld      l,0
        ret     nc
        inc     l
        ret

; void zx_card_put(uint8_t page, const void *from): 4K into card RAM page
; through slot 1 (the window as it was after)
_zx_card_put:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)          ; page
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)          ; from
        ld      bc,PORT_PAGE_A
        out     (c),a
        ld      bc,PORT_CONTROL
        in      a,(c)
        and     1
        push    af              ; was the window in?
        ld      a,1
        out     (c),a
        ex      de,hl
        ld      de,$1000
        ld      bc,$1000
        ldir
        pop     af
        ld      bc,PORT_CONTROL
        out     (c),a
        ret

; void zx_win2(uint8_t page) __z88dk_fastcall: page L in slot 1, L + 1 in
; slot 2 (the window is in: plat_init put it in for good)
_zx_win2:
        ld      a,l
        ld      bc,PORT_PAGE_A
        out     (c),a
        inc     a
        ld      b,PORT_PAGE_B / 256
        out     (c),a
        ret

; void zx_win_mail(void): the mailbox back in slot 2
_zx_win_mail:
        ld      a,PAGE_MAILBOX
        ld      bc,PORT_PAGE_B
        out     (c),a
        ret

; mb_in: the mailbox in slot 2 with the window in; E whether the window was
; in (keeps HL)
mb_in:  ld      a,PAGE_MAILBOX
        ld      bc,PORT_PAGE_B
        out     (c),a
        ld      bc,PORT_CONTROL
        in      a,(c)
        and     1
        ld      e,a
        ld      a,1
        out     (c),a
        ret

; uint8_t zx_model(void): the model the card found (ZX_MODEL_*: 1 a 48K, 2 a
; 128K or +2, 3 a +2A or +3), the window as it was after
_zx_model:
        call    mb_in
        ld      a,(MB_MODEL)
        ld      l,a
        ld      a,e
        out     (c),a
        ret

; uint8_t zx_card_there(void): 1 if the card's status port says it is
; there and its mailbox has its mark ("FN"), the window as it was after
_zx_card_there:
        ld      bc,PORT_CONTROL
        in      a,(c)
        and     STS_ID
        cp      STS_ID
        ld      l,0
        ret     nz
        call    mb_in
        ld      l,0
        ld      a,(MB_MAGIC0)
        cp      'F'
        jr      nz,ct_x
        ld      a,(MB_MAGIC1)
        cp      'N'
        jr      nz,ct_x
        inc     l
ct_x:   ld      a,e
        out     (c),a
        ret

; void zx_reset_config(void): the card resets the Spectrum into CONFIG (a
; command: its arguments, the command, then a new sequence number); back only
; if the card never answers
_zx_reset_config:
        call    mb_in
        ld      a,(MB_CMD_SEQ)
        inc     a
        ld      d,a
        ld      a,RESET_CONFIG
        ld      (MB_REGS+REG_CARD_ARG),a
        ld      a,CMD_RESET
        ld      (MB_REGS+REG_CARD_CMD),a
        ld      a,d
        ld      (MB_REGS+REG_CARD_SEQ),a
        ld      hl,0
rc_l:   ld      a,(MB_CMD_SEQ)
        cp      d
        jr      z,rc_x
        dec     hl
        ld      a,h
        or      l
        jr      nz,rc_l
rc_x:   ld      a,e
        out     (c),a
        ret
