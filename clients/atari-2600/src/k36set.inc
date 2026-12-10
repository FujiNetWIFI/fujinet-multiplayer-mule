; k36set.inc -- turn the cartridge's 36-column kernel on or off. CODE, for the
; text banks (disp36.inc) and the request machine (bank 2, which turns it off
; before a picture screen).
;
; While it is on, the cartridge sends text rows to the kernel and not to the
; planes the map, the town and the auctions draw from, and banks K36BK0 up are
; its code. Turning it on (again) starts it blank: no text, the default
; colours, no glyphs.

; K36SET -- FB_K36 with src low byte A: 1 on, 0 off; no band. Waits for the
; cartridge to say it is done, a blank frame at a time: a kernel bank entered
; before it has written the code is open bus. Two seconds at most. Clobbers
; A, X, Y, MTMP, MTMP2.
K36SET: sta     FNRSEL+FH_BSL
        lda     #$FF            ; no band row
        sta     FNRSEL+FH_BSH
        lda     FNBGEN
        sta     MTMP
        lda     #FB_K36
        sta     FNRSEL+FH_BGO
        lda     #120
        sta     MTMP2
KS1:    lda     FNBGEN
        cmp     MTMP
        bne     KS9
        bit     TIMINT
        bpl     KS1
        jsr     KBLANK
        dec     MTMP2
        bne     KS1
KS9:    rts

; KBLANK -- a blank frame: VSYNC, then the RIOT timer runs out the rest of it
; (19 x 1024 cycles, 256 lines) while the caller polls TIMINT. VBLANK stays
; set, so nothing shows.
KBLANK: lda     #2
        sta     VBLANK
        sta     WSYNC
        sta     VSYNC
        sta     WSYNC
        sta     WSYNC
        sta     WSYNC
        lda     #0
        sta     VSYNC
        lda     #19
        sta     T1024T
        rts
