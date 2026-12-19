/* zxsim -- M.U.L.E.'s ZX Spectrum client on the FujiNet Go Spectrum
 * desktop's core (FUSE, the card's own firmware, the in-process FujiNet: the
 * user's play path, paced in real time), driven by a scenario in the
 * language of tools/smssim (and tools/a2sim). FujiBarrage's tools/zxgo/zxprobe.
 *
 * usage: zxsim OUTDIR MAP TAP LIBFUJINET SCENARIO
 *   OUTDIR gets config/ and data/ (the session's, fresh), zxsim.txt (the
 *   log) and what the scenario writes.
 *
 * Commands, one a line ('#' or ';' a comment); times in frames are the
 * game's clock (frame_count, 60ths of a second):
 *   model NAME            16k 48k plus 128k plus2 plus2a plus3 (power cycles)
 *   boot                  CONFIG: the tape (imported to the SD) in slot 1, booted;
 *                         back when the game's frame interrupt counts
 *   open                  BREAK out of CONFIG into BASIC, then the tape opened
 *                         by the desktop (FUSE's loader): quicker, for test mode
 *   test PHASE [ARG [PEVENT]]  offline test mode (src/test.c), at the title: the phase
 *                         (0 the lobby .. 8 game over), colony event / auction stage /
 *                         seat, player event
 *   wait N                let N frames pass
 *   snap NAME             OUTDIR/NAME.png (the screen with its border)
 *   hold DIRS             the test hook's directions: any of u d l r (or none)
 *   press                 tap the button (the test hook)
 *   key CHAR|NUM          a key through the test hook (RETURN 13, ESC 27)
 *   zxkey NAME[+NAME] [S] hold Spectrum keys (SPACE, ENTER, CAPS, SYM, A...) or the
 *                         Kempston joystick (JUP JDOWN JLEFT JRIGHT JFIRE)
 *   waittext "TEXT" SECS  the screen has TEXT (ROM, CONFIG or the game's Namco font)
 *   text                  the screen as text, into the log
 *   peek SYMBOL [N]       N bytes at a symbol (the map's)
 *   until SYMBOL OP VALUE [SECS]  wait until a byte of the game's compares so
 *                         (== != < > <= >=), else FAIL (10 s)
 *   poke SYMBOL VALUE
 *   dump FROM TO FILE     memory (hex addresses) into OUTDIR/FILE
 *   sleep SECS            real time
 *   record NAME, stoprec  the sound into OUTDIR/NAME.wav (48 kHz stereo)
 *   profile SECS          T-states by function, for SECS (the trace ring)
 *   rate SECS             loop passes and sprite redraws a frame, for SECS
 *   appkeys NAME TABLE    the lobby's appkeys (creator 1, app 1: key 0 the
 *                         name, 17 the table's URL) on the SD: given before boot,
 *                         written once CONFIG has the tape in slot 1
 *   pass                  stop here, passed
 * At the end: frames the game's interrupt missed (FUSE's frames against its
 * zx_frames: the guard), and the stack's low-water mark.
 */
#include <errno.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <zlib.h>

#include "zxdebug.h"
#include "zxsession.h"

/* the host's lock (core/zx/host.c): the machine runs a frame holding it */
void zx_host_lock(void);
void zx_host_unlock(void);

static zxsession *sess;
static zxdebug *dbg;
static const char *outdir, *tap_path;
static FILE *logf_;
static double t_start;

/* ---- the map ------------------------------------------------------------------- */

typedef struct { char name[48]; int addr; int ovl; int code; char module[24]; } sym;
static sym syms[8192];
static int nsyms;

static void load_map(const char *path)
{
    FILE *mapf = fopen(path, "r");
    char line[512];
    if (!mapf) {
        fprintf(stderr, "zxsim: %s: %s\n", path, strerror(errno));
        exit(2);
    }
    while (fgets(line, sizeof line, mapf) && nsyms < 8192) {
        char name[64], kind[16] = "", scope[16] = "", mod[64] = "", sec[64] = "";
        unsigned addr;
        if (sscanf(line, "%63s = $%x ;", name, &addr) == 2 && strlen(name) < 48) {
            const char *semi = strchr(line, ';');
            /* "; addr, public, , module, SECTION, file:line" */
            if (semi)
                sscanf(semi + 1, " %15[^,], %15[^,], , %63[^,], %63[^,],", kind, scope, mod, sec);
            strcpy(syms[nsyms].name, name);
            snprintf(syms[nsyms].module, sizeof syms[nsyms].module, "%s", mod);
            syms[nsyms].addr = (int)addr;
            syms[nsyms].ovl = !strncmp(sec, "OV", 2) ? sec[2] - '0' : 0;
            syms[nsyms].code = !strcmp(kind, "addr") && (!strncmp(sec, "code", 4) || syms[nsyms].ovl) &&
                               strncmp(name, "l_", 2) && strncmp(name, "i_", 2);
            nsyms++;
        }
    }
    fclose(mapf);
}

static int S_opt(const char *name)
{
    for (int idx = 0; idx < nsyms; idx++)
        if (!strcmp(syms[idx].name, name))
            return syms[idx].addr;
    return -1;
}

/* NAME or NAME+N (a byte past a symbol) */
static int S_off(const char *text)
{
    char name[64];
    const char *plus = strchr(text, '+');
    int addr;
    if (!plus)
        return S_opt(text);
    snprintf(name, sizeof name, "%.*s", (int)(plus - text), text);
    addr = S_opt(name);
    return addr < 0 ? addr : addr + atoi(plus + 1);
}

static int sym_need(const char *name)
{
    int addr = S_opt(name);
    if (addr < 0) {
        fprintf(stderr, "zxsim: no %s in the map\n", name);
        exit(2);
    }
    return addr;
}

