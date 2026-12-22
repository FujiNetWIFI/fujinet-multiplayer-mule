; kb.s -- the C1P's keyboard matrix, read whole (src/osic1p/osi.h).
;
;   void kb_scan(void)
;       Each of the 8 rows: kb_rows[r] its keys held now (1: down, a bit a
;       column), and kb_hits[r] |= the ones that went down since the last
;       scan (input.c takes and clears them).
;
; A row is selected by a 0 in its bit of $DF00, a held key reads as a 0 in
; its column's bit: active low both ways (the SYN600 ROM's own scan, and
; cc65's kbhit, invert both). Joystick 1 is wired into row 7 (up 4, down 3,
; right 2, left 1, fire 0), as the 600 board has it. The write to $DF00
; also feeds the 600's DAC, which stays off ($D800).
;
; The column lines get as long to settle after a row select as the ROM's
; scan gives them (a call in between, ~20 cycles). Called once a jiffy,
; which is longer than a key's bounce, so a press is one hit.

        .export _kb_scan
        .exportzp _kb_rows, _kb_hits

KBD = $DF00

.segment "ZEROPAGE"

_kb_rows: .res 8
_kb_hits: .res 8
now:      .res 1
sel:      .res 1

.segment "CODE"

_kb_scan:
        ldx #7
        lda #$7F                ; row 7's select
        sta sel
@row:   lda sel
        sta KBD
        nop                     ; (the lines settle)
        nop
        nop
        nop
        nop
        nop
        nop
        lda KBD
        eor #$FF
        sta now
        lda _kb_rows,x          ; the new: down now, up before
        eor #$FF
        and now
        ora _kb_hits,x
        sta _kb_hits,x
        lda now
        sta _kb_rows,x
        sec                     ; the 0 one row down
        ror sel
        dex
        bpl @row
        rts
