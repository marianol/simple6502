; VIA test: checks a 6522 VIA on an I/O slot of the simple6502
; Written by Mariano Luna, 2024
; License: BSD-3-Clause
; https://opensource.org/license/bsd-3-clause

; Tests a new VIA (not VIA1, that one runs the BIOS clock) and reports on the serial port.
; Make with: ./make_usr.sh via_test.s
; Load the .hex with L in WozMon and run it with the address of via_test (1000 R).
; RTS (the Q key) goes back to the monitor.
;
; The VIA is the I/O slot VIA_SLOT (1-7, the IO_x of defines_simple6502.s), change the constant below or
; press S in the menu. The /IRQ pin of the VIA must NOT be connected to the CPU: the program never
; enables interrupts, it reads the flags (IFR) and the clock of the BIOS (TOCKS) to time the timers. That clock
; must be running: the monitor runs with interrupts on, as it does after a reset.
;
; The menu runs the tests one at a time, or all of them (A):
;   1 Registers   no wires   DDRA, DDRB and the T1 latches keep what is written (data bus, address decoding)
;   2 Timer 2     no wires   counts down, sets its flag, is cleared by read and by write, and takes the time
;                            it should (20 x 65537 cycles against the TOCKS clock)
;   3 Timer 1     no wires   one-shot (one flag only) and free-run (100 x 18432 cycles = 1 s against TOCKS)
;   4 IFR / IER   no wires   the interrupt logic: the enable register (bit 7 set/clear) and bit 7 of the IFR
;   5 Ports       wires      every pin of port A and port B, driven and read on the other port
;   6 Control     wires      CA1/CA2 and CB1/CB2 edge flags (both edges), and T1 on PB7
;   7 /IRQ pin    wires      the open drain /IRQ pin really goes low and high (not part of A)
;
; Wiring (a protoboard, the chip alone):
;   5 and 6:  PA0-PB0, PA1-PB1 ... PA7-PB7 (8 wires),  CA2-CA1,  CB2-CB1
;   7:        /IRQ (pin 21) to the PA0/PB0 node, with a 10k pull-up to +5V on it. Nothing else on that node
;             is driven while the test runs. It does NOT go to the CPU IRQ line.
;
; Zero page $10-$1F is used.
.setcpu "65C02"
.debuginfo +

; BIOS routines jump table.
.include "bios_jumptable.inc"

VIA_SLOT = 4            ; the I/O slot of the VIA under test at start: IO_4 ($7F30)
.assert (VIA_SLOT >= 1) && (VIA_SLOT <= 7) && (VIA_SLOT <> 3), error, "VIA_SLOT must be 1-7 and not 3 (VIA1 runs the BIOS clock)"

; The VIA registers, offsets from its base
V_PORTB = $00
V_PORTA = $01
V_DDRB  = $02
V_DDRA  = $03
V_T1CL  = $04           ; read: counter low, clears the T1 flag. write: latch low
V_T1CH  = $05           ; read: counter high. write: latch high, loads the counter and starts it, clears the flag
V_T1LL  = $06
V_T1LH  = $07
V_T2CL  = $08           ; read: counter low, clears the T2 flag. write: latch low
V_T2CH  = $09           ; write: starts the timer, clears the flag
V_SR    = $0A
V_ACR   = $0B
V_PCR   = $0C
V_IFR   = $0D
V_IER   = $0E

; IFR bits
IFR_CA1 = %00000010
IFR_CB1 = %00010000
IFR_T2  = %00100000
IFR_T1  = %01000000

; Zero page
VP      = $10           ; 2 bytes: the base address of the VIA under test
FAILS   = $12           ; number of failures
TMP     = $13
TMP2    = $14
TMP3    = $15
T0      = $16           ; TOCKS at the start of a timing
CNT     = $17
STEP    = $18           ; number of the check, in the messages
TO_L    = $19           ; 16 bit time out of wait_flag
TO_H    = $1A
P       = $1B           ; the pattern
PREV    = $1C
BAD_AB  = $1D           ; pins that did not match, port A to port B
BAD_BA  = $1E           ; port B to port A

C_CR    = $0D
C_LF    = $0A

