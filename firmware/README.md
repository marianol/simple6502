# simple6502 Firmware

This is a BIOS for the simple6502 SBC.

## Requirements

- [x] Serial (ACIA): routines to initialize and manage the serial port.
- [x] Line input from the serial terminal (`BIOS_SERIAL_GETLINE`): editing keys, optional prompt, no echo and upper case.
- [x] Memory Monitor: WozMon, why innovate? It has a `\` prompt and reads its lines with the BIOS line input.
- [x] LOAD/SAVE over serial using Intel HEX (SD card support to come later)
- [x] Public jump table (ABI) at $8000 so programs call the BIOS at fixed addresses.
- [x] BASIC: MS Basic from 1976 to be period correct. As a bonus I will have Woz and Gates code in the same ROM. The source is in [basic/](basic/README.md) and builds into the ROM at $DC00. The jump table has its cold and warm start entries, from WozMon type `X` (or `8018 R`) to start it, and `MONITOR` in BASIC comes back to WozMon. 
- [x] BASIC `LOAD` and `SAVE` over serial, as Intel HEX (`SAVE`, then paste the file after `LOAD`).
- [ ] BASIC `LOAD` and `SAVE` to the SD card, with file names (`BIOS_LOAD` and `BIOS_SAVE` are reserved, they are stubs).
- [ ] SPI Interface with VIA (in IO Card)
- [ ] SD Card using SPI
- [x] VIA helper routines to interface with a 6522 for I/O
- [x] Assembler/disassembler/debugger: Krusader, in the ROM ([krusader/](krusader/README.md)). From WozMon type `K`.
- [ ] A DOS/CPM like interface to interact with SD card and run utilities in ROM

Will come up with some other stuff with 32K I have space for goodies.

## Documentation

- [docs/BIOS_MANUAL.md](docs/BIOS_MANUAL.md): the BIOS manual. The memory map (ROM, RAM, I/O), the jump table, the routine reference,
  the serial, VIA and line input routines, the monitor commands, and how to build and burn the ROM.
- [docs/ZEROPAGE_MAP.md](docs/ZEROPAGE_MAP.md): the zero page map, with the BASIC variables.
- [docs/SPI Communication.md](docs/SPI%20Communication.md): SPI notes.
- [CHANGELOG.md](CHANGELOG.md): the version history.
- [basic/](basic/README.md): MS BASIC. [krusader/](krusader/README.md): Krusader. [userprog/](userprog/README.md): programs that run from RAM. [test/](test/README.md): the BIOS tests.

## Quick start

The BIOS routines use the carry flag like the Apple II ROM, ProDOS and the Commodore KERNAL: carry set (`BCS`) is an error, failure or
"nothing there", carry clear (`BCC`) is success. The manual has the details.

Call the BIOS from your own programs through the jump table:

```asm
.include "bios_jumptable.inc"
        lda #'A'
        jsr BIOS_SERIAL_OUT
```

Build the full 32K ROM (BIOS + WozMon + BASIC + Krusader) and burn it:

```sh
./make_rom.sh                  # build the full ROM, out/simple6502.bin
./burn.sh out/simple6502.bin   # burn it to the EEPROM
```

The terminal must send CR or CR+LF when Enter is pressed (a terminal that sends only LF is not supported).
The BIOS talks 8-N-1 at 28800 bps.

## Status

**Version 0.17.0** — tested in the simple6502 emulator and on board rev 1.6.

See [CHANGELOG.md](CHANGELOG.md) for the full version history.
