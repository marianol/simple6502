; simple6502 SD card driver: SPI bit-banged on a VIA, and the SD card routines on top of it.
; Written by Mariano Luna, 2026
; License: BSD-3-Clause
; https://opensource.org/license/bsd-3-clause
;
; Included by BIOS.s at the end of the BIOS segment. The public routines are in the jump table:
;   BIOS_SD_INIT        sd_init
;   BIOS_SD_READ_BLOCK  sd_read_block
; Everything else here (spi_*, sd_send_cmd, sd_idle_clocks, sd_read_data_512) is internal and can change.
; Writing a block (CMD24) not yet implemented.
;
; SPI mode 0 on one VIA port. Which VIA and which port is chosen in defines_simple6502.s (SPI_VIA_BASE, SPI_ON_PORT_A, the
; default is VIA1 port A). 
; The pinout inside the port is fixed:
;   bit 0 SCLK, bit 1 ~CS1, bit 6 MISO (input), bit 7 MOSI
; SCLK and MOSI should have a pull-up so they do not float before spi_setup runs.
; How it works and the timing: docs/SPI Communication.md
; Resources: https://wilsonminesco.com/6502primer/potpourri.html#BITBANG_SPI
;
; The SD routines take their arguments in zero page (SD_BUF, SD_LBA, see zeropage.s) and use PTR_TX as the pointer to the command.
; They do not preserve A, X, Y or PTR_TX.

; The SPI_* pin constants and SPI_PORT / SPI_DDR are in defines_simple6502.s

; spi_setup:
; Initialize SPI on the VIA port SPI_PORT: MISO (bit 6) is an input and the rest are outputs.
; Output register is loaded first so ~CS starts high (disabled).
; Return: None
; Preserves: A, X, Y
spi_setup:
  pha
  lda #SPI_CS1_DIS  ; ~CS high, CLK and MOSI low
  sta SPI_PORT
  lda #<~SPI_MISO   ; MISO input (0), the rest output (1). <~ inverts and uses the low byte
  sta SPI_DDR
  pla
  rts               ; spi_setup


; spi_read_byte:
; Clocks out $FF to read 1 byte from MISO.
; Return: A = received byte, N and Z set from A
; Preserves: X, Y
spi_read_byte:
  lda #$FF            ; Dummy byte to transmit
  ; Falls through into spi_transfer

; spi_transfer:
; Full Duplex, sends the byte in A and returns the received byte in A (SPI mode 0, MSB first).
; The caller must assert ~CS first << Is this still true?
; Return: A = received byte, N and Z set from A so the caller can test it
;         with BPL, BMI, BEQ or BNE. Carry is undefined.
; Preserves: X, Y
; Timing (about 45 to 49 cycles per bit): docs/SPI Communication.md
spi_transfer:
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
    bit SPI_PORT          ; 4 cycles | Copy MISO (bit 6) to V (bit 7, MOSI, goes to N and is ignored)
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
    rts                   ; 6 cycles | spi_transfer


; spi_cs1_enable:
; Asserts (turns low) the chip select line ~CS1
spi_cs1_enable:
  pha
  lda #SPI_CS1_EN
  sta SPI_PORT
  pla
  rts


; spi_cs1_disable:
; Disables (turns high) the chip select line ~CS1
spi_cs1_disable:
  pha
  lda #SPI_CS1_DIS
  sta SPI_PORT
  pla
  rts


; sd_init: BIOS_SD_INIT
; Initialize the SD card into SPI mode. It saves the card type in SD_TYPE:
; SD_ERR  = $00
; SD_MMC  = $01
; SD_SDSC = $02
; SD_SDHC = $03
; It calls spi_setup itself, so the SPI pins do not need any setup before.
;
; CMD0 is tried up to SD_CMD0_TRIES times, with the 80 idle clocks before each try and a short wait after a failed one:
; a card that has just been powered up may not answer the first one.
;
; Uses: spi_setup, spi_transfer, spi_cs1_enable, spi_cs1_disable, delay_ms, PTR_TX, SD_TYPE
; Exit: Carry Clear (CLC) = Success (SD_TYPE populated)
;       Carry Set   (SEC) = Failure (SD_TYPE = SD_ERR), A = the step that failed (SD_E_INIT_* in bios_jumptable.inc):
;         SD_E_INIT_CMD0 ($01)    CMD0 did not get $01 after all the tries: no card, or it does not answer
;         SD_E_INIT_CMD8 ($02)    CMD8 was answered but the voltage or the echo pattern is wrong
;         SD_E_INIT_ACMD41 ($03)  CMD55 was refused, or the card did not become ready in time (ACMD41)
;         SD_E_INIT_OCR ($04)     CMD58 (read the OCR) failed
;         SD_E_INIT_BLKLEN ($05)  CMD16 (block size 512) failed
;         SD_E_INIT_MMC ($06)     an MMC card did not become ready in time (CMD1)
; Clobbers: A, X, Y, PTR_TX
sd_init:
  ; Configure the port directions (Outputs: CLK, CS, MOSI; Input: MISO)
  jsr spi_setup

  lda #SD_ERR
  sta SD_TYPE               ; initialize SD_TYPE as Error

  ; 1. and 2. Power-on sync, then CMD0 (GO_IDLE_STATE) with CS low -> expect R1 = $01.
  ; Up to SD_CMD0_TRIES tries (the count is on the stack, sd_send_cmd uses X and Y)
  lda #SD_CMD0_TRIES
@cmd0_try:
  pha                       ; tries left
  ldx #80                   ; CS=1, MOSI=1 for 80 clock pulses (>= 74 required)
  jsr sd_idle_clocks        ; send X clocks with CS High
  jsr spi_cs1_enable
  lda #<sd_cmd0
  ldx #>sd_cmd0
  jsr sd_send_cmd
  cmp #$01
  beq @cmd0_ok
  jsr spi_cs1_disable       ; give the card some time and try again
  lda #SD_CMD0_WAIT_MS
  jsr delay_ms
  pla
  dec a
  bne @cmd0_try
  lda #SD_E_INIT_CMD0
  bne @fail                 ; always taken
@cmd0_ok:
  pla                       ; drop the tries left

  ; 3. Send CMD8 (SEND_IF_COND) to check for SDv2+
  lda #<sd_cmd8
  ldx #>sd_cmd8
  jsr sd_send_cmd
  cmp #$01
  bne @legacy_init        ; If illegal command ($05), card is SDv1 or MMC

  ; Read remaining 4 bytes of R7 response (expecting $00, $00, $01, $AA)
  jsr spi_read_byte       ; Byte 1 (discard)
  jsr spi_read_byte       ; Byte 2 (discard)
  jsr spi_read_byte       ; Byte 3 ($01 voltage accepted)
  cmp #$01
  bne @fail_cmd8
  jsr spi_read_byte       ; Byte 4 ( $AA echo pattern)
  cmp #$AA
  bne @fail_cmd8

  ; 4. SDv2+ Loop: Send CMD55 + ACMD41 until R1 = $00
  ldy #$FF                ; Outer timeout counter
@sdv2_outer:
  ldx #$FF                ; Inner timeout counter
@sdv2_wait:
  phx                     ; Save inner timeout counter
  lda #<sd_cmd55
  ldx #>sd_cmd55
  jsr sd_send_cmd
  cmp #$01
  bne @fail_pop

  lda #<sd_acmd41
  ldx #>sd_acmd41
  jsr sd_send_cmd
  beq @check_ocr_pop      ; Z flag already set if R1 == $00!

  plx                     ; Restore inner timeout counter
  dex
  bne @sdv2_wait
  dey
  bne @sdv2_outer
  beq @fail_acmd41        ; Timed out

@check_ocr_pop:
  plx                     ; Drop the saved loop counter

  ; 5. Send CMD58 (READ_OCR) to check CCS bit (Bit 30 -> Bit 6 of first OCR byte)
@check_ocr:
  lda #<sd_cmd58
  ldx #>sd_cmd58
  jsr sd_send_cmd
  bne @fail_ocr           ; Expect R1 == $00
  jsr spi_read_byte       ; OCR Bits 31..24
  pha                     ; Save top OCR byte
  jsr spi_read_byte       ; OCR Bits 23..16 (discard)
  jsr spi_read_byte       ; OCR Bits 15..8  (discard)
  jsr spi_read_byte       ; OCR Bits 7..0   (discard)

  pla
  and #%01000000          ; Test Bit 30 (Card Capacity Status)
  beq @is_sdsc            ; 0 = SDSC (byte-addressed)

  lda #SD_SDHC            ; 1 = SDHC/SDXC (block-addressed)
  sta SD_TYPE
  jmp @done

@fail_pop:
  plx                     ; Drop the saved loop counter and fall though
@fail_acmd41:
  lda #SD_E_INIT_ACMD41
  bne @fail
@fail_cmd8:
  lda #SD_E_INIT_CMD8
  bne @fail
@fail_ocr:
  lda #SD_E_INIT_OCR
  bne @fail
@fail_blklen:
  lda #SD_E_INIT_BLKLEN
  bne @fail
@fail_mmc:
  lda #SD_E_INIT_MMC
@fail:                    ; A = the step that failed
  pha
  lda #SD_ERR             ; no card, even if the type was set before the failing step
  sta SD_TYPE
  jsr spi_cs1_disable
  ldx #8                  ; 8 trailing clocks with CS=1
  jsr sd_idle_clocks
  pla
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
  jsr sd_send_cmd
  cmp #$01
  bne @try_mmc_pop        ; If CMD55 fails, fall back to CMD1 (MMC)

  lda #<sd_acmd41
  ldx #>sd_acmd41
  jsr sd_send_cmd
  beq @is_sdsc_pop        ; Z flag already set if R1 == $00!

  plx
  dex
  bne @sdv1_wait
  dey
  bne @sdv1_outer
  beq @fail_acmd41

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
  jsr sd_send_cmd
  beq @is_mmc_pop         ; Z flag already set if R1 == $00!

  plx
  dex
  bne @mmc_wait
  dey
  bne @mmc_outer
  beq @fail_mmc

@is_mmc_pop:
  plx
@is_mmc:
  lda #SD_MMC
  sta SD_TYPE
  jmp @set_blocklen

@is_sdsc_pop:
  plx
@is_sdsc:
  lda #SD_SDSC
  sta SD_TYPE

  ; 7. Force 512-byte block size on SDSC/MMC cards using sd_cmdbsz (CMD16)
@set_blocklen:
  lda #<sd_cmdbsz
  ldx #>sd_cmdbsz
  jsr sd_send_cmd
  bne @fail_blklen        ; Expect R1 == $00
@done:
  jsr spi_cs1_disable
  ldx #8                  ; 8 trailing clocks with CS=1 so card releases MISO
  jsr sd_idle_clocks
  clc                     ; Clear carry = Success
  rts


; sd_idle_clocks:
; Toggle SCLK X times while keeping CS=1 and MOSI=1 (about 21 cycles per clock pulse,
; roughly 88 kHz, within the SD init limit of 400 kHz. See docs/SPI Communication.md)
; Entry: X = number of clock pulses to send
; Clobbers: A, X
sd_idle_clocks:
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


; sd_send_cmd: Sends 6-byte command pointed to by A (low) / X (high)
; Uses: PTR_TX (2 bytes in Zero Page)
; Clobbers: A, X, Y
; Exit: A = R1 response byte, Z flag set if A == $00
;       Carry clear on success, Carry set on timeout (R1 not received in 8 bytes)
sd_send_cmd:
  sta PTR_TX
  stx PTR_TX+1

  ; Send 1 dummy byte before the command (8 extra clocks for the card)
  jsr spi_read_byte
  ; Transmit the 6 command bytes
  ldy #$00
