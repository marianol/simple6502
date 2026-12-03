# simple6502 Firmware

This is a BIOS for the simple6502 SBC.

## Requirements

- [x] Serial (ACIA): routines to initialize and manage the serial port.
- [x] Memory Monitor: WozMon, why innovate?
- [x] LOAD/SAVE over serial using Intel HEX (SD card support to come later)
- [x] BASIC: MS Basic from 1976 to be period correct. As a bonus I will have Woz and Gates code in the same ROM. The source is in [basic/](basic/README.md) and builds into the ROM at $DC00. The jump table has its cold and warm start entries, from WozMon type `X` (or `8018 R`) to start it, and `MONITOR` in BASIC comes back to WozMon. Still to do: start it from the BIOS, and write the LOAD/SAVE routines (the BIOS has stubs).
- [ ] SPI Interface with VIA (in IO Card)
- [ ] SD Card using SPI
- [ ] VIA helper routines to interface with a 6522 for I/O

Will come up with some other stuff with 32K I have space for stuff.

## BIOS Jump Table (ABI)

Like a C64 KERNAL, the BIOS exposes its routines through a fixed-address jump
table at the start of ROM ($8000). Each entry is a 3-byte `JMP`, so external
programs call stable addresses that do not change when the BIOS is rebuilt.

The table is **append-only**: new routines are added at the end, existing slots
never move. Include `bios_jumptable.inc` in your program and call the `BIOS_*`
symbols instead of hardcoding addresses.

The table itself is in `bios_header.s` (the `HEADER` segment, included by `BIOS.s`). The
linker checks it against `bios_jumptable.inc`, so when you append a slot, add its
equate there too or the build fails.

| Addr  | Symbol            | Routine                                         |
|-------|-------------------|-------------------------------------------------|
| $8000 | `BIOS_COLD_START` | Cold start / reset                              |
| $8003 | `BIOS_MONITOR`    | Enter WozMon                                     |
| $8006 | `BIOS_SERIAL_OUT` | Transmit A over serial                          |
| $8009 | `BIOS_SERIAL_IN`  | Receive a byte (carry set if data in A)         |
| $800C | `BIOS_SERIAL_STR` | Transmit null-terminated string at `PTR_TX`     |
| $800F | `BIOS_SERIAL_HEX` | Transmit A as two ASCII hex digits              |
| $8012 | `BIOS_OUT_CRLF`   | Transmit CR + LF                                |
| $8015 | `BIOS_SERIAL_POLL` | Receive a byte, no echo (carry set if data in A) |
| $8018 | `BIOS_BASIC_COLD` | Cold start MS BASIC (new program, memory cleared) |
| $801B | `BIOS_BASIC_WARM` | Warm start MS BASIC (keeps the program and variables) |
| $801E | `BIOS_LOAD`       | BASIC `LOAD` (stub for now, just `RTS`)         |
| $8021 | `BIOS_SAVE`       | BASIC `SAVE` (stub for now, just `RTS`)         |
| $8024 | `BIOS_GET_TOCKS`  | Read the TOCKS jiffy clock: A = low, X = middle, Y = high |
| $8027 | `BIOS_VIA_CONFIG`  | Check VIA (X = VIA index): carry clear = found       |
| $802A | `BIOS_VIA_SET_DDR` | Set DDR (X = VIA index, Y = port 0/1, A = pattern)   |
| $802D | `BIOS_VIA_READ`    | Read port (X = VIA index, Y = port 0/1) -> A         |
| $8030 | `BIOS_VIA_WRITE`   | Write port (X = VIA index, Y = port 0/1, A = data)   |
| $8033 | `BIOS_SERIAL_GETLINE` | Read a line into `IN_BUF`, null-terminated (A = `GETLINE_*` flags, 0 = defaults), returns Y = length (0..127) |
| $8036 | `BIOS_SERIAL_NIBBLE` | Transmit the low nibble of A as one ASCII hex digit (A = the digit on return, X and Y preserved) |
| $8039 | `BIOS_WOZ_RUNLINE` | Run the WozMon line at A (low) / X (high): null-terminated, UPPER CASE. C=1 line run, C=0 bad input. A, X, Y not preserved |

```asm
.include "bios_jumptable.inc"
        lda #'A'
        jsr BIOS_SERIAL_OUT
```

### Jiffy clock

When the VIA is found, VIA1 Timer 1 interrupts every ~10 ms and `irq_handler` counts the ticks in
the 3-byte `TOCKS` ($E0-$E2). Use `BIOS_GET_TOCKS` to read it: the interrupt can change `TOCKS`
between two reads of its bytes, so reading the bytes yourself can give a value that is off by 256
ticks. The routine reads the three bytes with interrupts masked and keeps your interrupt state.
Without a VIA the clock does not run and reads 0.

### Machine configuration byte

`BIOS_MACHINE_CONFIG` ($EA, zero page) has one bit per peripheral, set when the BIOS found and
initialized it. The reset clears it, so only what is really there is set. Programs can read it
to see what the machine has. The bit names are in `bios_jumptable.inc`:

