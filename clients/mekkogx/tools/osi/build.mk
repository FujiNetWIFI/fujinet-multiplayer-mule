# tools/osi/build.mk -- M.U.L.E. for the Challenger 1P with the FujiNet card
# (cc65 -t osic1p). From the Makefile: `make osic1p`.
#
#   make -f tools/osi/build.mk            r2r/osic1p/mule.65d (+ mule.map)
#   ... AUTOPLAY=1                        plays by itself (build/osic1p-auto)
#   ... XFLAGS=-D...                      more flags
#
# One program for both of the C1P's screens: the layout (24 x 24, or the
# Series II's 48 x 12) is data the program reads off the disk at the start
# (tools/osi/mklayout.py), as it reads each phase's overlay
# (src/osic1p/bank.c). The strings are src/strings.c's, packed
# (tools/osi/mkstr.py). fujinet-lib (FNLIB_OSI: the osic1p target) is
# needed only by the boot's overlay (the appkeys, the quit): its parts are
# built from its source into that overlay; the stream's open and close are
# src/nstrans_fb.c's own (FB_OWN_OPEN).

CL65 := cl65
SFX := $(if $(filter 1,$(AUTOPLAY)),-auto)
B := build/osic1p$(SFX)
R := r2r/osic1p$(SFX)
G := gen/osic1p
FNLIB_OSI ?= $(HOME)/Workspace/fnlib-osic1p

CFLAGS := -t osic1p -Os -Cl -DPLAT_NETSTREAM -DPLAT_FUJIBUS -DFB_OWN_OPEN -DFB_RBUF=128 \
	-I.. -Isrc -Isrc/platform-specific -Igen -I$(G) -Isrc/osic1p -I$(FNLIB_OSI)/include \
	-DLOBBY_HINT='"A/D SPECIES   SPACE READY   ESC LEAVE"' \
	-DKEYS_HINT='"CTRL-S: SOUND"' -DBACK_KEY_NAME='"RUB OUT"' \
	-DTABLE_HINT='"W/S, SPACE   ESC: QUIT"'
# AUTOPLAY: its turn walker grows the overlays past the window; the offline
# test mode makes room for a larger one (as on the 5200), and the player
# events' texts stay out (str_pevent gives none)
ifeq ($(AUTOPLAY),1)
  CFLAGS += -DMULE_AUTOPLAY -DMULE_NOTEST
  LDFLAGS_OVL := -Wl -D,__OVLSIZE__=0x1B60
  MKSTR_FLAGS := --no-pevents
endif
CFLAGS += $(XFLAGS)
ASFLAGS := -t osic1p --asm-include-dir $(G)
.DEFAULT_GOAL := all

