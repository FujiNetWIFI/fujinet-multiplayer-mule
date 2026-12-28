/*
 * a2rig.c -- the Apple II build live: AppleWin's core (from
 * fujinet-go-apple2-desktop's libapple2session) with an in-process FujiNet
 * (its libfujinet.so) on SmartPort over SLIP, driven by a script. The
 * counterpart of tools/atarisim/asim's -netsio mode; tools/a2rig/rig.sh
 * runs it beside a private server and bots.
 *
 *   a2rig [-fast] -fn LIBFUJINET FNROOT SCRIPT OUTDIR
 *
 * FNROOT holds fnconfig.ini, data/ and SD/. The machine is an enhanced //e,
 * a Mockingboard in slot 4, FujiNet in slot 7; it cold-boots once FujiNet
 * has joined, so the boot scan finds it. Frames run at 60 a second (the
 * server keeps real time); -fast runs them flat out.
 *
 * Script, one command a line (# comments; numbers decimal or 0x hex;
 * ADDR a main-RAM address, rig.sh writes @symbol as one):
 *   wait N            N frames
 *   until ADDR V [N]  until the byte at ADDR is V (at most N frames, 3600)
 *   untilne ADDR V [N]
 *   peek ADDR [N]     print N bytes (as the CPU sees them: main RAM)
 *   poke ADDR V
 *   key K             a key, down then up (a character, or a number:
 *                     13 RETURN, 27 ESC, 8 left, 21 right, 11 up, 10 down)
 *   keydown K / keyup K
 *   joy X Y           the stick, -32768..32767 each
 *   btn N 0|1         button 0 (Open Apple) or 1 (Solid Apple)
 *   snap NAME         the screen to OUTDIR/NAME.png (560x384)
 *   film N NAME       N frames, every 4th to OUTDIR/NAME-NNN.png
 *   prof N FILE       N frames, the PC at each frame's end to OUTDIR/FILE
 *                     (tools/a2rig/prof.py maps them to functions)
 *   xprof N FILE      N frames single-stepped: every instruction's PC, counted
 *                     ("PC COUNT" lines; prof.py takes them too; FILE.cyc has
 *                     the cycles a PC took instead). SmartPort
 *                     calls take no emulated time here, as in a2rig always.
 *   xtrace N FILE     N frames single-stepped, every PC to OUTDIR/FILE as
 *                     "PC: " lines (tools/a2sim/gaps.py reads them)
 *   wav N FILE        N frames, the sound (44.1 kHz stereo) to OUTDIR/FILE
 *   print TEXT
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <zlib.h>

#include "apple2_host.h"

#define SLIP_PORT 1985

static uint32_t frame_buf[APPLE2_HOST_MAX_WIDTH * APPLE2_HOST_MAX_HEIGHT];
static int fb_w, fb_h;
static long frames;
static int fast;
static const char *outdir;
static FILE *res;                       /* OUTDIR/a2rig.out: our lines alone */

static void say(const char *fmt, ...)
{
    va_list args;
    va_start(args, fmt);
    vprintf(fmt, args);
    va_end(args);
    if (res) {
        va_start(args, fmt);
        vfprintf(res, fmt, args);
        va_end(args);
        fflush(res);
    }
}

static void on_frame(const uint32_t *pixels, int wide, int high, void *user)
{
    (void)user;
    fb_w = wide;
    fb_h = high;
    memcpy(frame_buf, pixels, (size_t)wide * high * 4);
}

static void on_log(int level, const char *msg, void *user)
{
    (void)user;
    if (level >= 2)
        fprintf(stderr, "core: %s\n", msg);
}

/* ---- PNG ----------------------------------------------------------------- */

static void be32(uint8_t *ptr, uint32_t val)
{
    ptr[0] = val >> 24; ptr[1] = val >> 16; ptr[2] = val >> 8; ptr[3] = val;
}

static void chunk(FILE *file, const char *type, const uint8_t *data, uint32_t cnt)
{
    uint8_t head[8];
    uint32_t crc = crc32(0, (const uint8_t *)type, 4);
    be32(head, cnt);
    memcpy(head + 4, type, 4);
    fwrite(head, 1, 8, file);
    if (cnt)
        fwrite(data, 1, cnt, file);
    crc = crc32(crc, data, cnt);
    be32(head, crc);
    fwrite(head, 1, 4, file);
}

