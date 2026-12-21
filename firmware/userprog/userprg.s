; User Program scratchpad
; Written by Mariano Luna, 2024
; License: BSD-3-Clause
; https://opensource.org/license/bsd-3-clause

; This is to write and compile user programs to run in memory.
; Make with: ./make_usr.sh
; It outputs a ./out/*.hex file which can be loaded to WozMon with 'L'
.setcpu "65C02"
.debuginfo +

; VIA1 registers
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
VIA1_ACR    = VIA1_BASE + 11    ; $7F2B Auxiliary Control register
VIA1_IFR    = VIA1_BASE + 13    ; $7F2D IFR > Interrupt Flag Register
VIA1_IER    = VIA1_BASE + 14    ; $7F2E Interrupt Enable Register


; BIOS routines jump table.
.include "bios_jumptable.inc"


.segment "USR_PROGRAM"

; SPI bit-banged on VIA1 port A (PA0 SCLK, PA1 ~CS, PA6 MISO, PA7 MOSI), SPI mode 0.
; How it works and the timing: docs/SPI Communication.md

; Constants
SPI_CLK     = %00000001
SPI_CS      = %00000010
SPI_MOSI    = %10000000
SPI_MISO    = %01000000
SPI_MOSI_HI = %10000000 ; MOSI high with CS and CLK low
SPI_MOSI_LO = %00000000 ; MOSI low with CS and CLK low
SPI_CS1_DIS = %00000010 ; disable ~CS1: set high, CLK and MOSI low
SPI_CS1_EN  = %00000000 ; enable ~CS1: set low, CLK and MOSI low

SPI_PORT    = VIA1_PORTA
SPI_DDR     = VIA1_DDRA


; VIA_led_init:
; Init VIA1 Port B as output. Port B has a bank of LEDs used for signaling.
VIA_led_init:
  phx
  phy
  pha
  ldx #0                ; VIA 1
  ldy #1                ; PORT B
  lda #$FF              ; DDR Set all pins on port B to output
  jsr BIOS_VIA_SET_DDR  ; Set VIA1_DDRB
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
; Initialize SPI on VIA port SPI_PORT: MISO (PA6) is an input and the rest are outputs.
; Output register is loaded first so ~CS starts high (disabled).
; Return: None
; Preserves: A, X, Y
SPI_setup:
  pha
  lda #SPI_CS1_DIS  ; ~CS high, CLK and MOSI low
  sta SPI_PORT
  lda #<~SPI_MISO   ; MISO input (0), the rest output (1). <~ inverts and uses the low byte
  sta SPI_DDR
  pla
  rts               ; SPI_setup


; SPI_read_byte:
; Clocks out $FF to read 1 byte from MISO.
; Return: A = received byte, N and Z set from A
; Preserves: X, Y
SPI_read_byte:
  lda #$FF            ; Dummy byte
  ; Falls through into SPI_transfer

; SPI_transfer:
; Sends the byte in A and returns the received byte in A (SPI mode 0, MSB first).
; The caller must assert ~CS first.
; Return: A = received byte, N and Z set from A (like LDA) so the caller can test it
;         with BPL, BMI, BEQ or BNE. Carry is undefined.
; Preserves: X, Y
; Timing (about 45 to 49 cycles per bit): docs/SPI Communication.md
SPI_transfer:
    phx                   ; 3 cycles
    phy                   ; 3 cycles
    ldy #8                ; 2 cycles | 8 bits to transfer (counted in Y, X holds the port values)
@bit_loop:
    rol A                 ; 2 cycles | Shift MSB of A into Carry, the previous MISO bit (in Carry) goes into A LSB
    bcc @write_zero       ; 2/3 cycles | MSB is 0
    ; fall through, MSB is 1
    ; Send a 1 (MOSI High, SCLK Low)
    ldx #SPI_MOSI_HI      ; 2 cycles | MOSI High - CS and CLK low
    stx SPI_PORT          ; 4 cycles | Set MOSI data line
    bmi @sample_miso      ; 3 cycles | Always taken (X bit 7 = MOSI = 1)

@write_zero:              ; Send a 0 (MOSI Low, SCLK Low)
    ldx #SPI_MOSI_LO      ; 2 cycles | MOSI, CS and CLK low
    stx SPI_PORT          ; 4 cycles | Set MOSI data line
    ; fall through to sample MISO
@sample_miso:             ; Full duplex: MOSI is out, now sample MISO
    nop                   ; 2 cycles | let MOSI settle
    inc SPI_PORT          ; 6 cycles | SCLK HIGH
    nop                   ; 2 cycles  | let MISO settle
    nop                   ; 2 cycles  | let MISO settle
    nop                   ; 2 cycles | let MISO settle
    bit SPI_PORT          ; 4 cycles | Copy MISO (PA6) to V (bit 7, MOSI, goes to N and is ignored)
    bvc @miso_low         ; 2/3 cycles | MISO = 0
    ; fall through MISO = 1
    sec                   ; 2 cycles | If V=1, MISO high -> Set Carry to rotate into A
    bcs @clock_down       ; 3 cycles | Always taken
@miso_low:
    clc                   ; 2 cycles | If V=0, MISO low -> Clear Carry to rotate into A
@clock_down:
    dec SPI_PORT          ; 6 cycles | SCLK Low to complete clock cycle
    dey                   ; 2 cycles | Get ready for next bit
    bne @bit_loop         ; 2/3 cycles | do this for 8 bits
    rol A                 ; 2 cycles | Rotate carry (the last MISO bit read) into A LSB
    ply                   ; 4 cycles
    plx                   ; 4 cycles | PLY and PLX change N and Z, so set them from A below
    ora #$00              ; 2 cycles | N and Z from the received byte
    rts                   ; 6 cycles


; SPI_CS1_enable:
; Asserts (turns low) the chip select line ~CS1
SPI_CS1_enable:
  pha
  lda #SPI_CS1_EN
  sta SPI_PORT
  pla
  rts


; SPI_CS1_disable:
; Disables (turns high) the chip select line ~CS1
SPI_CS1_disable:
  pha
  lda #SPI_CS1_DIS
  sta SPI_PORT
  pla
  rts


; SD_init:
; Initialize the SD card into SPI mode. It saves the card type in ZP BIOS_SD_TYPE:
; SD_ERR  = $00
; SD_MMC  = $01
; SD_SDSC = $02
; SD_SDHC = $03
; It calls SPI_setup itself.
;
; Uses: SPI_setup, SPI_transfer, SPI_CS1_enable, SPI_CS1_disable, BIOS_PTR_TX, BIOS_SD_TYPE
; Exit: Carry Clear (CLC) = Success (BIOS_SD_TYPE populated)
;       Carry Set   (SEC) = Failure (BIOS_SD_TYPE = SD_ERR)
SD_init:
  ; Configure VIA1 Port A directions (Outputs: CLK, CS, MOSI; Input: MISO)
  jsr SPI_setup

  lda #SD_ERR
  sta BIOS_SD_TYPE

  ; 1. Power-on sync: CS=1, MOSI=1 for 80 clock pulses (>= 74 required)
  ldx #80
  jsr SD_idle_clocks        ; send X clocks with CS High

  ; 2. Send CMD0 (GO_IDLE_STATE) with CS low -> expect R1 = $01
  jsr SPI_CS1_enable
  lda #<sd_cmd0
  ldx #>sd_cmd0
  jsr SD_send_cmd
  cmp #$01
  bne @fail

  ; 3. Send CMD8 (SEND_IF_COND) to check for SDv2+
  lda #<sd_cmd8
  ldx #>sd_cmd8
  jsr SD_send_cmd
  cmp #$01
  bne @legacy_init        ; If illegal command ($05), card is SDv1 or MMC

  ; Read remaining 4 bytes of R7 response (expecting $00, $00, $01, $AA)
  jsr SPI_read_byte       ; Byte 1 (discard)
  jsr SPI_read_byte       ; Byte 2 (discard)
  jsr SPI_read_byte       ; Byte 3 (voltage accepted)
  cmp #$01
  bne @fail
  jsr SPI_read_byte       ; Byte 4 (echo pattern)
  cmp #$AA
  bne @fail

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
  beq @fail               ; Timed out

@check_ocr_pop:
  plx                     ; Drop the saved loop counter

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

@fail_pop:
  plx
@fail:
  jsr SPI_CS1_disable
  ldx #8                  ; 8 trailing clocks with CS=1
  jsr SD_idle_clocks
  sec                     ; Set carry = Error
  rts


  ; 6. Legacy SDv1 / MMC Initialization (when CMD8 is rejected)
@legacy_init:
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

  ; 7. Force 512-byte block size on SDSC/MMC cards using sd_cmdbsz (CMD16)
@set_blocklen:
  lda #<sd_cmdbsz
  ldx #>sd_cmdbsz
  jsr SD_send_cmd
  bne @fail               ; Expect R1 == $00

@done:
  jsr SPI_CS1_disable
  ldx #8                  ; 8 trailing clocks with CS=1 so card releases MISO
  jsr SD_idle_clocks
  clc                     ; Clear carry = Success
  rts


; SD_idle_clocks:
; Toggle SCLK X times while keeping CS=1 and MOSI=1 (about 21 cycles per clock pulse,
; roughly 88 kHz, within the SD init limit of 400 kHz. See docs/SPI Communication.md)
; Entry: X = number of clock pulses to send
; Clobbers: A, X
SD_idle_clocks:
  lda #(SPI_MOSI_HI | SPI_CS1_DIS) ; CS=1, MOSI=1, SCLK=0
  sta SPI_PORT
@clk_loop:
  inc SPI_PORT      ; SCLK high
  nop
  nop
  dec SPI_PORT      ; SCLK low
  dex
  bne @clk_loop
  rts


; SD_send_cmd: Sends 6-byte command pointed to by A (low) / X (high)
; Uses: BIOS_PTR_TX (2 bytes in Zero Page)
; Clobbers: A, X, Y
; Exit: A = R1 response byte, Z flag set if A == $00
;       Carry clear on success, Carry set on timeout (R1 not received in 8 bytes)
SD_send_cmd:
  sta BIOS_PTR_TX
  stx BIOS_PTR_TX+1

  ; Send 1 dummy byte before the command (8 extra clocks for the card)
  jsr SPI_read_byte
  ; Transmit the 6 command bytes
  ldy #$00
@tx_loop:
  lda (BIOS_PTR_TX),y
  jsr SPI_transfer
  iny
  cpy #$06
  bne @tx_loop

  ; Poll up to 8 times for R1 response (MSB = 0)
  ldx #$00
@rx_loop:
  jsr SPI_read_byte
  bpl @got_r1             ; Bit 7 = 0 is a valid R1 ($FF means no response yet)
  inx
  cpx #$08
  bne @rx_loop
  sec                     ; Timeout
  rts
@got_r1:
  cmp #$00                ; Z set if R1 == $00
  clc                     ; Success
  rts

; SD_read_block:
; A = start page to store the read bytes 
; The routinr will take the page from A when called, storing it in BIOS_SD_BUF+1 
; while it stores $00 in BIOS_SD_BUF
; Returns:     
;  Carry clear on success, Carry set on Error with error code in A 
;
; CMD17 Error returns R1
; Timeout Error returns $FF
; Data Error:
; $01–$0F = Data Error Token 
; bits 7–4 always set to 0
; bit 0 = error, bit 1 = CC error, bit 2 = card ECC failed, bit 3 = out of range

SD_read_block:
  ; Set the read buffer location
  stz BIOS_SD_BUF
  sta BIOS_SD_BUF+1

  jsr SPI_CS1_enable
  ; READ_SINGLE_BLOCK: Read 512-byte sector 1
  ; It will be better to build this command on the fly and receive the 
  ; Sector/Byte and read the type of card from BIOS_SD_TYPE
  ;
  ; Byte 0: Command Index > $17 or $40 = $51 
  ; Bytes 1 to 4: for SDSC (V1.x or V2.0 with CCS=0): this 32bit argument is 
  ; the Byte address (multiply LBA by 512, e.g., sector 1 is $00 $00 $02 $00).
  ; Byte 5: CRC7 + Stop Bit, this is disabled by default in SPI

  ; SD_LBA is not used now but will use used when I build the CMD17 here
  lda #$01
  sta BIOS_SD_LBA
  stz BIOS_SD_LBA+1
  stz BIOS_SD_LBA+2
  stz BIOS_SD_LBA+3

  ; use the hardcoded CMD 17 for SDSC cards (that is the one I have now)
  lda #<sd_cmd17_SC
  ldx #>sd_cmd17_SC
  jsr SD_send_cmd
  cmp #$00          ; Expected R1: $00 (No errors, card ready)
  bne @fail_push    
  ; Wait for the data token, 100 ms at least (the spec allows about 100 ms for a read).
  ; One poll takes about 215 us, so 3 x 255 polls is about 165 ms
  ldy #$03          ; Outer timeout counter
@token_outer:
  ldx #$FF          ; Inner timeout counter
@token_wait:
  jsr SPI_read_byte
  cmp #$FE          ; Start Block Token
  beq @start_block  ; ready to read data
  cmp #$FF          ; test for $FF explicitly, previous CMP sets N from A - $FF
  bne @fail_push    ; not busy and not the token: $01-$0F = Data Error Token
  dex               ; $FF = card still busy, keep polling
  bne @token_wait
  dey
  bne @token_outer              
  beq @fail_push    ; timeout busy A = $FF

@start_block:       ; read 512 Bytes of data and store im memory
  jsr SD_read_data_512 ; read 512 bytes starting @ BIOS_SD_BUF+1 page
  bra @done

@fail_push: 
  ; save the error in the stack
  pha
  ; falltrough to fail
@fail:
  jsr SPI_CS1_disable
  ldx #8                  ; 8 trailing clocks with CS=1 so card releases MISO
  jsr SD_idle_clocks
  pla                     ; send back the error in A
  sec                     ; Set carry = Error
  rts

@done:
  jsr SPI_CS1_disable
  ldx #8                  ; 8 trailing clocks with CS=1 so card releases MISO
  jsr SD_idle_clocks
  clc                     ; Clear carry = Success
  rts

; SD_read_data_512:
;   Reads 512 data bytes into (BIOS_SD_BUF) and clocks out 2 CRC bytes.
;   Assumes:
;     - CS is already asserted LOW
;     - The $FE Start Block Token has just been received
;     - SPI_transfer sends A, returns received byte in A, and preserves X & Y
;   Clobbers: A, X, Y, SD_BUF_PTR+1 (incremented by 2)
SD_read_data_512:
  ldx #$02            ; 2 pages x 256 bytes = 512 bytes
  ldy #$00            ; Byte offset within current 256-byte page

@read_loop:
  lda #$FF            ; Keep MOSI HIGH while clocking in data
  jsr SPI_transfer
  sta (BIOS_SD_BUF),y
  iny
  bne @read_loop      ; Loop 256 times for the current page

  inc BIOS_SD_BUF+1   ; Advance pointer to the second 256-byte page
  dex
  bne @read_loop      ; Repeat for the second page (total 512 bytes)

  ; Clock out and discard the 2 trailing CRC-16 bytes
  lda #$FF
  jsr SPI_transfer ; CRC high byte (returned in A if you want to save/check it)
  lda #$FF
  jsr SPI_transfer ; CRC low byte
  rts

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
; SD CMD17 EAD_SINGLE_BLOCK: Read 512-byte
sd_cmd17_HC:   ; SD_SDHC Block-addressed > $01 = 1 unit = 512 bytes
  .byte $51, $00, $00, $00, $01, $FF
sd_cmd17_SC:   ; SD_SDSC Byte-addressed > $0200 = 1 * 512 = 512 bytes
  .byte $51, $00, $00, $02, $00, $FF
sd_cmd24:   ; WRITE_BLOCK: Write 512-byte sector 1
  .byte $58, $00, $00, $00, $01, $FF
sd_cmdbsz:  ; SET_BLOCKLEN (CMD16): Set block size to 512 bytes
  .byte $50, $00, $00, $02, $00, $FF
sd_cmd55:   ; APP_CMD: Prefix for next application command (ACMD)
  .byte $77, $00, $00, $00, $00, $FF
sd_cmd58:   ; READ_OCR: Read Operating Conditions Register (CCS bit)
  .byte $7A, $00, $00, $00, $00, $FF
sd_acmd41:  ; SD_SEND_OP_COND: Start SD/SDHC card initialization
  .byte $69, $40, $00, $00, $00, $FF

; SD CMD17 EAD_SINGLE_BLOCK: Read 512-byte
; Work in progress !!
;
; Byte 0: Command Index > $17 or $40 = $51 
; Bytes 1 to 4: for SDSC (V1.x or V2.0 with CCS=0): this 32bit argument is 
; the Byte address (multiply LBA by 512, e.g., sector 1 is $00 $00 $02 $00).
; Byte 5: CRC7 + Stop Bit, this is disabled by default in SPI
;
; Addressing depends on the type of SD Card
; BIOS_SD_TYPE = $03 SDHC
; SD_SDHC Block-addressed > $01 = 1 unit = 512 bytes
; BIOS_SD_TYPE = $01 MMC or $02 SDSC (cards up to 2 GB)
; SD_SDSC Byte-addressed > $0200 = 512 bytes (1 * 512)
sd_cmd17_start: 
  ; A containes the start block number
  ; build CMD17 in the BIOS_IN_BUF ???
  pha
  ldx $00
  lda #($17 | $40)      ; Byte 0: Command Index >> $17 OR $40 = $51
  sta BIOS_IN_BUF,x
  inx
  lda BIOS_SD_TYPE
  cmp #SD_SDHC          ; SDHC Card #03
  beq @block_addr
  ; fall trough SDSC or MMC = Byte addressed
  ; 1 * 512 = 512 bytes 

  bra @done

 @block_addr:
  ; SDHC = Block addressed
  ; for now we only do 256 block
  stz BIOS_IN_BUF,x
  iny
  stz BIOS_IN_BUF,x
  iny
  stz BIOS_IN_BUF,x
  iny
  pla
  sta BIOS_IN_BUF,x
  iny
  ; fall trough @done

@done:
  lda #$FF
  sta BIOS_IN_BUF,x
  rts

; SD_test:
; Test routine to run from WozMon. It runs SD_init and then reads one block into page $03
; ($0300-$04FF), showing what is going on on the Port B LEDs (bit 7 is the left most):
;   %00000001  start
;   %00000011  SD_init running
;   %11110000  SD_init failed (it stops here)
;   %1010 00tt SD_init OK, tt is the card type held for 1.5 s: 01 MMC, 10 SDSC, 11 SDHC
;   %00000111  reading the block
;   %11111111  steady: the block was read, the test passed
;   code       blinking 6 times, then steady: the read failed, the code is the error from SD_read_block:
;              the R1 byte of CMD17, a data error token ($01-$0F), or $FF (timeout, it blinks all LEDs
;              on and off, so it is not the same as the steady $FF of the success)
SD_test:
  jsr VIA_led_init
  lda #%00000001
  sta VIA1_PORTB
  lda #2
  jsr SD_test_pause       ; 0.5 s so the start is seen

  lda #%00000011
  sta VIA1_PORTB
  jsr SD_init
  bcc @init_ok
  lda #%11110000          ; SD_init failed
  sta VIA1_PORTB
  rts

@init_ok:
  lda BIOS_SD_TYPE
  ora #%10100000          ; $A0 | card type
  sta VIA1_PORTB
  lda #6
  jsr SD_test_pause       ; 1.5 s

  lda #%00000111          ; reading
  sta VIA1_PORTB
  lda #$03                ; Destination page ($0300)
  jsr SD_read_block
  bcc @read_ok

  tay                     ; Y = the error code (the pause keeps X and Y)
  ldx #6
@blink:
  sty VIA1_PORTB
  lda #1
  jsr SD_test_pause
  stz VIA1_PORTB
  lda #1
  jsr SD_test_pause
  dex
  bne @blink
  sty VIA1_PORTB          ; leave the code on
  rts

@read_ok:
  lda #$FF
  sta VIA1_PORTB
  rts                     ; SD_test

; SD_test_pause:
; Wait A x 250 ms (A must not be 0). Clobbers A, keeps X and Y
SD_test_pause:
  phx
  tax
@loop:
  lda #250
  jsr BIOS_DELAY_MS
  dex
  bne @loop
  plx
  rts