/* ---- little things -------------------------------------------------------------- */

static double now_s(void)
{
    struct timespec tspec;
    clock_gettime(CLOCK_MONOTONIC, &tspec);
    return tspec.tv_sec + tspec.tv_nsec / 1e9;
}

static void sleep_ms(int msecs)
{
    struct timespec tspec = {msecs / 1000, (long)(msecs % 1000) * 1000000L};
    nanosleep(&tspec, NULL);
}

static void logp(const char *fmt, ...)
{
    va_list args;
    fprintf(logf_, "%8.2f ", now_s() - t_start);
    va_start(args, fmt);
    vfprintf(logf_, fmt, args);
    va_end(args);
    fputc('\n', logf_);
    fflush(logf_);
}

static uint8_t peek(int addr)
{
    uint8_t val = 0;
    zxdebug_read(dbg, ZX_SPACE_CPU, (uint32_t)addr, &val, 1);
    return val;
}

static uint16_t peekw(int addr)
{
    uint8_t val[2] = {0, 0};
    zxdebug_read(dbg, ZX_SPACE_CPU, (uint32_t)addr, val, 2);
    return (uint16_t)(val[0] | val[1] << 8);
}

static void poke(int addr, uint8_t val)
{
    zxdebug_write(dbg, ZX_SPACE_CPU, (uint32_t)addr, val);
}

/* ---- the screen as text: the ROM's and CONFIG's fonts (the session's), or the
 * game's (tools/tms/namco.bin: 96 glyphs from 20h) -------------------------------- */

static uint8_t namco[96][8];
static int have_namco;

static void load_namco(const char *path)
{
    FILE *fontf = fopen(path, "rb");
    if (fontf) {
        have_namco = fread(namco, 1, sizeof namco, fontf) == sizeof namco;
        fclose(fontf);
    }
}

static void game_text(char *out, int outsz)
{
    uint8_t bitmap[6144];
    int used = 0;
    zxdebug_read(dbg, ZX_SPACE_CPU, 0x4000, bitmap, sizeof bitmap);
    for (int cell_row = 0; cell_row < 24; cell_row++) {
        char text_row[33];
        int last = -1;
        for (int col = 0; col < 32; col++) {
            uint8_t cell[8];
            char chr = '.';
            int blank = 1;
            for (int line = 0; line < 8; line++) {
                cell[line] = bitmap[((cell_row & 0x18) << 8) | (line << 8) | ((cell_row & 7) << 5) | col];
                if (cell[line])
                    blank = 0;
            }
            if (blank)
                chr = ' ';
            else
                for (int glyph = 0; glyph < 96 && have_namco; glyph++) {
                    int plain = 1;
                    for (int line = 0; line < 8; line++)
                        plain &= cell[line] == namco[glyph][line];
                    if (plain) {
                        chr = (char)(0x20 + glyph);
                        break;
                    }
                }
            text_row[col] = chr;
            if (chr != ' ')
                last = col;
        }
        text_row[last + 1] = 0;
        used += snprintf(out + used, outsz > used ? outsz - used : 0, "%s\n", text_row);
    }
}

static int screen_has(const char *text)
{
    static char buf[8192];
    zxsession_screen_text(sess, buf, sizeof buf, 0);
    if (strstr(buf, text))
        return 1;
    game_text(buf, sizeof buf);
    return strstr(buf, text) != NULL;
}

static void print_screen(void)
{
    char buf[8192];
    zxsession_screen_text(sess, buf, sizeof buf, 0);
    logp("---- screen (ROM, CONFIG) ----\n%s----", buf);
    game_text(buf, sizeof buf);
    logp("---- screen (the game's) ----\n%s----", buf);
}

static int wait_text(const char *text, double secs)
{
    double end = now_s() + secs;
    while (now_s() < end) {
        if (screen_has(text))
            return 1;
        sleep_ms(100);
    }
    return screen_has(text);
}

/* ---- keys ------------------------------------------------------------------------- */

static int key_target(const char *name)
{
    if (!strcmp(name, "CAPS"))
        return ZX_TARGET_CAPS_SHIFT;
    if (!strcmp(name, "SYM"))
        return ZX_TARGET_SYMBOL_SHIFT;
    /* the joystick in port 1 (the card's Kempston): JUP JDOWN JLEFT JRIGHT JFIRE */
    if (!strcmp(name, "JUP"))
        return ZX_TARGET_JOY(0, ZX_JOY_UP);
    if (!strcmp(name, "JDOWN"))
        return ZX_TARGET_JOY(0, ZX_JOY_DOWN);
    if (!strcmp(name, "JLEFT"))
        return ZX_TARGET_JOY(0, ZX_JOY_LEFT);
    if (!strcmp(name, "JRIGHT"))
        return ZX_TARGET_JOY(0, ZX_JOY_RIGHT);
    if (!strcmp(name, "JFIRE"))
        return ZX_TARGET_JOY(0, ZX_JOY_FIRE);
    for (int row = 0; row < ZX_KEY_ROWS; row++)
        for (int col = 0; col < ZX_KEY_COLS; col++) {
            const char *kname = zx_key_name(row, col);
            if (kname && !strcmp(kname, name))
                return ZX_TARGET_KEY(row, col);
        }
    return -1;
}

static int zxkey(const char *names, double secs)
{
    char buf[64];
    int targ[3], ntarg = 0;
    snprintf(buf, sizeof buf, "%s", names);
    for (char *kname = buf; kname && ntarg < 3;) {
        char *plus = strchr(kname, '+');
        if (plus)
            *plus = 0;
        targ[ntarg] = key_target(kname);
        if (targ[ntarg] < 0) {
            logp("no key %s", kname);
            return 0;
        }
        ntarg++;
        kname = plus ? plus + 1 : NULL;
    }
    for (int idx = 0; idx < ntarg; idx++)
        zxsession_press(sess, targ[idx], 1);
    sleep_ms((int)(secs * 1000));
    for (int idx = ntarg - 1; idx >= 0; idx--)
        zxsession_press(sess, targ[idx], 0);
    sleep_ms(100);
    return 1;
}