static void snap(const char *name)
{
    char path[512];
    uint8_t ihdr[13];
    size_t raw_n = (size_t)fb_h * (fb_w * 3 + 1), idx;
    uint8_t *raw = malloc(raw_n), *zlib;
    uLongf zlen = compressBound(raw_n);
    FILE *file;
    int xpos, ypos;
    for (ypos = 0, idx = 0; ypos < fb_h; ++ypos) {
        raw[idx++] = 0;
        for (xpos = 0; xpos < fb_w; ++xpos) {
            uint32_t ptr = frame_buf[ypos * fb_w + xpos];
            raw[idx++] = ptr >> 16;
            raw[idx++] = ptr >> 8;
            raw[idx++] = ptr;
        }
    }
    zlib = malloc(zlen);
    compress2(zlib, &zlen, raw, raw_n, 6);
    snprintf(path, sizeof(path), "%s/%s.png", outdir, name);
    file = fopen(path, "wb");
    if (!file) {
        perror(path);
        exit(1);
    }
    fwrite("\x89PNG\r\n\x1a\n", 1, 8, file);
    be32(ihdr, fb_w);
    be32(ihdr + 4, fb_h);
    ihdr[8] = 8; ihdr[9] = 2; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
    chunk(file, "IHDR", ihdr, 13);
    chunk(file, "IDAT", zlib, zlen);
    chunk(file, "IEND", NULL, 0);
    fclose(file);
    free(raw);
    free(zlib);
    say("snap %s (frame %ld)\n", path, frames);
}

/* ---- frames, in real time ------------------------------------------------- */

static struct timespec next;

static void frame(void)
{
    apple2host_core_run_frame();
    ++frames;
    if (fast)
        return;
    next.tv_nsec += 16683333;           /* 59.94 a second */
    while (next.tv_nsec >= 1000000000) {
        next.tv_nsec -= 1000000000;
        next.tv_sec++;
    }
    clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, NULL);
}

/* Memory as the CPU sees it (the built core has no bank seam yet). */
static uint8_t peek(unsigned addr)
{
    uint8_t byt = 0;
    apple2host_regs regs;
    int cnt = 0;
    /* (the game's code in main RAM is running: then RAMRD is off, or its
     * own next instruction would come from aux; the blitter runs in the
     * language card with aux switched in) */
    for (;;) {
        apple2host_get_regs(&regs);
        if ((regs.pc >= 0x0800 && regs.pc < 0xC000) || ++cnt > 200000)
            break;
        apple2host_step_instruction();
    }
    apple2host_read_mem((uint16_t)addr, &byt, 1);
    return byt;
}

/* ---- keys ----------------------------------------------------------------- */

static void keyev(int down, long count)
{
    unsigned code;
    uint32_t chr = 0;
    switch (count) {
    case 8:  code = 276; break;         /* RETROK_LEFT */
    case 21: code = 275; break;         /* RIGHT */
    case 11: code = 273; break;         /* UP */
    case 10: code = 274; break;         /* DOWN */
    case 13: code = 13; chr = 13; break;
    case 27: code = 27; chr = 27; break;
    default:
        code = (count >= 'A' && count <= 'Z') ? (unsigned)(count + 32) : (unsigned)count;
        chr = (uint32_t)count;
    }
    apple2host_inject_key(down, code, down ? chr : 0, 0);
}

static long num(const char *text)
{
    if (!text)
        return 0;
    if (text[0] && !text[1] && !(text[0] >= '0' && text[0] <= '9'))
        return (unsigned char)text[0];     /* a single character */
    return strtol(text, NULL, 0);
}

/* ---- FujiNet -------------------------------------------------------------- */

typedef int (*start_fn)(const char *, const char *, const char *, const char *, int);
static start_fn fn_start;
static char fn_root[512], fn_cfg[600], fn_sd[600], fn_data[600];
static volatile int fn_up;

static void *fn_thread(void *arg)
{
    (void)arg;
    fn_up = fn_start(fn_root, fn_cfg, fn_sd, fn_data, SLIP_PORT) ? 1 : -1;
    return NULL;
}

