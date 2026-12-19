/*
 * vram_zx.h -- gfx.c's screen on the ZX Spectrum's ULA: a cell's 8 pattern
 * bytes in the bitmap at 4000h (its rows 256 bytes apart, the thirds and
 * cell rows interleaved), and ONE attribute for the cell at 5800h: two
 * colours for all 8 rows, not for each as on the TMS9918A.
 *
 * Included by gfx.c only, as src/tms9918/vram_tms.h is on the TMS9918A:
 * the same functions, on gfx.c's cell (cp/cc), bgc and text buffer.
 *
 * Colours are ZX codes: the colour (0 black .. 7 white) + 8 if BRIGHT, black
 * always 0. A cell's ink and paper share BRIGHT: the paper says which,
 * unless it is black (then the ink). Two codes of one colour (white 15 and
 * the plains' grey 7) can't both show in a cell: a colour drawn over a paper
 * of its own colour is shown in black (on a light paper) or white (zfix).
 *
 * Painting (paint(): VRAM_PAINT) keeps cc[] the same in all 8 rows: a colour
 * the cell hasn't got takes the place of the one with fewer pixels left in
 * the whole cell. A cell made whole elsewhere (a plot: plotcell.asm, with a
 * pair of colours for each row) is brought down to one pair by cell_put
 * (collapse).
 *
 * Sprites are drawn into the bitmap (spr.asm), what was under them saved,
 * and their colour as the ink of the cells they cover (the old attributes
 * saved too): a VDP sprite of the TMS9918A's (16 x 16, one colour) is a part
 * here. A flush redraws only the slots that changed (all of them when one
 * of those meets another). Drawing on the background never takes them off:
 * a cell under one is read and written through them (zxcell.asm), so
 * nothing flickers that hasn't moved.
 */
#include <string.h>
#include <arch/z80.h>
#include "zx.h"

#define ZX_SCR   ((uint8_t *)0x4000)
#define ZX_ATT   ((uint8_t *)0x5800)

extern uint8_t popc[256];       /* (gfx.c's: the pixels set in a byte) */
#define zx_nbits(byte) popc[(uint8_t)(byte)]

/* ---- the sprite parts (spr.asm, zxcell.asm read the fields up to xs: keep
 * their order and sizes in step with ZP_SIZE there) ------------------------ */
typedef struct {
    uint8_t *scr;               /* +0 the bitmap at the first line, first byte shown */
    uint8_t lines;                  /* +2 lines */
    uint8_t skip;               /* +3 the line's bytes left of the screen (0-2) */
    uint8_t cnt;                /* +4 ... on it (1-3) */
    uint8_t shift;                 /* +5 x & 7 */
    const uint8_t *pat;         /* +6 the pattern's left column at the first line */
    uint8_t *aat;               /* +8 the attribute of its top left cell */
    uint8_t acw, ach;           /* +10 the cells it colours: across, down */
    uint8_t col;                /* +12 its colour */
    uint8_t save[48];           /* +13 what was under it: 3 bytes a line */
    uint8_t asave[9];           /* +61 the cells' attributes before */
    uint8_t y0l;                /* +70 its first line on the screen */
    uint8_t cx0, cy0, cx1, cy1; /* +71 the cells it colours */
    uint8_t xbyte;                 /* +75 the column of its first byte on the screen */
    uint8_t num;                /* +76 the VDP sprite: its slot is num >> 2 */
    int16_t xpos, ypos;               /* +77 */
} ZPart;                        /* (81 bytes) */
void zs_blit(ZPart *part) __z88dk_fastcall;       /* spr.asm: saved, then drawn and coloured */
void zs_unblit(ZPart *part) __z88dk_fastcall;     /* spr.asm: put back */
void zs_get(void);              /* zxcell.asm: cell (zx_cx, zx_cy)'s background into zx_p, zx_a */
void zs_put(void);              /* ... zx_p, zx_a as its background, the parts over it */
uint8_t zs_line(void);          /* ... its line zx_r: pixels zx_m become colour zx_c (0: can't) */
void zs_cover(void);            /* ... zs_cov from zs_parts */
extern uint8_t zx_cx, zx_cy, zx_p[8], zx_a, zx_r, zx_m, zx_c;