/* ---- pictures: PNG (zlib) ------------------------------------------------------------ */

static void png_chunk(FILE *png, const char *type, const uint8_t *data, uint32_t len)
{
    uint8_t word[4] = {(uint8_t)(len >> 24), (uint8_t)(len >> 16), (uint8_t)(len >> 8), (uint8_t)len};
    uLong crc = crc32(0, (const Bytef *)type, 4);
    fwrite(word, 1, 4, png);
    fwrite(type, 1, 4, png);
    if (len) {
        fwrite(data, 1, len, png);
        crc = crc32(crc, data, len);
    }
    word[0] = (uint8_t)(crc >> 24);
    word[1] = (uint8_t)(crc >> 16);
    word[2] = (uint8_t)(crc >> 8);
    word[3] = (uint8_t)crc;
    fwrite(word, 1, 4, png);
}

static void snap(const char *name)
{
    static uint32_t pixels[ZXSESSION_FB_MAX_WIDTH * ZXSESSION_FB_MAX_HEIGHT];
    static uint8_t raw[(ZXSESSION_FB_MAX_WIDTH * 3 + 1) * ZXSESSION_FB_MAX_HEIGHT];
    static uint8_t packed[sizeof raw + 1024];
    uint64_t serial = 0;
    int wid, hgt;
    char path[1024];
    zxsession_copy_frame(sess, pixels, &serial);
    zxsession_frame_size(sess, &wid, &hgt);
    uint8_t *dst = raw;
    for (int row = 0; row < hgt; row++) {
        *dst++ = 0;
        for (int col = 0; col < wid; col++) {
            uint32_t rgb = pixels[row * wid + col];
            *dst++ = (uint8_t)(rgb >> 16);
            *dst++ = (uint8_t)(rgb >> 8);
            *dst++ = (uint8_t)rgb;
        }
    }
    uLongf packed_len = sizeof packed;
    compress2(packed, &packed_len, raw, (uLong)(dst - raw), 9);
    snprintf(path, sizeof path, "%s/%s.png", outdir, name);
    FILE *png = fopen(path, "wb");
    if (!png)
        return;
    static const uint8_t sig[8] = {0x89, 'P', 'N', 'G', 13, 10, 26, 10};
    uint8_t ihdr[13] = {(uint8_t)(wid >> 24), (uint8_t)(wid >> 16), (uint8_t)(wid >> 8), (uint8_t)wid,
                        (uint8_t)(hgt >> 24), (uint8_t)(hgt >> 16), (uint8_t)(hgt >> 8), (uint8_t)hgt,
                        8, 2, 0, 0, 0};
    fwrite(sig, 1, 8, png);
    png_chunk(png, "IHDR", ihdr, 13);
    png_chunk(png, "IDAT", packed, (uint32_t)packed_len);
    png_chunk(png, "IEND", NULL, 0);
    fclose(png);
    logp("snap %s", path);
}

/* ---- sound: the core's audio into a WAV (Battleship's zxprobe), 10 ms at a
 * time paced by the clock, as the SDL device would pull it ------------------------------ */

static pthread_t rec_thread;
static volatile int rec_on;
static FILE *rec_file;
static long rec_frames;

static void put16(FILE *out, unsigned val)
{
    fputc(val & 255, out);
    fputc(val >> 8 & 255, out);
}

static void put32(FILE *out, unsigned long val)
{
    put16(out, val & 0xFFFF);
    put16(out, val >> 16);
}

static void wav_header(FILE *out, long frames)
{
    fseek(out, 0, SEEK_SET);
    fwrite("RIFF", 1, 4, out);
    put32(out, 36 + (unsigned long)frames * 4);
    fwrite("WAVEfmt ", 1, 8, out);
    put32(out, 16);
    put16(out, 1);
    put16(out, 2);
    put32(out, ZXSESSION_AUDIO_RATE);
    put32(out, ZXSESSION_AUDIO_RATE * 4);
    put16(out, 4);
    put16(out, 16);
    fwrite("data", 1, 4, out);
    put32(out, (unsigned long)frames * 4);
}

static void *recorder(void *unused)
{
    float buf[480 * 2];
    double next = now_s();
    (void)unused;
    while (rec_on) {
        zxsession_render_audio(sess, buf, 480);
        for (int idx = 0; idx < 480 * 2; idx++) {
            float val = buf[idx] < -1 ? -1 : buf[idx] > 1 ? 1 : buf[idx];
            put16(rec_file, (unsigned)(int16_t)(val * 32767));
        }
        rec_frames += 480;
        next += 0.010;
        double wait = next - now_s();
        if (wait > 0)
            sleep_ms((int)(wait * 1000));
    }
    return NULL;
}

static int record_start(const char *name)
{
    char path[1024];
    snprintf(path, sizeof path, "%s/%s.wav", outdir, name);
    if (rec_on || !(rec_file = fopen(path, "wb")))
        return 0;
    wav_header(rec_file, 0);
    rec_frames = 0;
    rec_on = 1;
    if (pthread_create(&rec_thread, NULL, recorder, NULL)) {
        rec_on = 0;
        fclose(rec_file);
        return 0;
    }
    logp("RECORD %s", path);
    return 1;
}

static void record_stop(void)
{
    if (!rec_on)
        return;
    rec_on = 0;
    pthread_join(rec_thread, NULL);
    wav_header(rec_file, rec_frames);
    fclose(rec_file);
    logp("RECORDED %.1f s", rec_frames / (double)ZXSESSION_AUDIO_RATE);
}

