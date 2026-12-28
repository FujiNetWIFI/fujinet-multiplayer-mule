/*
 * gsref.c -- the Apple IIgs's pictures as they should be: the game itself
 * (src/*.c) on the host, over a plain, slow gfx.h that draws a colour
 * number a pixel. The look is judged on its pictures, and the program's
 * screen memory is held to them (tools/gsrig).
 *
 *   gsref SCENARIO OUTDIR
 *
 * A scenario is screenshots/scenes's: wait N, snap NAME, test PHASE [ARG
 * [EVENT]], hold DIRS, press, key K. No server: only the test mode.
 * snap writes NAME.gs, the 32K at $E1/2000 (pixels, SCBs, palettes), which
 * gs2png.py makes a picture of, and NAME.bg, a byte a pixel without the
 * sprites.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "mule.h"
#include "bank.h"
#include "gsart.h"

#define TOP 4                           /* the Atari's line 0 is the screen's 4 */

static uint8_t pix[200][320];           /* the background */
static uint8_t ink, bed_town;           /* what C_WHITE text is; in the town */
static const uint16_t *pals = pal_text;
static const uint8_t *lns = lines_text;

/* ---- gfx.h -------------------------------------------------------------- */
static void dot(int xpos, int ypos, uint8_t cnt)
{
    if (xpos >= 0 && xpos < 320 && ypos >= 0 && ypos < 192)
        pix[ypos + TOP][xpos] = cnt;
}

static void clk(int xpos, int ypos, uint8_t cnt)
{
    dot(2 * xpos, ypos, cnt);
    dot(2 * xpos + 1, ypos, cnt);
}

static void screen(const uint16_t *ptr, const uint8_t *look, uint8_t idx)
{
    memset(pix, N_BG, sizeof(pix));
    pals = ptr;
    lns = look;
    ink = idx;
    bed_town = 0;
}

void gfx_init(void) { screen(pal_text, lines_text, N_WHITE); }

void gfx_clear(void)
{
    spr_hide_all();
    spr_flush();
    screen(pal_text, lines_text, N_WHITE);
}

void gfx_map_frame(void)
{
    gfx_clear();
    screen(pal_map, lines_map, N_BLACK);
}

static uint8_t text_n(uint8_t col) { return col == C_WHITE ? ink : n_of[col]; }

static const uint8_t *glyph(char chr)
{
    if (chr >= 'a' && chr <= 'z')
        chr -= 32;
    if (chr < 32 || chr > 95)
        chr = '?';
    return gs_font + (chr - 32) * 8;
}

void gfx_char(uint8_t cell_x, uint8_t cell_y, char chr, uint8_t col)
{
    int xpos, ypos;
    if (cell_x > 39 || cell_y > 23)
        return;
    for (ypos = 0; ypos < 8; ++ypos)
        for (xpos = 0; xpos < 8; ++xpos)
            dot(cell_x * 8 + xpos, cell_y * 8 + ypos, glyph(chr)[ypos] & (0x80 >> xpos) ? text_n(col)
                : bed_town && cell_y == 19 && cell_x >= 24 && cell_x < 30 ? N_CORRAL : N_BG);
}

/* The corral's M.U.L.E.s, for the number of them the game writes there. */
static void corral(const char *text)
{
    int cnt = atoi(text), idx, xpos, ypos;
    for (idx = 0; idx < 14; ++idx)
        for (ypos = 0; ypos < 8; ++ypos)
            for (xpos = 0; xpos < 8; ++xpos)
                clk((idx < 7 ? 104 : 112) + xpos, 96 + (idx % 7) * 8 + ypos,
                    idx < cnt && gs_cmule[ypos] & (0x80 >> xpos) ? N_BLACK : N_CORRAL);
}

void gfx_textn(uint8_t cell_x, uint8_t cell_y, const char *text, uint8_t cnt, uint8_t col)
{
    if (bed_town && cell_y == 13) {
        corral(text);
        return;
    }
    while (cnt-- && *text)
        gfx_char(cell_x++, cell_y, *text++, col);
}

