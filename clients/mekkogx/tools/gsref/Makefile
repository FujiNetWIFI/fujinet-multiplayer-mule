# The Apple IIgs's reference pictures, on the host: see gsref.c.
#   make -C tools/gsref shots        build/gsref/shots/*.png, every scene
MX   := ../..
OUT  := $(MX)/build/gsref
ART  := $(MX)/gen/apple2gs/gsart.h
ATR  ?= $(wildcard $(MX)/mule.atr)
SRC  := $(addprefix $(MX)/src/,main.c test.c teststart.c text.c strings.c map.c fx.c status.c grant.c events.c auction.c develop.c)
CC   := gcc

all: $(OUT)/gsref

$(ART): $(MX)/tools/mkgfx_shr.py $(MX)/tools/mkgfx_dos.py $(MX)/tools/mkgfx_hgr.py
	python3 $(MX)/tools/mkgfx_shr.py $(if $(ATR),--atr "$(ATR)") $@

$(OUT)/gsref: gsref.c $(ART) $(SRC) $(wildcard $(MX)/src/*.h $(MX)/src/platform-specific/*.h)
	@mkdir -p $(OUT)
	$(CC) -O1 -g -w -funsigned-char -fpack-struct -Dmain=game_main -c -o $(OUT)/main.o -I$(MX)/src \
	  -I$(MX)/src/platform-specific -I$(MX)/.. $(MX)/src/main.c
	$(CC) -O1 -g -w -funsigned-char -fpack-struct -I$(MX)/src -I$(MX)/src/platform-specific -I$(MX)/.. \
	  -I$(MX)/gen/apple2gs -o $@ gsref.c $(OUT)/main.o $(filter-out %/main.c,$(SRC)) stubs.c

# (scenes/ has this machine's own version of a scene, and more of them)
shots: $(OUT)/gsref
	@mkdir -p $(OUT)/shots
	for s in $(MX)/../../screenshots/scenes/*.scen scenes/*.scen; do $(OUT)/gsref $$s $(OUT)/shots || exit 1; done
	python3 gs2png.py $(OUT)/shots/*.gs

.PHONY: all shots
