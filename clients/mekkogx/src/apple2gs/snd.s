; snd.s -- the IIgs's sound (sound.h): its Ensoniq chip, a voice an
; oscillator. An effect has two (0 and 1), a soft one (a footstep, the time
; bar's tick) another two, and those are only heard when no effect plays.
; What they play is gen/apple2gs/gssnd.s (tools/apple2gs/mksnd.py has the
; steps' format); the clock's tick (gslow.s) moves each voice's volume and
; pitch on every sixtieth. (FujiBlast's, less its music.)
;
; The chip is behind the sound GLU: $C03C its control (bit 7 busy, bit 6
; its memory rather than its registers, bit 5 the address moves on, 0-3 the
; volume), $C03D the data, $C03E and $C03F the address. Its memory holds
; the five waves of 256 bytes, then 2K of noise.
;
        .setcpu "65816"
        .export _snd_init, _snd_play, _snd_stop, _snd_toggle_mute, _snd_tick, snd_frame
        .export _snd_muted, s_left, s_lo, s_hi      ; (for tools/gsrig)
        .import snd_waves, fx_a_lo, fx_a_hi, fx_b_lo, fx_b_hi
        .import in_wave, in_vol, in_dvol, in_dlo, in_dhi, freq_lo, freq_hi

CTL     := $C03C
DATA    := $C03D
ADRL    := $C03E
ADRH    := $C03F
SYSVOL  := $E100CA              ; the control panel's volume

VOICES  = 4
SOFT    = 2                     ; the soft ones' first voice
STEP    = 9                     ; sound.h's SND_STEP: soft from there up
NOISE   = 5                     ; its number among the waves,
NPAGE   = 8                     ; and page in the chip's memory

        .zeropage
sptr:   .res 2                  ; a step

        .bss
s_lo:   .res VOICES             ; a voice's next step (s_hi 0: silent)
s_hi:   .res VOICES
s_left: .res VOICES             ; sixtieths left of this one
v_vol:  .res VOICES
v_dvol: .res VOICES
v_flo:  .res VOICES
v_fhi:  .res VOICES
v_dlo:  .res VOICES
v_dhi:  .res VOICES
voice:  .res 1
keeps:  .res 1                  ; the wave isn't begun again
wavenum: .res 1
random: .res 2
_snd_muted: .res 1

        .data
level:  .byte   $0F

        .segment "LOWCODE"
        .a8
        .i8

; the chip's register X takes A
put:    bit     CTL
        bmi     put
        stx     ADRL
        sta     DATA
        rts

; void snd_init(void): the waves into its memory, every oscillator halted
.proc   _snd_init
        lda     f:SYSVOL
        and     #$0F
        sta     level
        jsr     regs
        ldx     #$A0            ; all 32 halted
        lda     #1
:       jsr     put
        inx
        cpx     #$C0
        bne     :-
        ldx     #$E1            ; all 32 enabled: 26320 samples a second
        lda     #$3E
        jsr     put
:       bit     CTL
        bmi     :-
        lda     level
        ora     #$60            ; its memory, moving on
        sta     CTL
        lda     #0
        sta     ADRL
        sta     ADRH
        lda     #<snd_waves
        sta     sptr
        lda     #>snd_waves
        sta     sptr+1
        ldx     #NOISE
        ldy     #0
@wave:  lda     (sptr),y
        jsr     store
        iny
        bne     @wave
        inc     sptr+1
        dex
        bne     @wave
        bit     CTL
        bmi     *-3
        lda     #NPAGE
        sta     ADRH
        lda     #0
        sta     ADRL
        lda     #$E1            ; the noise: a 16-bit shift register's bytes
        sta     random
        sta     random+1
        ldx     #8
        ldy     #0
@noise: lda     random+1
        lsr
        ror     random
        bcc     :+
        eor     #$B4
:       sta     random+1
        eor     random
        bne     :+
        lda     #1              ; (a 0 would stop it)
:       jsr     store
        iny
        bne     @noise
        dex
        bne     @noise
        jsr     regs
        jmp     _snd_stop
store:  bit     CTL
        bmi     store
        sta     DATA
        rts
regs:   bit     CTL
        bmi     regs
        lda     level           ; its registers, one at a time
        sta     CTL
        lda     #0
        sta     ADRH
        rts
.endproc

; void snd_stop(void): silence
.proc   _snd_stop
        ldy     #VOICES-1
:       jsr     hush
        dey
        bpl     :-
        rts
.endproc
; voice Y silent
hush:   lda     #0
        sta     s_hi,y
        tya
        ora     #$40
        tax
        lda     #0
        jsr     put
        tya
        ora     #$A0
        tax
        lda     #1
        jmp     put

; void __fastcall__ snd_play(uint8_t id): an effect. A soft one never cuts
; another sound, only its own kind.
.proc   _snd_play
        ldx     _snd_muted
        bne     out
        tax
        ldy     #0
        cpx     #STEP
        bcc     :+
        lda     s_hi
        ora     s_hi+1
        bne     out
        ldy     #SOFT
:       lda     #0              ; (silent while it changes)
        sta     s_hi,y
        sta     s_hi+1,y
        sta     s_left,y
        sta     s_left+1,y
        lda     fx_a_lo,x
        sta     s_lo,y
        lda     fx_b_lo,x
        sta     s_lo+1,y
        lda     fx_a_hi,x
        sta     s_hi,y
        lda     fx_b_hi,x
        sta     s_hi+1,y
out:    rts
.endproc

; void snd_toggle_mute(void)
.proc   _snd_toggle_mute
        lda     _snd_muted
        eor     #1
        sta     _snd_muted
        jmp     _snd_stop
.endproc

; void snd_tick(void): the clock does it
_snd_tick:
        rts

; a sixtieth has passed
.proc   snd_frame
        ldy     #VOICES-1
@voice: lda     s_hi,y
        beq     @next
        tyx
        lda     s_left,x
        beq     @load
        dec     s_left,x
        beq     @load
        lda     v_dvol,x        ; the volume on, from 0 to 255
        beq     @tone
        bmi     @down
        clc
        adc     v_vol,x
        bcc     @vol
        lda     #$FF
        bra     @vol
@down:  clc
        adc     v_vol,x
        bcs     @vol
        lda     #0
@vol:   sta     v_vol,x
        jsr     loud
        tyx
@tone:  lda     v_dlo,x
        ora     v_dhi,x
        beq     @next
        lda     v_flo,x
        clc
        adc     v_dlo,x
        sta     v_flo,x
        lda     v_fhi,x
        adc     v_dhi,x
        sta     v_fhi,x
        jsr     tone
@next:  dey
        bpl     @voice
        rts
@load:  jsr     load
        bra     @next
.endproc

; voice Y's pitch to the chip, and its volume
tone:   tya
        tax
        lda     v_flo,y
        jsr     put
        txa
        ora     #$20
        tax
        lda     v_fhi,y
        jmp     put
loud:   tya
        ora     #$40
        tax
        lda     v_vol,y
        jmp     put

; voice Y's next step begins
load:   sty     voice
        tyx
        lda     s_lo,x
        sta     sptr
        lda     s_hi,x
        sta     sptr+1
        lda     (sptr)
        beq     @end
        and     #$7F
        sta     s_left,x
        lda     (sptr)
        and     #$80
        sta     keeps
        ldy     #2
        lda     (sptr),y
        tay
        lda     freq_lo,y
        sta     v_flo,x
        lda     freq_hi,y
        sta     v_fhi,x
        ldy     #1
        lda     (sptr),y
        tay
        lda     in_wave,y
        sta     wavenum
        lda     in_vol,y
        sta     v_vol,x
        lda     in_dvol,y
        sta     v_dvol,x
        lda     in_dlo,y
        sta     v_dlo,x
        lda     in_dhi,y
        sta     v_dhi,x
        lda     sptr
        clc
        adc     #3
        sta     s_lo,x
        lda     sptr+1
        adc     #0
        sta     s_hi,x
        ldy     voice
        lda     keeps
        beq     fresh
        jsr     loud
        jmp     tone
@end:   ldy     voice
        jmp     hush

; the wave from its start: halted while it changes
fresh:  tya
        ora     #$A0
        tax
        lda     #1
        jsr     put
        jsr     loud
        jsr     tone
        lda     wavenum
        cmp     #NOISE
        php
        bne     :+
        lda     #NPAGE
:       pha
        tya
        ora     #$80
        tax
        pla
        jsr     put             ; the wave's page: its number, or the noise's
        tya
        ora     #$C0
        tax
        lda     #0              ; 256 bytes
        plp
        bne     :+
        lda     #$1B            ; the noise's 2K, a byte at the same pace
:       jsr     put
        tya
        ora     #$A0
        tax
        lda     #0              ; running
        jmp     put
