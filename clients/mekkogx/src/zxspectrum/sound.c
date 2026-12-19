/*
 * sound.c -- the effects on the ZX Spectrum: the SMS's (src/sms/sound.c),
 * on the AY of a 128K, +2, +2A or +3 (found by reading a register back), or
 * on a 48K's beeper.
 *
 * The table is the Apple II's as the SMS plays it: a delay d is a tone
 * divisor n = 3.07 d on the SN76489 (111,861 Hz / n). The 128's AY counts
 * from 1.7734 MHz / 16 = 110,838 Hz, so the same n is the same note (1% flat).
 *
 * The frames are counted by the frame interrupt (zxsnd.asm snd_frame), so
 * a note ends on time however long the game is busy. On the AY it switches
 * to the second tone and to quiet. The beeper needs the CPU for every half
 * cycle: the tone plays while the game waits for the next frame
 * (frame_wait: zxsnd.asm's zx_beep_wait), and a short burst of it starts
 * each frame it sounds (the interrupt, the beam in the top border), so a
 * busy screen still has it. The interrupt leaves the sound alone while
 * snd_f is 0, so snd_play clears it first and sets it last.
 */
#include "sound.h"
#include "zx.h"

typedef struct {
    uint8_t delay1, frames1;         /* delay, frames */
    uint8_t delay2, frames2;         /* then a second tone (frames2 = 0: none) */
} Effect;

static const Effect effects[SND_COUNT] = {
    {  42,  3,   0,  0 },   /* select */
    { 132,  3,   0,  0 },   /* sample */
    { 255,  8,   0,  0 },   /* error (as low as it goes) */
    {  33,  4,   0,  0 },   /* buy */
    {  35,  8,  25, 14 },   /* alert: the only two notes, and the loudest */
    {  70,  6,   0,  0 },   /* auction over */
    {  30,  2,   0,  0 },   /* trade */
    { 165,  8,   0,  0 },   /* event */
    {  47, 10,   0,  0 },   /* founder */
    { 200,  1,   0,  0 },   /* step: a soft click */
    {  13,  2,   0,  0 },   /* tick: the time bar running out (map.c) */
    {  18,  2,   0,  0 },   /* tock */
};

/* zxsnd.asm's: what the frame interrupt plays */
volatile uint8_t snd_f, snd_nf;         /* frames of the tone, then of the second */
uint16_t snd_p2;                        /* the second tone's divisor (the AY's) */
uint16_t snd_hk, snd_hk2;               /* the beeper: a half cycle's delay (26 T loops) */
uint8_t snd_c, snd_c2;                  /* ... half cycles in the interrupt's burst */
uint8_t zx_ay;                          /* 1: there's an AY */
void ay_tone(uint16_t div, uint8_t vol);  /* channel A: divisor div, volume (15 loudest) */
void ay_quiet(void);
uint8_t ay_detect(void);

static uint8_t muted, soft;

#define BURST      2500         /* T-states of the interrupt's burst */
#define BURST_LOUD 5000         /* the alert's */
#define BURST_SOFT 900          /* a footstep's, a tick's */

static uint16_t divisor(uint8_t delay)
{
    uint16_t div = delay * 3u + (delay * 18u >> 8);          /* 3.07 delay */
    return div > 1023 ? 1023 : div;
}

/* The beeper's half cycle for divisor div: 15.8 div T-states (3.5 MHz / 2 /
 * (110,838 / div)), the delay loop's 26 T a pass and 142 around it
 * (zxsnd.asm); and the half cycles in a burst of so many T-states (one at
 * least). */
static void beeper(uint16_t div, uint16_t burst, uint16_t *loops, uint8_t *halves)
{
    uint16_t half = div * 16 - div / 5;
    *loops = half > 168 ? (half - 142) / 26 : 1;
    half = 26 * *loops + 142;
    *halves = half < burst ? (uint8_t)(burst / half) : 1;
}

void snd_init(void)
{
    zx_ay = ay_detect();
    if (zx_ay)
        ay_quiet();
}

void snd_play(uint8_t which)
{
    const Effect *eff = &effects[which];
    uint16_t burst;
    uint8_t vol;
    if (muted || (SND_SOFT(which) && (snd_f || snd_nf) && !soft))
        return;                     /* a footstep or tick cuts only its own */
    soft = SND_SOFT(which);
    snd_f = 0;
    snd_nf = 0;
    vol = which == SND_ALERT ? 15 : soft ? 9 : 12;     /* the alert loudest */
    burst = which == SND_ALERT ? BURST_LOUD : soft ? BURST_SOFT : BURST;
    if (zx_ay) {
        ay_tone(divisor(eff->delay1), vol);
        snd_p2 = eff->frames2 ? divisor(eff->delay2) : 0;
    } else {
        beeper(divisor(eff->delay1), burst, &snd_hk, &snd_c);
        if (eff->frames2)
            beeper(divisor(eff->delay2), burst, &snd_hk2, &snd_c2);
    }
    snd_nf = eff->frames2;
    snd_f = eff->frames1;
}

/* The interrupt keeps time (a blocked main loop mustn't hold a note).
 * Here only the rig's hook: snd_test = an effect + 1 plays it (tools/zxsim
 * pokes it, to record every effect). */
uint8_t snd_test;
void snd_tick(void)
{
    if (snd_test) {
        snd_play(snd_test - 1);
        snd_test = 0;
    }
}

void snd_toggle_mute(void)
{
    snd_f = 0;
    snd_nf = 0;
    muted ^= 1;
    if (zx_ay)
        ay_quiet();
}
