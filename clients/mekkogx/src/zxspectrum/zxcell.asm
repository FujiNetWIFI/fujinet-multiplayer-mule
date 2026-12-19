; zxcell.asm -- a cell's background under the sprites (vram_zx.h).
;
; The sprite parts on the screen (vram_zx.h's zs_parts, zs_n of them, in the order
; drawn) each keep what was under their pixels (save: 3 bytes a line) and
; the attributes of the cells they colour (asave). Drawing on the background
; never takes them off: a cell is read and written through them.
;
;   zs_get  the background of cell (zx_cx, zx_cy) into zx_p[8], zx_a: each
;           line's byte from the first part drawn whose pixels are on it
;           (later parts saved the earlier ones' pixels too), else the
;           screen's; the attribute from the first part over the cell, else
;           the screen's
;   zs_put  zx_p[8], zx_a as the background of the cell: into the parts over
;           it in the order drawn (each one's save is what is under it: the
;           background and the parts before), then onto the screen, each
;           part's pixels ORed in and its colour as the ink (spattr)
;   zs_line one line of the cell: pixels zx_m become colour zx_c, when that
;           is the background cell's paper or ink (L 1; else L 0, nothing
;           done): its byte from the first part whose pixels are on it (else
;           the screen's), changed, then through the parts' saves again and
;           onto the screen
;   zs_cover  zs_cov[24][4]: a bit for each cell a part colours
;
; The ZPart's fields (vram_zx.h; keep them in step with spr.asm too):
;   +0  scr   +2 n (lines)  +3 skip  +4 cnt  +5 sh  +6 pat  +8 aat
;   +10 acw  +11 ach  +12 col  +13 save[48]  +61 asave[9]
;   +70 y0l (its first line)  +71 cx0  +72 cy0  +73 cx1  +74 cy1
;   +75 xs (the column of its first byte on the screen)

        SECTION code_user

        PUBLIC  _zs_get, _zs_put, _zs_line, _zs_cover, spattr, spbits
        PUBLIC  _zx_cx, _zx_cy, _zx_p, _zx_a, _zx_r, _zx_m, _zx_c
        EXTERN  _zs_parts, _zs_n, _zs_cov

        defc    ZP_SIZE = 81
        defc    P_SAVE = 13
        defc    P_ASAVE = 61
        defc    P_Y0L = 70
        defc    P_CX0 = 71
        defc    P_CY0 = 72
        defc    P_CX1 = 73
        defc    P_CY1 = 74
        defc    P_XS = 75

; HL: the bitmap at cell (zx_cx, zx_cy)'s first line (changes A)
cell_scr:
        ld      a,(_zx_cy)
        ld      h,a
        and     $18
        or      $40
        ld      l,a             ; (the third's bits, as H's)
        ld      a,h
        and     7
        rrca
        rrca
        rrca                    ; (cy & 7) << 5
        ld      h,l
        ld      l,a
        ld      a,(_zx_cx)
        or      l
        ld      l,a
        ret

; HL: cell (zx_cx, zx_cy)'s attribute (changes A, DE)
cell_att:
        ld      a,(_zx_cy)
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      a,(_zx_cx)
        ld      e,a
        ld      d,$58
        add     hl,de
        ret

; Does part IX cover the cell (its cells)? NC yes, C no (changes A)
covers: ld      a,(_zx_cx)
        cp      (ix+P_CX0)
        ret     c
        ld      a,(ix+P_CX1)
        ld      e,a
        ld      a,(_zx_cx)
        cp      e
        jr      z,cv_y
        ccf
        ret     c               ; cx > cx1
cv_y:   ld      a,(_zx_cy)
        cp      (ix+P_CY0)
        ret     c
        ld      a,(ix+P_CY1)
        ld      e,a
        ld      a,(_zx_cy)
        cp      e
        ret     z
        ccf
        ret

; IY: part IX's asave entry for the cell (changes A, DE)
asave_at:
        ld      a,(_zx_cy)
        sub     (ix+P_CY0)
        ld      d,a             ; rows down
        ld      a,(_zx_cx)
        sub     (ix+P_CX0)
        ld      e,(ix+10)       ; acw
        inc     d
as_m:   dec     d
        jr      z,as_d
        add     a,e
        jr      as_m
as_d:   ld      e,a
        ld      d,0
        push    ix
        pop     iy
        add     iy,de
        ld      de,P_ASAVE
        add     iy,de
        ret

; Is the cell's column one of part IX's bytes? Z no ... NZ: A = the byte's
; index in a save line (cx - xs)
in_cols:
        ld      a,(_zx_cx)
        sub     (ix+P_XS)
        jr      c,ic_no
        cp      (ix+4)          ; cnt
        jr      nc,ic_no
        ld      (ic_j),a
        or      $80             ; (NZ)
        ret
ic_no:  xor     a
        ret

; Line r (B = 0..7) of the cell: is it one of part IX's lines? C no; NC:
; A = its line in the part (changes A, E)
in_line:
        ld      a,(_zx_cy)
        add     a,a
        add     a,a
        add     a,a
        add     a,b             ; the screen's line
        sub     (ix+P_Y0L)
        ret     c
        cp      (ix+2)          ; n
        ccf
        ret

; void zs_get(void)
_zs_get:
        push    ix
        push    iy
        call    cell_scr
        ld      de,_zx_p
        ld      b,8
zg_l:   ld      a,(hl)
        ld      (de),a
        inc     de
        inc     h
        djnz    zg_l
        call    cell_att
        ld      a,(hl)
        ld      (_zx_a),a
        xor     a
        ld      (zg_att),a      ; the attribute not yet taken from a part
        ld      (zg_rows),a     ; nor any line
        ld      ix,_zs_parts
        ld      a,(_zs_n)
        or      a
        jr      z,zg_x
        ld      c,a
zg_part:
        call    covers
        jr      c,zg_next
        ld      a,(zg_att)
        or      a
        jr      nz,zg_px
        inc     a
        ld      (zg_att),a
        call    asave_at
        ld      a,(iy+0)
        ld      (_zx_a),a
zg_px:  call    in_cols
        jr      z,zg_next
        ld      b,0             ; the cell's lines
zg_ln:  push    bc
        call    in_line
        jr      c,zg_lx
        ld      e,a             ; the part's line
        ld      a,(zg_rows)     ; taken already?
        ld      c,b
        inc     c
        ld      d,a
zg_bit: rrc     d
        dec     c
        jr      nz,zg_bit
        jr      c,zg_lx         ; (bit b of zg_rows was set)
        ; zx_p[b] = save[line * 3 + j]
        ld      a,e
        add     a,a
        add     a,e             ; line * 3
        ld      hl,ic_j
        add     a,(hl)
        ld      e,a
        ld      d,0
        push    ix
        pop     hl
        add     hl,de
        ld      de,P_SAVE
        add     hl,de
        ld      a,(hl)
        ld      hl,_zx_p
        ld      e,b
        ld      d,0
        add     hl,de
        ld      (hl),a
        ld      hl,zg_rows      ; (bit b now taken)
        ld      a,1
        inc     b
zg_sb:  dec     b
        jr      z,zg_sd
        add     a,a
        jr      zg_sb
zg_sd:  or      (hl)
        ld      (hl),a
zg_lx:  pop     bc
        inc     b
        ld      a,b
        cp      8
        jr      nz,zg_ln
zg_next:
        ld      de,ZP_SIZE
        add     ix,de
        dec     c
        jr      nz,zg_part
zg_x:   pop     iy
        pop     ix
        ret

; void zs_put(void)
_zs_put:
        push    ix
        push    iy
        ld      hl,_zx_p        ; the working lines: the background
        ld      de,zp_v
        ld      bc,8
        ldir
        ld      a,(_zx_a)
        ld      (zp_a),a
        ld      ix,_zs_parts
        ld      a,(_zs_n)
        or      a
        jr      z,zp_out
        ld      c,a
zp_part:
        push    bc
        call    covers
        jr      c,zp_next
        call    asave_at        ; its attribute save: what is under it
        ld      a,(zp_a)
        ld      (iy+0),a
        ld      d,a
        ld      a,(ix+12)
        call    spattr          ; and its colour over that
        ld      (zp_a),a
        call    in_cols
        jr      z,zp_next
        ld      b,0
zp_ln:  push    bc
        call    in_line
        jr      c,zp_lx
        ld      e,a             ; the part's line
        ld      (zp_line),a
        ld      a,e
        add     a,a
        add     a,e
        ld      hl,ic_j
        add     a,(hl)
        ld      e,a
        ld      d,0
        push    ix
        pop     hl
        add     hl,de
        ld      de,P_SAVE
        add     hl,de           ; HL: its save byte
        push    hl
        ld      hl,zp_v
        ld      e,b
        ld      d,0
        add     hl,de           ; the line's working byte
        ex      (sp),hl
        ex      de,hl           ; DE: the save byte
        pop     hl              ; HL: the working byte
        ld      a,(hl)
        ld      (de),a          ; what is under it
        push    hl
        ld      a,(zp_line)
        call    spbits          ; its pixels there
        pop     hl
        or      (hl)
        ld      (hl),a
zp_lx:  pop     bc
        inc     b
        ld      a,b
        cp      8
        jr      nz,zp_ln
zp_next:
        ld      de,ZP_SIZE
        add     ix,de
        pop     bc
        dec     c
        jr      nz,zp_part
zp_out: call    cell_scr
        ld      de,zp_v
        ld      b,8
zp_w:   ld      a,(de)
        ld      (hl),a
        inc     de
        inc     h
        djnz    zp_w
        call    cell_att
        ld      a,(zp_a)
        ld      (hl),a
        pop     iy
        pop     ix
        ret

; uint8_t zs_line(void)
_zs_line:
        push    ix
        push    iy
        ; the background's attribute: the first part over the cell's save
        call    cell_att
        ld      a,(hl)
        ld      (zl_a),a
        ld      ix,_zs_parts
        ld      a,(_zs_n)
        or      a
        jr      z,zl_dec
        ld      c,a
zl_att: call    covers
        jr      c,zl_an
        call    asave_at
        ld      a,(iy+0)
        ld      (zl_a),a
        jr      zl_dec
zl_an:  ld      de,ZP_SIZE
        add     ix,de
        dec     c
        jr      nz,zl_att
zl_dec: ; its paper and ink as codes (black 0): clear for the paper's, set for
        ; the ink's (a colour of the paper's own: shown black or white)
        ld      a,(zl_a)
        ld      d,a
        and     $40
        rrca
        rrca
        rrca
        ld      e,a             ; BRIGHT: 8
        ld      a,d
        rrca
        rrca
        rrca
        and     7
        jr      z,zl_pb
        or      e
