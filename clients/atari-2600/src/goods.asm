; goods.asm -- bank 9: a good's status and declaring (phase 5).
;
; MekkoGX auction.c's per-good status (stage SHOW, 561 jiffies) and the
; declaring (stage DECLARE), as text on the 36-column kernel (disp36.inc).
; Each seat is two rows in its colour: its name and the good's numbers --
; used, lost, made, what it has and what it will need next round -- then a
; bar of what it has, a block a unit. The Atari's bars step through four
; amounts, each named on the bottom row as it comes -- the previous amount,
; after usage, after spoilage, after production (which is now) -- and the
; columns fill in with them. Then the store's stock, and how short (-) or
; over (+) each seat is.
;
; Declaring: the stick up is SELL, down is BUY, the button sits out; each
; seat's choice shows at the end of its bar. The bell says it is time.

        CPU     6502
        INCLUDE "vcs.inc"
        INCLUDE "fujinet.inc"
        INCLUDE "mdefs.inc"
MHASINP EQU     1
MHASDEC EQU     1
MHASCMP EQU     0
TCOLS   EQU     K36COL

        INCLUDE "../build/tail.inc"

GSTG    EQU     PV+0            ; the auction's stage, as drawn
GK      EQU     PV+1            ; the status step shown (0-4), $FF none
GGOOD   EQU     PV+2
GBELL   EQU     PV+3
GEL0    EQU     PV+4            ; the phase's elapsed jiffies at the arrival
GEL1    EQU     PV+5
GROLE   EQU     PV+6            ; my role as last declared
GVAL    EQU     PV+7            ; [4] each seat's amount for the step
GNEED   EQU     PV+11           ; [4] each seat's need next round
GDECL   EQU     PV+15           ; I have declared this stage
GCNT    EQU     PV+16           ; [4] each seat's M.U.L.E.s that use energy

RSEAT   EQU     2               ; the seats' rows: 2-3, 4-5, 6-7, 8-9
RSTORE  EQU     10
RDECL   EQU     12
RFOOT   EQU     13
BARMAX  EQU     24              ; units a bar shows: 12 pairs, columns 2-25
GBARF   EQU     K36USER         ; two units: the glyphs (GBARS)
GBARH   EQU     K36USER+1       ; one

        ORG     $1000

GENTRY: lda     MENT
        cmp     #ENRUN
        bne     GE1
        jmp     SLOOP
GE1:    cmp     #ENSTATE
        bne     GSETUP
        jmp     GSTATE

; GSETUP -- a fresh screen: the kernel blank, the bar glyphs, the seats'
; colours, the heading. Between frames, in the overscan.
GSETUP: lda     #BKGOODS
        sta     MSCR
        lda     #2
        sta     VBLANK
        jsr     DINIT
        jsr     K36NEW
        lda     #(GBARS)&$FF
        sta     FNRSEL+FH_BSL
        lda     #(GBARS)>>8
        sta     FNRSEL+FH_BSH
        lda     #GBARF
        sta     FNRSEL+FH_BDL
        lda     #BKGOODS
        sta     FNRSEL+FH_BDH
        lda     #2
        sta     FNRSEL+FH_BCNT
        lda     #FB_K36GLY
        jsr     FNBLIT
        ldx     #7              ; the seats' two rows each
GSU1:   stx     MIDX
        txa
        lsr     a
        tay
        lda     SEATCOL,y
        pha
        txa
        clc
        adc     #RSEAT
        tax
        pla
        jsr     KBG
        ldx     MIDX
        dex
        bpl     GSU1
        lda     #1
        jsr     FNROWA
        ldx     #(SHEAD)&$FF
        ldy     #(SHEAD)>>8
        jsr     FNSTRXY
        lda     #CHINT
        jsr     FNENDC
        lda     #$FF
        sta     GSTG
        sta     GK
        lda     #0
        sta     SNOPOLL
        sta     GBELL
        jsr     GREAD
        jmp     SLOOPF

GSTATE: jsr     GREAD
        jmp     SLOOP

