; SD card test for the BIOS SD routines
; Written by Mariano Luna, 2024
; License: BSD-3-Clause
; https://opensource.org/license/bsd-3-clause

; Runs BIOS_SD_INIT and BIOS_SD_READ_BLOCK and shows what is going on on the Port B LEDs of VIA1.
; Make with: ./make_usr.sh sd_test.s
; It outputs a ./out/sd_test.hex file which can be loaded to WozMon with 'L'. The address of SD_test
; is in the label list at the end of the build output, run it with that address and R.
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
;   %11110000  BIOS_SD_INIT failed (it stops here)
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
  lda #%11110000          ; BIOS_SD_INIT failed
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
