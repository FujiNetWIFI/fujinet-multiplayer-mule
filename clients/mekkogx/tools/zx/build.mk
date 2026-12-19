# tools/zx/build.mk -- M.U.L.E. for the ZX Spectrum (48K, 128K, +2, +2A, +3)
# with the FujiNet card (z88dk: zcc +zx with zsdcc). From the Makefile:
# `make zxspectrum`, which makes the art and fujinet-lib first and runs this
# in the defoogi container unless z88dk is installed (tools/z80/z88dk).
#
#   make -f tools/zx/build.mk              r2r/zxspectrum/mule.tap (+ mule.map)
#   ... AUTOPLAY=1                         plays by itself (build/zxspectrum-auto)
#   ... XFLAGS=-D...                       more flags
#
# The screen is the Adam's (src/tms9918/gfx.c) on the Spectrum's own
# (src/zxspectrum/vram_zx.h); the rest is src/zxspectrum. The memory map is
# src/zxspectrum/mule.asm: the phases' overlay window and the state low
# (5B00h-7FFFh), the program at 8000h, its variables after it; the
# overlays, the art and the strings go on the tape after the program, into
# the card's RAM (tools/zx/mktap.py, src/zxspectrum/bank.c).

ZCC := zcc
SFX := $(if $(filter 1,$(AUTOPLAY)),-auto)
B := build/zxspectrum$(SFX)
R := r2r/zxspectrum$(SFX)
G := gen/zxspectrum
FNLIB := build/fnlib-zx

TARGET := +zx
CFLAGS := $(TARGET) -compiler=sdcc -SO3 -DPLAT_NETSTREAM \
	-I.. -Isrc -Isrc/platform-specific -Igen -Isrc/tms9918 -Isrc/zxspectrum -I$(FNLIB)/include \
	-DKEY_END_NAME='"\"ENTER\""' -DLEAVE_KEY_NAME='"\"BREAK\""' -DQUIT_HINT='"\"BREAK: QUIT\""' \
	-DLOBBY_HINT='"\"<- -> SPECIES  SPACE READY  BREAK LEAVE\""' -DKEYS_HINT='"\"SYMBOL SHIFT + S: SOUND\""'
ifeq ($(AUTOPLAY),1)
  CFLAGS += -DMULE_AUTOPLAY -Ca-DMULE_AUTOPLAY
endif
CFLAGS += $(XFLAGS)
LDFLAGS := $(TARGET) -compiler=sdcc -m \
	-pragma-define:CRT_ORG_CODE=0x8000 \
	-pragma-define:REGISTER_SP=0xFDFC -pragma-define:CRT_DISABLELOADER=1 \
	-pragma-define:CRT_ENABLE_STDIO=0 -pragma-define:CLIB_FOPEN_MAX=0 \
	-pragma-define:CLIB_OPEN_MAX=0 -pragma-define:CRT_ENABLE_EIDI=1 \
	-pragma-define:CRT_INITIALIZE_BSS=1 -pragma-redirect:fputc_cons=l_ret
.DEFAULT_GOAL := all
HDRS := $(wildcard src/*.h src/platform-specific/*.h src/tms9918/*.h src/zxspectrum/*.h ../mule_proto.h) gen/config.h

SRC := $(wildcard src/*.c) src/tms9918/gfx.c src/tms9918/plotcell.asm $(G)/gfx.c \
	src/zxspectrum/mule.asm src/zxspectrum/zxboot.asm src/zxspectrum/isr.asm \
	src/zxspectrum/keys.asm src/zxspectrum/spr.asm src/zxspectrum/zxcell.asm src/zxspectrum/zxdraw.asm src/zxspectrum/sprman.asm src/zxspectrum/zxsnd.asm \
	src/zxspectrum/input.c src/zxspectrum/plat.c src/zxspectrum/bank.c \
	src/zxspectrum/sound.c src/zxspectrum/nstrans.c
OBJ := $(patsubst %,$(B)/%.o,$(basename $(SRC)))

# The phases are overlays (bank.h's numbers), the strings and the art blobs
# of their own: each a section of its own (mule.asm orgs them).
# (an AUTOPLAY build's phases need a larger window: boot.c's and strings.c's
# buffers go above with the other variables, src/zxspectrum/mule.asm)
LO := $(if $(filter 1,$(AUTOPLAY)),,--bssseg=BSSLO)
$(B)/src/boot.o:                      SEG = --codeseg=OV1 --constseg=OV1 $(LO)
$(B)/src/teststart.o:                 SEG = --codeseg=OV1 --constseg=OV1
# (net.c is only the appkeys in stream mode, which only boot.c calls: as on
# the 5200)
$(B)/src/net.o:                       SEG = --codeseg=OV1 --constseg=OV1
# the state and the network's buffers: low (mule.asm's BSSLO)
$(B)/src/main.o $(B)/src/nsnet.o $(B)/src/text.o $(B)/src/zxspectrum/nstrans.o: SEG = --bssseg=BSSLO
$(B)/src/status.o:                    SEG = --codeseg=OV2 --constseg=OV2
$(B)/src/grant.o $(B)/src/events.o:   SEG = --codeseg=OV3 --constseg=OV3
$(B)/src/auction.o:                   SEG = --codeseg=OV4 --constseg=OV4
$(B)/src/develop.o:                   SEG = --codeseg=OV5 --constseg=OV5
$(B)/src/strings.o:                   SEG = --constseg=STR $(LO)
$(B)/$(G)/gfx.o:                      SEG = --constseg=ART

# the flags in build/zxspectrum/mule.flags, rewritten when they change, so
# the objects build again
$(B)/mule.flags: FORCE
	@mkdir -p $(B)
	@echo '$(CFLAGS)' | cmp -s - $@ || echo '$(CFLAGS)' > $@
$(B)/%.o: %.c $(HDRS) $(B)/mule.flags tools/zx/build.mk
	@mkdir -p $(dir $@)
	$(ZCC) $(CFLAGS) $(SEG) -c -o $@ $<
$(B)/%.o: %.asm $(B)/mule.flags
	@mkdir -p $(dir $@)
	$(ZCC) $(CFLAGS) -c -o $@ $<

$(B)/mule.bin: $(OBJ) $(FNLIB)/fujinet-zxspectrum.lib
	$(ZCC) $(LDFLAGS) -o $@ $(OBJ) -L$(FNLIB) -lfujinet-zxspectrum

all: $(R)/mule.tap

$(R)/mule.tap: $(B)/mule.bin tools/zx/mktap.py
	@mkdir -p $(R)
	python3 tools/zx/mktap.py $(B) mule $@
	cp $(B)/mule.map $(R)/mule.map

.PHONY: all FORCE
FORCE:
