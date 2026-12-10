; lobby.asm -- bank 1: the lobby (phase 0).
;
; The lobby: the four seats, each a row in its seat's colour -- '*' for you,
; the name, the species, READY or COMPUTER -- and the countdown. The stick
; changes your species, FIRE readies (and un-readies), RESET held leaves.
; On the 36-column kernel (disp36.inc).

        CPU     6502
        INCLUDE "vcs.inc"
        INCLUDE "fujinet.inc"
        INCLUDE "mdefs.inc"
MHASINP EQU     1
MHASDEC EQU     1
MHASCMP EQU     0
TCOLS   EQU     K36COL

        INCLUDE "../build/tail.inc"

; The phase area.
LSPEC   EQU     PV+3            ; my species, as last sent or shown
LRDY    EQU     PV+4            ; my ready flag, as last shown
LCOUNT  EQU     PV+5            ; the countdown's seconds, $FF = waiting
LBELL   EQU     PV+6            ; the countdown bell has rung

RSEAT   EQU     2               ; the lobby's first seat row (2 apart)
RCOUNT  EQU     10              ; the countdown
RFIRE   EQU     11              ; what FIRE does, or SPECTATOR
RKEYS   EQU     13

        ORG     $1000

LENTRY: lda     MENT
        cmp     #ENRUN
        bne     LE2
        jmp     SLOOP
LE2:    cmp     #ENSTATE
        bne     LE3
        jmp     LSTATE
LE3:    jmp     LENTER

; LSCREEN -- a fresh text screen: the kernel's TIA setup, the kernel blank,
; the title, the seats' colours. Between frames, in the overscan.
LSCREEN: jsr    DINIT
        jsr     K36NEW
        lda     #0
        jsr     FNROWA
        ldx     #(STITLE)&$FF
        ldy     #(STITLE)>>8
        jsr     FNSTRXY
        lda     #CGOLD
        jsr     FNENDC
        ldx     #3
LSC1:   stx     MIDX
        lda     SEATCOL,x
        pha
        lda     SEATROW,x
        tax
        pla
        jsr     KBG
        ldx     MIDX
        dex
        bpl     LSC1
        rts

; ---------------------------------------------------------------------------
; The lobby: ENENTER sets the screen up, ENSTATE redraws what changed. The
; rows are composed a few a frame from the vblank (LCOMPOSE), and HFNEW is
; cleared when the last is done.
LENTER: lda     #BKLOBBY
        sta     MSCR
        lda     #2
        sta     VBLANK
        jsr     LSCREEN
        lda     #0
        sta     SNOPOLL
        sta     LBELL
        lda     #$FF
        sta     LSPEC
        sta     LRDY
        lda     #RKEYS
        jsr     FNROWA
        ldx     #(SKEYS)&$FF
        ldy     #(SKEYS)>>8
        jsr     FNSTRXY
        lda     #CHINT
        jsr     FNENDC
LSTATE: lda     #1
        sta     MCOMP
        lda     MENT            ; a state inside a frame's overscan: no fresh
        cmp     #ENSTATE        ;   start (SLOOPF re-arms the timer)
        beq     LST1
        jmp     SLOOPF
LST1:   jmp     SLOOP

; LCOMPOSE -- one row of the lobby's redraw a frame, from the vblank:
; steps 1-4 are the seats' rows, then the rest.
LCOMPOSE: lda   MCOMP
        bne     LC0
        rts
LC0:    inc     MCOMP
        cmp     #5
        bcc     LC0A
        jmp     LC5
; a seat: '*' for you, the name (9), the species (8), READY or COMPUTER
; right-aligned at 34
LC0A:   sec
        sbc     #1
        sta     MIDX            ; the seat
        tax
        lda     SEATROW,x
        jsr     FNROWA
        lda     #' '
        ldx     MIDX
        cpx     HSEAT
        bne     LC0B
        lda     #'*'            ; you
LC0B:   jsr     FNCHR
        lda     PLOFS,x
        tax
        ldy     #8              ; the name, to its NUL
LC1:    lda     FNRPLY+SPLAYER+PLNAME,x
        beq     LC2
        jsr     FNCHR
        inx
        dey
        bne     LC1
LC2:    tya                     ; pad to 9
        clc
        adc     #1
        jsr     FNSPC
        ldx     MIDX
        lda     PLOFS,x
        tax
        lda     FNRPLY+SPLAYER+PLSPEC,x
        and     #7
        asl     a
        asl     a
        asl     a
        tax
        ldy     #8
LC4:    lda     SPNAME,x
        jsr     FNCHR
        inx
        dey
        bne     LC4
        lda     #9
        jsr     FNSPC
        ldx     MIDX
        lda     PLOFS,x
        tax
        lda     FNRPLY+SPLAYER+PLFLAGS,x
        ldx     #(SCPU)&$FF
        ldy     #(SCPU)>>8
        lsr     a               ; PF_AI
        bcs     LC4A
        ldx     #(SOK)&$FF
        ldy     #(SOK)>>8
        lsr     a               ; PF_READY
        bcs     LC4A
        jmp     FNENDW