int main(int argc, char **argv)
{
    const char *lib = NULL;
    FILE *script;
    char line[512];
    void *runtime;
    pthread_t thread;
    int idx;

    for (idx = 1; idx < argc && argv[idx][0] == '-'; ++idx) {
        if (!strcmp(argv[idx], "-fast"))
            fast = 1;
        else if (!strcmp(argv[idx], "-fn") && idx + 1 < argc)
            lib = argv[++idx];
    }
    if (argc - idx != 3 || !lib) {
        fprintf(stderr, "usage: a2rig [-fast] -fn LIBFUJINET FNROOT SCRIPT OUTDIR\n");
        return 2;
    }
    snprintf(fn_root, sizeof(fn_root), "%s", argv[idx]);
    snprintf(fn_cfg, sizeof(fn_cfg), "%s/fnconfig.ini", fn_root);
    snprintf(fn_sd, sizeof(fn_sd), "%s/SD", fn_root);
    snprintf(fn_data, sizeof(fn_data), "%s/data", fn_root);
    script = fopen(argv[idx + 1], "r");
    if (!script) {
        perror(argv[idx + 1]);
        return 1;
    }
    outdir = argv[idx + 2];
    setvbuf(stdout, NULL, _IOLBF, 0);
    {
        char path[512];
        snprintf(path, sizeof(path), "%s/a2rig.out", outdir);
        res = fopen(path, "w");
    }

    apple2host_set_log_sink(on_log, NULL);
    apple2host_set_frame_sink(on_frame, NULL);
    apple2host_set_variable("applewin_machine", "Enhanced Apple //e");
    apple2host_set_variable("applewin_slot4", "Mockingboard");
    apple2host_set_variable("applewin_slot6", "Disk II");
    apple2host_set_variable("applewin_slot7", "FujiNet");
    apple2host_set_slip_listener("127.0.0.1", SLIP_PORT);
    if (!apple2host_core_start()) {
        fprintf(stderr, "a2rig: the core did not start\n");
        return 1;
    }
    clock_gettime(CLOCK_MONOTONIC, &next);

    runtime = dlopen(lib, RTLD_NOW | RTLD_LOCAL);
    if (!runtime || !(fn_start = (start_fn)dlsym(runtime, "fujinet_desktop_start_runtime"))) {
        fprintf(stderr, "a2rig: %s: %s\n", lib, dlerror());
        return 1;
    }
    pthread_create(&thread, NULL, fn_thread, NULL);
    for (idx = 0; idx < 60 * 30 && !(fn_up && apple2host_fujinet_devices() > 0); ++idx)
        frame();
    if (apple2host_fujinet_devices() <= 0) {
        fprintf(stderr, "a2rig: FujiNet never joined (start %d)\n", fn_up);
        return 1;
    }
    say("fujinet up after %ld frames, %d devices; cold boot\n", frames, apple2host_fujinet_devices());
    apple2host_power_cycle();

    while (fgets(line, sizeof(line), script)) {
        char *words[6] = { 0 }, *ptr = strchr(line, '#');
        int cnt = 0;
        if (ptr)
            *ptr = 0;
        for (ptr = strtok(line, " \t\r\n"); ptr && cnt < 6; ptr = strtok(NULL, " \t\r\n"))
            words[cnt++] = ptr;
        if (!cnt)
            continue;
        if (!strcmp(words[0], "wait")) {
            long count = num(words[1]);
            while (count-- > 0)
                frame();
        } else if (!strcmp(words[0], "until") || !strcmp(words[0], "untilne")) {
            unsigned addr = (unsigned)num(words[1]);
            uint8_t val = (uint8_t)num(words[2]);
            long count = words[3] ? num(words[3]) : 3600;
            int unlike = words[0][5] == 'n';
            while (count-- > 0 && ((peek(addr) == val) == unlike))
                frame();
            say("%s %04X %02X: %s (frame %ld)\n", words[0], addr, val, count >= 0 ? "ok" : "TIMEOUT", frames);
        } else if (!strcmp(words[0], "peek")) {
            unsigned addr = (unsigned)num(words[1]);
            long count = words[2] ? num(words[2]) : 1;
            {
                char line[400];
                int len = snprintf(line, sizeof(line), "%s %04X:", words[0], addr);
                while (count-- > 0 && len < 380)
                    len += snprintf(line + len, sizeof(line) - len, " %02X", peek(addr++));
                say("%s  (frame %ld)\n", line, frames);
            }
        } else if (!strcmp(words[0], "poke")) {
            uint8_t val = (uint8_t)num(words[2]);
            apple2host_write_mem((uint16_t)num(words[1]), &val, 1);
        } else if (!strcmp(words[0], "key")) {
            keyev(1, num(words[1]));
            frame();
            frame();
            keyev(0, num(words[1]));
            frame();
        } else if (!strcmp(words[0], "keydown")) {
            keyev(1, num(words[1]));
        } else if (!strcmp(words[0], "keyup")) {
            keyev(0, num(words[1]));
        } else if (!strcmp(words[0], "joy")) {
            apple2host_set_joystick_axis(0, 0, (int16_t)num(words[1]));
            apple2host_set_joystick_axis(0, 1, (int16_t)num(words[2]));
        } else if (!strcmp(words[0], "btn")) {
            apple2host_set_joystick_button(0, num(words[1]) ? 0 : 8, (int)num(words[2]));
        } else if (!strcmp(words[0], "snap")) {
            snap(words[1]);
        } else if (!strcmp(words[0], "film")) {
            long count = num(words[1]), jdx;
            char shot[256];
            for (jdx = 0; jdx < count; ++jdx) {
                frame();
                if (jdx % 4 == 0) {
                    snprintf(shot, sizeof(shot), "%s-%03ld", words[2], jdx / 4);
                    snap(shot);
                }
            }
        } else if (!strcmp(words[0], "prof")) {
            long count = num(words[1]);
            char path[512];
            FILE *prof;
            apple2host_regs regs;
            snprintf(path, sizeof(path), "%s/%s", outdir, words[2]);
            prof = fopen(path, "w");
            while (count-- > 0) {
                frame();
                apple2host_get_regs(&regs);
                fprintf(prof, "%04X\n", regs.pc);
            }
            fclose(prof);
            say("prof %s (frame %ld)\n", path, frames);
        } else if (!strcmp(words[0], "xprof")) {
            static uint32_t hist[65536], chist[65536];
            long count = num(words[1]);
            char path[512];
            FILE *prof;
            apple2host_regs regs;
            unsigned long cyc = 0, goal = (unsigned long)count * 17030, spent;
            unsigned addr;
            memset(hist, 0, sizeof(hist));
            memset(chist, 0, sizeof(chist));
            while (cyc < goal) {
                apple2host_get_regs(&regs);
                hist[regs.pc]++;
                spent = apple2host_step_instruction();
                chist[regs.pc] += spent;
                cyc += spent;
            }
            frames += count;
            snprintf(path, sizeof(path), "%s/%s", outdir, words[2]);
            prof = fopen(path, "w");
            for (addr = 0; addr < 65536; ++addr)
                if (hist[addr])
                    fprintf(prof, "%04X %u\n", addr, hist[addr]);
            fclose(prof);
            strcat(path, ".cyc");           /* the same, in cycles */
            prof = fopen(path, "w");
            for (addr = 0; addr < 65536; ++addr)
                if (chist[addr])
                    fprintf(prof, "%04X %u\n", addr, chist[addr]);
            fclose(prof);
            clock_gettime(CLOCK_MONOTONIC, &next);
            say("xprof %s (frame %ld)\n", path, frames);
        } else if (!strcmp(words[0], "xtrace")) {
            long count = num(words[1]);
            char path[512];
            FILE *prof;
            apple2host_regs regs;
            unsigned long cyc = 0, goal = (unsigned long)count * 17030;
            snprintf(path, sizeof(path), "%s/%s", outdir, words[2]);
            prof = fopen(path, "w");
            while (cyc < goal) {
                apple2host_get_regs(&regs);
                fprintf(prof, "%04X: \n", regs.pc);
                cyc += apple2host_step_instruction();
            }
            fclose(prof);
            frames += count;
            clock_gettime(CLOCK_MONOTONIC, &next);
            say("xtrace %s (frame %ld)\n", path, frames);
        } else if (!strcmp(words[0], "wav")) {
            long count = num(words[1]);
            char path[512];
            FILE *prof;
            static int16_t buf[1470 * 2];
            uint32_t bytes = 0;
            uint8_t hdr[44] = "RIFF\0\0\0\0WAVEfmt \x10\0\0\0\x01\0\x02\0\x44\xAC\0\0\x10\xB1\x02\0\x04\0\x10\0data";
            snprintf(path, sizeof(path), "%s/%s", outdir, words[2]);
            prof = fopen(path, "wb");
            fwrite(hdr, 1, 44, prof);
            apple2host_audio_set_active(1);
            while (count-- > 0) {
                int cnt;
                frame();
                cnt = apple2host_fill_audio(buf, 1470);      /* a frame's: 735 stereo */
                fwrite(buf, 2, cnt, prof);
                bytes += cnt * 2;
            }
            apple2host_audio_set_active(0);
            fseek(prof, 4, SEEK_SET);
            { uint32_t val = bytes + 36; fwrite(&val, 4, 1, prof); }
            fseek(prof, 40, SEEK_SET);
            fwrite(&bytes, 4, 1, prof);
            fclose(prof);
            say("wav %s (frame %ld)\n", path, frames);
        } else if (!strcmp(words[0], "print")) {
            say("%s\n", words[1] ? words[1] : "");
        } else {
            fprintf(stderr, "a2rig: unknown command %s\n", words[0]);
            return 1;
        }
    }
    say("done (frame %ld)\n", frames);
    fflush(stdout);
    _exit(0);                           /* (FujiNet's threads live in the library) */
}