WAIT_POLLS = 12000      ; time out of wait_flag: about 30 cycles per poll, 0.2 s, more than the 35 ms of a 65535 count
PAT_COUNT  = 20
T2_RUNS    = 20
T2_MIN     = 70         ; T2: 20 x 65537.5 cycles = 71.1 ticks of 10 ms, TOCKS in 70 to 72
T2_MAX     = 72
T1_MIN     = 99         ; T1 free-run: 100 ticks
T1_MAX     = 101

; print a string
.macro PRINT str
  lda #<str
  sta BIOS_PTR_TX
  lda #>str
  sta BIOS_PTR_TX+1
  jsr BIOS_SERIAL_STR
.endmacro

; a failure: " FAIL" and the message
.macro FAILMSG str
  jsr t_fail
  PRINT str
  jsr BIOS_OUT_CRLF
.endmacro

; read or write a register of the VIA (A is the value, Y changes)
.macro vrd reg
  ldy #reg
  lda (VP),y
.endmacro
.macro vwr reg
  ldy #reg
  sta (VP),y
.endmacro

.segment "USR_PROGRAM"

via_test:
  cld
  stz FAILS
  lda #VIA_SLOT
  jsr set_slot
@menu:
  PRINT s_menu1
  lda VP+1
  jsr BIOS_SERIAL_HEX
  lda VP
  jsr BIOS_SERIAL_HEX
  PRINT s_menu2
  PRINT s_menu3
  PRINT s_menu4
@key:
  jsr BIOS_SERIAL_WAIT
  cmp #'a'
  bcc @upper
  cmp #'z'+1
  bcs @upper
  and #$DF                ; letters to upper case
@upper:
  cmp #'1'
  bne @k2
  jsr t_regs
  jmp @menu
@k2:
  cmp #'2'
  bne @k3
  jsr t_t2
  jmp @menu
@k3:
  cmp #'3'
  bne @k4
  jsr t_t1
  jmp @menu
@k4:
  cmp #'4'
  bne @k5
  jsr t_irq
  jmp @menu
@k5:
  cmp #'5'
  bne @k6
  jsr t_ports
  jmp @menu
@k6:
  cmp #'6'
  bne @k7
  jsr t_ctrl
  jmp @menu
@k7:
  cmp #'7'
  bne @kA
  jsr t_irqpin
  jmp @menu
@kA:
  cmp #'A'
  bne @kS
  jsr run_all
  jmp @menu
@kS:
  cmp #'S'
  bne @kQ
  jsr choose_slot
  jmp @menu
@kQ:
  cmp #'Q'
  bne @key                ; another key: ignore it
  PRINT s_bye
  rts                     ; back to the monitor

; run_all: tests 1 to 6 and the result
run_all:
  stz FAILS
  jsr t_regs
  jsr t_t2
  jsr t_t1
  jsr t_irq
  jsr t_ports
  jsr t_ctrl
  lda FAILS
  bne @failed
  PRINT s_allpass
  rts
@failed:
  PRINT s_nfail
  lda FAILS
  jsr print_hexb
  jmp BIOS_OUT_CRLF

; set_slot: A = the slot (1-7). VP = $7F00 + (slot - 1) * 16
set_slot:
  sec
  sbc #1
  asl a
  asl a
  asl a
  asl a
  sta VP
  lda #$7F
  sta VP+1
  rts

; choose_slot: ask for the slot number
choose_slot:
  PRINT s_slot
  jsr BIOS_SERIAL_WAIT
  cmp #'1'
  bcc @bad
  cmp #'8'
  bcs @bad                ; 8 is the ACIA
  cmp #'3'
  beq @bad                ; 3 is VIA1
  pha
  jsr BIOS_SERIAL_OUT
  pla
  sec
  sbc #'0'
  jmp set_slot
@bad:
  PRINT s_badslot
  rts

; ----------------------------------------------------------------------------
; Helpers
; ----------------------------------------------------------------------------

; print the byte in A as $XX
print_hexb:
  pha
  lda #'$'
  jsr BIOS_SERIAL_OUT
  pla
  jmp BIOS_SERIAL_HEX

; t_pass, t_fail: the result of a test. t_fail counts the failure and leaves the line open for the details
t_pass:
  PRINT s_pass
  rts
t_fail:
  inc FAILS
  PRINT s_fail
  rts

