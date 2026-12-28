; gs.inc -- where the IIgs's assembly keeps its own (engine.s, gslow.s).
; Bank 0's page 3, up to $03BF (the machine's vectors end it), is the
; engine's direct page, and how the C hands it what to do (gs.h has the
; same offsets).

GDP     = $0300

; the screen: bank 1's; the hardware copies its writes to bank $E1, which
; shows, unless the shadow is off
SCREEN  = $2000
SCB     = $9D00
PALS    = $9E00
LINE_B  = 160
LINES   = 200
TOP     = 4                     ; the Atari's line 0 is the screen's 4
BOTTOM  = TOP + 192

SLOTS   = 10                    ; sprites

; ---- the direct page: what the C hands over ----
AX      = $10                   ; a rectangle: bytes (clocks) across, screen line
AY      = $12
AW      = $14                   ; bytes, lines
AH      = $16
ASRC    = $18                   ; art, text, a plot's look
AN      = $1A                   ; characters at most
ACOL    = $1C                   ; colour numbers: the ink's,
ABG     = $1E                   ; and the paper's
ABIG    = $20                   ; text twice as wide
SET     = $22                   ; the palettes: 0 the text screens', 1 the map's, 2 the town's
SHOWING = $24                   ; the screen shows bank 1's: what is drawn goes out
VBLS    = $26                   ; blanks counted while drawing (a byte)
DREW    = $28                   ; boxes the last frame sent out
; ---- the engine's own ----
SHSET   = $2A                   ; the set that shows (-1 none yet)
LIFTED  = $2C                   ; the sprites are out of bank 1's picture
NDIRTY  = $2E
SHON    = $30                   ; $C035 with the shadow on, and off (a byte each)
SHOFF   = $31
T0      = $34
T1      = $36
T2      = $38
T3      = $3A
CNT     = $3C
ROWS    = $3E
DSTP    = $40
NN      = $42                   ; the sprite at hand, times 2
N8      = $44                   ; and times 8
WW      = $46
COLW    = $48                   ; a colour in all four pixels of a word
FGX     = $4A                   ; ink eor paper
BGW     = $4C
CHG     = $4E                   ; a bit a sprite: it changed
SRCP    = $50                   ; one bit a clock: where,
WB      = $52                   ; bytes a line,
FLIP    = $54                   ; mirrored,
CLIP    = $56                   ; not whole on the screen
SP0     = $58                   ; a line's byte at hand
PX      = $5A                   ; a clock across, before the edges are looked at
UNDP    = $5C                   ; the next free byte for what sprites cover
SX      = $5E
SY      = $60
SW      = $62
SH      = $64
CX0     = $66
CY0     = $68
DEFP    = $6A
TT      = $6C                   ; (bank 0's: jmp (abs) reads it there)
LEN     = $6E
GB      = $70                   ; a letter's eight lines
LK      = $78                   ; a plot's look: seven bytes
RX      = $80
RY      = $82
RW      = $84
RH      = $86
; ($C0 on is the page's end the machine keeps)