LC4A:   jsr     FNSTRXY
        jmp     FNENDW
; step 5: my own flags, the FIRE line; step 6: the countdown, then done.
LC5:    cmp     #6
        bcs     LCCNT
        ldx     HSEAT
        cpx     #4
        bcs     LC6
        lda     PLOFS,x
        tax
        lda     FNRPLY+SPLAYER+PLSPEC,x
        and     #7
        sta     LSPEC
        lda     FNRPLY+SPLAYER+PLFLAGS,x
        and     #PF_READY
        sta     LRDY
LC6:    lda     #RFIRE
        jsr     FNROWA
        lda     #' '
        jsr     FNCHR
        ldx     #(SREADY)&$FF
        ldy     #(SREADY)>>8
        lda     LRDY
        beq     LC7
        ldx     #(SUNRDY)&$FF
        ldy     #(SUNRDY)>>8
LC7:    lda     HSEAT           ; no seat: we only watch
        cmp     #4
        bcc     LC7A
        ldx     #(SSPECT)&$FF
        ldy     #(SSPECT)>>8
LC7A:   jsr     FNSTRXY
        jmp     FNENDW
LCCNT:  lda     #RCOUNT
        jsr     FNROWA
        lda     #' '
        jsr     FNCHR
        lda     FNRPLY+SHCOUNT+1
        bmi     LC8             ; -1: waiting for the others
        ldx     #(SSTART)&$FF
        ldy     #(SSTART)>>8
        jsr     FNSTRXY
; jiffies / 60, near enough: (hi*256 + lo) / 64 * 16/15 -- no: seconds by
; repeated subtraction, the count is under 30 s.
        lda     FNRPLY+SHCOUNT
        sta     MNUM
        lda     FNRPLY+SHCOUNT+1
        sta     MNUMH
        ldx     #0
LC9:    lda     MNUM
        sec
        sbc     #60
        tay
        lda     MNUMH
        sbc     #0
        bcc     LC10
        sta     MNUMH
        sty     MNUM
        inx
        bne     LC9
LC10:   txa
        pha
        ldx     #2
        jsr     MDEC8
        pla
        bne     LC11
        jmp     LC12
LC11:   lda     LBELL           ; the countdown has begun: ring once
        bne     LC12
        inc     LBELL
        lda     #SNDBELL
        jsr     SNDPLAY
        jmp     LC12
LC8:    ldx     #(SWAIT)&$FF
        ldy     #(SWAIT)>>8
        jsr     FNSTRXY
LC12:   jsr     FNENDW
        lda     #0
        sta     MCOMP
        lda     HFLAGS
        and     #~HFNEW&$FF
        sta     HFLAGS
        rts

; ---------------------------------------------------------------------------
; APPVBL: sound, input, a step of the redraw.
APPVBL: jsr     SNDRUN
        jsr     INREPT
LAPP:   jsr     LCOMPOSE
        jsr     RSTCHK
        lda     HSEAT
        cmp     #4
        bcs     LA9             ; a spectator only watches
        lda     MINP
        and     #IN_LEFT|IN_RIGHT
        beq     LA7
        and     #IN_LEFT
        beq     LA5
        lda     LSPEC
        sec
        sbc     #1
        jmp     LA6
LA5:    lda     LSPEC
        clc
        adc     #1
LA6:    and     #7
        sta     LSPEC
        tax
        lda     #RQSPEC
        ldy     #0
        jsr     QACT
LA7:    lda     MINP
        and     #IN_FIRE
        beq     LA9
        lda     #RQREADY
        ldx     LRDY
        beq     LA8
        lda     #RQUNRDY
LA8:    ldx     #0
        ldy     #0
        jsr     QACT
LA9:    rts

; STICK: nothing between frames.
STICK:  rts

PLOFS:  DB      0,PLSIZE,2*PLSIZE,3*PLSIZE
SEATROW: DB     RSEAT,RSEAT+2,RSEAT+4,RSEAT+6
SEATCOL: DB     CPLAY0,CPLAY1,CPLAY2,CPLAY3
SPNAME: DB      "MECHTRONGOLLUMERPACKER  BONZOID SPHEROIDFLAPPER LEGGITE HUMANOID"

STITLE: DB      " M.U.L.E.",0
SKEYS:  DB      " STICK: RACE      RESET: LEAVE",0
SREADY: DB      "FIRE: READY",0
SUNRDY: DB      "FIRE: WAIT",0
SSTART: DB      "STARTS IN ",0
SWAIT:  DB      "WAITING",0
SSPECT: DB      "SPECTATOR",0
SOK:    DB      "   READY",0
SCPU:   DB      "COMPUTER",0

        INCLUDE "mlib.inc"
        INCLUDE "sound.inc"
        INCLUDE "scrloop.inc"
        INCLUDE "disp36.inc"
        INCLUDE "k36back.inc"

        END
