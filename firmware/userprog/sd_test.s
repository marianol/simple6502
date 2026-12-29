; SD card test for the BIOS SD routines
; Written by Mariano Luna, 2024
; License: BSD-3-Clause
; https://opensource.org/license/bsd-3-clause

; Runs BIOS_SD_INIT and BIOS_SD_READ_BLOCK and shows what is going on on the Port B LEDs of VIA1.
; Make with: ./make_usr.sh sd_test.s
; It outputs a ./out/sd_test.hex file which can be loaded to WozMon with 'L'. The address of SD_test
; is in the label list at the end of the build output, run it with that address and R.
; Tested on the board (BIOS v0.21.0) and is working, inits the SD Card and reads a sector into memory
; If you want to print (ASCII) the sector read in page 3 you can use the following:
; \0700: A2 00 BD 00 03 20 06 80 E8 D0 F7 A2 00 BD 00 04 20 06 80 E8 D0 F7 60
; \0700R
; to change the Page update it in $0704 (\0704: 04 > for page 4)
;
.setcpu "65C02"
.debuginfo +

; BIOS routines jump table and the SD constants
.include "bios_jumptable.inc"

LED_PORT   = $7F20      ; VIA1 port B (IO_03), the LEDs
LED_DDR    = $7F22      ; VIA1 DDRB
TEST_PAGE  = $03        ; the block is read to page $03 ($0300-$04FF)
TEST_LBA   = 1          ; the block that is read

.segment "USR_PROGRAM"

; SD_test:
; The LEDs (bit 7 is the left most):
;   %00000001  start
;   %00000011  BIOS_SD_INIT running
;   %1111 cccc BIOS_SD_INIT failed (it stops here), cccc is the step that failed (SD_E_INIT_*): 1 CMD0 (no answer), 2 CMD8,
;              3 ACMD41, 4 CMD58, 5 CMD16, 6 CMD1 (MMC)
;   %1010 00tt BIOS_SD_INIT OK, tt is the card type held for 1.5 s: 01 MMC, 10 SDSC, 11 SDHC
;   %00000111  reading the block
;   %11111111  steady: the block was read, the test passed
;   code       blinking 6 times, then steady: the read failed, the code is the error from BIOS_SD_READ_BLOCK
;              (SD_E_* in bios_jumptable.inc): $01-$0F data error token, $81-$FC the R1 of CMD17 with bit 7 set,
;              $FD block number out of range, $FE card not initialized, $FF timeout. The timeout blinks all LEDs
;              on and off, so it is not the same as the steady $FF of the success.
SD_test:
  lda #$FF
  sta LED_DDR             ; Port B all outputs
  lda #%00000001
  sta LED_PORT
  lda #2
  jsr SD_test_pause       ; 0.5 s so the start is seen

  lda #%00000011
  sta LED_PORT
  jsr BIOS_SD_INIT
  bcc @init_ok
  ora #%11110000          ; BIOS_SD_INIT failed, A = the step (1-6)
  sta LED_PORT
  rts

@init_ok:
  lda BIOS_SD_TYPE
  ora #%10100000          ; $A0 | card type
  sta LED_PORT
  lda #6
  jsr SD_test_pause       ; 1.5 s

  lda #%00000111          ; reading
  sta LED_PORT
  lda #<TEST_LBA          ; the block number, 4 bytes low byte first
  sta BIOS_SD_LBA
  lda #>TEST_LBA
  sta BIOS_SD_LBA+1
  stz BIOS_SD_LBA+2
  stz BIOS_SD_LBA+3
  stz BIOS_SD_BUF         ; the destination, TEST_PAGE * 256
  lda #TEST_PAGE
  sta BIOS_SD_BUF+1
  jsr BIOS_SD_READ_BLOCK
  bcc @read_ok

  tay                     ; Y = the error code (the pause keeps X and Y)
  ldx #6
@blink:
  sty LED_PORT
  lda #1
  jsr SD_test_pause
  stz LED_PORT
  lda #1
  jsr SD_test_pause
  dex
  bne @blink
  sty LED_PORT            ; leave the code on
  rts

@read_ok:
  lda #$FF
  sta LED_PORT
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

; SD Commands
; Fixed 6 byte commands kept for testing by hand (for example to send one with the SPI routines
; from the monitor). The BIOS has its own copies of the ones sd_init uses, and builds CMD17 from
; BIOS_SD_LBA. Nothing in this file calls them.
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
; SD CMD17 READ_SINGLE_BLOCK: Read 512-byte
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
