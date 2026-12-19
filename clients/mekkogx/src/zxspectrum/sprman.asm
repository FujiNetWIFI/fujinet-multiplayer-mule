; sprman.asm -- vram_zx.h's sprite bookkeeping, in assembler: the patterns'
; extents (spr_pattern), this flush's parts (sat_put), and what changed
; drawn again (sat_end). The drawing itself is spr.asm's; the cells under
; the parts, zxcell.asm's.
;
; A part is a VDP sprite of the TMS9918A's (n = slot * 4 + its place in the
; slot); a slot's parts are redrawn together. A flush redraws the slots
; whose parts moved, changed colour or pattern, came or went; all of them
; when one of those meets another slot (each part's save holds what the
; ones drawn before it left). The others stay as they are.
;
; zs_parts: the parts on the screen in the order drawn (ZPart, ZP_SIZE bytes, the
; fields as zxcell.asm lists them, then +76 num, +77 x, +79 y).

        SECTION code_user

        PUBLIC  _spr_pattern, _sat_put, _sat_end
        PUBLIC  _zpat, _ztop, _zbot, _zwid, _zpnew, _zq_n, _zs_flushes, _zs_alls, _zs_drawn, _zs_over
        EXTERN  _zs_parts, _zs_n, _zs_blit, _zs_unblit, _zs_cover

        defc    ZP_SIZE = 81
        defc    ZS_MAX = 16
        defc    NPAT = 40               ; SPR_SLOTS * 4
        defc    NSLOT = 10
        defc    P_Y0L = 70
        defc    P_CX0 = 71
        defc    P_CY0 = 72
        defc    P_CX1 = 73
        defc    P_CY1 = 74
        defc    P_XS = 75
        defc    P_NUM = 76
        defc    P_X = 77
        defc    P_Y = 79

; ---- spr_pattern ------------------------------------------------------------
; void spr_pattern(uint8_t n, const uint8_t *pat, uint8_t col): pattern n
; kept (32 bytes: the left column's 16 lines, then the right's), its first
; and last lines used and its width (to the rightmost pixel), and marked new
_spr_pattern:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)          ; n
        ld      (sp_n),a
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)          ; pat
        push    de
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,_zpat
        add     hl,de
        ex      de,hl           ; DE: zpat[n]
        pop     hl              ; HL: pat
        push    hl
        ld      bc,32
        ldir
        pop     hl
        ; the columns ORed; the first and last lines with a pixel
        push    hl
        ld      b,16
        xor     a
sp_lo:  or      (hl)
        inc     hl
        djnz    sp_lo
        ld      (sp_lo_),a      ; the left column's
        ld      b,16
        xor     a
sp_rl:  or      (hl)
        inc     hl
        djnz    sp_rl
        ld      (sp_ro),a       ; the right's
        pop     hl
        ld      de,16
        ld      c,0             ; the first line with a pixel (16: none)
sp_t:   ld      a,(hl)
        add     hl,de
        or      (hl)
        sbc     hl,de           ; (C clear after the or; A kept)
        or      a
        jr      nz,sp_tf
        inc     hl
        inc     c
        ld      a,c
        cp      16
        jr      nz,sp_t
sp_tf:  ld      a,c
        ld      (sp_top),a
        ld      (sp_bot),a
        cp      16
        jr      z,sp_bd
        ; the last: from the bottom up
        ld      hl,_zpat        ; (zpat[n], kept above)
        ld      a,(sp_n)
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      bc,_zpat + 15
        add     hl,bc
        ld      c,15
sp_b:   ld      a,(hl)
        add     hl,de
        or      (hl)
        sbc     hl,de
        or      a
        jr      nz,sp_bf
        dec     hl
        dec     c
        jr      sp_b
sp_bf:  ld      a,c
        ld      (sp_bot),a
sp_bd:
        ; the width
        ld      a,(sp_ro)
        ld      e,16
        or      a
        jr      nz,sp_w
        ld      a,(sp_lo_)
        ld      e,8
        or      a
        jr      nz,sp_w
        ld      e,0
        jr      sp_wd
sp_w:   rra
        jr      c,sp_wd
        dec     e
        jr      sp_w
sp_wd:  ld      a,(sp_n)
        ld      c,a
        ld      b,0
        ld      hl,_zwid
        add     hl,bc
        ld      (hl),e
        ld      hl,_ztop
        add     hl,bc
        ld      a,(sp_top)
        ld      (hl),a
        ld      hl,_zbot
        add     hl,bc
        ld      a,(sp_bot)
        ld      (hl),a
        ; new: zpnew[n >> 3] |= 80h >> (n & 7)
        ld      a,c
        call    pnew_at
        or      (hl)
        ld      (hl),a
        ret

