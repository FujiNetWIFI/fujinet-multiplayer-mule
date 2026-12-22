/*
 * gfx.c -- src/platform-specific/gfx.h on the Challenger 1P: the Atari's
 * picture in the ROM's own characters, written straight to the screen (and
 * to the 630 board's colour memory when its colour is on). The cells, the
 * text and the sprites' flush are src/osic1p/gfxa.s.
 *
 * Both screen layouts are this one file: what differs is the Layout read
 * at the start (tools/osi/mklayout.py), which says for each of four
 * screens how the Atari's coordinates become cells and where each of the
 * game's 24 text rows (of 24 columns) goes:
 *   LM_FULL  the text screens (the 48 x 12 folds them: two rows to a line)
 *   LM_AUCT  the auctions and the goods' status
 *   LM_MAP   the map: a plot is 2 x 3 cells, or 5 x 2
 *   LM_TOWN  the town
 *
 * The 630's colour is a nibble a cell, the cell's background a dim copy of
 * it, so a coloured cell is a tinted one: a player's plots are tinted, text
 * is plain but for the players' own (their names and numbers). With no
 * colour the players are their seat numbers, 1-4: on the map's plots and
 * as the figures.
 *
 * Sprites are the ROM's characters too, put over the screen: each keeps
 * the cells it covers, and the background drawn under one goes into what
 * it keeps (the lowest slot over a cell keeps the real background).
 * spr_flush takes them all off and puts them back on when any moved.
 */
#include <string.h>
#include "mule.h"
#include "osi.h"
#include "layout.h"

#pragma bss-name (push, "LAYOUT")
Layout lay;
#pragma bss-name (pop)

/* gfxa.s */
extern uint8_t cell_x, cell_y, cell_glyph, cell_co, lay_m;
#pragma zpsym ("cell_x")
#pragma zpsym ("cell_y")
#pragma zpsym ("cell_glyph")
#pragma zpsym ("cell_co")
#pragma zpsym ("lay_m")
extern uint8_t gmode, gfx_cols, gfx_rows, spr_moved;
extern uint8_t row_cov[LAY_ROWS], lines_on[LAY_ROWS];
extern uint8_t spr_art_lo[SPR_SLOTS], spr_art_hi[SPR_SLOTS], spr_glyph[SPR_SLOTS];
extern uint8_t spr_c[SPR_SLOTS], spr_r[SPR_SLOTS], spr_co[SPR_SLOTS], spr_shown[SPR_SLOTS];
#pragma zpsym ("row_cov")
#pragma zpsym ("spr_art_lo")
#pragma zpsym ("spr_art_hi")
#pragma zpsym ("spr_glyph")
#pragma zpsym ("spr_c")
#pragma zpsym ("spr_r")
#pragma zpsym ("spr_co")
#pragma zpsym ("spr_shown")
void cell_put(void);
uint8_t cell_get(void);
uint8_t lay_col(int16_t atari_x);
uint8_t lay_row(int16_t atari_y);
uint8_t gfx_lm(void);

#define G_MODE_FULL 0
#define G_MODE_MAP  1
#define G_MODE_TOWN 2

#define SPACE   0x20
#define CLEAR   0x20            /* a sprite's see-through cell */
#define G_MULE  0x00
#define G_MAN0  0xF0
#define G_MAN1  0xF1
#define G_MTN   0x1D
#define G_RIVER 0xB8
#define G_CHECK 0xBB
#define G_HOUSE 0x0E
#define G_FIRE0 0xE6
#define G_FIRE1 0xBC
#define G_FLAG  0x1E
#define G_LINE0 0x87            /* a line on a cell's top row ($80: its bottom) */
#define OFF     0xFF            /* lay_col / lay_row: off the left / top */

uint16_t osi_drawn;


static uint8_t row_addr_hi(uint8_t row)
{
    return lay.row_hi[row];
}

/* ---- text (gfxa.s: gfx_textn, gfx_clear_text) ----------------------------- */
void gfx_text(uint8_t text_x, uint8_t text_y, const char *text, uint8_t col)
{
    gfx_textn(text_x, text_y, text, TCOLS, col);
}

void gfx_big(uint8_t text_x, uint8_t text_y, const char *text, uint8_t col)
{
    gfx_textn(text_x, text_y, text, TCOLS, col);
}

void gfx_bign(uint8_t text_x, uint8_t text_y, const char *text, uint8_t count, uint8_t col)
{
    gfx_textn(text_x, text_y, text, count, col);
}

void gfx_char(uint8_t text_x, uint8_t text_y, char glyph, uint8_t col)
{
    static char one[2];
    one[0] = glyph;
    gfx_textn(text_x, text_y, one, 1, col);
}

/* ---- screens ---------------------------------------------------------------- */
void gfx_wipe(uint8_t mode)              /* (gfxa.s: gfx_town too) */
{
    uint8_t *row_ptr;
    for (cell_y = 0; cell_y < gfx_rows; ++cell_y) {
        row_ptr = (uint8_t *)(lay.row_lo[cell_y] | (uint16_t)row_addr_hi(cell_y) << 8);
        memset(row_ptr, SPACE, gfx_cols);
        if (osi_color)
            memset(row_ptr + 0x400, CO_PLAIN, gfx_cols);
    }
    memset(spr_shown, 0, SPR_SLOTS);
    memset(spr_art_hi, 0, SPR_SLOTS);
    memset(row_cov, 0, LAY_ROWS);
    memset(lines_on, 0, LAY_ROWS);
    spr_moved = 0;
    gmode = mode;
}

#pragma code-name (push, "OVERLAY1")
void gfx_init(void)                     /* (only at the start: the boot's overlay) */
{
    gfx_cols = lay.cols;
    gfx_rows = lay.rows;
    gfx_wipe(G_MODE_FULL);
}
#pragma code-name (pop)

void gfx_clear(void)
{
    gfx_wipe(G_MODE_FULL);
}

void gfx_map_frame(void)
{
    gfx_wipe(G_MODE_MAP);
}

/* ---- the map ------------------------------------------------------------------- */
extern uint8_t plot_o;
extern const PlotLook *plot_look;
void plot_draw(uint8_t plot);

void gfx_plot(uint8_t plot, const PlotLook *look)
{
    plot_o = OWNER(plot);
    plot_look = look;
    plot_draw(plot);
}

/* ---- fills, lines, small pictures: gfxa.s (gfx_fill, gfx_hdots, gfx_pic) */

/* ---- sprites (gfxa.s: spr_set, spr_hide, spr_flush) ---------------------------- */
static uint8_t slot_seat[SPR_SLOTS];

/* A player's character: their man in their colour, or (no colour) their
 * seat's number; white is the winner's pulse, the seat it was. */
uint8_t gfx_seat_glyph(uint8_t slot, uint8_t col, uint8_t frame)
{
    uint8_t seat;
    for (seat = 0; seat < 4 && PLCOL(seat) != col; ++seat)
        ;
    if (seat < 4)
        slot_seat[slot] = seat;
    else
        seat = slot_seat[slot] & 3;
    if (osi_color)
        return (frame & 1) ? G_MAN1 : G_MAN0;
    return '1' + seat;
}

void spr_hide_all(void)
{
    uint8_t slot;
    for (slot = 0; slot < SPR_SLOTS; ++slot)
        spr_hide(slot);
}