@tx_loop:
  lda (PTR_TX),y
  jsr spi_transfer
  iny
  cpy #$06
  bne @tx_loop

  ; Poll up to 8 times for R1 response (MSB = 0)
  ldx #$00
@rx_loop:
  jsr spi_read_byte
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

; sd_read_block: BIOS_SD_READ_BLOCK
; Reads one 512 byte block of the card. The block number is in SD_LBA (4 bytes, low byte first) and the destination in
; SD_BUF (2 bytes, low byte first), set both before the call. sd_init must have run before.
; SD_BUF is advanced by 512 when the block is read, so the next block can be read at once into the next 512 bytes
; (SD_LBA is not changed).
; SDHC and SDXC cards are block addressed, the block number is sent as it is. SDSC and MMC cards are byte addressed,
; the card is sent the block number * 512, so the number must be below 2^23 (4 GB would not fit the 32 bits).
; The CMD17 command is built on the stack (6 bytes) and removed from it before the routine returns.
; Exit: Carry clear = success, the block is in memory.
;       Carry set   = error, A has the error code (SD_E_* in bios_jumptable.inc):
;         $01-$0F      data error token from the card (bit 0 error, bit 1 CC error, bit 2 card ECC failed, bit 3 out of range)
;         $81-$FC      the R1 of CMD17 was not $00, with bit 7 set to tell it from a data token: $84 illegal command,
;                      $A0 address error, $C0 parameter error and so on (the bits are in docs/SPI Communication.md)
;         SD_E_RANGE    ($FD)  SDSC or MMC card: the block number is too big for a byte address
;         SD_E_NOT_INIT ($FE)  the card was not initialized (SD_TYPE is SD_ERR)
;         SD_E_TIMEOUT  ($FF)  the card did not answer in time (no R1, or the data token never came)
; Clobbers: A, X, Y, PTR_TX
sd_read_block:
  lda SD_TYPE
  beq @not_init           ; SD_ERR: no card was initialized
  cmp #SD_SDHC
  beq @block_addressed

  ; SDSC and MMC: byte address = block * 512 = block << 9. The address is the block << 1 shifted up one byte,
  ; it fits in 32 bits only if the block is below 2^23
  lda SD_LBA_3
  bne @range
  lda SD_LBA_2
  bmi @range
  ; Build the command (CMD17) on the stack, last byte first, so that byte 0 ends up at the lowest address
  lda #$FF
  pha                     ; byte 5: CRC, not checked in SPI mode
  lda #$00
  pha                     ; byte 4: address bits 7..0, always 0
  lda SD_LBA_0
  asl a                   ; the bit shifted out goes into the next byte
  pha                     ; byte 3: address bits 15..8
  lda SD_LBA_1
  rol a
  pha                     ; byte 2: address bits 23..16
  lda SD_LBA_2
  rol a
  pha                     ; byte 1: address bits 31..24
  bra @command

@block_addressed:         ; SDHC and SDXC: the block number, high byte first
  lda #$FF
  pha                     ; byte 5: CRC
  lda SD_LBA_0
  pha                     ; byte 4: bits 7..0
  lda SD_LBA_1
  pha                     ; byte 3: bits 15..8
  lda SD_LBA_2
  pha                     ; byte 2: bits 23..16
  lda SD_LBA_3
  pha                     ; byte 1: bits 31..24

@command:
  lda #($40 | 17)         ; byte 0: CMD17 READ_SINGLE_BLOCK
  pha
  ; CMD17 is now in the stack, set X and A for sd_send_cmd
  tsx
  inx                     ; X = the low byte of the address of byte 0, in page 1
  txa
  ldx #$01                ; X = the high byte
  jsr spi_cs1_enable
  jsr sd_send_cmd         ; A = R1
  tay                     ; keep R1 while the command comes off the stack
  ; pull CMD17 from the stack and discard > review this later for a faster routine
  pla
  pla
  pla
  pla
  pla
  pla
  tya
  beq @wait_token         ; R1 = $00: the command was accepted
  ora #$80                ; R1 error, bit 7 tells it from a data error token. No R1 at all ($FF) stays $FF
  bne @fail               ; always taken

