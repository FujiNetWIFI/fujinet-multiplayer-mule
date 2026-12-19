; zxdraw.asm -- vram_zx.h's busiest drawing, in assembler: a line's cells
; (zx_line_run, for line_cells) and a row of text (zx_text_run, for
; text_cells). A cell under a sprite part goes through zxcell.asm.

        SECTION code_user

        PUBLIC  _zx_line_run, _zx_text_run
        PUBLIC  _zl_cx1, _zl_cy, _zl_r, _zl_pic, _zl_lm, _zl_rm, _zl_c, _zl_m
        PUBLIC  _zt_x, _zt_y, _zt_k, _zt_a, _zt_s
        EXTERN  _zs_cov, _zs_line, _zs_put, _tms_font
        EXTERN  _zx_cx, _zx_cy, _zx_r, _zx_m, _zx_c, _zx_p, _zx_a

; A = the code (black 0) of the colour in attribute D: the ink (zx_ink) or
; the paper (zx_paper); E = 8 if BRIGHT (changes A)
zx_bright:
        ld      a,d
        and     $40
        rrca
        rrca
        rrca
        ld      e,a
        ret
zx_ink: ld      a,d
        and     7
        ret     z
        or      e
        ret
zx_paper:
        ld      a,d
        rrca
        rrca
        rrca
        and     7
        ret     z
        or      e
        ret

; NZ if cell (B, C) (column, row) is under a sprite part (zs_cov's bit)
; (changes A, HL, DE)
under:  ld      a,c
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
        jr      z,un_b
un_s:   srl     e
        dec     a
        jr      nz,un_s
un_b:   ld      a,(hl)
        and     e
        ret

; uint8_t zx_line_run(uint8_t cx) __z88dk_fastcall: line_cells' cells from
; cx to zl_cx1 of row zl_cy, their line zl_r: the pixels in zl_pic[cx]
; (masked by zl_lm in the first, zl_first, and zl_rm in the last) become
; colour zl_c where that is the cell's paper or ink (under a part:
; zs_line). The first cell that needs painting: its column (its pixels in
; zl_m); 255 when all are done. What an attribute means for zl_c (clear,
; set, paint) is worked out once for each attribute met (zl_ka, zl_kv).
_zx_line_run:
        ld      a,l
        ld      (zl_cx),a
        ld      a,255
        ld      (zl_kv),a       ; (no attribute worked out yet)
lr_cell:
        ld      a,(zl_cx)
        ld      b,a
        ld      a,(_zl_cx1)
        cp      b
        jr      nc,lr_go
        ld      l,255           ; done
        ret
lr_go:  ld      hl,(_zl_pic)
        ld      e,b
        ld      d,0
        add     hl,de
        ld      c,(hl)          ; the cell's pixels
        ld      a,(zl_first)
        cp      b
        jr      nz,lr_nf
        ld      a,(_zl_lm)
        and     c
        ld      c,a
lr_nf:  ld      a,(_zl_cx1)
        cp      b
        jr      nz,lr_nl
        ld      a,(_zl_rm)
        and     c
        ld      c,a
lr_nl:  ld      a,c
        or      a
        jp      z,lr_next
        ld      (_zl_m),a
        ; under a part? zs_cov[row][cx >> 3] & zbit[cx & 7]
        ld      a,(_zl_cy)
        add     a,a
        add     a,a
        ld      e,a
        ld      a,b
        rrca
        rrca
        rrca
        and     3
        add     a,e
        ld      e,a
        ld      d,0
        ld      hl,_zs_cov
        add     hl,de
        ld      c,(hl)
        ld      a,b
        and     7
        ld      e,a
        ld      hl,zbits
        add     hl,de
        ld      a,(hl)
        and     c
        jr      z,lr_open
        ; under a part: through it
        ld      a,b
        ld      (_zx_cx),a
        ld      a,(_zl_cy)
        ld      (_zx_cy),a
        ld      a,(_zl_r)
        ld      (_zx_r),a
        ld      a,(_zl_m)
        ld      (_zx_m),a
        ld      a,(_zl_c)
        ld      (_zx_c),a
        push    bc
        call    _zs_line
        pop     bc
        ld      a,l
        or      a
        jr      nz,lr_next
