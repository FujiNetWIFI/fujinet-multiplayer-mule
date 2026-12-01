#!/usr/bin/env python3
"""a52sim.py -- drive the Atari 5200 build in MAME from a scenario.

usage: a52sim.py CART.a52 MAPFILE SCENARIO OUTDIR

Runs the image in MAME's 5200 on the FujiNet 5200 cartridge (MAME with
fujinet-firmware's pico/atari-5200/emu grafted in, ~/Workspace/mame-a5200:
its "fujinet" cart slot; no window, as fast as it goes; MAME's own
settings go to OUTDIR/cfg). A claimed image is served from power-on, so
the console's BIOS hands straight over to it. Then it waits for the game's
title (frame_count starts counting) and plays the scenario, one command a
line; times are in frames of the game's clock:

    test PHASE [ARG [PEVENT]]   offline test mode (src/test.c): phase number,
                                colony event / auction stage / seat, player event
    wait N                      let N frames pass
    snap NAME                   save OUTDIR/NAME.png
    hold DIRS                   hold directions: any of u d l r (or 'none')
    press                       tap the button
    key CHAR|NUM                type a key (RETURN = 13, ESC = 27)
    peek SYMBOL [N]             print N bytes at a symbol (from the map)
    pc N                        print the CPU's PC for N frames, then quit
    trace FILE | trace off      log every instruction to OUTDIR/FILE (slow)
    dump FROM TO FILE           save memory (hex addresses) to OUTDIR/FILE
    poke SYMBOL[+OFFSET] VALUE
    watch N SYMBOL[+OFFSET]...  for N frames (under 32768), print the game frame and a byte at
                                each symbol whenever one of them changes (WATCH)
    pad DIRS|1|2|start|pause|reset|star|hash|k0-k9|none   the real stick,
                                buttons and keypad (MAME's ports), not the
                                test hook
    guard                       from power-on, report (GUARD) every read of
                                the mailbox's hotspots ($B500-$B7FF) not made
                                by the lib's fn_tx / fn_regwr / hand-over,
                                and of the bank switch ($BFC0-$BFFF) not made
                                by the crt0's RAM stub (a52_bank) or the BIOS
                                (the ranges from the map); GUARDS counts them
                                at the end
    wcount N SYMBOL             for N frames, count the stores to SYMBOL (inp_dir:
                                the main loop's passes): WCOUNT stores frames

The input goes through the game's test hook (inp_hook in input.c) but for
pad, the addresses come from the linker map. A52WAV=out.wav records the
sound. Only the offline test mode runs here: the cartridge is pointed at a
port nothing listens on (FUJINET_TCP), so no fujinet-pc is needed or
disturbed. For a live game, FUJINET_TCP=host:port names a private
fujinet-pc's BoIP and A52SIM_THROTTLE=1 runs MAME in real time (and the
cart's transactions off the CPU's thread, as on the cart).
A52SIM_SYSTEM=a5200a is the 2-port console.

The real cart (fujinet-firmware before the O(1) switch) is slow to switch
a Super Cart's bank: core1 rebuilds its page table (about a microsecond)
and serves nothing meanwhile, so a cart read in the next cycle or two gets
the byte it drove last. MAME switches at once; here taps do what the cart
does: after a read (or write) of $BFC0-$BFFF changes the bank, cart reads
in the next A52SIM_CARTLAG bus cycles (default 2; 0 = MAME's own) return
that byte. CARTLAG prints how many did.
"""
import os
import re
import subprocess
import sys

MAME = os.environ.get("MAME", os.path.expanduser("~/Workspace/mame-a5200"))
ROMS = os.environ.get("ROMS", os.path.expanduser("~/Workspace/mame/roms"))
SECS = int(os.environ.get("A52SIM_SECONDS", "600"))   # a run's limit, in the console's seconds