; via_reset: the VIA in a known state: no interrupts enabled, ports are inputs, no T1 or T2 armed, no flags
via_reset:
  lda #$7F
  vwr V_IER
  lda #$00
  vwr V_ACR
  vwr V_PCR
  vwr V_DDRA
  vwr V_DDRB
  lda #$02                ; a timer that is armed sets its flag once, when it ends. Let T1 and T2 end now
  vwr V_T1CL
  vwr V_T2CL
  lda #$00
  vwr V_T1CH              ; starts T1 with the count 2
  vwr V_T2CH              ; and T2
  nop
  nop
  nop
  nop
  lda #$7F                ; clear all the flags
  vwr V_IFR
  rts

; t2_start_max: start T2 with $FFFF (65537 cycles)
t2_start_max:
  lda #$FF
  vwr V_T2CL
  vwr V_T2CH
  rts

; wait_flag: wait until a flag of the IFR is set. A = the mask of the flag
; Exit: carry clear = it is set, carry set = it did not set in about 0.2 s
wait_flag:
  sta TMP
  lda #<WAIT_POLLS
  sta TO_L
  lda #>WAIT_POLLS
  sta TO_H
@poll:
  ldy #V_IFR
  lda (VP),y
  and TMP
  bne @found
  lda TO_L
  bne @dec
  dec TO_H
@dec:
  dec TO_L
  lda TO_L
  ora TO_H
  bne @poll
  sec
  rts
@found:
  clc
  rts

; expect_reg: Y = a register, A = the value it must have
; Exit: carry clear = it has it, carry set = it does not (the failure is printed)
expect_reg:
  sta TMP
  sty TMP2
  lda (VP),y
  sta TMP3
  cmp TMP
  beq @ok
  jsr t_fail
  PRINT s_reg
  lda TMP2
  jsr print_hexb
  PRINT s_read
  lda TMP3
  jsr print_hexb
  PRINT s_expected
  lda TMP
  jsr print_hexb
  jsr BIOS_OUT_CRLF
  sec
  rts
@ok:
  clc
  rts

; ----------------------------------------------------------------------------
; 1 Registers
; The four registers that are plain storage (DDRB, DDRA, T1 latch low and high) get a different value each, then are all
; read back: a stuck data bit, or two registers that answer to the same address, shows.
; ----------------------------------------------------------------------------
t_regs:
  PRINT s_t_regs
  jsr via_reset
  stz TMP3                ; the pattern index
@pat:
  ldx TMP3
  lda patterns,x
  sta P
  ldx #3                  ; write the 4 registers
@wr:
  lda P
  eor regmask,x
  ldy regoff,x
  sta (VP),y
  dex
  bpl @wr
  ldx #3                  ; read them
@rd:
  lda P
  eor regmask,x
  sta TMP                 ; what it must be
  ldy regoff,x
  lda (VP),y
  cmp TMP
  bne @bad
  dex
  bpl @rd
  inc TMP3
  lda TMP3
  cmp #PAT_COUNT
  bne @pat
  jsr via_reset
  jmp t_pass
@bad:
  sta TMP2                ; what it is
  lda regoff,x
  sta TMP3
  jsr t_fail
  PRINT s_reg
  lda TMP3
  jsr print_hexb
  PRINT s_wrote
  lda TMP
  jsr print_hexb
  PRINT s_read
  lda TMP2
  jsr print_hexb
  jsr BIOS_OUT_CRLF
  jmp via_reset

; ----------------------------------------------------------------------------
; 2 Timer 2
; ----------------------------------------------------------------------------
t_t2:
  PRINT s_t_t2
  jsr via_reset
  jsr t2_start_max
  vrd V_IFR
  and #IFR_T2
  beq @nf
  FAILMSG s_f_early
  jmp via_reset
@nf:
  vrd V_T2CH              ; the counter counts down: the high byte changes
  sta TMP
  ldx #0
@cnt:
  vrd V_T2CH
  cmp TMP
  bne @counting
  dex
  bne @cnt
  FAILMSG s_f_nocount
  jmp via_reset
@counting:
  lda #IFR_T2
  jsr wait_flag           ; it ends
  bcc @ended
@timeout:
  FAILMSG s_f_timeout
  jmp via_reset
@ended:
  vrd V_T2CL              ; reading T2C-L clears the flag
  vrd V_IFR
  and #IFR_T2
  beq @c1
  FAILMSG s_f_rdclr
  jmp via_reset
@c1:
  jsr t2_start_max        ; writing 1 to the IFR bit clears it too
  lda #IFR_T2
  jsr wait_flag
  bcs @timeout
  lda #IFR_T2
  vwr V_IFR
  vrd V_IFR
  and #IFR_T2
  beq @time
  FAILMSG s_f_wrclr
  jmp via_reset