zl_pb:  ld      b,a             ; the paper's code
        ld      a,d
        and     7
        jr      z,zl_ib
        or      e
zl_ib:  ld      c,a             ; the ink's
        ld      a,(_zx_c)
        cp      b
        ld      a,0
        jr      z,zl_go         ; the paper's: clear
        ld      a,b
        cp      c
        jp      z,zl_no         ; (one colour: painted)
        ld      a,(_zx_c)
        ld      e,a
        and     7
        ld      d,a
        ld      a,b
        and     7
        cp      d
        jr      nz,zl_fx
        ld      a,e
        cp      b
        jr      z,zl_fx
        ld      a,b             ; (zfix: another code of the paper's colour)
        and     7
        cp      4
        ld      e,0
        jr      nc,zl_fx
        ld      e,15
zl_fx:  ld      a,e
        and     7
        ld      d,a
        ld      a,c
        and     7
        cp      d
        jp      nz,zl_no
        ld      a,1             ; the ink's: set
zl_go:  ld      (zl_set),a
        ; the line's byte: from the first part whose pixels are on it
        call    cell_scr
        ld      a,(_zx_r)
        add     a,h
        ld      h,a
        ld      (zl_scr),hl
        ld      a,(hl)
        ld      (zl_v),a
        xor     a
        ld      (zl_got),a
        ld      ix,_zs_parts
        ld      a,(_zs_n)
        or      a
        jr      z,zl_chg
        ld      c,a
zl_find:
        push    bc
        call    covers
        jr      c,zl_fn
        call    in_cols
        jr      z,zl_fn
        ld      a,(_zx_r)
        ld      b,a
        call    in_line
        jr      c,zl_fn
        call    save_at         ; HL: its save byte
        ld      a,(hl)
        ld      (zl_v),a
        pop     bc
        jr      zl_chg
zl_fn:  ld      de,ZP_SIZE
        add     ix,de
        pop     bc
        dec     c
        jr      nz,zl_find
zl_chg: ld      a,(_zx_m)
        ld      e,a
        ld      a,(zl_set)
        or      a
        ld      a,(zl_v)
        jr      z,zl_clr
        or      e
        jr      zl_put
zl_clr: ld      d,a
        ld      a,e
        cpl
        and     d
zl_put: ld      (zl_v),a
        ; through the parts' saves, their pixels ORed in after each
        ld      ix,_zs_parts
        ld      a,(_zs_n)
        or      a
        jr      z,zl_out
        ld      c,a
zl_thr: push    bc
        call    covers
        jr      c,zl_tn
        call    in_cols
        jr      z,zl_tn
        ld      a,(_zx_r)
        ld      b,a
        call    in_line
        jr      c,zl_tn
        ld      (zp_line),a
        call    save_at
        ld      a,(zl_v)
        ld      (hl),a
        ld      a,(zp_line)
        call    spbits
        ld      hl,zl_v
        or      (hl)
        ld      (hl),a
zl_tn:  ld      de,ZP_SIZE
        add     ix,de
        pop     bc
        dec     c
        jr      nz,zl_thr
zl_out: ld      hl,(zl_scr)
        ld      a,(zl_v)
        ld      (hl),a
        ld      l,1
        jr      zl_x
zl_no:  ld      l,0
zl_x:   pop     iy
        pop     ix
        ret

; HL: part IX's save byte for its line A, byte ic_j (changes A, DE)
save_at:
        ld      e,a
        add     a,a
        add     a,e
        ld      hl,ic_j
        add     a,(hl)
        ld      e,a
        ld      d,0
        push    ix
        pop     hl
        add     hl,de
        ld      de,P_SAVE
        add     hl,de
        ret

; A = part IX's pixels on byte ic_j of its line A (changes BC, DE, HL)
spbits: ld      l,(ix+6)
        ld      h,(ix+7)
        ld      e,a
        ld      d,0
        add     hl,de
        ld      c,(hl)          ; left
        ld      e,16
        add     hl,de
        ld      b,(hl)          ; right
        ld      l,0
        ld      a,(ix+5)
        or      a
        jr      z,sb_p
sb_s:   srl     c
        rr      b
        rr      l
        dec     a
        jr      nz,sb_s
sb_p:   ld      a,(ix+3)        ; skip
        ld      e,a
        ld      a,(ic_j)
        add     a,e             ; which of the three
        or      a
        jr      nz,sb_1
        ld      a,c
        ret
sb_1:   dec     a
        ld      a,b
        ret     z
        ld      a,l
        ret

; A = the attribute D with colour A over it as the ink: on a paper of its
; own colour, black (a light paper) or white; on black, its BRIGHT too
; (vram_zx.h's zfix and zattr; changes E)
spattr: ld      e,a             ; the colour (a ZX code)
        ld      a,d
        and     $38
        jr      z,sa_blk
        rrca
        rrca
        rrca                    ; the paper's colour (1-7)
        push    bc
        ld      c,a
        ld      a,e
        and     7
        cp      c
        jr      nz,sa_set
        ld      a,c
        cp      4
        ld      a,0
        jr      nc,sa_set
        ld      a,7
sa_set: pop     bc
        ld      e,a
        ld      a,d
        and     $F8
        or      e
        ret
sa_blk: ld      a,e
        and     8
        jr      z,sa_nb
        ld      a,$40
sa_nb:  push    bc
        ld      c,a
        ld      a,e
        and     7
        or      c
        pop     bc
        ld      e,a
        ld      a,d
        and     $B8
        or      e
        ret

; void zs_cover(void): zs_cov from the parts on the screen
_zs_cover:
        push    ix
        ld      hl,_zs_cov
        ld      de,_zs_cov+1
        ld      bc,95
        ld      (hl),0
        ldir
        ld      a,(_zs_n)
        or      a
        jr      z,zc_x
        ld      ix,_zs_parts
zc_part:
        push    af
        ld      c,(ix+P_CY0)
zc_row: ld      b,(ix+P_CX0)
zc_cell:
        ; zs_cov[c][b >> 3] |= 80h >> (b & 7)
        ld      a,c
        add     a,a
        add     a,a
        ld      l,a
        ld      a,b
        rrca
        rrca
        rrca
        and     3
        add     a,l
        ld      l,a
        ld      h,0
        ld      de,_zs_cov
        add     hl,de
        ld      a,b
        and     7
        ld      e,$80
        jr      z,zc_b
zc_sh:  srl     e
        dec     a
        jr      nz,zc_sh
zc_b:   ld      a,(hl)
        or      e
        ld      (hl),a
        ld      a,b
        inc     b
        cp      (ix+P_CX1)
        jr      nz,zc_cell
        ld      a,c
        inc     c
        cp      (ix+P_CY1)
        jr      nz,zc_row
        ld      de,ZP_SIZE
        add     ix,de
        pop     af
        dec     a
        jr      nz,zc_part
zc_x:   pop     ix
        ret

        SECTION bss_user
_zx_cx:         defs    1
_zx_cy:         defs    1
_zx_p:          defs    8
_zx_a:          defs    1
zg_att:         defs    1
zg_rows:        defs    1
ic_j:           defs    1
zp_v:           defs    8
zp_a:           defs    1
zp_line:        defs    1
_zx_r:          defs    1
_zx_m:          defs    1
_zx_c:          defs    1
zl_a:           defs    1
zl_set:         defs    1
zl_v:           defs    1
zl_got:         defs    1
zl_scr:         defs    2
