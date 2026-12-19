; keys.asm -- the ZX Spectrum's keyboard and Kempston joystick, read every
; frame by the frame interrupt (isr.asm: kb_frame), so a quick tap between two
; of the game's passes still counts: input.c takes what it found. FujiBarrage's
; (src/zxspectrum/keys.asm there), with input.h's direction bits and SYMBOL
; SHIFT + S as 13h (the sound off and on).
;
;   kb_bseq  presses of the button, counted (input.c keeps the last it saw)
;   kb_kseq  keys pressed, counted; kb_kval the last: one held two frames
;            running (20 ms: CAPS SHIFT and its key need not land together)
;
;   kb_dir   input.h's DIR_DOWN 1, DIR_RIGHT 2, DIR_UP 4, DIR_LEFT 8: CAPS SHIFT +
;            5-8, 5-8, Q A O P, the joystick
;   kb_btn   SPACE, or the joystick's fire
;   kb_key   the last key down with a character (upper case; with CAPS SHIFT: 1
;            EDIT and SPACE BREAK are ESC 1Bh, 0 DELETE is BACK 08h, ENTER 0Dh;
;            with SYMBOL SHIFT: S is 13h)

        SECTION code_user

        PUBLIC  _kb_scan, _kb_dir, _kb_btn, _kb_key, _kb_kempston
        PUBLIC  kb_frame, _kb_bseq, _kb_kseq, _kb_kval

        defc    DOWN = 1
        defc    RIGHT = 2
        defc    UP = 4
        defc    LEFT = 8

_kb_scan:
        xor     a
        ld      (_kb_dir),a
        ld      (_kb_btn),a
        ld      (_kb_key),a
        ld      bc,$FEFE
        in      a,(c)
        and     1
        ld      (ks_caps),a             ; CAPS SHIFT: bit 0, 0 when down
        ld      hl,k_caps
        jr      z,ks_t
        ld      hl,k_plain
ks_t:   ld      de,k_dir                ; DE: the directions' table, HL: the characters'
        ld      b,$FE
ks_row: in      a,(c)
        cpl
        and     $1F
        jr      z,ks_none
        push    bc
        ld      c,a
        ld      b,5
ks_key: srl     c
        jr      nc,ks_up
        ld      a,(de)                  ; directions, and the button (10h)
        push    hl
        ld      hl,_kb_dir
        or      (hl)
        ld      (hl),a
        pop     hl
        ld      a,(hl)                  ; a character?
        or      a
        jr      z,ks_up
        ld      (_kb_key),a
ks_up:  inc     de
        inc     hl
        djnz    ks_key
        pop     bc
        jr      ks_next
ks_none:
        ld      a,5
        add     a,e
        ld      e,a
        jr      nc,ks_d
        inc     d
ks_d:   ld      a,5
        add     a,l
        ld      l,a
        jr      nc,ks_next
        inc     h
ks_next:
        rlc     b
        jr      c,ks_row
        ; SYMBOL SHIFT + S: 13h (the sound)
        ld      a,(_kb_key)
        cp      'S'
        jr      nz,ks_nsym
        ld      bc,$7FFE
        in      a,(c)
        and     2
        jr      nz,ks_nsym
        ld      a,$13
        ld      (_kb_key),a
ks_nsym:
        ; the button: bit 4 of the directions' byte (not with CAPS SHIFT: BREAK)
        ld      hl,_kb_dir
        ld      a,(ks_caps)
        or      a
        jr      nz,ks_b
        res     4,(hl)
ks_b:   ld      a,(hl)
        and     $10
        jr      z,ks_j
        ld      a,1
        ld      (_kb_btn),a
        ld      a,(hl)
        and     $0F
        ld      (hl),a
ks_j:   ld      a,(_kb_kempston)
        or      a
        ret     z
        in      a,($1F)
        ld      b,a
        and     $E0
        ret     nz                      ; (a floating bus)
        ld      a,b
        and     $10
        jr      z,ks_jd
        ld      a,1
        ld      (_kb_btn),a
ks_jd:  ld      c,0
        bit     0,b
        jr      z,ks_j1
        set     1,c                     ; right
ks_j1:  bit     1,b
        jr      z,ks_j2
        set     3,c                     ; left