@time:
  jsr BIOS_GET_TOCKS      ; A = the low byte of the clock, 10 ms per tick
  sta T0
  lda #T2_RUNS
  sta CNT
@run:
  jsr t2_start_max        ; writing T2C-H starts it, and clears the flag
  lda #IFR_T2
  jsr wait_flag
  bcs @timeout
  dec CNT
  bne @run
  jsr BIOS_GET_TOCKS
  sec
  sbc T0
  sta TMP
  PRINT s_ticks
  lda TMP
  jsr print_hexb
  lda TMP
  cmp #T2_MIN
  bcc @badtime
  cmp #T2_MAX+1
  bcs @badtime
  jsr via_reset
  jmp t_pass
@badtime:
  jsr t_fail
  PRINT s_f_time
  jsr BIOS_OUT_CRLF
  jmp via_reset

; ----------------------------------------------------------------------------
; 3 Timer 1
; ----------------------------------------------------------------------------
t_t1:
  PRINT s_t_t1
  jsr via_reset           ; ACR = 0: T1 one-shot
  lda #$FF
  vwr V_T1CL
  vwr V_T1CH              ; start, 65537 cycles
  vrd V_IFR
  and #IFR_T1
  beq @nf
  FAILMSG s_f_early
  jmp via_reset
@nf:
  lda #IFR_T1
  jsr wait_flag
  bcc @ended
@timeout:
  FAILMSG s_f_timeout
  jmp via_reset
@ended:
  vrd V_T1CL              ; reading T1C-L clears the flag
  vrd V_IFR
  and #IFR_T1
  beq @c1
  FAILMSG s_f_rdclr
  jmp via_reset
@c1:
  lda #IFR_T1             ; one-shot: the counter keeps running and wraps, but there must be no second flag
  jsr wait_flag
  bcs @freerun            ; no flag is what it must do
  FAILMSG s_f_again
  jmp via_reset
@freerun:
  lda #$40                ; ACR: T1 free-run
  vwr V_ACR
  lda #<18430             ; 18432 cycles, the same as the 10 ms tick of the BIOS
  vwr V_T1CL
  lda #>18430
  vwr V_T1CH              ; start
  jsr BIOS_GET_TOCKS
  sta T0
  lda #100
  sta CNT
@fr:
  lda #IFR_T1
  jsr wait_flag
  bcs @timeout
  vrd V_T1CL              ; clear the flag
  dec CNT
  bne @fr
  jsr BIOS_GET_TOCKS
  sec
  sbc T0
  sta TMP
  PRINT s_ticks
  lda TMP
  jsr print_hexb
  lda TMP
  cmp #T1_MIN
  bcc @badtime
  cmp #T1_MAX+1
  bcs @badtime
  jsr via_reset
  jmp t_pass
@badtime:
  jsr t_fail
  PRINT s_f_time1
  jsr BIOS_OUT_CRLF
  jmp via_reset

; ----------------------------------------------------------------------------
; 4 IFR and IER: the interrupt logic. Bit 7 of the IFR is the /IRQ pin: (flags AND enabled) is not 0
; ----------------------------------------------------------------------------
t_irq:
  PRINT s_t_irq
  jsr via_reset
  ldx #0                  ; the IER: what is written, what is read (bit 7 of the write sets or clears, it is always 1 when read)
@ier:
  lda ier_tab,x
  vwr V_IER
  lda ier_tab+1,x
  ldy #V_IER
  jsr expect_reg
  bcc :+
  jmp @exit
:
  inx
  inx
  cpx #12
  bne @ier
  lda #$00                ; T2 for 256 cycles
  vwr V_T2CL
  lda #$01
  vwr V_T2CH
  lda #IFR_T2
  jsr wait_flag
  bcs @timeout
  lda #IFR_T2             ; nothing is enabled: the flag is there, bit 7 is not
  ldy #V_IFR
  jsr expect_reg
  bcc :+
  jmp @exit
:
  lda #$A0                ; enable T2: bit 7 is set
  vwr V_IER
  lda #$A0
  ldy #V_IFR
  jsr expect_reg
  bcc :+
  jmp @exit
:
  lda #$20                ; disable T2: bit 7 is clear
  vwr V_IER
  lda #IFR_T2
  ldy #V_IFR
  jsr expect_reg
  bcc :+
  jmp @exit
:
  lda #$C0                ; enable T1 only: the T2 flag does not set bit 7
  vwr V_IER
  lda #IFR_T2
  ldy #V_IFR
  jsr expect_reg
  bcc :+
  jmp @exit
:
  lda #IFR_T2             ; write 1 to the bit: the flag goes
  vwr V_IFR
  lda #$00
  ldy #V_IFR
  jsr expect_reg
  bcc :+
  jmp @exit
:
  lda #$00                ; T1 one-shot for 256 cycles, T1 is enabled
  vwr V_T1CL
  lda #$01
  vwr V_T1CH
  lda #IFR_T1
  jsr wait_flag
  bcc @t1
@timeout:
  FAILMSG s_f_timeout
  jmp via_reset
@t1:
  lda #$C0
  ldy #V_IFR
  jsr expect_reg
  bcc :+
  jmp @exit
:
  lda #$40                ; disable T1
  vwr V_IER
  lda #$40
  ldy #V_IFR
  jsr expect_reg
  bcc :+
  jmp @exit
:
  vrd V_T1CL              ; reading T1C-L clears the flag
  lda #$00
  ldy #V_IFR
  jsr expect_reg
  bcc :+
  jmp @exit
:
  jsr via_reset
  jmp t_pass
@exit:
  jmp via_reset           ; the failure is already printed

; ----------------------------------------------------------------------------
; 5 Ports: wires PAn-PBn. Port A drives every pattern and port B reads it, then the other way round.
; A bit that is not what was written is a pin that is open, stuck or shorted to another one.
; ----------------------------------------------------------------------------
t_ports:
  PRINT s_t_ports
  jsr via_reset
  stz BAD_AB
  stz BAD_BA
  lda #$FF                ; A drives, B reads (B is an input after the reset)
  vwr V_DDRA
  ldx #0
@ab:
  lda patterns,x
  sta P
  vwr V_PORTA
  nop
  nop
  nop
  vrd V_PORTB
  eor P
  ora BAD_AB
  sta BAD_AB
  inx
  cpx #PAT_COUNT
  bne @ab
  lda #$00                ; the other way: A is an input, then B drives
  vwr V_DDRA
  lda #$FF
  vwr V_DDRB
  ldx #0
@ba:
  lda patterns,x
  sta P
  vwr V_PORTB
  nop
  nop
  nop
  vrd V_PORTA
  eor P
  ora BAD_BA
  sta BAD_BA
  inx
  cpx #PAT_COUNT
  bne @ba
  lda BAD_AB
  ora BAD_BA
  bne @bad
  jsr via_reset
  jmp t_pass
@bad:
  jsr t_fail
  PRINT s_f_ab
  lda BAD_AB
  jsr print_hexb
  PRINT s_f_ba
  lda BAD_BA
  jsr print_hexb
  jsr BIOS_OUT_CRLF
  jmp via_reset

; ----------------------------------------------------------------------------
; 6 Control lines: wires CA2-CA1, CB2-CB1 and PB7-PA7
; CA2 and CB2 are outputs that the program sets high and low, CA1 and CB1 must set their flag on the edge that is selected
; in the PCR, and only on that one. Then T1 drives PB7 (ACR bit 7), read on PA7.
; ----------------------------------------------------------------------------
t_ctrl:
  PRINT s_t_ctrl
  jsr via_reset
  lda #$80                ; PB7 is an output
  vwr V_DDRB
  lda #$C0                ; T1 free-run and PB7 output
  vwr V_ACR
  lda #$00
  vwr V_T1CL
  lda #$01
  vwr V_T1CH              ; a period of 257 cycles
  lda #8
  sta CNT
@pb7:
  lda #IFR_T1
  jsr wait_flag
  bcc @flag
  FAILMSG s_f_timeout
  jmp via_reset
@flag:
  vrd V_T1CL              ; clear the flag
  vrd V_PORTA
  and #$80
  ldx CNT
  cpx #8
  beq @first              ; the first one has nothing to compare with
  cmp PREV
  bne @first
  FAILMSG s_f_pb7
  jmp via_reset
@first:
  sta PREV
  dec CNT
  bne @pb7
  jsr via_reset           ; the edges
  ldx #0
