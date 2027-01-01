# User programs

A scratchpad to write programs for the simple6502 that run from RAM. `make_usr.sh`
assembles one and generates an Intel HEX file that the monitor loads with `L`. It is
independent of the ROM build and may become its own repo.

## Use

```sh
./make_usr.sh              # builds userprg.s
./make_usr.sh other.s      # builds another source
```

Output goes to `out/` (ignored by git): `.o`, `.lst`, `.lbl`, `.bin` and `.hex`. The script
prints the binary and the `.hex` at the end.

To run it on the board or in the emulator:

1. In the monitor type `L`, then paste the `.hex` file. Each record carries its own
   address, and a bad record stops the load with `CKSUM ERR`.
2. Type the load address and `R` to run it (`1000 R` now, the address is in the cfg and the `make_usr.sh` output lists the labels). An `RTS` returns to the monitor.

## Files

- `userprg.s`: the empty scratchpad program.
- `via_test.s`: tests a 6522 VIA on an I/O slot (the registers, both timers, the IFR/IER logic, the ports and control lines with a few jumper wires, and the /IRQ pin). Menu on the serial port, see the header of the file for the wiring. Build it with `./make_usr.sh via_test.s`.
- `led_dance.s`: plays with the LEDs on port B.
- `sd_test.s`: tests the BIOS SD routines (`BIOS_SD_INIT`, `BIOS_SD_READ_BLOCK`) and shows the stages and the result on the Port B LEDs. Build it with `./make_usr.sh sd_test.s`.
- `SPI_init_working.s`: a copy of the first working SD init, from before the SPI and SD code moved into the BIOS. It is not built.
- `simple6502_RAM-Only.cfg`: linker config. The program goes in the `USR_PROGRAM`
  segment, which starts at the `RAM` region of the cfg ($1000 now. WozMon's input buffer is at $0200).
- `SPI_prg.txt`: notes from an SPI test session (marked v0.6.1): a hex dump of the
  assembled program from $0300 and its linker labels.

## Load address

The program is linked for the start of the `RAM` region in `simple6502_RAM-Only.cfg`, and `make_usr.sh` takes the address of the `.hex` from the same line,
so to move the program change that one line. (`LOADADDR=0x2000 ./make_usr.sh` forces another address in the `.hex` only, the program would not run there.)

## Calling the BIOS

Programs call the BIOS through the jump table (`BIOS_SERIAL_OUT` and the others), never
through internal addresses, so they keep working when the BIOS is rebuilt:

```asm
.include "bios_jumptable.inc"
        lda #'A'
        jsr BIOS_SERIAL_OUT
```

`make_usr.sh` looks for `bios_jumptable.inc` in this folder first, then in the folder
named by `BIOS_INC` (default `..`, the firmware folder). To use this folder on its own,
copy `bios_jumptable.inc` here, or run with `BIOS_INC=/path/to/firmware`.

## Zero page

This folder does not use the BIOS zero page map. Check `../docs/ZEROPAGE_MAP.md` before
using zero page locations. What the map lists as free is scratch for your programs, you are in
charge of not colliding with what you use. The rest is used by the BIOS, WozMon, the monitor, BASIC and Krusader (the map says who uses what,
and which BIOS variables are volatile).

## Requirements

`ca65` and `ld65` (cc65), `srec_cat` (srecord) and `xxd`.
