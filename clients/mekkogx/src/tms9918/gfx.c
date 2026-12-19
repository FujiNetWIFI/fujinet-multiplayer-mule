/*
 * gfx.c -- gfx.h on the TMS9918A (the Adam, the MSX) and the SMS: Graphics
 * II, a 256 x 192 bitmap in which each 8-pixel row of a cell has two
 * colours. The SMS shows the same cells in its own mode (vram_sms.h).
 *
 * x is scaled 3/2 from the Atari's colour clocks, 4 pixels in: 160 clocks
 * are pixels 4..243, and a plot (16 clocks from clock 8 + 16k) is exactly
 * the three cells from pixel 16 + 24k. Text is in whole cells, 32 across
 * (the Namco font the other Adam games use); lines are the Atari's own.
 *
 * Drawing reads the 8 pattern and 8 colour bytes of each cell it touches,
 * paints them (paint(): a colour the cell hasn't got takes the place of
 * the one with fewer pixels left, which then show in the new colour) and
 * writes them back. Plots and the town are cell-aligned and made whole.
 * Where the cells are kept is the VDP's business: vram_tms.h on the
 * TMS9918A, src/sms/vram_sms.h on the SMS.
 *
 * The sprites are the VDP's (16 x 16, one colour each): a slot is up to
 * four of them side by side and one above the other, with its own four
 * pattern names; a pattern is sent when its frame changes. With five on a
 * line the VDP drops the fifth: the order is rotated a frame at a time so
 * that they flicker instead.
 */
#include <string.h>
#include "mule.h"
#include "gfxdata.h"
#include "vdp.h"

#define PX(x) ((uint16_t)(x) + ((uint8_t)(x) >> 1) + 4)

#ifdef __SPECTRUM__
/* Logical colours -> ZX Spectrum codes: the colour (1 blue, 2 red,
 * 3 magenta, 4 green, 5 cyan, 6 yellow, 7 white) + 8 if BRIGHT; black 0
 * (src/zxspectrum/vram_zx.h). The plains' grey is white without BRIGHT. */
#ifndef ZX_P3
#define ZX_P3 10                /* player 3: bright red (14: bright yellow) */
#endif
static const uint8_t tms_of[16] = {
    0,          /* C_BLACK */
    15,         /* C_WHITE */
    9,          /* C_BLUE: player 0 */
    11,         /* C_PURPLE: player 1 */
    12,         /* C_GREEN: player 2 */
    ZX_P3,      /* C_ORANGE */
    2,          /* C_RED */
    14,         /* C_YELLOW */
    7,          /* C_GREY */
    13,         /* C_CYAN */
    2,          /* C_BROWN */
    6,          /* C_TAN */
    13,         /* C_LTBLUE */
    4,          /* C_DKGREEN */
    10,         /* C_PINK */
    ZX_P3,      /* C_P3: player 3 */
};
#define T_BLACK  0
#define T_WHITE  15
#define T_PLAINS 7              /* the map's grey */
#define T_RIVER  1              /* blue */
#else
/* Logical colours -> TMS9918 colours (1 black, 2 medium green, 3 light
 * green, 5 light blue, 6 dark red, 7 cyan, 8 medium red, 9 light red,
 * 10 dark yellow, 11 light yellow, 12 dark green, 13 magenta, 14 grey,
 * 15 white). */
static const uint8_t tms_of[16] = {
    1,          /* C_BLACK */
    15,         /* C_WHITE */
    5,          /* C_BLUE: player 0 */
    13,         /* C_PURPLE: player 1 */
    2,          /* C_GREEN: player 2 */
    9,          /* C_ORANGE */
    8,          /* C_RED */
    11,         /* C_YELLOW */
    14,         /* C_GREY */
    7,          /* C_CYAN */
    6,          /* C_BROWN */
    10,         /* C_TAN */
    5,          /* C_LTBLUE */
    12,         /* C_DKGREEN */
    9,          /* C_PINK */
    9,          /* C_P3: player 3, orange */
};
#define T_BLACK  1
#define T_WHITE  15
#define T_PLAINS 14             /* the map's grey */
#define T_RIVER  4              /* dark blue (player 0 is light blue) */
#endif

static uint8_t bgc = T_BLACK;   /* what "black" is: the background */
uint8_t vdp_seen;

static uint8_t tcol(uint8_t c)
{
    return c == C_BLACK ? bgc : tms_of[c & 15];
}

