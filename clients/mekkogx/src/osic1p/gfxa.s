; gfxa.s -- the core of the Challenger 1P's screen (src/osic1p/gfx.c): a
; cell of the background, put or read through the sprites over it; text;
; the sprites taken off and put back; the layout's scaling.
;
;   void cell_put(void)       cell_glyph (colour cell_co) at cell_x, cell_y: under a sprite, into
;                             what the lowest one over it keeps
;   uint8_t cell_get(void)    the background's character at cell_x, cell_y
;   void gfx_textn(tx, ty, s, n, col), gfx_clear_text(tx, ty, w): gfx.h's
;   void spr_flush(void)      every sprite off (the last first), then on
;   uint8_t lay_col(int16_t x), lay_row(int16_t y)
;                             the Atari's x, y in screen lay_m's column, row:
;                             c0 + (x - x0) * xm / 256 (255: off the left/top)
;   uint8_t gfx_lm(void)      the screen's LM_*
;
; The sprites are gfx.c's, a list each of their fields by slot: art (its
; w, h, cells), a one-cell sprite's character (glyph), where it goes (c,
; r), its colour; where it was put (shown, sc, sr, sw, sh), the cells it
; covers (mine, a bit a cell) and what is under them (keep, keep_co).

        .include "layout.inc"
        .include "zeropage.inc"

        .exportzp _cell_x, _cell_y, _cell_glyph, _cell_co, _lay_m
        .export _cell_put, _cell_get, _gfx_textn, _gfx_clear_text, _spr_flush
        .export _lay_col, _lay_row, _gfx_lm, _gfx_cols, _gfx_rows
        .exportzp _row_cov, _spr_art_lo, _spr_art_hi, _spr_glyph, _spr_c, _spr_r, _spr_co
        .exportzp _spr_shown
        .export _spr_moved, _gmode, _spr_set, _spr_hide, _gfx_town, _plot_draw
        .export _plot_o, _plot_look, _gfx_fill, _gfx_hdots, _gfx_pic, _lines_on
        .import _lay, _osi_color, _scr_now, _osi_drawn, _gfx_seat_glyph, _gfx_wipe
        .import incsp2, incsp3, incsp4, incsp5, incsp8, pusha, _osi_clock

SLOTS    = 10
SH_SPECIES = 0
SH_FIGURE  = 1
SH_CURSOR  = 4
SH_COUNT   = 14
OFF      = $FF
G_MODE_TOWN = 2
SPACE    = $20
G_MTN    = $1D
G_RIVER  = $B8
G_CHECK  = $BB
C_WHITE  = 1
KEEP     = 10                   ; cells a sprite keeps at most
SCR_AUCTION = 4
CLEAR    = $20                  ; a sprite's see-through cell

.segment "ZEROPAGE"
_cell_x:    .res 1
_cell_y:    .res 1
_cell_glyph:    .res 1
_cell_co:   .res 1
_lay_m: .res 1
vp:     .res 2                  ; a row of the screen
ap:     .res 2                  ; a sprite's art
tp:     .res 2                  ; a text
kidx:   .res 1
kco:    .res 1
t0:     .res 1
t1:     .res 1
t2:     .res 1
t3:     .res 1
slot:   .res 1

; the sprites' lists and the rows they cover: in zero page (nothing else
; runs, and it is shorter and quicker)
_row_cov:   .res LAY_ROWS
_spr_art_lo: .res SLOTS
_spr_art_hi: .res SLOTS
_spr_glyph: .res SLOTS
_spr_c:     .res SLOTS
_spr_r:     .res SLOTS
_spr_co:    .res SLOTS
_spr_shown: .res SLOTS
sc:         .res SLOTS
sr:         .res SLOTS
sw:         .res SLOTS
sh:         .res SLOTS
mine_lo:    .res SLOTS
mine_hi:    .res SLOTS

; what the sprites keep: in the 6502's stack page, under the stack (which
; never goes that deep: no interrupts, and C's own stack is cc65's)
.segment "STKBSS"
keep:       .res SLOTS * KEEP