/* ---- the guard: each time the game's frame count moves ---------------------------- */

static int a_frames = -1;
static volatile int sampling, sampler_quit;
static long misses, frames_seen;

static void *sampler(void *arg)
{
    (void)arg;
    uint8_t last = 0;
    uint64_t last_fuse = 0;
    int primed = 0;
    while (!sampler_quit) {
        sleep_ms(2);
        if (!sampling) {
            primed = 0;
            continue;
        }
        zx_host_lock();
        uint8_t frm = peek(a_frames);
        uint64_t fuse = zxsession_frame_count(sess);
        zx_host_unlock();
        if (primed && frm == last)
            continue;
        if (primed) {
            long dfuse = (long)(fuse - last_fuse), dgame = (uint8_t)(frm - last);
            if (dfuse > dgame)
                misses += dfuse - dgame;
            frames_seen += dgame;
        }
        primed = 1;
        last = frm;
        last_fuse = fuse;
    }
    return NULL;
}

/* ---- the boot --------------------------------------------------------------------- */

/* the tape's program block: 32 bytes of its code (4K in: compiled code,
 * which never changes, unlike the crt's and the variables at the end), to know it
 * has loaded */
#define IMAGE_PROBE 0x1000
static uint8_t image_tail[32];
static int image_at, image_end;
static char tap_name[256];

static int read_tap(const char *path)
{
    FILE *tapf = fopen(path, "rb");
    uint8_t len[2], hdr[18];
    int blk = 0;
    const char *slash = strrchr(path, '/');
    snprintf(tap_name, sizeof tap_name, "%s", slash ? slash + 1 : path);
    if (!tapf)
        return 0;
    while (fread(len, 1, 2, tapf) == 2) {
        long bsize = len[0] | len[1] << 8;
        if (blk == 2 && bsize == 19 && fread(hdr, 1, 18, tapf) == 18) {
            image_at = hdr[14] | hdr[15] << 8;      /* (flag, type, name, length, then the start) */
            fseek(tapf, 1, SEEK_CUR);
            blk++;
            continue;
        }
        if (blk == 3) {
            int flag = fgetc(tapf), good;
            long blen = bsize - 2;
            fseek(tapf, IMAGE_PROBE, SEEK_CUR);
            good = flag == 0xFF && blen > IMAGE_PROBE + (long)sizeof image_tail &&
                 fread(image_tail, 1, sizeof image_tail, tapf) == sizeof image_tail;
            image_end = image_at + (int)blen;
            fclose(tapf);
            return good;
        }
        fseek(tapf, bsize, SEEK_CUR);
        blk++;
    }
    fclose(tapf);
    return 0;
}

/* the program in (its code is), and running (its frame interrupt counts:
 * only once the whole block is in) */
static int wait_running(double secs)
{
    double end = now_s() + secs;
    while (now_s() < end) {
        uint8_t have[32];
        sleep_ms(100);
        zxdebug_read(dbg, ZX_SPACE_CPU, (uint32_t)(image_at + IMAGE_PROBE), have, sizeof have);
        if (memcmp(have, image_tail, sizeof have))
            continue;
        uint8_t was = peek(a_frames);
        sleep_ms(200);
        if (peek(a_frames) != was)
            return 1;
    }
    return 0;
}

static char ak_name[64], ak_table[160];
static int ak_have, booted;
static void appkeys(const char *name, const char *table);

static int boot(void)
{
    /* CONFIG's host 1 (the SD), the tape, slot 1, boot */
    if (!wait_text("Host Slots", 40))
        return 0;
    sleep_ms(1000);
    zxkey("ENTER", 0.15);
    if (!wait_text(tap_name, 30))
        return 0;
    sleep_ms(3000);
    /* the bar (a yellow paper) onto the tape's row (found in the screen's
     * text: the list may start with other entries); a key while CONFIG
     * still reads the folder is lost */
    {
        static char buf[8192];
        int row = -1, rnum = 0;
        const char *cur = buf;
        zxsession_screen_text(sess, buf, sizeof buf, 0);
        for (; *cur; ++rnum) {
            const char *eol = strchr(cur, '\n');
            int len = eol ? (int)(eol - cur) : (int)strlen(cur);
            char line[128];
            snprintf(line, sizeof line, "%.*s", len < 127 ? len : 127, cur);
            if (strstr(line, tap_name)) {
                row = rnum;
                break;
            }
            if (!eol)
                break;
            cur = eol + 1;
        }
        if (row < 0)
            return 0;
        for (int tries = 0;; tries++) {
            uint8_t attr = peek(0x5800 + row * 32 + 1);
            logp("bar: row %d %02X", row, attr);
            if (((attr >> 3) & 7) == 6)
                break;
            if (tries == 20)
                return 0;
            zxkey("CAPS+6", 0.15);
            sleep_ms(600);
        }
    }
    zxkey("ENTER", 0.15);
    if (!wait_text("Put it in which slot?", 20))
        return 0;
    sleep_ms(1000);
    zxkey("ENTER", 0.15);
    if (!wait_text("Back to the hosts", 20))
        return 0;
    if (ak_have)                /* (now: CONFIG has read the SD's list) */
        appkeys(ak_name, ak_table);
    sleep_ms(1000);
    zxkey("CAPS+SPACE", 0.3);
    if (!wait_text("Boot slot 1", 20))
        return 0;
    sleep_ms(1000);
    zxkey("CAPS+SPACE", 0.3);
    return wait_running(120);
}