; HL: zpnew's byte for pattern A, A: its bit (changes BC)
pnew_at:
        ld      c,a
        rrca
        rrca
        rrca
        and     $1F
        ld      hl,_zpnew
        add     a,l
        ld      l,a
        jr      nc,pn_h
        inc     h
pn_h:   ld      a,c
        and     7
        ld      b,a
        ld      a,$80
        ret     z
pn_s:   rrca
        djnz    pn_s
        ret

; ---- sat_put -----------------------------------------------------------------
; void sat_put(int16_t x, int16_t y, uint8_t n, uint8_t c): part n at pixel
; (x, y) in colour c, for this flush (sat_end), with the cells it would
; colour; nothing if none of it is on the screen
_sat_put:
        ld      a,(_zq_n)
        cp      ZS_MAX
        jr      c,st_room
        ld      hl,_zs_over
        inc     (hl)
        ret
st_room:
        ld      hl,2
        add     hl,sp
        ld      e,(hl)
        inc     hl
        ld      d,(hl)          ; x
        inc     hl
        ld      (st_x),de
        ld      e,(hl)
        inc     hl
        ld      d,(hl)          ; y
        inc     hl
        ld      (st_y),de
        ld      a,(hl)          ; n
        ld      (st_n),a
        inc     hl
        ld      a,(hl)          ; c
        ld      (st_c),a
        ld      a,(st_n)
        call    rect            ; st_r, or C: off the screen
        ret     c
        ; into the list
        ld      a,(_zq_n)
        ld      c,a
        ld      b,0
        ld      hl,_zq_num
        add     hl,bc
        ld      a,(st_n)
        ld      (hl),a
        ld      hl,_zq_col
        add     hl,bc
        ld      a,(st_c)
        ld      (hl),a
        ld      hl,_zq_x
        add     hl,bc
        add     hl,bc
        ld      de,(st_x)
        ld      (hl),e
        inc     hl
        ld      (hl),d
        ld      hl,_zq_y
        add     hl,bc
        add     hl,bc
        ld      de,(st_y)
        ld      (hl),e
        inc     hl
        ld      (hl),d
        ld      hl,_zq_r
        add     hl,bc
        add     hl,bc
        add     hl,bc
        add     hl,bc
        ex      de,hl
        ld      hl,st_r
        ld      bc,4
        ldir
        ld      hl,_zq_n
        inc     (hl)
        ret

; rect: the cells pattern A at (st_x, st_y) would colour, into st_r (x0,
; y0, x1, y1); C if none of it is on the screen
rect:   ld      c,a
        ld      b,0
        ld      hl,_ztop
        add     hl,bc
        ld      a,(hl)
        cp      16
        scf
        ret     z               ; (an empty pattern)
        ld      e,a
        ld      d,0
        ld      hl,(st_y)
        add     hl,de
        ld      (rc_y0),hl      ; y0 = y + top
        ld      hl,_zbot
        add     hl,bc
        ld      e,(hl)
        ld      hl,(st_y)
        add     hl,de
        ld      (rc_y1),hl      ; y1 = y + bot
        ld      hl,_zwid
        add     hl,bc
        ld      e,(hl)
        ld      hl,(st_x)
        add     hl,de
        dec     hl
        ld      (rc_x1),hl      ; x1 = x + wid - 1
        ; off the screen: y1 < 0, y0 > 191, x1 < 0, x > 255
        ld      a,(rc_y1+1)
        rla
        ret     c
        ld      a,(rc_x1+1)
        rla
        ret     c
        ld      hl,(rc_y0)
        ld      a,h
        rla
        jr      c,rc_y0n        ; (y0 < 0: on, from line 0)
        or      a
        ld      a,h
        or      a
        jr      nz,rc_off
        ld      a,l
        cp      192
        jr      nc,rc_off
rc_y0n: ld      a,(st_x+1)
        or      a
        jr      z,rc_on         ; 0 <= x <= 255
        rla
        jr      c,rc_on         ; x < 0 (x1 >= 0)
rc_off: scf
        ret
rc_on:  ; x0
        ld      a,(st_x+1)
        or      a
        ld      a,0
        jr      nz,rc_x0
        ld      a,(st_x)
        rrca
        rrca
        rrca
        and     $1F