#define ZS_MAX 16               /* parts on the screen at once, at most */
ZPart zs_parts[ZS_MAX];               /* on the screen, in the order drawn */
uint8_t zs_n;
uint8_t zs_cov[24][4];          /* a bit for each cell a part colours */
static const uint8_t zbit[8] = { 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01 };
#define ZS_UNDER(col, row) (zs_cov[row][(col) >> 3] & zbit[(col) & 7])

/* ---- colours -------------------------------------------------------------- */
/* The bitmap's address of cell (col, row)'s first row. */
static uint8_t *scr_of(uint8_t col, uint8_t row)
{
    return (uint8_t *)(0x4000 | ((uint16_t)(row & 0x18) << 8) | (uint8_t)((row & 7) << 5) | col);
}

/* A colour over a paper of its own colour (another code of it): black on a
 * light paper, white on a dark one. */
static uint8_t zfix(uint8_t colour, uint8_t paper)
{
    if (colour != paper && (colour & 7) == (paper & 7))
        return (paper & 7) >= 4 ? 0 : 15;
    return colour;
}

/* The attribute for ink, paper (codes). */
static uint8_t zattr(uint8_t ink, uint8_t paper)
{
    uint8_t bright = (paper & 7) ? (paper & 8) : (ink & 8);
    return (uint8_t)((ink & 7) | ((paper & 7) << 3) | (bright ? 0x40 : 0));
}

/* An attribute's ink << 4 | paper, as codes (black 0). */
static uint8_t zpair(uint8_t attr)
{
    uint8_t bright = (attr & 0x40) >> 3, ink = attr & 7, paper = (attr >> 3) & 7;
    if (ink)
        ink |= bright;
    if (paper)
        paper |= bright;
    return (uint8_t)(ink << 4) | paper;
}

/* ---- cells ----------------------------------------------------------------- */
static uint8_t *zat;            /* the cell's attribute (cell_at) */
static uint8_t zunder;          /* a sprite part colours it */

static void cell_at(uint8_t col, uint8_t row)
{
    ca = (uint16_t)scr_of(col, row);
    zx_cx = col;
    zx_cy = row;
    zat = ZX_ATT + ((uint16_t)row << 5) + col;
    zunder = ZS_UNDER(col, row);
}

static void cell_load(void)
{
    uint8_t *scr = (uint8_t *)ca, line;
    if (zunder) {
        zs_get();
        memcpy(cp, zx_p, 8);
        memset(cc, zpair(zx_a), 8);
        return;
    }
    for (line = 0; line < 8; ++line, scr += 256)
        cp[line] = *scr;
    memset(cc, zpair(*zat), 8);
}

/* cp, and the cell's attribute attr: onto the screen, or under the parts */
static void zx_store(uint8_t attr)
{
    uint8_t *scr = (uint8_t *)ca, line;
    if (zunder) {
        memcpy(zx_p, cp, 8);
        zx_a = attr;
        zs_put();
        return;
    }
    for (line = 0; line < 8; ++line, scr += 256)
        *scr = cp[line];
    *zat = attr;
}

static void cell_store(void)
{
    zx_store(zattr(cc[0] >> 4, cc[0] & 15));
}

/* One row of the cell: the whole cell, as paint() needs it. */
#define row_load(line)  cell_load()
#define row_store(line) cell_store()

/* Line line of the cell: the pixels in mask become colour (gfx.c's paint, for
 * one pair of colours in the cell). */
