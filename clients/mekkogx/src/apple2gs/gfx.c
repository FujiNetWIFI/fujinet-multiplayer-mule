/*
 * gfx.c -- the Apple IIgs's screen (gfx.h) in Super Hi-Res: 320x200, two
 * pixels a colour clock, the Atari's 192 lines with four over and under
 * them. The drawing is engine.s's; the art and the colours are
 * tools/mkgfx_shr.py's.
 *
 * What a screen looks like in full is tools/gsref/gsref.c's to say: the
 * program's screen memory is held to it (tools/gsrig/check.py).
 *
 * A new screen (gfx_clear, gfx_map_frame, gfx_town) is drawn out of sight
 * and shown whole by the next frame_wait. The sprites too are the engine's
 * at frame_wait: put together before the blank, sent out as it begins; so
 * spr_flush has nothing to do.
 */
#include <string.h>
#include "gfx.h"
#include "gs.h"

/* tools/mkgfx_shr.py's numbers */
#define N_BG     0
#define N_BLACK  1
#define N_WHITE  2
#define N_CORRAL 14
extern const uint8_t n_of[];            /* C_* to a colour number (bank 0) */
extern const uint8_t shr_pics[], shr_cmule[], shr_blank[];     /* (bank 1: addresses only) */

GsSprite gs_want[SPR_SLOTS];
static uint8_t text_ink = N_WHITE;      /* what C_WHITE text is */
static uint8_t in_town, mules;          /* the M.U.L.E.s drawn in the corral */
static uint8_t is_on;
static uint8_t used[25];                /* text rows with something on them */

static void screen(uint8_t set, uint8_t ink)
{
    spr_hide_all();
    gp_set = set;
    text_ink = ink;
    in_town = 0;
    memset(used, 0, sizeof(used));
    gs_call(GS_CLEAR);
}

void gfx_init(void)
{
    memset((void *)0x0300, 0, 0xC0);
    gs_call(GS_INIT);
    screen(SET_TEXT, N_WHITE);
}

void gfx_clear(void)
{
    screen(SET_TEXT, N_WHITE);
}

void gfx_map_frame(void)
{
    screen(SET_MAP, N_BLACK);
}

/* ---- text ----------------------------------------------------------------- */

static void words(uint8_t cell_x, uint8_t cell_y, const char *text, uint8_t cnt, uint8_t col)
{
    used[cell_y] = 1;
    gp_x = cell_x * 4;
    gp_y = cell_y * 8 + GS_TOP;
    gp_src = (uint16_t)text;
    gp_n = cnt;
    gp_ink = col == C_WHITE ? text_ink : n_of[col];
    gs_call(GS_TEXT);
}

/* The corral's M.U.L.E.s, for the number of them the game writes there:
 * two columns of seven. */
static void corral(const char *text)
{
    uint8_t cnt = 0, idx;
    while (*text >= '0' && *text <= '9')
        cnt = cnt * 10 + (*text++ - '0');
    if (cnt > 14)
        cnt = 14;
    gp_h = 8;
    gp_ink = N_BLACK;
    gp_paper = N_CORRAL;
    while (mules != cnt) {
        idx = mules < cnt ? mules++ : --mules;
        gp_x = idx < 7 ? 104 : 112;
        gp_y = (idx < 7 ? idx : idx - 7) * 8 + 96 + GS_TOP;
        gp_src = (uint16_t)(mules > idx ? shr_cmule : shr_blank);
        gs_call(GS_MONO);
    }
    gp_paper = N_BG;
}

void gfx_textn(uint8_t cell_x, uint8_t cell_y, const char *text, uint8_t cnt, uint8_t col)
{
    if (cell_x > 39 || cell_y > 23)
        return;
    if (in_town) {
        if (cell_y == 13) {
            corral(text);
            return;
        }
        if (cell_y == 19) {                 /* (the corral's end is under six cells of it) */
            while (cnt && *text && cell_x < 40) {
                gp_paper = cell_x >= 24 && cell_x < 30 ? N_CORRAL : N_BG;
                words(cell_x, cell_y, text, 1, col);
                ++cell_x;
                ++text;
                --cnt;
            }
            gp_paper = N_BG;
            return;
        }
    }
    words(cell_x, cell_y, text, cnt, col);
}

void gfx_text(uint8_t cell_x, uint8_t cell_y, const char *text, uint8_t col)
{
    gfx_textn(cell_x, cell_y, text, 40, col);
}

void gfx_char(uint8_t cell_x, uint8_t cell_y, char chr, uint8_t col)
{
    static char one[2];
    one[0] = chr;
    gfx_textn(cell_x, cell_y, one, 1, col);
}

