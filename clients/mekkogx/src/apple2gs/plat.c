/*
 * plat.c -- the Apple IIgs's start-up, clock and way out (src/apple2/
 * plat.c's counterpart: MULEGS is the second program on the Apple II's
 * disk, which the loader picks on a IIgs).
 *
 * The clock is the vertical blank's latch (gslow.s). It counts one blank
 * while a network call blocks; the server's clock puts back the rest
 * (main.c's clock_sync, frame_lost).
 */
#include <apple2.h>
#include <stdlib.h>
#include "plat.h"
#include "gfx.h"
#include "gs.h"

static uint16_t seed = 0x1234;
uint16_t passes;                        /* frame_wait's calls (for tools/gsrig) */

void clk_init(void);                    /* gslow.s */
uint8_t vbl_pal(void);
extern uint8_t clk_pal;
void snd_stop(void);                    /* snd.s */

#define DEVCNT   (*(volatile uint8_t *)0xBF31)
#define DEVLST   ((volatile uint8_t *)0xBF32)
#define DEVADR32 (*(volatile uint16_t *)0xBF26)      /* slot 3, drive 2 */
#define NODEV    (*(volatile uint16_t *)0xBF10)

/* ---- start-up, once: a constructor (before main, before BSS is cleared
 * and the language card's code copied: nothing here may write BSS), in
 * the ONCE segment, which BSS takes over after. ----------------------- */
#pragma code-name (push, "ONCE")
#pragma static-locals (push, off)

/* /RAM lives in bank 1, where the screen and the engine are: unplug it
 * (ProDOS TN #8). */
static void ram_off(void)
{
    uint8_t idx, jdx;
    if (DEVADR32 == NODEV)
        return;
    for (idx = DEVCNT + 1; idx--;) {
        if ((DEVLST[idx] & 0xF0) == 0xB0) {
            for (jdx = idx; jdx < DEVCNT; ++jdx)
                DEVLST[jdx] = DEVLST[jdx + 1];
            DEVLST[DEVCNT] = 0;
            --DEVCNT;
            DEVADR32 = NODEV;
            return;
        }
    }
}

void plat_boot(void)
{
    ram_off();
    *(volatile uint8_t *)0xC000 = 0;    /* 80STORE off: main memory's own pages */
    *(volatile uint8_t *)0xC054 = 0;
}

#pragma static-locals (pop)
#pragma code-name (pop)

const char *plat_init(void)
{
    clk_pal = vbl_pal();
    clk_init();
    gs_setup();
    gfx_init();
    return 0;
}

/* Out to what started us: the Finder, or ProDOS. */
void plat_quit(void)
{
    snd_stop();
    gs_off();
    exit(0);
}

/* The sprites are put together before the blank and sent out as it begins,
 * ahead of the picture's first line. */
void frame_wait(void)
{
    static uint16_t seen;
    gfx_compose();
    while (frame_count == seen)
        frame_tick();
    gfx_out();
    ++passes;
    seen = frame_count;
    seed += frame_count;
}

void frame_lost(uint8_t jiffies)
{
    frame_count += jiffies;
}

uint8_t plat_rand(void)
{
    /* xorshift, stirred by the frame count */
    seed ^= seed << 7;
    seed ^= seed >> 9;
    seed ^= seed << 8;
    return (uint8_t)seed;
}