/* One cell: its patterns and colours while it is painted. */
static uint8_t cp[8], cc[8];
static uint16_t ca;

/* Text, cut to the screen (take(): it may be in the overlay window, which
 * ART_BEGIN changes). */
static char tbuf[TCOLS + 1];

static const uint8_t *glyph_of(char c)
{
    if (c >= 'a' && c <= 'z')
        c -= 32;
    if (c < 32 || c > 95)
        c = '?';
    return tms_font + ((uint8_t)(c - 32) << 3);
}

#if defined(__SPECTRUM__)
#include "vram_zx.h"
#elif defined(__SMS__)
#include "vram_sms.h"
#else
#include "vram_tms.h"
#endif

/* The pixels set in a byte, by table (made in gfx_init): counting them
 * bit by bit made a plot cost three frames. */
uint8_t popc[256];
#define nbits(v) popc[(uint8_t)(v)]

#ifndef VRAM_PAINT
/* Line r of the cell: the pixels in m become colour c. */
static void paint(uint8_t r, uint8_t m, uint8_t c)
{
    uint8_t p = cp[r], f = cc[r] >> 4, b = cc[r] & 15, rest;
    if (!m)
        return;
    if (m == 0xFF) {
        cp[r] = 0;
        cc[r] = (uint8_t)(c << 4) | c;
        return;
    }
    if (f == b)
        p = 0;                  /* one colour: it is all background */
    if (c == f && f != b) {
        cp[r] = p | m;
        return;
    }
    if (c == b) {
        cp[r] = p & ~m;
        return;
    }
    rest = ~m;
    if (nbits(p & rest) <= nbits(~p & rest)) {
        cc[r] = (uint8_t)(c << 4) | b;      /* the foreground becomes c */
        cp[r] = p | m;
    } else {
        cc[r] = (uint8_t)(f << 4) | c;      /* the background becomes c */
        cp[r] = p & ~m;
    }
}
#endif

/* ---- painting rectangles ------------------------------------------------ */
/* A line picture for op(): up to 8 lines of the screen's 256 pixels. */
static uint8_t tb[8][32];
static uint8_t op_col, op_bg;   /* op_bg 0: leave the rest */
static uint8_t op_pic;          /* 1: paint tb's pixels, else all */

/* Pixels px0 .. px1 - 1 of lines y .. y + h - 1 (h <= 8 with a picture,
 * whose line 0 is line y). */
static void op(uint16_t px0, uint16_t px1, uint8_t y, uint8_t h)
{
    uint8_t cx, cx0, cx1, cy, cy1, r, r0, r1, m, lm, rm, ye;
    if (px1 > 256)
        px1 = 256;
    if (y >= 192 || px0 >= px1 || !h)
        return;
    ye = (y + h > 192) ? 192 : (uint8_t)(y + h);
    cx0 = (uint8_t)(px0 >> 3);
    cx1 = (uint8_t)((px1 - 1) >> 3);
    lm = 0xFF >> (px0 & 7);
    rm = 0xFF << (7 - ((px1 - 1) & 7));
    cy1 = (uint8_t)((ye - 1) >> 3);
    for (cy = y >> 3; cy <= cy1; ++cy) {
        r0 = (cy << 3) < y ? (y & 7) : 0;
        r1 = ((cy << 3) + 8 > ye) ? (uint8_t)(ye - (cy << 3)) : 8;
        for (cx = cx0; cx <= cx1; ++cx) {
            m = 0xFF;
            if (cx == cx0)
                m &= lm;
            if (cx == cx1)
                m &= rm;
            cell_at(cx, cy);
            if (!op_pic && m == 0xFF && r0 == 0 && r1 == 8) {
                memset(cp, 0, 8);   /* all of it: no need to look */
                memset(cc, (uint8_t)(op_col << 4) | op_col, 8);
#ifdef VRAM_PAINT_ROWS
            } else if (!op_pic) {
                cell_load();        /* (the backend's: rows of one colour at once) */
                paint_rows(r0, r1, m, op_col);
#endif
            } else {
                cell_load();
                for (r = r0; r < r1; ++r) {
                    if (!op_pic) {
                        paint(r, m, op_col);
                        continue;
                    }
                    if (op_bg)
                        paint(r, m, op_bg);
                    paint(r, m & tb[(cy << 3) + r - y][cx], op_col);
                }
            }
            cell_store();
        }
    }
}

static void fill_px(uint16_t px0, uint16_t px1, uint8_t y, uint8_t h, uint8_t col)
{
    op_col = col;
    op_pic = 0;
    op(px0, px1, y, h);
}

/* tb line r gets the pixels of v (bit 15 left) from pixel px. */
static void tb_put(uint8_t r, uint16_t px, uint16_t v)
{
    uint8_t *d, sh, i;
    if (px >= 256 || !v)
        return;
    i = (uint8_t)(px >> 3);
    d = &tb[r][i];
    sh = px & 7;
    d[0] |= (uint8_t)((v >> sh) >> 8);
    if (i < 31)
        d[1] |= (uint8_t)(v >> sh);
    if (sh && i < 30)
        d[2] |= (uint8_t)(v << (8 - sh));
}

/* ---- set-up ------------------------------------------------------------- */
void spr_hide_all(void);
static void spr_init(void);

void gfx_init(void)
{
    uint16_t i;
    for (i = 1; i < 256; ++i)
        popc[i] = popc[i >> 1] + (uint8_t)(i & 1);
    vram_init();
    spr_init();
}

void gfx_clear(void)
{
    spr_hide_all();
    spr_flush();
    bgc = T_BLACK;
    vram_clear();
}

void gfx_map_frame(void)
{
    spr_hide_all();
    spr_flush();
    bgc = T_PLAINS;
    vram_clear();
}

/* ---- text --------------------------------------------------------------- */
/* A character is a whole cell (the Namco font, 32 across: TCOLS), written
 * straight in (text_cells: the backend's): its 8 pattern bytes, then 8
 * colour bytes. Big text is the same (BIGW 1). */

/* s, at most n characters, cut at the right edge from tx: into tbuf (it may
 * be in the overlay window, which ART_BEGIN changes). */
static uint8_t take(const char *s, uint8_t n, uint8_t tx)
{
    uint8_t k = 0;
    while (k < n && s[k] && tx < TCOLS) {
        tbuf[k] = s[k];
        ++k;
        ++tx;
    }
    return k;
}

void gfx_textn(uint8_t tx, uint8_t ty, const char *s, uint8_t n, uint8_t col)
{
    uint8_t k;
    if (ty > 23 || tx >= TCOLS)
        return;
    k = take(s, n, tx);
    if (k)
        text_cells(tx, ty, k, tcol(col), 1);
}

void gfx_text(uint8_t tx, uint8_t ty, const char *s, uint8_t col)
{
    gfx_textn(tx, ty, s, TCOLS, col);
}

void gfx_char(uint8_t tx, uint8_t ty, char c, uint8_t col)
{
    char s[2];
    s[0] = c;
    s[1] = 0;
    gfx_textn(tx, ty, s, 1, col);
}

void gfx_clear_text(uint8_t tx, uint8_t ty, uint8_t w)
{
    if (tx >= TCOLS || ty > 23)
        return;
    if (tx + w > TCOLS)
        w = TCOLS - tx;
    text_cells(tx, ty, w, bgc, 0);
}

void gfx_bign(uint8_t tx, uint8_t ty, const char *s, uint8_t n, uint8_t col)
{
    gfx_textn(tx, ty, s, n, col);
}

void gfx_big(uint8_t tx, uint8_t ty, const char *s, uint8_t col)
{
    gfx_textn(tx, ty, s, TCOLS, col);
}

/* ---- rectangles --------------------------------------------------------- */
void gfx_fill(uint8_t x, uint8_t y, uint8_t w, uint8_t h, uint8_t col)
{
    fill_px(PX(x), PX(x + w), y, h, tcol(col));
}

/* Line y, pixels px0 .. px1 - 1: pic's pixels become colour c. Only that
 * line's pattern and colour byte of each cell is read and written where
 * the VDP allows (row_load/row_store; op() moves all 16 of every cell), or
 * the backend does the whole line (VRAM_LINE: the SMS). */
static void op_line(uint16_t px0, uint16_t px1, uint8_t y, const uint8_t *pic, uint8_t c)
{
#ifdef VRAM_LINE
    uint8_t cx0, cx1, cy, lm, rm, r = y & 7;
#else
    uint8_t cx, cx0, cx1, cy, lm, rm, m, r = y & 7;
#endif
    if (px1 > 256)
        px1 = 256;
    if (y >= 192 || px0 >= px1)
        return;
    cx0 = (uint8_t)(px0 >> 3);
    cx1 = (uint8_t)((px1 - 1) >> 3);
    lm = 0xFF >> (px0 & 7);
    rm = 0xFF << (7 - ((px1 - 1) & 7));
    cy = y >> 3;
#ifdef VRAM_LINE
    line_cells(cx0, cx1, cy, r, pic, lm, rm, c);    /* the backend's own */
#else
    for (cx = cx0; cx <= cx1; ++cx) {
        m = pic[cx];
        if (cx == cx0)
            m &= lm;
        if (cx == cx1)
            m &= rm;
        if (!m)
            continue;
        cell_at(cx, cy);
        row_load(r);
        paint(r, m, c);
        row_store(r);
    }
#endif
}