static const char spaces[] = "                                        ";
void gfx_clear_text(uint8_t cell_x, uint8_t cell_y, uint8_t wide)
{
    if (in_town || cell_x > 39 || cell_y > 23) {
        gfx_textn(cell_x, cell_y, spaces, wide, C_WHITE);
        return;
    }
    if (!used[cell_y])
        return;
    if (wide >= 40 - cell_x) {
        wide = 40 - cell_x;
        if (!cell_x)
            used[cell_y] = 0;
    }
    gp_x = cell_x * 4;                      /* (a rectangle: quicker than its spaces) */
    gp_y = cell_y * 8 + GS_TOP;
    gp_w = wide * 4;
    gp_h = 8;
    gp_ink = N_BG;
    gs_call(GS_FILL);
}

void gfx_bign(uint8_t cell_x, uint8_t cell_y, const char *text, uint8_t cnt, uint8_t col)
{
    gp_big = 1;
    words(cell_x & 0xFE, cell_y, text, cnt, col);
    gp_big = 0;
}

void gfx_big(uint8_t cell_x, uint8_t cell_y, const char *text, uint8_t col)
{
    gfx_bign(cell_x, cell_y, text, 20, col);
}

/* ---- rectangles, pictures ---------------------------------------------------- */

/* Lines y to y + h - 1 have something on them now (h: 1 at least). */
static void uses(uint8_t ypos, uint8_t high)
{
    uint8_t row = ypos >> 3, last = (uint8_t)(ypos + high - 1) >> 3;
    if (last > 24)
        last = 24;
    for (; row <= last; ++row)
        used[row] = 1;
}

static void box(uint8_t xpos, uint8_t ypos, uint8_t wide, uint8_t high, uint8_t col, uint8_t how)
{
    if (xpos > 159 || ypos > 191)
        return;
    if (wide > 160 - xpos)
        wide = 160 - xpos;
    if (high > 192 - ypos)
        high = 192 - ypos;
    if (!wide || !high)
        return;
    uses(ypos, high);
    gp_x = xpos;
    gp_y = ypos + GS_TOP;
    gp_w = wide;
    gp_h = high;
    gp_ink = n_of[col];
    gs_call(how);
}

void gfx_fill(uint8_t xpos, uint8_t ypos, uint8_t wide, uint8_t high, uint8_t col)
{
    box(xpos, ypos, wide, high, col, GS_FILL);
}

void gfx_hdots(uint8_t xpos, uint8_t ypos, uint8_t wide, uint8_t col)
{
    box(xpos, ypos, wide, 1, col, GS_DOTS);
}

void gfx_pic(uint8_t xpos, uint8_t ypos, uint8_t pic, uint8_t col)
{
    uses(ypos, 16);
    gp_x = xpos;
    gp_y = ypos + GS_TOP;
    gp_h = 16;
    gp_src = (uint16_t)(shr_pics + pic * 16);
    gp_ink = n_of[col];
    gs_call(GS_MONO);
}

void gfx_plot(uint8_t plot, const PlotLook *look)
{
    uint8_t line = 0;
    while (plot > 8) {
        plot -= 9;
        ++line;
    }
    gp_x = plot * 16 + 8;
    gp_y = line * 32 + 16 + GS_TOP;
    uses(line * 32 + 16, 32);
    gp_src = (uint16_t)look;
    gp_ink = look->col == C_WHITE ? N_WHITE : n_of[look->col];
    gs_call(GS_PLOT);
}

void gfx_town(void)
{
    screen(SET_TOWN, N_BLACK);
    in_town = 1;
    mules = 0;
    gs_call(GS_TOWN);
}

/* ---- sprites ------------------------------------------------------------------ */

void spr_set(uint8_t slot, uint8_t shape, uint8_t frame, int16_t xpos, int16_t ypos,
             uint8_t col, uint8_t flags)
{
    GsSprite *text = gs_want + slot;
    text->shape = shape;
    text->frame = frame;
    text->left = xpos;
    text->top = ypos;
    text->col = n_of[col];
    text->flags = flags;
}

void spr_hide(uint8_t slot)
{
    gs_want[slot].shape = 255;
}

void spr_hide_all(void)
{
    uint8_t idx;
    for (idx = 0; idx < SPR_SLOTS; ++idx)
        gs_want[idx].shape = 255;
}

void spr_flush(void)
{
}

void gfx_compose(void)
{
    gs_call(GS_COMPOSE);
}

void gfx_out(void)
{
    if (gp_shows) {
        gs_call(GS_OUT);
        return;
    }
    gs_call(GS_SHOW);
    if (!is_on) {
        is_on = 1;
        gs_on();
    }
}