void gfx_text(uint8_t cell_x, uint8_t cell_y, const char *text, uint8_t col) { gfx_textn(cell_x, cell_y, text, 40, col); }

void gfx_clear_text(uint8_t cell_x, uint8_t cell_y, uint8_t wide)
{
    while (wide-- && cell_x < 40)
        gfx_char(cell_x++, cell_y, ' ', C_WHITE);
}

void gfx_bign(uint8_t cell_x, uint8_t cell_y, const char *text, uint8_t cnt, uint8_t col)
{
    int xpos, ypos;
    for (cell_x &= 0xFE; cnt-- && *text && cell_x < 40; cell_x += 2, ++text)
        for (ypos = 0; ypos < 8; ++ypos)
            for (xpos = 0; xpos < 8; ++xpos)
                clk(cell_x * 4 + xpos, cell_y * 8 + ypos, glyph(*text)[ypos] & (0x80 >> xpos) ? text_n(col) : N_BG);
}

void gfx_big(uint8_t cell_x, uint8_t cell_y, const char *text, uint8_t col) { gfx_bign(cell_x, cell_y, text, 20, col); }

void gfx_fill(uint8_t xpos, uint8_t ypos, uint8_t wide, uint8_t high, uint8_t col)
{
    int idx, jdx;
    for (jdx = 0; jdx < high; ++jdx)
        for (idx = 0; idx < wide; ++idx)
            clk(xpos + idx, ypos + jdx, n_of[col]);
}

void gfx_hdots(uint8_t xpos, uint8_t ypos, uint8_t wide, uint8_t col)
{
    int idx;
    for (idx = 0; idx < wide; idx += 2)
        clk(xpos + idx, ypos, n_of[col]);
}

void gfx_pic(uint8_t xpos, uint8_t ypos, uint8_t pic, uint8_t col)
{
    int idx, jdx;
    for (jdx = 0; jdx < 16; ++jdx)
        for (idx = 0; idx < 8; ++idx)
            clk(xpos + idx, ypos + jdx, gs_pics[pic * 8 + (jdx >> 1)] & (0x80 >> idx) ? n_of[col] : N_BG);
}

#define PART(ptr, ypos, xpos) (gs_parts[(ptr) * 64 + (ypos) * 2 + ((xpos) >> 3)] & (0x80 >> ((xpos) & 7)))
void gfx_plot(uint8_t ptr, const PlotLook *look)
{
    int xpos, ypos, idx;
    uint8_t cnt;
    for (ypos = 0; ypos < 32; ++ypos)
        for (xpos = 0; xpos < 16; ++xpos) {
            cnt = N_BG;
            if (look->store) {
                if (PART(10, ypos, xpos))
                    cnt = N_BLACK;
            } else {
                if (look->river && xpos >= 4 && xpos < 12)
                    cnt = PART(11, ypos, xpos) ? N_RIVER : N_BED;
                if (look->owned && (PART(0, ypos, xpos) || (look->icon && PART(look->icon, ypos, xpos))))
                    cnt = text_n(look->col) == ink ? N_WHITE : n_of[look->col];
                if (look->owned)
                    for (idx = 0; idx < look->dots && idx < 8; ++idx)
                        if ((ypos == gs_dots[2 * idx] || ypos == gs_dots[2 * idx] + 1) && xpos == gs_dots[2 * idx + 1])
                            cnt = n_of[look->col];
                if (look->mountains && PART(6 + look->mountains, ypos, xpos))
                    cnt = PART(11 + look->mountains, ypos, xpos) ? N_CREST : N_ROCK;
            }
            clk(PLOT_X(ptr) + xpos, PLOT_Y(ptr) + ypos, cnt);
        }
}

void gfx_town(void)
{
    int xpos, ypos;
    screen(pal_town, lines_town, N_BLACK);
    bed_town = 1;
    for (ypos = 0; ypos < 144; ++ypos)
        for (xpos = 0; xpos < 96; ++xpos)
            clk(32 + xpos, 16 + ypos, gs_town[ypos * 96 + xpos]);
}

