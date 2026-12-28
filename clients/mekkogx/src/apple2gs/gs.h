/* gs.h -- what the IIgs's assembly gives its C: the engine that draws
 * (engine.s, the 65816 in bank 1), the clock and the switches (gslow.s).
 * The game's C runs in emulation mode in bank 0, as every Apple II's does;
 * gs_call goes over to the engine. */
#ifndef GS_H
#define GS_H

#include <stdint.h>

/* the engine's calls (engine.s's table: twice the number) */
enum {
    GS_INIT = 0, GS_CLEAR = 2, GS_SHOW = 4, GS_COMPOSE = 6, GS_OUT = 8, GS_FILL = 10, GS_DOTS = 12,
    GS_TEXT = 14, GS_MONO = 16, GS_PLOT = 18, GS_TOWN = 20, GS_OVERLAY = 22
};
void __fastcall__ gs_call(uint8_t what);

/* what goes with a call: the engine's direct page (gs.inc) */
#define GP(pos)   (*(uint16_t *)(0x0300 + (pos)))
#define gp_x     GP(0x10)               /* clocks (a byte each), screen lines */
#define gp_y     GP(0x12)
#define gp_w     GP(0x14)
#define gp_h     GP(0x16)
#define gp_src   GP(0x18)
#define gp_n     GP(0x1A)
#define gp_ink   GP(0x1C)               /* colour numbers */
#define gp_paper GP(0x1E)
#define gp_big   GP(0x20)
#define gp_set   GP(0x22)
#define gp_shows GP(0x24)
#define gp_drew  GP(0x28)
#define GS_TOP   4                      /* the Atari's line 0 */

enum { SET_TEXT, SET_MAP, SET_TOWN };

/* a sprite as the engine reads it: a shape of 255 is none */
typedef struct {
    uint8_t shape, frame;
    int16_t left, top;
    uint8_t col, flags;
} GsSprite;

void gs_setup(void);
void gs_on(void);                       /* gslow.s: Super Hi-Res shows, black round it */
void gs_off(void);                      /* ...and the machine as it was, the text screen */
uint8_t gs_booted(void);                /* what the machine started with: 1 GS/OS */

/* gfx.c, for frame_wait: the sprites put together, then all of it shown */
void gfx_compose(void);
void gfx_out(void);

#endif