lr_paint:
        ld      l,b             ; this one wants painting
        ret
lr_open:
        ; the attribute: 5800h + row * 32 + column
        ld      a,(_zl_cy)
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      e,b
        ld      d,$58
        add     hl,de
        ld      a,(hl)
        ld      e,a
        ld      hl,zl_ka
        cp      (hl)
        jr      nz,lr_work
        ld      a,(zl_kv)
        cp      255
        jr      nz,lr_kv
        ld      a,e             ; (none worked out yet: this attribute)
lr_work:
        ld      (hl),a          ; worked out for this attribute:
        call    lr_mean
        ld      (zl_kv),a
lr_kv:  or      a
        jr      z,lr_clr
        dec     a
        jr      nz,lr_paint
        call    lr_byte
        ld      a,(_zl_m)
        or      (hl)
        ld      (hl),a
        jr      lr_next
lr_clr: call    lr_byte
        ld      a,(_zl_m)
        cpl
        and     (hl)
        ld      (hl),a
lr_next:
        ld      hl,zl_cx
        inc     (hl)
        jp      lr_cell

; A = what attribute A means for colour zl_c: 0 clear (its paper), 1 set
; (its ink; zfix: another code of the paper's colour is shown black or
; white), 2 paint (changes DE, HL)
lr_mean:
        ld      d,a
        call    zx_bright
        call    zx_paper
        ld      h,a             ; H: the paper's code
        ld      a,(_zl_c)
        cp      h
        ld      a,0
        ret     z               ; the paper's: clear
        call    zx_ink
        cp      h
        jr      z,lm_p          ; (one colour: painted)
        ld      l,a             ; L: the ink's code
        ld      a,(_zl_c)       ; zfix
        ld      e,a
        and     7
        ld      d,a
        ld      a,h
        and     7
        cp      d
        jr      nz,lm_fx
        ld      a,e
        cp      h
        jr      z,lm_fx
        ld      a,h
        and     7
        cp      4
        ld      e,0
        jr      nc,lm_fx
        ld      e,15
lm_fx:  ld      a,e
        and     7
        ld      d,a
        ld      a,l
        and     7
        cp      d
        ld      a,1
        ret     z               ; the ink's: set
lm_p:   ld      a,2
        ret

; HL: the bitmap's byte of cell (B, zl_cy), line zl_r (changes A)
lr_byte:
        ld      a,(_zl_cy)
        ld      l,a
        and     $18
        or      $40
        ld      h,a
        ld      a,(_zl_r)
        add     a,h
        ld      h,a
        ld      a,l
        and     7
        rrca
        rrca
        rrca
        or      b
        ld      l,a
        ret

zbits:  defb    $80, $40, $20, $10, $08, $04, $02, $01

