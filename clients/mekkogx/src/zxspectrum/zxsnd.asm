; zxsnd.asm -- the sound's chip work (sound.c): the AY's registers, and the
; frame interrupt's part (snd_frame: isr.asm calls it each frame).
;
; The AY (128K, +2, +2A, +3): a register chosen at FFFDh, written at BFFDh,
; read at FFFDh. Channel A plays every effect; the mixer has tone A only,
; its I/O bits (6, 7) left as they were found.
;
; The beeper (bit 4 of port FEh; the border's bits black, MIC off): a burst
; of snd_c half cycles each frame the tone sounds, and the tone on while
; the game waits for the next frame (zx_beep_wait, plat.c's frame_wait); a
; half cycle is 26 snd_hk + 142 T-states in both.

        SECTION code_user

        PUBLIC  _ay_tone, _ay_quiet, _ay_detect, _snd_frame, _zx_beep_wait
        EXTERN  _snd_f, _snd_nf, _snd_p2, _snd_hk, _snd_c, _snd_hk2, _snd_c2, _zx_ay
        EXTERN  _frame_count

        defc    AY_SEL = $FFFD
        defc    AY_DATA = $BFFD

; ay_w: register A gets E (changes BC)
ay_w:   ld      bc,AY_SEL
        out     (c),a
        ld      b,AY_DATA / 256
        out     (c),e
        ret

; void ay_tone(uint16_t n, uint8_t vol): channel A at divisor n, volume vol
_ay_tone:
        ld      hl,2
        add     hl,sp
        ld      e,(hl)
        inc     hl
        ld      d,(hl)          ; n
        inc     hl
        ld      a,(hl)          ; vol
        push    af
        push    de
        ld      a,0
        call    ay_w            ; fine
        pop     de
        ld      e,d
        ld      a,1
        call    ay_w            ; coarse
        ld      a,(mixer)
        ld      e,a
        ld      a,7
        call    ay_w
        pop     af
        ld      e,a
        ld      a,8
        jr      ay_w

; void ay_quiet(void): channel A's volume 0
_ay_quiet:
        ld      e,0
        ld      a,8
        jr      ay_w

; uint8_t ay_detect(void): 1 if register 0 reads back what was written
; (twice: a 48K's floating bus could pass once); the mixer's I/O bits kept
_ay_detect:
        ld      e,$55
        call    ad_try
        jr      nz,ad_no
        ld      e,$AA
        call    ad_try
        jr      nz,ad_no
        ld      a,7
        ld      bc,AY_SEL
        out     (c),a
        in      a,(c)
        and     $C0
        or      $3E             ; tone A only
        ld      (mixer),a
        ld      l,1
        ret
ad_no:  ld      l,0
        ret
ad_try: xor     a
        call    ay_w
        xor     a
        ld      b,AY_SEL / 256
        out     (c),a
        in      a,(c)
        cp      e
        ret

; void snd_frame(void): the frame interrupt's (any register may change).
; The tone's frames run out, then the second tone (if any) starts, then
; quiet; on the beeper each of its frames is a burst.
_snd_frame:
        ld      a,(_snd_f)
        or      a
        ret     z               ; nothing sounding (or snd_play at work)
        ld      a,(_zx_ay)
        or      a
        call    z,burst
        ld      hl,_snd_f
        dec     (hl)
        ret     nz
        ld      a,(_snd_nf)
        or      a
        jr      z,sf_quiet
        ld      (hl),a          ; the second tone's frames
        xor     a
        ld      (_snd_nf),a
        ld      a,(_zx_ay)
        or      a
        jr      z,sf_beep2
        ld      de,(_snd_p2)
        xor     a
        call    ay_w
        ld      e,d
        ld      a,1
        jp      ay_w
sf_beep2:
        ld      hl,(_snd_hk2)
        ld      (_snd_hk),hl
        ld      a,(_snd_c2)
        ld      (_snd_c),a
        ret
sf_quiet:
        ld      a,(_zx_ay)
        or      a
        jr      nz,_ay_quiet
        xor     a               ; (the speaker off, the border black)
        ld      (spk),a
        out     ($FE),a
        ret

; burst: snd_c half cycles of the beeper, each 26 snd_hk + 142 T-states, as
; zx_beep_wait's (the padding keeps the two the same note)
burst:  ld      a,(_snd_c)
        ld      e,a
bu_l:   call    half            ; 107 + 26 snd_hk
        ld      a,(spk)         ; 13 (padding)
        ld      a,(spk)         ; 13
        nop                     ; 4
        nop                     ; 4
        dec     e               ; 4
        jr      nz,bu_l         ; 12
        ret

; half: the speaker over, then half a cycle's wait: 91 + 26 snd_hk T-states
; with the call (changes A, BC)
half:   ld      a,(spk)         ; 13
        xor     $10             ; 7
        ld      (spk),a         ; 13
        out     ($FE),a         ; 11
        ld      bc,(_snd_hk)    ; 20
hf_d:   dec     bc              ; 6
        ld      a,b             ; 4
        or      c               ; 4
        jr      nz,hf_d         ; 12
        ret                     ; 10 (and the call's 17)

; void zx_beep_wait(void): the beeper's tone on while frame_count stays as it
; is and a tone sounds (plat.c's frame_wait)
_zx_beep_wait:
        ld      a,(_frame_count)
        ld      e,a
bw_l:   ld      a,(_snd_f)         ; 13
        or      a               ; 4
        ret     z               ; 5
        call    half            ; 91 + 26 snd_hk
        ld      a,(_frame_count) ; 13
        cp      e               ; 4
        jr      z,bw_l          ; 12: 142 + 26 snd_hk a half cycle
        ret

        SECTION bss_user
mixer:          defs    1
spk:            defs    1
