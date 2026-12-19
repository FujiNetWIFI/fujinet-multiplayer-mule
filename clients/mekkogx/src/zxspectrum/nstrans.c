/*
 * nstrans.c -- stream mode's bytes on the ZX Spectrum (src/nsnet.c): the
 * N:TCP socket's calls put to the FujiNet card's mailbox by hand, never
 * waited on. The SMS's (src/sms/nstrans.c) on the card's mailbox, as
 * FujiBarrage's ZX port has it.
 *
 * fujinet-lib's fuji_bus_call (bus/zxspectrum, bus/fujimail) writes a
 * request into the mailbox, launches it and spins until the card has the
 * reply: the game would stop for every round trip. Here a request is
 * launched and the mailbox looked at again on the frames that follow.
 *
 * The mailbox (fujinet-firmware pico/zxspectrum/firmware/include/
 * fuji_mailbox.h): the card's page 48h, shown in its window's slot 2
 * (2000h-2FFFh) with the window in. The art and the strings borrow slot 2
 * and put the mailbox back (zx.h), so it is there whenever this runs. A
 * register is set by a store to 2500h + its number; each store to 2700h
 * adds a byte to the request (each parameter its size, then its value, low
 * byte first; then the data). A sequence number different from the last
 * one acknowledged launches it; when ACKSEQ (2400h) has caught up, the
 * reply is at 2000h, its length at 2404h.
 *
 * Each step is one of: a WRITE of what nsnet has flushed (it goes first),
 * else a STATUS, whose reply says how many bytes wait and whether the
 * socket is up, and a READ only when some do. The open and the close are
 * fujinet-lib's (a wait, once). Before anything else uses the mailbox
 * (appkeys), nt_quiesce lets the call going finish.
 */
#if defined(__SPECTRUM__) && defined(PLAT_NETSTREAM)

#include <string.h>
#include "mule.h"
#include "nstrans.h"
#include "fujinet-network.h"
#include "fujinet-fuji.h"
#include "zx.h"

#define MB_REPLY    ((volatile uint8_t *)0x2000)
#define MB_ACKSEQ   (*(volatile uint8_t *)0x2400)
#define MB_ERR      (*(volatile uint8_t *)0x2402)
#define MB_REPLYCMD (*(volatile uint8_t *)0x2403)
#define MB_RXLEN_LO (*(volatile uint8_t *)0x2404)
#define MB_RXLEN_HI (*(volatile uint8_t *)0x2405)
#define MB_REG(reg)   (*(volatile uint8_t *)(0x2500 + (reg)))
#define MB_TX       (*(volatile uint8_t *)0x2700)

#define R_DEVICE   0x00
#define R_CMD      0x01
#define R_NPARAM   0x02
#define R_DATA_RST 0x05
#define R_SEQ      0x10

#define DEV_NET   0x71          /* N1: */
#define C_STATUS  0x53
#define C_READ    0x52
#define C_WRITE   0x57
#define ACK       0x06

#define WAIT_MAX   330          /* jiffies for a reply (the card's own is 5 s) */
#define DOWN_AFTER 60           /* statuses saying the socket is shut */
#define WRITE_TRIES 10

enum { T_IDLE, T_STATUS, T_READ, T_WRITE };

static char dev[72];
static uint8_t state, down, wtries, seq, hold, dropped;
static uint8_t rbuf[256];
static uint16_t rlen, rpos, polled, started, want;
static uint8_t fbuf[32];        /* the frame being put */
static uint8_t flen, fover;
static uint8_t qbuf[96], qlen;  /* flushed frames, not yet written */
static uint8_t tlen;            /* how many of them the write going has */
uint8_t nt_cnt[4];              /* (for the harness) calls failed, the longest
                                 * in frames, writes, reads */

/* The card, and a FujiNet answering through it (the card alone answers
 * "no link" after a wait). */
uint8_t nt_detect(void)
{
    uint8_t wifi;
    return zx_card_there() && fuji_get_wifi_status(&wifi);
}

/* A request goes: the registers, the parameter (a 16-bit one, when n16),
 * the data; then the launch. */
static void request(uint8_t cmd, uint8_t n16, uint16_t param, const uint8_t *data, uint8_t len)
{
    MB_REG(R_DATA_RST) = 0;
    MB_REG(R_DEVICE) = DEV_NET;
    MB_REG(R_CMD) = cmd;
    MB_REG(R_NPARAM) = 0;
    if (n16) {
        MB_TX = 2;
        MB_TX = (uint8_t)param;
        MB_TX = (uint8_t)(param >> 8);
        MB_REG(R_NPARAM) = 1;
    }
    while (len--)
        MB_TX = *data++;
    /* the card's sequence, not ours: a Spectrum reset doesn't reset it */
    seq = MB_ACKSEQ + 1;
    if (!seq)
        seq = 1;
    MB_REG(R_SEQ) = seq;
    started = frame_count;
}

/* 0 not done yet, 1 an ACK, 2 failed (or no answer in time). */
static uint8_t collect(void)
{
    uint16_t took = frame_count - started;
    if (MB_ACKSEQ != seq)
        return took < WAIT_MAX ? 0 : (++nt_cnt[0], 2);
    if (took > nt_cnt[1])
        nt_cnt[1] = took > 255 ? 255 : (uint8_t)took;
    if (MB_ERR == 0 && MB_REPLYCMD == ACK)
        return 1;
    ++nt_cnt[0];
    return 2;
}

static uint16_t reply_len(void)
{
    return MB_RXLEN_LO | (uint16_t)MB_RXLEN_HI << 8;
}

static void start_write(void)
{
    ++nt_cnt[2];
    request(C_WRITE, 1, tlen, qbuf, tlen);
    state = T_WRITE;
}

/* One look at the mailbox: what finished is taken, and the next call
 * started. */
static void step(void)
{
    uint8_t res;
    uint16_t len;
    volatile uint8_t *src;

    if (state != T_IDLE) {
        res = collect();
        if (res == 0)
            return;                         /* still going */
        switch (state) {
        case T_STATUS:
            state = T_IDLE;
            if (res != 1)
                break;
            if (MB_REPLY[2])                /* connected */
                down = 0;
            else if (down < 255)
                ++down;
            want = MB_REPLY[0] | (uint16_t)MB_REPLY[1] << 8;
            if (want && !hold) {
                if (want > sizeof(rbuf))
                    want = sizeof(rbuf);
                ++nt_cnt[3];
                request(C_READ, 1, want, 0, 0);
                state = T_READ;
                return;
            }
            break;
        case T_READ:
            state = T_IDLE;
            if (res == 1) {
                len = reply_len();
                if (len > sizeof(rbuf))
                    len = sizeof(rbuf);
                src = MB_REPLY;
                for (rlen = 0; rlen < len; ++rlen)
                    rbuf[rlen] = src[rlen];
                rpos = 0;
            } else {
                /* the FujiNet took them from the socket all the same: they
                 * are counted as taken, or the server's credit would be
                 * short for good */
                dropped = 1;
            }
            return;                         /* (the bytes first) */
        case T_WRITE:
            state = T_IDLE;
            if (res != 1 && ++wtries < WRITE_TRIES) {
                start_write();              /* the same again */
                return;
            }
            qlen -= tlen;               /* (frames flushed meanwhile stay) */
            memmove(qbuf, qbuf + tlen, qlen);
            break;
        }
    }
    if (hold)
        return;
    if (qlen) {
        tlen = qlen;
        wtries = 0;
        start_write();
        return;
    }
    if (polled != frame_count) {            /* once a frame at most */
        polled = frame_count;
        request(C_STATUS, 0, 0, 0, 0);
        state = T_STATUS;
    }
}

/* What's going finished (bounded: a reply that never comes times out). */
void nt_quiesce(void)
{
    hold = 1;                               /* (nothing new starts) */
    while (state != T_IDLE)
        step();
    hold = 0;
}

/* "N:TCP://host:port/": the connection is made here (a wait, once). */
uint8_t nt_open(const char *host, uint16_t port)
{
    char *out = dev;
    const char *pre = "N:TCP://";

    nt_quiesce();
    while (*pre)
        *out++ = *pre++;
    while (*host && out < dev + sizeof(dev) - 8)
        *out++ = *host++;
    *out++ = ':';
    out += fmt_num(out, port);
    *out++ = '/';
    *out = 0;
    rlen = rpos = 0;
    flen = fover = qlen = 0;
    down = dropped = 0;
    polled = frame_count - 1;
    return network_open(dev, OPEN_MODE_RW, OPEN_TRANS_NONE) == FN_ERR_OK;
}

uint8_t nt_close(void)
{
    nt_quiesce();
    qlen = 0;
    network_close(dev);
    return 1;
}

uint8_t nt_get(char *chr)
{
    if (rpos >= rlen) {
        step();
        if (dropped) {
            dropped = 0;
            nt_dropped = want;
            return NT_DROP;
        }
        if (down >= DOWN_AFTER)
            return NT_LOST;
    }
    if (rpos < rlen) {
        *chr = rbuf[rpos++];
        return 1;
    }
    return 0;
}

/* A frame is gathered, then queued for the next write. */
uint8_t nt_put(uint8_t chr)
{
    if (flen >= sizeof(fbuf)) {
        fover = 1;
        return 0;
    }
    fbuf[flen++] = chr;
    return 1;
}

uint8_t nt_flush(void)
{
    uint8_t queued = 0;
    if (flen && !fover && qlen + flen <= sizeof(qbuf)) {
        memcpy(qbuf + qlen, fbuf, flen);
        qlen += flen;
        queued = 1;
        if (state == T_IDLE)
            step();                         /* it goes now */
    }
    flen = fover = 0;
    return queued;
}

#endif