; void zx_text_run(void): zt_k cells from (zt_x, zt_y): the characters at
; zt_s (or blanks, zt_s 0), in attribute zt_a. The font (the art's) is in.
_zx_text_run:
        ld      a,(_zt_k)
        or      a
        ret     z
lt_cell:
        ; the glyph: zx_p
        ld      hl,(_zt_s)
        ld      a,h
        or      l
        jr      nz,lt_ch
        ld      hl,_zx_p
        ld      b,8
lt_z:   ld      (hl),a
        inc     hl
        djnz    lt_z
        jr      lt_put
lt_ch:  ld      a,(hl)
        inc     hl
        ld      (_zt_s),hl
        cp      'a'
        jr      c,lt_u
        cp      'z'+1
        jr      nc,lt_u
        sub     32
lt_u:   cp      32
        jr      c,lt_q
        cp      96
        jr      c,lt_g
lt_q:   ld      a,'?'
lt_g:   sub     32
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,_tms_font
        add     hl,de
        ld      de,_zx_p
        ld      bc,8
        ldir
lt_put: ld      a,(_zt_x)
        ld      b,a
        ld      a,(_zt_y)
        ld      c,a
        push    bc
        call    under
        pop     bc
        jr      z,lt_open
        ld      a,b
        ld      (_zx_cx),a
        ld      a,c
        ld      (_zx_cy),a
        ld      a,(_zt_a)
        ld      (_zx_a),a
        call    _zs_put
        jr      lt_next
lt_open:
        ; the bitmap: 8 lines, then the attribute
        ld      a,c
        and     $18
        or      $40
        ld      h,a
        ld      a,c
        and     7
        rrca
        rrca
        rrca
        or      b
        ld      l,a
        push    bc
        ld      de,_zx_p
        ld      b,8
lt_w:   ld      a,(de)
        ld      (hl),a
        inc     de
        inc     h
        djnz    lt_w
        pop     bc
        ld      l,c
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      e,b
        ld      d,$58
        add     hl,de
        ld      a,(_zt_a)
        ld      (hl),a
lt_next:
        ld      hl,_zt_x
        inc     (hl)
        ld      hl,_zt_k
        dec     (hl)
        jp      nz,lt_cell
        ret

        SECTION bss_user
zl_cx:          defs    1
zl_ka:          defs    1
zl_kv:          defs    1
zl_first:       defs    1
_zl_cx1:        defs    1
_zl_cy:         defs    1
_zl_r:          defs    1
_zl_pic:        defs    2
_zl_lm:         defs    1
_zl_rm:         defs    1
_zl_c:          defs    1
_zl_m:          defs    1
_zt_x:          defs    1
_zt_y:          defs    1
_zt_k:          defs    1
_zt_a:          defs    1
_zt_s:          defs    2

        PUBLIC  _zl_first
        defc    _zl_first = zl_first

; ---- the collapse (vram_zx.h's cell_put) -----------------------------------
; void zx_collapse(const uint8_t *o) __z88dk_fastcall: a cell's 8 pattern
; bytes and 8 colour bytes (a pair of ZX codes a row, ink << 4 | paper)
; brought down to one pair: zx_p[8], zx_a. The commonest code is the paper,
; the commonest of another colour the ink (with none, another code of the
; paper's colour, shown black or white: zfix); a pixel goes by its code,
; then by its colour, else keeps its side (set: the ink).

        SECTION code_user

        PUBLIC  _zx_collapse
        EXTERN  _popc

_zx_collapse:
        ld      (zc_o),hl
        ; the histogram: zh[code] += pixels
        ld      hl,zh
        ld      b,16
zc_clr: ld      (hl),0
        inc     hl
        djnz    zc_clr
        ld      hl,(zc_o)
        ld      b,8
zc_h:   push    bc
        push    hl
        ld      a,(hl)          ; the pattern
        ld      e,a
        ld      d,0
        ld      hl,_popc
        add     hl,de
        ld      c,(hl)          ; C: its pixels
        pop     hl
        push    hl
        ld      de,8
        add     hl,de
        ld      a,(hl)          ; the colours
        push    af
        rrca
        rrca
        rrca
        rrca
        and     15
        ld      e,a
        ld      d,0
        ld      hl,zh
        add     hl,de
        ld      a,(hl)
        add     a,c
        ld      (hl),a          ; the ink's += pixels
        pop     af
        and     15
        ld      e,a
        ld      hl,zh
        add     hl,de
        ld      a,8
        sub     c
        add     a,(hl)
        ld      (hl),a          ; the paper's += 8 - pixels
        pop     hl
        inc     hl
        pop     bc
        djnz    zc_h
        ; the paper: the commonest (the first of the most)
        ld      hl,zh
        ld      c,0             ; the best's code
        ld      d,(hl)          ; ... its count
        ld      b,1
zc_p:   inc     hl
        ld      a,(hl)
        cp      d
        jr      c,zc_pn
        jr      z,zc_pn
        ld      d,a
        ld      c,b
zc_pn:  inc     b
        ld      a,b
        cp      16
        jr      nz,zc_p
        ld      a,c
        ld      (zc_paper),a
        ; the ink's source: the commonest of another colour
        and     7
        ld      e,a             ; E: the paper's colour
        ld      a,255
        ld      (zc_isrc),a
        ld      hl,zh
        ld      d,0             ; the best count
        ld      b,0
zc_i:   ld      a,b
        and     7
        cp      e
        jr      z,zc_in
        ld      a,(hl)
        cp      d
        jr      c,zc_in
        jr      z,zc_in
        ld      d,a
        ld      a,b
        ld      (zc_isrc),a
zc_in:  inc     hl
        inc     b
        ld      a,b
        cp      16
        jr      nz,zc_i
        ld      a,(zc_isrc)
        inc     a
        jr      nz,zc_fixi
        ; none: another code of the paper's own colour (the last there is)
        ld      hl,zh
        ld      b,0
        ld      a,(zc_paper)
        ld      c,a
zc_s:   ld      a,b
        cp      c
        jr      z,zc_sn
        ld      a,(hl)
        or      a
        jr      z,zc_sn
        ld      a,b
        ld      (zc_isrc),a
zc_sn:  inc     hl
        inc     b
        ld      a,b
        cp      16
        jr      nz,zc_s
zc_fixi: ; the ink: zfix(isrc, paper), or zfix(15, paper) with none
        ld      a,(zc_isrc)
        cp      255
        jr      nz,zc_f
        ld      a,15
zc_f:   ld      b,a
        ld      a,(zc_paper)
        ld      c,a
        call    zfix
        ld      (zc_ink),a
        ; the lines
        ld      hl,(zc_o)
        ld      de,_zx_p
        ld      b,8
zc_l:   push    bc
        push    hl
        push    de
        ld      a,(hl)
        ld      (zc_v),a
        ld      de,8
        add     hl,de
        ld      a,(hl)
        push    af
        rrca
        rrca
        rrca
        rrca
        and     15
        ld      c,1
        call    zside           ; the set pixels' side
        ld      (zc_fs),a
        pop     af
        and     15
        ld      c,0
        call    zside           ; the clear ones'
        ld      c,a
        ld      a,(zc_v)
        ld      b,a
        xor     a
        ld      hl,zc_fs
        bit     0,(hl)
        jr      z,zc_l1
        ld      a,b
zc_l1:  bit     0,c
        jr      z,zc_l2
        ld      c,a
        ld      a,b
        cpl
        or      c
zc_l2:  pop     de
        ld      (de),a
        inc     de
        pop     hl
        inc     hl
        pop     bc
        djnz    zc_l
        ; the attribute: zattr(ink, paper)
        ld      a,(zc_ink)
        ld      b,a
        ld      a,(zc_paper)
        ld      c,a
        call    zattr
        ld      (_zx_a),a
        ret

; A = zfix(B, C): colour B over a paper C of its own colour (another code
; of it): black on a light paper, white on a dark one; else B
zfix:   ld      a,b
        cp      c
        ret     z
        and     7
        ld      d,a
        ld      a,c
        and     7
        cp      d
        ld      a,b
        ret     nz
        ld      a,c
        and     7
        cp      4
        ld      a,0
        ret     nc
        ld      a,15
        ret

; A = zattr(B, C): ink B, paper C (codes): the paper's BRIGHT, unless it is
; black (then the ink's)
zattr:  ld      a,c
        and     7
        ld      a,c
        jr      nz,za_p
        ld      a,b
za_p:   and     8               ; BRIGHT's bit: 8 -> 40h
        rlca
        rlca
        rlca
        ld      d,a
        ld      a,c
        and     7
        rlca
        rlca
        rlca
        or      d
        ld      d,a
        ld      a,b
        and     7
        or      d
        ret

; A = zside(A, C): the side of a pixel of code A (C its side when nothing
; else says): the paper's code 0, the ink's source 1, the paper's colour 0,
; the ink's colour 1
zside:  ld      d,a
        ld      a,(zc_paper)
        cp      d
        ld      a,0
        ret     z
        ld      a,(zc_isrc)
        cp      d
        ld      a,1
        ret     z
        ld      a,d
        and     7
        ld      e,a
        ld      a,(zc_paper)
        and     7
        cp      e
        ld      a,0
        ret     z
        ld      a,(zc_ink)
        and     7
        cp      e
        ld      a,1
        ret     z
        ld      a,c
        ret

        SECTION bss_user
zh:             defs    16
zc_o:           defs    2
zc_paper:       defs    1
zc_isrc:        defs    1
zc_ink:         defs    1
zc_v:           defs    1
zc_fs:          defs    1