/* The dots are made again only for another x or width (the auction's
 * lines move a step every few frames, always the same dots). */
void gfx_hdots(uint8_t x, uint8_t y, uint8_t w, uint8_t col)
{
    static uint8_t dots[32], dx = 255, dw;
    uint8_t c;
    if (x != dx || w != dw) {
        dx = x;
        dw = w;
        memset(tb[0], 0, 32);
        for (c = 0; c < w; c += 2)
            tb_put(0, PX(x + c), PX(x + c + 1) - PX(x + c) > 1 ? 0xC000 : 0x8000);
        memcpy(dots, tb[0], 32);
    }
    op_line(PX(x), PX(x + w), y, dots, tcol(col));
}

void gfx_pic(uint8_t x, uint8_t y, uint8_t pic, uint8_t col)
{
    uint8_t half, r;
    uint16_t px0 = PX(x);
    for (half = 0; half < 2; ++half) {
        memset(tb, 0, sizeof(tb));
        ART_BEGIN();
        for (r = 0; r < 8; ++r)
            tb_put(r, px0, wide12[tms_pics[pic][half * 4 + (r >> 1)]] << 4);
        ART_END();
        op_col = tcol(col);
        op_bg = bgc;
        op_pic = 1;
        op(px0, px0 + 12, y + half * 8, 8);
    }
}

/* ---- the map ------------------------------------------------------------ */
static const uint8_t zeros[96];
uint16_t gfx_nplot;             /* (the harnesses peek it) */

/* A plot: three cells by four, made whole. Each cell line shows the first
 * of the owner's (border, icon, dots), white or black (mountains, the
 * store) and the river that it has, over the plains or over the next one
 * of them, whichever has more pixels there: plotcell.asm works that out
 * for the 96 bytes (in C it took three frames a plot), from the layers
 * gathered into pl_trip, into pl_out, which is then sent. */
uint8_t pl_trip[3 * 96];        /* owner, white or black, river */
uint8_t pl_out[12][16];         /* a cell's 8 pattern bytes, 8 colour bytes */
uint8_t pl_c0, pl_c1, pl_c1b, pl_bg, pl_bgbg, pl_rbg;   /* colours */
void plot_cells(void);

static void or96(uint8_t *d, const uint8_t *s)
{
    uint8_t i = 96;
    do {
        *d++ |= *s++;
    } while (--i);
}

void gfx_plot(uint8_t p, const PlotLook *look)
{
    const uint8_t *wh = zeros, *rv = zeros;
    uint8_t *o;
    uint8_t i, k, t, cx, cy, cx0, cy0, c1, bare;

#ifdef PLOT_MEMO
    if (plot_memo_show(p, (const uint8_t *)look, bgc)) {
        ++gfx_nplot;
        return;
    }
#endif
    ART_BEGIN();
    memset(pl_trip, 0, 96);
    if (look->store) {
        wh = plot_parts[PP_STORE];
    } else {
        if (look->owned) {
            memcpy(pl_trip, plot_parts[PP_BORDER], 96);
            if (look->icon)
                or96(pl_trip, plot_parts[PP_ICON + look->icon - 1]);
            if (look->dots) {
                for (i = 0; i < look->dots && i < 8; ++i) {
                    k = plot_dots[i][0] * 3 + (plot_dots[i][1] >> 3);
                    t = 0xC0 >> (plot_dots[i][1] & 7);
                    pl_trip[k] |= t;
                    pl_trip[k + 3] |= t;
                }
            }
        }
        if (look->mountains)
            wh = plot_parts[PP_MOUNT + look->mountains - 1];
        if (look->river)
            rv = plot_parts[PP_RIVER];
    }
    bare = !look->store && !look->owned && !look->mountains && !look->river;
    if (!bare) {
        memcpy(pl_trip + 96, wh, 96);
        memcpy(pl_trip + 192, rv, 96);
    }
    ART_END();
    ++gfx_nplot;
    c1 = (look->mountains && !look->store) ? T_BLACK : T_WHITE;
    pl_c0 = tms_of[look->col & 15] << 4;
    pl_c1 = c1 << 4;
    pl_c1b = c1;
    pl_bg = bgc;
    pl_bgbg = (uint8_t)(bgc << 4) | bgc;
    pl_rbg = (T_RIVER << 4) | bgc;
    if (bare) {                 /* the plains: nothing to work out */
        o = pl_out[0];
        for (i = 0; i < 12; ++i, o += 16) {
            memset(o, 0, 8);
            memset(o + 8, pl_bgbg, 8);
        }
    } else {
        plot_cells();
    }
    o = pl_out[0];
    cx0 = 2 + 3 * (p % 9);
    cy0 = 2 + 4 * (p / 9);
    for (cy = 0; cy < 4; ++cy)
        for (cx = 0; cx < 3; ++cx, o += 16) {
            cell_at(cx0 + cx, cy0 + cy);
            cell_put(o);
        }
#ifdef PLOT_MEMO
    plot_memo_keep(p, (const uint8_t *)look, bgc);
#endif
}

