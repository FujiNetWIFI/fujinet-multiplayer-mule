/*
 * bank.c -- src/platform-specific/bank.h on the Challenger 1P: the screen
 * layout and the phases' overlays come off the game's disk, read through
 * the 610's floppy (src/osic1p/track.s) as the boot track reads the
 * program. tools/osi/mkdisk.py puts each on whole tracks after the
 * program, a sector of 7 pages a track, and writes where into disk_at
 * below ("MOVL", then its first track and its pages, for each).
 *
 * An overlay goes into the window at the top of RAM (src/osic1p/mule.cfg);
 * the boot's, the summary's and production's have their variables after
 * them (OV1BSS-OV3BSS), cleared as one comes in.
 * A layout goes into LAYOUT, below the program. What the network has going is
 * finished first: the pipe and the floppy are the one card's.
 */
#include <string.h>
#include "mule.h"
#include "bank.h"
#include "osi.h"
#include "layout.h"
#include "nstrans.h"

#define DISK_LAY24 0
#define DISK_LAY48 1
#define DISK_OVL1  2            /* OV_BOOT's; OV_n is DISK_OVL1 + n - 1 */
#define DISK_ITEMS 7
#define SECTOR_PAGES 7          /* (tools/osi/mkdisk.py: a track a turn) */
#define TRIES 4

extern uint8_t _LOWBSS_RUN__[], _LOWBSS_SIZE__[];
extern uint8_t _OVL1_START__[];
extern uint8_t _OV1BSS_RUN__[], _OV1BSS_SIZE__[];
extern uint8_t _OV2BSS_RUN__[], _OV2BSS_SIZE__[];
extern uint8_t _OV3BSS_RUN__[], _OV3BSS_SIZE__[];
static uint8_t *const ovl_bss[3] = { _OV1BSS_RUN__, _OV2BSS_RUN__, _OV3BSS_RUN__ };
static uint8_t *const ovl_bss_n[3] = { _OV1BSS_SIZE__, _OV2BSS_SIZE__, _OV3BSS_SIZE__ };

#pragma data-name (push, "OVLTAB")
static uint8_t disk_at[4 + 2 * DISK_ITEMS] = { 'M', 'O', 'V', 'L' };
#pragma data-name (pop)

static uint8_t current;

/* A raw message, on the screen as it was left: no layout yet, maybe. */
static void say(const char *text)
{
    uint8_t *cell = (uint8_t *)0xD285;
    while (*text)
        *cell++ = (uint8_t)*text++;
}

/* Item i of the disk to dest: 0 when it read. */
static uint8_t read_item(uint8_t item, uint8_t *dest)
{
    uint8_t track = disk_at[4 + 2 * item], left = disk_at[5 + 2 * item], tries = 0;
    if (!track)
        return 1;
    while (left) {
        trk_dest = dest;
        trk_skip = 0;
        trk_pages = left > SECTOR_PAGES ? SECTOR_PAGES : left;
        if (trk_read(track)) {
            if (++tries == TRIES)
                break;
            trk_home();
            continue;
        }
        dest += trk_pages * 256;
        left -= trk_pages;
        ++track;
        tries = 0;
    }
    trk_off();
    osi_clock();
    return left;
}

#if LAY_SIZE > LAY_ROOM
#error "the layout outgrew LAYOUT (src/osic1p/mule.cfg)"
#endif

/* (LOWBSS is cleared first, and again after the layout is read: the read
 * takes whole pages, past the layout's end) */
static void stop(void)
{
    say("DISK ERROR");
    for (;;)
        ;
}

/* The boot's overlay first: the start's code is in it (the card's
 * settings, plat_init's), which says which layout to read. */
const char *bank_init(void)
{
    memset(_LOWBSS_RUN__, 0, (uint16_t)_LOWBSS_SIZE__);
    trk_home();
    bank_overlay(OV_BOOT);
    if (current != OV_BOOT)
        stop();
    osi_prefs = osi_card_info();
    if (read_item(osi_prefs & PREF_48X12 ? DISK_LAY48 : DISK_LAY24, (uint8_t *)&lay))
        stop();
    memset(_LOWBSS_RUN__, 0, (uint16_t)_LOWBSS_SIZE__);
    return 0;
}

void bank_overlay(uint8_t ovl)
{
    if (ovl == current || ovl == OV_NONE)
        return;
    nt_quiesce();
    current = OV_NONE;              /* (half read: none of it is there) */
    if (read_item(DISK_OVL1 + ovl - 1, _OVL1_START__))
        return;
    if (ovl <= 3)                   /* its variables, after it */
        memset(ovl_bss[ovl - 1], 0, (uint16_t)ovl_bss_n[ovl - 1]);
    current = ovl;
}

uint8_t bank_current(void)
{
    return current;
}

void bank_get(void *dst, const void *src, uint16_t len)
{
    memcpy(dst, src, len);
}
