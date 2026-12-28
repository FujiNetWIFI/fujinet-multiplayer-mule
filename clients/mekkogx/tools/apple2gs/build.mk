# build.mk -- MULEGS, the Apple IIgs's program on the Apple II's disk (cc65
# and ca65, in the defoogi container: the Makefile's apple2/disk-post runs
# it). The game and the link to the server are the Apple II's; the screen,
# the clock and the sound are src/apple2gs. Memory: src/apple2gs/mulegs.cfg.

# AUTOPLAY=1: the build that plays its own seat (tools/gsrig/autodisk.sh).
B      := build/apple2gs$(if $(AUTOPLAY),-auto)
G      := gen/apple2gs
# (fujinet-lib: the Makefile hands over its FNINC, FNDIR and FNLIB)
PYTHON ?= python3
ATR    ?= $(wildcard mule.atr)

CFLAGS := -t apple2 -Os -Cl --cpu 65C02 -DUSING_FUJINET_LIB=1 -DAPPLE2GS -DPLAT_NETSTREAM \
	-I src -I src/platform-specific -I src/apple2gs -I .. -I gen -I $(FNINC) $(if $(AUTOPLAY),-DMULE_AUTOPLAY) $(XFLAGS)

SRC_C := $(filter-out $(if $(AUTOPLAY),,src/autoplay.c) src/nstrans_fb.c,$(wildcard src/*.c)) \
	src/apple2/input.c src/apple2gs/plat.c src/apple2gs/gfx.c src/apple2gs/bank.c
SRC_S := src/apple2gs/engine.s src/apple2gs/gslow.s src/apple2gs/fast.s src/apple2gs/snd.s $(G)/gsart.s $(G)/gssnd.s
HDR   := $(wildcard src/*.h src/platform-specific/*.h src/apple2gs/*.h ../*.h) gen/config.h
OBJ   := $(patsubst %,$(B)/%.o,$(SRC_C) $(SRC_S))

all: $(B)/mulegs $(B)/mule.icn

$(G)/gsart.h: tools/mkgfx_shr.py tools/mkgfx_dos.py tools/mkgfx_hgr.py $(ATR)
	@mkdir -p $(G)
	$(PYTHON) tools/mkgfx_shr.py $(if $(ATR),--atr "$(ATR)") $@

$(G)/gsart.s: $(G)/gsart.h tools/apple2gs/mkart.py
	$(PYTHON) tools/apple2gs/mkart.py $< $@

$(G)/gssnd.s: tools/apple2gs/mksnd.py
	@mkdir -p $(G)
	$(PYTHON) tools/apple2gs/mksnd.py $@

# where the code goes: three phases take turns in the window, two modules
# are in the language card
$(B)/src/boot.c.o $(B)/src/teststart.c.o: SEG := --code-name OVERLAY1 --rodata-name OVERLAY1
$(B)/src/auction.c.o: SEG := --code-name OVERLAY4 --rodata-name OVERLAY4
$(B)/src/develop.c.o: SEG := --code-name OVERLAY5 --rodata-name OVERLAY5
$(B)/src/fx.c.o $(B)/src/apple2/input.c.o: SEG := --code-name LC

$(B)/%.c.o: %.c $(HDR) tools/apple2gs/build.mk
	@mkdir -p $(dir $@)
	cl65 $(CFLAGS) $(SEG) -c -o $@ $<

$(B)/%.s.o: %.s src/apple2gs/gs.inc
	@mkdir -p $(dir $@)
	ca65 -g -t apple2 -I src/apple2gs -o $@ $<

$(B)/link.bin: $(OBJ) src/apple2gs/mulegs.cfg
	cl65 -t apple2 -C src/apple2gs/mulegs.cfg -vm -Ln $(B)/link.lbl -m $(B)/link.map -o $@ $(OBJ) \
	  --lib-path $(FNDIR) $(FNLIB)
	@grep -A40 '^Segment list' $(B)/link.map | grep -E '^(B1|OVERLAY|LOWCODE|DATA|CODE|RODATA|B0ART|ONCE|LC|BSS)' | awk '{printf "  %-8s %s-%s %s\n", $$1, $$2, $$3, $$4}'

$(B)/mulegs: $(B)/link.bin tools/apple2gs/pack.py
	$(PYTHON) tools/apple2gs/pack.py $@ $(B)/link.bin

# the picture GS/OS's Finder shows for MULE.SYSTEM
$(B)/mule.icn: gfx/finder-icon.txt tools/apple2gs/mkicon.py
	@mkdir -p $(B)
	$(PYTHON) tools/apple2gs/mkicon.py gfx/finder-icon.txt $@

.PHONY: all
