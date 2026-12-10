; tables.asm -- bank 8: the table list.
;
; /tables?bin=1 is a count and then 33-byte records (id[8], name[20],
; players[5] "n / 4"). The stick picks, FIRE joins -- the id goes into path
; buffer 1 and appkey 17, and the first /state takes a seat (the lobby bank
; takes it from there). RIGHT asks again. On the 36-column kernel
; (disp36.inc): a table a row, its whole name and its players, the chosen
; one on red.

        CPU     6502
        INCLUDE "vcs.inc"
        INCLUDE "fujinet.inc"
        INCLUDE "mdefs.inc"
MHASINP EQU     1
MHASDEC EQU     0
MHASCMP EQU     0
TCOLS   EQU     K36COL

        INCLUDE "../build/tail.inc"

LSEL    EQU     PV+0            ; the list cursor
LCNT    EQU     PV+1            ; tables in the list
RL0     EQU     3               ; the list's first row
RSTAT   EQU     12              ; LOADING, JOINING, NO TABLES
RKEYS   EQU     13
NAMEW   EQU     20              ; a table's name

        ORG     $1000

TENTRY: lda     MENT
        cmp     #ENRUN
        bne     TE1
        jmp     SLOOP
TE1:    cmp     #ENTABLE
        bne     LLIST
        jmp     LTABLE

; ---------------------------------------------------------------------------
; ENLIST: ask for the list.
; With a table already joined (the room appkey named one), the first /state
; is the join instead.
LLIST:  lda     #BKTABLE
        sta     MSCR
        lda     HFLAGS          ; just left a table: the room forgets it --
        and     #HFLEFT         ;   appkey 17 = "<endpoint>/", no table
        beq     LL0
        eor     HFLAGS
        sta     HFLAGS
        lda     #2
        sta     VBLANK
        lda     #PBEND
        jsr     FNWSEL
        lda     FNPLNL
        clc
        adc     #1
        ldx     #AKROOM
        jsr     AKWBEG
        bne     LL0
        lda     #PBEND
        jsr     FNWSEL
        jsr     FNWRAW
        lda     #'/'
        sta     FNTX
        jsr     FNGO
LL0:    jsr     LSCREEN
        lda     #0
        sta     LCNT
        lda     #RSTAT
        jsr     FNROWA
        lda     HFLAGS
        and     #HFTBL
        beq     LL1
        ldx     #(SJOINS)&$FF
        ldy     #(SJOINS)>>8
        jsr     FNSTRXY
        jsr     FNENDW
        lda     #0
        sta     SNOPOLL
        lda     #1
        sta     NPOLL
        jmp     SLOOPF
LL1:    ldx     #(SLOAD)&$FF
        ldy     #(SLOAD)>>8
        jsr     FNSTRXY
        jsr     FNENDW
        lda     #1
        sta     SNOPOLL
        lda     #RQTABLE
        jsr     QACT
        jmp     SLOOPF

; LSCREEN -- a fresh text screen: the kernel's TIA setup, the kernel blank,
; the title. Between frames, in the overscan.
LSCREEN: lda    #2
        sta     VBLANK
        jsr     DINIT
        jsr     K36NEW
        lda     #0
        jsr     FNROWA
        ldx     #(STITLE)&$FF
        ldy     #(STITLE)>>8
        jsr     FNSTRXY
        lda     #CGOLD
        jmp     FNENDC

; ---------------------------------------------------------------------------
; ENTABLE: the list is in the window (or HFERR says it is not).
LTABLE: lda     #0
        sta     LSEL
        sta     LCNT
        lda     HFLAGS
        and     #HFERR
        bne     LT1
        lda     FNRPLY
        cmp     #MAXTBL+1
        bcc     LT0
        lda     #MAXTBL
LT0:    sta     LCNT
LT1:    jsr     LSCREEN
        lda     #2
        jsr     FNROWA
        ldx     #(SHEAD)&$FF
        ldy     #(SHEAD)>>8
        jsr     FNSTRXY
        lda     #CHINT
        jsr     FNENDC
        lda     LCNT
        bne     LT2
        lda     #RSTAT
        jsr     FNROWA
        ldx     #(SNONE)&$FF
        ldy     #(SNONE)>>8
        jsr     FNSTRXY
        jsr     FNENDW
        jmp     LT4
LT2:    lda     #0
        sta     MIDX
LT3:    lda     MIDX
        clc
        adc     #RL0
        jsr     FNROWA
        lda     #' '
        jsr     FNCHR
        jsr     LRECP
        ldy     #TBNAME
        ldx     #NAMEW
        jsr     LRFLD
        txa                     ; pad the name to its 20, then 5 more
        clc
        adc     #5
        jsr     FNSPC
        ldy     #TBPLYRS
        ldx     #5
        jsr     LRFLD
        jsr     FNENDW
        inc     MIDX
        lda     MIDX
        cmp     LCNT
        bne     LT3
        lda     #CRED           ; the cursor: the first table
        jsr     LSEAT
LT4:    lda     #RKEYS
        jsr     FNROWA
        ldx     #(SKEYS)&$FF
        ldy     #(SKEYS)>>8
        jsr     FNSTRXY
        lda     #CHINT
        jsr     FNENDC
        lda     #1
        sta     SNOPOLL
        jmp     SLOOPF

; LRECP -- FNPTRL/H at table record MIDX (records from window offset 1).
LRECP:  lda     #(FNRPLY+1)&$FF
        sta     FNPTRL
        lda     #(FNRPLY+1)>>8
        sta     FNPTRH
        ldx     MIDX
        beq     LRP2
LRP1:   lda     FNPTRL
        clc
        adc     #TBSIZE
        sta     FNPTRL
        bcc     LRP3
        inc     FNPTRH
LRP3:   dex
        bne     LRP1
LRP2:   rts

; LRFLD -- append the record's field at Y, up to X characters, to its NUL.
; X is left as the characters short of X.
LRFLD:  lda     (FNPTRL),y
        beq     LRF2
        sta     FNRSEL+FH_TCHR
        iny
        dex
        bne     LRFLD
LRF2:   rts

; LSEAT -- the cursor's row (table LSEL) on background A: CRED to show it,
; CBLACK to take it away.
LSEAT:  pha
        lda     LSEL
        clc
        adc     #RL0
        tax
        pla
        jmp     KBG

; LJOIN -- the chosen table's id into path buffer 1 and appkey 17, then the
; first /state, which takes the seat.
LJOIN:  lda     LSEL
        sta     MIDX
        jsr     LRECP
        lda     #PBTABLE
        jsr     FNWSEL
        jsr     FNWRST
        ldy     #TBID
        ldx     #0
LJ1:    lda     (FNPTRL),y
        beq     LJ2
        cmp     #' '
        beq     LJ2
        sta     FNRSEL+FH_PATHC
        iny
        inx
        cpx     #8
        bne     LJ1
LJ2:
; appkey 17 = <endpoint>/?table=<id>: best effort. The endpoint's length
; is the cart's to say (FNPLNL, for the selected buffer).
        stx     MTMP            ; the id's length
        lda     #2
        sta     VBLANK
        lda     #PBEND
        jsr     FNWSEL
        lda     FNPLNL
        clc
        adc     #8
        adc     MTMP
        ldx     #AKROOM
        jsr     AKWBEG
        bne     LJ3
        lda     #PBEND
        jsr     FNWSEL
        jsr     FNWRAW
        ldx     #(SROOM)&$FF
        ldy     #(SROOM)>>8
        jsr     LTXS
        lda     #PBTABLE
        jsr     FNWSEL
        jsr     FNWRAW
        jsr     FNGO
LJ3:    lda     HFLAGS
        ora     #HFTBL
        sta     HFLAGS
        lda     #$FF
        sta     HSCRB
        lda     #0
        sta     SNOPOLL
        lda     #1
        sta     NPOLL
        lda     #RSTAT
        jsr     FNROWA
        ldx     #(SJOINS)&$FF
        ldy     #(SJOINS)>>8
        jsr     FNSTRXY
        jsr     FNENDW
        jmp     SLOOPF

; LTXS -- append the NUL-terminated string at X/Y to TX.
LTXS:   stx     FNPTRL
        sty     FNPTRH
        ldy     #0
LTX1:   lda     (FNPTRL),y
        beq     LTX2
        sta     FNTX
        iny
        bne     LTX1
LTX2:   rts

; ---------------------------------------------------------------------------
; APPVBL: input, sound, a step of the redraw.
APPVBL: jsr     SNDRUN
        jsr     INREPT
        lda     MINP
        and     #IN_UP
        beq     LA1
        lda     LSEL
        beq     LA1
        lda     #CBLACK
        jsr     LSEAT
        dec     LSEL
        lda     #CRED
        jsr     LSEAT
LA1:    lda     MINP
        and     #IN_DOWN
        beq     LA2
        lda     LSEL
        clc
        adc     #1
        cmp     LCNT
        bcs     LA2
        lda     #CBLACK
        jsr     LSEAT
        inc     LSEL
        lda     #CRED
        jsr     LSEAT
LA2:    lda     MINP
        and     #IN_RIGHT
        beq     LA3
        lda     NSTATE
        bne     LA3
        lda     #RQTABLE
        jsr     QACT
LA3:    lda     MINP
        and     #IN_FIRE
        beq     LA4
        lda     LCNT
        beq     LA3A
        lda     NSTATE          ; not while a request is in flight
        bne     LA4
        jmp     LJOIN
LA3A:   lda     #RQTABLE        ; nothing listed: FIRE asks again
        jsr     QACT
LA4:    rts


STICK:  rts

STITLE: DB      " M.U.L.E.   TABLES",0
SHEAD:  DB      " TABLE                   PLAYERS",0
SLOAD:  DB      " LOADING",0
SNONE:  DB      " NO TABLES",0
SKEYS:  DB      " FIRE: JOIN      RIGHT: RELOAD",0
SJOINS: DB      " JOINING",0
SROOM:  DB      "/?table=",0

        INCLUDE "mlib.inc"
        INCLUDE "appkey.inc"
        INCLUDE "sound.inc"
        INCLUDE "scrloop.inc"
        INCLUDE "disp36.inc"
        INCLUDE "k36back.inc"

        END