; GREAD -- a state has arrived: what the screen will draw.
GREAD:  lda     HELAP
        sta     GEL0
        lda     HELAPH
        sta     GEL1
        lda     FNRPLY+SAGOOD
        and     #3
        sta     GGOOD
        lda     FNRPLY+SASTAGE
        cmp     GSTG
        beq     GR1
        sta     GSTG            ; a new stage: the whole screen again
        lda     #$FF
        sta     GK
        lda     #0
        sta     GDECL
        lda     GSTG
        cmp     #STGDECL
        bne     GR1
        lda     #SNDBELL        ; declaring opens: the bell
        jsr     SNDPLAY
; The step: taken here, at an arrival, and not from the vblank when its time
; comes -- the rows read the reply window, which is only whole between an
; arrival and the next request. A poll every 6 frames is fine enough.
GR1:    jsr     GSTEP
        sta     GK
        lda     #1
        sta     MCOMP
        rts

; GSTEP -- the status step the elapsed time says (127/250/373/496).
GSTEP:  jsr     GELAPSED
        ldx     #0
GS1:    lda     MTMP2
        cmp     GSTH,x
        bcc     GS2
        bne     GS1A
        lda     MTMP
        cmp     GSTL,x
        bcc     GS2
GS1A:   inx
        cpx     #4
        bne     GS1
GS2:    txa
        rts
GSTL:   DB      (127)&$FF,(250)&$FF,(373)&$FF,(496)&$FF
GSTH:   DB      (127)>>8,(250)>>8,(373)>>8,(496)>>8

; GELAPSED -- MTMP/MTMP2 = the phase's elapsed jiffies now.
GELAPSED: lda   MFRAME
        sec
        sbc     HRXF
        sta     MTMP
        lda     MFRAMEH
        sbc     HRXFH
        sta     MTMP2
        lda     MTMP
        clc
        adc     GEL0
        sta     MTMP
        lda     MTMP2
        adc     GEL1
        sta     MTMP2
        rts

