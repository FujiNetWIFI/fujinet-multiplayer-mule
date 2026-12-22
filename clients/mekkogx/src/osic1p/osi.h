/*
 * osi.h -- the Ohio Scientific Challenger 1P (Superboard II) with the
 * FujiNet card: its memory map, and what the files of src/osic1p share.
 *
 * The 600 board: a 0.983 MHz 6502, the screen's 1K at $D000 (32 x 32
 * characters, or 64 x 16 with $D800 bit 0), the keyboard matrix at $DF00
 * (write a row select, read the columns, active low both ways), $D800
 * (write only: the layout, the 630's colour, the 600's DAC). A 630 board
 * adds a nibble of colour a cell at $D400 and a tone generator. The card:
 * 24K of RAM at $2000-$7FFF and its FujiBus pipe at $C200 (GETC/PUTC,
 * STATUS/CONTROL, and TICK, a free-running millisecond count). Nothing on a
 * stock C1P interrupts, and its frame (60 a second) can't be read: the
 * clock is the card's TICK. The 610's floppy (the card plays it) is the
 * PIA at $C000 and the ACIA at $C010: src/osic1p/track.s reads it.
 *
 * Both screens are one program: the layout (24 x 24 of the 32 x 32, or the
 * Series II's 48 x 12 of the 64 x 16) is data, read at the start
 * (src/osic1p/bank.c, tools/osi/mklayout.py: gen/osic1p/layout.h).
 */
#ifndef OSI_H
#define OSI_H

#include <stdint.h>

#define OSI_VRAM   ((uint8_t *)0xD000)
#define OSI_CRAM   ((uint8_t *)0xD400)
#define OSI_VCTRL  (*(volatile uint8_t *)0xD800)
#define VCTRL_48   0x01
#define VCTRL_CLR  0x02

/* The pipe. Every register is a constant address, read and written by
 * plain LDA and STA: an NMOS 6502's indexed or read-modify-write access also
 * reads, and a read of GETC takes a byte. */
#define PIPE_GETC    (*(volatile uint8_t *)0xC200)
#define PIPE_PUTC    (*(volatile uint8_t *)0xC200)
#define PIPE_STATUS  (*(volatile uint8_t *)0xC201)
#define PIPE_CONTROL (*(volatile uint8_t *)0xC201)
#define PIPE_TICK    (*(volatile uint8_t *)0xC202)
#define ST_AVAIL     0x80
#define CTL_FLUSH    0x08
#define CTL_INFO     0x60       /* the card's settings: 'C' '1', four bytes */
#define PREF_48X12   0x01       /* (the last: CONFIG's screen) */
#define PREF_COLOR   0x02

/* The 630's tone: a square wave of 49152 Hz over the divisor */
#define TONE_DIVISOR (*(volatile uint8_t *)0xF7C0)
#define TONE_CONTROL (*(volatile uint8_t *)0xF7E0)
#define TONE_ON      0x02

/* The 630's colours: a nibble a cell, bit 0 inverting it, bits 3-1 its red,
 * green and blue. The 630 draws a cell's background as a dim version of its
 * colour, so only CO_PLAIN is white on black. */
#define CO_PLAIN   0x00
#define CO_INVERT  0x01
#define CO_RED     0x02
#define CO_GREEN   0x04
#define CO_YELLOW  0x06
#define CO_BLUE    0x08
#define CO_MAGENTA 0x0A
#define CO_CYAN    0x0C
#define CO_WHITE   0x0E

/* LAYOUT's room, $0200 on (src/osic1p/mule.cfg's __LAYSIZE__) */
#define LAY_ROOM 0x480

/* plat.c */
extern uint8_t osi_color;       /* the 630's colour is on */
extern uint8_t osi_board;       /* a 630 is there (its tone) */
extern uint8_t osi_prefs;       /* the card's screen setting (PREF_*) */
extern uint16_t osi_passes;     /* for a rig: frame_wait's calls */
extern uint16_t osi_drawn;      /* and spr_flush's that drew */

/* clock.s (track.s folds TICK in too) */
extern uint8_t osi_tick_last;   /* TICK when last folded in */
extern uint16_t osi_ms_pending; /* ms not yet made jiffies */
void osi_clock(void);           /* fold the card's TICK into frame_count */
uint8_t osi_card_info(void);    /* the card's screen setting (0: no card) */

/* kb.s: the matrix */
extern uint8_t kb_rows[8];      /* held, a bit a column (1: down) */
extern uint8_t kb_hits[8];      /* went down since input_poll (latched) */
#pragma zpsym ("kb_rows")
#pragma zpsym ("kb_hits")
void kb_scan(void);

/* sound.c: a jiffy of sound (the clock) */
void snd_frame(void);
void snd_stop(void);

/* track.s: the 610's floppy, drive A */
extern uint8_t trk_now;         /* the track the head is on */
extern uint8_t *trk_dest;       /* where the pages go */
#pragma zpsym ("trk_dest")
extern uint8_t trk_skip;        /* pages of the track's sector to pass over */
extern uint8_t trk_pages;       /* pages to keep (at most what's left of it) */
uint8_t trk_read(uint8_t track);   /* 0: read; else no index or no sector */
void trk_home(void);
void trk_off(void);

#endif
