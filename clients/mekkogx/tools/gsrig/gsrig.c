/*
 * gsrig.c -- the Apple IIgs build live: GSplus's core (a private, patched
 * copy: patch.py) as a machine with a FujiNet on its SmartPort, driven by a
 * script. The counterpart of tools/a2rig; it is GSplus's "driver" here, so
 * there is no window. The FujiNet is fujinet-go-apple2-desktop's
 * libfujinet.so in this process, reached as AppleWin reaches it: SmartPort
 * calls as SLIP packets over TCP on port 1985 (docs in the desktop's
 * AppleWin, source/devrelay).
 *
 *   GSplus -config FILE    with, in the environment:
 *     GSRIG_FN      libfujinet.so ("": no FujiNet, the config's disks)
 *     GSRIG_ROOT    FujiNet's root (fnconfig.ini, data/, SD/)
 *     GSRIG_SCRIPT  the script
 *     GSRIG_OUT     where its output goes
 *     GSRIG_FAST    frames flat out
 *
 * Script, one command a line (# comments; numbers decimal or 0x hex; ADDR
 * 24 bits, bank first):
 *   wait N            N frames (sixtieths)
 *   until ADDR V [N]  until the byte at ADDR is V (at most N frames, 3600)
 *   untilne ADDR V [N]
 *   peek ADDR [N]     print N bytes
 *   dump FILE ADDR N  N bytes to OUTDIR/FILE
 *   load FILE ADDR    a file into memory
 *   poke ADDR V
 *   regs              the 65816's registers, the speed, the video's switches
 *   key K             a key, down then up (a character, or a number: 13
 *                     RETURN, 27 ESC, 8 left, 21 right, 11 up, 10 down)
 *   keydown K / keyup K
 *   joy X Y           the stick, -32768..32767 each
 *   btn N 0|1         button 0 or 1
 *   snap NAME         the screen as GSplus draws it, to OUTDIR/NAME.png
 *   film N NAME       N frames, every 4th to OUTDIR/NAME-NNN.png
 *   wav N FILE        N frames, the sound (48 kHz stereo) to OUTDIR/FILE
 *   stalls P Q R FILE from now to the end: PC samples of the stretches of more
 *                     than a frame in which the 16 bits at P stood still, by
 *                     the bytes at Q and R, and long (over ten) or short
 *                     ("6short7 BBAAAA COUNT"); each is told as it ends
 *   prof N FILE       N frames, PC samples to OUTDIR/FILE ("BBAAAA COUNT")
 *   watch EVERY FILE ADDR N [ADDR N ...]   from here on, every EVERY frames,
 *                     those bytes on the end of OUTDIR/FILE, gzipped (watch 0: no more)
 *   text              the text screen (40 or 80 columns)
 *   print TEXT
 */
#define _GNU_SOURCE
#include "defc.h"
#include "glog.h"
#include "sound.h"

#include <arpa/inet.h>
#include <dlfcn.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <semaphore.h>
#include <stdarg.h>
#include <sys/socket.h>
#include <zlib.h>

#define SLIP_PORT 1985
#define FB_W 1024
#define FB_H 640

extern Engine_reg engine;
extern int g_cur_a2_stat;
extern int g_c036_val_speed;
extern int g_audio_enable;
extern int g_joystick_type, g_joystick_native_type1;
extern int g_paddle_buttons;
extern int g_paddle_val[];
extern int g_video_act_width, g_video_act_height;
extern double g_cur_dcycs;
extern int g_screen_depth;
extern int g_lores_colors[];
extern word32 g_palette_8to1624[256];
extern word32 g_a2palette_8to1624[256];
extern Kimage g_mainwin_kimage;
extern word32 *g_sound_shm_addr;
extern int rig_a2code(int ascii, int *shift);           /* adb.c, patched in */
extern int get_byte_at_address(int addr);
void paddle_update_trigger_dcycs(double dcycs);

int g_screen_mdepth = 0;
int g_screenshot_requested = 0;
int g_use_shmem = 0;
int rig_fast;

static const char *outdir = ".";
static FILE *res;
static long frames;
static word32 frame_buf[FB_W * FB_H];

