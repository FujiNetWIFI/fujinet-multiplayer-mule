; isr.asm -- the ZX Spectrum's frame interrupt (zx.h).
;
; IM 2: the table at FE00h-FF00h (257 bytes of FDh) sends every interrupt
; to FDFDh, a JP to isr. The stack starts under it (REGISTER_SP FDFCh in
; tools/zx/build.mk). The window is in by then, so the ROM's 0038h (the
; card's slot 0 now) is never used.
;
; Each frame: zx_frames counted (the rigs' guard), the clock in 60ths of a
; second (frame_count: every fifth 50th counts twice, as on a PAL Master
; System), the keys read (keys.asm's kb_frame) and the sound's frame
; (sound.c's snd_frame).

        SECTION code_user

        PUBLIC  _zx_isr_init, _zx_frames
        EXTERN  _frame_count, kb_frame, _snd_frame

        defc    TABLE = $FE00
        defc    VECTOR = $FDFD

; void zx_isr_init(void): the table, the JP, IM 2, interrupts on
_zx_isr_init:
        di
        ld      hl,TABLE
        ld      de,TABLE+1
        ld      bc,256
        ld      (hl),VECTOR & 255
        ldir
        ld      a,$C3                   ; JP isr
        ld      (VECTOR),a
        ld      hl,isr
        ld      (VECTOR+1),hl
        ld      a,5
        ld      (hz50),a
        ld      a,TABLE / 256
        ld      i,a
        im      2
        ei
        ret

isr:
        push    af
        push    bc
        push    de
        push    hl
        ex      af,af'
        exx
        push    af
        push    bc
        push    de
        push    hl
        push    ix
        push    iy
        ld      hl,_zx_frames
        inc     (hl)
        ld      hl,(_frame_count)
        inc     hl
        ld      a,(hz50)
        dec     a
        jr      nz,is_5
        inc     hl                      ; the fifth 50th: two 60ths
        ld      a,5
is_5:   ld      (hz50),a
        ld      (_frame_count),hl
        call    kb_frame                ; (keys.asm: the keys, every frame)
        call    _snd_frame              ; (sound.c: the effect's frame)
        pop     iy
        pop     ix
        pop     hl
        pop     de
        pop     bc
        pop     af
        exx
        ex      af,af'
        pop     hl
        pop     de
        pop     bc
        pop     af
        ei
        reti

        SECTION bss_user
_zx_frames:     defs    1
hz50:           defs    1