/* BREAK out of CONFIG (slot 1 empty: into BASIC), then the tape through FUSE */
static int open_tape(void)
{
    if (!wait_text("Host Slots", 40))
        return 0;
    sleep_ms(500);
    for (int tries = 0; tries < 4 && screen_has("Host Slots"); tries++) {
        zxkey("CAPS+SPACE", 0.3);
        sleep_ms(1500);
        if (screen_has("Boot slot 1")) {
            zxkey("CAPS+SPACE", 0.3);
            sleep_ms(1500);
        }
    }
    sleep_ms(1000);
    if (ak_have)
        appkeys(ak_name, ak_table);
    if (zxsession_open_file(sess, tap_path) != 0) {
        logp("open: %s", zxsession_last_error(sess));
        return 0;
    }
    return wait_running(120);
}

static int machine_by_name(const char *name)
{
    static const char *const names[ZX_MACHINE_COUNT] = {"16k", "48k", "plus", "128k",
                                                        "plus2", "plus2a", "plus3"};
    for (int idx = 0; idx < ZX_MACHINE_COUNT; idx++)
        if (!strcmp(name, names[idx]))
            return idx;
    return -1;
}

/* ---- the game's hooks (src/test.c, src/zxspectrum/input.c) --------------------------- */

static int a_hook, a_fc, a_inp_hook, a_inp_dir, a_inp_btn, a_inp_key;

/* N jiffies of the game's clock (60ths), real time at most twice that + 5 s */
static int wait_frames(int count)
{
    uint16_t start = peekw(a_fc);
    double end = now_s() + count / 25.0 + 5;
    while (now_s() < end) {
        if ((uint16_t)(peekw(a_fc) - start) >= count)
            return 1;
        sleep_ms(2);
    }
    return 0;
}

static int test_mode(int phase, int arg, int event)
{
    double end = now_s() + 30;
    while (!(peek(a_hook) == 0x3C && peek(a_hook + 1) == 0xC3)) {
        if (now_s() > end)
            return 0;
        sleep_ms(2);
    }
    zx_host_lock();
    poke(a_hook + 1, (uint8_t)(phase + 1));     /* (the phase + 1: 0 is develop) */
    poke(a_hook + 2, (uint8_t)arg);
    poke(a_hook + 3, (uint8_t)event);
    poke(a_hook, 0x5A);
    zx_host_unlock();
    end = now_s() + 10;
    while (peek(a_hook) != 0xA5) {
        if (now_s() > end)
            return 0;
        sleep_ms(2);
    }
    return 1;
}

/* ---- profile: T-states by function (the trace ring, as FujiBarrage's
 * zxprobe): the overlay window's code by the overlay in it (bank.c's cur) ---- */

typedef struct { int sym; uint64_t tcyc, runs, calls; } pslot;
static pslot pmain[1024], pisr[256];
static int npmain, npisr;

static int sym_at(int at_pc, int ovl)
{
    int best = -1;
    for (int idx = 0; idx < nsyms; idx++)
        if (syms[idx].code && syms[idx].addr <= at_pc && (!syms[idx].ovl || syms[idx].ovl == ovl) &&
            (best < 0 || syms[idx].addr > syms[best].addr))
            best = idx;
    return best;
}

static void charge(pslot *tab, int *count, int max, int symi, uint64_t cyc, int entry)
{
    for (int idx = 0; idx < *count; idx++)
        if (tab[idx].sym == symi) {
            tab[idx].tcyc += cyc;
            tab[idx].runs++;
            tab[idx].calls += entry;
            return;
        }
    if (*count < max) {
        tab[*count].sym = symi;
        tab[*count].tcyc = cyc;
        tab[*count].runs = 1;
        tab[*count].calls = entry;
        (*count)++;
    }
}

static int by_time(const void *lhs, const void *rhs)
{
    const pslot *left = lhs, *right = rhs;
    return left->tcyc < right->tcyc ? 1 : left->tcyc > right->tcyc ? -1 : 0;
}