static void say(const char *fmt, ...) {
  va_list args;
  va_start(args, fmt);
  vprintf(fmt, args);
  va_end(args);
  fflush(stdout);
  if (res) {
    va_start(args, fmt);
    vfprintf(res, fmt, args);
    va_end(args);
    fflush(res);
  }
}

/* ---- FujiNet: SmartPort over SLIP ---------------------------------------- */

typedef int (*start_fn)(const char *, const char *, const char *, const char *, int);
static int sock = -1, devices, disk_unit = 1;
static byte seq;

static int slip_send(const byte *packed, int cnt) {
  static byte out[4096 * 2 + 64];
  int len = 0, idx;
  out[len++] = 0xc0;
  for (idx = 0; idx < cnt; ++idx) {
    if (packed[idx] == 0xc0) { out[len++] = 0xdb; out[len++] = 0xdc; }
    else if (packed[idx] == 0xdb) { out[len++] = 0xdb; out[len++] = 0xdd; }
    else out[len++] = packed[idx];
  }
  out[len++] = 0xc0;
  return send(sock, out, len, MSG_NOSIGNAL) == len;
}

static int slip_recv(byte *packed, int max) {
  static byte buf[4096];
  static int have, spot;
  int cnt = 0, inside = 0, esc = 0;
  for (;;) {
    byte cyc;
    if (spot == have) {
      have = recv(sock, buf, sizeof(buf), 0);
      spot = 0;
      if (have <= 0) { have = 0; return -1; }
    }
    cyc = buf[spot++];
    if (cyc == 0xc0) {
      if (inside && cnt) return cnt;
      inside = 1;
      cnt = 0;
    } else if (inside) {
      if (esc) { cyc = cyc == 0xdc ? 0xc0 : 0xdb; esc = 0; }
      else if (cyc == 0xdb) { esc = 1; continue; }
      if (cnt < max) packed[cnt++] = cyc;
    }
  }
}

/* A SmartPort call: its error, and the answer's data in ans (n of them). */
static byte ans[4096];
static int ansn;

static int sp_call(int cmd, int params, int unit, const byte *arg, int argn, const byte *data, int cnt) {
  static byte packet[4096];
  int red;
  byte mine = seq++;
  memset(packet, 0, 11);
  packet[0] = mine;
  packet[1] = cmd;
  packet[2] = params;
  packet[3] = unit;
  if (argn) memcpy(packet + 6, arg, argn);
  if (cnt) memcpy(packet + 11, data, cnt);
  ansn = 0;
  if (sock < 0 || !slip_send(packet, 11 + cnt)) return 0x27;
  do {
    red = slip_recv(packet, sizeof(packet));
    if (red < 2) { say("gsrig: FujiNet does not answer call %02x\n", cmd); return 0x27; }
  } while (packet[0] != mine);
  ansn = red - 2;
  memcpy(ans, packet + 2, ansn);
  return packet[1];
}

