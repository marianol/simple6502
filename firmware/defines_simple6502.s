; Hardware for the simple6502 SBC board
;
; This file has the common labels, variables and constants that define the 
; hardware of my simple6502 SBC https://github.com/marianol/simple6502/
; is meant to be included in source files and keep hardware related data 
; separated from the main assembly code.

; simple6502 SBC
; Memory Map Address Space
; 0x0000 - 0x7EFF : RAM 32K - 256 bytes (31.75K)
; 0x7F00 - 0x7FFF : I/O 256 bytes decoded to 8 IO lines
; 0x8000 - 0xFFFF : ROM 32K
; Clock is @1.8432MHz so 0.542534722us per cycle

; I/O Space 
IO_1    = $7F00 ; Slot #1 0x7F00 - 0x7F0F
IO_2    = $7F10 ; Slot #2 0x7F10 - 0x7F1F
IO_3    = $7F20 ; VIA #1  0x7F20 - 0x7F2F 
IO_4    = $7F30 ; Available 0x7F30 - 0x7F3F 
IO_5    = $7F40 ; Available 0x7F40 - 0x7F4F
IO_6    = $7F50 ; Available 0x7F50 - 0x7F5F 
IO_7    = $7F60 ; Available 0x7F60 - 0x7F6F
IO_8    = $7F70 ; MC68B50 ACIA  0x7F70 - 0x7F7F
;  0x7F80 - 0x7FFF : This section is not decoded 127 bytes

; -----------
; ACIA MC68B50
; The simple6502 has an serial interface on board at IO_8
; the ACIA is driven by the main clock (CLK) @ 1.8432Mhz 
; RS is tied to A0 and CS0 is tied to A1
; The 68B50 Control register is as follows:
; - Bit 0-1: Config clock Divider & Reset > 00: ÷1, 01: ÷16, 10: ÷64, 11: Master reset
; - Bit 2-4: Config bit length, parity & stop >
; - Bit 5-6: TX control bits 
;               > 00: RTSB low, TDRE IRQ disabled
;               > 01: RTSB low, TDRE IRQ enabled
;               > 10: RTSB high, TDRE IRQ disabled
;               > 11: RTSB low, transmits brake level, TDRE disabled
; - Bit 7: RX IRQ 0 Disabled / 1 Enabled

ACIA_BASE     = IO_8
ACIA_STATUS   = ACIA_BASE + 2   ; Read RS 0 + R 
ACIA_CONTROL  = ACIA_BASE + 2   ; Write RS 0 + W
ACIA_DATA     = ACIA_BASE + 3   ; RS 1 + R/W > RX/TX

; ACIA Preset Configurations
; This are intended to simplify config of the CTRL register 
ACIA_CFG_115    = %00010101    ; 8-N-1, 115200bps, no IRQ - /16 CLK 
ACIA_CFG_115I   = %10010101    ; 8-N-1, 115200bps, IRQ - /16 CLK 
ACIA_CFG_28     = %00010110    ; 8-N-1, 28800bps, no IRQ - /64 CLK 
ACIA_CFG_28I    = %10010110    ; 8-N-1, 28800bps, IRQ - /64 CLK 

; ACIA Helper Constants
ACIA_TDRE       = %00000010    ; bitmask for TDRE
ACIA_RDRF       = %00000001    ; bitmask for RDRF
ACIA_RESET      = %00000011    ; 6850 reset

; 6522 VIA 
; The VIA is not on the board in Rev 1.6 PCB 
; but reserving this I/O for the main VIA
;
; VIA Interrupt Flag Register (IFR) Reference
; BIT   |  0  |  1  |  2       |  3  |  4  |   5    |   6    |  7  |
; Desc  | CA2 | CA1 | Shift    | CB2 | CB1 | Timer2 | Timer2 | IRQ |
;                     Register 
VIA1_BASE   = IO_3
VIA_COUNT   = 1                 ; Crutch for now we cannot hardcode how many VIA's we have, needs to be done at runtime. VIAs the BIOS port routines know (the VIA index, 0 = VIA1)
VIA1_PORTB  = VIA1_BASE         ; $7F20
VIA1_PORTA  = VIA1_BASE + 1     ; $7F21
VIA1_DDRB   = VIA1_BASE + 2     ; $7F22
VIA1_DDRA   = VIA1_BASE + 3     ; $7F23
VIA1_T1CL   = VIA1_BASE + 4     ; $7F24 T1C-L Timer 1 Counter (low byte)
VIA1_T1CH   = VIA1_BASE + 5     ; $7F25 T1C-H Timer 1 Counter (high byte) 
VIA1_T1L    = VIA1_BASE + 6     ; $7F26 T1L-L
VIA1_T1H    = VIA1_BASE + 7     ; $7F27 T1L-H
VIA1_T2CL   = VIA1_BASE + 8     ; $7F28 T2C-L
VIA1_T2CH   = VIA1_BASE + 9     ; $7F29 T2C-H
VIA1_SR     = VIA1_BASE + 10    ; $7F2A SR Shift Register
VIA1_ACR    = VIA1_BASE + 11    ; $7F2B Auxiliary Control register @
VIA1_PCR    = VIA1_BASE + 12    ; PCR Peripheral Control Register
VIA1_IFR    = VIA1_BASE + 13    ; $7F2D IFR > Interrupt Flag Register
VIA1_IER    = VIA1_BASE + 14    ; $7F2E ; Interrupt Enable Register

; VIA helper constants
; ACR (Auxiliary Control Register): bit7=T1 PB7 output, bit6=T1 continuous.
; $40 = Timer 1 free-run (continuous interrupts), PB7 disabled, shift reg off.
VIA_ACR_T1_FREERUN = %01000000
; IER (Interrupt Enable Register): bit7=set/clear flag, bit6=Timer 1.
; Writing $C0 sets (enables) the Timer 1 interrupt; $7F clears all enables.
VIA_IER_T1_ENABLE  = %11000000
VIA_IER_CLR_ALL    = %01111111
; IFR (Interrupt Flag Register): bit6 = Timer 1.
VIA_IFR_T1         = %01000000

; Timer 1 reload value for a ~10ms periodic tick at 1.8432 MHz.
; 10ms = 18432 cycles. In free-run the effective period is (N+2) cycles,
; so load N = 18432 - 2 = 18430 = $47FE.
VIA_T1_10MS        = 18430


; ### RAM Buffers ###
IN_BUF  = $0200         ; WozMon input buffer, 128 bytes, $0200-$027F
BUF_LEN = $7F           ; 127 characters max (reserves 1 byte for $00)

; ### SD Card Constants ###
SPI_CLK     = %00000001
SPI_CS      = %00000010
SPI_MOSI    = %10000000
SPI_MISO    = %01000000
SPI_MOSI_HI = %10000000 ; MOSI high with CS and CLK low
SPI_MOSI_LO = %00000000 ; MOSI low with CS and CLK low
SPI_CS1_DIS = %00000010 ; disable ~CS1 Set high, CLK, MOSI & MISO low
SPI_CS1_EN  = %00000000 ; enable ~CS1 Set Low CLK, MOSI & MISO low

; The VIA that runs the SPI bus (where the SD card is). 
; Change these two lines to use another VIA or the other port. SPI_VIA_BASE is the
; base address of the VIA (one of the IO_x slots above, IO_3 is VIA1), SPI_ON_PORT_A is 1 for port A or 0 for port B.
; The pins inside the port are fixed by the code (the timing and the BIT/V-flag read depend on them), see sd_card.s:
; bit 0 SCLK, bit 1 ~CS1, bit 6 MISO, bit 7 MOSI. If it is the VIA of the TOCKS clock (VIA1, Timer 1) that is fine,
; the SD routines only touch the port and its DDR. If it is port B, ACR bit 7 (PB7 as the Timer 1 output) must be 0.
SPI_VIA_BASE  = IO_3
SPI_ON_PORT_A = 1
.if SPI_ON_PORT_A
SPI_PORT    = SPI_VIA_BASE + 1  ; ORA/IRA, port A
SPI_DDR     = SPI_VIA_BASE + 3  ; DDRA
.else
SPI_PORT    = SPI_VIA_BASE      ; ORB/IRB, port B
SPI_DDR     = SPI_VIA_BASE + 2  ; DDRB
.endif

; BIOS_SD_INIT sends CMD0 up to SD_CMD0_TRIES times, waiting SD_CMD0_WAIT_MS ms after each one that fails
SD_CMD0_TRIES   = 10
SD_CMD0_WAIT_MS = 10
; The SD card type values (SD_ERR, SD_MMC, SD_SDSC, SD_SDHC) and the SD_TYPE address 
; live in bios_jumptable.inc

; ### Useful Constants ###
; ASCII 
CR      = $0D
LF      = $0A
BEL     = $07
BS      = $08
DEL     = $7F 
SPACE   = $20
ESC     = $1B
NULL    = $00
