; User Program scratchpad 
; Written by Mariano Luna, 2024
; License: BSD-3-Clause
; https://opensource.org/license/bsd-3-clause

; this is to write and compile user programs to run in memory
; Make with: ./make_usr.sh  
; it outputs a ./out/*.hex file which can be loaded to WozMon with 'L'
.setcpu "65C02"           ; Thats what we got
.debuginfo +

; ## VIA TEST ##
VIA1_BASE   = $7F20 ; IO_03
VIA1_PORTB  = VIA1_BASE         ; $7F20
VIA1_PORTA  = VIA1_BASE + 1     ; $7F21
VIA1_DDRB   = VIA1_BASE + 2     ; $7F22
VIA1_DDRA   = VIA1_BASE + 3     ; $7F23
VIA1_T1CL   = VIA1_BASE + 4     ; $7F24 Timer 1 Counter Low byte
VIA1_T1CH   = VIA1_BASE + 5     ; $7F25 Timer 1 Counter High byte 
; $7F26 T1L-L
; $7F27 T1L-H
; $7F28 T2CL
; $7F29 T2CH
VIA1_SR     = VIA1_BASE + 10    ; $7F2A SR Shift Register
VIA1_ACR    = VIA1_BASE + 11    ; $7F2B Auxiliary Control register @
VIA1_IFR    = VIA1_BASE + 13    ; $7F2D IFR > Interrupt Flag Register
VIA1_IER    = VIA1_BASE + 14    ; $7F2E ; Interrupt Enable Register


; BIOS routines jump table.
.include "bios_jumptable.inc"


.segment "USR_PROGRAM" 
;.org $0300 ; Wozmon has the buffer @ $0200

; # SPI bit banging implementation on VIA
; Resources:
;     https://wilsonminesco.com/6502primer/potpourri.html#BITBANG_SPI
; 
; Pin Configuration:
; PA0 = SCLK
; PA1 = CS 
; PA6 = MISO
; PA7 = MOSI
; CLK and MOSI should have a pull up so they do not float before initialization
;
; - Implementation:
; Implemented in SPI Mode 0
; To Clock the signal INC/DEC PortA
; MISO is on PA6 to read incoming data using BIT and the V flag (test with BVS / BVC)
; MOSI is on PA7 to be able to shift it with ASL or branch with bpl

; Constants
SPI_CLK     = %00000001
SPI_CS      = %00000010
SPI_MOSI    = %10000000
SPI_MISO    = %01000000
SPI_MOSI_HI = %10000000 ; MOSI high with CS and CLK low
SPI_MOSI_LO = %00000000 ; MOSI low with CS and CLK low
SPI_CS1_DIS = %00000010 ; disable ~CS1 Set high, CLK, MOSI & MISO low
SPI_CS1_EN  = %00000000 ; enable ~CS1 Set Low CLK, MOSI & MISO low

SPI_PORT    = VIA1_PORTA
SPI_DDR     = VIA1_DDRA 


; VIA_led_init:
; Init VIA Port B as output 
; Port B has a Bank of LEDs we will use for signaling
VIA_led_init:
  phx
  phy
  pha
  ldx #0                ; VIA 1
  ldy #1                ; PORT B
  lda #$FF              ; DDR Set all pins on port B to output
  jsr BIOS_VIA_SET_DDR  ; Ser VIA1_DDRB 
  pla
  ply
  plx  
  rts                   ; VIA_led_init

; VIA_led_set:
; Set VIA Port B LED pattern from A (LED Bank)
VIA_led_set:
  phx
  phy
  ldx #0                ; VIA 1
  ldy #1                ; PORT B
  jsr BIOS_VIA_WRITE    ; write A to port B
  ply
  plx
  rts                   ; VIA_led_set


; SPI_setup:
; Initialize SPI on VIA port SPI_PORT 
; using bit 6 (MISO) as input and the rest as output 
; uses SPI_xxx constants Bit 1 is CLK, Bit 7 MOSI, Bit 6 MISO & Bit 2 as CS
; Return: None 
; Preserves: A,Y,X
SPI_setup:
  pha
  ; preload ORA so ~CS is high (disbled) at start
  lda #SPI_CS1_DIS  ; Set ~CS to high, CLK, MOSI & MISO low
  sta SPI_PORT
  lda #<~SPI_MISO   ; Set MISO as input (0) and the rest as output (1) (<~ inverts and uses the low byte)
  sta SPI_DDR       ; Set pin directions
  ; do not think I need this since I preloaded ORA before BBR
  ; lda #SPI_CS1_DIS  ; Set ~CS to high, CLK, MOSI & MISO low
  ; sta SPI_PORT      ; 

  ; signal we are fine with Port B LEDs 
  ; @todo: this is for test needs to be removed
  jsr VIA_led_init  
  lda #%11000000    ; put a bit pattern in port B
  jsr VIA_led_set

  pla
  rts               ; SPI_setup


; SPI_read_byte: Clocks out $FF to read 1 byte from MISO
; Preserves: X, Y
; ============================================================================
SPI_read_byte:
  lda #$FF            ; Load dummy byte ($FF)
  ; Fall straight through into SPI_transfer!

; SPI_transfer:
; send the byte in the Accumulator via SPI using MODE 0 and returns the received byte in A
; the CS line must be properly asserted before calling
; Mode 0: Data sampled on the rising edge and shifted on the falling edge
; A is the shift register in both directions. On each pass 'rol A' shifts the next bit to send
; out of the MSB and the MISO bit read on the previous pass in at the LSB, and one more 'rol A'
; after the 8 passes brings in the last one. The Carry on entry does not matter.
; 
; Return: A, and the N and Z flags are set from A (like after an LDA), so the caller can test the byte with BPL, BMI, BEQ or BNE
; Preserves: Y,X
;
; Cycle counts are for the W65C02S, one cycle is 542.5 ns at 1.8432 MHz. "a/b" on a branch means
; not taken / taken. The code is 41 bytes (43 with the ORA). These counts do not include the ORA (2 cycles) or the nops that were added to let MISO settle. The 6 cycles of the JSR that calls it are not counted.
; One bit (a pass of the loop) takes 37 to 41 cycles depending on the data, so SCLK is 45 to 50 kHz. 
; A whole call takes 319 to 351 cycles (325 to 357 with the JSR), 176 to 194 us.
SPI_transfer:
    phx                   ; 3 cycles
    phy                   ; 3 cycles
    ldy #8                ; 2 cycles | 8 bits in A to transfer (counted in Y, X is used for the port values below)
@bit_loop:
    rol A                 ; 2 cycles | Shift MSB of A into Carry, the previous MISO bit (in Carry) goes into A LSB
    bcc @write_zero       ; 2/3 cycles | MSB is 0
    ; fall through, MSB is 1
    ; Send a 1 (MOSI High, SCLK Low)
    ldx #SPI_MOSI_HI      ; 2 cycles | MOSI High - CS and CLK low
    stx SPI_PORT          ; 4 cycles | Set MOSI data line
    bmi @sample_miso      ; 3 cycles | Branch Always (Bit7/MOSI=1) to sample MISO 
    
@write_zero:              ; Send a 0 (MOSI Low, SCLK Low)
    ldx #SPI_MOSI_LO      ; 2 cycles | MOSI, CS and CLK low
    stx SPI_PORT          ; 4 cycles | Set MOSI data line
    ; fall through to sample MISO
@sample_miso:             ; --- SPI is full duplex - Send MOSI and Sample MISO ---
    nop
    inc SPI_PORT          ; 6 cycles | SCLK HIGH
    nop                   ; 2 cycles  | let MISO settle
    nop                   ; 2 cycles  | let MISO settle
    nop
    bit SPI_PORT          ; 4 cycles | Copy MISO (PA6) to Overflow flag (V) 
                          ; also copies bit 7 MOSI to N flag we ignore it
    bvc @miso_low         ; 2/3 cycles | test V for the read value branch on MISO = 0
    ; fall through MISO = 1
    sec                   ; 2 cycles | If V=1, MISO high -> Set Carry to rotate into A
    bcs @clock_down       ; 3 cycles | Always branches, we are done finish clock cycle
@miso_low:
    clc                   ; 2 cycles | If V=0, MISO low -> Clear Carry to rotate into A
    ; fall through to finish clock cycle
@clock_down:
    dec SPI_PORT          ; 6 cycles | SCLK Low to complete clock cycle
    dey                   ; 2 cycles | Get ready for next bit
    bne @bit_loop         ; 2/3 cycles | do this for 8 bits
    rol A                 ; 2 cycles | Rotate carry (the last MISO bit read) into A LSB
    ply                   ; 4 cycles
    plx                   ; 4 cycles | PLY and PLX set N and Z from Y and X, so they are set from A again below
    ora #$00              ; 2 cycles | N and Z from the received byte, like an LDA (A and the carry are not changed)
    rts                   ; 6 cycles | SPI_transfer: A contains the received byte


; SPI_CS1_enable:
; Asserts (turns low) the chip select line ~CS
SPI_CS1_enable: 
  pha
  lda #SPI_CS1_EN    ; Enable ~CS1 
  sta SPI_PORT      
  pla
  rts


; SPI_CS_disable:
; Disables (turns high) all chip select lines 
SPI_CS1_disable:
  pha
  lda #SPI_CS1_DIS    ; Disable all ~CS lines 
  sta SPI_PORT      
  pla
  rts

; *********

; SD_init: 
; Initialize SD card into SPI Mode O. It saves the card type in ZP BIOS_SD_TYPE with the
; following flags:
; SD_ERR  = $00
; SD_MMC  = $01
; SD_SDSC = $02
; SD_SDHC = $03
; The routie expects the VIA to be initialized properly by SPI_Setup.
;
; Uses: SPI_Setup, SPI_transfer, SPI_CS1_enable, SPI_CS1_disable, BIOS_PTR_TX, BIOS_SD_TYPE
; Exit: Carry Clear (CLC) = Success (BIOS_SD_TYPE populated)
;       Carry Set   (SEC) = Failure (BIOS_SD_TYPE = SD_ERR)
; ============================================================================
SD_init:
  ; init Debug by loadign 0 in ZP $00 > DELETE ME
  stz $00

  ; Configure VIA1 Port A directions (Outputs: CLK, CS, MOSI; Input: MISO)
  jsr SPI_setup
        ;lda #(SPI_CLK | SPI_CS | SPI_MOSI)
        ;sta SPI_DDR
  
  jsr debug_led ; DEBUG DELETE ME

  lda #SD_ERR
  sta BIOS_SD_TYPE

  ; 1. Power-on sync: CS=1, MOSI=1 for 80 clock pulses (>= 74 required)
  ldx #80
  jsr SD_idle_clocks        ; send X clocks with CS High

  jsr debug_led ; DEBUG DELETE ME
  
  ; 2. Send CMD0 (GO_IDLE_STATE) with CS low -> expect R1 = $01
  jsr SPI_CS1_enable
  lda #<sd_cmd0
  ldx #>sd_cmd0
  jsr SD_send_cmd
  cmp #$01
  bne @fail

  jsr debug_led ; DEBUG DELETE ME

  ; 3. Send CMD8 (SEND_IF_COND) to check for SDv2+
  lda #<sd_cmd8
  ldx #>sd_cmd8
  jsr SD_send_cmd
  cmp #$01
  bne @legacy_init        ; If illegal command ($05), card is SDv1 or MMC

  jsr debug_led ; DEBUG DELETE ME

  ; Read remaining 4 bytes of R7 response (expecting $00, $00, $01, $AA)
  jsr SPI_read_byte       ; Byte 1 (discard)
  jsr SPI_read_byte       ; Byte 2 (discard)
  jsr SPI_read_byte       ; Byte 3 (voltage accepted)
  cmp #$01
  bne @fail
  jsr SPI_read_byte       ; Byte 4 (echo pattern)
  cmp #$AA
  bne @fail

  jsr debug_led ; DEBUG DELETE ME

  ; 4. SDv2+ Loop: Send CMD55 + ACMD41 until R1 = $00
  ldy #$FF                ; Outer timeout counter
@sdv2_outer:
  ldx #$FF                ; Inner timeout counter
@sdv2_wait:
  phx                     ; Save inner timeout counter
  lda #<sd_cmd55
  ldx #>sd_cmd55
  jsr SD_send_cmd
  cmp #$01
  bne @fail_pop

  lda #<sd_acmd41
  ldx #>sd_acmd41
  jsr SD_send_cmd
  beq @check_ocr_pop      ; Z flag already set if R1 == $00!

  plx                     ; Restore inner timeout counter
  dex
  bne @sdv2_wait
  dey
  bne @sdv2_outer
  beq @fail               ; Timed out >> this is 65535 loops do I need to wait that much????

@check_ocr_pop:
  plx                     ; Balance stack before continuing - loop counter is still in the stack

  jsr debug_led ; DEBUG DELETE ME

  ; 5. Send CMD58 (READ_OCR) to check CCS bit (Bit 30 -> Bit 6 of first OCR byte)
@check_ocr:
  lda #<sd_cmd58
  ldx #>sd_cmd58
  jsr SD_send_cmd
  bne @fail               ; Expect R1 == $00

  jsr SPI_read_byte       ; OCR Bits 31..24
  pha                     ; Save top OCR byte
  jsr SPI_read_byte       ; OCR Bits 23..16 (discard)
  jsr SPI_read_byte       ; OCR Bits 15..8  (discard)
  jsr SPI_read_byte       ; OCR Bits 7..0   (discard)

  pla
  and #%01000000          ; Test Bit 30 (Card Capacity Status)
  beq @is_sdsc            ; 0 = SDSC (byte-addressed)

  lda #SD_SDHC            ; 1 = SDHC/SDXC (block-addressed)
  sta BIOS_SD_TYPE
  jmp @done

; moving Fail here to see if we get there w/debugs
@fail_pop:
  plx
@fail:
  sta $29F    ; DEBUG DELETE ME
  jsr SPI_CS1_disable
  ldx #8                  ; 8 trailing clocks with CS=1
  jsr SD_idle_clocks
  sec                     ; Set carry = Error
  rts


  ; 6. Legacy SDv1 / MMC Initialization (when CMD8 is rejected)
@legacy_init:
  ; DEBUG set LEDs to 11110000 
  ldy $F0           
  sty $7F20
  ; END Debug

  ldy #$FF
@sdv1_outer:
  ldx #$FF
@sdv1_wait:
  phx
  lda #<sd_cmd55
  ldx #>sd_cmd55
  jsr SD_send_cmd
  cmp #$01
  bne @try_mmc_pop        ; If CMD55 fails, fall back to CMD1 (MMC)

  lda #<sd_acmd41
  ldx #>sd_acmd41
  jsr SD_send_cmd
  beq @is_sdsc_pop        ; Z flag already set if R1 == $00!

  plx
  dex
  bne @sdv1_wait
  dey
  bne @sdv1_outer
  beq @fail

@try_mmc_pop:
  plx
@try_mmc:
  ldy #$FF
@mmc_outer:
  ldx #$FF
@mmc_wait:
  phx
  lda #<sd_cmd1
  ldx #>sd_cmd1
  jsr SD_send_cmd
  beq @is_mmc_pop         ; Z flag already set if R1 == $00!

  plx
  dex
  bne @mmc_wait
  dey
  bne @mmc_outer
  beq @fail

;@fail_pop:
;  plx
;  jmp @fail

@is_mmc_pop:
  plx
@is_mmc:
  lda #SD_MMC
  sta BIOS_SD_TYPE
  jmp @set_blocklen

@is_sdsc_pop:
  plx
@is_sdsc:
  lda #SD_SDSC
  sta BIOS_SD_TYPE

  jsr debug_led ; DEBUG DELETE ME

  ; 7. Force 512-byte block size on SDSC/MMC cards using sd_cmdbsz (CMD16)
@set_blocklen:
  lda #<sd_cmdbsz
  ldx #>sd_cmdbsz
  jsr SD_send_cmd
  bne @fail               ; Expect R1 == $00

@done:
  jsr debug_led ; DEBUG DELETE ME
  jsr SPI_CS1_disable
  ldx #8                  ; 8 trailing clocks with CS=1 so card releases MISO
  jsr SD_idle_clocks
  clc                     ; Clear carry = Success
  rts


; SD_idle_clocks: Toggle SCLK X times while keeping CS=1 and MOSI=1
; Entry: X = number of clock pulses to send
; Clobbers: A, X
SD_idle_clocks:
  lda #(SPI_MOSI_HI | SPI_CS1_DIS) ; CS=1, MOSI=1, SCLK=0
  sta SPI_PORT
@clk_loop:
  inc SPI_PORT      ; SCLK HIGH - 6 cycke
  nop
  nop
  dec SPI_PORT      ; SCLK LOW - 6 cycke
  dex               ; Count pulse - 2 cycles 
  bne @clk_loop     ; 3 cycles when taken
  ; Now 19 with the NOPs
  ; Total = 17 cycles per clock pulse @ 1.8432 MHz (~542 ns per cycle)
  ; SCLK frequency = 108.4 kHz so it is in the tolerance of the SD card init
  rts


; This section should g into the SD card docs:
; Response Format (R1)
; CMD0 returns a standard 1-byte R1 response where bit 7 is always 0 and the 
; lower 7 bits are error/status flags:
;   $01 (%00000001) — Expected Success: Bit 0 (In Idle State) is set to 1, meaning the 
;       card received CMD0, entered SPI mode, and is now in its idle/reset state ready 
;       for initialization (CMD8).
;   $FF (%11111111) — Card Busy / Still Processing ($N_{CR}$ wait): While the card processes 
;       the command, MISO stays HIGH. You must clock out dummy $FF bytes (typically 1 to 
;       8 bytes) with CS still LOW until you receive a byte with bit 7 cleared (0xxxxxxx).
;   $05 (%00000101) — Illegal Command + Idle: Indicates an unrecognized command (often 
;       caused by missing the 74+ wakeup clocks or sending an invalid CRC).
;   $09 (%00001001) — Command CRC Error + Idle: The checksum byte ($95) didn't match 
;       the preceding 5 bytes—usually a sign of a bit-shift, wrong SPI mode, or wiring noise.
;
; SD Card R1 Response Format (CMD0)
; =================================
;      7   6   5   4   3   2   1   0
;    +---+---+---+---+---+---+---+---+
;    | 0 |   |   |   |   |   |   |   |
;    +---+---+---+---+---+---+---+---+
;          ^   ^   ^   ^   ^   ^   ^ 
;          |   |   |   |   |   |   +--- in idle state
;          |   |   |   |   |   +------- erase reset
;          |   |   |   |   +----------- illegal command
;          |   |   |   +--------------- CRC error
;          |   |   +------------------- erase sequence error
;          |   +----------------------- address error
;          +--------------------------- parameter error
;
;
; SD Card R3 Response Format (5 Bytes - CMD58)
; ============================================
;
; Byte 1 (Bits 39..32): Standard R1 Response ($00 = ready, $01 = idle)
; Bytes 2-5 (Bits 31..00): 32-bit OCR Register
;
;  Byte 1     Byte 2     Byte 3     Byte 4     Byte 5
; +----------+-----------+-----------+----------+----------+
; |    R1    | OCR[31:24]| OCR[23:16]| OCR[15:8]| OCR[7:0] |
; +----------+-----------+-----------+----------+----------+
;  39......32 31......24 23......16 15......08 07......00
;
; Byte 2 (OCR Bits 31..24 - Key Status Flags):
;   7   6   5   4   3   2   1   0
; +---+---+---+---+---+---+---+---+
; |   |   |   |   |   |   |   |   |
; +---+---+---+---+---+---+---+---+
;   ^   ^   ^   ^   ^   ^   ^   ^
;   |   |   |   |   |   |   |   +--- Bit 24 ($01): S18A (Switching to 1.8V)
;   |   |   |   |   +---+---+------- Bits 27..25: Reserved
;   |   |   |   +------------------- Bit 28 ($10): Reserved
;   |   |   +----------------------- Bit 29 ($20): UHS-II Card Status
;   |   +--------------------------- Bit 30 ($40): CCS (Card Capacity Status)*
;   +------------------------------- Bit 31 ($80): Power Up Status (Busy)*
;
; * Key OCR Bits in Byte 2:
;   - Bit 31 (Busy): 0 = Card still initializing, 1 = Power-up complete
;   - Bit 30 (CCS) : 0 = SDSC (byte-addressed), 1 = SDHC/SDXC (512B block-addressed)
;
; Byte 3 (OCR Bits 23..16 - Voltage Windows):
;   7   6   5   4   3   2   1   0
; +---+---+---+---+---+---+---+---+
; |   |   |   |   |   |   |   |   |
; +---+---+---+---+---+---+---+---+
;   ^   ^   ^   ^   ^   ^   ^   ^
;   |   |   |   |   |   |   |   +--- Bit 16 ($01): 2.8V - 2.9V
;   |   |   |   |   |   |   +------- Bit 17 ($02): 2.9V - 3.0V
;   |   |   |   |   |   +----------- Bit 18 ($04): 3.0V - 3.1V
;   |   |   |   |   +--------------- Bit 19 ($08): 3.1V - 3.2V
;   |   |   |   +------------------- Bit 20 ($10): 3.2V - 3.3V
;   |   |   +----------------------- Bit 21 ($20): 3.3V - 3.4V
;   |   +--------------------------- Bit 22 ($40): 3.4V - 3.5V
;   +------------------------------- Bit 23 ($80): 3.5V - 3.6V
;
; Byte 4 (OCR Bits 15..08): Bit 15 = 2.7V-2.8V ($80); Bits 14..08 = Reserved
; Byte 5 (OCR Bits 07..00): Bit 07 = Reserved for Low Voltage; Bits 06..00 = Reserved
;
; SD Card R7 Response Format (5 Bytes - CMD8)
; ============================================
;
; Byte 1 (Bits 39..32): Standard R1 Response ($01 = valid in idle state)
; Byte 2 (Bits 31..24): Command Version (bits 31..28) & Reserved (bits 27..24)
; Byte 3 (Bits 23..16): Reserved ($00)
; Byte 4 (Bits 15..08): Voltage Accepted (bits 11..08; $01 = 2.7-3.6V)
; Byte 5 (Bits 07..00): Echo-back of Check Pattern (typically $AA)
;
;  Byte 1     Byte 2     Byte 3     Byte 4     Byte 5
; +----------+----------+----------+----------+----------+
; |    R1    | Ver|Rsvd | Reserved |Rsvd|Volt | CheckPat |
; +----------+----------+----------+----------+----------+
;  39......32 31......24 23......16 15......08 07......00
;
; Byte 4 Voltage Accepted Breakdown (Bits 11..08):
;   7   6   5   4   3   2   1   0
; +---+---+---+---+---+---+---+---+
; | 0 | 0 | 0 | 0 |   |   |   |   |
; +---+---+---+---+---+---+---+---+
;                   ^   ^   ^   ^
;                   |   |   |   +--- $01: 2.7V - 3.6V
;                   |   |   +------- $02: Reserved for Low Voltage
;                   |   +----------- $04: Reserved
;                   +--------------- $08: Reserved



; SD_send_cmd: Sends 6-byte command pointed to by A (low) / X (high)
; Uses: BIOS_PTR_TX (2 bytes in Zero Page)
; Clobbers: A, X, Y
; Exit: A = R1 response byte ($FF if timed out), Z flag reflects A == $00
;       Carry clear on Success, Carry Set on timeout 
SD_send_cmd:
  sta BIOS_PTR_TX
  stx BIOS_PTR_TX+1

  ; Send 1 dummy byte before command (gives card 8 clocks to settle)
  jsr SPI_read_byte
  sta $290
  ; Transmit 6 command bytes (via SPI_transfer)
  ldy #$00
@tx_loop:
  lda (BIOS_PTR_TX),y
  jsr SPI_transfer
  iny
  cpy #$06
  bne @tx_loop

  ; Poll up to 8 times for R1 response (MSB = 0, ignoring $7F bus glitch)
  ldx #$00
@rx_loop:
  jsr SPI_read_byte
  sta $0280,x             ; DEBUG: Log response bytes to $0280..$0287
  bpl @got_r1             ; Branch if Bit 7 == 0 (valid R1!). SPI_transfer returns N from A, $FF means no response yet
  inx
  cpx #$08
  bne @rx_loop
  jsr debug_led_hi ; Debug
  sec                     ; set carry to indicate a timeout error
  rts
@got_r1:
  cmp #$7F   ; glitch??
  beq @rx_loop
  sta $291
  cmp #$00                ; Guarantee Z flag reflects A == $00 on return
  clc                     ; clear carry to indicate success
  rts



; Debug with LEDs
debug_led:
  pha
  php
  clc
  lda $00
  adc #$01
  sta $7F20
  sta $00
  plp
  pla
  rts

; Debug with LEDs
debug_led_hi:
  pha
  php
  clc
  lda $00
  ora #$12
  sta $7F20
  sta $00
  plp
  pla
  rts

; SPI_send_byte:
; Test routine thay sends byte in $20 via SPI handles CS for you. 
; this is for testing, and uses ZP to make test easy via WozMon
SPI_send_byte:
    jsr SPI_CS1_enable
    lda $20               
    jsr SPI_transfer
    jsr SPI_CS1_disable
    rts                   ; SPI_Send_Byte


; SPI_Stress_Test:
; Will send and receive 255 bytes (from 00 to FF) via SPI usign SPI_Transfer
; Used for timing test and stress testing.
; Stores the received bytes in RAM at $0500 to $05FF 
; Using this with an Arduino Uno as a slave, the Arduino has a quirk that
; needs toggling CS after every byte, to force the Arduino's SPI hardware 
; bit counter back to 0 before every byte, preventing one glitch from corrupting 
; the rest of the stream.
; @todo: it may be useful to change this to send a chunk of RAM via SPI
SPI_stress_test:
  ldx #0
  @loop:
    ; --- Assert CS LOW
    jsr SPI_CS1_enable
    txa
    ; sta $500,x
    jsr SPI_transfer    ; tx via SPI
    sta $0500,x         ; store received byte
    ; --- Deassert CS HIGH after transfer (resets Arduino bit counter!) ---
    jsr SPI_CS1_disable
    lda #100    
    jsr BIOS_DELAY_MS   ; delay 100ms
    inx
    bne @loop
  rts                   ; SPI_Stress_Test






; SD Commands
; format: Command byte, data 1, data 2, data 3, data 4, CRC
sd_cmd0:    ; GO_IDLE_STATE: Reset card and enter SPI mode
  .byte $40, $00, $00, $00, $00, $95
sd_cmd1:    ; SEND_OP_COND: Legacy MMC/SDv1 initialization
  .byte $41, $00, $00, $00, $00, $FF
sd_cmd8:    ; SEND_IF_COND: Check voltage range and SDv2 support
  .byte $48, $00, $00, $01, $AA, $87
sd_cmd10:   ; SEND_CID: Read 16-byte Card Identification register
  .byte $4A, $00, $00, $00, $00, $FF
sd_cmd13:   ; SEND_STATUS: Read 16-bit internal card status (R2)
  .byte $4D, $00, $00, $00, $00, $FF
sd_cmd17:   ; READ_SINGLE_BLOCK: Read 512-byte sector 1
  .byte $51, $00, $00, $00, $01, $FF
sd_cmd24:   ; WRITE_BLOCK: Write 512-byte sector 1
  .byte $58, $00, $00, $00, $01, $FF
sd_cmdbsz:  ; SET_BLOCKLEN (CMD16): Set block size to 512 bytes
  .byte $50, $00, $00, $02, $00, $FF
sd_cmd55:   ; APP_CMD: Prefix for next application command (ACMD)
  .byte $77, $00, $00, $00, $00, $FF
sd_cmd58:   ; READ_OCR: Read Operating Conditions Register (CCS bit)
  .byte $7A, $00, $00, $00, $00, $FF
sd_acmd:    ; APP_CMD (CMD55): Prefix for next application command
  .byte $77, $00, $00, $00, $00, $FF
sd_acmd41:  ; SD_SEND_OP_COND: Start SD/SDHC card initialization
  .byte $69, $40, $00, $00, $00, $FF




