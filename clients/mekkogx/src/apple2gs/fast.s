; fast.s -- what every state from the server costs, in a form the 65816 is
; quick at: cc65's memcpy (14 clocks a byte; the state is copied twice) as a
; block move, and the unpacking of a frame (nsnet.c's take_frame), which in
; C was most of a frame's time for a long one.
        .p816
        .smart  -
        .export _memcpy, _ns_unpack, _ns_copy0, _ns_blocks
        .import popax, popptr1
        .importzp ptr1, ptr2, ptr3, tmp1, tmp2, tmp3, tmp4

        .segment "LOWCODE"
        .a8
        .i8

; void *__fastcall__ memcpy(void *to, const void *from, size_t n)
.proc   _memcpy
        sta     ptr3
        stx     ptr3+1
        jsr     popptr1
        jsr     popax
        sta     ptr2
        stx     ptr2+1
        lda     ptr3
        ora     ptr3+1
        beq     @done
        php
        sei
        clc
        xce
        rep     #$30
        .a16
        .i16
        ldx     ptr1
        ldy     ptr2
        lda     ptr3
        dec     a
        mvn     #0, #0
        sep     #$30
        .a8
        .i8
        sec
        xce
        plp
@done:  lda     ptr2
        ldx     ptr2+1
        rts
.endproc

; void __fastcall__ ns_blocks(uint8_t *to, const uint8_t *from, uint8_t *marks):
; of a MuleState (550 bytes: 17 blocks of 32, and 6) those whose mark is set,
; and the marks cleared
.proc   _ns_blocks
        sta     ptr3
        stx     ptr3+1
        jsr     popptr1
        jsr     popax
        sta     ptr2
        stx     ptr2+1
        php
        sei
        clc
        xce
        rep     #$30
        .a16
        .i16
        ldy     #0
@block: lda     (ptr3),y
        and     #$FF
        beq     @next
        sep     #$20
        .a8
        lda     #0
        sta     (ptr3),y
        rep     #$20
        .a16
        phy
        tya
        asl
        asl
        asl
        asl
        asl
        pha
        clc
        adc     ptr1
        tax
        pla
        clc
        adc     ptr2
        cpy     #17
        tay
        lda     #31
        bcc     :+
        lda     #5
:       mvn     #0, #0
        ply
@next:  iny
        cpy     #18
        bne     @block
        sep     #$30
        .a8
        .i8
        sec
        xce
        plp
        rts
.endproc

; uint8_t __fastcall__ ns_copy0(uint8_t *to, const uint8_t *from, uint8_t n):
; n bytes (1 at least), or as many as there are before a 0; how many
.proc   _ns_copy0
        sta     tmp1
        jsr     popptr1
        jsr     popax
        sta     ptr2
        stx     ptr2+1
        ldy     #0
@byte:  lda     (ptr1),y
        beq     @done
        sta     (ptr2),y
        iny
        cpy     tmp1
        bne     @byte
@done:  tya
        ldx     #0
        rts
.endproc

; uint8_t __fastcall__ ns_unpack(uint8_t *p, uint8_t n): a frame of n bytes
; (1 at least) out of its COBS, in place, and its Fletcher-16 looked at. Its
; length without the sum, or 255: a bad one.
.proc   _ns_unpack
        sta     tmp1            ; n
        jsr     popptr1
        stz     tmp2            ; read to here
        stz     tmp3            ; written to here
@block: ldy     tmp2
        cpy     tmp1
        bcs     @sum
        lda     (ptr1),y
        inc     tmp2
        sta     tmp4            ; the code: 1 + the bytes up to the next 0
        tax
@byte:  dex
        beq     @ended
        ldy     tmp2
        cpy     tmp1
        bcs     @bad
        lda     (ptr1),y
        inc     tmp2
        ldy     tmp3
        sta     (ptr1),y
        inc     tmp3
        bra     @byte
@ended: lda     tmp4
        inc     a
        beq     @block          ; (a full block has no 0 after it)
        ldy     tmp2
        cpy     tmp1
        bcs     @sum            ; (nor has the last)
        ldy     tmp3
        lda     #0
        sta     (ptr1),y
        inc     tmp3
        bra     @block

@sum:   lda     tmp3
        sec
        sbc     #2
        bcc     @bad
        beq     @bad
        sta     tmp1            ; the length
        stz     tmp2            ; the two sums, mod 255
        stz     tmp3
        ldy     #0
@add:   lda     (ptr1),y
        clc
        adc     tmp2
        bcs     @s1
        cmp     #255
        bne     @s1ok
@s1:    adc     #0              ; (the carry is set, both ways here: 255 off)
@s1ok:  sta     tmp2
        clc
        adc     tmp3
        bcs     @s2
        cmp     #255
        bne     @s2ok
@s2:    adc     #0
@s2ok:  sta     tmp3
        iny
        cpy     tmp1
        bne     @add
        lda     (ptr1),y
        cmp     tmp2
        bne     @bad
        iny
        lda     (ptr1),y
        cmp     tmp3
        bne     @bad
        lda     tmp1
        ldx     #0
        rts
@bad:   lda     #255
        ldx     #0
        rts
.endproc
