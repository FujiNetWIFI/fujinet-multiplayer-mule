/*
 * zx.h -- the ZX Spectrum's pieces: the FujiNet card's window and RAM
 * (zxboot.asm), the frame interrupt (isr.asm) and the memory map
 * (mule.asm).
 *
 * The card shows its window over the Spectrum's ROM (0000h-3FFFh) once the
 * boot is done: slot 0 its ROM, slots 1 (1000h) and 2 (2000h) any page of
 * its RAM, slot 3 its own RAM. Slot 2 shows the mailbox (page 48h) unless
 * something has just borrowed it; whoever borrows it puts the mailbox back
 * (zx_win_mail) before anything else runs.
 *
 * Our pages, from D0h, two for each of the tape's blobs (tools/zx/mktap.py):
 * the five phases' overlays (linked at the window 5B00h, copied there by
 * bank.c), the art (gen/zxspectrum/gfx.c) and the strings, both linked at
 * 1000h and read in place with their two pages in slots 1 and 2.
 */
#ifndef ZX_H
#define ZX_H

#include <stdint.h>

#define ZX_PORT_PAGE_A  0x283B          /* write: the page in window slot 1 (1000h) */
#define ZX_PORT_PAGE_B  0x293B          /* slot 2 (2000h): the mailbox, or a blob's second page */
#define ZX_PORT_CONTROL 0x2A3B          /* write bit 0: the window in; read bit 0: in */
#define ZX_PAGE_MAILBOX 0x48
#define ZX_PAGE0        0xD0            /* card RAM pages D0h-DFh: ours */

/* the tape's blobs, in its order */
#define ZB_OV1   0                      /* + overlay - 1 (bank.h's OV_BOOT..OV_DEVELOP) */
#define ZB_ART   5
#define ZB_STR   6
#define ZB_COUNT 7
#define ZX_BLOB_PAGE(blob) (ZX_PAGE0 + 2 * (blob))

/* zx_model()'s answers (the card's FN_R_MODEL) */
#define ZX_MODEL_48K    1               /* 16K, 48K and 48K+ */
#define ZX_MODEL_128K   2               /* 128K and grey +2 */
#define ZX_MODEL_PLUS3  3               /* +2A, +2B, +3 */

/* zxboot.asm */
uint8_t zx_load_block(void *dst, uint16_t len);          /* the tape's next block: 1 if loaded */
void zx_card_put(uint8_t page, const void *from);       /* 4K into a page of card RAM */
uint8_t zx_model(void);                 /* ZX_MODEL_* */
uint8_t zx_card_there(void);            /* the card answers, its mailbox up */
void zx_reset_config(void);             /* back to CONFIG (returns only if the card didn't answer) */
void zx_win2(uint8_t page) __z88dk_fastcall;   /* pages page, page + 1 in slots 1 and 2 */
void zx_win_mail(void);                 /* the mailbox back in slot 2 */

/* isr.asm */
void zx_isr_init(void);                 /* IM 2, the frame interrupt on */
extern volatile uint8_t zx_frames;      /* frames the interrupt ran (the rigs' guard) */
extern uint8_t zx_ay;                   /* there's an AY (sound.c) */

#endif