@edge:
  lda edges,x             ; the PCR that sets the lines
  vwr V_PCR
  nop
  nop
  nop
  nop
  lda edges+2,x           ; clear the flag
  vwr V_IFR
  lda edges+1,x           ; the PCR that makes the edge
  vwr V_PCR
  nop
  nop
  nop
  nop
  vrd V_IFR
  and edges+2,x
  cmp edges+3,x
  bne @edge_bad
  inx
  inx
  inx
  inx
  cpx #32
  bne @edge
  jsr via_reset
  jmp t_pass
@edge_bad:
  sta TMP                 ; what the flag is
  lda edges+3,x
  sta TMP2                ; what it must be
  txa
  lsr a
  lsr a
  clc
  adc #1
  sta TMP3                ; the step, 1-8
  jsr t_fail
  PRINT s_f_edge
  lda TMP3
  jsr print_hexb
  PRINT s_read
  lda TMP
  jsr print_hexb
  PRINT s_expected
  lda TMP2
  jsr print_hexb
  jsr BIOS_OUT_CRLF
  jmp via_reset

; ----------------------------------------------------------------------------
; 7 /IRQ pin: wire /IRQ to the PA0/PB0 node, with a 10k pull-up. Both ports are inputs, PA0 reads the pin.
; ----------------------------------------------------------------------------
t_irqpin:
  PRINT s_t_irqpin
  jsr via_reset
  stz STEP
  lda #1                  ; nothing enabled: the pin is high (the pull-up)
  jsr expect_pa0
  bcs @exit
  lda #$00                ; T2 for 256 cycles, its flag is set and T2 is not enabled
  vwr V_T2CL
  lda #$01
  vwr V_T2CH
  lda #IFR_T2
  jsr wait_flag
  bcc @ended
  FAILMSG s_f_timeout
  jmp via_reset
@ended:
  lda #1                  ; flag set but not enabled: still high
  jsr expect_pa0
  bcs @exit
  lda #$A0                ; enabled: /IRQ goes low
  vwr V_IER
  nop
  nop
  lda #0
  jsr expect_pa0
  bcs @exit
  lda #$20                ; disabled: high again
  vwr V_IER
  nop
  nop
  lda #1
  jsr expect_pa0
  bcs @exit
  lda #$A0                ; enabled: low
  vwr V_IER
  nop
  nop
  lda #0
  jsr expect_pa0
  bcs @exit
  vrd V_T2CL              ; the flag is cleared by reading T2C-L: high
  nop
  nop
  lda #1
  jsr expect_pa0
  bcs @exit
  jsr via_reset
  jmp t_pass
@exit:
  jmp via_reset

; expect_pa0: A = the level PA0 must have (0 or 1). Counts the steps.
; Exit: carry clear = it has it, carry set = it does not (the failure is printed)
expect_pa0:
  sta TMP
  inc STEP
  vrd V_PORTA
  and #$01
  sta TMP2
  cmp TMP
  beq @ok
  jsr t_fail
  PRINT s_f_pin
  lda STEP
  jsr print_hexb
  PRINT s_read
  lda TMP2
  jsr print_hexb
  PRINT s_expected
  lda TMP
  jsr print_hexb
  jsr BIOS_OUT_CRLF
  sec
  rts
@ok:
  clc
  rts

; ----------------------------------------------------------------------------
; Data
; ----------------------------------------------------------------------------
; The patterns: a 1 walking, a 0 walking, and four more
patterns:
  .byte $01, $02, $04, $08, $10, $20, $40, $80
  .byte $FE, $FD, $FB, $F7, $EF, $DF, $BF, $7F
  .byte $00, $FF, $55, $AA

; The registers of test 1 and what each one is XORed with, so all 4 hold a different value
regoff:
  .byte V_DDRB, V_DDRA, V_T1LL, V_T1LH
regmask:
  .byte $00, $FF, $55, $0F

; Test 4: a value written to the IER and what is read back
ier_tab:
  .byte $7F, $80          ; all disabled
  .byte $C0, $C0          ; enable T1
  .byte $A0, $E0          ; enable T2 too
  .byte $20, $C0          ; disable T2
  .byte $40, $80          ; disable T1
  .byte $7F, $80

