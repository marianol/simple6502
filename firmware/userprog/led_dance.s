; User Program scratchpad
; Written by Mariano Luna, 2024
; License: BSD-3-Clause
; https://opensource.org/license/bsd-3-clause

; This is to write and compile user programs to run in memory.
; Make with: ./make_usr.sh
; It outputs a ./out/*.hex file which can be loaded to WozMon with 'L'
; The SD card test is in sd_test.s, the SPI and SD card routines are in the BIOS (sd_card.s).
.setcpu "65C02"           ; Thats what we got
.debuginfo +

; BIOS routines jump table.
.include "bios_jumptable.inc"

LED_PORT   = $7F20      ; VIA1 port B (IO_03), the LEDs
LED_DDR    = $7F22      ; VIA1 DDRB

.segment "USR_PROGRAM"

start:
  .res $200 - (* - start), $00   ; Pad until offset $20 from 'start' (filled with $00)
led_dance:
  lda #$FF
  sta LED_DDR             ; Port B all outputs
  lda #%00000001
  sta LED_PORT
  ; let's start the party!
  ldx #$FF
@outer_loop:
  ldy #$FF
@inner_loop:
  jsr BIOS_GET_TOCKS
  sta LED_PORT
  lda #250
  jsr BIOS_DELAY_MS
  dey
  bne @inner_loop
  jsr BIOS_GET_TOCKS
  txa
  sta LED_PORT
  lda #250
  tya
  ora #80
  jsr BIOS_DELAY_MS
  dex
  bne @outer_loop
  rts
