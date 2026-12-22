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

.segment "USR_PROGRAM"

start:
  rts