.segment "BSS"
_gmode:     .res 1
_gfx_cols:  .res 1
_gfx_rows:  .res 1
_spr_moved: .res 1
keep_co:    .res SLOTS * KEEP
_plot_o:    .res 1
_plot_look: .res 2
cells:      .res 10
txt_c:      .res 1
txt_n:      .res 1
txt_co:     .res 1
ss_slot:    .res 1
ss_shape:   .res 1
ss_frame:   .res 1
ss_x:       .res 2
ss_y:       .res 2
ss_col:     .res 1
ss_glyph:   .res 1
ss_co:      .res 1
ss_c:       .res 1
ss_r:       .res 1
f_x:        .res 1
f_y:        .res 1
f_w:        .res 1
f_h:        .res 1
f_col:      .res 1
f_co:       .res 1
f_c0:       .res 1
f_c1:       .res 1
f_r1:       .res 1
f_y1:       .res 1
f_k:        .res 1
f_base:     .res 1              ; lay_m * 24 (row_top's), then lay_m * 8 (etab's)
f_ebase:    .res 1
_lines_on:  .res LAY_ROWS             ; price lines on a row (gfx_wipe clears)

.segment "RODATA"
bits:    .byte $01, $02, $04, $08, $10, $20, $40, $80, $01, $02
; the Atari's colours on the 630 for text: the players' own, else plain
co_text: .byte 0, 0, 8, 10, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2
times10: .byte 0, 10, 20, 30, 40, 50, 60, 70, 80, 90
; the spot of the Atari's sprite (from its top left, colour clocks and lines)
; that the picture's middle goes over, by shape
shape_ax: .byte 4, 4, 4, 4, 0, 0, 0, 0, 8, 4, 8, 4, 1, 2
shape_ay: .byte 11, 4, 4, 4, 0, 0, 8, 0, 8, 4, 4, 8, 1, 2
co_pic:  .byte 0, 0, 8, 10, 4, 2, 2, 6, 0, 12, 6, 6, 12, 4, 10, 2
; a plot's M.U.L.E.: food, energy, smithore, crystite, the robot (ICON_2-6)
icon_g:  .byte $20, $20, $E7, $E6, $B4, $E8, $00
one_art: .byte 1, 1
; a cell's fill from its bottom, in eighths: the ROM's characters
fill_g:  .byte $20, $80, $90, $96, $9A, $9E, $9F, $A0, $A1
; the small pictures: the store's icon, the flag, fire (two looks)
pic_g:   .byte $0E, $1E, $E6, $BC

.segment "CODE"

; vp = row cell_y of the screen (X kept)
rowp:   ldy _cell_y
        lda _lay + LF_ROW_LO,y
        sta vp
        lda _lay + LF_ROW_HI,y
        sta vp+1
        rts

; Slot X over cell_x, cell_y? Z clear and t0 = the cell's number in it when it
; keeps that cell; Z set when not.
over:   lda _spr_shown,x
        beq @no
        lda _cell_x
        sec
        sbc sc,x
        cmp sw,x
        bcs @no
        sta t0
        lda _cell_y
        sec
        sbc sr,x
        cmp sh,x
        bcs @no
        tay                     ; t0 += row * sw
        beq @bits
@mul:   lda t0
        clc
        adc sw,x
        sta t0
        dey
        bne @mul
@bits:  ldy t0
        cpy #8
        bcs @hi
        lda mine_lo,x
        and bits,y
        rts
@hi:    lda mine_hi,x
        and bits,y
        rts
@no:    lda #0
        rts

; Y = slot X's keep index of cell t0
keepat: lda times10,x
        clc
        adc t0
        tay
        rts

_cell_put:
        lda _cell_x
        cmp _gfx_cols
        bcs @out
        ldy _cell_y
        cpy _gfx_rows
        bcs @out
        lda _row_cov,y
        beq @screen
        ldx #0
@slot:  jsr over
        beq @next
        jsr keepat
        lda _cell_glyph
        sta keep,y
        lda _cell_co
        sta keep_co,y
@out:   rts
@next:  inx
        cpx #SLOTS
        bne @slot
@screen:
        jsr rowp
        ldy _cell_x
        lda _cell_glyph
        sta (vp),y
        lda _osi_color
        beq @out
        lda vp+1
        clc
        adc #4
        sta vp+1
        lda _cell_co
        sta (vp),y
        rts

_cell_get:
        ldy _cell_y
        lda _row_cov,y
        beq @screen
        ldx #0
@slot:  jsr over
        beq @next
        jsr keepat
        lda keep,y
        ldx #0
        rts
@next:  inx
        cpx #SLOTS
        bne @slot
@screen:
        jsr rowp
        ldy _cell_x
        lda (vp),y
        ldx #0
        rts

_gfx_lm:
        lda _gmode
        beq @text
        clc
        adc #1                  ; G_MODE_MAP 1 -> LM_MAP 2, G_MODE_TOWN 2 -> LM_TOWN 3
        ldx #0
        rts
@text:  lda _scr_now
        cmp #SCR_AUCTION
        beq @auct
        lda #LM_FULL
        ldx #0
        rts
@auct:  lda #LM_AUCT
        ldx #0
        rts

; Text row t1 on screen lay_m: X = its index in trow/tcol, A = trow's
; (LAY_HIDE: not shown)
trow:   lda _lay_m
        asl a                   ; m * 24 = m * 16 + m * 8
        asl a
        asl a
        sta t2
        asl a
        clc
        adc t2
        adc t1
        tax
        lda _lay + LF_TROW,x
        rts

; void gfx_textn(uint8_t tx, uint8_t ty, const char *s, uint8_t n, uint8_t col)
; (each drawing call looks at the clock, which reads the keys once a jiffy:
; a tap is 3 jiffies, and a slow pass mustn't miss it)
_gfx_textn:
        pha
        jsr _osi_clock
        pla
        and #15
        tax
        lda co_text,x
        sta txt_co
        ldy #0
        lda (c_sp),y            ; n
        sta t3
        iny
        lda (c_sp),y
        sta tp
        iny
        lda (c_sp),y
        sta tp+1
        iny
        lda (c_sp),y            ; ty
        sta t1
        iny
        lda (c_sp),y            ; tx
        sta txt_c
        ldy #0                  ; its length: n at most
@len:   cpy t3
        beq @lend
        lda (tp),y
        beq @lend
        iny
        bne @len
@lend:  sty txt_n
        lda t1
        cmp #LAY_ROWS
        bcs @done
        jsr _gfx_lm
        sta _lay_m
        jsr trow
        cmp #LAY_HIDE
        beq @done
        pha
        and #$7F
        sta _cell_y
        pla
        bpl @at                 ; (LAY_X2: its middle kept, twice as far)
        lda txt_n
        lsr a
        asl txt_c
        clc
        adc txt_c
        sta txt_c
@at:    lda txt_c
        clc
        adc _lay + LF_TCOL,x
        sta _cell_x
        lda txt_co
        sta _cell_co
        ldy #0
@char:  cpy txt_n
        beq @done
        lda (tp),y
        cmp #'a'
        bcc @put
        cmp #'z'+1
        bcs @put
        sbc #31                 ; (carry clear: 32)
@put:   sta _cell_glyph
        sty t3
        jsr _cell_put
        ldy t3
        iny
        inc _cell_x
        bne @char
@done:  jmp incsp5

; void gfx_clear_text(uint8_t tx, uint8_t ty, uint8_t w)
_gfx_clear_text:
        sta t3
        ldy #0
        lda (c_sp),y            ; ty
        sta t1
        iny
        lda (c_sp),y            ; tx
        sta txt_c
        lda t1
        cmp #LAY_ROWS
        bcs @done
        jsr _gfx_lm
        sta _lay_m
        jsr trow
        cmp #LAY_HIDE
        beq @done
        pha
        and #$7F
        sta _cell_y
        pla
        bpl @plain
        asl txt_c               ; twice as far, twice as wide
        asl t3
        lda txt_c
        jmp @at
@plain: lda txt_c
        clc
        adc _lay + LF_TCOL,x
@at:    sta _cell_x
        ldy _cell_y             ; (a price line there is gone: H89's way)
        lda #0
        sta _lines_on,y
        lda #$20
        sta _cell_glyph
        lda #0
        sta _cell_co
@cell:  lda t3
        beq @done
        lda _cell_x
        cmp _gfx_cols
        bcs @done
        jsr _cell_put
        inc _cell_x
        dec t3
        jmp @cell
@done:  jmp incsp2

; uint8_t lay_col(int16_t x), lay_row(int16_t y), on screen lay_m
_lay_col:
        ldy #LF_X0
        bne scale
_lay_row:
        ldy #LF_Y0
scale:  sta t0                  ; (the field's list: x0 / y0, then 4 on
        stx t1                  ; xm / ym, then 4 more c0 / r0)
        tya
        clc
        adc _lay_m
        tay
        lda t0
        sec
        sbc _lay,y
        sta t0
        lda t1
        sbc #0
        bmi @off                ; before x0
        beq @in
        lda #$FF                ; (past 255: as far as it goes)
        sta t0
@in:    lda _lay+4,y            ; xm: t0 * xm / 256
        sta t1
        lda #0
        ldx #8
@mul:   lsr t1
        bcc @no
        clc
        adc t0
@no:    ror a
        ror t2
        dex
        bne @mul
        clc
        adc _lay+8,y            ; + c0
        ldx #0
        rts
@off:   lda #$FF
        ldx #0
        rts

; ---- sprites -------------------------------------------------------------
_spr_flush:
        jsr _osi_clock
        lda _spr_moved
        bne @go
        rts
@go:    lda #0
        sta _spr_moved
        inc _osi_drawn
        bne @off
        inc _osi_drawn+1
@off:   ldx #SLOTS-1            ; off, the last first
@offs:  stx slot
        lda _spr_shown,x
        beq @offn
        lda #0
        sta _spr_shown,x
        sta t0                  ; its cell's number
        lda sr,x
        sta _cell_y
        lda sh,x
        sta t3
@orow:  ldy _cell_y
        lda _row_cov,y
        sec
        sbc #1
        sta _row_cov,y
        jsr rowp
        lda sc,x
        sta _cell_x
        lda sw,x
        sta t2
@ocell: jsr owned
        beq @onext
        lda times10,x
        clc
        adc t0
        tay
        lda keep_co,y
        sta kco
        lda keep,y
        ldy _cell_x
        sta (vp),y
        lda _osi_color
        beq @onext
        jsr cram
        lda kco
        sta (vp),y
        jsr vram
@onext: inc t0
        inc _cell_x
        dec t2
        bne @ocell
        inc _cell_y
        dec t3
        bne @orow
@offn:  ldx slot
        dex
        bpl @offs

        ldx #0                  ; on, the first first
@ons:   stx slot
        lda _spr_art_hi,x
        bne @on
        jmp @onn
@on:    sta ap+1
        lda _spr_art_lo,x
        sta ap
        ldy #0
        lda (ap),y
        sta sw,x
        iny
        lda (ap),y
        sta sh,x
        sta t3
        lda _spr_c,x
        sta sc,x
        lda _spr_r,x
        sta sr,x
        sta _cell_y
        lda #0
        sta mine_lo,x
        sta mine_hi,x
        sta t0
@nrow:  ldy _cell_y
        lda _row_cov,y
        clc
        adc #1
        sta _row_cov,y
        jsr rowp
        lda sc,x
        sta _cell_x
        lda sw,x
        sta t2
@ncell: lda _spr_glyph,x        ; its character
        bne @ng
        lda t0
        clc
        adc #2
        tay
        lda (ap),y
@ng:    cmp #CLEAR
        beq @nnext
        sta t1
        lda _cell_x
        cmp _gfx_cols
        bcs @nnext              ; (off the edge: not ours)
        ldy t0
        cpy #8
        bcs @nhi
        lda bits,y
        ora mine_lo,x
        sta mine_lo,x
        jmp @nkeep
@nhi:   lda bits,y
        ora mine_hi,x
        sta mine_hi,x
@nkeep: lda times10,x
        clc
        adc t0
        sta kidx
        ldy _cell_x
        lda (vp),y
        ldy kidx
        sta keep,y
        ldy _cell_x
        lda t1
        sta (vp),y
        lda _osi_color
        beq @nnext
        jsr cram
        lda (vp),y
        ldy kidx
        sta keep_co,y
        ldy _cell_x
        lda _spr_co,x
        sta (vp),y
        jsr vram
@nnext: inc t0
        inc _cell_x
        dec t2
        bne @ncell
        inc _cell_y
        dec t3
        beq @ndone
        jmp @nrow
@ndone: lda #1
        sta _spr_shown,x
@onn:   ldx slot
        inx
        cpx #SLOTS
        beq @end
        jmp @ons
@end:   rts

; Slot X's cell t0 its own? (Z set: not; X kept)
owned:  ldy t0
        cpy #8
        bcs @hi
        lda mine_lo,x
        and bits,y
        rts
@hi:    lda mine_hi,x
        and bits,y
        rts

; vp to the colour memory and back (A, X, Y kept: the carry not)
cram:   pha
        lda vp+1
        clc
        adc #4
        sta vp+1
        pla
        rts
vram:   pha
        lda vp+1
        sec
        sbc #4
        sta vp+1
        pla
        rts

hidess: lda ss_slot
        jmp _spr_hide

; void spr_set(uint8_t slot, uint8_t shape, uint8_t frame, int16_t x, int16_t y,
;              uint8_t col, uint8_t flags)
; Where the shape's picture goes on this screen; a change is flushed later.
_spr_set:
        ldy #0                  ; (flags, in A: no use)
        lda (c_sp),y
        sta ss_col
        iny
        lda (c_sp),y
        sta ss_y
        iny
        lda (c_sp),y
        sta ss_y+1
        iny
        lda (c_sp),y
        sta ss_x
        iny
        lda (c_sp),y
        sta ss_x+1
        iny
        lda (c_sp),y
        sta ss_frame
        iny
        lda (c_sp),y
        sta ss_shape
        iny
        lda (c_sp),y
        sta ss_slot
        jsr incsp8
        lda ss_slot
        cmp #SLOTS
        bcs @ret
        lda ss_shape
        cmp #SH_COUNT
        bcc @go
@ret:   rts
@go:    jsr _gfx_lm
        sta _lay_m
        lda ss_col
        and #15
        tax
        lda co_pic,x
        sta ss_co
        lda #0
        sta ss_glyph
        lda ss_shape
        cmp #SH_FIGURE+1
        bcs @art
        lda ss_slot             ; a player: gfx.c says which character
        jsr pusha
        lda ss_col
        jsr pusha
        lda ss_frame
        jsr _gfx_seat_glyph
        sta ss_glyph
        lda #<one_art
        sta ap
        lda #>one_art
        sta ap+1
        jmp @where
@art:   asl a                   ; the art for shape * 4 + frame & 3
        asl a
        sta t0
        lda ss_frame
        and #3
        ora t0
        tax
        lda _lay + LF_ART_AT,x
        cmp #$FF
        bne @have
@hide:  lda ss_slot
        jmp _spr_hide
@have:  clc
        adc #<(_lay + LF_ART)
        sta ap
        lda #>(_lay + LF_ART)
        adc #0
        sta ap+1

@where: lda ss_shape
        cmp #SH_CURSOR
        bne @scaled
        ldx #0                  ; a plot's own cells: its column (x 8 + 16 k)
        lda ss_x
        sec
        sbc #8
@pc:    cmp #16
        bcc @pcd
        sbc #16
        inx
        cpx #8
        bne @pc
@pcd:   lda _lay + LF_PLOT_C,x
        sta ss_c
        ldx #0                  ; its row (y 16 + 32 k)
        lda ss_y
        sec
        sbc #16
@pr:    cmp #32
        bcc @prd
        sbc #32
        inx
        cpx #4
        bne @pr
@prd:   lda _lay + LF_PLOT_R,x
        sta ss_r
        jmp @check

@scaled:
        ldx ss_shape            ; x + ax, y + ay (14 above the price line
        lda shape_ay,x          ; for a player in an auction)
        cpx #SH_SPECIES
        bne @ay
        ldy _lay_m
        cpy #LM_AUCT
        bne @ay
        lda #14
@ay:    clc
        adc ss_y
        pha
        lda ss_y+1
        adc #0
        tax
        pla
        jsr _lay_row
        cmp #OFF
        bne :+
        jmp hidess
:       sta ss_r
        ldx ss_shape
        lda shape_ax,x
        clc
        adc ss_x
        pha
        lda ss_x+1
        adc #0
        tax
        pla
        jsr _lay_col
        cmp #OFF
        bne :+
        jmp hidess
:       sta ss_c
        ldy #0                  ; the picture's middle: less w / 2, h / 2
        lda (ap),y
        lsr a
        sta t0
        lda ss_c
        sec
        sbc t0
        sta ss_c
        iny
        lda (ap),y
        lsr a
        sta t0
        lda ss_r
        sec
        sbc t0
        sta ss_r
        ldx _lay_m              ; the text screens' rows (the 48 x 12 folds them:
        lda _lay + LF_FOLLOW,x  ; a figure goes with the first of its pair)
        beq @check
        lda ss_r
        cmp #LAY_ROWS
        bcs @hide2
        and #$FE
        sta t1
        jsr trow
        cmp #LAY_HIDE
        beq @hide2
        and #$7F
        sta ss_r
        lda ss_c
        clc
        adc _lay + LF_TCOL,x
        sta ss_c

@check: lda ss_r                ; (as signed: past the left or the top is off)
        bmi @hide2
        ldy #1
        clc
        adc (ap),y
        cmp _gfx_rows
        beq @rok
        bcs @hide2
@rok:   lda ss_c
        bmi @hide2
        cmp _gfx_cols
        bcs @hide2
        ldx ss_slot             ; the same as it is: nothing to do
        lda ap
        cmp _spr_art_lo,x
        bne @new
        lda ap+1
        cmp _spr_art_hi,x
        bne @new
        lda ss_glyph
        cmp _spr_glyph,x
        bne @new
        lda ss_c
        cmp _spr_c,x
        bne @new
        lda ss_r
        cmp _spr_r,x
        bne @new
        lda ss_co
        cmp _spr_co,x
        bne @new
        rts
@hide2: lda ss_slot
        jmp _spr_hide
@new:   lda ap
        sta _spr_art_lo,x
        lda ap+1
        sta _spr_art_hi,x
        lda ss_glyph
        sta _spr_glyph,x
        lda ss_c
        sta _spr_c,x
        lda ss_r
        sta _spr_r,x
        lda ss_co
        sta _spr_co,x
        lda #1
        sta _spr_moved
        rts

; void spr_hide(uint8_t slot)
_spr_hide:
        cmp #SLOTS
        bcs @ret
        tax
        lda _spr_art_hi,x
        beq @ret
        lda #0
        sta _spr_art_hi,x
        lda #1
        sta _spr_moved
@ret:   rts

; ---- the town and the plots ------------------------------------------------
; void gfx_town(void): the layout's picture, run-length coded (a byte from
; 80h repeats the next, FFh ends a row), then its buildings' colours
_gfx_town:
        lda #G_MODE_TOWN
        jsr _gfx_wipe
        lda #<(_lay + LF_TOWN)
        sta tp
        lda #>(_lay + LF_TOWN)
        sta tp+1
        lda _lay + LF_TOWN_R0
        sta _cell_y
        clc
        adc _lay + LF_TOWN_H
        sta t3                  ; the row past it
        lda #0
        sta _cell_co