static void profile(double secs)
{
    static zxdebug_trace ring[65536];
    static int16_t *cache[6];
    zxdebug_trace prev = {0};
    int have_prev = 0, isr = 0, a_cur = S_opt("_zx_ovl");
    uint16_t isr_sp = 0;
    uint64_t last = 0, tmain = 0, tisr = 0, fstart = zxsession_frame_count(sess);
    int a_fw = S_opt("_fw_calls"), a_sf = S_opt("_zs_flushes");
    uint16_t fw0 = a_fw >= 0 ? peekw(a_fw) : 0, sf0 = a_sf >= 0 ? peekw(a_sf) : 0;
    double end = now_s() + secs;
    for (int kslot = 0; kslot < 6; kslot++)
        if (!cache[kslot]) {
            cache[kslot] = malloc(sizeof(int16_t) * 65536);
            for (int idx = 0; idx < 65536; idx++)
                cache[kslot][idx] = -2;
        }
    npmain = npisr = 0;
    zxdebug_attach(dbg);
    zxdebug_trace_clear(dbg);
    zxdebug_trace_enable(dbg, 1);
    for (int idx = 0; idx < 400 && !zxdebug_is_stopped(dbg); idx++)
        sleep_ms(5);                    /* (attach stops it; resume only runs a stopped machine) */
    zxdebug_resume(dbg);
    while (now_s() < end) {
        sleep_ms(5);
        int got = zxdebug_trace_read(dbg, ring, 65536);
        int ovl = a_cur >= 0 ? peek(a_cur) : 0;
        if (ovl > 5)
            ovl = 0;
        if (got && last && ring[got - 1].cycles > last)
            have_prev = 0;              /* (the ring went round between reads) */
        for (int idx = got - 1; idx >= 0; idx--) {
            zxdebug_trace *ent = &ring[idx];
            if (ent->cycles <= last)
                continue;
            if (have_prev) {
                uint64_t delta = ent->cycles - prev.cycles;
                if (delta < 100000) {
                    int16_t *cached = &cache[prev.pc >= 0x5B00 && prev.pc < 0x7220 ? ovl : 0][prev.pc];
                    if (*cached == -2)
                        *cached = (int16_t)sym_at(prev.pc, ovl);
                    int entry = *cached >= 0 && syms[*cached].addr == prev.pc;
                    if (isr) {
                        charge(pisr, &npisr, 256, *cached, delta, entry);
                        tisr += delta;
                    } else {
                        charge(pmain, &npmain, 1024, *cached, delta, entry);
                        tmain += delta;
                    }
                }
                if (isr && prev.sp == isr_sp && prev.bytes[0] == 0xED && prev.bytes[1] == 0x4D)
                    isr = 0;            /* (reti) */
            }
            if (ent->pc == 0xFDFD && !isr) {
                isr = 1;
                isr_sp = ent->sp;
            }
            prev = *ent;
            have_prev = 1;
            last = ent->cycles;
        }
    }
    zxdebug_trace_enable(dbg, 0);
    zxdebug_detach(dbg);
    uint64_t frames = zxsession_frame_count(sess) - fstart;
    uint16_t fw1 = a_fw >= 0 ? peekw(a_fw) : 0, sf1 = a_sf >= 0 ? peekw(a_sf) : 0;
    logp("RATE %llu frames: %u loop passes (%.2f a frame), %u sprite redraws", (unsigned long long)frames,
         (uint16_t)(fw1 - fw0), frames ? (double)(uint16_t)(fw1 - fw0) / frames : 0.0, (uint16_t)(sf1 - sf0));
    qsort(pmain, npmain, sizeof *pmain, by_time);
    qsort(pisr, npisr, sizeof *pisr, by_time);
    logp("PROFILE %.1f s, %llu frames: main %llu T, interrupt %llu T (%.0f T a frame)", secs,
         (unsigned long long)frames, (unsigned long long)tmain, (unsigned long long)tisr,
         frames ? (double)tisr / frames : 0.0);
    for (int idx = 0; idx < npmain && idx < (getenv("PROF_N") ? atoi(getenv("PROF_N")) : 40); idx++)
        logp("  main %5.1f%% %11llu T %9llu calls %7llu  %s", 100.0 * pmain[idx].tcyc / (tmain + 1),
             (unsigned long long)pmain[idx].tcyc, (unsigned long long)pmain[idx].runs,
             (unsigned long long)pmain[idx].calls, pmain[idx].sym >= 0 ? syms[pmain[idx].sym].name : "?");
    {   /* by module */
        char mods[128][24];
        uint64_t modt[128] = {0};
        int nmods = 0;
        for (int idx = 0; idx < npmain; idx++) {
            const char *mod = pmain[idx].sym >= 0 ? syms[pmain[idx].sym].module : "?";
            int kslot;
            for (kslot = 0; kslot < nmods && strcmp(mods[kslot], mod); kslot++)
                ;
            if (kslot == nmods && nmods < 128)
                snprintf(mods[nmods++], 24, "%s", mod);
            if (kslot < 128)
                modt[kslot] += pmain[idx].tcyc;
        }
        for (int pass = 0; pass < nmods && pass < 25; pass++) {
            int top = -1;
            for (int kslot = 0; kslot < nmods; kslot++)
                if (modt[kslot] && (top < 0 || modt[kslot] > modt[top]))
                    top = kslot;
            if (top < 0)
                break;
            logp("  module %5.1f%% %11llu T  %s", 100.0 * modt[top] / (tmain + 1), (unsigned long long)modt[top], mods[top]);
            modt[top] = 0;
        }
    }
    for (int idx = 0; idx < npisr && idx < 10; idx++)
        logp("  isr  %5.1f%% %11llu T  %s", 100.0 * pisr[idx].tcyc / (tisr + 1),
             (unsigned long long)pisr[idx].tcyc, pisr[idx].sym >= 0 ? syms[pisr[idx].sym].name : "?");
}

/* ---- the scenario --------------------------------------------------------------------- */

static void arg_text(const char *src, char *out, int outsz)
{
    while (*src == ' ' || *src == '\t')
        src++;
    int quoted = *src == '"', len = 0;
    if (quoted)
        src++;
    while (*src && len < outsz - 1 && (quoted ? *src != '"' : (*src != ' ' && *src != '\t' && *src != '\n')))
        out[len++] = *src++;
    out[len] = 0;
}

static const char *after_text(const char *src)
{
    while (*src == ' ' || *src == '\t')
        src++;
    if (*src == '"') {
        src++;
        while (*src && *src != '"')
            src++;
        if (*src)
            src++;
    } else
        while (*src && *src != ' ' && *src != '\t')
            src++;
    return src;
}

static void appkeys(const char *name, const char *table)
{
    char path[1024];
    const char *sdir = zxsession_sd_path(sess);
    FILE *keyf;
    snprintf(path, sizeof path, "%s/FujiNet", sdir);
    mkdir(path, 0755);
    snprintf(path, sizeof path, "%s/FujiNet/00010100.key", sdir);
    if ((keyf = fopen(path, "w"))) {
        fputs(name, keyf);
        fclose(keyf);
    }
    snprintf(path, sizeof path, "%s/FujiNet/00010111.key", sdir);
    if ((keyf = fopen(path, "w"))) {
        fputs(table, keyf);
        fclose(keyf);
    }
}

static uint8_t dir_bits(const char *dirs)
{
    uint8_t bits = 0;
    for (; *dirs; dirs++)
        bits |= *dirs == 'd' ? 1 : *dirs == 'r' ? 2 : *dirs == 'u' ? 4 : *dirs == 'l' ? 8 : 0;
    return bits;
}

