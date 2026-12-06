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
; PTR_TX (also an input of BIOS_SERIAL_STR and BIOS_IHEX_SAVE: set it before each call), GETLINE_FLAGS, and the WozMon,
; Intel HEX and register print blocks. Each variable below says which it is.
;
; Layout rules:
;  - Each block is anchored with .org at a FIXED address and its variables
;    follow each other with .res. Do not move a block: programs (and the jump
;    table, e.g. BIOS_SERIAL_STR reads PTR_TX) rely on these addresses.
;  - Several labels in front of one .res are aliases of the same bytes
;    (TOCKS and TOCKS_L, PTR_TX and PTR_TX_L ...).
;  - WozMon relies on XAML/XAMH, STL/STH and L/H being adjacent, in that order.
;  - BASIC owns BASIC_ZP_START..BASIC_ZP_END. It declares its variables in
;    basic/zeropage_basic.s. It shares RAM_SIZE with the BIOS (BASIC's MEMSIZ).
;
; This file is included by BIOS.s and by basic/msbasic.s, so both builds check
; their blocks against the same map.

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
.assert * <= $24, error, "zero page: block at $00 runs into WozMon variables"

; ----------------------------------------------------------------------------
; $24-$2B WozMon
; ----------------------------------------------------------------------------
.org $24
XAML:                   ; Last "opened" location Low
  .res 1
XAMH:                   ; Last "opened" location High
  .res 1
STL:                    ; Store address Low
  .res 1
STH:                    ; Store address High
  .res 1
L:                      ; Hex value parsing Low
  .res 1
H:                      ; Hex value parsing High
  .res 1
YSAV:                   ; Used to see if hex value is given
  .res 1
MODE:                   ; $00=XAM, $7F=STOR, $AE=BLOCK XAM
  .res 1
WOZ_LINE:               ; Address of the line WOZ_RUNLINE is running (BIOS_WOZ_RUNLINE)
  .res 2
.assert * <= $30, error, "zero page: WozMon block runs into the Intel HEX variables"

; ----------------------------------------------------------------------------
; $30-$35 Intel HEX load/save scratch
; ----------------------------------------------------------------------------
.org $30
IHEX_ADDR:              ; record load address (LO/HI)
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
.assert * <= $40, error, "zero page: Intel HEX block runs into the register print variables"

; ----------------------------------------------------------------------------
; $40-$46 monitor register print
; ----------------------------------------------------------------------------
.org $40
P_STATUS:
PC_REG_H:
  .res 1
PC_REG_L:
  .res 1
SP_REG:
  .res 1
A_REG:
  .res 1
X_REG:
  .res 1
Y_REG:
  .res 1
SR_REG:
  .res 1
.assert * <= BASIC_ZP_START, error, "zero page: register print block runs into the BASIC variables"

; ----------------------------------------------------------------------------
; BASIC_ZP_START-BASIC_ZP_END: reserved for BASIC.
; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; $E0-$EE BIOS system variables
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
PTR_TX:                 ; VOLATILE. Transmit string pointer (input of BIOS_SERIAL_STR), start address of BIOS_IHEX_SAVE.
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
SD_TYPE:               ; STATE. The type of the SD card the BIOS found: SD_ERR (none or failed, the reset sets it), SD_MMC, SD_SDSC or SD_SDHC
  .res 1                ; (SD_* in bios_jumptable.inc). Set by the SD card initialization, kept until the next one.
.assert * <= $100, error, "zero page: BIOS system block runs past the end of the zero page"
.assert TOCKS > BASIC_ZP_END, error, "zero page: BIOS system block overlaps the BASIC variables"
