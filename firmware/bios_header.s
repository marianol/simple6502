; simple6502 BIOS header: the KERNAL style jump table (public ABI)
;
; Fixed-address entry points so external programs can call BIOS routines at
; stable addresses that never change as the BIOS internals grow.
;
; The table lives at the very start of ROM ($8000) and each entry is a 3-byte
; JMP. CONTRACT: entries are APPEND-ONLY. Never insert, reorder, or remove a
; slot - that would shift every entry below it and break existing binaries.
; Add new routines to the end only.
;
; CARRY CONVENTION: carry set (SEC, BCS) = error, failure or done / end / nothing there. Carry clear (CLC, BCC) = success or normal
; continuation, like the Apple II ROM, ProDOS and the Commodore KERNAL. See docs/BIOS_MANUAL.md.
;
; Slot  Address  Routine
; ----  -------  ----------------------------------------------------------
;  0    $8000    J_COLD_START  - cold start / reset entry
;  1    $8003    J_MONITOR     - enter WozMon monitor
;  2    $8006    J_SERIAL_OUT  - transmit A over serial
;  3    $8009    J_SERIAL_IN   - receive a byte (carry clear = data in A, set = none)
;  4    $800C    J_SERIAL_STR  - transmit null-terminated string @ PTR_TX
;  5    $800F    J_SERIAL_HEX  - transmit A as two ASCII hex digits
;  6    $8012    J_OUT_CRLF    - transmit CR+LF
;  7    $8015    J_SERIAL_POLL - receive a byte, no echo (carry clear = data in A, set = none)
;  8    $8018    J_BASIC_COLD  - cold start MS BASIC (new program, memory cleared)
;  9    $801B    J_BASIC_WARM  - warm start MS BASIC (keeps the program and variables)
; 10    $801E    J_LOAD        - reserved for the SD card LOAD (stub for now, just RTS)
; 11    $8021    J_SAVE        - reserved for the SD card SAVE (stub for now, just RTS)
; 12    $8024    J_GET_TOCKS   - read the TOCKS jiffy clock (A = low, X = middle, Y = high)
; 13    $8027    J_VIA_CONFIG  - check VIA (X = VIA index), carry clear = found
; 14    $802A    J_VIA_SET_DDR - set DDR (X = VIA index, Y = port 0/1, A = DDR pattern)
; 15    $802D    J_VIA_READ    - read port (X = VIA index, Y = port 0/1) -> A
; 16    $8030    J_VIA_WRITE   - write port (X = VIA index, Y = port 0/1, A = data)
; 17    $8033    J_SERIAL_GETLINE - read a line into IN_BUF (A = GETLINE_* flags, Y = length)
; 18    $8036    J_SERIAL_NIBBLE - transmit the low nibble of A as one ASCII hex digit
; 19    $8039    J_WOZ_RUNLINE - run the WozMon line at A (low) / X (high) (carry clear = line run, set = bad input)
; 20    $803C    J_KRUSADER    - start Krusader, the editor/assembler/disassembler
; 21    $803F    J_IHEX_LOAD   - load an Intel HEX stream from serial
; 22    $8042    J_IHEX_SAVE   - send memory as an Intel HEX stream (the range is in zero page, BIOS_IHEX_ADDR and BIOS_IHEX_END)
; 23    $8045    J_SERIAL_WAIT - wait for a byte from serial, no echo (A = the byte)
; 24    $8048    J_VERSION     - the BIOS version: A = major, X = minor, Y = patch
; 25    $804B    J_DELAY_MS    - wait A milliseconds (A, X, Y and the flags are kept)
; 26    $804E    J_REG_SAVE    - save A, X, Y, the flags and the stack pointer (all kept)
; 27    $8051    J_SD_INIT     - initialize the SD card, sets BIOS_SD_TYPE (carry clear = ready)
; 28    $8054    J_SD_READ_BLOCK - read the 512 byte block BIOS_SD_LBA into BIOS_SD_BUF (carry clear = OK, set = error, A = code)
;
; The equates for these addresses live in bios_jumptable.inc for programs to
; include. The .asserts at the end of this file stop the build if the two get
; out of sync, so when you append an entry here also add its equate there.
;

