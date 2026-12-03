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
; Initialize SPI on VIA port in SPI_PORT 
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


; SPI_transfer:
; send the byte in the Accumulator via SPI using MODE 0 and returns the received byte in A
; the CS line must be properly asserted before calling
; Mode 0: Data sampled on the rising edge and shifted on the falling edge
; A is the shift register in both directions. On each pass 'rol A' shifts the next bit to send
; out of the MSB and the MISO bit read on the previous pass in at the LSB, and one more 'rol A'
; after the 8 passes brings in the last one. The Carry on entry does not matter.
; 
; Return: A 
; Preserves: Y,X
;
; Cycle counts are for the W65C02S, one cycle is 542.5 ns at 1.8432 MHz. "a/b" on a branch means
; not taken / taken. The code is 41 bytes. The 6 cycles of the JSR that calls it are not counted.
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
    bmi @sample_miso      ; 3 cycles | Branch Always (Bit7/MOSY=1) to sample MISO 
    
@write_zero:              ; Send a 0 (MOSI Low, SCLK Low)
    ldx #SPI_MOSI_LO      ; 2 cycles | MOSI, CS and CLK low
    stx SPI_PORT          ; 4 cycles | Set MOSI data line
    ; fall through to sample MISO
@sample_miso:             ; --- SPI is full duplex - Send MOSI and Sample MISO ---
    inc SPI_PORT          ; 6 cycles | SCLK HIGH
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
    plx                   ; 4 cycles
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

; SPI_send_byte:
; Sends byte in $20 via SPI handles CS for you. 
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
    jsr delay_ms        ; delay 100ms
    inx
    bne @loop
  rts                   ; SPI_Stress_Test






; SD Commands
; format: Command byte, data 1, data 2, data 3, data 4, CRC
cmd0_bytes:
  .byte $40, $00, $00, $00, $00, $95
cmd8_bytes:
  .byte $48, $00, $00, $01, $aa, $87
cmd55_bytes:
  .byte $77, $00, $00, $00, $00, $01
acmd41_bytes:
  .byte $69, $40, $00, $00, $00, $01

; delay_ms:
; Wait for A milliseconds(ish) and do nothing else. A = 0 returns at once and 255 is the longest
; wait (call it again for more). A, X, Y and the flags come back as they were.
;
;   dex
;   lda #15
;   jsr delay_ms
;   sec               ; this runs ~15 ms after the dex
;
; 1 ms is 1843.2 cycles at 1.8432 MHz. Each ms here takes 1844 cycles, so a delay is never
; shorter than asked but can be longer since an INT will trow away the count. 
; The call adds 43 cycles (23 us) once, the JSR and RTS and saving and
; restoring the registers included: N ms take 1844 * N + 43 cycles (0 ms takes 45).
; @todo add it as a BIOS routine (jump table slot)
; Note for future self, the routine must stay inside one page!! (no bramch across pages)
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