def code_ranges(mapfile, mods, segnames=("CODE", "STARTUP", "HICODE")):
    """(start, end) of the named modules' code, from the map's module list
    (or of their pieces of segnames: BANKSW's at its run address)."""
    text = open(mapfile).read()
    segs = {}
    part = re.search(r"Segment list:\s*\n-+\s*\n(.*?)\n\n", text, re.S).group(1)
    for line in part.splitlines():
        p = line.split()
        if len(p) >= 4 and re.fullmatch(r"[0-9A-Fa-f]{6}", p[1]):
            segs[p[0]] = int(p[1], 16)
    out, cur = [], None
    part = re.search(r"Modules list:\s*\n-+\s*\n(.*?)\n\n", text, re.S).group(1)
    for line in part.splitlines():
        if not line.startswith(" "):
            cur = re.sub(r".*[/(]", "", line.strip().rstrip(":")).rstrip(")")
            continue
        m = re.match(r"\s+(\w+)\s+Offs=([0-9A-Fa-f]+)\s+Size=([0-9A-Fa-f]+)", line)
        if m and cur in mods and m.group(1) in segnames and m.group(1) in segs:
            a = segs[m.group(1)] + int(m.group(2), 16)
            out.append((a, a + int(m.group(3), 16) + 3))    # (the PC runs ahead)
    return out


def symbols(mapfile):
    syms = {}
    text = open(mapfile).read()
    part = text.split("Exports list by name:")[1].split("Exports list by value:")[0]
    for name, addr in re.findall(r"(\S+)\s+([0-9A-F]{6})\s+\S+", part):
        syms[name] = int(addr, 16)
    return syms


DIRBITS = {"d": 1, "r": 2, "u": 4, "l": 8}