static int run(const char *path)
{
    FILE *scen_f = fopen(path, "r");
    char line[512];
    int lineno = 0;
    if (!scen_f) {
        logp("FAIL: %s: %s", path, strerror(errno));
        return 1;
    }
    while (fgets(line, sizeof line, scen_f)) {
        char *cur = line, text[256], arg1[64], arg2[64];
        lineno++;
        while (*cur == ' ' || *cur == '\t')
            cur++;
        if (!*cur || *cur == ';' || *cur == '#' || *cur == '\n')
            continue;
        cur[strcspn(cur, "\n")] = 0;
        logp("> %s", cur);
#define FAIL(...) do { logp("FAIL line %d: " __VA_ARGS__); print_screen(); fclose(scen_f); return 1; } while (0)
        if (!strncmp(cur, "model", 5)) {
            arg_text(cur + 5, text, sizeof text);
            int mach = machine_by_name(text);
            if (mach < 0)
                FAIL("no machine %s", lineno, text);
            sampling = 0;
            zxsession_set_int(sess, "machine", mach);
            zxsession_restart(sess);
        } else if (!strncmp(cur, "boot", 4)) {
            if (!boot())
                FAIL("no boot", lineno);
            sampling = booted = 1;
            logp("booted");
        } else if (!strncmp(cur, "open", 4)) {
            if (!open_tape())
                FAIL("no open", lineno);
            sampling = booted = 1;
            logp("opened");
        } else if (!strncmp(cur, "test", 4)) {
            int phase = 0, arg = 0, event = 0;
            sscanf(cur + 4, "%d %d %d", &phase, &arg, &event);
            if (!test_mode(phase, arg, event))
                FAIL("no test mode", lineno);
        } else if (!strncmp(cur, "waittext", 8)) {
            arg_text(cur + 8, text, sizeof text);
            double secs = atof(after_text(cur + 8));
            if (!wait_text(text, secs))
                FAIL("no \"%s\" after %.0f s", lineno, text, secs);
        } else if (!strncmp(cur, "wait", 4)) {
            if (!wait_frames(atoi(cur + 4)))
                FAIL("the clock stopped", lineno);
        } else if (!strncmp(cur, "snap", 4)) {
            arg_text(cur + 4, text, sizeof text);
            snap(text);
        } else if (!strncmp(cur, "hold", 4)) {
            arg_text(cur + 4, text, sizeof text);
            zx_host_lock();
            poke(a_inp_hook, 1);
            poke(a_inp_dir, strcmp(text, "none") ? dir_bits(text) : 0);
            zx_host_unlock();
        } else if (!strncmp(cur, "press", 5)) {
            zx_host_lock();
            poke(a_inp_hook, 1);
            poke(a_inp_btn, 1);
            zx_host_unlock();
            wait_frames(4);
            poke(a_inp_btn, 0);
            wait_frames(2);
        } else if (!strncmp(cur, "zxkey", 5)) {
            arg_text(cur + 5, text, sizeof text);
            double secs = atof(after_text(cur + 5));
            if (!zxkey(text, secs > 0 ? secs : 0.15))
                FAIL("no key", lineno);
        } else if (!strncmp(cur, "key", 3)) {
            arg_text(cur + 3, text, sizeof text);
            int val = (text[0] >= '0' && text[0] <= '9' && text[1]) ? atoi(text) : (uint8_t)text[0];
            zx_host_lock();
            poke(a_inp_hook, 1);
            poke(a_inp_key, (uint8_t)val);
            zx_host_unlock();
            wait_frames(3);
        } else if (!strncmp(cur, "text", 4))
            print_screen();
        else if (!strncmp(cur, "peek", 4)) {
            char hex[256];
            int cnt = 1, addr, used = 0;
            if (sscanf(cur + 4, "%63s %d", arg1, &cnt) < 1 || (addr = S_off(arg1)) < 0)
                FAIL("no symbol", lineno);
            for (int idx = 0; idx < cnt && idx < 64; idx++)
                used += snprintf(hex + used, sizeof hex - (size_t)used, "%02X ", peek(addr + idx));
            logp("PEEK %s: %s", arg1, hex);
        } else if (!strncmp(cur, "poke", 4)) {
            int addr, val = 0;
            if (sscanf(cur + 4, "%63s %i", arg1, &val) < 2 || (addr = S_off(arg1)) < 0)
                FAIL("no symbol", lineno);
            poke(addr, (uint8_t)val);
        } else if (!strncmp(cur, "dump", 4)) {
            unsigned from = 0, upto = 0;
            static uint8_t mem[65536];
            char file[256], fpath[1024];
            if (sscanf(cur + 4, "%x %x %255s", &from, &upto, file) != 3 || upto < from || upto > 0xFFFF)
                FAIL("dump FROM TO FILE", lineno);
            zxdebug_read(dbg, ZX_SPACE_CPU, from, mem, upto - from + 1);
            snprintf(fpath, sizeof fpath, "%s/%s", outdir, file);
            FILE *outf = fopen(fpath, "wb");
            if (outf) {
                fwrite(mem, 1, upto - from + 1, outf);
                fclose(outf);
            }
        } else if (!strncmp(cur, "until", 5)) {
            /* until SYMBOL OP VALUE SECS: a byte of the game's (OP == != < > <= >=) */
            char oper[4];
            int addr, val = 0, done = 0;
            double secs = 10, end;
            if (sscanf(cur + 5, "%63s %3s %i %lf", arg1, oper, &val, &secs) < 3 || (addr = S_off(arg1)) < 0)
                FAIL("until SYMBOL OP VALUE SECS", lineno);
            for (end = now_s() + secs; !done && now_s() < end; sleep_ms(2)) {
                int now_byte = peek(addr);
                done = !strcmp(oper, "==") ? now_byte == val : !strcmp(oper, "!=") ? now_byte != val : !strcmp(oper, "<") ? now_byte < val :
                     !strcmp(oper, ">") ? now_byte > val : !strcmp(oper, "<=") ? now_byte <= val : !strcmp(oper, ">=") ? now_byte >= val : 0;
            }
            if (!done)
                FAIL("%s %s %d: it is %d after %.0f s", lineno, arg1, oper, val, peek(addr), secs);
        } else if (!strncmp(cur, "record", 6)) {
            arg_text(cur + 6, text, sizeof text);
            if (!record_start(text))
                FAIL("no recording", lineno);
        } else if (!strncmp(cur, "stoprec", 7))
            record_stop();
        else if (!strncmp(cur, "profile", 7))
            profile(atof(cur + 7));
        else if (!strncmp(cur, "rate", 4)) {
            /* loop passes and sprite redraws a frame, untraced */
            int a_fw = sym_need("_fw_calls"), a_sf = S_opt("_zs_flushes");
            uint64_t fstart = zxsession_frame_count(sess);
            uint16_t fw0 = peekw(a_fw), sf0 = a_sf >= 0 ? peekw(a_sf) : 0;
            sleep_ms((int)(atof(cur + 4) * 1000));
            uint64_t frames = zxsession_frame_count(sess) - fstart;
            uint16_t passes = (uint16_t)(peekw(a_fw) - fw0), redraws = (uint16_t)((a_sf >= 0 ? peekw(a_sf) : 0) - sf0);
            logp("RATE %llu frames: %u loop passes (%.2f a frame), %u sprite redraws (%.2f a frame)",
                 (unsigned long long)frames, passes, frames ? (double)passes / frames : 0.0, redraws, frames ? (double)redraws / frames : 0.0);
        }
        else if (!strncmp(cur, "sleep", 5))
            sleep_ms((int)(atof(cur + 5) * 1000));
        else if (!strncmp(cur, "appkeys", 7)) {
            if (sscanf(cur + 7, "%63s %63s", arg1, arg2) != 2)
                FAIL("appkeys NAME TABLE", lineno);
            appkeys(arg1, arg2);
        } else if (!strncmp(cur, "pass", 4))
            break;
        else
            FAIL("what is \"%s\"?", lineno, cur);
    }
    fclose(scen_f);
    return 0;
}