rc_x0:  ld      (st_r),a
        ; y0
        ld      a,(rc_y0+1)
        or      a
        ld      a,0
        jr      nz,rc_y0d
        ld      a,(rc_y0)
        rrca
        rrca
        rrca
        and     $1F
rc_y0d: ld      (st_r+1),a
        ; x1
        ld      a,(rc_x1+1)
        or      a
        ld      a,31
        jr      nz,rc_x1d
        ld      a,(rc_x1)
        rrca
        rrca
        rrca
        and     $1F
rc_x1d: ld      (st_r+2),a
        ; y1
        ld      hl,(rc_y1)
        ld      a,h
        or      a
        ld      a,23
        jr      nz,rc_y1d
        ld      a,l
        cp      192
        ld      a,23
        jr      nc,rc_y1d
        ld      a,l
        rrca
        rrca
        rrca
        and     $1F
rc_y1d: ld      (st_r+3),a
        or      a               ; (NC)
        ret

; ---- sat_end ------------------------------------------------------------------
; void sat_end(void)
_sat_end:
        push    ix
        push    iy
        xor     a
        ld      (se_set),a
        ld      (se_set+1),a
        ; the parts of this flush: new, moved, recoloured, a new pattern
        ld      a,(_zq_n)
        or      a
        jr      z,se_gone
        ld      b,a
        ld      c,0             ; j
se_j:   push    bc
        ld      b,0
        ld      hl,_zq_num
        add     hl,bc
        ld      a,(hl)
        ld      (se_num),a
        call    find            ; IX: the part on the screen, or C
        jr      c,se_ch
        ; x, y, colour the same?
        pop     bc
        push    bc
        ld      b,0
        ld      hl,_zq_col
        add     hl,bc
        ld      a,(hl)
        cp      (ix+12)
        jr      nz,se_ch
        ld      hl,_zq_x
        add     hl,bc
        add     hl,bc
        ld      a,(hl)
        cp      (ix+P_X)
        jr      nz,se_ch
        inc     hl
        ld      a,(hl)
        cp      (ix+P_X+1)
        jr      nz,se_ch
        ld      hl,_zq_y
        add     hl,bc
        add     hl,bc
        ld      a,(hl)
        cp      (ix+P_Y)
        jr      nz,se_ch
        inc     hl
        ld      a,(hl)
        cp      (ix+P_Y+1)
        jr      nz,se_ch
        ld      a,(se_num)
        call    pnew_at
        and     (hl)
        jr      z,se_jn
se_ch:  ld      a,(se_num)
        call    set_slot
se_jn:  pop     bc
        inc     c
        djnz    se_j
se_gone:
        ; the parts on the screen: gone from this flush?
        ld      a,(_zs_n)
        or      a
        jr      z,se_pn
        ld      ix,_zs_parts
        ld      b,a
se_g:   push    bc
        ld      a,(ix+P_NUM)
        ld      e,a
        ld      a,(_zq_n)
        or      a
        jr      z,se_gs
        ld      b,a
        ld      hl,_zq_num
se_gl:  ld      a,(hl)
        cp      e
        jr      z,se_gn
        inc     hl
        djnz    se_gl
se_gs:  ld      a,e
        call    set_slot
se_gn:  ld      de,ZP_SIZE
        add     ix,de
        pop     bc
        djnz    se_g
se_pn:  ; the new patterns: seen
        ld      hl,_zpnew
        ld      b,5
se_pc:  ld      (hl),0
        inc     hl
        djnz    se_pc
        ld      hl,(se_set)
        ld      a,h
        or      l
        jp      z,se_x
        ld      hl,(_zs_flushes)
        inc     hl
        ld      (_zs_flushes),hl
        call    overlap
        ; off, the last drawn first
        ld      a,(_zs_n)
        or      a
        jr      z,se_kept
        ld      b,a
        ld      l,a
        ld      h,0
        call    part_at         ; IX: past the last
se_off: push    bc
        ld      de,-ZP_SIZE
        add     ix,de
        ld      a,(ix+P_NUM)
        call    in_set
        jr      z,se_on
        push    ix
        pop     hl
        call    _zs_unblit
se_on:  pop     bc
        djnz    se_off
se_kept:
        ; the rest kept, in their order
        ld      a,(_zs_n)
        or      a
        jr      z,se_new
        ld      b,a
        ld      ix,_zs_parts          ; from
        ld      iy,_zs_parts          ; to
        ld      c,0             ; kept