HDRS := $(wildcard src/*.h src/platform-specific/*.h src/osic1p/*.h ../mule_proto.h) gen/config.h $(G)/layout.h
SHARED := $(filter-out src/strings.c src/nstrans_fn.c,$(wildcard src/*.c))
OBJ := $(patsubst %,$(B)/%.o,$(basename $(SHARED))) \
	$(B)/strings.o \
	$(patsubst %,$(B)/%.o,$(basename $(wildcard src/osic1p/*.c src/osic1p/*.s)))

# fujinet-lib's parts the appkeys (and the quit) call, into the boot's overlay
LIBSRC := common/fuji_appkey.c bus/fujiversal/appkey.c bus/fujiversal/fuji_bus_call_portio.c \
	bus/portslip/port_slip.c bus/osic1p/portio.c common/fuji_field.c
LIBOBJ := $(patsubst %,$(B)/fnlib/%.o,$(basename $(notdir $(LIBSRC))))
LIBFLAGS := -t osic1p -O -I$(FNLIB_OSI)/include -I$(FNLIB_OSI)/bus/osic1p \
	-I$(FNLIB_OSI)/bus/fujiversal -I$(FNLIB_OSI)/bus/portslip -I$(FNLIB_OSI)/common \
	--code-name OVERLAY1 --rodata-name OVERLAY1

# The phases are overlays (bank.h's numbers); the grant goes with the
# summary (bank.h: OV_GRANTPH), net.c with the boot (in stream mode it is
# only the appkeys, as on the 5200 and the ZX). The variables of the
# boot, the summary, the grant and production are in their overlays too
# (src/osic1p/bank.c clears them as one comes in; net.c's are the game's).
OV1 := --code-name OVERLAY1 --rodata-name OVERLAY1
$(B)/src/boot.o $(B)/src/teststart.o: SEG = $(OV1) --bss-name OV1BSS
$(B)/src/net.o: SEG = $(OV1)
$(B)/src/status.o $(B)/src/grant.o:  SEG = --code-name OVERLAY2 --rodata-name OVERLAY2 --bss-name OV2BSS
$(B)/src/events.o:                   SEG = --code-name OVERLAY3 --rodata-name OVERLAY3 --bss-name OV3BSS
$(B)/src/auction.o:                  SEG = --code-name OVERLAY4 --rodata-name OVERLAY4
$(B)/src/develop.o:                  SEG = --code-name OVERLAY5 --rodata-name OVERLAY5
# the state, the network's buffers: below the program (mule.cfg's LOWBSS)
$(B)/src/main.o $(B)/src/nsnet.o $(B)/src/nstrans_fb.o: SEG = --bss-name LOWBSS

# the flags in $(B)/mule.flags, rewritten when they change, so the objects
# build again
$(B)/mule.flags: FORCE
	@mkdir -p $(B)
	@echo '$(CFLAGS)' | cmp -s - $@ || echo '$(CFLAGS)' > $@

$(B)/strings.o: $(B)/strings.c $(HDRS)
	$(CL65) -c $(CFLAGS) -o $@ $<
$(B)/%.o: %.c $(HDRS) $(B)/mule.flags tools/osi/build.mk
	@mkdir -p $(dir $@)
	$(CL65) -c $(CFLAGS) $(SEG) -o $@ $<
$(B)/%.o: %.s $(B)/mule.flags $(G)/layout.inc
	@mkdir -p $(dir $@)
	$(CL65) -c $(ASFLAGS) -o $@ $<
$(B)/fnlib/%.o: $(FNLIB_OSI)/common/%.c
	@mkdir -p $(dir $@)
	$(CL65) -c $(LIBFLAGS) -o $@ $<
$(B)/fnlib/%.o: $(FNLIB_OSI)/bus/fujiversal/%.c
	@mkdir -p $(dir $@)
	$(CL65) -c $(LIBFLAGS) -o $@ $<
$(B)/fnlib/%.o: $(FNLIB_OSI)/bus/portslip/%.c
	@mkdir -p $(dir $@)
	$(CL65) -c $(LIBFLAGS) -o $@ $<
$(B)/fnlib/%.o: $(FNLIB_OSI)/bus/osic1p/%.c
	@mkdir -p $(dir $@)
	$(CL65) -c $(LIBFLAGS) -o $@ $<

# the generated: the strings packed, the layouts
$(B)/strings.c: src/strings.c src/mule.h src/platform-specific/input.h tools/osi/mkstr.py $(B)/mule.flags
	@mkdir -p $(B)
	$(CL65) -E $(CFLAGS) -o $(B)/strings.i src/strings.c
	python3 -I tools/osi/mkstr.py $(MKSTR_FLAGS) $(B)/strings.i $@
$(G)/layout.h $(G)/layout.inc $(G)/lay24.bin $(G)/lay48.bin &: tools/osi/mklayout.py
	python3 -I tools/osi/mklayout.py $(G)

$(B)/mule.bin: $(OBJ) $(LIBOBJ) src/osic1p/mule.cfg
	$(CL65) -t osic1p -C src/osic1p/mule.cfg $(LDFLAGS_OVL) -m $(B)/mule.map -Ln $(B)/mule.lbl -o $@ $(OBJ) $(LIBOBJ) osic1p.lib
	python3 -I tools/osi/ovlcheck.py $(B)/mule.map $(B)

$(B)/boot.bin: tools/osi/boot.s tools/osi/boot.cfg
	@mkdir -p $(B)
	ca65 -o $(B)/boot.o tools/osi/boot.s
	ld65 -C tools/osi/boot.cfg -S 0x0E00 -o $@ $(B)/boot.o

all: $(R)/mule.65d

$(R)/mule.65d: $(B)/mule.bin $(B)/boot.bin $(G)/lay24.bin $(G)/lay48.bin tools/osi/mkdisk.py
	@mkdir -p $(R)
	python3 -I tools/osi/mkdisk.py --boot $(B)/boot.bin --program $(B)/mule.bin \
		--map $(B)/mule.map --layouts $(G)/lay24.bin $(G)/lay48.bin -o $@
	cp $(B)/mule.map $(R)/mule.map
	cp $(B)/mule.lbl $(R)/mule.lbl

.PHONY: all FORCE
FORCE:
