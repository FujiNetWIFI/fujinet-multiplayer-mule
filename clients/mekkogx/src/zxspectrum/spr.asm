; spr.asm -- a sprite part into the bitmap and back out (vram_zx.h's ZPart).
;
; A part is a TMS9918A sprite's 16 x 16 pattern (the left column's 16 lines,
; then the right column's), drawn at any pixel: each line's two bytes
; shifted right by x & 7 into three, the ones on the screen (skip, cnt)
; ORed into the bitmap, what was there saved first (3 bytes a line). Then
; the cells it covers take its colour as their ink (their attributes saved
; first): on a paper of its own colour, black (a light paper) or white;
; on black, its BRIGHT too (vram_zx.h's zfix and zattr).
;
; The ZPart's fields (vram_zx.h; keep them in step):
;   +0  scr   the bitmap at the first line, the first byte on the screen
;   +2  n     lines
;   +3  skip  the line's bytes left of the screen
;   +4  cnt   bytes on it
;   +5  sh    x & 7
;   +6  pat   the pattern's left column at the first line (the right 16 on)
;   +8  aat   the attribute of its top left cell
;   +10 acw   cells across, +11 ach cells down
;   +12 col   its colour (a ZX code: the colour + 8 if BRIGHT)
;   +13 save  48 bytes
;   +61 asave 9 bytes
;
; Down a line of the bitmap: H + 1, unless that leaves the cell row: then L
; + 32, and H back 8 unless that also leaves the third.

        SECTION code_user

        PUBLIC  _zs_blit, _zs_unblit
        EXTERN  spattr

        defc    P_SAVE = 13
        defc    P_ASAVE = 61

; void zs_blit(ZPart *p) __z88dk_fastcall
_zs_blit:
        push    ix
        push    iy
        push    hl
        pop     ix              ; the part
        ; the cells' colours (zxcell.asm's spattr)
        push    ix
        pop     hl
        ld      de,P_ASAVE
        add     hl,de
        push    hl
        pop     iy              ; the attributes' save
        ld      l,(ix+8)
        ld      h,(ix+9)        ; HL: the top left cell
        ld      c,(ix+11)       ; rows
za_row: push    hl
        ld      b,(ix+10)       ; cells
za_cell:
        ld      a,(hl)
        ld      (iy+0),a
        inc     iy
        ld      d,a
        ld      a,(ix+12)
        call    spattr
        ld      (hl),a
        inc     hl
        djnz    za_cell
        pop     hl
        ld      de,32
        add     hl,de
        dec     c
        jr      nz,za_row
        ; the pixels (after the colours: a frame the beam catches between
        ; the two shows the background in its colour, not it in the old ink)
        push    ix
        pop     hl
        ld      de,P_SAVE
        add     hl,de
        push    hl
        pop     iy              ; the save buffer
        ld      l,(ix+6)
        ld      h,(ix+7)        ; HL: the pattern
        ld      e,(ix+0)
        ld      d,(ix+1)        ; DE: the bitmap
        ld      b,(ix+2)        ; lines
zb_line:
        push    bc
        push    hl
        ld      c,(hl)          ; the left column's byte
        ld      a,16
        add     a,l
        ld      l,a
        jr      nc,zb_r
        inc     h
zb_r:   ld      b,(hl)          ; the right's
        ld      l,0             ; (the third byte)
        ld      a,(ix+5)
        or      a
        jr      z,zb_put
zb_sh:  srl     c
        rr      b
        rr      l
        dec     a
        jr      nz,zb_sh
zb_put: ld      a,c
        ld      (zt),a
        ld      a,b
        ld      (zt+1),a
        ld      a,l
        ld      (zt+2),a
        ld      hl,zt
        ld      c,(ix+3)        ; skip
        ld      b,0
        add     hl,bc
        ld      b,(ix+4)        ; cnt
        push    de
zb_b:   ld      a,(de)
        ld      (iy+0),a
        inc     iy
        or      (hl)
        ld      (de),a
        inc     hl
        inc     e
        djnz    zb_b
        pop     de
        ld      a,3
        sub     (ix+4)
        jr      z,zb_nx
zb_pad: inc     iy
        dec     a
        jr      nz,zb_pad
zb_nx:  pop     hl
        inc     hl              ; the pattern's next line
        call    down
        pop     bc
        djnz    zb_line
        pop     iy
        pop     ix
        ret

; void zs_unblit(ZPart *p) __z88dk_fastcall: what was under it, back
_zs_unblit:
        push    ix
        push    iy
        push    hl
        pop     ix
        ld      de,P_SAVE
        add     hl,de
        push    hl
        pop     iy
        ld      e,(ix+0)
        ld      d,(ix+1)
        ld      b,(ix+2)
zu_line:
        push    bc
        push    de
        ld      b,(ix+4)
zu_b:   ld      a,(iy+0)
        inc     iy
        ld      (de),a
        inc     e
        djnz    zu_b
        pop     de
        ld      a,3
        sub     (ix+4)
        jr      z,zu_nx
zu_pad: inc     iy
        dec     a
        jr      nz,zu_pad
zu_nx:  call    down
        pop     bc
        djnz    zu_line
        ; the cells' colours
        push    ix
        pop     hl
        ld      de,P_ASAVE
        add     hl,de           ; HL: the attributes' save
        ld      e,(ix+8)
        ld      d,(ix+9)        ; DE: the top left cell
        ld      c,(ix+11)
zv_row: push    de
        ld      b,(ix+10)
zv_cell:
        ld      a,(hl)
        ld      (de),a
        inc     hl
        inc     de
        djnz    zv_cell
        pop     de
        ld      a,32
        add     a,e
        ld      e,a
        jr      nc,zv_n
        inc     d
zv_n:   dec     c
        jr      nz,zv_row
        pop     iy
        pop     ix
        ret

; DE down a line of the bitmap (changes A)
down:   inc     d
        ld      a,d
        and     7
        ret     nz
        ld      a,e
        add     a,32
        ld      e,a
        ret     c
        ld      a,d
        sub     8
        ld      d,a
        ret

        SECTION bss_user
zt:     defs    3
