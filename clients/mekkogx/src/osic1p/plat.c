/*
 * plat.c -- the Challenger 1P with the FujiNet card: start-up, the frame
 * clock, randomness and quitting (src/platform-specific/plat.h).
 *
 * Nothing on a C1P interrupts and its frame can't be read, so the clock is
 * the card's TICK, a free-running count of milliseconds in 8 bits, made
 * jiffies here (3 to 50 ms). It has to be looked at more often than every
 * quarter second or a lap is lost: frame_tick does it, the drawing calls it
 * as it goes, and src/osic1p/track.s folds it in while it reads the disk.
 * main.c catches the game's logic up with the jiffies that passed.
 *
 * At start-up (src/osic1p/bank.c asks first): the 630 board (its colour
 * memory keeps a nibble), and CONFIG's screen settings, the card's INFO.
 */
#include <stdint.h>
#include <string.h>
#include "mule.h"
#include "osi.h"
#include "fujinet-fuji.h"

#define INFO_LEN  6
#define INFO_WAIT 300           /* ms for each byte of the card's INFO */

uint8_t osi_color, osi_board, osi_prefs;
uint16_t plat_seed = 0x1234;    /* (clock.s stirs it) */

/* the clock, frame_wait, frame_tick, frame_lost: src/osic1p/clock.s */

/* ---- the start (in the boot's overlay: src/osic1p/bank.c reads it first) */
#pragma code-name (push, "OVERLAY1")

/* A 630 board's colour memory keeps 4 bits; with none, nothing is there. */
static uint8_t probe_630(void)
{
    static uint8_t old, low, high;
    old = OSI_CRAM[0];
    OSI_CRAM[0] = 0x05;
    low = OSI_CRAM[0] & 0x0F;
    OSI_CRAM[0] = 0x0A;
    high = OSI_CRAM[0] & 0x0F;
    OSI_CRAM[0] = old;
    return low == 0x05 && high == 0x0A;
}

/* CONFIG's screen setting, from the card's INFO ('C' '1', then four
 * settings, the last the screen); 0 when no card answers. */
uint8_t osi_card_info(void)
{
    static uint8_t info[INFO_LEN], i, last;
    static uint16_t waited;
    PIPE_CONTROL = CTL_FLUSH;
    PIPE_CONTROL = CTL_INFO;
    for (i = 0; i < INFO_LEN; ++i) {
        for (waited = 0; !(PIPE_STATUS & ST_AVAIL); ) {
            last = PIPE_TICK;
            while (PIPE_TICK == last && !(PIPE_STATUS & ST_AVAIL))
                ;
            if (++waited > INFO_WAIT)
                return 0;
        }
        info[i] = PIPE_GETC;
    }
    osi_tick_last = PIPE_TICK;
    if (info[0] != 'C' || info[1] != '1')
        return 0;
    return info[5];
}

const char *plat_init(void)
{
    osi_board = probe_630();
    osi_color = osi_board && (osi_prefs & PREF_COLOR);
    OSI_VCTRL = (osi_prefs & PREF_48X12 ? VCTRL_48 : 0) | (osi_color ? VCTRL_CLR : 0);
    plat_seed ^= PIPE_TICK;
    gfx_init();
    return 0;
}

#pragma code-name (pop)

/* Back to CONFIG: the card puts it back as drive A and the ROM starts
 * over, to its D/C/W/M prompt, whose D boots it. */
void plat_quit(void)
{
    snd_stop();
    trk_off();
    OSI_VCTRL = 0;
    memset(OSI_VRAM, ' ', 0x400);
    fuji_set_boot_mode(FUJI_BOOT_MODE_CONFIG);
    __asm__("jmp $FF00");
}

uint8_t plat_rand(void)
{
    plat_seed ^= plat_seed << 7;
    plat_seed ^= plat_seed >> 9;
    plat_seed ^= plat_seed << 8;
    return (uint8_t)plat_seed;
}
