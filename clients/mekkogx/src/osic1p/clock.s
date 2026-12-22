; clock.s -- the game's clock on the card's TICK (src/osic1p/plat.c says
; why): TICK, 8 bits of milliseconds, folded into a count of ms not yet
; made jiffies (track.s folds it in too, while it reads), then 3 jiffies to
; 50 ms; a jiffy plays a jiffy of sound, and the keys are read once for the
; jiffies that came.
;
;   void osi_clock(void)
;   void frame_wait(void)     the next jiffy (none waited for when one has
;                             passed already: main.c catches up)

        .export _osi_clock, _frame_wait, _frame_tick, _frame_lost
        .export _frame_count, _osi_tick_last, _osi_ms_pending, _osi_passes
        .import _snd_frame, _kb_scan, _plat_seed

TICK = $C202

.segment "BSS"
_frame_count:    .res 2
_osi_tick_last:  .res 1
_osi_ms_pending: .res 2
_osi_passes:     .res 2
ms3:    .res 2                  ; ms * 3 toward the next jiffy
seen:   .res 2

.segment "CODE"

_frame_lost:                    ; (the card's clock ran meanwhile)
_frame_tick:
_osi_clock:
        lda TICK
        tax
        sec
        sbc _osi_tick_last
        stx _osi_tick_last
        clc
        adc _osi_ms_pending
        sta _osi_ms_pending
        bcc :+
        inc _osi_ms_pending+1
:       lda _osi_ms_pending
        ora _osi_ms_pending+1
        bne @add
        rts
@add:   lda _osi_ms_pending     ; ms3 += pending * 3
        asl a
        tax
        lda _osi_ms_pending+1
        rol a
        tay
        txa
        clc
        adc _osi_ms_pending
        tax
        tya
        adc _osi_ms_pending+1
        tay
        txa
        clc
        adc ms3
        sta ms3
        tya
        adc ms3+1
        sta ms3+1
        lda #0
        sta _osi_ms_pending
        sta _osi_ms_pending+1
        jsr over50
        bcc @none
@jiffy: lda ms3                 ; a jiffy
        sec
        sbc #50
        sta ms3
        bcs :+
        dec ms3+1
:       inc _frame_count
        bne :+
        inc _frame_count+1
:       jsr _snd_frame
        jsr over50
        bcs @jiffy
        jmp _kb_scan            ; the keys once, for the jiffies that came
@none:  rts

; carry set when ms3 >= 50
over50: lda ms3+1
        bne @yes
        lda ms3
        cmp #50
        rts
@yes:   sec
        rts

_frame_wait:
        inc _osi_passes
        bne @wait
        inc _osi_passes+1
@wait:  jsr _osi_clock
        lda _frame_count
        cmp seen
        bne @new
        lda _frame_count+1
        cmp seen+1
        beq @wait
@new:   lda _frame_count
        sta seen
        clc
        adc _plat_seed
        sta _plat_seed
        lda _frame_count+1
        sta seen+1
        adc _plat_seed+1
        sta _plat_seed+1
        rts
