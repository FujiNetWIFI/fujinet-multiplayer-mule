; boot.asm -- bank 0: the cold start, the title, who you are, where to play.
;
; Bank 0 because the cold stub in the fixed tail sends the console here.
;
; The name is the FujiNet lobby's shared username (appkey 0); without one a
; keyboard types it (and writes it back). The server comes from appkey 17,
; the lobby's room URL "https://host/?table=id" (MekkoGX net.c appkey_load):
; its host is the endpoint and its table is joined straight away. Without it
; the endpoint is the build's and the table list is shown. None of these
; strings touch console RAM: they are cartridge path buffers 0-2.

        CPU     6502
        INCLUDE "vcs.inc"
        INCLUDE "fujinet.inc"
        INCLUDE "mdefs.inc"
MHASINP EQU     1
MHASDEC EQU     0
MHASCMP EQU     0
TCOLS   EQU     K36COL

        INCLUDE "../build/tail.inc"

; The keyboard (bsname.asm's): three rows of twelve, A-Z and 0-9, then OK,
; DEL. On the 36-column kernel (disp36.inc) a key is three columns, the
; chosen one in brackets on a red row.
KSEL    EQU     PV+0
KGRIDW  EQU     12
KCELLS  EQU     36
KOK     EQU     KCELLS
KDEL    EQU     KCELLS+1
KLAST   EQU     KDEL
RNNAME  EQU     3
RNKEYS  EQU     13

        ORG     $1000

BENTRY: lda     #2
        sta     VBLANK
        lda     MENT
        cmp     #ENNAME
        bne     BE1
        jmp     KBEGIN
BE1:    jmp     BCOLD

; ---------------------------------------------------------------------------
; The cold start. RAM and every TIA register cleared (RESMP1's power-on state
; is undefined on silicon); the cartridge's four path buffers emptied, since
; they survive a console reset.
BCOLD:  ldx     #$FF
        txs
        lda     #0
BCL1:   sta     $00,x
        dex
        bne     BCL1
        sta     $00
        lda     #2
        sta     VBLANK
        ldx     #FP_SEL3
BCL2:   txa
        sta     FNRSEL+FH_PATHO
        lda     #FP_RST
        sta     FNRSEL+FH_PATHO
        dex
        cpx     #FP_SEL0-1
        bne     BCL2
        lda     #7
        sta     SNDALT
        lda     #$FF
        sta     HSCRB
        sta     HSEAT
        jsr     FNARM
        jsr     FNCHK
        beq     BTITLE
; No cartridge, no character generator: a red screen is the whole message.
        lda     #CRED
        sta     COLUBK
        lda     #0
        sta     VBLANK
BHALT:  jmp     BHALT

; ---------------------------------------------------------------------------
BTITLE: jsr     DINIT
        jsr     K36NEW
        lda     #3
        ldx     #(STITL1)&$FF
        ldy     #(STITL1)>>8
        jsr     BROWS
        lda     #CGOLD
        jsr     FNENDC
        lda     #5
        ldx     #(STITL2)&$FF
        ldy     #(STITL2)>>8
        jsr     BROW
        lda     #7
        ldx     #(STITL3)&$FF
        ldy     #(STITL3)>>8
        jsr     BROW
        lda     #11
        ldx     #(STITL4)&$FF
        ldy     #(STITL4)>>8
        jsr     BROWS
        lda     #CHINT
        jsr     FNENDC
        lda     #0
        sta     VBLANK
        jmp     DFRESH

; BROW -- text row A = the string at X/Y. BROWS leaves it to be ended
; (FNENDC, in a colour).
BROW:   jsr     BROWS
        jmp     FNENDW
BROWS:  jsr     FNROWA
        jmp     FNSTRXY

APPVBL: jsr     SNDRUN
        lda     KMODE
        beq     APT
        jmp     KAPP
APT:    jsr     INSCAN
        and     #IN_FIRE
        beq     APV1
        jmp     BSTART
APV1:   rts

KMODE   EQU     PV+1            ; 0 the title, 1 the keyboard
NMLEN   EQU     PV+2            ; the name's length (the keyboard)
EPLEN   EQU     PV+3            ; the endpoint's length (the room appkey)
TBLEN   EQU     PV+4            ; the table id's length
KNEW    EQU     PV+5            ; keyboard rows to redraw: the cursor's,
KOLD    EQU     PV+6            ;   and the one it left; $FF none

; ---------------------------------------------------------------------------
; BSTART -- FIRE on the title: the appkeys, blind, then on.
BSTART: lda     #2
        sta     VBLANK
        jsr     BENDPT
        jsr     BNAME
        beq     BGO
        jmp     KBEGIN
BGO:    lda     #ENLIST
        sta     MENT
        lda     #BKTABLE
        jmp     MGOTO

; BNAME -- appkey 0 into path buffer 2, A-Z and 0-9 only (the URL carries it
; unescaped), lower case raised. 0 = a name.
BNAME:  lda     #PBNAME
        jsr     FNWSEL
        jsr     FNWRST
        lda     #0
        sta     NMLEN
        ldx     #AKNAME
        jsr     AKREAD
        bne     BNX
        lda     FNRPLY+1
        bne     BN0
        lda     FNRPLY
        cmp     #NAMEMAX+1
        bcc     BN1
BN0:    lda     #NAMEMAX
BN1:    sta     MTMP
        ldx     #0
BN2:    cpx     MTMP
        beq     BN5
        lda     FNRPLY+2,x
        beq     BN5
        cmp     #'a'
        bcc     BN3
        cmp     #'z'+1
        bcs     BNBAD
        and     #$DF
BN3:    cmp     #'0'
        bcc     BNBAD
        cmp     #'9'+1
        bcc     BN4
        cmp     #'A'
        bcc     BNBAD
        cmp     #'Z'+1
        bcs     BNBAD
BN4:    sta     FNRSEL+FH_PATHC
        inx
        bne     BN2
BN5:    stx     NMLEN
        txa
        beq     BNX
        lda     #0
        rts
BNBAD:  jsr     FNWRST
        lda     #0
        sta     NMLEN
BNX:    lda     #$FF
        rts

; BENDPT -- appkey 17: "https://host/?table=id". The host into path buffer
; 0 (no trailing '/'), the id into path buffer 1. No key, or not a URL: the
; build's endpoint and no table.
BENDPT: lda     #PBEND
        jsr     FNWSEL
        jsr     FNWRST
        lda     #PBTABLE
        jsr     FNWSEL
        jsr     FNWRST
        lda     #0
        sta     EPLEN
        sta     TBLEN
        ldx     #AKROOM
        jsr     AKREAD
        bne     BEDEFJ
        lda     FNRPLY+1
        bne     BEDEFJ          ; longer than any URL we would write
        lda     FNRPLY
        cmp     #5
        bcs     BE1A
BEDEFJ: jmp     BEDEF
BE1A:
        sta     MTMP            ; its length
        lda     FNRPLY+2
        cmp     #'h'
        bne     BEDEFJ
; The host: up to '?' or the end; then a trailing '/' dropped.
        lda     #PBEND
        jsr     FNWSEL
        ldx     #0
BE2:    cpx     MTMP
        beq     BE3B
        lda     FNRPLY+2,x
        beq     BE3B
        cmp     #'?'
        beq     BE3B
        sta     FNRSEL+FH_PATHC
        sta     MTMP2           ; the last character
        inc     EPLEN
        inx
        bne     BE2
BE3B:   lda     MTMP2
        cmp     #'/'
        bne     BE3C
        lda     #FP_POPCH
        sta     FNRSEL+FH_PATHO
        dec     EPLEN
BE3C:   cpx     MTMP
        beq     BE9
        lda     FNRPLY+2,x
        cmp     #'?'
        bne     BE9
; The table: "table=" and then letters and digits.
BE4:    inx
        ldy     #0
BE5:    lda     FNRPLY+2,x
        cmp     STABEQ,y
        bne     BE9
        inx
        iny
        cpy     #6
        bne     BE5
        lda     #PBTABLE
        jsr     FNWSEL
BE6:    cpx     MTMP
        beq     BE8
        lda     FNRPLY+2,x
        cmp     #'0'
        bcc     BE8
        sta     FNRSEL+FH_PATHC
        inc     TBLEN
        inx
        lda     TBLEN
        cmp     #8
        bne     BE6
BE8:    lda     TBLEN
        beq     BE9
        lda     HFLAGS
        ora     #HFTBL
        sta     HFLAGS
BE9:    lda     EPLEN
        bne     BEX
; BEDEF -- the build's endpoint, out of ROM into path buffer 0.
BEDEF:  lda     #PBEND
        jsr     FNWSEL
        jsr     FNWRST
        ldx     #0
BED1:   lda     UENDPT,x
        beq     BED2
        sta     FNRSEL+FH_PATHC
        inx
        bne     BED1
BED2:   stx     EPLEN
BEX:    rts

STABEQ: DB      "table="

; ---------------------------------------------------------------------------
; The keyboard.
KBEGIN: lda     #2
        sta     VBLANK
        jsr     DINIT
        jsr     K36NEW
        lda     #1
        sta     KMODE
        lda     #0
        sta     KSEL
        sta     NMLEN
        lda     #$FF
        sta     KNEW
        sta     KOLD
        lda     #PBNAME
        jsr     FNWSEL
        jsr     FNWRST
        lda     #1
        ldx     #(SNAME)&$FF
        ldy     #(SNAME)>>8
        jsr     BROWS
        lda     #CHINT
        jsr     FNENDC
        lda     #RNKEYS
        ldx     #(SKFOOT)&$FF
        ldy     #(SKFOOT)>>8
        jsr     BROWS
        lda     #CHINT
        jsr     FNENDC
        ldx     #3
KB1:    txa
        pha
        jsr     KROW
        pla
        tax
        dex
        bpl     KB1
        jsr     KNAME
        lda     #0
        sta     VBLANK
        jmp     DFRESH

; KAPP -- the keyboard's vblank: a row left to redraw after a move, or the
; stick and the button. A move redraws the cursor's row this frame and the
; row it left the next: a row is most of the vblank.
KAPP:   jsr     INREPT
        ldx     KNEW
        bmi     KAP1
        lda     #$FF
        sta     KNEW
        txa
        jmp     KROW
KAP1:   ldx     KOLD
        bmi     KAP2
        lda     #$FF
        sta     KOLD
        txa
        jmp     KROW
KAP2:   jsr     KROWOF          ; the cursor's row before the move
        sta     KOLD
        lda     MINP
        and     #IN_LEFT
        beq     KA1
        lda     KSEL
        beq     KA1
        dec     KSEL
        jmp     KMOVED
KA1:    lda     MINP
        and     #IN_RIGHT
        beq     KA2
        lda     KSEL
        cmp     #KLAST
        bcs     KA2
        inc     KSEL
        jmp     KMOVED
KA2:    lda     MINP
        and     #IN_UP
        beq     KA3
        lda     KSEL
        sec
        sbc     #KGRIDW
        bcc     KA3
        sta     KSEL
        jmp     KMOVED
KA3:    lda     MINP
        and     #IN_DOWN
        beq     KA4
        lda     KSEL
        cmp     #KCELLS
        bcs     KA4
        clc
        adc     #KGRIDW
        cmp     #KCELLS
        bcc     KA3A
        lda     #KOK
KA3A:   sta     KSEL
        jmp     KMOVED
KA4:    lda     #$FF            ; no move
        sta     KOLD
        lda     MINP
        and     #IN_FIRE
        beq     KA9
        lda     KSEL
        cmp     #KOK
        beq     KOKAY
        cmp     #KDEL
        beq     KBS
        ldx     NMLEN
        cpx     #NAMEMAX
        bcs     KA9
        tax
        lda     KCHARS,x
        sta     FNRSEL+FH_PATHC
        inc     NMLEN
        jmp     KNAME
KBS:    lda     NMLEN
        beq     KA9
        lda     #FP_POPCH
        sta     FNRSEL+FH_PATHO
        dec     NMLEN
        jmp     KNAME
KA9:    rts

; KMOVED -- the cursor moved: its row now, and the one it left if another.
KMOVED: jsr     KROWOF
        sta     KNEW
        cmp     KOLD
        bne     KMV1
        lda     #$FF
        sta     KOLD
KMV1:   rts

; OK: write the name back for the next FujiNet game, then the tables.
KOKAY:  lda     NMLEN
        beq     KA9
        lda     #2
        sta     VBLANK
        lda     NMLEN
        ldx     #AKNAME
        jsr     AKWBEG
        bne     KOK1
        lda     #PBNAME
        jsr     FNWSEL
        jsr     FNWRAW
        jsr     FNGO
KOK1:   lda     #ENLIST
        sta     MENT
        lda     #BKTABLE
        jmp     MGOTO

; KNAME -- the name so far: the cart renders its own buffer (the console
; cannot read it back).
KNAME:  lda     #PBNAME
        jsr     FNWSEL
        lda     #0
        sta     FNRSEL+FH_BSL
        sta     FNRSEL+FH_BSH
        sta     FNRSEL+FH_BDH
        lda     #RNNAME
        sta     FNRSEL+FH_BDL
        lda     #NAMEMAX
        sta     FNRSEL+FH_BCNT
        lda     #FB_PATH
        jmp     FNBLIT

; KROWOF -- A = the cursor's keyboard row: 0-2 the grid, 3 OK and DEL.
KROWOF: lda     KSEL
        ldx     #0
KRO1:   cmp     #KGRIDW
        bcc     KRO2
        sbc     #KGRIDW
        inx
        cpx     #3
        bne     KRO1
KRO2:   txa
        rts

; KROW -- draw keyboard row A (0-2 the grid, 3 OK and DEL): its keys, the
; chosen one in brackets, and the row red when the cursor is on it.
KROW:   sta     MIDX
        jsr     KROWOF
        ldy     #CBLACK
        cmp     MIDX
        bne     KR1
        ldy     #CRED
KR1:    ldx     MIDX
        lda     KSCRROW,x
        tax
        tya
        jsr     KBG
        ldx     MIDX
        lda     KSCRROW,x
        jsr     FNROWA
        lda     MIDX
        cmp     #3
        beq     KROK
        asl     a               ; the row's first key: row * 12
        asl     a
        sta     MTMP
        asl     a
        adc     MTMP
        tax
        ldy     #KGRIDW
KR2:    jsr     KOPEN
        lda     KCHARS,x
        jsr     FNCHR
        jsr     KSHUT
        inx
        dey
        bne     KR2
        jmp     FNENDW
KROK:   lda     #12
        jsr     FNSPC
        ldx     #KOK
        jsr     KOPEN
        lda     #'O'
        jsr     FNCHR
        lda     #'K'
        jsr     FNCHR
        jsr     KSHUT
        lda     #4
        jsr     FNSPC
        ldx     #KDEL
        jsr     KOPEN
        lda     #'D'
        jsr     FNCHR
        lda     #'E'
        jsr     FNCHR
        lda     #'L'
        jsr     FNCHR
        jsr     KSHUT
        jmp     FNENDW

; KOPEN / KSHUT -- '[' / ']' if key X is the cursor's, else ' '. Keep X, Y.
KOPEN:  lda     #'['
        bne     KSH1
KSHUT:  lda     #']'
KSH1:   cpx     KSEL
        beq     KSH2
        lda     #' '
KSH2:   jmp     FNCHR

KSCRROW: DB     5,7,9,11        ; the keyboard's rows on the screen

STITL1: DB      "              M.U.L.E.",0
STITL2: DB      "             TOURNAMENT",0
STITL3: DB      "             ATARI 2600",0
STITL4: DB      "             FIRE: START",0
SNAME:  DB      "YOUR NAME",0
SKFOOT: DB      "STICK: MOVE    FIRE: PICK",0
KCHARS: DB      "ABCDEFGHIJKL"
        DB      "MNOPQRSTUVWX"
        DB      "YZ0123456789"

        INCLUDE "../build/endpoint.inc"
        INCLUDE "mlib.inc"
        INCLUDE "appkey.inc"
        INCLUDE "sound.inc"
        INCLUDE "disp36.inc"
        INCLUDE "k36back.inc"

        END