| Bit | Name              | Set when                                  |
|-----|-------------------|-------------------------------------------|
| 0   | `BIOS_CFG_SERIAL` | the on board serial port is initialized   |
| 1   | `BIOS_CFG_VIA1`   | VIA 1 is found and initialized            |
| 2   | `BIOS_CFG_VIA2`   | reserved, nothing sets it yet             |

```asm
        lda BIOS_MACHINE_CONFIG
        and #BIOS_CFG_VIA1
        beq no_via
```

### VIA ports

Four routines drive the VIA ports. They all use the same convention:

- `X` = VIA index, 0 is VIA1.
- `Y` = port, 0 is port A and 1 is port B.
- `A` = the DDR pattern (`BIOS_VIA_SET_DDR`, 1 is an output) or the data to write (`BIOS_VIA_WRITE`).
  `BIOS_VIA_READ` returns the value in `A`.
- Carry is the result: **clear = done, set = failed**. A routine fails, and does nothing, if that VIA
  was not found at boot (see the machine configuration byte), if the index is not a VIA the BIOS
  knows, or if the port is not 0 or 1.
- `A`, `X` and `Y` come back unchanged (except the value `BIOS_VIA_READ` returns). The other flags
  are not defined.

Only VIA1 exists for now, so index 1 and up fail.

```asm
        ldx #0              ; VIA1
        ldy #1              ; port B
        lda #$FF            ; all pins are outputs
        jsr BIOS_VIA_SET_DDR
        bcs no_via          ; VIA1 is not there
        lda #$A5
        jsr BIOS_VIA_WRITE
```

## Monitor Commands

WozMon's single-letter commands are decoded by `cmd_dispatch` in the BIOS, so
they can also be reused from other code. In addition to WozMon's examine/store
syntax:

- `R` - run the program at the last examined address (returns to the monitor on `RTS`).
- `X` - exit to BASIC, like the PET monitor. It warm starts BASIC (`READY.`, the program and
  variables are kept). If BASIC has not been started since reset it cold starts it instead,
  because a warm start needs what the cold start sets up. The BASIC `MONITOR` statement
  comes back here. Needs the full ROM (`make_rom.sh`).
- `L` - load an Intel HEX stream from the serial terminal. Each record is stored at
  the address carried in the record itself. 
  Each record's checksum is verified; a bad record aborts with `CKSUM ERR`. 
  The EOF record (`:00000001FF`) ends the load with `OK`.
- `S` - save a memory range as an Intel HEX stream. Use WozMon's block syntax to
  set the range first, e.g. `0300.0314 S` dumps $0300 through $0314 inclusive as
  16-byte data records followed by an EOF record.

### Building loadable programs

The tools to write programs that run from RAM are in [userprog/](userprog/README.md).
`userprog/make_usr.sh` assembles a program and generates an Intel HEX file. Paste that
`.hex` into the terminal after the `L` command to load it. It is independent of the ROM
build.

### Building the full ROM (BIOS + BASIC)

`make_rom.sh` assembles `BIOS.s` and `basic/msbasic.s` and links both with
`simple6502.cfg` into one 32K image, `out/simple6502.bin` (with a `.lbl` label file
and a `.map`). The same `simple6502.cfg` also links the BIOS alone (`make.sh`) and
BASIC alone (`basic/make_simple6502.sh`).

```
$8000-$DBFF  BIOS (jump table first)    $FF00-$FFF9  WozMon
$DC00-$FEFF  MS BASIC                   $FFFA-$FFFF  vectors
```

### Zero page

All zero page variables are declared in `zeropage.s` with `.res`, not as equates in
`defines_simple6502.s`. Each block has a fixed address and a build-time check, so a
block that grows into its neighbour (or into the range reserved for BASIC) fails the
build. The full map, with the BASIC variables, is in
[docs/ZEROPAGE_MAP.md](docs/ZEROPAGE_MAP.md).

### Tests

`test/` has tests of the BIOS routines that run in sim65 (cc65's simulator), in seconds and with no
emulator or board. Run `test/run_tests.sh`, see [test/README.md](test/README.md).

### Burning the ROM

`burn.sh` flashes a ROM image to an Atmel AT28C256 (32K EEPROM) using
[minipro](https://gitlab.com/DavidGriffith/minipro) with a TL866/T48/T56
programmer. It defaults to `out/BIOS.bin` and checks the image is exactly
32768 bytes before writing; minipro erases and verifies automatically.

```sh
./make_rom.sh                  # build the full ROM, out/simple6502.bin
./burn.sh out/simple6502.bin   # burn it to the EEPROM

./make.sh BIOS.s               # or build the BIOS alone, out/BIOS.bin
./burn.sh                      # and burn that one (the default image)
```

## Status

**Version 0.13.0** — tested in the simple6502 emulator. Not tested on board rev 1.6 yet.

See [CHANGELOG.md](CHANGELOG.md) for the full version history.