se_k:   push    bc
        ld      a,(ix+P_NUM)
        call    in_set
        jr      nz,se_kn
        push    ix
        pop     hl
        push    iy
        pop     de
        or      a
        sbc     hl,de
        jr      z,se_ks         ; (in its place)
        push    ix
        pop     hl
        ld      bc,ZP_SIZE
        ldir
se_ks:  ld      de,ZP_SIZE
        add     iy,de
        pop     bc
        inc     c
        push    bc
se_kn:  ld      de,ZP_SIZE
        add     ix,de
        pop     bc
        djnz    se_k
        ld      a,c
        ld      (_zs_n),a
se_new: ; the changed slots' parts, drawn
        ld      a,(_zq_n)
        or      a
        jr      z,se_cov
        ld      b,a
        ld      c,0
se_d:   push    bc
        ld      b,0
        ld      hl,_zq_num
        add     hl,bc
        ld      a,(hl)
        call    in_set
        jr      z,se_dn
        ld      a,(_zs_n)
        cp      ZS_MAX
        jr      nc,se_dn
        ld      l,a
        ld      h,0
        call    part_at         ; IX: the next free
        inc     a
        ld      (_zs_n),a
        pop     bc
        push    bc
        ld      b,0
        ld      hl,_zq_num
        add     hl,bc
        ld      a,(hl)
        ld      (ix+P_NUM),a
        ld      hl,_zq_col
        add     hl,bc
        ld      a,(hl)
        ld      (ix+12),a
        ld      hl,_zq_x
        add     hl,bc
        add     hl,bc
        ld      a,(hl)
        ld      (ix+P_X),a
        inc     hl
        ld      a,(hl)
        ld      (ix+P_X+1),a
        ld      hl,_zq_y
        add     hl,bc
        add     hl,bc
        ld      a,(hl)
        ld      (ix+P_Y),a
        inc     hl
        ld      a,(hl)
        ld      (ix+P_Y+1),a
        ld      hl,_zq_r
        add     hl,bc
        add     hl,bc
        add     hl,bc
        add     hl,bc
        push    ix
        pop     de
        push    hl
        ld      hl,P_CX0
        add     hl,de
        ex      de,hl
        pop     hl
        ld      bc,4
        ldir
        call    geom
        push    ix
        pop     hl
        call    _zs_blit
        ld      hl,(_zs_drawn)
        inc     hl
        ld      (_zs_drawn),hl
se_dn:  pop     bc
        inc     c
        djnz    se_d
se_cov: call    _zs_cover
se_x:   pop     iy
        pop     ix
        ret

; IX: zs_parts + L * ZP_SIZE (changes DE, HL)
part_at:
        push    af
        ld      d,h
        ld      e,l             ; L parts of 81 bytes: 64 + 16 + 1
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        push    hl              ; 16
        add     hl,hl
        add     hl,hl           ; 64
        pop     ix
        add     ix,de           ; 17
        ex      de,hl
        add     ix,de           ; 81
        ld      de,_zs_parts
        add     ix,de
        pop     af
        ret

; IX: the part on the screen with num se_num, or C (changes A, B, DE)
find:   ld      a,(_zs_n)
        or      a
        scf
        ret     z
        ld      b,a
        ld      ix,_zs_parts
        ld      a,(se_num)
        ld      de,ZP_SIZE
fd_l:   cp      (ix+P_NUM)
        ret     z               ; (NC)
        add     ix,de
        djnz    fd_l
        scf
        ret

; slot (part A >> 2) into se_set (changes A, B, HL)
set_slot:
        rrca
        rrca
        and     $3F
        ld      b,a
        ld      hl,1
        or      a
        jr      z,ss_d
ss_l:   add     hl,hl
        djnz    ss_l
ss_d:   ld      a,(se_set)
        or      l
        ld      (se_set),a
        ld      a,(se_set+1)
        or      h
        ld      (se_set+1),a
        ret

; NZ if part A's slot is in se_set (changes A, B, HL)
in_set: rrca
        rrca
        and     $3F
        ld      b,a
        ld      hl,(se_set)
        or      a
        jr      z,is_d
is_l:   srl     h
        rr      l
        djnz    is_l
is_d:   ld      a,l
        and     1
        ret

; overlap: each slot's cells (on the screen and in this flush together);
; a slot in se_set that meets another: se_set all
overlap:
        ld      hl,se_sr
        ld      b,NSLOT * 4
