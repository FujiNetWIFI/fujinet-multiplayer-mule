/*
 * bank.c -- bank.h on the Apple IIgs. Three phases' code takes turns in a
 * window of bank 0 and is kept in bank 1's language card, where the loader
 * put it: the boot, the auctions, a turn. The rest, and the strings, are
 * always there (src/apple2gs/mulegs.cfg).
 */
#include <string.h>
#include "bank.h"
#include "gs.h"

extern uint8_t _OVLADDR__[];
extern uint8_t _OVERLAY1_SIZE__[], _OVERLAY4_SIZE__[], _OVERLAY5_SIZE__[], _OVL5AT__[];

static uint8_t ovl_cur, in_window;

const char *bank_init(void)
{
    return 0;
}

void bank_overlay(uint8_t cnt)
{
    ovl_cur = cnt;
    if (cnt == in_window || (cnt != OV_BOOT && cnt != OV_AUCTION && cnt != OV_DEVELOP))
        return;
    in_window = cnt;
    gp_x = (uint16_t)_OVLADDR__;
    gp_src = 0xD000;
    gp_n = 0;
    if (cnt == OV_BOOT) {
        gp_n = 1;                       /* (in the card's other 4K) */
        gp_w = (uint16_t)_OVERLAY1_SIZE__;
    } else if (cnt == OV_AUCTION)
        gp_w = (uint16_t)_OVERLAY4_SIZE__;
    else {
        gp_src = (uint16_t)_OVL5AT__;
        gp_w = (uint16_t)_OVERLAY5_SIZE__;
    }
    gs_call(GS_OVERLAY);
}

uint8_t bank_current(void)
{
    return ovl_cur;
}

void bank_get(void *dst, const void *src, uint16_t cnt)
{
    memcpy(dst, src, cnt);
}
