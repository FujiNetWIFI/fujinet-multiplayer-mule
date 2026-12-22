/*
 * sound.c -- the effects on the 630 board's tone generator: one square wave
 * of 49152 / N Hz (src/osic1p/osi.h), no volume. With no 630 there is no
 * sound (the 600's own DAC shares $DF00 with the keyboard, which the game
 * scans every jiffy).
 *
 * The table is the Apple II's (src/apple2/sound.c) as the MSX plays it
 * (src/msx/sound.c): a delay there of n is a tone of 36428 / n Hz, a divisor of
 * 1.35 n here. With no volume to make it the loudest, the alert, the call
 * to your hand, is the only effect of two notes, and the longest.
 *
 * snd_frame runs every jiffy (plat.c's clock); snd_tick has nothing to do.
 */
#include "sound.h"
#include "osi.h"

typedef struct {
    uint8_t delay1, frames1;    /* delay, frames */
    uint8_t delay2, frames2;    /* then a second tone (frames2 = 0: none) */
} Effect;

static const Effect effects[SND_COUNT] = {
    {  42,  3,   0,  0 },   /* select */
    { 132,  3,   0,  0 },   /* sample */
    { 255,  8,   0,  0 },   /* error (as low as it goes) */
    {  33,  4,   0,  0 },   /* buy */
    {  35,  8,  25, 14 },   /* alert: the only two notes */
    {  70,  6,   0,  0 },   /* auction over */
    {  30,  2,   0,  0 },   /* trade */
    { 165,  8,   0,  0 },   /* event */
    {  47, 10,   0,  0 },   /* founder */
    { 180,  1,   0,  0 },   /* step: a click */
    {  13,  2,   0,  0 },   /* tick: the time bar running out (map.c) */
    {  18,  2,   0,  0 },   /* tock */
};

static uint8_t cur_f, next_d, next_f, muted, soft;

static void tone(uint8_t delay)
{
    uint16_t divisor = delay + (delay * 89u >> 8);  /* 1.35 delay */
    TONE_DIVISOR = divisor > 255 ? 255 : (uint8_t)divisor;
    TONE_CONTROL = TONE_ON;
}

void snd_stop(void)
{
    cur_f = next_f = 0;
    if (osi_board)
        TONE_CONTROL = 0;
}

void snd_init(void)
{
    snd_stop();
}

void snd_play(uint8_t sound)
{
    const Effect *effect = &effects[sound];
    if (!osi_board || muted || (SND_SOFT(sound) && cur_f && !soft))
        return;                     /* a footstep or tick cuts only its own */
    soft = SND_SOFT(sound);
    tone(effect->delay1);
    cur_f = effect->frames1;
    next_d = effect->delay2;
    next_f = effect->frames2;
}

void snd_frame(void)
{
    if (!cur_f)
        return;
    if (--cur_f == 0) {
        if (next_f) {
            tone(next_d);
            cur_f = next_f;
            next_f = 0;
        } else {
            TONE_CONTROL = 0;
        }
    }
}

void snd_tick(void)
{
}

void snd_toggle_mute(void)
{
    muted ^= 1;
    snd_stop();
}
