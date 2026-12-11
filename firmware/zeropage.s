; simple6502 zero page map
;
; This is the one place where zero page variables are declared. ZP variables
; are declared here, reserving the space with .res.
; A block that grows over the next one is caught by the .assert
; at the end of the block, and the whole map can be read in one file.
; See docs/ZEROPAGE_MAP.md for the full map with the BASIC variables.
; Zero page that is not declared here is scratch, free for any program to use.
;
; The BIOS variables are of two kinds. STATE is kept between calls: TOCKS, RAM_SIZE, the RX pointers, BASIC_STARTED,
; MACHINE_CONFIG, BRK_VECTOR and SD_TYPE. VOLATILE is scratch that any BIOS call may change, nobody can rely on it being preserved:
; PTR_TX (an input of BIOS_SERIAL_STR: set it before each call, the BIOS changes it when it prints its own messages), GETLINE_FLAGS,
; and the Intel HEX block (also the input of BIOS_IHEX_SAVE). The WozMon variables are volatile too, they are declared by the WozMon module. Each variable below says which it is.
;
; Layout rules:
;  - Each block is anchored with .org at a FIXED address and its variables
;    follow each other with .res. Do not move a block: programs (and the jump
;    table, e.g. BIOS_SERIAL_STR reads PTR_TX) rely on these addresses.
;  - Several labels in front of one .res are aliases of the same bytes
;    (TOCKS and TOCKS_L, PTR_TX and PTR_TX_L ...).
;  - WozMon relies on the two bytes of each pair (XAML/XAMH, STL/STH, L/H) being adjacent (wozmon/zeropage_wozmon.s).
;  - BASIC owns BASIC_ZP_START..BASIC_ZP_END. It declares its variables in
;    basic/zeropage_basic.s. It shares RAM_SIZE with the BIOS (BASIC's MEMSIZ).
;
; This file is included by BIOS.s, wozmon/wozmon.s and basic/msbasic.s, so all the builds check
; their blocks against the same map.

; The zero page range reserved for WozMon. Its variables are declared in wozmon/zeropage_wozmon.s, which checks that they stay
; inside this range. They are volatile: only WozMon (and the Krusader ! command, through it) uses them.
WOZMON_ZP_START = $24
WOZMON_ZP_END   = $2F
; The zero page range reserved for BASIC. Its variables are declared in
; basic/zeropage_basic.s, which checks that they stay inside this range.
; $4A-$DD: the BASIC variables, the copy of the CHRGET code and RNDSEED.
; $DE-$DF stay free as spare.
BASIC_ZP_START = $4A
BASIC_ZP_END   = $DD

; ### Zero Page ###
.feature org_per_seg    ; enable segment-Local Scope
.zeropage

; ----------------------------------------------------------------------------
; $00 fault beacon scratch
; post_fail writes $01/$00 here to toggle D0 on the data bus.
; ----------------------------------------------------------------------------
.org $00
ZP_START:
  .res 1
.assert * <= WOZMON_ZP_START, error, "zero page: block at $00 runs into the range reserved for WozMon"

; ----------------------------------------------------------------------------
; $30-$38 Intel HEX load/save, and the saved registers
; IHEX_END and IHEX_ADDR are the range of BIOS_IHEX_SAVE, an input of the routine (public, see bios_jumptable.inc). WozMon
; uses these same bytes as its STL/STH and L/H, so its S command calls the routine without copying anything.
; ----------------------------------------------------------------------------
.org $30
IHEX_END:               ; save: the last address to send, inclusive (LO/HI). Then IHEX_ADDR, in this order (Krusader copies both in one loop)
IHEX_END_L:
  .res 1
IHEX_END_H:
  .res 1
IHEX_ADDR:              ; save: the first address to send, it advances as the records go out. Load: the address of the record (LO/HI)
IHEX_ADDR_L:
  .res 1
IHEX_ADDR_H:
  .res 1
IHEX_LEN:               ; record byte count
  .res 1
IHEX_TYPE:              ; record type (00 data, 01 EOF)
  .res 1
IHEX_SUM:               ; running checksum accumulator
  .res 1
IHEX_TMP:               ; general scratch
  .res 1
; The registers saved by BIOS_REG_SAVE (WozMon prints them) share the bytes of the Intel HEX scratch, it is never in use while they are looked at:
; a load or a save, by any program, destroys them. REG_P is the one byte that is new.
REG_A  = IHEX_LEN       ; A when BIOS_REG_SAVE was called
REG_X  = IHEX_TYPE      ; X
REG_Y  = IHEX_SUM       ; Y
REG_SP = IHEX_TMP       ; the stack pointer the caller has after the routine returns
REG_P:                  ; the flags, without the B flag (PHP always sets it). The BRK path will store the P of the BRK, with it
  .res 1
.assert * <= BASIC_ZP_START, error, "zero page: Intel HEX block runs into the BASIC variables"
; ----------------------------------------------------------------------------
; $39-$3F SD card driver
; All the SD variables are here. SD_TYPE is STATE (kept between calls). SD_BUF and SD_LBA are VOLATILE: the arguments of the block routines,
; set them before each call. Krusader keeps clear of $39-$3B (SD_TYPE and SD_BUF), and uses $3C-$3F (SD_LBA) only as temporaries
; while it assembles, so it does no harm between its commands.
; ----------------------------------------------------------------------------
.org $39
SD_TYPE:                ; STATE. The type of the SD card the BIOS found: SD_ERR (none or failed, the reset sets it), SD_MMC, SD_SDSC or SD_SDHC
  .res 1                ; (SD_* in bios_jumptable.inc). Set by the SD card initialization, kept until the next one.
SD_BUF:                 ; VOLATILE. Address of the 512 byte buffer of a block read or write (LO/HI)
SD_BUF_L:
  .res 1
SD_BUF_H:
  .res 1
SD_LBA:                 ; VOLATILE. Block number to read or write, 32 bits, low byte first. The routines turn it into a byte address
SD_LBA_0:               ; (block * 512) for SDSC and MMC cards, SDHC and SDXC take the block number as it is
  .res 1
SD_LBA_1:
  .res 1
SD_LBA_2:
  .res 1
SD_LBA_3:
  .res 1
.assert * <= BASIC_ZP_START, error, "zero page: SD block runs into the BASIC variables"
; ----------------------------------------------------------------------------
; BASIC_ZP_START-BASIC_ZP_END: reserved for BASIC.
; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; $E0-$ED BIOS system variables
; ----------------------------------------------------------------------------
.org $E0
TOCKS:                  ; Jiffy-like clock, 3 bytes, ~10ms per tick
TOCKS_L:
  .res 1
TOCKS_M:
  .res 1
TOCKS_H:
  .res 1
RAM_SIZE:               ; RAM size, 2 bytes: top usable RAM address + 1.
RAM_SIZE_L:             ; The POST writes it, BASIC reads it as MEMSIZ.
  .res 1
RAM_SIZE_H:
  .res 1
PTR_RD_RX_BUF:          ; RX Read Buffer Pointer
  .res 1
PTR_WR_RX_BUF:          ; RX Write Buffer Pointer
  .res 1
PTR_TX:                 ; VOLATILE. Transmit string pointer (input of BIOS_SERIAL_STR).
                        ; The BIOS changes it when it prints its own messages: set it before every call
PTR_TX_L:
  .res 1
PTR_TX_H:
  .res 1
BASIC_STARTED:          ; non-zero once BASIC has been cold started. The BIOS reset clears it and
  .res 1                ; BASIC's cold start sets it. The monitor I command warm starts BASIC only
                        ; if it is set, because a warm start needs what the cold start sets up.
MACHINE_CONFIG:         ; One bit per peripheral, set when the BIOS found and initialized it. The BIOS
  .res 1                ; reset clears it. Programs may read it, the bits are BIOS_CFG_* in bios_jumptable.inc.
GETLINE_FLAGS:         ; VOLATILE. Option flags of the serial_getline call in progress (GETLINE_* in bios_jumptable.inc).
  .res 1                ; Set from A on every call, only meaningful while serial_getline runs.
BRK_VECTOR:             ; Where the IRQ handler jumps when the interrupt is a BRK. The reset points it at an
  .res 2                ; RTI. A program with its own BRK handler (Krusader) puts the address here.
.assert * <= $100, error, "zero page: BIOS system block runs past the end of the zero page"
.assert TOCKS > BASIC_ZP_END, error, "zero page: BIOS system block overlaps the BASIC variables"