@row:   lda _lay + LF_TOWN_C0
        sta _cell_x
@next:  lda _cell_y
        cmp t3
        bcs @colour
        jsr tbyte
        cmp #$FF
        bne @run
        jsr _osi_clock
        inc _cell_y
        bne @row
@run:   ldx #1
        cmp #$80
        bcc @one
        and #$7F
        tax
        jsr tbyte
@one:   sta _cell_glyph
        stx t2
@put:   jsr _cell_put
        inc _cell_x
        dec t2
        bne @put
        beq @next
@colour:
        lda _osi_color
        beq @done
        ldx #0                  ; rectangles: c0, r0, c1, r1, colour
@rect:  lda _lay + LF_TOWN_RECTS + 2,x
        beq @done
        stx t3
        lda _lay + LF_TOWN_RECTS + 1,x
        sta _cell_y
@rrow:  ldx t3
        lda _lay + LF_TOWN_RECTS,x
        sta _cell_x
@rcell: jsr _cell_get
        sta _cell_glyph
        ldx t3
        lda _lay + LF_TOWN_RECTS + 4,x
        sta _cell_co
        jsr _cell_put
        ldx t3
        lda _cell_x
        inc _cell_x
        cmp _lay + LF_TOWN_RECTS + 2,x
        bne @rcell
        lda _cell_y
        inc _cell_y
        cmp _lay + LF_TOWN_RECTS + 3,x
        bne @rrow
        txa
        clc
        adc #5
        tax
        bne @rect