#define VRAM_PAINT 1
static void paint(uint8_t line, uint8_t mask, uint8_t colour)
{
    uint8_t ink = cc[0] >> 4, paper = cc[0] & 15, idx, inkpix, rest;
    if (!mask)
        return;
    if (ink == paper)
        memset(cp, 0, 8);       /* one colour: it is all background */
    if (colour == paper) {
        cp[line] &= ~mask;
        return;
    }
    colour = zfix(colour, paper);
    if (colour == paper) {               /* (another code of the paper's colour) */
        cp[line] &= ~mask;
        return;
    }
    if (ink == paper) {               /* a second colour: the painted pixels */
        cp[line] = mask;
        memset(cc, (uint8_t)(colour << 4) | paper, 8);
        return;
    }
    if ((colour & 7) == (ink & 7)) {   /* the ink's colour */
        cp[line] |= mask;
        return;
    }
    /* a third: it takes the place of the one with fewer pixels left */
    inkpix = 0;
    for (idx = 0; idx < 8; ++idx)
        inkpix += zx_nbits(idx == line ? cp[idx] & ~mask : cp[idx]);
    rest = 64 - zx_nbits(mask);
    if (inkpix <= rest - inkpix) {
        ink = colour;           /* the ink becomes colour */
        cp[line] |= mask;
    } else {
        paper = colour;         /* the paper becomes colour */
        cp[line] &= ~mask;
    }
    memset(cc, (uint8_t)(ink << 4) | paper, 8);
}

/* Lines from..upto - 1 of the cell: the pixels in mask become colour (op()'s
 * fills: paint() line by line, but the colours settle on the first line,
 * after which each is the paper's or the ink's). */
#define VRAM_PAINT_ROWS 1
static void paint_rows(uint8_t from, uint8_t upto, uint8_t mask, uint8_t colour)
{
    uint8_t line = from, ink, paper;
    paint(line, mask, colour);
    ink = cc[0] >> 4;
    paper = cc[0] & 15;
    colour = zfix(colour, paper);
    if (colour == paper) {
        while (++line < upto)
            cp[line] &= ~mask;
    } else if (ink != paper && (colour & 7) == (ink & 7)) {
        while (++line < upto)
            cp[line] |= mask;
    } else {
        while (++line < upto)
            paint(line, mask, colour);
    }
}

/* A whole cell from cells: 8 pattern bytes, then 8 colour bytes (a pair a row),
 * brought down to one pair (zxdraw.asm's zx_collapse): the commonest code
 * is the paper, the commonest of another colour the ink (or, with none,
 * another code of the paper's colour: the store's white on the plains'
 * grey, shown black). A pixel goes by its code, then by its colour, else
 * keeps its side. */
void zx_collapse(const uint8_t *cells) __z88dk_fastcall;
static uint8_t pm_rec, pm_buf[12 * 9], *pm_at;     /* (a plot being kept: plot_memo_*) */
static void cell_put(const uint8_t *cells)
{
    zx_collapse(cells);
    memcpy(cp, zx_p, 8);
    zx_store(zx_a);
    if (pm_rec && pm_at < pm_buf + sizeof(pm_buf)) {
        memcpy(pm_at, zx_p, 8);
        pm_at[8] = zx_a;
        pm_at += 9;
    }
}

/* A plot drawn before is drawn again from what it was (PLOT_MEMO): its
 * look (7 bytes) and the background's colour say which; its 12 cells (8
 * pattern bytes and an attribute each) are kept in a page of the card's
 * RAM (PM_PAGE, through slot 1: gfx_plot calls these outside its art), 32
 * looks at most, the oldest going first. A map has a few dozen kinds of
 * plot: drawing it again (each development turn) is a copy. */
#define PLOT_MEMO 1
#define PM_PAGE 0xDF
#define PM_N    32
#define PM_SIZE 128             /* look 7, bgc 1, then 12 x 9 from 16 */
#define PM_AT(slot) ((uint8_t *)0x1000 + (uint16_t)(slot) * PM_SIZE)
static uint8_t pm_used[PM_N / 8], pm_next;
uint16_t pm_hits;               /* (for the harness) */

