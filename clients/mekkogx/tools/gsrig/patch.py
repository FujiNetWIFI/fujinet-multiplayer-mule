#!/usr/bin/env python3
"""patch.py SRC: a private copy of GSplus's src/ made into the rig's machine:
gsrig.c as its driver, FujiNet behind $C700/$C70A/$C70D, sound handed over in
this process. Every change must find its place, or nothing is written."""
import sys, os
src = sys.argv[1]
def sub(name, *pairs):
    file = os.path.join(src, name)
    text = open(file, encoding="latin-1").read()
    if pairs[0][1] in text:
        return
    for old, new in pairs:
        if text.count(old) != 1:
            sys.exit("patch.py: %s: %d of %r" % (name, text.count(old), old))
        text = text.replace(old, new)
    open(file, "w", encoding="latin-1").write(text)

sub("CMakeLists.txt",
    ('elseif(DRIVER MATCHES "HEADLESS")',
     'elseif(DRIVER MATCHES "RIG")\n\tset(driver_code gsrig.c)\nelseif(DRIVER MATCHES "HEADLESS")'),
    ('target_link_libraries(GSplus x_readline)',
     'target_link_libraries(GSplus x_readline z dl pthread)\n'
     'target_compile_definitions(GSplus PRIVATE JOYSTICK_DEFINED)'))
sub("smartport.c",
    ("void do_c70d(word32 arg0)      {", "extern int rig_c70d(void), rig_c70a(int), rig_boot(void);\nvoid do_c70d(word32 arg0)      {"),
    ("  set_memory_c(0x7f8, 0xc7, 0);\n\n  if((engine.psr & 0x100) == 0) {", "  if(rig_c70d()) return;\n  set_memory_c(0x7f8, 0xc7, 0);\n\n  if((engine.psr & 0x100) == 0) {"),
    ("  set_memory_c(0x7f8, 0xc7, 0);\n\n  cmd = get", "  if(rig_c70a(g_rom_version)) return;\n  set_memory_c(0x7f8, 0xc7, 0);\n\n  cmd = get"),
    ("  ret = do_read_c7(0, 0x800, 0);", "  ret = rig_boot();\n  if((int)ret < 0) ret = do_read_c7(0, 0x800, 0);"))
sub("sound.c",
    ("void sound_init_general()      {", "void rig_sound(int, int, int);\nvoid sound_init_general()      {"),
    ("  ret = 0;\n\n  if(g_audio_enable == 0) {\n    set_audio_rate(g_preferred_rate);\n    return;\n  }",
     "  ret = 0;\n  g_sound_shm_addr = calloc(SOUND_SHM_SAMP_SIZE, SAMPLE_CHAN_SIZE);\n"
     "  set_audio_rate(48000);\n  return;"),
    ("  int ret = 0;\n  ret = write(g_pipe_fd[1], &tmp, 4);\n  if(ret != 4) {\n    halt_printf(\"send_sound, wr ret: %d, errno: %d\\n\", ret, errno);\n  }",
     "  { static int at; (void)tmp; rig_sound(real_samps, at, size); at = (at + size) % SOUND_SHM_SAMP_SIZE; }"))
sub("sim65816.c",
    ("    micro_sleep(dtime_till_expected - (1/60.0));", "    if(!rig_fast) micro_sleep(dtime_till_expected - (1/60.0));"),
    ("void update_60hz(double dcycs, double dtime_now) {", "extern int rig_fast, rig_profiling(void);\nextern void rig_sample(void);\nvoid update_60hz(double dcycs, double dtime_now) {"),
    ("    if(g_stepping || engine.flags) {\n      fcycles_stop = prerun_fcycles;\n    }\n    g_fcycles_stop",
     "    if(g_stepping || engine.flags) {\n      fcycles_stop = prerun_fcycles;\n    }\n"
     "    { extern int rig_profiling(void); extern void rig_sample(void);\n"
     "      if(rig_profiling()) { rig_sample(); if(fcycles_stop > prerun_fcycles + 37) fcycles_stop = prerun_fcycles + 37; } }\n"
     "    g_fcycles_stop"))
sub("adb.c",
    ("void adb_init() {", "/* gsrig: the key that types a character */\nint rig_a2code(int c, int *shift) {\n  int i;\n"
     "  for(i = 0; i < 0x7b; i++) if(a2_key_to_ascii[i][1] == c) return i;\n"
     "  for(i = 0; i < 0x7b; i++) if(a2_key_to_ascii[i][2] == c) { *shift = 1; return i; }\n"
     "  for(i = 0; i < 0x7b; i++) if(a2_key_to_ascii[i][3] == c) { *shift = 2; return i; }\n"
     "  return -1;\n}\n\nvoid adb_init() {"))