; ---------------------------------------------------------------------------
; GVAL1 -- seat X's amount for step GK, into GVAL,x and A.
; now = goods, made = prod, rot = spoil, use = the need this round:
;   0 previous  = now + rot + use - made
;   1 used      = previous - use
;   2 spoiled   = now - made
;   3 produced  = now (and 4, the store's step)
GVAL1:  stx     MTMP2
        lda     PLOFS,x
        clc
        adc     GGOOD
        tay                     ; Y: this seat's record + the good
        lda     GK
        cmp     #3
        bcc     GV2
        lda     FNRPLY+SPLAYER+PLGOODS,y        ; 3, 4: now
        jmp     GV9
GV2:    cmp     #2
        bne     GV3
        lda     FNRPLY+SPLAYER+PLGOODS,y        ; 2: now - made
        sec
        sbc     FNRPLY+SPLAYER+PLPROD,y
        bcs     GV9
        lda     #0
        beq     GV9
GV3:    lda     HROUND          ; 0, 1: the need this round
        jsr     GNEEDOF
        sta     MTMP
        ldx     MTMP2
        lda     PLOFS,x
        clc
        adc     GGOOD
        tay
        lda     FNRPLY+SPLAYER+PLGOODS,y
        clc
        adc     FNRPLY+SPLAYER+PLSPOIL,y
        bcs     GV8
        clc
        adc     MTMP
        bcs     GV8
        sec
        sbc     FNRPLY+SPLAYER+PLPROD,y
        bcs     GV4
        lda     #0
GV4:    ldx     GK
        beq     GV9             ; previous
        sec                     ; used: previous - use
        sbc     MTMP
        bcs     GV9
        lda     #0
        beq     GV9
GV8:    lda     #255
GV9:    ldx     MTMP2
        sta     GVAL,x
        rts

; GNEEDOF -- A = what seat X needs of the good in round A: food 3 (4 from
; round 4, 5 from round 8, none after 12); energy one for each of its
; M.U.L.E.s making something else (GCNT, counted by GCOUNT); nothing else
; is needed. Keeps X.
GNEEDOF: ldy    GGOOD
        bne     GN4
        cmp     #13
        bcs     GN0
        cmp     #8
        bcs     GN5
        cmp     #4
        bcs     GN3A
        lda     #3
        rts
GN3A:   lda     #4
        rts
GN5:    lda     #5
        rts
GN0:    lda     #0
        rts
GN4:    cpy     #1
        bne     GN0
        lda     GCNT,x
        rts

; GCOUNT -- GCNT: each seat's M.U.L.E.s making something other than energy.
; One pass over the plots.
GCOUNT: ldx     #3
        lda     #0
GCT1:   sta     GCNT,x
        dex
        bpl     GCT1
        ldy     #NPLOTS-1
GCT2:   ldx     FNRPLY+SMOWNER,y
        bmi     GCT3
        cpx     #4
        bcs     GCT3
        lda     FNRPLY+SMMULE,y
        bmi     GCT3
        cmp     #1
        beq     GCT3
        inc     GCNT,x
GCT3:   dey
        bpl     GCT2
        rts

; ---------------------------------------------------------------------------
; GCOMPOSE -- the redraw, a step a frame from the vblank: 1 the energy
; count, 2 the title, then six steps a seat (its numbers row in four, its
; bar row in two: a number or two a step, which is what the vblank holds),
; then the store, the declaring line, the footer; then HFNEW off. The cart
; holds a row's characters until FNENDW, and nothing else composes between.
GCOMPOSE: lda   MCOMP
        bne     GC0
        rts
GC0:    inc     MCOMP
        cmp     #1
        bne     GC2
        jmp     GCOUNT
GC2:    cmp     #2
        bne     GC3
        lda     #0              ; STATUS #n  FOOD
        jsr     FNROWA
        ldx     #(SSTAT)&$FF
        ldy     #(SSTAT)>>8
        jsr     FNSTRXY
        lda     HROUND
        ldx     #2
        jsr     MDEC8
        lda     #' '
        jsr     FNCHR
        lda     #' '
        jsr     FNCHR
        ldx     GGOOD
        lda     GNAMEL,x
        ldy     GNAMEH,x
        tax
        jsr     FNSTRXY
        lda     #CGOLD
        jmp     FNENDC
GC3:    cmp     #27
        bcc     GC3A
        jmp     GCTAIL
; 3-26: seat (A-3)/6, part (A-3)%6
GC3A:   sec
        sbc     #3
        ldx     #0
GC3B:   cmp     #6
        bcc     GC3C
        sbc     #6
        inx
        bne     GC3B
GC3C:   stx     MIDX
        tay
        beq     GCNAME
        dey
        beq     GCUSED
        dey
        beq     GCMADE
        dey
        bne     GC3D
        jmp     GCNEED
GC3D:   dey
        bne     GC3E
        jmp     GCBAR
GC3E:   jmp     GCDIFF

; the numbers row: ' ', the name to 8, then the columns the step has reached
GCNAME: lda     SEATROW,x
        jsr     FNROWA
        lda     #' '
        jsr     FNCHR
        lda     PLOFS,x
        tax
        ldy     #8
GC4:    lda     FNRPLY+SPLAYER+PLNAME,x
        beq     GC5
        jsr     FNCHR
        inx
        dey
        bne     GC4
GC5:    tya
        beq     GC6
        jmp     FNSPC
GC6:    rts
; USED from step 1, LOST from step 2
GCUSED: lda     GK
        beq     GC6
        lda     HROUND
        jsr     GNEEDOF
        jsr     GNUM
        lda     GK
        cmp     #2
        bcc     GC6
        jsr     GSEATG
        lda     FNRPLY+SPLAYER+PLSPOIL,y
        jmp     GNUM
; MADE and HAS from step 3
GCMADE: lda     GK
        cmp     #3
        bcc     GC6
        jsr     GSEATG
        lda     FNRPLY+SPLAYER+PLPROD,y
        jsr     GNUM
        jsr     GSEATG
        lda     FNRPLY+SPLAYER+PLGOODS,y
        jmp     GNUM
; NEED at the store's step; the row is done
GCNEED: lda     GK
        cmp     #4
        bcc     GCN9
        ldx     MIDX
        lda     HROUND
        clc
        adc     #1
        jsr     GNEEDOF
        ldx     MIDX
        sta     GNEED,x
        jsr     GNUM
GCN9:   jmp     FNENDW

; the bar row: the step's amount a block a unit, BARMAX at most
GCBAR:  lda     SEATROW,x
        clc
        adc     #1
        jsr     FNROWA
        ldx     MIDX
        jsr     GVAL1
        cmp     #BARMAX+1
        bcc     GCB1
        lda     #BARMAX
GCB1:   sta     MTMP
        lda     #' '
        jsr     FNCHR
        lda     #' '
        jsr     FNCHR
GCB2:   lda     MTMP
        beq     GCB9
        ldx     #GBARF
        cmp     #2
        bcs     GCB3
        ldx     #GBARH
        lda     #2
GCB3:   sec
        sbc     #2
        sta     MTMP
        txa
        jsr     FNCHR
        lda     #' '
        jsr     FNCHR
        jmp     GCB2
GCB9:   rts
; the store's step and after: how short or over, at 27; declaring, the role
; at 31. Then the row is done.
GCDIFF: lda     GK
        cmp     #4
        bcc     GCD9
        ldx     MIDX            ; from the bar's end (2 + its units rounded
        lda     GVAL,x          ;   up to a pair) to column 27
        cmp     #BARMAX+1
        bcc     GCD0
        lda     #BARMAX