static uint8_t plot_memo_show(uint8_t plot, const uint8_t *look, uint8_t bgc)
{
    uint8_t slot, idx, col, row, cx0 = 2 + 3 * (plot % 9), cy0 = 2 + 4 * (plot / 9);
    const uint8_t *ent;
    z80_outp(ZX_PORT_PAGE_A, PM_PAGE);
    for (slot = 0; slot < PM_N; ++slot) {
        ent = PM_AT(slot);
        if ((pm_used[slot >> 3] & zbit[slot & 7]) && ent[7] == bgc && !memcmp(ent, look, 7))
            break;
    }
    if (slot == PM_N) {
        pm_rec = 1;             /* (cell_put keeps what this plot will be) */
        pm_at = pm_buf;
        return 0;
    }
    ++pm_hits;
    ent += 16;
    for (row = 0, idx = 0; row < 4; ++row)
        for (col = 0; col < 3; ++col, ++idx, ent += 9) {
            cell_at(cx0 + col, cy0 + row);
            memcpy(cp, ent, 8);
            zx_store(ent[8]);
        }
    return 1;
}

static void plot_memo_keep(uint8_t plot, const uint8_t *look, uint8_t bgc)
{
    uint8_t *ent, slot = pm_next;
    (void)plot;
    if (!pm_rec)
        return;
    pm_rec = 0;
    if (pm_at != pm_buf + sizeof(pm_buf))
        return;                 /* (not all 12 came: not kept) */
    pm_next = (pm_next + 1) & (PM_N - 1);
    z80_outp(ZX_PORT_PAGE_A, PM_PAGE);
    ent = PM_AT(slot);
    memcpy(ent, look, 7);
    ent[7] = bgc;
    memcpy(ent + 16, pm_buf, sizeof(pm_buf));
    pm_used[slot >> 3] |= zbit[slot & 7];
}

/* op_line's cells cx0..cx1 of cell row row, their line line: the pixels in
 * pic[col] (masked by lmask in the first, rmask in the last) become colour. In
 * the cell's paper or ink (the auction's dots, on and off) that is one byte
 * of the bitmap (under a sprite, through it: zs_line); in another colour
 * the cell is painted. */
#define VRAM_LINE 1
uint8_t zx_line_run(uint8_t col) __z88dk_fastcall;  /* zxdraw.asm: the cells it can, to one to paint */
extern uint8_t zl_first, zl_cx1, zl_cy, zl_r, zl_lm, zl_rm, zl_c, zl_m;
extern const uint8_t *zl_pic;
static void line_cells(uint8_t cx0, uint8_t cx1, uint8_t row, uint8_t line,
                       const uint8_t *pic, uint8_t lmask, uint8_t rmask, uint8_t colour)
{
    uint8_t col;
    zl_first = cx0;
    zl_cx1 = cx1;
    zl_cy = row;
    zl_r = line;
    zl_pic = pic;
    zl_lm = lmask;
    zl_rm = rmask;
    zl_c = colour;
    for (col = cx0; (col = zx_line_run(col)) != 255; ++col) {
        cell_at(col, row);
        cell_load();
        paint(line, zl_m, colour);
        cell_store();
        if (col == cx1)
            break;
    }
}

/* ---- set-up ------------------------------------------------------------- */
static void vram_clear(void)
{
    zs_n = 0;                   /* (gfx_clear took the sprites off first) */
    memset(zs_cov, 0, sizeof(zs_cov));
    memset(ZX_SCR, 0, 6144);
    memset(ZX_ATT, zattr(zfix(T_WHITE, bgc), bgc), 768);
}

static void vram_init(void)
{
    z80_outp(0xFE, 0);          /* the border black */
    vram_clear();
}

/* ---- text --------------------------------------------------------------- */
/* cnt cells from (col, row): tbuf's characters (or blanks, when !chars) in
 * colour on the background. */