; Test 6: the PCR before the edge, the PCR that makes it, the flag, and whether it must be set.
; PCR: bits 7-5 CB2 (110 low, 111 high), bit 4 CB1 edge (1 rising), bits 3-1 CA2 (110 low, 111 high), bit 0 CA1 edge (1 rising)
edges:
  .byte $0D, $0F, IFR_CA1, IFR_CA1   ; CA2 rises, CA1 on the rising edge: flag
  .byte $0F, $0D, IFR_CA1, $00       ; CA2 falls, CA1 on the rising edge: none
  .byte $0C, $0E, IFR_CA1, $00       ; CA2 rises, CA1 on the falling edge: none
  .byte $0E, $0C, IFR_CA1, IFR_CA1   ; CA2 falls, CA1 on the falling edge: flag
  .byte $D0, $F0, IFR_CB1, IFR_CB1   ; the same for CB2 and CB1
  .byte $F0, $D0, IFR_CB1, $00
  .byte $C0, $E0, IFR_CB1, $00
  .byte $E0, $C0, IFR_CB1, IFR_CB1

; Text
s_menu1:
  .byte C_CR, C_LF, "VIA test, the VIA is at $", 0
s_menu2:                ; a string can not be longer than 255 bytes (BIOS_SERIAL_STR), the menu is in 3
  .byte C_CR, C_LF
  .byte "1 Registers              no wires", C_CR, C_LF
  .byte "2 Timer 2                no wires", C_CR, C_LF
  .byte "3 Timer 1                no wires", C_CR, C_LF
  .byte "4 IFR / IER (IRQ logic)  no wires", C_CR, C_LF, 0
s_menu3:
  .byte "5 Ports                  PAn-PBn", C_CR, C_LF
  .byte "6 Control lines and PB7  CA2-CA1, CB2-CB1, PB7 (PB7-PA7)", C_CR, C_LF, 0
s_menu4:
  .byte "7 /IRQ pin               /IRQ to the PA0/PB0 node, 10k pull-up", C_CR, C_LF
  .byte "A All (1-6)   S Slot   Q Quit", C_CR, C_LF, "> ", 0
s_bye:
  .byte C_CR, C_LF, 0
s_slot:
  .byte C_CR, C_LF, "Slot 1-7 (not 3, it is VIA1): ", 0
s_badslot:
  .byte C_CR, C_LF, "No, slot 3 is VIA1 and 8 is the serial port", C_CR, C_LF, 0
s_allpass:
  .byte C_CR, C_LF, "All tests passed", C_CR, C_LF, 0
s_nfail:
  .byte C_CR, C_LF, "Failures: ", 0
s_pass:
  .byte " PASS", C_CR, C_LF, 0
s_fail:
  .byte " FAIL", 0
s_t_regs:
  .byte C_CR, C_LF, "1 Registers ", 0
s_t_t2:
  .byte C_CR, C_LF, "2 Timer 2 ", 0
s_t_t1:
  .byte C_CR, C_LF, "3 Timer 1 ", 0
s_t_irq:
  .byte C_CR, C_LF, "4 IFR/IER ", 0
s_t_ports:
  .byte C_CR, C_LF, "5 Ports ", 0
s_t_ctrl:
  .byte C_CR, C_LF, "6 Control lines ", 0
s_t_irqpin:
  .byte C_CR, C_LF, "7 /IRQ pin ", 0
s_reg:
  .byte " reg ", 0
s_wrote:
  .byte " wrote ", 0
s_read:
  .byte " read ", 0
s_expected:
  .byte " expected ", 0
s_ticks:
  .byte "ticks ", 0
s_f_early:
  .byte " the flag is set right after the start", 0
s_f_nocount:
  .byte " T2 does not count down", 0
s_f_timeout:
  .byte " the flag never came", 0
s_f_rdclr:
  .byte " reading the counter low does not clear the flag", 0
s_f_wrclr:
  .byte " writing the IFR bit does not clear the flag", 0
s_f_again:
  .byte " one-shot: a second flag without a restart", 0
s_f_time:
  .byte " T2 takes the wrong time (expected $46 to $48 ticks)", 0
s_f_time1:
  .byte " T1 takes the wrong time (expected $63 to $65 ticks)", 0
s_f_ab:
  .byte " bad pins, A to B ", 0
s_f_ba:
  .byte ", B to A ", 0
s_f_pb7:
  .byte " PB7 does not toggle with T1 (PB7-PA7 wire?)", 0
s_f_edge:
  .byte " edge step ", 0
s_f_pin:
  .byte " /IRQ pin, step ", 0