@done:  rts

tbyte:  ldy #0
        lda (tp),y
        inc tp
        bne @same
        inc tp+1
@same:  rts

; void plot_draw(uint8_t p): plot p as plot_look (a PlotLook) says, its
; owner plot_o (gfx.c's gfx_plot sets them)
LK_STORE = 0
LK_RIVER = 1
LK_MTNS  = 2
LK_OWNED = 3
LK_ICON  = 4
LK_DOTS  = 5
LK_COL   = 6
_plot_draw:
        pha
        jsr _osi_clock
        pla
        ldx #0                  ; its column, row: p = 9 r + c
@div:   cmp #9
        bcc @cr
        sbc #9
        inx
        bne @div
@cr:    tay
        lda _lay + LF_PLOT_C,y
        sta t3                  ; (its first column)
        sta _cell_x
        lda _lay + LF_PLOT_R,x
        sta _cell_y
        lda _plot_look
        sta tp
        lda _plot_look+1
        sta tp+1
        lda _lay + LF_PLOT_W
        ldx _lay + LF_PLOT_H    ; n = w * h
        sta t1
        lda #0
@wh:    clc
        adc t1
        dex
        bne @wh
        sta t2
        lda #0
        sta _cell_co
        ldy #LK_STORE
        lda (tp),y
        beq @land
        ldx t2                  ; the store: the layout's own
@st:    dex
        lda _lay + LF_STORE,x
        sta cells,x
        txa
        bne @st
        jmp @draw
@land:  ldx t2
        lda #SPACE
@clr:   dex
        sta cells,x
        bne @clr
        ldy #LK_RIVER
        lda (tp),y
        beq @mtn
        ldx #0
@riv:   ldy _lay + LF_PT_RIVER,x
        cpy t2
        bcs @mtn
        lda #G_RIVER
        sta cells,y
        inx
        cpx #4
        bne @riv
@mtn:   ldy #LK_MTNS
        lda (tp),y
        beq @owned
        tax
@m:     ldy _lay + LF_PT_MTN - 1,x
        lda #G_MTN
        sta cells,y
        dex
        bne @m
@owned: ldy #LK_OWNED
        lda (tp),y
        beq @draw
        ldy #LK_COL
        lda (tp),y
        and #15
        tax
        lda co_pic,x
        sta _cell_co
        ldy #LK_ICON
        lda (tp),y
        cmp #2                  ; ICON_FOOD .. ICON_MULE
        bcc @dots
        tax
        lda icon_g,x
        ldx _lay + LF_PT_ICON
        sta cells,x
@dots:  ldy #LK_DOTS
        lda (tp),y
        beq @mark
        ora #'0'
        ldx _lay + LF_PT_DOTS
        sta cells,x
@mark:  ldx _lay + LF_PT_OWNER
        ldy #LK_COL
        lda (tp),y
        cmp #C_WHITE
        bne @seat
        lda #G_CHECK            ; up for auction, a computer at work
        sta cells,x
        bne @draw
@seat:  lda _osi_color          ; (no colour: the owner's number)
        bne @draw
        lda _plot_o
        cmp #4
        bcs @draw
        ora #'1'
        sta cells,x
@draw:  ldx #0
        lda _lay + LF_PLOT_W
        sta t1
@cell:  lda cells,x
        sta _cell_glyph
        stx t0+0
        txa
        pha
        jsr _cell_put
        pla
        tax
        inc _cell_x
        dec t1
        bne @nx
        lda t3
        sta _cell_x
        inc _cell_y
        lda _lay + LF_PLOT_W
        sta t1
@nx:    inx
        cpx t2
        bne @cell
        rts

; ---- fills, lines, pictures ------------------------------------------------
; The columns of x .. x + w - 1 on screen lay_m: f_c0, f_c1 (off: 0)
span:   lda f_x
        clc
        adc f_w
        sec
        sbc #1
        ldx #0
        jsr _lay_col
        cmp #OFF
        bne :+
        lda #0
:       sta f_c1
        lda f_x
        ldx #0
        jsr _lay_col
        cmp #OFF
        bne :+
        lda #0
:       sta f_c0
        rts

; f_base = lay_m * 24, f_ebase = lay_m * 8 (and lay_m set)
mbase:  jsr _gfx_lm
        sta _lay_m
        asl a
        asl a
        asl a
        sta f_ebase
        asl a
        clc
        adc f_ebase
        sta f_base
        rts

; A = the line of eighth Y (0 the top) of screen row X
lineof: txa
        clc
        adc f_base
        stx t3
        tax
        lda _lay + LF_ROW_TOP,x
        sta t2
        tya
        clc
        adc f_ebase
        tax
        lda _lay + LF_ETAB,x
        clc
        adc t2
        ldx t3
        rts

; void gfx_fill(uint8_t x, uint8_t y, uint8_t w, uint8_t h, uint8_t col):
; bars stand on their bottom: a fill reaches down from its top, an erase
; (C_BLACK) up from its bottom, in eighths of a cell
_gfx_fill:
        sta f_col
        ldy #0
        lda (c_sp),y
        sta f_h
        iny
        lda (c_sp),y
        sta f_w
        iny
        lda (c_sp),y
        sta f_y
        iny
        lda (c_sp),y
        sta f_x
        jsr incsp4
        lda f_w
        beq @ret0
        lda f_h
        bne @go
@ret0:  rts
@go:    jsr mbase
        jsr span
        lda f_y
        clc
        adc f_h
        sta f_y1
        sec
        sbc #1
        ldx #0
        jsr _lay_row
        sta f_r1
        lda f_y
        ldx #0
        jsr _lay_row
        cmp #OFF
        bne :+
        lda #0
:       sta _cell_y
        lda f_col
        and #15
        tax
        lda co_pic,x
        sta f_co                ; (its 630 colour; f_col stays: C_BLACK erases)
@row:   jsr _osi_clock
        lda _cell_y
        cmp f_r1
        beq :+
        bcs @ret
:       cmp _gfx_rows
        bcs @ret
        ldy #0                  ; k: eighths above where it begins / ends
@k:     ldx _cell_y
        jsr lineof
        ldx f_col
        beq @erase
        cmp f_y
        bcs @kd
        bcc @kn
@erase: cmp f_y1
        bcs @kd
@kn:    iny
        cpy #8
        bne @k
@kd:    tya
        eor #$FF                ; 8 - k
        sec
        adc #8
        sta f_k
        lda f_c0
        sta _cell_x
@cell:  lda _cell_x
        cmp f_c1
        beq :+
        bcs @rown
:       cmp _gfx_cols
        bcs @rown
        jsr _cell_get
        ldy #8
@lev:   cmp fill_g,y
        beq @have
        dey
        bne @lev
@have:  ldx f_col               ; y: the level now
        beq @less
        cpy f_k                 ; a fill: the higher
        bcs @set
        ldy f_k
        bcc @set
@less:  cpy f_k                 ; an erase: the lower
        bcc @set
        ldy f_k
@set:   lda fill_g,y
        sta _cell_glyph
        lda #0
        cpy #0
        beq :+
        lda f_co
:       sta _cell_co
        jsr _cell_put
        inc _cell_x
        jmp @cell
@rown:  inc _cell_y
        jmp @row
@ret:   rts

; void gfx_hdots(uint8_t x, uint8_t y, uint8_t w, uint8_t col): a line on
; the eighth of its row (the auctions' price lines, the "needs" marks); two
; on a row are counted, and the row cleared when its last goes
_gfx_hdots:
        sta f_col
        jsr _osi_clock
        ldy #0
        lda (c_sp),y
        sta f_w
        iny
        lda (c_sp),y
        sta f_y
        iny
        lda (c_sp),y
        sta f_x
        jsr incsp3
        jsr mbase
        lda f_y
        ldx #0
        jsr _lay_row
        cmp _gfx_rows
        bcs @ret
        sta _cell_y
        tax
        ldy #0                  ; its eighth
@e:     iny
        jsr lineof
        cmp f_y
        beq @ein
        bcs @ed
@ein:   cpy #7
        bne @e
        iny
@ed:    dey
        tya
        eor #$FF
        sec
        adc #$87                ; $87 - e: the ROM's line on that eighth
        sta f_k
        jsr span
        ldx _cell_y
        lda f_col
        bne @draw
        lda _lines_on,x          ; off: only when its last goes
        beq @go
        dec _lines_on,x
        bne @ret
        beq @go
@draw:  lda f_w
        cmp #32
        bcc @go
        inc _lines_on,x
@go:    lda #0
        sta _cell_co
        lda f_c0
        sta _cell_x
@cell:  lda _cell_x
        cmp f_c1
        beq :+
        bcs @ret
:       cmp _gfx_cols
        bcs @ret
        jsr _cell_get
        cmp #$20
        beq @ok
        cmp #$80
        bcc @next               ; (never over a picture or text)
        cmp #$88
        bcs @next
@ok:    lda f_col
        beq :+
        lda f_k
        bne :++
:       lda #$20
:       sta _cell_glyph
        jsr _cell_put
@next:  inc _cell_x
        bne @cell
@ret:   rts

; void gfx_pic(uint8_t x, uint8_t y, uint8_t pic, uint8_t col)
_gfx_pic:
        sta f_col
        ldy #0
        lda (c_sp),y
        and #3
        tax
        lda pic_g,x
        sta _cell_glyph
        iny
        lda (c_sp),y
        sta f_y
        iny
        lda (c_sp),y
        sta f_x
        jsr incsp3
        jsr mbase
        lda f_x
        clc
        adc #4
        ldx #0
        jsr _lay_col
        sta _cell_x
        lda f_y
        clc
        adc #4
        ldx #0
        jsr _lay_row
        sta _cell_y
        lda f_col
        and #15
        tax
        lda co_pic,x
        sta _cell_co
        lda f_col
        bne :+
        lda #$20
        sta _cell_glyph
:       jmp _cell_put