static void finish(void)
{
    /* the stack's low-water mark: A5h from the variables' end up (plat.c) */
    int low = sym_need("__BSS_END_tail"), untouched = 0;
    uint8_t buf[4096];
    zxdebug_read(dbg, ZX_SPACE_CPU, (uint32_t)low, buf, sizeof buf);
    while (untouched < (int)sizeof buf && buf[untouched] == 0xA5)
        untouched++;
    logp("GUARD %ld frames, %ld missed", frames_seen, misses);
    logp("STACK %d bytes never touched above %04X (of %d)", untouched, low, 0xFDFC - low);
}

int main(int argc, char **argv)
{
    if (argc != 6) {
        fprintf(stderr, "usage: zxsim OUTDIR MAP TAP LIBFUJINET SCENARIO\n");
        return 2;
    }
    outdir = argv[1];
    load_map(argv[2]);
    tap_path = argv[3];
    const char *lib = argv[4], *scen = argv[5];
    if (!read_tap(tap_path)) {
        fprintf(stderr, "zxsim: %s: no program block\n", tap_path);
        return 2;
    }
    char cfg[1024], dat[1024], path[1024];
    mkdir(outdir, 0755);
    snprintf(cfg, sizeof cfg, "%s/config", outdir);
    snprintf(dat, sizeof dat, "%s/data", outdir);
    {   /* a fresh session each run: CONFIG lists the SD's files by place */
        char cmd[2200];
        snprintf(cmd, sizeof cmd, "rm -rf '%s' '%s'", cfg, dat);
        if (system(cmd) != 0)
            return 2;
    }
    mkdir(cfg, 0755);
    mkdir(dat, 0755);
    snprintf(path, sizeof path, "%s/zxsim.txt", outdir);
    logf_ = fopen(path, "w");
    if (!logf_)
        return 2;
    {
        const char *namco_env = getenv("NAMCO");
        load_namco(namco_env ? namco_env : "tools/tms/namco.bin");
    }
    a_frames = sym_need("_zx_frames");
    a_fc = sym_need("_frame_count");
    a_hook = sym_need("_test_hook");
    a_inp_hook = sym_need("_inp_hook");
    a_inp_dir = sym_need("_inp_hook_dir");
    a_inp_btn = sym_need("_inp_hook_btn");
    a_inp_key = sym_need("_inp_hook_key");

    zxsession_paths paths = {cfg, dat, lib, NULL};
    sess = zxsession_new(&paths);
    if (!sess)
        return 1;
    zxsession_start_opts opts;
    zxsession_default_opts(sess, &opts);
    opts.enable_audio = 0;
    opts.enable_gamepad = 0;
    t_start = now_s();
    if (zxsession_start(sess, &opts) != 0) {
        logp("FAIL: %s", zxsession_last_error(sess));
        return 1;
    }
    dbg = zxsession_debugger(sess);
    {
        char dest[1024];
        if (zxsession_import_to_sd(sess, tap_path, dest, sizeof dest) != 0) {
            logp("FAIL: %s: %s", tap_path, zxsession_last_error(sess));
            return 1;
        }
        logp("imported %s", dest);
    }
    pthread_t samp_thread;
    pthread_create(&samp_thread, NULL, sampler, NULL);
    int result = run(scen);
    record_stop();
    sampling = 0;
    sleep_ms(50);
    finish();
    sampler_quit = 1;
    pthread_join(samp_thread, NULL);
    logp(result ? "FAIL" : "PASS");
    fclose(logf_);
    _exit(result);                          /* (the session's threads: no teardown wait) */
}
