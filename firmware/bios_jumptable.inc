; simple6502 BIOS - Public Jump Table (ABI)
;
; Fixed entry-point addresses for the BIOS routines. External programs that run
; on the simple6502 should call these addresses rather than the BIOS's internal 
; labels, which move whenever the BIOS is rebuilt.
;
; The table lives at the start of ROM ($8000); each entry is a 3-byte JMP.
;
; CONTRACT: the table is APPEND-ONLY. Addresses here are frozen. New routines
; are added at the end (next free slot). 
;
; Usage from an assembly program:
;     .include "bios_jumptable.inc"
;     lda #'A'
;     jsr BIOS_SERIAL_OUT

; CARRY CONVENTION: the routines use the carry like the Apple II ROM, ProDOS and the Commodore KERNAL. Carry = 1 (SEC, BCS) means an
; error, a failure, or a done / end / nothing there condition. Carry = 0 (CLC, BCC) means success or normal continuation.
; A routine that cannot fail leaves the carry undefined. See docs/BIOS_MANUAL.md.
BIOS_JUMPTABLE = $8000              ; base address of the table

BIOS_COLD_START     = BIOS_JUMPTABLE + 0*3   ; $8000 cold start / reset
BIOS_MONITOR        = BIOS_JUMPTABLE + 1*3   ; $8003 enter WozMon
BIOS_SERIAL_OUT     = BIOS_JUMPTABLE + 2*3   ; $8006 transmit A over serial
BIOS_SERIAL_IN      = BIOS_JUMPTABLE + 3*3   ; $8009 receive byte (carry clear = byte in A, set = none)
BIOS_SERIAL_STR     = BIOS_JUMPTABLE + 4*3   ; $800C transmit null-terminated string @ PTR_TX
BIOS_SERIAL_HEX     = BIOS_JUMPTABLE + 5*3   ; $800F transmit A as two ASCII hex digits
BIOS_OUT_CRLF       = BIOS_JUMPTABLE + 6*3   ; $8012 transmit CR + LF
BIOS_SERIAL_POLL    = BIOS_JUMPTABLE + 7*3   ; $8015 receive byte, no echo (carry clear = byte in A, set = none)
BIOS_BASIC_COLD     = BIOS_JUMPTABLE + 8*3   ; $8018 cold start MS BASIC (new program, memory cleared)
BIOS_BASIC_WARM     = BIOS_JUMPTABLE + 9*3   ; $801B warm start MS BASIC (keeps the program and variables)
BIOS_LOAD           = BIOS_JUMPTABLE + 10*3  ; $801E reserved for the SD card LOAD (stub for now, just RTS)
BIOS_SAVE           = BIOS_JUMPTABLE + 11*3  ; $8021 reserved for the SD card SAVE (stub for now, just RTS)
BIOS_GET_TOCKS      = BIOS_JUMPTABLE + 12*3  ; $8024 read the TOCKS jiffy clock: A = low, X = middle, Y = high byte
; VIA port routines. The same convention in all four: X = VIA index (0 = VIA1), Y = port (0 = A, 1 = B).
; Returns:
; Carry clear = done/complete, set = failure (no such VIA, port is not 0 or 1).
; BIOS_VIA_READ A = read value 
BIOS_VIA_CONFIG     = BIOS_JUMPTABLE + 13*3 ; $8027 check VIA (X = VIA index), carry clear = found and initialized
BIOS_VIA_SET_DDR    = BIOS_JUMPTABLE + 14*3 ; $802A set DDR (X = VIA index, Y = port 0/1, A = DDR pattern, 1 = output)
BIOS_VIA_READ       = BIOS_JUMPTABLE + 15*3 ; $802D read port (X = VIA index, Y = port 0/1) -> returns A
BIOS_VIA_WRITE      = BIOS_JUMPTABLE + 16*3 ; $8030 write port (X = VIA index, Y = port 0/1, A = data)
BIOS_SERIAL_GETLINE = BIOS_JUMPTABLE + 17*3 ; $8033 read a line into IN_BUF (null-terminated). A = GETLINE_* flags (0 = defaults), returns Y = length (0..127)
; BIOS_SERIAL_GETLINE option flags (pass in A, OR them together). Enter ends the line with CR, so set the
; terminal to send CR or CR+LF: a terminal that sends only LF is not supported.
GETLINE_NOECHO      = %10000000         ; bit 7: do not echo the typed characters (passwords)
GETLINE_UPPER       = %01000000         ; bit 6: convert a-z to A-Z
GETLINE_PROMPT      = %00100000         ; bit 5: print the character in X as a prompt at the start of every line
BIOS_SERIAL_NIBBLE  = BIOS_JUMPTABLE + 18*3 ; $8036 transmit the low nibble of A as one ASCII hex digit (A = the digit on return, X and Y preserved)
BIOS_WOZ_RUNLINE    = BIOS_JUMPTABLE + 19*3 ; $8039 run the WozMon line at A (low) / X (high): null-terminated, UPPER CASE, < 255 chars. Carry clear = line run, set = bad input (or an L command with a checksum error). A, X, Y not preserved. The I and K commands do not return
BIOS_KRUSADER       = BIOS_JUMPTABLE + 20*3 ; $803C start Krusader, the editor/assembler/disassembler (monitor command K)
BIOS_IHEX_LOAD      = BIOS_JUMPTABLE + 21*3 ; $803F load an Intel HEX stream from serial into memory (the monitor L command). Prints OK or CKSUM ERR. Carry clear = OK, set = checksum error. A, X, Y not preserved
BIOS_IHEX_SAVE      = BIOS_JUMPTABLE + 22*3 ; $8042 send memory as an Intel HEX stream (the monitor S command): BIOS_IHEX_ADDR = first address, BIOS_IHEX_END = last address, inclusive, both in zero page. Carry clear. A, X, Y not preserved
BIOS_SERIAL_WAIT    = BIOS_JUMPTABLE + 23*3 ; $8045 wait for a byte from serial, no echo (blocking). A = the byte, X and Y preserved
BIOS_VERSION        = BIOS_JUMPTABLE + 24*3 ; $8048 the BIOS version: A = major, X = minor, Y = patch
BIOS_DELAY_MS       = BIOS_JUMPTABLE + 25*3 ; $804B wait A milliseconds (0-255, 0 returns at once). A, X, Y and the flags are preserved. Counts cycles at 1.8432 MHz, 1844 per ms + 43 per call
BIOS_REG_SAVE       = BIOS_JUMPTABLE + 26*3 ; $804E save A, X, Y, the flags and the stack pointer in BIOS_REG_A..BIOS_REG_P. A, X, Y and the flags are preserved



