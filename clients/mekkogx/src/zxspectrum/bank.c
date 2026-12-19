/*
 * bank.c -- the ZX Spectrum's far memory: the FujiNet card's RAM (zx.h).
 *
 * The tape's blobs (tools/zx/mktap.py: the five phases' overlays, the art,
 * the strings, each in 4K blocks after the program) are read at start-up
 * with the ROM's loader, while the ROM is still in, and each block copied
 * into its page of the card's RAM, two pages a blob from D0h.
 *
 * A phase's overlay is linked at the window (src/zxspectrum/mule.asm,
 * 5B00h) and copied there from its pages at a phase change (5,920 bytes at
 * most: about two frames). The art and the strings are linked at 1000h and read
 * where they are, their two pages in the card window's slots 1 and 2
 * (1000h-2FFFh), the mailbox put back in slot 2 after.
 */
#include <string.h>
#include <arch/z80.h>
#include "bank.h"
#include "gfxdata.h"
#include "zx.h"

/* the blobs' sizes (z88dk's section symbols: __OV1_size ...) */
extern uint8_t _OV1_size[], _OV2_size[], _OV3_size[], _OV4_size[], _OV5_size[];
extern uint8_t _ART_size[], _STR_size[];
extern uint8_t _OV1_head[];             /* the window */
#define WIN _OV1_head
extern uint8_t _BSSLO_head[], _BSSLO_size[];    /* (mule.asm: the low variables) */
#define LOADBUF ((uint8_t *)0x4000)     /* the tape's blocks pass through the screen */

static const uint8_t *const blob_size[ZB_COUNT] = {
    _OV1_size, _OV2_size, _OV3_size, _OV4_size, _OV5_size, _ART_size, _STR_size,
};

uint8_t zx_ovl;                 /* the overlay in the window (the rig's profile reads it) */

/* The blobs from the tape into the card, through the screen (its
 * attributes black: nothing shows); the window is BASIC's area, which the
 * ROM's loader still uses. Without them the game can't run: a red border,
 * and nothing more. */
const char *bank_init(void)
{
    uint8_t blob, blk, count;
    uint16_t size;
    memset(_BSSLO_head, 0, (uint16_t)_BSSLO_size);
    memset((void *)0x5800, 0, 768);
    for (blob = 0; blob < ZB_COUNT; ++blob) {
        size = (uint16_t)blob_size[blob];
        count = (uint8_t)((size + 4095) >> 12);
        for (blk = 0; blk < count; ++blk) {
            if (!zx_load_block(LOADBUF, 4096)) {
                z80_outp(0xFE, 2);
                for (;;)
                    ;
            }
            zx_card_put(ZX_BLOB_PAGE(blob) + blk, LOADBUF);
        }
    }
    zx_ovl = 0;
    return 0;
}

void bank_overlay(uint8_t which)
{
    if (which == OV_NONE || which > 5 || which == zx_ovl)
        return;
    zx_ovl = which;
    zx_win2((uint8_t)ZX_BLOB_PAGE(ZB_OV1 + which - 1));
    memcpy(WIN, (const void *)0x1000, (uint16_t)blob_size[ZB_OV1 + which - 1]);
    zx_win_mail();
}

uint8_t bank_current(void)
{
    return zx_ovl;
}

void bank_art(uint8_t show)
{
    if (show)
        zx_win2((uint8_t)ZX_BLOB_PAGE(ZB_ART));
    else
        zx_win_mail();
}

void bank_get(void *dst, const void *src, uint16_t len)
{
    zx_win2((uint8_t)ZX_BLOB_PAGE(ZB_STR));
    memcpy(dst, src, len);
    zx_win_mail();
}
