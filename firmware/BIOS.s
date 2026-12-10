; simple6502 BIOS ROM 
; Written by Mariano Luna, 2024
; License: BSD-3-Clause
; https://opensource.org/license/bsd-3-clause

.setcpu "65C02"                 ; That's what we got
.debuginfo +

VERSION_MAJOR = 0               ; The version number. BIOS_VERSION returns these three numbers
VERSION_MINOR = 20
VERSION_PATCH = 0
.define VERSION .sprintf("%d.%d.%d", VERSION_MAJOR, VERSION_MINOR, VERSION_PATCH)   ; and the banner has the text

.include "defines_simple6502.s" ; Include HW Constants and Labels
.include "zeropage.s"           ; Zero page map 
.include "bios_jumptable.inc"   ; Include BIOS jump table constants


; ROM START $8000 
; ## BIOS Jump Table ##
.include "bios_header.s"        ; Fixed-address jump table at the start of ROM 

; ## BIOS Code Start ##
.segment "BIOS"  
  ; Write an identifier in the rom to see when dumping the ROM which one you have
  .byte "BIOS-simple6502-v"
  .byte VERSION

; Reset Vector Start - BIOS Cold Start
reset:
  sei               ; 78      disable interrupts 
  cld               ; D8      turn decimal mode off
  ; Memory Check: Zero Page and Stack (Page 1) on error jumps to post_fail.
  ; These have to run BEFORE the stack is used so we can test Page 1

  ; Test Zero Page ($0000-$00FF): checkerboard $55 then $AA
  ldx #0
@zp_55:
  lda #$55
  sta $00,x
  cmp $00,x
  bne post_fail
  inx
  bne @zp_55
@zp_aa:
  lda #$AA
  sta $00,x         ; x wrapped back to 0
  cmp $00,x
  bne post_fail
  inx
  bne @zp_aa

  ; Test Stack page / Page 1 ($0100-$01FF): checkerboard $55 then $AA
  ldx #0
@sp_55:
  lda #$55
  sta $0100,x
  cmp $0100,x
  bne post_fail
  inx
  bne @sp_55
@sp_aa:
  lda #$AA
  sta $0100,x       ; x wrapped back to 0
  cmp $0100,x
  bne post_fail
  inx
  bne @sp_aa

  ; ZP and stack are good - carry on.
  ; Initialize ZP variables, the ZP test left $AA
  stz BASIC_STARTED   ; BASIC has not been started 
  stz MACHINE_CONFIG  ; no peripheral is initialized yet
  stz SD_TYPE         ; no SD card found yet (SD_ERR)
  stz RAM_SIZE_L      ; POST will initialize this
  stz RAM_SIZE_H
  lda #<brk_default   ; a BRK does nothing until a program sets its own handler
  sta BRK_VECTOR
  lda #>brk_default
  sta BRK_VECTOR+1
  ldx #$FF          ; A2 FF
  txs               ; 9A      set the stack start
  jsr post          ; do the rest of POST (RAM walk)
  jsr serial_init   ; init ACIA # IO_8
  jsr via_init      ; detect + init VIA1 (carry clear = found)
  ; Print startup message (BIOS banner)
  lda #<startupMessage 
  sta PTR_TX
  lda #>startupMessage
  sta PTR_TX_H
  jsr serial_out_str
  ; If VIA1 was detected, announce it "## VIA1 on $7F20"
  jsr via1_report
  cli               ; enable IRQs now that handlers/VIA are set up
  ; BIOS init complete 
  jmp WOZMON_COLD_START ; give control to the monitor (its own module, wozmon/, at $FF00)



; ### Subroutines ### 