.segment "HEADER"
J_COLD_START:  jmp reset            ; slot 0  $8000
J_MONITOR:     jmp WOZMON_START     ; slot 1  $8003  WozMon's own entry, $FF03
J_SERIAL_OUT:  jmp serial_out       ; slot 2  $8006
J_SERIAL_IN:   jmp serial_in        ; slot 3  $8009
J_SERIAL_STR:  jmp serial_out_str   ; slot 4  $800C
J_SERIAL_HEX:  jmp serial_out_hex   ; slot 5  $800F
J_OUT_CRLF:    jmp out_crlf         ; slot 6  $8012
J_SERIAL_POLL: jmp serial_poll      ; slot 7  $8015
J_BASIC_COLD:  jmp BASIC_COLD_START ; slot 8  $8018  BASIC's own entry, $DC00
J_BASIC_WARM:  jmp BASIC_WARM_START ; slot 9  $801B  BASIC's own entry, $DC03
J_LOAD:        jmp bios_load        ; slot 10 $801E
J_SAVE:        jmp bios_save        ; slot 11 $8021
J_GET_TOCKS:   jmp bios_get_tocks   ; slot 12 $8024
J_VIA_CONFIG:  jmp via_config       ; slot 13 $8027
J_VIA_SET_DDR: jmp via_set_ddr      ; slot 14 $802A
J_VIA_READ:    jmp via_read         ; slot 15 $802D
J_VIA_WRITE:   jmp via_write        ; slot 16 $8030
J_SERIAL_GETLINE: jmp serial_getline ; slot 17 $8033
J_SERIAL_NIBBLE: jmp serial_out_nibble ; slot 18 $8036
J_WOZ_RUNLINE: jmp WOZMON_RUNLINE_START ; slot 19 $8039  WozMon's own entry, $FF06
J_KRUSADER:    jmp KRUSADER_START   ; slot 20 $803C  Krusader's own entry, $CC00
J_IHEX_LOAD:   jmp load_ihex        ; slot 21 $803F
J_IHEX_SAVE:   jmp save_ihex        ; slot 22 $8042
J_SERIAL_WAIT: jmp serial_in_raw    ; slot 23 $8045
J_VERSION:     jmp bios_version     ; slot 24 $8048
J_DELAY_MS:    jmp delay_ms         ; slot 25 $804B
J_REG_SAVE:    jmp reg_save         ; slot 26 $804E
J_SD_INIT:     jmp sd_init          ; slot 27 $8051
J_SD_READ_BLOCK: jmp sd_read_block  ; slot 28 $8054

; Keep MONITOR as an alias for existing code that referenced it.
MONITOR = J_MONITOR

