/*
 * plat.c -- the ZX Spectrum with the FujiNet card: start-up, the frame clock
 * and quitting (the SMS's src/sms/plat.c).
 *
 * Start-up: bank_init has put the tape's blobs into the card's RAM (the ROM
 * still in); here the card's window goes in for good (the art, the strings
 * and the mailbox all show through it; nothing calls the ROM again), then
 * the frame interrupt (isr.asm), which counts 60ths of a second as the
 * SMS's does at 50 Hz.
 */
#include <string.h>
#include <arch/z80.h>
#include "mule.h"
#include "zx.h"

uint16_t frame_count;
uint16_t fw_calls;              /* (for the harness: frames a loop pass) */
uint8_t zx_kind;                /* ZX_MODEL_* */
static uint16_t seed = 0x1234;

void ns_close(void);            /* nsnet.c */
void zx_beep_wait(void);        /* zxsnd.asm: the beeper's tone while we wait */
extern volatile uint8_t snd_f;
extern uint8_t zx_ay;

/* the stack (down from REGISTER_SP) painted, for the rigs' low-water mark:
 * from the variables' end (__BSS_END_tail) up to a little under here */
extern uint8_t _BSS_END_tail[];
static void stack_paint(void)
{
    uint8_t here, *p = _BSS_END_tail;
    while (p < &here - 32)
        *p++ = 0xA5;
}

const char *plat_init(void)
{
    zx_kind = zx_model();
    z80_outp(ZX_PORT_CONTROL, 1);       /* the window in, for good */
    zx_win_mail();
    zx_win2(0xDE);                      /* (vram_zx.h's sprite pattern cache, in the */
    memset((void *)0x1000, 0xFF, 192);  /* card's page DEh: none kept) */
    zx_win_mail();
    stack_paint();
    zx_isr_init();
    gfx_init();
    return 0;
}

/* Back to the card's CONFIG, having said goodbye to the server. Without the
 * card there is nowhere to go. */
void plat_quit(void)
{
    ns_close();
    zx_reset_config();
    gfx_clear();
    text_center(11, "YOU CAN TURN THE SPECTRUM OFF", C_WHITE);
    for (;;)
        frame_wait();
}

/* Wait until at least one frame has passed since the last call (with no
 * AY, the beeper's tone plays meanwhile). */
void frame_wait(void)
{
    static uint16_t seen;
    while (*(volatile uint16_t *)&frame_count == seen)
        if (snd_f && !zx_ay)
            zx_beep_wait();
    seen = frame_count;
    seed += frame_count;
    ++fw_calls;
}

void frame_tick(void)
{
}

void frame_lost(uint8_t jiffies)
{
    (void)jiffies;              /* the interrupt kept counting */
}

uint8_t plat_rand(void)
{
    /* xorshift, stirred by the frame count */
    seed ^= seed << 7;
    seed ^= seed >> 9;
    seed ^= seed << 8;
    return (uint8_t)seed;
}