ks_j2:  bit     2,b
        jr      z,ks_j3
        set     0,c                     ; down
ks_j3:  bit     3,b
        jr      z,ks_j4
        set     2,c                     ; up
ks_j4:  ld      a,(_kb_dir)
        or      c
        ld      (_kb_dir),a
        ret

; half-row by half-row (FEFE first), bit 0 first: CAPS Z X C V, A S D F G,
; Q W E R T, 1 2 3 4 5, 0 9 8 7 6, P O I U Y, ENTER L K J H, SPACE SYM M N B
k_dir:  defb    0, 0, 0, 0, 0
        defb    DOWN, 0, 0, 0, 0
        defb    UP, 0, 0, 0, 0
        defb    0, 0, 0, 0, LEFT
        defb    0, 0, RIGHT, UP, DOWN
        defb    RIGHT, LEFT, 0, 0, 0
        defb    0, 0, 0, 0, 0
        defb    $10, 0, 0, 0, 0
k_plain:
        defm    0, "ZXCV", "ASDFG", "QWERT", "12345", "09876", "POIUY", 13, "LKJH", 0, 0, "MNB"
k_caps: defm    0, "ZXCV", "ASDFG", "QWERT", $1B, 0, 0, 0, 0, 8, 0, 0, 0, 0, "POIUY", 13, "LKJH"
        defm    $1B, 0, "MNB"

; kb_frame: the frame interrupt's (every register may change). The scan's
; results stand while the eight half-rows and the joystick read as they did
; last frame: all keys up is one read of all the rows at once.
kb_frame:
        xor     a                       ; every half-row at once: any key down?
        in      a,($FE)
        or      $E0
        inc     a
        jr      nz,kr_rows
        ld      hl,kb_raw+9             ; all up: a change if they weren't last frame
        ld      d,(hl)
        ld      (hl),a
        ld      hl,kb_raw+8
        ld      a,d
        or      a
        jr      z,kr_j
        ld      hl,kb_raw               ; (the rows as all up, for the next key down)
        ld      b,8
kr_up:  ld      (hl),$1F
        inc     hl
        djnz    kr_up
        jr      kr_j
kr_rows:
        ld      hl,kb_raw+9
        ld      (hl),1
        ld      hl,kb_raw
        ld      bc,$FEFE
        ld      d,0
kr_l:   in      a,(c)
        and     $1F
        cp      (hl)
        jr      z,kr_s
        ld      (hl),a
        inc     d
kr_s:   inc     hl
        rlc     b
        jr      c,kr_l
kr_j:   ld      a,(_kb_kempston)        ; HL: the joystick's
        or      a
        jr      z,kr_k
        in      a,($1F)
        cp      (hl)
        jr      z,kr_k
        ld      (hl),a
        inc     d
kr_k:   ld      a,d
        or      a
        call    nz,_kb_scan
kf_go:
        ld      hl,kf_btn               ; the button: a press is its going down
        ld      a,(_kb_btn)
        cp      (hl)
        ld      (hl),a
        jr      z,kf_key
        or      a
        jr      z,kf_key
        ld      hl,_kb_bseq
        inc     (hl)
kf_key: ld      a,(_kb_key)             ; a key: one held two frames running
        ld      hl,kf_cand
        cp      (hl)
        ld      (hl),a
        jr      z,kf_held
        or      a
        ret     nz
        ld      (kf_last),a             ; (all up: the same key may come again)
        ret
kf_held:
        or      a
        ret     z
        ld      hl,kf_last
        cp      (hl)
        ret     z
        ld      (hl),a
        ld      (_kb_kval),a
        ld      hl,_kb_kseq
        inc     (hl)
        ret

        SECTION data_user
kb_raw:         defb    $FF, $FF, $FF, $FF, $FF, $FF, $FF, $FF, $FF, 1
                                        ; the half-rows as last read, the
                                        ; joystick, and 0 when all were up

        SECTION bss_user
_kb_bseq:       defs    1
_kb_kseq:       defs    1
_kb_kval:       defs    1
kf_btn:         defs    1
kf_cand:        defs    1
kf_last:        defs    1
_kb_dir:        defs    1
_kb_btn:        defs    1
_kb_key:        defs    1
_kb_kempston:   defs    1
ks_caps:        defs    1