static int fn_begin(const char *lib, const char *root) {
  static char cfg[600], sd[600], data[600];
  static const byte three[2] = { 3, 0 };
  struct sockaddr_in mem_at;
  struct timeval limit = { 30, 0 };
  int one = 1, door = socket(AF_INET, SOCK_STREAM, 0), idx;
  void *runtime;
  start_fn start;
  setsockopt(door, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
  memset(&mem_at, 0, sizeof(mem_at));
  mem_at.sin_family = AF_INET;
  mem_at.sin_port = htons(SLIP_PORT);
  mem_at.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (bind(door, (struct sockaddr *)&mem_at, sizeof(mem_at)) || listen(door, 1)) { perror("gsrig: 1985"); return 0; }
  runtime = dlopen(lib, RTLD_NOW | RTLD_LOCAL);
  if (!runtime || !(start = (start_fn)dlsym(runtime, "fujinet_desktop_start_runtime"))) {
    fprintf(stderr, "gsrig: %s\n", dlerror());
    return 0;
  }
  snprintf(cfg, sizeof(cfg), "%s/fnconfig.ini", root);
  snprintf(sd, sizeof(sd), "%s/SD", root);
  snprintf(data, sizeof(data), "%s/data", root);
  if (!start(root, cfg, sd, data, SLIP_PORT)) { fprintf(stderr, "gsrig: FujiNet did not start\n"); return 0; }
  setsockopt(door, SOL_SOCKET, SO_RCVTIMEO, &limit, sizeof(limit));
  sock = accept(door, 0, 0);
  if (sock < 0) { perror("gsrig: accept"); return 0; }
  setsockopt(sock, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
  setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &limit, sizeof(limit));
  for (idx = 1; idx < 64; ++idx) {            /* INIT until one says it is the last */
    int bad = sp_call(5, 1, idx, 0, 0, 0, 0);
    devices = idx;
    if (bad) break;
  }
  for (idx = devices; idx >= 1; --idx) {      /* the first disk: slot 7's drive 1 */
    if (sp_call(0, 3, idx, three, 2, 0, 0) == 0 && ansn >= 22) {
      say("unit %d: %02x \"%.*s\" type %02x\n", idx, ans[0], ans[4] & 15, ans + 5, ans[21]);
      if ((ans[21] == 1 || ans[21] == 2 || ans[21] == 10) && (ans[0] & 0x10)) disk_unit = idx;
    }
  }
  say("fujinet up, %d devices, the disk is unit %d\n", devices, disk_unit);
  return 1;
}

static void fin(int err, int count) {
  engine.acc = (engine.acc & 0xff00) | err;
  engine.xreg = count & 0xff;
  engine.yreg = (count >> 8) & 0xff;
  engine.psr = err ? engine.psr | 1 : engine.psr & ~1;
}

static void put(word32 mem_at, const byte *packed, int cnt) {
  while (cnt-- > 0) set_memory_c(mem_at++, *packed++, 0);
}

static void take(word32 mem_at, byte *packed, int cnt) {
  while (cnt-- > 0) *packed++ = get_memory_c(mem_at++, 0);
}

/* $C70D: SmartPort. 0: not ours (no FujiNet), GSplus's own disks. */
int rig_c70d(void) {
  word32 rts, list, ptr;
  int cmd, ext, params, unit, bad = 0, cnt = 0;
  byte arg[8];
  static byte data[2048];
  if (sock < 0) return 0;
  engine.stack = ((engine.stack + 1) & 0xff) + 0x100;
  rts = get_memory_c(engine.stack, 0);
  engine.stack = ((engine.stack + 1) & 0xff) + 0x100;
  rts = (rts + 256 * get_memory_c(engine.stack, 0) + 1) & 0xffff;
  cmd = get_memory_c(rts, 0);
  ext = cmd & 0x40 ? 2 : 0;
  list = get_memory_c(rts + 1, 0) + 256 * get_memory_c(rts + 2, 0);
  if (ext) list += 65536 * get_memory_c(rts + 3, 0);
  params = get_memory_c(list, 0);
  unit = get_memory_c(list + 1, 0);
  ptr = get_memory_c(list + 2, 0) + 256 * get_memory_c(list + 3, 0);
  if (ext) ptr += 65536 * get_memory_c(list + 4, 0);
  take(list + 4 + ext, arg, 5);
  if (params < 4) arg[1] = (cmd & 15) == 0 || (cmd & 15) == 4 ? 0 : arg[1];
  engine.kpc = (rts + 3 + ext) & 0xffff;
  set_memory_c(0x7f8, 0xc7, 0);
  switch (cmd & 0x3f) {
  case 0:
    if (unit == 0 && arg[0] == 0) {
      static const byte stat[8] = { 0, 0x40, 0x4d, 0x46, 0x0a, 0x10, 0, 0 };
      put(ptr, stat, 8);
      set_memory_c(ptr, devices, 0);
      cnt = 8;
      break;
    }
    bad = sp_call(0, params, unit, arg, 2, 0, 0);
    if (!bad) { put(ptr, ans, ansn); cnt = ansn; }
    break;
  case 1:
    bad = sp_call(1, params, unit, arg, 3, 0, 0);
    if (!bad) { put(ptr, ans, 512); cnt = 512; }
    break;
  case 2:
    take(ptr, data, 512);
    bad = sp_call(2, params, unit, arg, 3, data, 512);
    break;
  case 4:
    cnt = get_memory_c(ptr, 0) + 256 * get_memory_c(ptr + 1, 0) + 2;
    if (cnt > (int)sizeof(data)) cnt = sizeof(data);
    take(ptr, data, cnt);
    bad = sp_call(4, params, unit, arg, 2, data, cnt);
    cnt = 0;
    break;
  case 8:
    bad = sp_call(8, params, unit, arg, 5, 0, 0);
    if (!bad) { put(ptr, ans, ansn); cnt = ansn; }
    break;
  case 9:
    cnt = arg[0] + 256 * arg[1];
    if (cnt > (int)sizeof(data)) cnt = sizeof(data);
    take(ptr, data, cnt);
    bad = sp_call(9, params, unit, arg, 5, data, cnt);
    cnt = 0;
    break;
  case 3: case 5: case 6: case 7:
    bad = sp_call(cmd & 0x3f, params, unit, 0, 0, 0, 0);
    break;
  default:
    bad = 1;
  }
  fin(bad, cnt);
  return 1;
}

static int block(int cmd, word32 buf, int blk) {
  byte arg[3] = { blk, blk >> 8, blk >> 16 }, data[512];
  int bad;
  if (cmd == 2) {
    take(buf, data, 512);
    return sp_call(2, 3, disk_unit, arg, 3, data, 512);
  }
  bad = sp_call(1, 3, disk_unit, arg, 3, 0, 0);
  if (!bad) put(buf, ans, 512);
  return bad;
}

/* $C70A: ProDOS's block driver (slot 7, drive 1). */
int rig_c70a(int rom) {
  word32 dpage = engine.direct;
  int cmd = get_memory_c(dpage + 0x42, 0), unit = get_memory_c(dpage + 0x43, 0), bad = 0, cnt = 0;
  if (sock < 0) return 0;
  engine.kpc = rom >= 3 ? 0xc764 : 0xc765;
  if (unit != 0x70) { fin(0x28, 0); return 1; }
  if (cmd == 0) {
    static const byte zero[2] = { 0, 0 };
    bad = sp_call(0, 3, disk_unit, zero, 2, 0, 0);
    if (!bad && !(ans[0] & 0x10)) bad = 0x27;
    if (!bad) cnt = ans[1] + 256 * ans[2];
  } else if (cmd < 3) {
    bad = block(cmd, get_memory_c(dpage + 0x44, 0) + 256 * get_memory_c(dpage + 0x45, 0),
              get_memory_c(dpage + 0x46, 0) + 256 * get_memory_c(dpage + 0x47, 0));
  } else
    bad = 0x27;
  fin(bad, cnt);
  return 1;
}

/* the boot block; -1: no FujiNet */
int rig_boot(void) { return sock < 0 ? -1 : block(1, 0x800, 0); }

/* ---- PNG, the screen ------------------------------------------------------ */

static void be32(byte *packed, word32 val) { packed[0] = val >> 24; packed[1] = val >> 16; packed[2] = val >> 8; packed[3] = val; }

static void chunk(FILE *handle, const char *type, const byte *data, word32 cnt) {
  byte head[8];
  word32 crc = crc32(0, (const byte *)type, 4);
  be32(head, cnt);
  memcpy(head + 4, type, 4);
  fwrite(head, 1, 8, handle);
  if (cnt) fwrite(data, 1, cnt, handle);
  if (cnt) crc = crc32(crc, data, cnt);
  be32(head, crc);
  fwrite(head, 1, 4, handle);
}

static void snap(const char *name) {
  char file[600];
  byte ihdr[13] = { 0 };
  int wide = g_video_act_width, tall = g_video_act_height, xpos, ypos;
  size_t cnt, idx = 0;
  byte *raw, *zlib;
  uLongf zlen;
  FILE *handle;
  if (wide > FB_W) wide = FB_W;
  if (tall > FB_H) tall = FB_H;
  cnt = (size_t)tall * (wide * 3 + 1);
  raw = malloc(cnt);
  for (ypos = 0; ypos < tall; ++ypos) {
    raw[idx++] = 0;
    for (xpos = 0; xpos < wide; ++xpos) {
      word32 packed = frame_buf[ypos * FB_W + xpos];
      raw[idx++] = packed >> 16;
      raw[idx++] = packed >> 8;
      raw[idx++] = packed;
    }
  }
  zlen = compressBound(cnt);
  zlib = malloc(zlen);
  compress2(zlib, &zlen, raw, cnt, 6);
  snprintf(file, sizeof(file), "%s/%s.png", outdir, name);
  handle = fopen(file, "wb");
  if (!handle) { perror(file); exit(1); }
  fwrite("\x89PNG\r\n\x1a\n", 1, 8, handle);
  be32(ihdr, wide);
  be32(ihdr + 4, tall);
  ihdr[8] = 8;
  ihdr[9] = 2;
  chunk(handle, "IHDR", ihdr, 13);
  chunk(handle, "IDAT", zlib, zlen);
  chunk(handle, "IEND", 0, 0);
  fclose(handle);
  free(raw);
  free(zlib);
  say("snap %s (frame %ld)\n", file, frames);
}

void x_push_kimage(Kimage *image, int dst_x, int dst_y, int src_x, int src_y, int wide, int high) {
  int ypos;
  for (ypos = 0; ypos < high; ++ypos)
    if (dst_y + ypos < FB_H && dst_x + wide <= FB_W)
      memcpy(frame_buf + (dst_y + ypos) * FB_W + dst_x, (word32 *)image->data_ptr + (src_y + ypos) * image->width_act + src_x, wide * 4);
}

/* ---- the script, a frame at a time ---------------------------------------- */

static sem_t go, done;
static FILE *wav, *script;
static long wavn;
static long prof_left;
static word32 *prof_n;

/* stalls: a pass's samples, kept only if it took more than one frame */
static char *stall_file;
static word32 stall_p, stall_q, stall_r, stall_pc[1 << 19];
static int stall_n, stall_was = -1;
static long stall_from;
static word32 *stall_sum[256];

static void stall_sample(void) {
  int now = get_memory_c(stall_p, 0) | get_memory_c(stall_p + 1, 0) << 8, idx;
  long took = frames - stall_from;
  if (now != stall_was) {
    if (stall_was >= 0 && took > 1) {
      say("stall %ld phase %d (frame %ld)\n", took - 1, get_memory_c(stall_q, 0), frames);
      for (idx = 0; idx < stall_n; ++idx) {
        int key = stall_pc[idx] >> 24 | (took > 11 ? 128 : 0);
        if (!stall_sum[key]) stall_sum[key] = calloc(1 << 24, 4);
        stall_sum[key][stall_pc[idx] & 0xffffff]++;
      }
    }
    stall_was = now;
    stall_from = frames;
    stall_n = 0;
  }
  if (stall_n < 1 << 19)
    stall_pc[stall_n++] = (engine.kpc & 0xffffff) |
        (word32)((get_memory_c(stall_q, 0) & 15) << 3 | (get_memory_c(stall_r, 0) & 7)) << 24;
}

static void stall_write(void) {
  char file[600];
  FILE *handle;
  int quad;
  long idx;
  snprintf(file, sizeof(file), "%s/%s", outdir, stall_file);
  handle = fopen(file, "w");
  for (quad = 0; quad < 256; ++quad)
    for (idx = 0; stall_sum[quad] && idx < 1 << 24; ++idx)
      if (stall_sum[quad][idx]) fprintf(handle, "%d%s%d %06lX %u\n", quad >> 3 & 15, quad & 128 ? "long" : "short", quad & 7, idx, stall_sum[quad][idx]);
  fclose(handle);
}

static gzFile watched;
static long watch_every;
static word32 watch_at[24], watch_len[24];
static int watch_n;

static void frame(void) {
  sem_post(&done);
  sem_wait(&go);
  ++frames;
  if (watched && frames % watch_every == 0) {
    int idx;
    word32 times;
    for (idx = 0; idx < watch_n; ++idx)
      for (times = 0; times < watch_len[idx]; ++times) gzputc(watched, get_memory_c(watch_at[idx] + times, 0));
  }
}

/* GSplus asks for input once a frame: the script's turn */
void check_input_events(void) {
  sem_post(&go);
  sem_wait(&done);
}

/* patched into run_prog: each entry of the engine (every 37 of the slow
 * clock's cycles while there is a prof) */
void rig_sample(void) {
  if (prof_n && prof_left) prof_n[engine.kpc & 0xffffff]++;
  if (stall_file) stall_sample();
}
int rig_profiling(void) { return prof_left != 0 || stall_file; }

void rig_sound(int real, int pos, int cnt) {
  static const word32 zero = 0;
  if (!wav) return;
  wavn += cnt;
  while (cnt-- > 0) {
    fwrite(real ? &g_sound_shm_addr[pos] : &zero, 4, 1, wav);
    pos = (pos + 1) % SOUND_SHM_SAMP_SIZE;
  }
}

static void wav_head(FILE *handle, word32 cnt) {
  word32 val;
  short string;
  rewind(handle);
  fwrite("RIFF", 1, 4, handle); val = 36 + cnt * 4; fwrite(&val, 4, 1, handle);
  fwrite("WAVEfmt ", 1, 8, handle); val = 16; fwrite(&val, 4, 1, handle);
  string = 1; fwrite(&string, 2, 1, handle); string = 2; fwrite(&string, 2, 1, handle);
  val = 48000; fwrite(&val, 4, 1, handle); val = 192000; fwrite(&val, 4, 1, handle);
  string = 4; fwrite(&string, 2, 1, handle); string = 16; fwrite(&string, 2, 1, handle);
  fwrite("data", 1, 4, handle); val = cnt * 4; fwrite(&val, 4, 1, handle);
}

static long num(const char *string) {
  if (!string) return 0;
  if (string[0] && !string[1] && !(string[0] >= '0' && string[0] <= '9')) return (unsigned char)string[0];
  return strtol(string, 0, 0);
}

static void keyev(int release, long times) {
  int shift = 0, cyc = rig_a2code((int)times, &shift);
  if (cyc < 0) { say("no key %ld\n", times); return; }
  if (shift && !release) adb_physical_key_update(shift == 2 ? 0x36 : 0x38, 0);
  adb_physical_key_update(cyc, release);
  if (shift && release) adb_physical_key_update(shift == 2 ? 0x36 : 0x38, 1);
}

static void text(void) {
  int row, col, wide = (g_cur_a2_stat & ALL_STAT_VID80) != 0;
  for (row = 0; row < 24; ++row) {
    char line[90];
    int len = 0, mem_at = 0x400 + (row & 7) * 0x80 + (row >> 3) * 0x28;
    for (col = 0; col < 40; ++col) {
      int blue;
      for (blue = wide ? 1 : 0; blue >= 0; --blue) {
        int cyc = get_byte_at_address(0xe00000 + blue * 0x10000 + mem_at + col) & 0x7f;
        if (cyc < 0x20) cyc += 0x40;
        line[len++] = cyc == 0x7f ? ' ' : cyc;
      }
    }
    while (len && line[len - 1] == ' ') --len;
    line[len] = 0;
    say("|%s\n", line);
  }
}

static void run_script(void) {
  char line[512], file[600];
  while (fgets(line, sizeof(line), script)) {
    char *words[40] = { 0 }, *packed = strchr(line, '#');
    int cnt = 0;
    if (packed) *packed = 0;
    for (packed = strtok(line, " \t\r\n"); packed && cnt < 40; packed = strtok(0, " \t\r\n")) words[cnt++] = packed;
    if (!cnt) continue;
    if (!strcmp(words[0], "wait")) {
      long times = num(words[1]);
      while (times-- > 0) frame();
    } else if (!strcmp(words[0], "until") || !strcmp(words[0], "untilne")) {
      word32 mem_at = num(words[1]);
      int val = num(words[2]) & 255, unlike = words[0][5] == 'n';
      long times = words[3] ? num(words[3]) : 3600;
      while (times-- > 0 && (((int)get_memory_c(mem_at, 0) == val) == unlike)) frame();
      say("%s %06X %02X: %s (frame %ld)\n", words[0], mem_at, val, times >= 0 ? "ok" : "TIMEOUT", frames);
    } else if (!strcmp(words[0], "peek")) {
      word32 mem_at = num(words[1]);
      long times = words[2] ? num(words[2]) : 1;
      char out[500];
      int len = snprintf(out, sizeof(out), "peek %06X:", mem_at);
      while (times-- > 0 && len < 480) len += snprintf(out + len, sizeof(out) - len, " %02X", get_memory_c(mem_at++, 0));
      say("%s  (frame %ld)\n", out, frames);
    } else if (!strcmp(words[0], "dump") || !strcmp(words[0], "load")) {
      word32 mem_at = num(words[2]), times = num(words[3]), idx;
      int out = words[0][0] == 'd', cyc;
      FILE *handle;
      snprintf(file, sizeof(file), "%s%s%s", words[1][0] == '/' ? "" : outdir, words[1][0] == '/' ? "" : "/", words[1]);
      handle = fopen(file, out ? "wb" : "rb");
      if (!handle) { say("cannot open %s\n", file); continue; }
      if (out)
        for (idx = 0; idx < times; ++idx) fputc(get_memory_c(mem_at + idx, 0), handle);
      else
        for (idx = 0; (cyc = fgetc(handle)) != EOF; ++idx) set_memory_c(mem_at + idx, cyc, 0);
      fclose(handle);
      say("%s %s %06X %u (frame %ld)\n", words[0], file, mem_at, idx, frames);
    } else if (!strcmp(words[0], "poke")) {
      set_memory_c(num(words[1]), num(words[2]), 0);
    } else if (!strcmp(words[0], "regs")) {
      say("pc %06X a %04X x %04X y %04X s %04X d %04X p %03X dbr %02X speed %02X video %06X (frame %ld)\n",
          engine.kpc, engine.acc, engine.xreg, engine.yreg, engine.stack, engine.direct, engine.psr,
          engine.dbank, g_c036_val_speed, g_cur_a2_stat, frames);
    } else if (!strcmp(words[0], "key")) {
      keyev(0, num(words[1]));
      frame();
      frame();
      keyev(1, num(words[1]));
      frame();
    } else if (!strcmp(words[0], "keydown")) {
      keyev(0, num(words[1]));
    } else if (!strcmp(words[0], "keyup")) {
      keyev(1, num(words[1]));
    } else if (!strcmp(words[0], "joy")) {
      g_paddle_val[0] = num(words[1]);
      g_paddle_val[1] = num(words[2]);
    } else if (!strcmp(words[0], "btn")) {
      int blue = 1 << num(words[1]);
      g_paddle_buttons = num(words[2]) ? g_paddle_buttons | blue : g_paddle_buttons & ~blue;
    } else if (!strcmp(words[0], "snap")) {
      snap(words[1]);
    } else if (!strcmp(words[0], "film")) {
      long times = num(words[1]), jdx;
      for (jdx = 0; jdx < times; ++jdx) {
        frame();
        if (jdx % 4 == 0) {
          snprintf(file, sizeof(file), "%s-%03ld", words[2], jdx / 4);
          snap(file);
        }
      }
    } else if (!strcmp(words[0], "wav")) {
      long times = num(words[1]);
      snprintf(file, sizeof(file), "%s/%s", outdir, words[2]);
      wavn = 0;
      wav = fopen(file, "wb+");
      wav_head(wav, 0);
      while (times-- > 0) frame();
      wav_head(wav, wavn);
      fclose(wav);
      wav = 0;
      say("wav %s %ld samples (frame %ld)\n", file, wavn, frames);
    } else if (!strcmp(words[0], "prof")) {
      FILE *handle;
      long idx;
      prof_n = calloc(1 << 24, 4);
      prof_left = num(words[1]);
      while (prof_left > 0) { frame(); --prof_left; }
      snprintf(file, sizeof(file), "%s/%s", outdir, words[2]);
      handle = fopen(file, "w");
      for (idx = 0; idx < 1 << 24; ++idx)
        if (prof_n[idx]) fprintf(handle, "%06lX %u\n", idx, prof_n[idx]);
      fclose(handle);
      free(prof_n);
      prof_n = 0;
      say("prof %s (frame %ld)\n", file, frames);
    } else if (!strcmp(words[0], "stalls")) {
      stall_p = num(words[1]);
      stall_q = num(words[2]);
      stall_r = num(words[3]);
      stall_file = strdup(words[4]);
    } else if (!strcmp(words[0], "watch")) {
      int idx;
      if (watched) gzclose(watched);
      watched = 0;
      watch_every = num(words[1]);
      if (watch_every > 0) {
        snprintf(file, sizeof(file), "%s/%s", outdir, words[2]);
        watched = gzopen(file, "wb1");
        for (idx = 3, watch_n = 0; idx + 1 < cnt && watch_n < 24; idx += 2) {
          watch_at[watch_n] = num(words[idx]);
          watch_len[watch_n++] = num(words[idx + 1]);
        }
      }
    } else if (!strcmp(words[0], "text")) {
      text();
    } else if (!strcmp(words[0], "print")) {
      int idx;
      for (idx = 1; idx < cnt; ++idx) say("%s ", words[idx]);
      say("(frame %ld)\n", frames);
    } else {
      say("gsrig: what is \"%s\"?\n", words[0]);
      break;
    }
  }
  if (watched) gzclose(watched);
  if (stall_file) stall_write();
  say("done (frame %ld)\n", frames);
  fflush(0);
  _exit(0);
}

static void *script_thread(void *arg) {
  sem_wait(&go);
  run_script();
  return arg;
}

int main(int argc, char **argv) {
  pthread_t thread;
  const char *lib = getenv("GSRIG_FN"), *string;
  char file[600];
  if (getenv("GSRIG_OUT")) outdir = getenv("GSRIG_OUT");
  rig_fast = (string = getenv("GSRIG_FAST")) != 0 && *string;
  snprintf(file, sizeof(file), "%s/gsrig.out", outdir);
  res = fopen(file, "w");
  string = getenv("GSRIG_SCRIPT");
  if (!string || !(script = fopen(string, "r"))) { fprintf(stderr, "gsrig: no script\n"); return 1; }
  if (lib && *lib && !fn_begin(lib, getenv("GSRIG_ROOT"))) return 1;
  sem_init(&go, 0, 0);
  sem_init(&done, 0, 0);
  pthread_create(&thread, 0, script_thread, 0);
  return gsplusmain(argc, argv);
}

/* ---- what a GSplus driver must have ---------------------------------------- */

void dev_video_init() {
  int idx;
  g_screen_depth = 24;
  g_screen_mdepth = 32;
  g_audio_enable = 1;
  g_joystick_native_type1 = 0;
  g_joystick_type = JOYSTICK_TYPE_NATIVE_1;
  video_get_kimages();
  video_get_kimage(&g_mainwin_kimage, 0, g_screen_depth, g_screen_mdepth);
  for (idx = 0; idx < 256; idx++) {
    video_update_color_raw(idx, g_lores_colors[idx & 0xf]);
    g_a2palette_8to1624[idx] = g_palette_8to1624[idx];
  }
}

void x_get_kimage(Kimage *image) { image->data_ptr = calloc(image->width_req * image->height, 8); }

void joystick_init() {
  g_paddle_val[2] = g_paddle_val[3] = 32767;
  g_paddle_buttons = 0xc;
}
void joystick_update(double dcycs) { paddle_update_trigger_dcycs(dcycs); }
void joystick_update_buttons() {}
void joystick_shut() {}

int clipboard_get_char() { return 0; }
void clipboard_paste(void) {}
void x_dialog_create_gsport_conf(const char *str) {}
int x_show_alert(int is_fatal, const char *str) { say("alert: %s\n", str); return 0; }
void get_ximage(Kimage *image) {}
void x_toggle_status_lines() {}
void x_redraw_status_lines() {}
void x_hide_pointer(int do_hide) {}
void x_auto_repeat_on(int must) {}
void x_auto_repeat_off(int must) {}
void x_release_kimage(Kimage *image) {}
int x_calc_ratio(float xpos, float ypos) { return 1; }
void x_set_mask_and_shift(word32 mask, word32 *shiftp, int *left, int *red) {}
void x_update_color(int cnt, int red, int green, int blue, word32 rgb) {}
void x_update_physical_colormap() {}
void show_xcolor_array() {}
void xdriver_end() {}
void x_push_done() {}
void x_full_screen(int do_full) {}
