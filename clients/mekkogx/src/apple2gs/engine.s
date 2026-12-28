;
; engine.s -- the IIgs's picture: the 65816 in its native mode, in bank 1
; beside the screen it draws. (The C is in bank 0, in emulation mode; it
; calls with gs_call, gslow.s, and what it hands over is on the direct
; page, gs.inc.) FujiBlast's engine is where this one comes from.
;
; The screen is bank 1's $2000-$9FFF; the hardware copies every write to
; bank $E1, which is what shows, unless the shadow is off. It is off here
; but for the moment things go out: bank 1 is a second copy of the picture
; to work in, and as a blank begins the boxes that changed are stored over
; themselves with the shadow on. Nothing on the screen is ever seen erased.
;
; A sprite is drawn over what it covers, which is kept and put back before
; anything under it changes ("lifted"). frame_wait (plat.c) has the sprites
; put together before the blank and sent out as it begins.
;
; A pixel is four bits, the left of a byte's two high; a byte is one of the
; Atari's colour clocks, so a sprite is always whole bytes. The art
; (tools/apple2gs/mkart.py) is one bit a clock, a colour given as it is
; drawn.
;
        .setcpu "65816"
        .include "gs.inc"

        .import _gs_want
        .import shr_shapedef, shr_parts, shr_font, shr_dots, shr_town, shr_pals, shr_lines