ov_c:   ld      (hl),255
        inc     hl
        djnz    ov_c
        ld      a,(_zs_n)
        or      a
        jr      z,ov_q
        ld      b,a
        ld      ix,_zs_parts
ov_d:   push    bc
        ld      a,(ix+P_NUM)
        push    ix
        pop     hl
        ld      de,P_CX0
        add     hl,de
        call    grow
        ld      de,ZP_SIZE
        add     ix,de
        pop     bc
        djnz    ov_d
ov_q:   ld      a,(_zq_n)
        or      a
        jr      z,ov_m
        ld      b,a
        ld      c,0
ov_ql:  push    bc
        ld      b,0
        ld      hl,_zq_num
        add     hl,bc
        ld      a,(hl)
        ld      hl,_zq_r
        add     hl,bc
        add     hl,bc
        add     hl,bc
        add     hl,bc
        call    grow
        pop     bc
        inc     c
        djnz    ov_ql
ov_m:   ; each slot s in the set against every other t
        ld      c,0             ; s
ov_s:   ld      a,c
        add     a,a
        add     a,a
        call    in_set
        jr      z,ov_sn
        ld      a,c
        call    sr_at
        ld      a,(hl)
        cp      255
        jr      z,ov_sn
        push    hl
        pop     iy              ; IY: s's cells
        ld      b,0             ; t
ov_t:   ld      a,b
        cp      c
        jr      z,ov_tn
        call    sr_at
        ld      a,(hl)
        cp      255
        jr      z,ov_tn
        ; meet: s.x0 <= t.x1, t.x0 <= s.x1, s.y0 <= t.y1, t.y0 <= s.y1
        ld      a,(iy+0)
        inc     hl
        inc     hl
        cp      (hl)            ; s.x0 vs t.x1
        jr      z,ov_m1
        jr      nc,ov_tn
ov_m1:  dec     hl
        dec     hl
        ld      a,(hl)
        cp      (iy+2)          ; t.x0 vs s.x1
        jr      z,ov_m2
        jr      nc,ov_tn
ov_m2:  ld      a,(iy+1)
        inc     hl
        inc     hl
        inc     hl
        cp      (hl)            ; s.y0 vs t.y1
        jr      z,ov_m3
        jr      nc,ov_tn
ov_m3:  dec     hl
        dec     hl
        ld      a,(hl)
        cp      (iy+3)          ; t.y0 vs s.y1
        jr      z,ov_all
        jr      nc,ov_tn
ov_all: ld      hl,$FFFF
        ld      (se_set),hl
        ld      hl,(_zs_alls)
        inc     hl
        ld      (_zs_alls),hl
        ret
ov_tn:  inc     b
        ld      a,b
        cp      NSLOT
        jr      nz,ov_t
ov_sn:  inc     c
        ld      a,c
        cp      NSLOT
        jr      nz,ov_s
        ret

; HL: se_sr's 4 bytes for slot A (changes A, DE)
sr_at:  add     a,a
        add     a,a
        ld      e,a
        ld      d,0
        ld      hl,se_sr
        add     hl,de
        ret

; slot (part A >> 2)'s cells grow to take in the 4 at HL (changes A, DE,
; HL, B)
grow:   rrca
        rrca
        and     $3F
        push    hl
        call    sr_at           ; HL: the slot's
        pop     de              ; DE: the part's
        ld      a,(hl)
        cp      255
        jr      nz,gr_m
        ex      de,hl
        ld      bc,4
        ldir
        ret
gr_m:   ld      a,(de)          ; x0, y0: the least
        cp      (hl)
        jr      nc,gr_1
        ld      (hl),a
gr_1:   inc     hl
        inc     de
        ld      a,(de)
        cp      (hl)
        jr      nc,gr_2
        ld      (hl),a
gr_2:   inc     hl
        inc     de
        ld      a,(de)          ; x1, y1: the most
        cp      (hl)
        jr      c,gr_3
        ld      (hl),a
gr_3:   inc     hl
        inc     de
        ld      a,(de)
        cp      (hl)
        ret     c
        ld      (hl),a
        ret

; geom: part IX (its num, col, x, y and cells set) worked out for spr.asm
geom:   ld      a,(ix+P_NUM)
        ld      c,a
        ld      b,0
        ; y0 = max(y + top, 0); l0 = y0 - y
        ld      hl,_ztop
        add     hl,bc
        ld      e,(hl)
        ld      d,0
        ld      l,(ix+P_Y)
        ld      h,(ix+P_Y+1)
        add     hl,de           ; y + top
        bit     7,h
        jr      z,ge_y0
        ld      hl,0
