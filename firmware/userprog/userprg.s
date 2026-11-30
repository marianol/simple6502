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


; SPI_setup:
; Initialize SPI on VIA port in SPI_PORT 
; using bit 6 (MISO) as input and the rest as output 
; uses SPI_xxx constants Bit 1 is CLK, Bit 7 MOSI, Bit 6 MISO & Bit 2 as CS
; Return: None 
; Preserves: A,Y,X
SPI_setup:
  pha
  lda #<~SPI_MISO   ; Set MISO as input (0) and the rest as output (1) (<~ inverts and uses the low byte)
  sta SPI_DDR       ; Set pin directions
  lda #SPI_CS1_DIS  ; Set ~CS to high, CLK, MOSI & MISO low
  sta SPI_PORT      ; 

  ; Init and signal init on port B LEDs
  lda #$FF ; Set all pins on port B to output
  sta VIA1_DDRB     ; $7F22  VIA1_DDRB > init port B
  lda #%11000000    ; put a bit pattern in port B
  sta VIA1_PORTB    ; $7F20 > VIA1_PORTB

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
    ; fall through = MSB is 1
    ; Send a 1 (MOSI High, SCLK Low)
    ldx #SPI_MOSI_HI      ; 2 cycles | MOSI High - CS and CLK low
    stx SPI_PORT          ; 4 cycles | Set MOSI data line
    bra @sample           ; 3 cycles | Branch Always to sample MISO @todo: should change this to make it more compatible
    
@write_zero:
    ; Send a 0 (MOSI Low, SCLK Low)
    ldx #SPI_MOSI_LO      ; 2 cycles | MOSI, CS and CLK low
    stx SPI_PORT          ; 4 cycles | Set MOSI data line
    ; fall through to sample MISO
@sample:                  ; --- SPI is full duplex - Send MOSI and Sample MISO ---
    inc SPI_PORT          ; 6 cycles | SCLK HIGH
    bit SPI_PORT          ; 4 cycles | Copy MISO (PA6) to Overflow flag (V) 
                          ; also copies bit 7 MOSI to N flag we ignore it
    bvc @miso_low         ; 2/3 cycles | test V for the read value branch on MISO = 0
    ; fall through MISO = 1
    sec                   ; 2 cycles | If V=1, MISO high -> Set Carry to rotate into A
    bra @clock_down       ; 3 cycles | done finish clock cycle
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

; Check this delay expand it to receive the delay time in a register
; and add it as a BIOS routine
; delay_ms:
; Total delay including JRS/RTS = 2584 cycles = 1.401ms @ 1.8432MHz 
delay_ms:
  ldy  #2       ; 2 cycles
  ldx  #0       ; 2 cycles
  @loop:   
    dex         ; 2 cycles
    bne  @loop  ; 1277 cycles (3+2 cycles * 255 in loop) + 2 cycles at end
    dey         ; 510 cycles > 2 cycles * 255
    bne  @loop  ; 2566 (1277+2+3 cycles * 2 in loop) + 2 cycles at end
    ; 2584 Cycles = 4 ldx/y + 2568 loop + 6 JSR + 6 RTS
  rts