def main():
    disk, mapfile, scen, out = sys.argv[1:5]
    out = os.path.abspath(out)
    os.makedirs(out, exist_ok=True)
    syms = symbols(mapfile)
    def sym(n):                     # NAME, or NAME+OFFSET[+OFFSET...]
        n, *off = n.split("+")
        return (syms["_" + n] if "_" + n in syms else syms[n]) + sum(int(x, 0) for x in off)
    steps = []
    guard = False
    for line in open(scen):
        line = line.split("#")[0].strip()
        if not line:
            continue
        w = line.split()
        c = w[0]
        if c == "test":
            args = [int(x) for x in w[1:]] + [0, 0, 0]
            steps.append(("test", sym("test_hook"), args[0] + 1, args[1], args[2]))
        elif c == "wait":
            steps.append(("wait", int(w[1])))
        elif c == "snap":
            steps.append(("snap", w[1]))
        elif c == "hold":
            bits = 0 if w[1] == "none" else sum(DIRBITS[ch] for ch in w[1])
            steps.append(("poke", sym("inp_hook"), 1))
            steps.append(("poke", sym("inp_hook_dir"), bits))
        elif c == "press":
            steps.append(("poke", sym("inp_hook"), 1))
            steps.append(("poke", sym("inp_hook_btn"), 1))
            steps.append(("wait", 3))
            steps.append(("poke", sym("inp_hook_btn"), 0))
        elif c == "key":
            k = int(w[1]) if w[1].isdigit() and len(w[1]) > 1 else ord(w[1][0])
            steps.append(("poke", sym("inp_hook"), 1))
            steps.append(("poke", sym("inp_hook_key"), k))
            steps.append(("wait", 2))
        elif c == "peek":
            steps.append(("peek", w[1], sym(w[1]), int(w[2]) if len(w) > 2 else 1))
        elif c == "dump":
            steps.append(("dump", int(w[1], 16), int(w[2], 16), w[3]))
        elif c == "trace":
            steps.append(("trace", w[1]))
        elif c == "type":
            steps.append(("type", line.split(None, 1)[1].replace("\\n", "\n").replace("\\s", " ")))
        elif c == "pc":
            steps.append(("pc", int(w[1]) if len(w) > 1 else 1))
        elif c == "poke":
            steps.append(("poke", sym(w[1]), int(w[2], 0)))
        elif c == "pad":
            steps.append(("pad", w[1]))
        elif c == "guard":
            guard = True
        elif c == "wcount":
            steps.append(("wcount", int(w[1]), sym(w[2])))
        elif c == "watch":
            steps.append(("watch", int(w[1]), [sym(x) for x in w[2:]]))
        else:
            sys.exit("unknown command: " + line)

    lua = ["local steps = {"]
    for s in steps:
        if s[0] == "poke":
            lua.append('{"poke", %d, %d},' % (s[1], s[2]))
        elif s[0] == "wait":
            lua.append('{"wait", %d},' % s[1])
        elif s[0] == "snap":
            lua.append('{"snap", "%s"},' % s[1])
        elif s[0] == "peek":
            lua.append('{"peek", "%s", %d, %d},' % (s[1], s[2], s[3]))
        elif s[0] == "pc":
            lua.append('{"pc", %d},' % s[1])
        elif s[0] == "pad":
            lua.append('{"pad", "%s"},' % s[1])
        elif s[0] == "wcount":
            lua.append('{"wcount", %d, %d},' % (s[1], s[2]))
        elif s[0] == "watch":
            lua.append('{"watch", %d, {%s}},' % (s[1], ", ".join(str(a) for a in s[2])))
        elif s[0] == "dump":
            lua.append('{"dump", %d, %d, "%s"},' % (s[1], s[2], os.path.join(out, s[3])))
        elif s[0] == "type":
            lua.append('{"type", %s},' % ('"' + s[1].replace('"', '\\"').replace("\n", "\\n") + '"'))
        elif s[0] == "trace":
            f = "off" if s[1] == "off" else os.path.join(out, s[1])
            lua.append('{"trace", "%s"},' % f)
        elif s[0] == "test":
            lua.append('{"test", %d, %d, %d, %d},' % s[1:])
    lua.append("}")
    def lua_ranges(rs):
        return "{" + ", ".join("{%d, %d}" % r for r in rs) + "}"
    if guard:
        lua.append("local guard_hot = " + lua_ranges(code_ranges(mapfile, ("fuji_atari5200_go.o",))))
        # (and the BIOS, which reads the header at power-on)
        lua.append("local guard_sw = " + lua_ranges(code_ranges(mapfile, ("crt0.o",), ("BANKSW",)) + [(0xF800, 0xFFFF)]))
    else:
        lua.append("local guard_hot = nil")
    lua.append("local cartlag = %d" % int(os.environ.get("A52SIM_CARTLAG", "2")))
    lua.append("""
local fc = %d
local out = "%s"
local mem = manager.machine.devices[":maincpu"].spaces["program"]
local started = false
local i = 1
local wait_until = nil
local last_fc = 0
local frames = 0
local pcdump = 0
local asked = false
local watch_until = nil
local watch_last = ""
-- MAME's 5200 ports: the analog stick (its value: 0 or $E4 pushed), the
-- two buttons, the keypad
local ports = manager.machine.ioport.ports
local function field(port, name)
  local p = ports[port]
  return p and p.fields[name]
end
local padnames = { u = { ":analog_1", "AD Stick Y", 0x00 }, d = { ":analog_1", "AD Stick Y", 0xE4 },
                   l = { ":analog_0", "AD Stick X", 0x00 }, r = { ":analog_0", "AD Stick X", 0xE4 },
                   ["1"] = { ":djoy_b", "P1 Button 1", 1 }, ["2"] = { ":djoy_b", "P1 Button 2", 1 },
                   start = { ":keypad.3", "Start", 1 }, pause = { ":keypad.2", "Pause", 1 },
                   reset = { ":keypad.1", "Reset", 1 }, star = { ":keypad.0", "[*]", 1 },
                   hash = { ":keypad.0", "[#]", 1 }, k0 = { ":keypad.0", "[0]", 1 },
                   k1 = { ":keypad.3", "[1]", 1 }, k2 = { ":keypad.3", "[2]", 1 },
                   k3 = { ":keypad.3", "[3]", 1 }, k4 = { ":keypad.2", "[4]", 1 },
                   k5 = { ":keypad.2", "[5]", 1 }, k6 = { ":keypad.2", "[6]", 1 },
                   k7 = { ":keypad.1", "[7]", 1 }, k8 = { ":keypad.1", "[8]", 1 },
                   k9 = { ":keypad.1", "[9]", 1 } }
local padheld = {}
local function pad(spec)
  for _, f in pairs(padheld) do f:clear_value() end
  padheld = {}
  if spec == "none" then return end
  local keys = {}
  if padnames[spec] ~= nil then keys = { spec }
  else for ch in spec:gmatch(".") do keys[#keys + 1] = ch end end
  for _, k in ipairs(keys) do
    local n = padnames[k]
    local f = n and field(n[1], n[2])
    if f ~= nil then f:set_value(n[3]); padheld[#padheld + 1] = f
    else print("PAD no field " .. k) end
  end
end
-- the guard: reads of the hotspots and the switch from anywhere else
local function guard_tap(lo, hi, ok, what)
  local cpu = manager.machine.devices[":maincpu"]
  _G.__guards = _G.__guards or 0
  return mem:install_read_tap(lo, hi, "guard" .. what, function(off, data)
    local pc = cpu.state["PC"].value
    for _, r in ipairs(ok) do
      if pc >= r[1] and pc <= r[2] then return end
    end
    _G.__guards = _G.__guards + 1
    if _G.__guards <= 40 then
      print(string.format("GUARD %%s read $%%04X from PC $%%04X", what, off, pc))
    end
  end)
end
-- the real cart's slow bank switch (see the top of a52sim.py): it tracks
-- the bank as a52map_sc_bank() does, four banks, bank 3 at power-on. The
-- 6502 is on the bus every cycle, so the taps count cycles; ANTIC's DMA
-- reads count too (the time passes all the same).
if cartlag > 0 and _G.__lagtaps == nil then
  local bank, owed, held = 3, 0, 0xFF
  _G.__lagged = 0
  local function switch(off)
    local o, nb = off - 0x4000, 3
    if (o & 0x20) == 0 then
      if (o & 0x10) ~= 0 then nb = (bank & 0x0C) | ((o & 0x0C) >> 2)
      else nb = (bank & 0x03) | (o & 0x0C) end
      nb = nb & 3
    end
    if nb ~= bank then bank = nb; owed = cartlag end
  end
  _G.__lagtaps = {
    mem:install_read_tap(0x0000, 0xFFFF, "cartlag", function(off, data)
      if owed > 0 then
        owed = owed - 1
        if off >= 0x4000 and off < 0xC000 then
          _G.__lagged = _G.__lagged + 1
          return held                       -- what the cart still drives
        end
        return
      end
      if off >= 0x4000 and off < 0xC000 then
        held = data
        if off >= 0xBFC0 then switch(off) end
      end
    end),
    -- (no R/W on the edge: a store there is a read to the cart)
    mem:install_write_tap(0x0000, 0xFFFF, "cartlagw", function(off, data)
      if owed > 0 then owed = owed - 1
      elseif off >= 0xBFC0 and off < 0xC000 then switch(off) end
    end) }
end
if guard_hot ~= nil and _G.__gtaps == nil then
  _G.__gtaps = { guard_tap(0xB500, 0xB7FF, guard_hot, "hotspot"),
                 guard_tap(0xBFC0, 0xBFFF, guard_sw, "switch") }
end
if _G.__a52sim then return end
_G.__a52sim = emu.add_machine_frame_notifier(function()
  frames = frames + 1
  if frames > 60 * %d then manager.machine:exit() end
  if pcdump > 0 then
    print(string.format("PC %%04X", manager.machine.devices[":maincpu"].state["PC"].value))
    pcdump = pcdump - 1
    if pcdump == 0 then manager.machine:exit() end
    return
  end
  local now = mem:read_u16(fc)
  if not started then
    -- until the game has started: the first step may be the test hook,
    -- poked every frame until the game answers $A5
    local s = steps[1]
    if s ~= nil and s[1] == "test" then
      local h0 = mem:read_u8(s[2])
      if h0 == 0xA5 and asked then started = true; i = 2
      elseif not asked and h0 == 0x3C and mem:read_u8(s[2] + 1) == 0xC3 then
        -- the title is up (never before: the image is still loading)
        mem:write_u8(s[2] + 1, s[3]); mem:write_u8(s[2] + 2, s[4])
        mem:write_u8(s[2] + 3, s[5]); mem:write_u8(s[2], 0x5A)
        asked = true
        return
      else return end
    elseif frames > 60 * 25 then started = true
    else return end
  end
  while i <= #steps do
    local s = steps[i]
    if s[1] == "wait" then
      if wait_until == nil then wait_until = now + s[2] end
      if ((now - wait_until) & 0xFFFF) < 0x8000 then wait_until = nil; i = i + 1 else return end
    elseif s[1] == "poke" then
      mem:write_u8(s[2], s[3]); i = i + 1
    elseif s[1] == "snap" then
      manager.machine.video:snapshot()
      print("SNAP " .. s[2] .. " game frame " .. now .. " mame frame " .. frames)
      local f = io.open(out .. "/snaps.txt", "a"); f:write(s[2] .. "\\n"); f:close()
      i = i + 1
      return
    elseif s[1] == "dump" then
      local f = io.open(s[4], "wb")
      for a = s[2], s[3] do f:write(string.char(mem:read_u8(a))) end
      f:close(); i = i + 1
    elseif s[1] == "type" then
      manager.machine.natkeyboard:post(s[2]); i = i + 1
    elseif s[1] == "trace" then
      if s[2] == "off" then manager.machine.debugger:command("trace off")
      else manager.machine.debugger:command("trace " .. s[2] .. ",0,noloop") end
      i = i + 1
    elseif s[1] == "pc" then
      pcdump = s[2]; i = i + 1; return
    elseif s[1] == "pad" then
      pad(s[2]); i = i + 1
    elseif s[1] == "wcount" then
      if watch_until == nil then
        watch_until = now + s[2]
        _G.__wc = 0
        _G.__wtap = mem:install_write_tap(s[3], s[3], "wc", function() _G.__wc = _G.__wc + 1 end)
      end
      if ((now - watch_until) & 0xFFFF) < 0x8000 then
        print(string.format("WCOUNT %%d stores %%d frames", _G.__wc, s[2]))
        _G.__wtap:remove(); _G.__wtap = nil
        watch_until = nil; i = i + 1
      else return end
    elseif s[1] == "watch" then
      if watch_until == nil then watch_until = now + s[2]; watch_last = "" end
      local t = {}
      for _, a in ipairs(s[3]) do t[#t + 1] = string.format("%%d", mem:read_u8(a)) end
      local v = table.concat(t, " ")
      if v ~= watch_last then print("WATCH " .. now .. " " .. v); watch_last = v end
      if ((now - watch_until) & 0xFFFF) < 0x8000 then watch_until = nil; i = i + 1 else return end
    elseif s[1] == "peek" then
      local t = {}
      for k = 0, s[4] - 1 do t[#t + 1] = string.format("%%02X", mem:read_u8(s[3] + k)) end
      print("PEEK " .. s[2] .. " " .. table.concat(t, " ") .. "  (mame frame " .. frames .. ")")
      i = i + 1
    end
  end
  if _G.__guards ~= nil then print("GUARDS " .. _G.__guards) end
  if _G.__lagged ~= nil then print("CARTLAG " .. _G.__lagged .. " stale reads") end
  manager.machine:exit()
end)
""" % (sym("frame_count"), out, SECS))
    luafile = os.path.join(out, "scenario.lua")
    open(luafile, "w").write("\n".join(lua))
    snapdir = os.path.join(out, "raw")
    subprocess.run(["rm", "-rf", snapdir, os.path.join(out, "snaps.txt")])
    cfg = os.path.join(out, "cfg")
    system = os.environ.get("A52SIM_SYSTEM", "a5200")
    cmd = ["./a5200", system, "-rompath", ROMS, "-cartslot", "fujinet", "-cart", os.path.abspath(disk),
           "-video", "none", "-sound", "none", "-nothrottle", "-snapshot_directory", snapdir,
           "-cfg_directory", cfg, "-nvram_directory", cfg,
           "-autoboot_script", luafile, "-skip_gameinfo"]
    if os.environ.get("A52SIM_THROTTLE"):  # real time (a live server's clock)
        cmd.remove("-nothrottle")
    if any(x[0] == "trace" for x in steps):
        cmd[2:2] = ["-debug", "-debugger", "none"]
    if os.environ.get("A52WAV"):        # record the sound: A52WAV=out.wav
        i = cmd.index("-sound")
        cmd[i + 1] = "auto"
        cmd += ["-wavwrite", os.path.abspath(os.environ["A52WAV"])]
    env = dict(os.environ)
    env.setdefault("FUJINET_TCP", "127.0.0.1:1")
    env.setdefault("SDL_VIDEODRIVER", "dummy")
    r = subprocess.run(cmd, cwd=MAME, capture_output=True, text=True, timeout=SECS + 300, env=env)
    for line in r.stdout.splitlines():
        if line.startswith(("PEEK", "SNAP", "PC ", "PAD", "WATCH", "WCOUNT", "GUARD", "CARTLAG", "[LUA")):
            print(line)
    if r.returncode:
        print(r.stdout[-2000:], r.stderr[-2000:])
    names = []
    if os.path.exists(os.path.join(out, "snaps.txt")):
        names = open(os.path.join(out, "snaps.txt")).read().split()
    sd = os.path.join(snapdir, system)
    shots = sorted(os.listdir(sd)) if os.path.isdir(sd) else []
    for n, f in zip(names, shots):
        os.replace(os.path.join(sd, f), os.path.join(out, n + ".png"))
        print(os.path.join(out, n + ".png"))


if __name__ == "__main__":
    main()
