/*
 * input.c -- the ZX Spectrum's keyboard and a Kempston joystick (the card's
 * port answers as one), input.h's way: directions and the button held, a key
 * and a press latched until taken. FujiBarrage's (src/zxspectrum/input.c).
 *
 *   walk         CAPS SHIFT + 5-8, 5-8 alone, Q A O P, the joystick
 *   the button   SPACE, or the joystick's fire
 *   ENTER        KEY_END             BREAK (CAPS SHIFT + SPACE)  KEY_LEAVE
 *   DELETE       CAPS SHIFT + 0      0                           KEY_SITOUT
 *   SYMBOL SHIFT + S   the sound off and on
 *   letters and digits as themselves (the name)
 *
 * The eight half-rows of five keys are read by the frame interrupt
 * (keys.asm). A key counts once it has read the same for a frame (CAPS SHIFT
 * and 0 may reach the scan a moment apart, and the 0 alone must not be
 * typed), then not again until it has been let go.
 */
#include <stdint.h>
#include <arch/z80.h>
#include "input.h"
#include "sound.h"

#define KEMPSTON_PORT 0x001F
#define SAMPLES 2000
#define KEY_SOUND 0x13          /* keys.asm: SYMBOL SHIFT + S */

uint8_t inp_dir, inp_btn, ev_btn, ev_key;
uint8_t inp_hook, inp_hook_dir, inp_hook_btn, inp_hook_key;

static uint8_t latch_btn, latch_key;
static uint8_t seen_b, seen_k;
/* keys.asm: the keyboard and the joystick, read every frame by the frame
 * interrupt: kb_dir, kb_btn as they are; kb_bseq the button's presses
 * counted, kb_kseq the keys' (kb_kval the last) */
extern uint8_t kb_dir, kb_btn, kb_kempston, kb_bseq, kb_kseq, kb_kval;

void input_init(void)
{
    uint16_t probe;
    uint8_t kempston = 1;
    for (probe = 0; probe < SAMPLES; ++probe)
        if (z80_inp(KEMPSTON_PORT) & 0xE0) {
            kempston = 0;               /* a floating bus: no joystick */
            break;
        }
    inp_dir = inp_btn = ev_btn = ev_key = 0;
    latch_btn = latch_key = 0;
    kb_kempston = kempston;             /* (the frame interrupt reads it from now) */
    seen_b = kb_bseq;
    seen_k = kb_kseq;
}

void input_poll(void)
{
    if (inp_hook) {
        if (inp_hook_btn && !inp_btn)
            latch_btn = 1;
        inp_dir = inp_hook_dir;
        inp_btn = inp_hook_btn;
        if (inp_hook_key) {
            latch_key = inp_hook_key;
            inp_hook_key = 0;
        }
        return;
    }
    if (kb_bseq != seen_b) {
        seen_b = kb_bseq;
        latch_btn = 1;
    }
    if (kb_kseq != seen_k) {
        seen_k = kb_kseq;
        if (kb_kval == KEY_SOUND)
            snd_toggle_mute();
        else
            latch_key = kb_kval;
    }
    inp_dir = kb_dir;
    inp_btn = kb_btn;
}

void input_take(void)
{
    ev_btn = latch_btn;
    ev_key = latch_key;
    latch_btn = latch_key = 0;
}