/* ---- sprites: kept, and laid over the background when shown -------------- */
static struct { uint8_t shown, shape, frame, col, flags; int16_t xpos, ypos; } want[SPR_SLOTS], sprs[SPR_SLOTS];

void spr_set(uint8_t idx, uint8_t shape, uint8_t frame, int16_t xpos, int16_t ypos, uint8_t col, uint8_t flags)
{
    want[idx].shown = 1;
    want[idx].shape = shape;
    want[idx].frame = frame;
    want[idx].xpos = xpos;
    want[idx].ypos = ypos;
    want[idx].col = col;
    want[idx].flags = flags;
}

void spr_hide(uint8_t idx) { want[idx].shown = 0; }

void spr_hide_all(void)
{
    uint8_t idx;
    for (idx = 0; idx < SPR_SLOTS; ++idx)
        want[idx].shown = 0;
}

void spr_flush(void) { memcpy(sprs, want, sizeof(sprs)); }

static void lay(uint8_t out[200][320])
{
    int idx, xpos, ypos, bit, scr_x, scr_y;
    memcpy(out, pix, sizeof(pix));
    for (idx = 0; idx < SPR_SLOTS; ++idx) {
        const uint16_t *dims = gs_shapedef + sprs[idx].shape * 4;
        if (!sprs[idx].shown)
            continue;
        for (ypos = 0; ypos < dims[3]; ++ypos)
            for (xpos = 0; xpos < dims[2]; ++xpos) {
                bit = sprs[idx].flags & SPR_FLIPX ? dims[2] - 1 - xpos : xpos;
                if (!(gs_shapes[dims[0] + (sprs[idx].frame * dims[3] + ypos) * dims[1] + (bit >> 3)] & (0x80 >> (bit & 7))))
                    continue;
                scr_x = sprs[idx].xpos + xpos;
                scr_y = sprs[idx].ypos + ypos;
                if (scr_x >= 0 && scr_x < 160 && scr_y >= 0 && scr_y < 192)
                    out[scr_y + TOP][2 * scr_x] = out[scr_y + TOP][2 * scr_x + 1] = n_of[sprs[idx].col];
            }
    }
}

/* ---- the scenario ------------------------------------------------------- */
static FILE *scen;
static const char *outdir;
static int waiting;
extern uint8_t test_hook[4];
uint8_t inp_dir, inp_btn, ev_btn, ev_key;
static uint8_t l_btn, l_key, up_btn;

static void snap(const char *name)
{
    static uint8_t out[200][320];
    static uint8_t mem[0x8000];
    char path[512];
    FILE *file;
    int xpos, ypos;
    memset(mem, 0, sizeof(mem));
    lay(out);
    for (ypos = 0; ypos < 200; ++ypos) {
        for (xpos = 0; xpos < 160; ++xpos)
            mem[ypos * 160 + xpos] = out[ypos][2 * xpos] << 4 | out[ypos][2 * xpos + 1];
        mem[0x7D00 + ypos] = lns[ypos];
    }
    for (xpos = 0; xpos < 256; ++xpos) {
        mem[0x7E00 + 2 * xpos] = pals[xpos] & 255;
        mem[0x7E01 + 2 * xpos] = pals[xpos] >> 8;
    }
    snprintf(path, sizeof(path), "%s/%s.gs", outdir, name);
    if (!(file = fopen(path, "wb")) || fwrite(mem, 1, sizeof(mem), file) != sizeof(mem)) {
        perror(path);
        exit(1);
    }
    fclose(file);
    snprintf(path, sizeof(path), "%s/%s.bg", outdir, name);
    if (!(file = fopen(path, "wb")) || fwrite(pix, 1, sizeof(pix), file) != sizeof(pix)) {
        perror(path);
        exit(1);
    }
    fclose(file);
}