GCD0:   clc
        adc     #1
        and     #$FE
        eor     #$FF
        sec
        adc     #25
        jsr     FNSPC
        ldx     MIDX
        lda     GVAL,x          ; now
        sec
        sbc     GNEED,x
        bcs     GCD1
        eor     #$FF
        adc     #1
        pha
        lda     #'-'
        bne     GCD2
GCD1:   pha
        lda     #'+'
GCD2:   jsr     FNCHR
        pla
        ldx     #3
        jsr     MDEC8
        lda     GSTG
        beq     GCD9
        ldx     MIDX
        lda     FNRPLY+SAROLE,x
        tax
        lda     ROLEL,x
        ldy     ROLEH,x
        tax
        jsr     FNSTRXY
GCD9:   jmp     FNENDW

; the store, the declaring line, the footer; then done
GCTAIL: bne     GCT5
        lda     #RSTORE         ; 27: what the store has, from its step on
        jsr     FNROWA
        lda     GK
        cmp     #4
        bcc     GCT4
        ldx     #(SSTHAS)&$FF
        ldy     #(SSTHAS)>>8
        jsr     FNSTRXY
        ldx     GGOOD
        lda     FNRPLY+SSSTOCK,x
        ldx     #3
        jsr     MDEC8
GCT4:   jmp     FNENDW
GCT5:   cmp     #28
        bne     GCT7
        lda     #RDECL          ; 28: declaring, the keys
        jsr     FNROWA
        lda     GSTG
        cmp     #STGDECL
        bne     GCT6
        ldx     HSEAT
        cpx     #4
        bcs     GCT6
        ldx     #(SDECL)&$FF
        ldy     #(SDECL)>>8
        jsr     FNSTRXY
GCT6:   jmp     FNENDW
GCT7:   lda     #RFOOT          ; 29: the step's name, or SPECTATOR; done
        jsr     FNROWA
        ldx     HSEAT
        cpx     #4
        bcc     GCT8
        ldx     #(SSPECT)&$FF
        ldy     #(SSPECT)>>8
        jsr     FNSTRXY
        jmp     GCT9
GCT8:   lda     GSTG
        bne     GCT9
        ldx     GK
        cpx     #4
        bcs     GCT9
        lda     STEPL,x
        ldy     STEPH,x
        tax
        jsr     FNSTRXY