BIOS_SD_INIT        = BIOS_JUMPTABLE + 27*3 ; $8051 initialize the SD card (SPI mode) and set BIOS_SD_TYPE. Carry clear = card ready, set = failed (BIOS_SD_TYPE = SD_ERR, A = SD_E_INIT_* the step that failed). A, X, Y not preserved
BIOS_SD_READ_BLOCK  = BIOS_JUMPTABLE + 28*3 ; $8054 read the 512 byte block BIOS_SD_LBA into the buffer at BIOS_SD_BUF (BIOS_SD_BUF advances by 512). Carry clear = OK, set = error, A = SD_E_* or the card's code (see sd_card.s). A, X, Y not preserved
; Machine configuration byte, in zero page. One bit per peripheral: the BIOS sets it when it has
; found and initialized the peripheral. 
BIOS_MACHINE_CONFIG = $EA
; The SD card variables, in zero page. BIOS_SD_TYPE is the type of the SD card the BIOS found: one of the SD_* values below, the reset sets it to SD_ERR.
; BIOS_SD_BUF (2 bytes, low byte first) is the address of the 512 byte buffer of a block read or write, BIOS_SD_LBA (4 bytes, low byte first) is the block
; number. Set both before each call, the BIOS changes them.
BIOS_SD_TYPE        = $39
BIOS_SD_BUF         = $3A
BIOS_SD_LBA         = $3C
SD_ERR              = $00               ; no card, or the initialization failed
SD_MMC              = $01               ; MMC card
SD_SDSC             = $02               ; SD card up to 2 GB, byte addressed
SD_SDHC             = $03               ; SDHC and SDXC card, block addressed
; Error codes of the SD routines (carry set, code in A). The codes below $FD come from the card: $01-$0F is a data error token, $81-$FC is the R1 of the
; command with bit 7 set.
; The step that failed in BIOS_SD_INIT (carry set, in A). These are only for BIOS_SD_INIT, they are not codes of the card.
SD_E_INIT_CMD0      = $01               ; CMD0 did not get $01 after all the tries: no card, or it does not answer
SD_E_INIT_CMD8      = $02               ; CMD8 was answered but the voltage or the echo pattern is wrong
SD_E_INIT_ACMD41    = $03               ; CMD55 was refused, or the card did not become ready in time (ACMD41)
SD_E_INIT_OCR       = $04               ; CMD58 (read the OCR) failed
SD_E_INIT_BLKLEN    = $05               ; CMD16 (block size 512) failed
SD_E_INIT_MMC       = $06               ; an MMC card did not become ready in time (CMD1)
SD_E_RANGE          = $FD               ; BIOS_SD_READ_BLOCK: byte addressed card (SDSC, MMC) and the block number is too big (it must be below 2^23)
SD_E_NOT_INIT       = $FE               ; BIOS_SD_READ_BLOCK: the card was not initialized (BIOS_SD_TYPE is SD_ERR)
SD_E_TIMEOUT        = $FF               ; the card did not answer in time
; The range of BIOS_IHEX_SAVE, in zero page, 2 bytes each (low byte first). Set both before the call, the routine does not take registers. BIOS_IHEX_ADDR
; advances as the records go out. BIOS_IHEX_END comes first and BIOS_IHEX_ADDR follows it, so a caller that has its range in two adjacent pairs can
; copy it in one loop. WozMon uses these bytes as its own pointers, so its S command copies nothing.
BIOS_IHEX_END       = $30
BIOS_IHEX_ADDR      = $32
; The registers saved by BIOS_REG_SAVE, in zero page (the programs print them, WozMon has its own display). They share the bytes of the Intel HEX scratch: a load or a save,
; by any program, destroys them. BIOS_REG_SP is the stack pointer the caller has after the call returns, BIOS_REG_P the flags without the B flag.
BIOS_REG_A          = $34
BIOS_REG_X          = $35
BIOS_REG_Y          = $36
BIOS_REG_SP         = $37
BIOS_REG_P          = $38
; PTR_TX, in zero page: the string pointer of BIOS_SERIAL_STR (low byte first). The BIOS changes it when it prints its own messages.
BIOS_PTR_TX         = $E7
; BASIC_STARTED, in zero page: non-zero once BASIC has been cold started. A program that overwrites the BASIC
; variables (Krusader does) must clear it, so that the monitor I command cold starts BASIC.
BIOS_BASIC_STARTED  = $E9
; The line buffer of serial_getline and WozMon (IN_BUF in defines_simple6502.s, 128 bytes).
BIOS_IN_BUF         = $0200
BIOS_CFG_SERIAL     = %00000001         ; bit 0: on board serial port (ACIA) initialized
BIOS_CFG_VIA1       = %00000010         ; bit 1: VIA 1 found and initialized (the TOCKS clock runs)
BIOS_CFG_VIA2       = %00000100         ; bit 2: VIA 2 (reserved, nothing sets it yet)
; BRK vector, in zero page (2 bytes, low byte first). The IRQ handler jumps through it when the interrupt is a BRK.
; A, X and Y are as they were at the BRK and the stack holds P, PCL and PCH on top. The reset points it at
; an RTI, so a BRK is ignored until a program (such as Krusader) puts its own handler here.
BIOS_BRK_VECTOR     = $EC

; MS BASIC's own entry points, the two JMPs at the start of its ROM region
; (basic/header.s, BASROM at $DC00 in simple6502.cfg). The jump table slots above
; go there. basic/header.s checks at link time that BASIC really starts at these.
BASIC_COLD_START    = $DC00            ; cold start
BASIC_WARM_START    = $DC03            ; warm start (RESTART)
; WozMon's entry points, three JMPs at the start of its ROM region (wozmon/wozmon.s, MONITOR at $FF00 in simple6502.cfg).
; The BIOS reset jumps to the first, the jump table slots BIOS_MONITOR and BIOS_WOZ_RUNLINE go to the other two.
; wozmon/wozmon.s checks at link time that they really are there.
WOZMON_COLD_START   = $FF00            ; the BIOS reset: print the banner, then the monitor
WOZMON_START        = $FF03            ; the monitor (BIOS_MONITOR)
WOZMON_RUNLINE_START = $FF06           ; run a line (BIOS_WOZ_RUNLINE)
; Krusader's entry point, the first bytes of its ROM region (krusader.cfg, KRUSADER at $CC00).
; The jump table slot BIOS_KRUSADER goes there. Krusader checks at link time that it really starts here.
KRUSADER_START      = $CC00