static void script(void)
{
    static char line[256];
    char wide[64];
    int addr, byt, chr, cnt;
    if (up_btn && !--up_btn)
        inp_btn = 0;
    while (!waiting) {
        if (!fgets(line, sizeof(line), scen))
            exit(0);
        addr = byt = chr = 0;
        if (sscanf(line, "%63s", wide) < 1 || wide[0] == '#')
            continue;
        if (!strcmp(wide, "wait"))
            sscanf(line, "%*s %d", &waiting);
        else if (!strcmp(wide, "snap")) {
            sscanf(line, "%*s %63s", wide);
            snap(wide);
        } else if (!strcmp(wide, "test")) {
            sscanf(line, "%*s %d %d %d", &addr, &byt, &chr);
            test_hook[0] = 0x5A;
            test_hook[1] = addr + 1;
            test_hook[2] = byt;
            test_hook[3] = chr;
        } else if (!strcmp(wide, "hold")) {
            sscanf(line, "%*s %63s", wide);
            inp_dir = 0;
            if (strcmp(wide, "none"))
                for (cnt = 0; wide[cnt]; ++cnt)
                    inp_dir |= wide[cnt] == 'l' ? DIR_LEFT : wide[cnt] == 'r' ? DIR_RIGHT : wide[cnt] == 'u' ? DIR_UP : DIR_DOWN;
        } else if (!strcmp(wide, "press")) {
            l_btn = inp_btn = 1;
            up_btn = 6;
        } else if (!strcmp(wide, "key")) {
            sscanf(line, "%*s %d", &addr);
            l_key = addr;
        } else {
            fprintf(stderr, "gsref: what is \"%s\"?\n", wide);
            exit(1);
        }
    }
    --waiting;
}

/* ---- plat.h, input.h, sound.h, bank.h, the network's side of mule.h ------- */
uint16_t frame_count;
void frame_wait(void)
{
    ++frame_count;
    script();
}
void frame_tick(void) {}
void frame_lost(uint8_t cnt) { frame_count += cnt; }
uint8_t plat_rand(void) { return rand() >> 7; }
const char *plat_init(void) { gfx_init(); return 0; }
void plat_quit(void) { exit(0); }

uint8_t inp_hook, inp_hook_dir, inp_hook_btn, inp_hook_key;
void input_init(void) {}
void input_poll(void) {}
void input_take(void)
{
    ev_btn = l_btn;
    ev_key = l_key;
    l_btn = l_key = 0;
}

void snd_init(void) {}
void snd_play(uint8_t num) { (void)num; }
void snd_tick(void) {}
void snd_toggle_mute(void) {}

static uint8_t ovl;
const char *bank_init(void) { return 0; }
void bank_overlay(uint8_t cnt) { ovl = cnt; }
uint8_t bank_current(void) { return ovl; }
void bank_get(void *dst, const void *src, uint16_t cnt)
{
    /* (a string's copy is 127 bytes whatever its length: stop at its end) */
    if (cnt == 127)
        strncpy(dst, src, cnt);
    else
        memcpy(dst, src, cnt);
}

uint8_t act, act_sent, net_have, net_fail, poll_wait, test_mode, au_traded;
uint16_t act_arg;
char sc_name[9], sc_endpt[66], sc_table[9];
void act_send(uint8_t addr, uint16_t arg)
{
    act = addr;
    act_arg = arg;
    poll_wait = 0;
}
uint8_t net_busy(void) { return 0; }
void net_begin(void) {}
uint8_t net_step(void) { return 0; }
uint8_t net_sync(void) { return 0; }
uint8_t net_detect(void) { return 0; }
uint8_t net_tables(uint8_t *buf, uint8_t max) { (void)max; buf[0] = 0; return 0; }
void appkey_load(void) {}
void appkey_save_room(void) {}
void appkey_clear_room(void) {}

void game_main(void);
int main(int argc, char **argv)
{
    if (argc != 3 || !(scen = fopen(argv[1], "r"))) {
        fprintf(stderr, "usage: gsref SCENARIO OUTDIR\n");
        return 2;
    }
    outdir = argv[2];
    srand(1);
    game_main();
    return 0;
}