N_BLACK = 1                     ; (tools/mkgfx_shr.py's numbers)
N_RIVER = 11
N_BED   = 12
N_ROCK  = 13
N_CREST = 14

        .segment "B1CODE"
        .a16
        .i16

; native mode, 16-bit registers; the direct page GDP, the data bank 1; X
; the call. It must be the segment's first.
entry:  jsr     (calls,x)
        rtl
calls:  .addr   init, clear, show, compose, outall, fill, dots, text
        .addr   mono, plot, town, overlay

MAXD    = 28                    ; boxes waiting to go out, at most

.macro  A8
        sep     #$20
        .a8
.endmacro
.macro  A16
        rep     #$20
        .a16
.endmacro
.macro  SHADOW which            ; the shadow on (SHON) or off (SHOFF)
        A8
        lda     which
        sta     f:$00C035
        A16
.endmacro

; A = a line's address, from its number
rowad:  sta     T0
        asl
        asl
        clc
        adc     T0              ; 5
        asl
        asl
        asl
        asl
        asl                     ; 160
        clc
        adc     #SCREEN
        rts

; COLW: colour number A in all four pixels
ink:    and     #$0F
        asl
        tax
        lda     fourof,x
        sta     COLW
        rts

; a blank that began meanwhile is counted (keeps X, Y)
vpoll:  A8
        lda     f:$00C046
        and     #$08
        beq     :+
        sta     f:$00C047
        inc     VBLS
:       A16
        rts

; ---- start-up --------------------------------------------------------------
init:   stz     SHOWING
        stz     VBLS
        lda     #$FFFF
        sta     SHSET
        A8
        lda     f:$00C035
        and     #$F7
        sta     SHON
        ora     #$08
        sta     SHOFF
        sta     f:$00C035
        A16
        ; into clear

; ---- a new screen, out of sight ----------------------------------------------
clear:  stz     SHOWING
        stz     LIFTED
        stz     NDIRTY
        ldx     #SLOTS*2-2
:       stz     S_ON,x
        dex
        dex
        bpl     :-
        ldx     #SLOTS*8-8
:       lda     #$00FF          ; (no shape)
        sta     seen,x
        txa
        sec
        sbc     #8
        tax
        bpl     :-
        ldx     #SCREEN
@line:  jsr     vpoll
        ldy     #8
@run:
        .repeat 10, I
        stz     a:I*2,x
        .endrepeat
        txa
        clc
        adc     #20
        tax
        dey
        bne     @run
        cpx     #SCREEN+LINES*LINE_B
        bcc     @line
        rts

; ---- and into sight ------------------------------------------------------------
; The picture out; with another set of palettes the colours go black first,
; and the lines' palettes and the colours come after it.
show:   SHADOW  SHON
        lda     SET
        cmp     SHSET
        beq     :++
        lda     #0
        ldx     #$1FE
:       sta     PALS,x
        dex
        dex
        bpl     :-
:       ldx     #SCREEN
@line:  jsr     vpoll
        ldy     #8
@run:
        .repeat 10, I
        lda     a:I*2,x
        sta     a:I*2,x
        .endrepeat
        txa
        clc
        adc     #20
        tax
        dey
        bne     @run
        cpx     #SCREEN+LINES*LINE_B
        bcc     @line
        lda     SET
        cmp     SHSET
        beq     @shown
        sta     SHSET
        asl                     ; * 200
        asl
        asl
        sta     T0
        asl
        asl
        asl
        sta     T1
        asl
        clc
        adc     T1
        adc     T0
        tax
        ldy     #0
:       lda     f:shr_lines,x
        sta     SCB,y
        inx
        inx
        iny
        iny
        cpy     #LINES
        bne     :-
        lda     SET
        xba
        asl
        tax
        ldy     #0
:       lda     f:shr_pals,x
        sta     PALS,y
        inx
        inx
        iny
        iny
        cpy     #$200
        bne     :-
@shown: SHADOW  SHOFF
        stz     NDIRTY
        lda     #1
        sta     SHOWING
        rts

; ---- the way in and out of a drawing ----------------------------------------------
; Before AX, AY, AW, AH is drawn: over a sprite, the sprites are lifted.
prep:   jsr     vpoll
        lda     SHOWING
        bne     :+
        rts
:       lda     AW              ; (as out will have it: whole words)
        inc
        and     #$FFFE
        sta     T1
        ldx     #SLOTS*2-2
@spr:   lda     S_ON,x
        beq     @next
        lda     S_B,x           ; sprite < rect's end, rect < sprite's end
        sec
        sbc     AX
        bmi     :+
        cmp     T1
        bcs     @next
:       lda     AX
        sec
        sbc     S_B,x
        bmi     :+
        cmp     S_W,x
        bcs     @next
:       lda     S_Y,x
        sec
        sbc     AY
        bmi     :+
        cmp     AH
        bcs     @next
:       lda     AY
        sec
        sbc     S_Y,x
        bmi     @under
        cmp     S_H,x
        bcc     @under
@next:  dex
        dex
        bpl     @spr
        rts
@under: jmp     lift

; After it: the box goes out with the frame's others (outall), so nothing
; that is cleared and drawn again is ever seen half done.
finish: lda     SHOWING
        bne     waits
        rts

; the box AX, AY, AW, AH is to go out
waits:  ldx     NDIRTY
        beq     @room
        dex                     ; (inside the last one: it is going already)
        dex
        lda     AX
        cmp     D_B,x
        bcc     @more
        clc
        adc     AW
        sbc     D_W,x           ; (the carry is clear: one more off)
        cmp     D_B,x
        bpl     @more
        lda     AY
        cmp     D_Y,x
        bcc     @more
        clc
        adc     AH
        sbc     D_H,x
        cmp     D_Y,x
        bpl     @more
        rts
@more:  inx
        inx
@room:
        cpx     #MAXD*2
        bcs     @grow
        lda     AX
        sta     D_B,x
        lda     AW
        sta     D_W,x
        lda     AY
        sta     D_Y,x
        lda     AH
        sta     D_H,x
        inx
        inx
        stx     NDIRTY
        rts
@grow:  dex                     ; no room: the last one takes it in
        dex
        lda     D_B,x
        clc
        adc     D_W,x
        sta     T2
        lda     AX
        clc
        adc     AW
        cmp     T2
        bcs     :+
        lda     T2
:       sta     T2
        lda     AX
        cmp     D_B,x
        bcs     :+
        sta     D_B,x
:       lda     T2
        sec
        sbc     D_B,x
        sta     D_W,x
        lda     D_Y,x
        clc
        adc     D_H,x
        sta     T2
        lda     AY
        clc
        adc     AH
        cmp     T2
        bcs     :+
        lda     T2
:       sta     T2
        lda     AY
        cmp     D_Y,x
        bcs     :+
        sta     D_Y,x
:       lda     T2
        sec
        sbc     D_Y,x
        sta     D_H,x
        rts

; the sprites out of bank 1's picture: what each covers back, the last
; first
lift:   lda     LIFTED
        beq     :+
        rts
:       inc     LIFTED
        ldx     #SLOTS*2-2
@spr:   lda     S_ON,x
        beq     @next
        phx
        lda     S_H,x
        sta     ROWS
        lda     S_W,x
        sta     WW
        ldy     S_AT,x
        lda     S_U,x
        tax
        lda     WW
        cmp     #8
        beq     @eight
        lda     #LINE_B
        sec
        sbc     WW
        sta     T1
@line:  lda     WW
        lsr
        sta     CNT
:       lda     a:0,x
        sta     a:0,y
        inx
        inx
        iny
        iny
        dec     CNT
        bne     :-
        tya
        clc
        adc     T1
        tay
        dec     ROWS
        bne     @line
@on:    plx
@next:  dex
        dex
        bpl     @spr
        rts
@eight:
        .repeat 4, I
        lda     a:I*2,x
        sta     a:I*2,y
        .endrepeat
        txa
        clc
        adc     #8
        tax
        tya
        adc     #LINE_B
        tay
        dec     ROWS
        bne     @eight
        bra     @on

; ---- a rectangle --------------------------------------------------------------
fill:   jsr     prep
        lda     ACOL
        jsr     ink
        jsr     box
        jmp     finish

; AX, AY, AW, AH in COLW (a width may be odd)
box:    lda     AY
        jsr     rowad
        clc
        adc     AX
        sta     DSTP
        lda     AH
        sta     ROWS
        beq     @done
        lda     AW
        beq     @done
@line:  ldx     DSTP
        lda     AW
        lsr
        tay
        lda     COLW
        bcc     :+
        A8                      ; the odd one first
        sta     a:0,x
        A16
        inx
:       cpy     #8
        bcc     @few
:       .repeat 8, I            ; sixteen clocks at a time
        sta     a:I*2,x
        .endrepeat
        pha
        txa
        clc
        adc     #16
        tax
        tya
        sbc     #7              ; (the carry is clear: 8)
        tay
        pla
        cpy     #8
        bcs     :-
@few:   cpy     #0
        beq     @end
:       sta     a:0,x
        inx
        inx
        dey
        bne     :-
@end:   lda     DSTP
        clc
        adc     #LINE_B
        sta     DSTP
        dec     ROWS
        bne     @line
@done:  rts

; AW clocks of a dotted line, every other one
dots:   lda     #1
        sta     AH
        jsr     prep
        lda     ACOL
        jsr     ink
        lda     AY
        jsr     rowad
        clc
        adc     AX
        tax
        lda     AW
        inc
        lsr
        tay
        beq     :++
        A8
        lda     COLW
:       sta     a:0,x
        inx
        inx
        dey
        bne     :-
        A16
:       jmp     finish

; ---- text ----------------------------------------------------------------------
; The string at ASRC (bank 0), AN characters at most, at AX, AY.
text:   ldy     #4
        lda     ABIG
        beq     :+
        ldy     #8
:       sty     WW
        ldx     ASRC            ; how long it is, and no further than the edge
        ldy     #0
        lda     AX
        sta     T0
@count: cpy     AN
        beq     @long
        lda     f:0,x
        and     #$FF
        beq     @long
        lda     T0
        clc
        adc     WW
        cmp     #LINE_B+1
        bcs     @long
        sta     T0
        inx
        iny
        bra     @count
@long:  sty     LEN
        tya
        bne     :+
        rts
:       lda     T0
        sec
        sbc     AX
        sta     AW
        lda     #8
        sta     AH
        jsr     prep
        lda     AY
        jsr     rowad
        clc
        adc     AX
        sta     T3              ; where a letter goes
        lda     ABIG
        bne     :+
        jmp     @small
:
        lda     ABG             ; the wide ones: a byte a bit, paper or ink
        jsr     ink
        sta     BGW
        lda     ACOL
        jsr     ink
        eor     BGW
        sta     FGX             ; (clr4 is set where it is paper)
        lda     COLW
        sta     T2
@big:   jsr     glyph
        tax
        .repeat 4, I
        lda     a:I*2,x
        sta     GB+I*2
        .endrepeat
        ldy     T3
        ldx     #0
@wide:  phx
        lda     GB,x
        and     #$FF
        beq     @bare
        sta     T0
        and     #$F0
        lsr
        lsr
        tax
        lda     clr4,x
        and     FGX
        eor     T2
        sta     a:0,y
        lda     clr4+2,x
        and     FGX
        eor     T2
        sta     a:2,y
        lda     T0
        and     #$0F
        asl
        asl
        tax
        lda     clr4,x
        and     FGX
        eor     T2
        sta     a:4,y
        lda     clr4+2,x
        and     FGX
        eor     T2
        sta     a:6,y
@down:  tya
        clc
        adc     #LINE_B
        tay
        plx
        inx
        cpx     #8
        bne     @wide
        lda     T3
        clc
        adc     #8
        sta     T3
        dec     LEN
        bne     @big
        jmp     finish
@bare:  lda     BGW
        sta     a:0,y
        sta     a:2,y
        sta     a:4,y
        sta     a:6,y
        bra     @down
@small: lda     ABG
        jsr     ink
        sta     BGW
        lda     ACOL
        jsr     ink
        eor     BGW
        sta     FGX
@next:  jsr     glyph
        cmp     #.loword(shr_font)
        bne     @ink
        ldy     T3              ; (a space)
        lda     BGW
        .repeat 8, I
        sta     a:I*LINE_B,y
        sta     a:I*LINE_B+2,y
        .endrepeat
        tya
        jmp     @on
@ink:   tax
        .repeat 4, I
        lda     a:I*2,x
        sta     GB+I*2
        .endrepeat
        ldy     T3
        .repeat 8, I
        lda     GB+I
        and     #$F0
        lsr
        lsr
        lsr
        tax
        lda     nib,x
        and     FGX
        eor     BGW
        sta     a:I*LINE_B,y
        lda     GB+I
        and     #$0F
        asl
        tax
        lda     nib,x
        and     FGX
        eor     BGW
        sta     a:I*LINE_B+2,y
        .endrepeat
        tya
@on:    clc
        adc     #4
        sta     T3
        dec     LEN
        beq     :+
        jmp     @next
:       jmp     finish

; the next character's art (small letters are capitals here)
glyph:  ldx     ASRC
        lda     f:0,x
        inc     ASRC
        and     #$FF
        cmp     #'a'
        bcc     :+
        cmp     #'z'+1
        bcs     :+
        sbc     #31             ; (the carry is clear: 32)
:       cmp     #96
        bcs     @odd
        sec
        sbc     #32
        bcs     :+
@odd:   lda     #'?'-32
:       asl
        asl
        asl
        clc
        adc     #.loword(shr_font)
        rts

; ---- one bit a clock -------------------------------------------------------------
; four clocks: X the table's place, at a:AT,y
.macro  BLEND   at
        lda     a:at,y
        eor     COLW
        and     clr4,x
        eor     COLW
        sta     a:at,y
        lda     a:at+2,y
        eor     COLW
        and     clr4+2,x
        eor     COLW
        sta     a:at+2,y
.endmacro

; ROWS lines of WB bytes from SRCP to DSTP, a bit a clock, in COLW; FLIP
; mirrors them.
blit:   lda     FLIP
        beq     :+
        jmp     flipped
:       lda     WB
        dec
        bne     @row
        ldy     DSTP            ; one byte a line: most of them
@one:   ldx     SRCP
        inc     SRCP
        lda     a:0,x
        and     #$FF
        beq     @blank
        sta     T0
        and     #$F0
        beq     :+
        lsr
        lsr
        tax
        BLEND   0
:       lda     T0
        and     #$0F
        beq     @blank
        asl
        asl
        tax
        BLEND   4
@blank: tya
        clc
        adc     #LINE_B
        tay
        dec     ROWS
        bne     @one
        rts
@row:   ldx     SRCP
        ldy     DSTP
        lda     WB
        sta     CNT
@byte:  lda     a:0,x
        inx
        and     #$FF
        beq     @none
        stx     SP0
        sta     T0
        and     #$F0
        beq     :+
        lsr
        lsr
        tax
        BLEND   0
:       lda     T0
        and     #$0F
        beq     :+
        asl
        asl
        tax
        BLEND   4
:       ldx     SP0
@none:  tya
        clc
        adc     #8
        tay
        dec     CNT
        bne     @byte
        stx     SRCP
        lda     DSTP
        clc
        adc     #LINE_B
        sta     DSTP
        dec     ROWS
        bne     @row
        rts
flipped:
@row:   lda     SRCP
        clc
        adc     WB
        sta     SRCP
        tax
        ldy     DSTP
        lda     WB
        sta     CNT
@byte:  dex
        lda     a:0,x
        and     #$FF
        beq     @none
        stx     SP0
        sta     T0
        and     #$0F
        beq     :+
        asl
        asl
        ora     #64             ; (the table's other half: mirrored)
        tax
        BLEND   0
:       lda     T0
        and     #$F0
        beq     :+
        lsr
        lsr
        ora     #64
        tax
        BLEND   4
:       ldx     SP0
@none:  tya
        clc
        adc     #8
        tay
        dec     CNT
        bne     @byte
        lda     DSTP
        clc
        adc     #LINE_B
        sta     DSTP
        dec     ROWS
        bne     @row
        rts

; The same for a sprite over the screen's edge: DSTP is the line's own
; address, SX the clock its left is at. A clock at a time.
clipped:
@row:   lda     SX
        sta     PX
        lda     WB
        sta     CNT
        ldx     SRCP
        lda     FLIP
        beq     @byte
        txa
        clc
        adc     WB
        dec
        tax
@byte:  lda     a:0,x
        phx
        ldy     FLIP
        beq     :+
        and     #$FF
        tay
        lda     #0
        sta     T0
        tya
        .repeat 8
        lsr
        rol     T0
        .endrepeat
        lda     T0
:       and     #$FF
        beq     @skip
        sta     T0
        ldy     PX              ; all eight within the line: as blit does
        cpy     #LINE_B-7
        bcs     @slow
        tya
        clc
        adc     DSTP
        tay
        lda     T0
        and     #$F0
        beq     :+
        lsr
        lsr
        tax
        BLEND   0
:       lda     T0
        and     #$0F
        beq     @skip
        asl
        asl
        tax
        BLEND   4
@skip:  lda     PX
        clc
        adc     #8
        sta     PX
        bra     @did
@slow:  lda     T0
        xba                     ; its first clock on top
        sta     T0
        ldy     #8
@clock: asl     T0
        bcc     @clear
        lda     PX
        cmp     #LINE_B
        bcs     @clear
        adc     DSTP
        tax
        A8
        lda     COLW
        sta     a:0,x
        A16
@clear: inc     PX
        dey
        bne     @clock
@did:   plx
        inx
        lda     FLIP
        beq     :+
        dex
        dex
:       dec     CNT
        beq     :+
        jmp     @byte
:
        lda     SRCP
        clc
        adc     WB
        sta     SRCP
        lda     DSTP
        clc
        adc     #LINE_B
        sta     DSTP
        dec     ROWS
        beq     :+
        jmp     @row
:       rts

; An 8-clock picture in bank 1 at ASRC, AH lines, on its own paper
mono:   lda     #8
        sta     AW
        jsr     prep
        lda     ABG
        jsr     ink
        jsr     box
        lda     ACOL
        jsr     ink
        lda     #1
        sta     WB
        stz     FLIP
        lda     ASRC
        sta     SRCP
        lda     AH
        sta     ROWS
        lda     AY
        jsr     rowad
        clc
        adc     AX
        sta     DSTP
        jsr     blit
        jmp     finish

; ---- a plot ----------------------------------------------------------------------
; Its look (gfx.h's PlotLook, less the colour, which is ACOL) at ASRC.
plot:   lda     #16
        sta     AW
        lda     #32
        sta     AH
        jsr     prep
        ldx     ASRC
        lda     f:0,x
        sta     LK
        lda     f:2,x
        sta     LK+2
        lda     f:4,x
        sta     LK+4
        lda     AY
        jsr     rowad
        clc
        adc     AX
        sta     T3
        lda     #2
        sta     WB
        stz     FLIP
        stz     COLW            ; the ground
        jsr     box
        lda     LK              ; the store: that alone
        and     #$FF
        beq     :+
        lda     #N_BLACK
        jsr     ink
        lda     #10
        jsr     layer
        jmp     finish
:       lda     LK+1            ; the river's bed, and its water
        and     #$FF
        beq     :+
        lda     AX
        pha
        clc
        adc     #4
        sta     AX
        lda     #8
        sta     AW
        lda     #N_BED
        jsr     ink
        jsr     box
        pla
        sta     AX
        lda     #16
        sta     AW
        lda     #N_RIVER
        jsr     ink
        lda     #11
        jsr     layer
:       lda     LK+3            ; whose it is, what is on it
        and     #$FF
        beq     @hills
        lda     ACOL
        jsr     ink
        lda     #0
        jsr     layer
        lda     LK+4
        and     #$FF
        beq     :+
        jsr     layer
:       lda     LK+5            ; what it made: a dot two lines high for each
        and     #$FF
        beq     @hills
        cmp     #9
        bcc     :+
        lda     #8
:       sta     CNT
        ldy     #0
@dot:   lda     shr_dots,y
        and     #$FF
        tax                     ; the line
        lda     #0
        cpx     #0
        clc
        beq     :++
:       clc
        adc     #LINE_B
        dex
        bne     :-
:       adc     T3
        sta     T0
        lda     shr_dots+1,y
        and     #$FF
        clc
        adc     T0
        tax
        A8
        lda     COLW
        sta     a:0,x
        sta     a:LINE_B,x
        A16
        iny
        iny
        dec     CNT
        bne     @dot
@hills: lda     LK+2
        and     #$FF
        beq     :+
        pha
        lda     #N_ROCK
        jsr     ink
        lda     1,s
        clc
        adc     #6
        jsr     layer
        lda     #N_CREST
        jsr     ink
        pla
        clc
        adc     #11
        jsr     layer
:       jmp     finish

; part A over the plot at T3, in COLW
layer:  xba                     ; * 64
        lsr
        lsr
        clc
        adc     #.loword(shr_parts)
        sta     SRCP
        lda     T3
        sta     DSTP
        lda     #32
        sta     ROWS
        jmp     blit

; ---- the town ----------------------------------------------------------------------
town:   lda     #32
        sta     AX
        lda     #16+TOP
        sta     AY
        lda     #96
        sta     AW
        lda     #144
        sta     AH
        jsr     prep
        lda     AY
        jsr     rowad
        clc
        adc     AX
        sta     DSTP
        lda     #144
        sta     ROWS
        ldx     #0
@line:  jsr     vpoll
        ldy     DSTP
        lda     shr_town,x
        and     #$FF
        cmp     #$FF
        beq     @same
@run:   lda     shr_town,x
        inx
        and     #$FF
        pha
        and     #$0F
        phx
        asl
        tax
        lda     fourof,x
        plx
        sta     T0
        pla
        lsr
        lsr
        lsr
        lsr
        inc
        sta     CNT
        A8
        lda     T0
:       sta     a:0,y
        iny
        dec     CNT
        bne     :-
        A16
        tya
        sec
        sbc     DSTP
        cmp     #96
        bcc     @run
        bra     @next
@same:  inx
        phx
        tya
        sec
        sbc     #LINE_B
        tax
        lda     #48
        sta     CNT
:       lda     a:0,x
        sta     a:0,y
        inx
        inx
        iny
        iny
        dec     CNT
        bne     :-
        plx
@next:  lda     DSTP
        clc
        adc     #LINE_B
        sta     DSTP
        dec     ROWS
        bne     @line
        jmp     finish

; ---- the sprites --------------------------------------------------------------------
; What changed since they were last drawn (plat.c's want: eight bytes a
; sprite, the shape 255 when it is off), into bank 1's picture; the boxes to
; go out are noted.
compose:
        jsr     vpoll
        stz     CHG
        ldx     #SLOTS*8-8
        ldy     #SLOTS*2-2
@cmp:   lda     f:_gs_want,x
        cmp     seen,x
        bne     @diff
        and     #$FF
        cmp     #$FF
        beq     @same           ; (off, and was)
        lda     f:_gs_want+2,x
        cmp     seen+2,x
        bne     @diff
        lda     f:_gs_want+4,x
        cmp     seen+4,x
        bne     @diff
        lda     f:_gs_want+6,x
        cmp     seen+6,x
        beq     @same
@diff:  lda     bits,y
        tsb     CHG
@same:  txa
        sec
        sbc     #8
        tax
        dey
        dey
        bpl     @cmp
        lda     CHG
        ora     LIFTED
        bne     :+
        rts
:       jsr     lift
        ldx     #SLOTS*2-2      ; where they were
:       lda     S_ON,x
        sta     O_ON,x
        lda     S_B,x
        sta     O_B,x
        lda     S_Y,x
        sta     O_Y,x
        lda     S_W,x
        sta     O_W,x
        lda     S_H,x
        sta     O_H,x
        dex
        dex
        bpl     :-
        lda     #.loword(unders)
        sta     UNDP
        stz     NN
        stz     N8
@draw:  ldx     N8
        lda     f:_gs_want,x
        sta     seen,x
        lda     f:_gs_want+2,x
        sta     seen+2,x
        lda     f:_gs_want+4,x
        sta     seen+4,x
        lda     f:_gs_want+6,x
        sta     seen+6,x
        ldy     NN
        lda     #0
        sta     S_ON,y
        lda     seen,x
        and     #$FF
        cmp     #$FF
        beq     :+
        jsr     sprite
        jsr     vpoll
:       lda     N8
        clc
        adc     #8
        sta     N8
        inc     NN
        inc     NN
        lda     NN
        cmp     #SLOTS*2
        bne     @draw
        stz     LIFTED
        lda     SHOWING
        bne     :+
        rts
:       stz     NN              ; a changed sprite's old box and new
@out:   ldx     NN
        lda     bits,x
        and     CHG
        beq     @next
        lda     S_ON,x
        bne     :+
        lda     O_ON,x
        beq     @next
        jsr     old
        bra     @next
:       lda     O_ON,x
        beq     @new
        lda     S_B,x           ; both: one box if they are near (a step), else two
        sec
        sbc     O_B,x
        bpl     :+
        eor     #$FFFF
        inc
:       cmp     #7
        bcs     @two
        lda     S_Y,x
        sec
        sbc     O_Y,x
        bpl     :+
        eor     #$FFFF
        inc
:       cmp     #9
        bcs     @two
        jsr     both
        bra     @next
@two:   jsr     old
        ldx     NN
@new:   lda     S_B,x
        sta     AX
        lda     S_Y,x
        sta     AY
        lda     S_W,x
        sta     AW
        lda     S_H,x
        sta     AH
        jsr     waits
@next:  inc     NN
        inc     NN
        lda     NN
        cmp     #SLOTS*2
        bne     @out
        rts

old:    lda     O_B,x
        sta     AX
        lda     O_Y,x
        sta     AY
        lda     O_W,x
        sta     AW
        lda     O_H,x
        sta     AH
        jmp     waits

; the box round where sprite X was and is
both:   lda     S_B,x
        clc
        adc     S_W,x
        sta     T2
        lda     O_B,x
        clc
        adc     O_W,x
        cmp     T2
        bcs     :+
        lda     T2
:       sta     T2              ; the further end
        lda     S_B,x
        cmp     O_B,x
        bcc     :+
        lda     O_B,x
:       sta     AX
        lda     T2
        sec
        sbc     AX
        sta     AW
        lda     S_Y,x
        clc
        adc     S_H,x
        sta     T2
        lda     O_Y,x
        clc
        adc     O_H,x
        cmp     T2
        bcs     :+
        lda     T2
:       sta     T2
        lda     S_Y,x
        cmp     O_Y,x
        bcc     :+
        lda     O_Y,x
:       sta     AY
        lda     T2
        sec
        sbc     AY
        sta     AH
        jmp     waits

; the boxes that wait, out (frame_wait: as the blank begins)
outall: stz     DREW
        ldx     NDIRTY
        beq     @done
        lda     SHOWING
        beq     @done
        SHADOW  SHON
@box:   ldx     NDIRTY
        dex
        dex
        stx     NDIRTY
        lda     D_B,x
        sta     AX
        lda     D_Y,x
        sta     AY
        lda     D_W,x
        sta     AW
        lda     D_H,x
        sta     AH
        jsr     out
        jsr     vpoll
        inc     DREW
        ldx     NDIRTY
        bne     @box
        SHADOW  SHOFF
@done:  rts

; AX, AY, AW, AH of bank 1's picture over itself, the shadow
; on. Columns of 20 bytes at most, a loop unrolled and entered at the width.
out:    lda     AW              ; (whole words: a byte more is over itself too)
        inc
        and     #$FFFE
        bne     :+
        rts
:       sta     AW
        lda     AY
        jsr     rowad
        clc
        adc     AX
        sta     DSTP
ocol:   lda     AW
        cmp     #21
        bcc     :+
        lda     #20
:       sta     WW
        lda     #20
        sec
        sbc     WW              ; the pairs skipped, 3 bytes and 3 each
        sta     T0
        asl
        clc
        adc     T0
        adc     #.loword(copy)
        sta     TT
        lda     AH
        sta     ROWS
        ldx     DSTP
orow:   jmp     (jcopy)
copied: txa
        clc
        adc     #LINE_B
        tax
        dec     ROWS
        bne     orow
        lda     DSTP
        clc
        adc     WW
        sta     DSTP
        lda     AW
        sec
        sbc     WW
        sta     AW
        bne     ocol
        rts
copy:
        .repeat 10, I
        lda     a:18-I*2,x
        sta     a:18-I*2,x
        .endrepeat
        jmp     copied

; A * Y (small numbers)
times:  sta     T0
        sty     T1
        lda     #0
@bit:   lsr     T1
        bcc     :+
        clc
        adc     T0
:       asl     T0
        ldy     T1
        bne     @bit
        rts

; Sprite NN (N8) as seen has it: its box within the picture, what is under
; it kept, itself.
sprite: lda     seen,x
        and     #$FF
        asl
        asl
        asl
        asl
        adc     #.loword(shr_shapedef)
        sta     DEFP
        lda     seen+2,x
        sta     SX
        lda     seen+4,x
        clc
        adc     #TOP
        sta     SY
        lda     seen+6,x
        pha
        jsr     ink             ; (its low byte)
        pla
        xba
        and     #1
        sta     FLIP
        ldx     N8
        lda     seen+1,x        ; the frame
        and     #$FF
        ldx     DEFP
        ldy     a:8,x
        jsr     times
        ldx     DEFP
        clc
        adc     a:0,x
        sta     SRCP
        lda     a:2,x
        sta     WB
        lda     a:4,x
        sta     SW
        lda     a:6,x
        sta     SH
; across: CX0 to T2
        stz     CLIP
        lda     SX
        bpl     :+
        inc     CLIP
        lda     #0
:       sta     CX0
        lda     SX
        clc
        adc     SW
        bpl     :+
        rts                     ; (off to the left)
:       cmp     #LINE_B+1
        bcc     :+
        inc     CLIP
        lda     #LINE_B
:       sec
        sbc     CX0
        beq     @gone
        bcs     :+
@gone:  rts
:       lsr                     ; whole words: a clock more on the side there is
        bcc     @even
        inc
        asl
        sta     T2
        clc
        adc     CX0
        cmp     #LINE_B+1
        bcc     @wide
        dec     CX0
        bra     @wide
@even:  asl
        sta     T2
@wide:
; and down: CY0, T3 lines
        lda     SY
        cmp     #TOP
        bpl     :+
        lda     #TOP
:       sta     CY0
        lda     SY
        clc
        adc     SH
        bmi     @gone
        cmp     #BOTTOM+1
        bcc     :+
        lda     #BOTTOM
:       sec
        sbc     CY0
        beq     @gone
        bcc     @gone
        sta     T3
        ldy     T2              ; the room to keep what is under it?
        jsr     times
        clc
        adc     UNDP
        cmp     #.loword(unders_end)+1
        bcs     @gone
        ldx     NN
        inc     S_ON,x
        lda     CX0
        sta     S_B,x
        lda     CY0
        sta     S_Y,x
        lda     T2
        sta     S_W,x
        sta     WW
        lda     T3
        sta     S_H,x
        sta     ROWS
        lda     UNDP
        sta     S_U,x
        lda     CY0
        jsr     rowad
        sta     T1
        clc
        adc     CX0
        sta     S_AT,x
        ldy     UNDP
        tax
        lda     WW
        cmp     #8
        beq     @eight
@line:  phx
        lda     WW
        lsr
        sta     CNT
:       lda     a:0,x
        sta     a:0,y
        inx
        inx
        iny
        iny
        dec     CNT
        bne     :-
        pla
        clc
        adc     #LINE_B
        tax
        dec     ROWS
        bne     @line
        bra     @kept
@eight:
        .repeat 4, I
        lda     a:I*2,x
        sta     a:I*2,y
        .endrepeat
        tya
        clc
        adc     #8
        tay
        txa
        adc     #LINE_B
        tax
        dec     ROWS
        bne     @eight
@kept:  sty     UNDP
        lda     T3
        sta     ROWS
        lda     CY0             ; the lines over the top
        sec
        sbc     SY
        beq     :+
        ldy     WB
        jsr     times
        clc
        adc     SRCP
        sta     SRCP
        lda     CY0             ; (times used T1)
        jsr     rowad
        sta     T1
:       lda     T1
        sta     DSTP
        lda     CLIP
        beq     :+
        jmp     clipped
:       lda     DSTP
        clc
        adc     SX
        sta     DSTP
        jmp     blit

; ---- a phase's code --------------------------------------------------------------------
; AW bytes from ASRC in bank 1 to AX in bank 0; AN: it is in the language
; card's other 4K.
overlay:
        A8
        lda     f:$00C080
        lda     AN
        beq     :+
        lda     f:$00C088
:       A16
        ldx     ASRC
        ldy     AX
@piece: jsr     vpoll
        lda     AW
        beq     @done
        cmp     #1025
        bcc     :+
        lda     #1024
:       sta     T0
        lda     AW
        sec
        sbc     T0
        sta     AW
        lda     T0
        dec
        .byte   $54, $00, $01   ; mvn: bank 1 to bank 0
        pea     $0101
        plb
        plb
        bra     @piece
@done:  A8
        lda     f:$00C080
        A16
        rts

        .segment "B1DATA"
jcopy   := GDP + TT             ; (bank 0's: jmp (abs) reads it there)
bits:   .repeat SLOTS, I
        .word   1 << I
        .endrepeat
fourof: .repeat 16, I
        .word   I * $1111
        .endrepeat
; four pixels' mask from four bits
nib:    .repeat 16, I
        .byte   ((I>>3)&1)*$F0 | ((I>>2)&1)*$0F, ((I>>1)&1)*$F0 | (I&1)*$0F
        .endrepeat
; four clocks' from four bits, set where the bit is clear; then mirrored
clr4:   .repeat 16, I
        .byte   (1-((I>>3)&1))*$FF, (1-((I>>2)&1))*$FF, (1-((I>>1)&1))*$FF, (1-(I&1))*$FF
        .endrepeat
        .repeat 16, I
        .byte   (1-(I&1))*$FF, (1-((I>>1)&1))*$FF, (1-((I>>2)&1))*$FF, (1-((I>>3)&1))*$FF
        .endrepeat

        .segment "B1BSS"
S_ON:   .res SLOTS*2            ; the sprites as drawn
S_B:    .res SLOTS*2            ; their boxes: byte across, line, bytes, lines
S_Y:    .res SLOTS*2
S_W:    .res SLOTS*2
S_H:    .res SLOTS*2
S_AT:   .res SLOTS*2            ; where, and where what is under is
S_U:    .res SLOTS*2
O_ON:   .res SLOTS*2            ; and before that
O_B:    .res SLOTS*2
O_Y:    .res SLOTS*2
O_W:    .res SLOTS*2
O_H:    .res SLOTS*2
D_B:    .res MAXD*2             ; boxes to go out
D_W:    .res MAXD*2
D_Y:    .res MAXD*2
D_H:    .res MAXD*2
seen:   .res SLOTS*8            ; the game's sprites, as last drawn
        .export unders_end
unders: .res 1900               ; what they cover, one after another
unders_end:
