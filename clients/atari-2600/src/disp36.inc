; disp36.inc -- the text screens' display: 14 rows of 36 characters, on the
; cartridge's 36-column kernel.
;
; The kernel is Omegamatrix's "36 Character Kernel (redux)" (AtariAge, 2021),
; used with his permission. Its glyphs are the immediate operands of unrolled
; code, so the CARTRIDGE writes that code from the text rows it is sent
; (firmware vcs_k36.c) and serves it as banks K36BK0 up. This file does what
; his bank 0 does -- the players' set-up -- and jumps in through KGO; the
; kernel comes back at $17FD, which k36back.inc claims as the bank's last
; include.
;
; Every character is drawn on alternate frames, half of each row's pairs a
; frame, so K36PAR picks which frame's code runs and where the missiles go.
;
; A fork of Fujirkle's fkdisp36.inc (5 Card Stud's cdisp36.inc, CONFIG's
; fujidisp36.inc), on this client's frame, which is disptext.inc's: DFRAME
; waits out the overscan the last frame armed, does the vblank with APPVBL
; in it, draws, and returns in the next overscan with OSTIM running, so
; scrloop.inc's overscan work is where it was.
;
; The map, the town and the auctions keep their own kernels, which draw the
; planes. The cartridge renders text for one or the other, so a text screen
; turns the 36 columns on as it is entered (K36NEW), and bank 2 turns them
; off before it enters a picture screen.
;
; Wants from the bank: APPVBL. From the tail: KGO.

K36P1X  EQU     64              ; his P1_POSITION
K36MX   EQU     143             ; his M0_POS; the odd frame's missiles are 4 on
; NTSC: 3 vsync + 35 vblank + 199 picture + 25 overscan = 262. The hook's
; compose steps want the vblank; the overscan still holds a request step
; (NETMIN), and a message, which is rarer, may take a longer frame.
VBTIM   EQU     33              ; the vblank up to the set-up (64-cycle ticks)
VBKPOS  EQU     9               ; the set-up: four lines, and the mark's slack
OSTIM   EQU     29              ; ~25 lines of overscan

; ---------------- DINIT: the TIA set-up every frame shares ----------------
; Three close copies of each player, no vertical delay, and PF0 as a black
; border down both edges -- over the left one, where the kernel's HMOVE on
; every line combs. A picture screen's kernel leaves its own registers set,
; so everything it touches is put back here.
DINIT:  lda     #0
        sta     VDELP0
        sta     VDELP1
        sta     GRP0
        sta     GRP1
        sta     PF1
        sta     PF2
        sta     COLUPF
        sta     COLUBK
        sta     ENAM0
        sta     ENAM1
        sta     ENABL
        sta     RESMP0
        sta     RESMP1
        sta     REFP0
        sta     REFP1
        sta     HMCLR
        lda     #$30
        sta     PF0
        lda     #$03
        sta     NUSIZ0
        sta     NUSIZ1
        lda     #$05            ; ball 1 clock, playfield in front, reflected
        sta     CTRLPF
        rts

; ---------------- K36NEW: a fresh 36-column screen ----------------
; Off and on again: the cartridge starts the kernel blank, whatever screen
; (or console RESET) came before. Then row 0 black, where the cartridge's
; default is its blue title strip. Between frames.
K36NEW: lda     #0
        jsr     K36SET
        lda     #1
        jsr     K36SET
        lda     #CBLACK
        ldx     #0
; KBG -- row X's background = A (X = K36BAR: the cartridge's bar).
KBG:    sta     FNRSEL+FH_BCNT
        stx     FNRSEL+FH_BDL
        lda     #0
        sta     FNRSEL+FH_BDH
        lda     #FB_K36BG
        jmp     FNBLIT

        INCLUDE "k36set.inc"

; ---------------- KPOS: put object X (1 P1, 2 M0, 3 M1) at pixel A ----------------
; His Positioning. The divide loop must not cross a page, and the HMxx store
; must be the absolute,X form for its fifth cycle.
        IF      ((*+3)&$FF)>=$FC
        DS      4
        ENDIF
KPOS:   sec
        sta     WSYNC
KPOS1:  sbc     #15
        bcs     KPOS1
        IF      (KPOS1>>8)<>((KPOS1+3)>>8)
        FATAL   "KPOS's divide loop crosses a page"
        ENDIF
        eor     #7
        asl     a
        asl     a
        asl     a
        asl     a
        DB      $9D,HMP0,$00    ; sta HMP0,x, absolute
        sta     RESP0,x
        rts

; ---------------- DLOOP: draw frames, forever ----------------
; DFRESH is the entry for a fresh start, and arms the overscan timer DFRAME
; waits on, because a stale count could be seconds.
DFRESH: lda     #OSTIM
        sta     TIM64T
DLOOP:  jsr     DFRAME
        jmp     DLOOP

; ---------------- DFRAME: draw ONE frame, then return ----------------
; Returns in the overscan with its timer running: a bank may do up to about
; 2,200 cycles of work before the next DFRAME for free.
;
; A JSR into this is safe despite the kernel owning S: the return address is
; pushed before SAVSP takes S, and nothing pushes again until DLBACK has put
; it back.
DFRAME: bit     TIMINT          ; TIMINT, not INTIM: it latches the underflow
        bpl     DFRAME
        sta     WSYNC
        lda     #2
        sta     VSYNC
        sta     WSYNC
        sta     WSYNC
        sta     WSYNC
        lda     #0
        sta     VSYNC
        lda     #2
        sta     VBLANK
        lda     #VBTIM
        sta     TIM64T
        inc     MFRAME          ; 16 bits: the screens time things by it
        bne     DF1
        inc     MFRAMEH
DF1:    jsr     APPVBL

; ---------------- DFRAME2: finish the frame the hook was called in ----------
; A bank entered from another bank's hook carries on from here, so the frame
; the switch interrupted is still 262 lines.
DFRAME2:
DVBLP:  bit     TIMINT
        bpl     DVBLP
        lda     #VBKPOS
        sta     TIM64T

; His VBLANK set-up, in the time the mark keeps: P1, then the missiles by
; parity, then the motions every kernel line's HMOVE applies. Four lines.
; The carry KPOS leaves is part of his sum.
        lda     #K36P1X
        ldx     #1
        jsr     KPOS
        lda     K36PAR
        eor     #4
        and     #4
        sta     K36PAR
        adc     #K36MX-1
        tay
        inx
        jsr     KPOS            ; M0
        tya
        inx
        jsr     KPOS            ; M1
        sta     WSYNC
        sta     HMOVE
        lda     #$60            ; HMP0: LEFT74_14
        sta     HMP0
        lda     #$C0            ; HMM0, HMM1: LEFT74_4
        sta     HMM0
        sta     HMM1
        asl     a               ; HMP1: RIGHT_8
        sta     HMP1
DFWT2:  bit     TIMINT
        bpl     DFWT2
        sta     WSYNC
        lda     #0
        sta     VBLANK

; The picture. S is the kernel's: its PHA/PHP clear the missiles through it,
; and both frames' first push is ENAM1's. The return address goes to SAVSP and
; nothing may JSR until DLBACK puts it back.
        sta     WSYNC
        tsx
        stx     SAVSP
        ldx     #ENAM1
        txs
        lda     #K36BK0
        ldy     K36PAR
        beq     DFK1
        lda     #K36BK0+K36NBK
DFK1:   jmp     KGO             ; the kernel comes back at $17FD

; ---------------- DLBACK: the bottom edge, into the overscan ----------------
DLBACK: ldx     SAVSP
        txs
        sta     WSYNC
        lda     #0
        sta     COLUBK
        lda     #2
        sta     VBLANK
        lda     #OSTIM          ; the next DFRAME waits this out
        sta     TIM64T
        rts