/* ---- the town ----------------------------------------------------------- */
/* town_rle: n < 128, n + 1 bytes follow; n >= 128, the next byte n - 125
 * times. Unpacked a half cell row (152 bytes) at a time. */
static const uint8_t *rl_src;
static uint8_t rl_lit, rl_run, rl_v;

static void unpack(uint8_t *d, uint8_t n)
{
    uint8_t c;
    while (n--) {
        if (!rl_lit && !rl_run) {
            c = *rl_src++;
            if (c >= 128) {
                rl_run = c - 125;
                rl_v = *rl_src++;
            } else {
                rl_lit = c + 1;
            }
        }
        if (rl_run) {
            --rl_run;
            *d++ = rl_v;
        } else {
            --rl_lit;
            *d++ = *rl_src++;
        }
    }
}

void gfx_town(void)
{
    static uint8_t buf[TOWN_CW * 8];
    uint8_t cy;
#ifdef TOWN_MEMO
    if (town_memo_show(bgc))
        return;
#endif
    rl_src = town_rle;
    rl_lit = rl_run = 0;
    for (cy = 0; cy < TOWN_CH; ++cy) {
        ART_BEGIN();
        unpack(buf, sizeof(buf));
        unpack(pl_trip, TOWN_COLB);     /* (free while no plot is made) */
        ART_END();
        town_row(cy, buf, pl_trip);
    }
#ifdef TOWN_MEMO
    town_memo_keep(bgc);
#endif
}

/* ---- sprites ------------------------------------------------------------ */
#define PARTS 4                 /* VDP sprites (and pattern names) a slot */

static uint8_t s_on[SPR_SLOTS], s_shape[SPR_SLOTS], s_frame[SPR_SLOTS];
static uint8_t s_col[SPR_SLOTS], s_flags[SPR_SLOTS];
static int16_t s_x[SPR_SLOTS], s_y[SPR_SLOTS];
static uint8_t s_sent_shape[SPR_SLOTS], s_sent_frame[SPR_SLOTS];
#if SPR_COL_IN_PAT
static uint8_t s_sent_col[SPR_SLOTS];
#endif
static uint8_t any_dirty, rot;
#ifdef SPR_CACHE
static uint8_t send_shape;      /* send()'s shape, for the backend's cache */
#endif

static void spr_init(void)
{
    memset(s_sent_shape, 0xFF, sizeof(s_sent_shape));   /* nothing sent */
}

void spr_set(uint8_t i, uint8_t shape, uint8_t frame, int16_t x, int16_t y,
             uint8_t col, uint8_t flags)
{
    if (s_on[i] && s_x[i] == x && s_y[i] == y && s_frame[i] == frame &&
        s_shape[i] == shape && s_col[i] == col && s_flags[i] == flags)
        return;
    s_on[i] = 1;
    s_shape[i] = shape;
    s_frame[i] = frame;
    s_x[i] = x;
    s_y[i] = y;
    s_col[i] = col;
    s_flags[i] = flags;
    any_dirty = 1;
}

void spr_hide(uint8_t i)
{
    if (!s_on[i])
        return;
    s_on[i] = 0;
    any_dirty = 1;
}

void spr_hide_all(void)
{
    uint8_t i;
    for (i = 0; i < SPR_SLOTS; ++i)
        spr_hide(i);
}