@wait_token:

  ; Wait for the data token, 100 ms at least (the spec allows about 100 ms for a read).
  ; One poll takes about 215 us, so 3 x 255 polls is about 165 ms
  ldy #$03                ; Outer timeout counter
@token_outer:
  ldx #$FF                ; Inner timeout counter
@token_wait:
  jsr spi_read_byte
  cmp #$FE                ; Start Block Token
  beq @start_block        ; ready to read data
  cmp #$FF                ; test for $FF explicitly, the previous CMP sets N from A - $FE
  bne @fail               ; not busy and not the token: $01-$0F = Data Error Token
  dex                     ; $FF = card still busy, keep polling
  bne @token_wait
  dey
  bne @token_outer
  beq @fail               ; timed out, A = $FF = SD_E_TIMEOUT

@start_block:
  jsr sd_read_data_512    ; read 512 bytes into SD_BUF
  jsr spi_cs1_disable
  ldx #8                  ; 8 trailing clocks with CS=1 so card releases MISO
  jsr sd_idle_clocks
  clc                     ; Clear carry = Success
  rts

@fail:
  pha                     ; the error code
  jsr spi_cs1_disable
  ldx #8                  ; 8 trailing clocks with CS=1 so card releases MISO
  jsr sd_idle_clocks
  pla
  sec                     ; Set carry = Error
  rts

@not_init:
  lda #SD_E_NOT_INIT
  sec
  rts

@range:
  lda #SD_E_RANGE
  sec
  rts

; sd_read_data_512:
;   Reads 512 data bytes into (SD_BUF) and clocks out 2 CRC bytes.
;   Assumes:
;     - CS is already asserted LOW
;     - The $FE Start Block Token has just been received
;     - spi_transfer sends A, returns received byte in A, and preserves X & Y
;   Clobbers: A, X, Y. SD_BUF+1 is incremented by 2
sd_read_data_512:
  ldx #$02            ; 2 pages x 256 bytes = 512 bytes
  ldy #$00            ; Byte offset within current 256-byte page

@read_loop:
  lda #$FF            ; Keep MOSI HIGH while clocking in data
  jsr spi_transfer
  sta (SD_BUF),y
  iny
  bne @read_loop      ; Loop 256 times for the current page

  inc SD_BUF_H        ; Advance pointer to the second 256-byte page
  dex
  bne @read_loop      ; Repeat for the second page (total 512 bytes)

  ; Clock out and discard the 2 trailing CRC-16 bytes (they are not checked)
  lda #$FF
  jsr spi_transfer
  lda #$FF
  jsr spi_transfer
  rts

; SD Commands
; format: Command byte, data 1, data 2, data 3, data 4, CRC
; The CRC is only checked for CMD0 and CMD8, once the card is in SPI mode it is off
sd_cmd0:    ; GO_IDLE_STATE: Reset card and enter SPI mode
  .byte $40, $00, $00, $00, $00, $95
sd_cmd1:    ; SEND_OP_COND: Legacy MMC/SDv1 initialization
  .byte $41, $00, $00, $00, $00, $FF
sd_cmd8:    ; SEND_IF_COND: Check voltage range and SDv2 support
  .byte $48, $00, $00, $01, $AA, $87
sd_cmdbsz:  ; SET_BLOCKLEN (CMD16): Set block size to 512 bytes
  .byte $50, $00, $00, $02, $00, $FF
sd_cmd55:   ; APP_CMD: Prefix for next application command (ACMD)
  .byte $77, $00, $00, $00, $00, $FF
sd_cmd58:   ; READ_OCR: Read Operating Conditions Register (CCS bit)
  .byte $7A, $00, $00, $00, $00, $FF
sd_acmd41:  ; SD_SEND_OP_COND: Start SD/SDHC card initialization
  .byte $69, $40, $00, $00, $00, $FF
