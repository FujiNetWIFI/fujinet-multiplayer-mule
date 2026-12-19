; mule.asm -- the ZX Spectrum's memory map (48K; tools/zx/build.mk, mktap.py).
;
;   4000h-5AFFh     the screen (at boot, the tape's blocks pass through it)
;   5B00h-721Fh     the overlay window: a phase's code, copied from the
;                   card's RAM (bank.c), WIN_SIZE at most; BASIC's area,
;                   free once the boot is done (nothing calls the ROM again)
;   7220h-7FFFh     BSSLO: the game's state and the network's buffers
;                   (tools/zx/build.mk says whose); bank.c clears it
;   8000h-          the program (z88dk's crt0, the code, the constants),
;                   then the other variables
;   up to FDFCh     the stack (REGISTER_SP), down to the variables' end
;   FDFDh           JP isr; FE00h-FF00h the IM 2 table (isr.asm)
;
; The overlay window and BSSLO are contended RAM (the ULA's, while the
; screen is drawn): the phases' logic and the state, a few per cent of the
; time; the drawing's code and tables are above 8000h.
;
; In the card's RAM (zx.h): the overlays, and the art and the strings,
; which are linked at 1000h and read through the card's window there.

        PUBLIC  WIN_ORG, WIN_SIZE
        defc    WIN_ORG = $5B00
IFDEF MULE_AUTOPLAY
        defc    WIN_SIZE = $1960        ; (the autoplay's parts in the phases; boot.c's
ELSE                                    ; and strings.c's buffers out of BSSLO for it)
        defc    WIN_SIZE = $1720
ENDIF

        SECTION OV1
        org     WIN_ORG
        SECTION OV2
        org     WIN_ORG
        SECTION OV3
        org     WIN_ORG
        SECTION OV4
        org     WIN_ORG
        SECTION OV5
        org     WIN_ORG
        SECTION BSSLO
        org     WIN_ORG + WIN_SIZE
        SECTION ART
        org     $1000
        SECTION STR
        org     $1000