ge_y0:  ld      (ix+P_Y0L),l
        ld      a,l
        sub     (ix+P_Y)        ; l0 (y0 - y: 0..15)
        ld      (ge_l0),a
        ; the last line: bot, or 191 - y past the bottom
        ld      hl,_zbot
        add     hl,bc
        ld      e,(hl)
        ld      l,(ix+P_Y)
        ld      h,(ix+P_Y+1)
        add     hl,de           ; y + bot
        ld      a,h
        or      a
        jr      nz,ge_cut
        ld      a,l
        cp      192
        jr      c,ge_bot
ge_cut: ld      a,191
        sub     (ix+P_Y)        ; 191 - y
        jr      ge_n
ge_bot: ld      a,e             ; bot
ge_n:   ld      hl,ge_l0
        sub     (hl)
        inc     a
        ld      (ix+2),a        ; n
        ; pat = zpat[num] + l0
        ld      l,c
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,_zpat
        add     hl,de
        ld      a,(ge_l0)
        ld      e,a
        ld      d,0
        add     hl,de
        ld      (ix+6),l
        ld      (ix+7),h
        ; sh = x & 7; xc = ((x + 16) >> 3) - 2
        ld      a,(ix+P_X)
        and     7
        ld      (ix+5),a
        ld      l,(ix+P_X)
        ld      h,(ix+P_X+1)
        ld      de,16
        add     hl,de
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        ld      a,l
        sub     2               ; xc (-2..31)
        ld      e,0             ; skip
        bit     7,a
        jr      z,ge_sk
        neg
        ld      e,a             ; skip = -xc
        xor     a               ; xc = 0
ge_sk:  ld      (ix+3),e
        ld      (ix+P_XS),a
        ld      d,a             ; D: xc
        ; cnt: the bytes to the last column its pixels reach (cx1, as the
        ; cover has it: a byte saved and put back outside the cover would
        ; undo what is drawn there meanwhile), at most 3 - skip
        ld      a,(ix+P_CX1)
        sub     d
        inc     a
        ld      h,a
        ld      a,3
        sub     e
        cp      h
        jr      c,ge_cnt
        ld      a,h
ge_cnt: ld      (ix+4),a
        ; scr: the bitmap at (xc, line y0)
        ld      a,(ix+P_Y0L)
        ld      l,a
        and     $C0
        rrca
        rrca
        rrca
        or      $40
        ld      h,a             ; the third
        ld      a,l
        and     7
        add     a,h
        ld      h,a             ; the line in the cell
        ld      a,l
        and     $38
        rlca
        rlca
        or      d
        ld      l,a             ; the cell row, the column
        ld      (ix+0),l
        ld      (ix+1),h
        ; aat = 5800h + cy0 * 32 + cx0; acw, ach
        ld      l,(ix+P_CY0)
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      e,(ix+P_CX0)
        ld      d,$58
        add     hl,de
        ld      (ix+8),l
        ld      (ix+9),h
        ld      a,(ix+P_CX1)
        sub     (ix+P_CX0)
        inc     a
        ld      (ix+10),a
        ld      a,(ix+P_CY1)
        sub     (ix+P_CY0)
        inc     a
        ld      (ix+11),a
        ret

        SECTION bss_user
_zpat:          defs    NPAT * 32
_ztop:          defs    NPAT
_zbot:          defs    NPAT
_zwid:          defs    NPAT
_zpnew:         defs    5
_zq_n:          defs    1
_zq_num:        defs    ZS_MAX
_zq_col:        defs    ZS_MAX
_zq_x:          defs    ZS_MAX * 2
_zq_y:          defs    ZS_MAX * 2
_zq_r:          defs    ZS_MAX * 4
_zs_flushes:    defs    2
_zs_alls:       defs    2
_zs_drawn:      defs    2
_zs_over:       defs    1
sp_n:           defs    1
sp_top:         defs    1
sp_bot:         defs    1
sp_lo_:         defs    1
sp_ro:          defs    1
st_x:           defs    2
st_y:           defs    2
st_n:           defs    1
st_c:           defs    1
st_r:           defs    4
rc_y0:          defs    2
rc_y1:          defs    2
rc_x1:          defs    2
se_set:         defs    2
se_num:         defs    1
se_sr:          defs    NSLOT * 4
ge_l0:          defs    1

        PUBLIC  _zq_num, _zq_col, _zq_x, _zq_y, _zq_r
