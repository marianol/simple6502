; KRUSADER - platform.inc (platform: simple6502 SBC)
; https://github.com/marianol/simple6502
;
; A 65C02 at 1.8432 MHz, 31.75 KB of RAM ($0000-$7EFF), a MC68B50 ACIA as the console and
; a 32 KB ROM at $8000-$FFFF with the BIOS, MS BASIC and WozMon. Krusader goes in the ROM at
; $CC00-$DBFF and uses the BIOS for the console. See README.md. This copy lives in the BIOS repository
; (firmware/krusader/) and is built by ../make_rom.sh.
;
; This file is included first, so it holds definitions only: no code, no data.

; The BIOS jump table and zero page addresses: the BIOS's own file, firmware/bios_jumptable.inc (-I ..).
.include "bios_jumptable.inc"

; ---------------------------------------------------------------------------
; Segments. Krusader's segment names must not clash with BASIC's (CODE), so the BIOS
; link uses its own names. simple6502.cfg / krusader.cfg places them at $CC00.
; ---------------------------------------------------------------------------
.define KRUSADER_SEGMENT "KRUSADER"

; ---------------------------------------------------------------------------
; Zero page. Krusader's map is changed to stay clear of the BIOS variables.
; ---------------------------------------------------------------------------
PLATFORM_ZEROPAGE = 1           ; use zeropage.inc instead of src/zeropage.asm

; ---------------------------------------------------------------------------
; Memory layout. RAM is $0000-$7EFF, WozMon's input buffer is at $0200-$027F.
; ---------------------------------------------------------------------------
CODE_PAGE     = $03             ; Assembled code goes at $0300, where the BIOS user programs go
SRC_PAGE      = $20             ; Source goes at $2000 and up
TABLE_PAGE    = $7B             ; Symbol tables: locals $7B00-$7BFF, forward references $7C00-$7EFC.
                                ; The globals grow down from $7B00, up to 256 of them
                                ; This is the highest it can be: RAM ends at $7EFF

; ---------------------------------------------------------------------------
; WozMon. It is in ROM, but not at the standard addresses, and it does not have the
; routines Krusader needs in the jump table. The BIOS has the same routines:
;   PRBYTE (print A as two hex digits) is BIOS_SERIAL_HEX
;   PRHEX  (print the low nibble of A as one digit) is BIOS_SERIAL_NIBBLE
; so Krusader does not carry copies of them.
; ---------------------------------------------------------------------------
WOZMON_IN_ROM = 1
W_PRBYTE      = BIOS_SERIAL_HEX
W_PRHEX       = BIOS_SERIAL_NIBBLE

; ---------------------------------------------------------------------------
; Console. The serial port (ACIA) is initialised by the BIOS at reset.
;   OUTCH   BIOS_SERIAL_OUT. Waits for the transmitter. Preserves A, X and Y.
;   GETKEY  A label in rom.asm. It calls BIOS_SERIAL_POLL and does the conversions.
; ---------------------------------------------------------------------------
OUTCH         = BIOS_SERIAL_OUT
SEND_LF       = 1               ; A terminal needs CR+LF

; ---------------------------------------------------------------------------
; Extra shell commands, routines PCMD1 and PCMD2 in rom.asm:
;   S  save the source as Intel HEX (BIOS_IHEX_SAVE)
;   O  open (load) a source from Intel HEX (BIOS_IHEX_LOAD)
; ---------------------------------------------------------------------------
PLATFORM_CMDS = 2
PLATFORM_CMD1 = 'S'
PLATFORM_CMD2 = 'O'
PLATFORM_HAS_HELP = 1
.define PLATFORM_HELP "S SAVE", CR, "O OPEN", CR   ; lines for the H command
; ---------------------------------------------------------------------------
; Monitor. $ goes to WozMon. GETLINE (rom.asm) reads a line with BIOS_SERIAL_GETLINE and
; runs it with BIOS_WOZ_RUNLINE, for the ! command.
; ---------------------------------------------------------------------------
MONTOR        = BIOS_MONITOR