GCT9:   lda     #CHINT
        jsr     FNENDC
        lda     #0
        sta     MCOMP
        lda     HFLAGS
        and     #~HFNEW&$FF
        sta     HFLAGS
        rts

; GSEATG -- Y = seat MIDX's record + the good.
GSEATG: ldx     MIDX
        lda     PLOFS,x
        clc
        adc     GGOOD
        tay
        rts

; GNUM -- ' ' and A (0-255) in four.
GNUM:   pha
        lda     #' '
        jsr     FNCHR
        pla
        ldx     #4
        jmp     MDEC8

; ---------------------------------------------------------------------------
APPVBL: jsr     SNDRUN
        jsr     GCOMPOSE
        jsr     INSCAN
        jsr     RSTCHK
        lda     GSTG
        bne     AP5
        rts
; declaring
AP5:    cmp     #STGDECL
        bne     AP9
        lda     HSEAT
        cmp     #4
        bcs     AP9
        lda     GDECL
        bne     AP9
        lda     MINP
        and     #IN_UP|IN_DOWN|IN_FIRE
        beq     AP9
        ldx     #2              ; up: sell
        and     #IN_UP
        bne     AP6
        ldx     #1              ; down: buy
        lda     MINP
        and     #IN_DOWN
        bne     AP6
        ldx     #0              ; the button: sit out
AP6:    inc     GDECL
        lda     #RQDECL
        ldy     #0
        jmp     QACT
AP9:    rts

STICK:  rts

PLOFS:  DB      0,PLSIZE,2*PLSIZE,3*PLSIZE
SEATROW: DB     RSEAT,RSEAT+2,RSEAT+4,RSEAT+6
SEATCOL: DB     CPLAY0,CPLAY1,CPLAY2,CPLAY3

SSTAT:  DB      " STATUS #",0
SHEAD:  DB      "          USED LOST MADE  HAS NEED",0
GN0S:   DB      "FOOD",0
GN1S:   DB      "ENERGY",0
GN2S:   DB      "SMITHORE",0
GN3S:   DB      "CRYSTITE",0
SSTHAS: DB      " STORE HAS",0
SDECL:  DB      " UP: SELL  DOWN: BUY  FIRE: SIT OUT",0
SSPECT: DB      " SPECTATOR",0
ST0:    DB      " PREVIOUS",0
ST1:    DB      " USAGE",0
ST2:    DB      " SPOILAGE",0
ST3:    DB      " PRODUCTION",0
RL0:    DB      " ---",0
RL1:    DB      "  BUY",0
RL2:    DB      " SELL",0

        INCLUDE "mlib.inc"
        INCLUDE "sound.inc"
        INCLUDE "scrloop.inc"
        INCLUDE "disp36.inc"

; ---------------- data: tables, not code (tools/dataranges.py) ----------
DSTART:
GNAMEL: DB      (GN0S)&$FF,(GN1S)&$FF,(GN2S)&$FF,(GN3S)&$FF
GNAMEH: DB      (GN0S)>>8,(GN1S)>>8,(GN2S)>>8,(GN3S)>>8
STEPL:  DB      (ST0)&$FF,(ST1)&$FF,(ST2)&$FF,(ST3)&$FF
STEPH:  DB      (ST0)>>8,(ST1)>>8,(ST2)>>8,(ST3)>>8
ROLEL:  DB      (RL0)&$FF,(RL1)&$FF,(RL2)&$FF
ROLEH:  DB      (RL0)>>8,(RL1)>>8,(RL2)>>8
; The bar's glyphs (FN_BLIT_K36GLYPH): a layer over a column pair, bit 6
; leftmost; a unit is a 3-pixel block, two to a pair.
GBARS:  DB      $00,$00,$77,$77,$77,$77,$77,$77,$77,$77,$00,$00   ; two
        DB      $00,$00,$70,$70,$70,$70,$70,$70,$70,$70,$00,$00   ; one

        INCLUDE "k36back.inc"

        END