void zx_text_run(void);         /* zxdraw.asm: zt_k cells from (zt_x, zt_y) */
extern uint8_t zt_x, zt_y, zt_k, zt_a;
extern const char *zt_s;
static void text_cells(uint8_t col, uint8_t row, uint8_t cnt, uint8_t colour, uint8_t chars)
{
    zt_x = col;
    zt_y = row;
    zt_k = cnt;
    zt_a = zattr(zfix(colour, bgc), bgc);
    zt_s = chars ? tbuf : 0;
    ART_BEGIN();
    zx_text_run();
    ART_END();
}

/* ---- the town ----------------------------------------------------------- */
/* Cell row row of the town: TOWN_CW cells' pattern bytes (8 each), then
 * their attributes (gen/zxspectrum/gfx.c: one a cell). */
static void town_row(uint8_t row, const uint8_t *pat, const uint8_t *col)
{
    uint8_t cell;
    for (cell = 0; cell < TOWN_CW; ++cell, pat += 8) {
        cell_at(TOWN_CX + cell, TOWN_CY + row);
        memcpy(cp, pat, 8);
        zx_store(col[cell]);
    }
}

/* ---- sprites ------------------------------------------------------------ */
/* sprman.asm: the patterns kept (zpat) with their extents, this flush's
 * parts (sat_put), and what changed drawn again (sat_end: the slots that
 * moved, changed or went; all of them when one of those meets another). */
#define SPR_COL_IN_PAT 0
void spr_pattern(uint8_t num, const uint8_t *pat, uint8_t col);
void sat_put(int16_t xpos, int16_t ypos, uint8_t num, uint8_t colour);
void sat_end(void);
extern uint8_t zq_n;
#define sat_begin() (zq_n = 0)

/* ---- sprite patterns, kept (gfx.c's SPR_CACHE): send() works a frame's 32
 * bytes out a line at a time; walking, a figure changes frame every few
 * steps. 64 of them, by a hash of shape, frame and part, in a page of the
 * card's RAM (ZC_PAGE): send() has the art in slots 1 and 2, so the page
 * goes in slot 1 for a moment, and the art's first page back after. */
#define SPR_CACHE 1
#define ZC_PAGE 0xDE
#define ZC_TAG ((uint8_t *)0x1000)     /* 64 x 3: shape, frame, part (plat_init: none) */
#define ZC_PAT ((uint8_t *)0x1100)     /* 64 x 32 bytes */
static uint8_t *zc_tag(uint8_t shape, uint8_t frame, uint8_t part, uint8_t *slot)
{
    *slot = (uint8_t)((frame << 2) + part + shape * 13) & 63;
    return ZC_TAG + *slot * 3;
}

static uint8_t spr_cache_get(uint8_t shape, uint8_t frame, uint8_t part, uint8_t *pat)
{
    uint8_t slot, found = 0, *tag;
    z80_outp(ZX_PORT_PAGE_A, ZC_PAGE);
    tag = zc_tag(shape, frame, part, &slot);
    if (tag[0] == shape && tag[1] == frame && tag[2] == part) {
        memcpy(pat, ZC_PAT + ((uint16_t)slot << 5), 32);
        found = 1;
    }
    z80_outp(ZX_PORT_PAGE_A, ZX_BLOB_PAGE(ZB_ART));
    return found;
}

static void spr_cache_put(uint8_t shape, uint8_t frame, uint8_t part, const uint8_t *pat)
{
    uint8_t slot, *tag;
    z80_outp(ZX_PORT_PAGE_A, ZC_PAGE);
    tag = zc_tag(shape, frame, part, &slot);
    tag[0] = shape;
    tag[1] = frame;
    tag[2] = part;
    memcpy(ZC_PAT + ((uint16_t)slot << 5), pat, 32);
    z80_outp(ZX_PORT_PAGE_A, ZX_BLOB_PAGE(ZB_ART));
}
