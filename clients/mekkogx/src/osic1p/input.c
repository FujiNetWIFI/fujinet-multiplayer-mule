/*
 * input.c -- the C1P's keyboard and joystick 1 (src/osic1p/kb.s reads the
 * matrix once a jiffy, src/osic1p/plat.c's clock).
 *
 * W A S D walk (and push in the auctions) while held, and so does joystick
 * 1, which the 600 board wires into the matrix's row 7 (with the keys 4-7,
 * which walk too); SPACE or the joystick's fire is the button. RETURN ends
 * a turn, ESC leaves, 0 sits a good out, RUB OUT rubs out, CTRL-S turns
 * the sound off and on; letters and digits are keys (a name).
 */
#include <stdint.h>
#include <string.h>
#include "input.h"
#include "sound.h"
#include "osi.h"

uint8_t inp_dir, inp_btn, ev_btn, ev_key;
uint8_t inp_hook, inp_hook_dir, inp_hook_btn, inp_hook_key;

static uint8_t btn_prev, btn_latch, key_latch;

/* the matrix (row * 8 + column) as ASCII, 0 none (MAME's osi600 rows) */
static const char kmap[64] = {
    0,   0,   0,   0,   0,   27,  0,   0,       /* SHIFT LOCK, SHIFTs, ESC, CTRL, REPEAT */
    0,   'P', ';', '/', 0,   'Z', 'A', 'Q',     /* (SPACE: the button) */
    0,   ',', 'M', 'N', 'B', 'V', 'C', 'X',
    0,   'K', 'J', 'H', 'G', 'F', 'D', 'S',
    0,   'I', 'U', 'Y', 'T', 'R', 'E', 'W',
    0,   0,   0,   13,  0,   'O', 'L', '.',     /* RETURN, LINE FEED */
    0,   0,   8,   '-', ':', '0', '9', '8',     /* RUB OUT */
    0,   '7', '6', '5', '4', '3', '2', '1',     /* (and joystick 1) */
};
#define CTRL_HELD (kb_rows[0] & 0x40)
#define S_HIT     (kb_hits[3] & 0x80)

#pragma code-name (push, "OVERLAY1")
void input_init(void)                   /* (only at the start: the boot's overlay) */
{
    kb_scan();
    memset(kb_hits, 0, 8);              /* (what was down at the start isn't a press) */
    btn_latch = key_latch = 0;
}
#pragma code-name (pop)

void input_poll(void)
{
    uint8_t dir = 0, btn, row, bit, keys;
    const char *map;

    if (kb_rows[4] & 0x80 || kb_rows[7] & 0x10)
        dir = DIR_UP;
    else if (kb_rows[3] & 0x80 || kb_rows[7] & 0x08)
        dir = DIR_DOWN;
    if (kb_rows[1] & 0x40 || kb_rows[7] & 0x02)
        dir |= DIR_LEFT;
    else if (kb_rows[3] & 0x40 || kb_rows[7] & 0x04)
        dir |= DIR_RIGHT;
    btn = (kb_rows[1] & 0x10) || (kb_rows[7] & 0x01);
    if (CTRL_HELD && S_HIT) {
        kb_hits[3] &= 0x7F;
        snd_toggle_mute();
    }
    if (!key_latch) {
        map = kmap;
        for (row = 0; row < 8; ++row, map += 8) {
            if (!(keys = kb_hits[row]))
                continue;
            for (bit = 0; keys; ++bit, keys >>= 1)
                if ((keys & 1) && map[bit]) {
                    key_latch = map[bit];
                    break;
                }
            if (key_latch)
                break;
        }
    }
    if ((kb_hits[1] & 0x10) || (kb_hits[7] & 0x01))
        btn_latch = 1;                  /* (a tap shorter than a pass) */
    memset(kb_hits, 0, 8);
    if (inp_hook) {
        dir = inp_hook_dir;
        btn = inp_hook_btn;
        if (inp_hook_key) {
            key_latch = inp_hook_key;
            inp_hook_key = 0;
        }
    }
    inp_dir = dir;
    inp_btn = btn;
    if (btn && !btn_prev)
        btn_latch = 1;
    btn_prev = btn;
}

void input_take(void)
{
    ev_btn = btn_latch;
    btn_latch = 0;
    ev_key = key_latch;
    key_latch = KEY_NONE;
}