/* The frame slot i shows (mirrored ones are frames of their own). */
static uint8_t frame_of(uint8_t i)
{
    uint8_t f = s_frame[i];
    if (s_flags[i] & SPR_FLIPX) {
        if (s_shape[i] == SH_MULE)
            f += 4;
        else if (s_shape[i] == SH_FIGURE && (f % 10) < 2)
            f += 2;
    }
    return f;
}

/* Send slot i's frame f as its patterns: part = column + 2 * row... in
 * order along the rows of VDP sprites (in TMS colour c, where the VDP
 * keeps the colour in the pattern). */
static void send(uint8_t i, const ShapeDef *d, uint8_t f, uint8_t cols, uint8_t rows,
                 uint8_t c)
{
    static uint8_t pat[32];
    uint8_t line[6];
    const uint8_t *src;
    uint8_t part, gc, gr, l, row, b;
    uint16_t v;

    ART_BEGIN();
    src = d->data + (uint16_t)f * d->wb * d->h;
    part = 0;
    for (gr = 0; gr < rows; ++gr) {
        for (gc = 0; gc < cols; ++gc, ++part) {
#ifdef SPR_CACHE
            if (spr_cache_get(send_shape, f, part, pat)) {
                spr_pattern(i * PARTS + part, pat, c);
                continue;
            }
#endif
            for (l = 0; l < 16; ++l) {
                row = (gr << 4) + l;
                pat[l] = pat[16 + l] = 0;
                if (row >= d->h)
                    continue;
                memset(line, 0, sizeof(line));
                for (b = 0; b < d->wb && b < 4; ++b) {
                    /* 8 clocks -> 12 pixels, from pixel 12b */
                    v = wide12[src[row * d->wb + b]];
                    if (b & 1) {
                        line[(b >> 1) * 3 + 1] |= (uint8_t)(v >> 8);
                        line[(b >> 1) * 3 + 2] = (uint8_t)v;
                    } else {
                        line[(b >> 1) * 3] = (uint8_t)(v >> 4);
                        line[(b >> 1) * 3 + 1] = (uint8_t)(v << 4);
                    }
                }
                pat[l] = line[gc * 2];
                pat[16 + l] = line[gc * 2 + 1];
            }
#ifdef SPR_CACHE
            spr_cache_put(send_shape, f, part, pat);
#endif
            spr_pattern(i * PARTS + part, pat, c);
        }
    }
    ART_END();
}

void spr_flush(void)
{
    const ShapeDef *d;
    uint8_t i, k, f, cols, rows, gc, gr, part, shape, h, c;
    int16_t x, y;

    if (!any_dirty && !(vdp_seen & 0x40))
        return;
    if (vdp_seen & 0x40)            /* a sprite was dropped: take turns */
        rot = rot + 1 < SPR_SLOTS ? rot + 1 : 0;
    vdp_seen = 0;
    any_dirty = 0;
    sat_begin();
    for (k = 0; k < SPR_SLOTS; ++k) {
        i = k + rot;
        if (i >= SPR_SLOTS)
            i -= SPR_SLOTS;
        if (!s_on[i])
            continue;
        shape = s_shape[i];
        ART_BEGIN();
        d = &tms_shapes[shape];
        h = d->h;
        cols = (uint8_t)(((d->w * 3 + 1) / 2 + 15) >> 4);
        ART_END();
        rows = (h + 15) >> 4;
        if (cols * rows > PARTS)
            rows = PARTS / cols;
        f = frame_of(i);
        c = tms_of[s_col[i] & 15];
#if SPR_COL_IN_PAT
        if (s_sent_shape[i] != shape || s_sent_frame[i] != f || s_sent_col[i] != c) {
            s_sent_col[i] = c;
#else
        if (s_sent_shape[i] != shape || s_sent_frame[i] != f) {
#endif
#ifdef SPR_CACHE
            send_shape = shape;
#endif
            send(i, &tms_shapes[shape], f, cols, rows, c);
            s_sent_shape[i] = shape;
            s_sent_frame[i] = f;
        }
        part = 0;
        for (gr = 0; gr < rows; ++gr) {
            for (gc = 0; gc < cols; ++gc, ++part) {
                y = s_y[i] + (gr << 4);
                x = s_x[i];
                x = x + (x >> 1) + 4 + (gc << 4);   /* PX, signed */
                if (y <= -16 || y >= 192 || x <= -16 || x >= 256)
                    continue;
                sat_put(x, y, i * PARTS + part, c);
            }
        }
    }
    sat_end();
}