; The table must match bios_jumptable.inc. The table is in a relocatable segment,
; so the linker checks these once it has placed HEADER at $8000.
.assert J_COLD_START  = BIOS_COLD_START,  lderror, "jump table slot 0 does not match bios_jumptable.inc"
.assert J_MONITOR     = BIOS_MONITOR,     lderror, "jump table slot 1 does not match bios_jumptable.inc"
.assert J_SERIAL_OUT  = BIOS_SERIAL_OUT,  lderror, "jump table slot 2 does not match bios_jumptable.inc"
.assert J_SERIAL_IN   = BIOS_SERIAL_IN,   lderror, "jump table slot 3 does not match bios_jumptable.inc"
.assert J_SERIAL_STR  = BIOS_SERIAL_STR,  lderror, "jump table slot 4 does not match bios_jumptable.inc"
.assert J_SERIAL_HEX  = BIOS_SERIAL_HEX,  lderror, "jump table slot 5 does not match bios_jumptable.inc"
.assert J_OUT_CRLF    = BIOS_OUT_CRLF,    lderror, "jump table slot 6 does not match bios_jumptable.inc"
.assert J_SERIAL_POLL = BIOS_SERIAL_POLL, lderror, "jump table slot 7 does not match bios_jumptable.inc"
.assert J_BASIC_COLD  = BIOS_BASIC_COLD,  lderror, "jump table slot 8 does not match bios_jumptable.inc"
.assert J_BASIC_WARM  = BIOS_BASIC_WARM,  lderror, "jump table slot 9 does not match bios_jumptable.inc"
.assert J_LOAD        = BIOS_LOAD,        lderror, "jump table slot 10 does not match bios_jumptable.inc"
.assert J_SAVE        = BIOS_SAVE,        lderror, "jump table slot 11 does not match bios_jumptable.inc"
.assert J_GET_TOCKS   = BIOS_GET_TOCKS,   lderror, "jump table slot 12 does not match bios_jumptable.inc"
.assert J_VIA_CONFIG  = BIOS_VIA_CONFIG,  lderror, "jump table slot 13 does not match bios_jumptable.inc"
.assert J_VIA_SET_DDR = BIOS_VIA_SET_DDR, lderror, "jump table slot 14 does not match bios_jumptable.inc"
.assert J_VIA_READ    = BIOS_VIA_READ,    lderror, "jump table slot 15 does not match bios_jumptable.inc"
.assert J_VIA_WRITE   = BIOS_VIA_WRITE,   lderror, "jump table slot 16 does not match bios_jumptable.inc"
.assert J_SERIAL_GETLINE = BIOS_SERIAL_GETLINE, lderror, "jump table slot 17 does not match bios_jumptable.inc"
.assert J_SERIAL_NIBBLE = BIOS_SERIAL_NIBBLE, lderror, "jump table slot 18 does not match bios_jumptable.inc"
.assert J_WOZ_RUNLINE = BIOS_WOZ_RUNLINE, lderror, "jump table slot 19 does not match bios_jumptable.inc"
.assert J_KRUSADER    = BIOS_KRUSADER,    lderror, "jump table slot 20 does not match bios_jumptable.inc"
.assert J_IHEX_LOAD   = BIOS_IHEX_LOAD,   lderror, "jump table slot 21 does not match bios_jumptable.inc"
.assert J_IHEX_SAVE   = BIOS_IHEX_SAVE,   lderror, "jump table slot 22 does not match bios_jumptable.inc"
.assert J_SERIAL_WAIT = BIOS_SERIAL_WAIT, lderror, "jump table slot 23 does not match bios_jumptable.inc"
.assert J_VERSION     = BIOS_VERSION,     lderror, "jump table slot 24 does not match bios_jumptable.inc"
.assert J_DELAY_MS    = BIOS_DELAY_MS,    lderror, "jump table slot 25 does not match bios_jumptable.inc"
.assert J_REG_SAVE    = BIOS_REG_SAVE,    lderror, "jump table slot 26 does not match bios_jumptable.inc"
.assert J_SD_INIT     = BIOS_SD_INIT,     lderror, "jump table slot 27 does not match bios_jumptable.inc"
.assert J_SD_READ_BLOCK = BIOS_SD_READ_BLOCK, lderror, "jump table slot 28 does not match bios_jumptable.inc"
.assert REG_A = BIOS_REG_A, lderror, "REG_A in zeropage.s does not match BIOS_REG_A in bios_jumptable.inc"
.assert REG_X = BIOS_REG_X, lderror, "REG_X in zeropage.s does not match BIOS_REG_X in bios_jumptable.inc"
.assert REG_Y = BIOS_REG_Y, lderror, "REG_Y in zeropage.s does not match BIOS_REG_Y in bios_jumptable.inc"
.assert REG_SP = BIOS_REG_SP, lderror, "REG_SP in zeropage.s does not match BIOS_REG_SP in bios_jumptable.inc"
.assert REG_P = BIOS_REG_P, lderror, "REG_P in zeropage.s does not match BIOS_REG_P in bios_jumptable.inc"
.assert IHEX_END = BIOS_IHEX_END, lderror, "IHEX_END in zeropage.s does not match BIOS_IHEX_END in bios_jumptable.inc"
.assert IHEX_ADDR = BIOS_IHEX_ADDR, lderror, "IHEX_ADDR in zeropage.s does not match BIOS_IHEX_ADDR in bios_jumptable.inc"
.assert IHEX_ADDR = IHEX_END + 2, lderror, "IHEX_ADDR must follow IHEX_END (Krusader copies both in one loop)"
.assert PTR_TX = BIOS_PTR_TX, lderror, "PTR_TX in zeropage.s does not match BIOS_PTR_TX in bios_jumptable.inc"
.assert MACHINE_CONFIG = BIOS_MACHINE_CONFIG, lderror, "MACHINE_CONFIG in zeropage.s does not match BIOS_MACHINE_CONFIG in bios_jumptable.inc"
.assert BRK_VECTOR = BIOS_BRK_VECTOR, lderror, "BRK_VECTOR in zeropage.s does not match BIOS_BRK_VECTOR in bios_jumptable.inc"
.assert BASIC_STARTED = BIOS_BASIC_STARTED, lderror, "BASIC_STARTED in zeropage.s does not match BIOS_BASIC_STARTED in bios_jumptable.inc"
.assert SD_TYPE = BIOS_SD_TYPE, lderror, "SD_TYPE in zeropage.s does not match BIOS_SD_TYPE in bios_jumptable.inc"
.assert SD_BUF = BIOS_SD_BUF, lderror, "SD_BUF in zeropage.s does not match BIOS_SD_BUF in bios_jumptable.inc"
.assert SD_LBA = BIOS_SD_LBA, lderror, "SD_LBA in zeropage.s does not match BIOS_SD_LBA in bios_jumptable.inc"
.assert IN_BUF = BIOS_IN_BUF, lderror, "IN_BUF in defines_simple6502.s does not match BIOS_IN_BUF in bios_jumptable.inc"