; post_fail:
; Reached when the early ZP, Stack, or POST Mem test fails. 
; Serial is NOT up yet and we have no onboard failure indicator (LED/beeper) 
; in rev 1.6 of the SBC hardware so as a placeholder, we signal the fault on 
; the DATA BUS: repeatedly writing $01 then $00 to a Zero Page location drives 
; D0 with a ~1 kHz pattern (D1-D7 idle low) that can be caught with a scope 
; This never returns - a failed mem check is terminal.
;
; The position of this routine is critical so the ZP/stack and POST checks can
; reach it with a branch (6502 branch has to be -128 to +127 bytes from where 
; is called. Routine uses no ZP and no stack since those may have failed.
post_fail:
  lda #$01
  sta ZP_START          ; write 1 -> D0 high on the bus
  ldx #$B6              ; 182 -> ~half period delay (~500 us)
@fh:
  dex
  bne @fh
  lda #$00
  sta ZP_START          ; write 0 -> D0 low on the bus
  ldx #$B6
@fl:                    ; this is badly written will tighten it up once I test on the board
  dex
  bne @fl
  bra post_fail         ; loop forever (fault beacon)

; post:
; Power on Self Test, runs after the early ZP/stack test, so we can trust both. 
post: 
  ; Walk RAM from $0200 up, store top of RAM in RAM_SIZE 
  ; RAM_SIZE is set to the first non-RAM address (top usable RAM address + 1).
  ; Checkerboard-test each byte ($55 then $AA) and read it back. Stop at the
  ; first byte that fails or when we reach the I/O space at $7F00. 
  POST_PTR = $10        ; Use ZP for RAM-walk pointer, 2 bytes
  lda #$00
  sta POST_PTR          ; pointer low  = $00
  lda #$02
  sta POST_PTR+1        ; pointer high = $02  -> start at $0200
@ram_walk:
  ; stop once we reach I/O space ($7F00)
  lda POST_PTR+1
  cmp #$7F
  beq @ram_done         ; high byte $7F and low byte $00 -> at $7F00
  ldy #0
  lda #$55              ; pattern 1
  sta (POST_PTR),y
  lda (POST_PTR),y
  cmp #$55
  bne @ram_done         ; readback failed -> end of RAM
  lda #$AA              ; pattern 2
  sta (POST_PTR),y
  lda (POST_PTR),y
  cmp #$AA
  bne @ram_done         ; readback failed -> end of RAM
  ; byte good, advance pointer
  inc POST_PTR
  bne @ram_walk
  inc POST_PTR+1
  bra @ram_walk
@ram_done:
  ; POST_PTR now points one past the last good RAM byte -> store as RAM_SIZE
  lda POST_PTR
  sta RAM_SIZE_L
  lda POST_PTR+1
  sta RAM_SIZE_H
  rts

; ### VIA Routines ###

; via_init:
; Detect VIA1 (on the external I/O card, $7F20) and, if present, set up
; Timer 1 as a free-running ~10ms periodic interrupt that drives the TOCKS
; jiffy clock (incremented in the IRQ handler).
;
; Detection: DDRB is a plain read/write register with no external side effect
; on the value stored, so we write two patterns ($55, $AA) and read them back.
; An absent card reads back open-bus / mirror values and will fail one of the
; two checks.
;
; Returns carry clear if the VIA responded, set if not, and sets (or clears)
; BIOS_CFG_VIA1 in MACHINE_CONFIG. Leaves IRQs enabled on the VIA only when present.
; TOCKS is cleared first of all, so it reads 0 even when there is no VIA and the
; clock never runs, instead of whatever the memory tests left there.
; Overwrites A, X.
via_init:
  stz TOCKS_L           ; clear the 3-byte TOCKS jiffy counter
  stz TOCKS_M
  stz TOCKS_H
  ; --- presence check on DDRB ---
  lda #$55
  sta VIA1_DDRB
  cmp VIA1_DDRB
  bne @absent
  lda #$AA              ; the complement: every bit is tested as 0 and as 1
  sta VIA1_DDRB
  cmp VIA1_DDRB
  bne @absent
  ; --- VIA present --
  ; configure Timer 1 free-run interrupt @ ~10ms 
  lda #$00
  sta VIA1_DDRB         ; leave Ports as inputs (benign default)
  sta VIA1_DDRA
  ; disable all VIA interrupt sources first
  lda #VIA_IER_CLR_ALL
  sta VIA1_IER
  ; ACR: Timer 1 continuous (free-run), PB7 output off
  lda #VIA_ACR_T1_FREERUN
  sta VIA1_ACR
  ; load Timer 1 latch/counter for the ~10ms period
  lda #<VIA_T1_10MS
  sta VIA1_T1CL         ; writing T1C-L loads the low latch
  lda #>VIA_T1_10MS
  sta VIA1_T1CH         ; writing T1C-H loads high latch + starts T1
  ; enable the Timer 1 interrupt
  lda #VIA_IER_T1_ENABLE
  sta VIA1_IER
  lda #BIOS_CFG_VIA1
  tsb MACHINE_CONFIG    ; record that VIA1 is initialized
  clc                   ; carry clear = found
  rts
@absent:                ; no VIA1 found
  stz VIA1_DDRB         ; restore a benign DDRB (inputs)
  lda #BIOS_CFG_VIA1
  trb MACHINE_CONFIG    ; make sure the bit is clear
  sec                   ; carry set = not found
  rts

; via1_report:
; If VIA1 was detected, send on serial ## VIA1 on $7F20 
; Does nothing if the VIA is absent. Overwrites A, Y.
via1_report:
  lda MACHINE_CONFIG
  and #BIOS_CFG_VIA1
  beq @done             ; bit not set so no VIA1 
  lda #<viaMessage
  sta PTR_TX
  lda #>viaMessage
  sta PTR_TX_H
  jsr serial_out_str
@done:
  rts

; ### VIA ports ###

; via_config, via_set_ddr, via_read, via_write:
; Public VIA port routines, reached through BIOS_VIA_CONFIG, BIOS_VIA_SET_DDR, BIOS_VIA_READ
; and BIOS_VIA_WRITE. 
; They all use the same convention:
;   X = VIA index (0 = VIA1, 1 = VIA2, etc.)
;   Y = Port (0 = port A, 1 = port B)
;   A = Data (the DDR pattern (via_set_ddr) or the data to write (via_write)
;   Returns: Carry set = Fail ; clear = complete. On fail the routine does nothing.
;
;   Always Fails if the VIA is not one the BIOS found and initialized at boot (MACHINE_CONFIG), or if
;   the port is not 0 or 1.

; via_config: 
; carry set if VIA X was found and initialized at boot, clear if not.
; An index with no VIA behind it (VIA_COUNT and up) is "not found".
; A, X, and Y are preserved
via_config:
    pha
    cpx #VIA_COUNT        ; carry set if the index is too high, that is the failure
    bcs @done
    lda MACHINE_CONFIG
    and via_cfg_mask,x    ; this VIA's bit
    beq @absent
    clc                   ; found
    bra @done
@absent:
    sec                   ; no via found
@done:
    pla                   ; does not touch carry
    rts

; The MACHINE_CONFIG bit of each VIA, by VIA index
via_cfg_mask:
    .byte BIOS_CFG_VIA1
    ; .byte BIOS_CFG_VIA2
via_cfg_mask_end:
.assert via_cfg_mask_end - via_cfg_mask = VIA_COUNT, error, "via_cfg_mask must have VIA_COUNT entries"

; via_select: carry clear if VIA X exists and Y is a port (0 or 1), set if not.
; A, X, and Y are preserved
via_select:
    jsr via_config
    bcs @done
    cpy #2                ; carry set if Y is 2 or more
@done:
    rts

; via_set_ddr: 
;   write the DDR pattern in A to port Y of VIA X.
via_set_ddr:
    jsr via_select        ; check the VIA exists and the port is in range
    bcs @done
    cpy #1
    beq @port_b
    sta VIA1_DDRA         ; Y = 0 Port A
    clc
    rts
@port_b:
    sta VIA1_DDRB         ; Y = 1 Port B
    clc
@done:
    rts

; via_read: 
;   read port Y of VIA X, the value comes back in A.
via_read:
    jsr via_select
    bcs @done
    cpy #1
    beq @port_b
    lda VIA1_PORTA        ; Y = 0
    clc
    rts
@port_b:
    lda VIA1_PORTB        ; Y = 1
    clc
@done:
    rts

; via_write: 
;   write A to port Y of VIA X.
via_write:
    jsr via_select
    bcs @done
    cpy #1
    beq @port_b
    sta VIA1_PORTA        ; Y = 0
    clc
    rts
@port_b:
    sta VIA1_PORTB        ; Y = 1
    clc
@done:
    rts

; ### TOCKS (jiffy clock) ###
; TOCKS are a jiffy like clock that relies on VIA1 Timer 1. 
; It generates one IRQ every ~10ms, these ticks are counted by irq_handler and stored
; the 3-byte in the ZP TOCKS variable

; bios_get_tocks:
; Read the 24-bit TOCKS jiffy clock in a safe way. The interrupt can trigger and increment 
; TOCKS between two reads of its three bytes if that increment has a carry it will read a 
; wrong value. This routine masks the interrupt for the three loads, a few cycles, so the 
; three bytes are from the same moment.
; The clock only runs if VIA1 was found (BIOS_CFG_VIA1 in MACHINE_CONFIG).
;
; Returns A = low byte, X = middle byte, Y = high byte.
;
bios_get_tocks:
  php               ; keep the caller's interrupt state
  sei               ; no tick between the three loads
  lda TOCKS_L
  ldx TOCKS_M
  ldy TOCKS_H
  plp               ; back to the caller's interrupt state
  rts

; ### Serial Routines ###
; Initializes the on board serial interface 
; Reset and set config for the ACIA. Init the RX buffer pointer.
; Sets BIOS_CFG_SERIAL in MACHINE_CONFIG.
serial_init:
  lda #ACIA_RESET
  sta ACIA_CONTROL
  lda #ACIA_CFG_28    ; 28800 8,N,1, see defines file for options
  sta ACIA_CONTROL
  ; Init the RX buffer pointers
  lda #0
  sta PTR_RD_RX_BUF
  sta PTR_WR_RX_BUF
  lda #BIOS_CFG_SERIAL
  tsb MACHINE_CONFIG  ; record that the serial port is initialized
  rts


; serial_out:
; Transmit the char in the A Register via the on board
; serial ACIA TTL-RS232
; This routine uses polling mode and will wait until the ACIA 
; TX Data Register (TXDR) bit 1 is Empty to send the character. 
serial_out:  
  pha
  poll_acia: ; polling mode until ready to TX
    lda ACIA_STATUS 
    and #ACIA_TDRE     ; looking at Bit 1 TX Data Register Empty > High = Empty
    beq poll_acia      ; polling loop if empty
  pla
  sta ACIA_DATA        ; output char in A to TDRE
  rts

; serial_poll:
; Non-blocking, NON-echoing read of the ACIA. Checks whether a byte is
; waiting and returns immediately either way.
; - Byte waiting: byte in A, Carry clear
; - Nothing waiting: Carry set (A is undefined)
; - X, Y preserved
; Intended for programs that poll the keyboard (BASIC GET / Ctrl-C check,
; games, editors) and do their own echoing.
serial_poll:
  lda ACIA_STATUS
  and #ACIA_RDRF    ; look at Bit 0 RX Data Register Full > High = Full
  beq @no_data      ; nothing in the RX Buffer
  lda ACIA_DATA     ; load the byte to A
  clc               ; we have data: carry clear, success
  rts
@no_data:
  sec               ; no data: carry set, like a time out
  rts

; serial_in: 
; Takes the byte received by that ACIA and returns it in A (accumulator)  
; if a byte was received clears the Carry Flag, if not it sets it
; Same as serial_poll, but echoes the received byte back to the terminal.
; - A holds the received byte on return
; - X, Y preserved
serial_in:
  jsr serial_poll   ; non-blocking read, no echo
  bcs @no_data      ; nothing received, carry already set
  jsr serial_out    ; echo back (returns the byte in A)
  clc               ; we have data: carry clear
@no_data:
  rts

; serial_in_raw:
; Blocking read of one byte from the ACIA into A. No echo, no buffering.
; Spins until a byte is available in the RX Data Register.
; Used by the Intel HEX loader where we parse before echoing.
; - A holds the received byte on return
; - X, Y preserved
serial_in_raw:
  lda ACIA_STATUS
  and #ACIA_RDRF    ; Bit 0 RX Data Register Full > High = Full
  beq serial_in_raw ; wait for a byte
  lda ACIA_DATA     ; load the byte to A
  rts

; serial_out_str:
; Sends the a null terminated string via serial
; uses the ZP variable PTR_TX (PTR_TX_L + PTR_TX_H) as the pointer 
; to the string memory location
; - Y register is not preserved
serial_out_str:
  ldy #0
  @loop:
    lda (PTR_TX),y
    beq @null_found
    jsr serial_out
    iny
    bra @loop
  @null_found:
  rts

; serial_getline:
; Read a line of text ending in CR from serial into IN_BUF
; IN_BUF has a max 128 chars (127 + null terminator)
;
; Inputs:  A = option flags (0 = defaults: echo on, no case conversion)
;              GETLINE_NOECHO ($80) do not echo typed characters or backspaces
;                             (e.g. passwords). The newlines and the '*' that
;                             Escape prints are still sent.
;              GETLINE_UPPER  ($40) store and echo a-z as A-Z
;              GETLINE_PROMPT ($20) X = the prompt character: it is printed at the start
;                             of every line, also after Escape restarts the line.
;          The user types on the serial terminal.
; Outputs: IN_BUF contains null-terminated string (CR/LF stripped)
;          Y = length of string (0..127)
; Clobbers: A, Y. X is preserved. Uses GETLINE_FLAGS in zero page.
;
; Keys: CR ends the line, BS or DEL delete the last character, ESC cancels the
; line and starts over, other control characters are ignored. When the buffer
; is full further characters are dropped and a Bell is sent.
;
; Terminal setup: a line ends ONLY with CR. A terminal that sends LF alone is
; not supported (the LF is ignored and the line never ends). Set the terminal
; to send CR or CR+LF when Enter is pressed.
serial_getline:
        sta GETLINE_FLAGS       ; Keep the option flags (bit 7 = no echo, bit 6 = uppercase, bit 5 = prompt)
  @restart:
        jsr out_crlf            ; Start on a fresh line
        lda GETLINE_FLAGS
        and #GETLINE_PROMPT     ; Prompt requested?
        beq @no_prompt
        txa                     ; X = the prompt character
        jsr serial_out
  @no_prompt:
        ldy #$00                ; Buffer index = 0
  @poll:
        jsr serial_in_raw       ; Wait for an incoming byte (no echo)
        ; --- Check Control Characters ---
        cmp #CR                 ; Enter / Return?
        beq @done
        cmp #LF                 ; Ignore stray LF if terminal sends CR+LF
        beq @poll
        cmp #ESC                ; Escape? (Cancel & reset line, like Wozmon)
        beq @escape
        ; treat backspace and delete the same way
        cmp #BS                 ; Backspace ($08)?
        beq @backspace
        cmp #DEL                ; Delete ($7F)?
        beq @backspace
        ; --- Filter Non-Printable Characters ---
        cmp #SPACE              ; Ignore other control chars (< $20)
        bcc @poll
        ; --- Enforce Buffer Limit ---
        cpy #BUF_LEN            ; Is buffer full (127 chars)?
        bcc @room               ; No, keep the character
        lda #BEL                ; Yes, drop the character and ring the bell
        jsr serial_out
        bra @poll
  @room:
        ; --- Optional upper case conversion ---
        bit GETLINE_FLAGS       ; V flag = bit 6 (uppercase), N flag = bit 7 (no echo)
        bvc @store
        cmp #'a'                ; Only a-z are converted
        bcc @store
        cmp #'z'+1
        bcs @store
        and #$DF                ; Clear bit 5: a-z -> A-Z
  @store:
        sta IN_BUF,Y            ; Save to buffer
        bit GETLINE_FLAGS       ; N flag = bit 7 (no echo)
        bmi @next               ; No echo requested
        jsr serial_out          ; Echo character back to terminal
  @next:
        iny                     ; Advance buffer index
        bra @poll               ; Always loops (Y <= 127)
  @backspace:
        tya                     ; Already at start of line? (sets Z from Y)
        beq @poll               ; Nothing to delete, ignore
        dey                     ; Move buffer index back 1
        bit GETLINE_FLAGS       ; N flag = bit 7 (no echo)
        bmi @poll               ; Nothing was echoed, so nothing to undo on screen
        lda #BS                 ; Erase the character on screen: BS moves the cursor
        jsr serial_out          ; left, SPACE overwrites it, BS moves back again
        lda #SPACE
        jsr serial_out
        lda #BS
        jsr serial_out
        bra @poll
  @escape:
        lda #'*'                ; Print '*' to indicate line canceled and starts again
        jsr serial_out
        bra @restart            ; New line and reset index to 0, keeps the flags
  @done:
        lda #$00                ; Null-terminate the string in IN_BUF
        sta IN_BUF,Y
        jsr out_crlf            ; Move cursor to next line before returning
        rts
; # Helper Routines for Serial Comms

; serial_out_hex:
; Transmit the value of the A Register as ASCII HEX byte
; Sends the high nibble through serial_out_nibble, then falls into it for the low nibble.
serial_out_hex:
  pha             ; keep the register for further manipulation
  lsr             ; process the high nibble (MSD) shifting it to the low nibble
  lsr
  lsr
  lsr
  jsr serial_out_nibble ; send the MSD
  pla             ; get the original value back, and send the low nibble (LSD) the same way
; serial_out_nibble:
; Transmit the low nibble of A as one ASCII hex digit (0-9, A-F). The high nibble is ignored.
; Returns with the digit in A, X and Y are preserved. This is the PRHEX of WozMon.
serial_out_nibble:
  and #$0F        ; Mask LSD for hex print.
  ora #$30        ; this is like adding $30 > ASCII numbers start at $30 the OR %00110000 sets the high bits shifting the hex value to the right place.
  cmp #$3A        ; is less than '9' $39
  bcc @done       ; A is < 9 ($3A) so we already have the ASCII of the number
  adc #$06        ; A is > 9 ($3A) so add 6 + carry (carry is set by CMP) to offset for letters (A $41 - F $46)
@done:
  jmp serial_out  ; send it, and return to the caller from there

; out_crlf
; Transmit a CR+LF > $0D,$0A 
; Preserves all registers
out_crlf:
  pha
  lda #CR 
  jsr serial_out
  lda #LF 
  jsr serial_out
  pla
  rts

; ### Intel HEX Load/Save ###

; load_ihex:
; Receive an Intel HEX stream from the serial port and store it in memory.
; Each data record (type 00) is written at the 16-bit address carried in the
; record itself. A record checksum is verified; on mismatch the load aborts 
; with an error message. An EOF record (type 01) ends the load with "OK".
; Returns carry clear when the load ended with the EOF record, carry set on a checksum error.
; Record: ':' LL AAAA TT <data...> CC   (all hex ASCII)
; Uses IHEX_* zero page scratch. Overwrites A, X, Y.
load_ihex:
  ; prompt
  lda #<loadMsg
  sta PTR_TX
  lda #>loadMsg
  sta PTR_TX_H
  jsr serial_out_str
@next_record:
  jsr serial_in_raw     ; wait for start-of-record
  cmp #':'
  bne @next_record      ; ignore anything until a ':' (CR/LF between records)
  stz IHEX_SUM          ; reset running checksum (65C02 stz)
  jsr get_hex_byte      ; LL  byte count
  sta IHEX_LEN
  jsr get_hex_byte      ; AAAA high byte of address
  sta IHEX_ADDR_H
  jsr get_hex_byte      ; AAAA low byte of address
  sta IHEX_ADDR_L
  jsr get_hex_byte      ; TT  record type
  sta IHEX_TYPE
  ; data bytes. Only type 00 records are written to memory; any other record
  ; type (e.g. 04 extended linear address) is still read so its checksum is
  ; validated, but the bytes are discarded.
  ldy #0
@data_loop:
  cpy IHEX_LEN
  beq @read_checksum
  jsr get_hex_byte      ; one data byte (also folds into IHEX_SUM)
  ldx IHEX_TYPE         ; store only for data records (type 00)
  bne @skip_store
  sta (IHEX_ADDR),y     ; store at record address + index
@skip_store:
  iny
  bra @data_loop
@read_checksum:
  jsr get_hex_byte      ; CC  record checksum byte
  ; At this point IHEX_SUM = (sum of all record bytes incl checksum) & $FF.
  ; A valid record makes that total zero.
  lda IHEX_SUM
  bne @bad_checksum
  ; record good - was it the EOF record?
  lda IHEX_TYPE
  cmp #$01
  beq @done
  bra @next_record
@done:
  lda #<okMsg
  sta PTR_TX
  lda #>okMsg
  sta PTR_TX_H
  jsr serial_out_str
  clc               ; loaded, carry clear
  rts
@bad_checksum:
  lda #<errMsg
  sta PTR_TX
  lda #>errMsg
  sta PTR_TX_H
  jsr serial_out_str
  jsr discard_input ; the rest of the file is still coming: do not let it reach the program that asked for the load
  sec               ; checksum error, carry set (the records before it are in memory)
  rts
; discard_input:
; Reads and throws away what arrives on the serial port until the line has been quiet for about 100 ms
; (the count starts again with every byte). Used after an error in a stream that is still being sent,
; so that the rest of it does not end up as keyboard input. Overwrites A, X, Y.
discard_input:
  ldy #$40          ; 64 * 256 passes of 13 cycles is about 115 ms at 1.8432 MHz
  ldx #$00
@wait:
  lda ACIA_STATUS
  and #ACIA_RDRF    ; a byte waiting?
  bne @byte
  dex
  bne @wait
  dey
  bne @wait
  rts               ; quiet for the whole time
@byte:
  lda ACIA_DATA     ; discard it and start counting again
  ldy #$40
  ldx #$00
  bra @wait

; bios_version: BIOS_VERSION
; Returns the version of the BIOS: A = major, X = minor, Y = patch (0.20.0 is A=0, X=20, Y=0).
bios_version:
  lda #VERSION_MAJOR
  ldx #VERSION_MINOR
  ldy #VERSION_PATCH
  rts
; save_ihex: BIOS_IHEX_SAVE
; Emit memory as an Intel HEX stream over the serial port.
; The range is in zero page: IHEX_ADDR (the first address) and IHEX_END (the last one, inclusive), set by the caller.
; Returns carry clear, it cannot fail.
; Writes 16-byte type 00 data records followed by a type 01 EOF record.
; Uses IHEX_* zero page scratch. Overwrites A, X, Y.
save_ihex:
  ; IHEX_ADDR is the working pointer: it advances to the end while dumping.
  jsr out_crlf
@line:
  ; bytes remaining = end - start ; stop once start > end
  lda IHEX_ADDR_H
  cmp IHEX_END_H
  bcc @emit_line        ; start high < end high -> more to do
  bne @eof              ; start high > end high -> done
  lda IHEX_ADDR_L
  cmp IHEX_END_L
  beq @emit_line        ; equal: still one byte to emit this pass
  bcc @emit_line        ; start low < end low -> more to do
  bra @eof              ; start > end -> done
@emit_line:
  ; decide this record's length: min(16, end-start+1)
  ; compute remaining low estimate; simplest robust approach: emit up to 16
  ; bytes but stop at end address inside the loop.
  stz IHEX_SUM
  lda #':'
  jsr serial_out
  ; byte count placeholder handling: we count as we go, so first figure length
  jsr @calc_len         ; -> IHEX_LEN (1..16)
  lda IHEX_LEN
  jsr put_hex_byte      ; LL
  lda IHEX_ADDR_H
  jsr put_hex_byte      ; AAAA hi
  lda IHEX_ADDR_L
  jsr put_hex_byte      ; AAAA lo
  lda #$00
  jsr put_hex_byte      ; TT = 00 data
  ldy #0
@save_data:
  cpy IHEX_LEN
  beq @save_cksum
  lda (IHEX_ADDR_L),y
  jsr put_hex_byte
  iny
  bra @save_data
@save_cksum:
  ; checksum = two's complement of sum so far
  lda IHEX_SUM
  eor #$FF
  inc
  jsr put_hex_byte
  jsr out_crlf
  ; advance start by IHEX_LEN
  lda IHEX_ADDR_L
  clc
  adc IHEX_LEN
  sta IHEX_ADDR_L
  bcc @line
  inc IHEX_ADDR_H
  bra @line
@eof:
  ; EOF record :00000001FF
  lda #<eofRec
  sta PTR_TX
  lda #>eofRec
  sta PTR_TX_H
  jsr serial_out_str
  clc               ; it cannot fail: carry clear
  rts
; @calc_len: how many bytes to emit this record (1..16), bounded by end addr
@calc_len:
  ; remaining = end - start (16-bit). If remaining+1 >= 16 use 16 else remaining+1
  ; compute end - start
  lda IHEX_END_L
  sec
  sbc IHEX_ADDR_L
  sta IHEX_TMP          ; low of (end-start)
  lda IHEX_END_H
  sbc IHEX_ADDR_H              ; high of (end-start)
  bne @full             ; high byte nonzero -> at least 256 left, use 16
  lda IHEX_TMP
  cmp #15               ; remaining low >= 15 ? (remaining+1 >= 16)
  bcc @partial
@full:
  lda #16
  sta IHEX_LEN
  rts
@partial:
  lda IHEX_TMP          ; remaining (end-start), bytes left-1
  inc                   ; +1 to make it inclusive count
  sta IHEX_LEN
  rts

; delay_ms: BIOS_DELAY_MS
; Wait for A milliseconds and do nothing else. A = 0 returns at once and 255 is the longest wait (call it
; again for more). A, X, Y and ALL the flags come back as they were. It waits by counting cycles, so it
; assumes the 1.8432 MHz clock of the board.
;
;   lda #15
;   jsr BIOS_DELAY_MS     ; this returns ~15 ms later
;
; 1 ms is 1843.2 cycles at 1.8432 MHz. Each ms here takes 1844 cycles, so a delay is never shorter than
; asked. The call adds 43 cycles (23 us) once, the JSR and RTS and saving and restoring the registers
; included: N ms take 1844 * N + 43 cycles (0 ms takes 45). Interrupts are not masked, and the 10 ms timer
; tick adds about 65 cycles each time it comes, which makes a delay about 0.35% longer.
; Stack: 4 bytes.
; The branches of the loops must not cross a page ($xx00), a taken branch that crosses one takes a cycle
; more. The routine is aligned so that it cannot, and the assert at the end checks it.
.align 64
delay_ms:
  php                   ; 3 cycles | keep the flags
  pha                   ; 3 cycles | keep A, it is the ms count and also the counter below
  phx                   ; 3 cycles
  phy                   ; 3 cycles
  cmp #0                ; 2 cycles | 0 ms: nothing to wait for ('dec A' would wrap it to 256)
  beq @done             ; 2/3 cycles
@ms:                    ; --- one ms is 1844 cycles ---
  ldy #6                ; 2 cycles | outer loop 6 times
@outer:
  ldx #60               ; 2 cycles | inner loop 60 times, 5 cycles each (299 in all)
@inner:
  dex                   ; 2 cycles
  bne @inner            ; 2/3 cycles
  dey                   ; 2 cycles
  bne @outer            ; 2/3 cycles | the two loops take 6 * (2 + 299 + 2 + 3) - 1 = 1835 cycles
  nop                   ; 2 cycles | pads the ms to 1844 cycles
  dec A                 ; 2 cycles | ms left
  bne @ms               ; 2/3 cycles
@done:
  ply                   ; 4 cycles
  plx                   ; 4 cycles
  pla                   ; 4 cycles
  plp                   ; 4 cycles
  rts                   ; 6 cycles
delay_ms_end:
.assert (delay_ms >> 8) = ((delay_ms_end - 1) >> 8), lderror, "delay_ms crosses a page boundary, its timing would be wrong"
; ### Saved registers ###
; reg_save: BIOS_REG_SAVE
; Saves A, X, Y, the flags and the stack pointer in REG_A, REG_X, REG_Y, REG_P and REG_SP (zero page, they share the Intel HEX scratch). It is
; for the code that runs a program and wants to know what it left: WozMon after an R, and the BRK handlers.
; A, X, Y and the flags come back as they were. The B flag is not saved (PHP always sets it). REG_SP is the stack pointer the caller has after
; this routine returns.
; Stack: 1 byte.
reg_save:
  sta REG_A
  stx REG_X
  sty REG_Y
  php
  pla                   ; A = the flags
  and #$EF              ; without the B flag
  sta REG_P
  tsx
  inx                   ; the 2 bytes of the JSR that called us
  inx
  stx REG_SP
  ldx REG_X             ; give everything back
  lda REG_P
  pha
  lda REG_A
  plp
  rts
; reg_show: BIOS_REG_SHOW
; Prints the saved registers on a new line: A-12 X-34 Y-56 S-FD P-31 nv-bdizC
; The flags are N V - B D I Z C: a capital letter when the flag is set, lower case when it is clear (bit 5 is always a -).
; A, X and Y are not preserved. Stack: 6 bytes. Decimal mode must be off, like for every BIOS routine.
reg_show:
  jsr out_crlf
  ldx #0
@reg:
  lda regNames,x
  jsr serial_out
  lda #'-'
  jsr serial_out
  lda REG_A,x           ; A, X, Y, SP and P are one after the other
  jsr serial_out_hex
  lda #' '
  jsr serial_out
  inx
  cpx #5
  bne @reg
  lda REG_P
  ldx #0
@flag:
  asl                   ; the next flag, from bit 7, to the carry
  pha
  lda regFlags,x
  bcs @set
  ora #$20              ; lower case when it is clear (the - is not changed)
@set:
  jsr serial_out
  pla
  inx
  cpx #8
  bne @flag
  rts
regNames:
  .byte "AXYSP"
regFlags:
  .byte "NV-BDIZC"
; ### Hex & ASCII Helpers ###

; get_hex_byte:
; Read two ASCII hex characters from serial (raw, no echo) and return the
; assembled byte in A. The byte is also added into IHEX_SUM for checksum
; verification. Overwrites A; preserves X, Y.
get_hex_byte:
  phx
  jsr serial_in_raw     ; high nibble char
  jsr ascii_to_nib
  asl
  asl
  asl
  asl
  sta IHEX_TMP          ; high nibble in place
  jsr serial_in_raw     ; low nibble char
  jsr ascii_to_nib
  ora IHEX_TMP          ; combine nibbles
  tax                   ; keep byte in X
  clc
  adc IHEX_SUM          ; fold into running checksum
  sta IHEX_SUM
  txa                   ; return byte in A
  plx
  rts

; ascii_to_nib:
; Convert ASCII hex char in A ('0'-'9','A'-'F','a'-'f') to nibble value 0-15.
; No validation - assumes well-formed input. Overwrites A.
ascii_to_nib:
  cmp #'9'+1
  bcc @digit            ; '0'-'9'
  and #$DF              ; fold lower to upper case
  sbc #$07              ; 'A'(after carry) maps to 10 ; carry set from cmp path
@digit:
  and #$0F
  rts

; put_hex_byte:
; Transmit the byte in A as two ASCII hex chars and fold it into IHEX_SUM.
; Overwrites A; preserves X, Y.
put_hex_byte:
  pha
  clc
  adc IHEX_SUM          ; checksum tracks raw byte value
  sta IHEX_SUM
  pla
  jsr serial_out_hex    ; reuse BIOS hex printer
  rts

; ### LOAD / SAVE for BASIC  ###

; bios_load, bios_save: (stubs)
; Reserved for the SD card routines. The BASIC LOAD and SAVE statements do not call them now, they use
; the Intel HEX routines (BIOS_IHEX_LOAD, BIOS_IHEX_SAVE). They are STUBS for now: they return without doing
; anything. They are meant for the SD card routines. What they take (file name
; and so on) is not defined yet, it will be documented here when they are written.
; They are not the monitor's L and S commands (load_ihex and save_ihex).
bios_load:
  rts
bios_save:
  rts


; ### ROM Data ###

; Startup Messages
startupMessage:
  .byte	$0C,CR,LF,"## Simple6502 ##",CR,LF,"BIOS v"
  .byte VERSION
  ;.byte	$0D,$0A,"OK"
  .byte CR,LF
  .byte $00
viaMessage:
  .byte "## VIA1 on $7F20"
  .byte CR,LF,$00
; Intel HEX loader/saver messages
loadMsg:
  .byte CR,LF,"Paste Intel HEX..",CR,LF,$00
okMsg:
  .byte CR,LF,"OK",CR,LF,$00
errMsg:
  .byte CR,LF,"CKSUM ERR",CR,LF,$00
eofRec:
  .byte ":00000001FF",CR,LF,$00

; ### Interrupt Handlers ###

; # IRQ Handler
; Services VIA1 Timer 1 (the ~10ms tick) by incrementing the 3-byte TOCKS
; jiffy counter. Other sources (ACIA RX, etc.) can be added here later;
; unrecognised IRQs simply return.
; A, X and Y are saved on entry and restored before the RTI, whatever the handler
; does, so any source added here can use all three registers. (The flags are
; restored by the RTI itself.)
irq_handler:
    pha                   ; save A, X and Y, in this order
    phx
    phy
    ; Is it a BRK? The interrupt pushed P, and its B flag (bit 4) is set for a BRK. After the three
    ; pushes above P is at $0104,X (Y, X and A are at $0101,X to $0103,X).
    tsx
    lda $0104,x
    and #$10
    beq @irq              ; B clear: a hardware interrupt
    ply                   ; a BRK: give the registers back, so the handler gets A, X, Y and the
    plx                   ; stack (P, PCL, PCH) exactly as they were at the BRK
    pla
    jmp (BRK_VECTOR)      ; reset: brk_default (an RTI). A program can put its own handler here
@irq:
    ; Was it VIA1 Timer 1? Check IFR bit 6. (If the VIA is absent this reads
    ; open bus, but then it is not an IRQ source so the board won't assert IRQ.)
    lda VIA1_IFR
    and #VIA_IFR_T1
    beq @not_t1           ; not Timer 1 -> nothing we handle
    ; Clear the Timer 1 interrupt flag by reading T1C-L.
    lda VIA1_T1CL
    ; Increment the 24-bit TOCKS counter (little-endian).
    inc TOCKS_L
    bne @done
    inc TOCKS_M
    bne @done
    inc TOCKS_H
@done:
@not_t1:
    ply                   ; restore Y, X and A, in the reverse order
    plx
    pla
    rti         ; 40 

; # BRK default
; What BRK_VECTOR points to after a reset. The registers and the stack are as they were at the BRK,
; so the RTI returns to the byte after the BRK's padding byte, like before BRK was passed on.
brk_default:
    rti
; # NMI Handler Vector 
nmi_handler:
    nop       ; EA
    rti       ; 40

; -- VECTORS --
;.org $fffa
.segment "RESETVECTORS"
  .word nmi_handler ; NMI
  .word reset       ; RESET
  .word irq_handler ; IRQ/BRK