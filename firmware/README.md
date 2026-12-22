# simple6502 Firmware

This is a BIOS for the simple6502 SBC.

## Requirements

- [x] Serial (ACIA): routines to initialize and manage the serial port.
- [x] Line input from the serial terminal (`BIOS_SERIAL_GETLINE`): editing keys, optional prompt, no echo and upper case.
- [x] Memory Monitor: WozMon, why innovate? It has a `\` prompt and reads its lines with the BIOS line input.
- [x] LOAD/SAVE over serial using Intel HEX (SD card support to come later)
- [x] Public jump table (ABI) at $8000 so programs call the BIOS at fixed addresses.
- [x] BASIC: MS Basic from 1976 to be period correct. As a bonus I will have Woz and Gates code in the same ROM. The source is in [basic/](basic/README.md) and builds into the ROM at $DC00. The jump table has its cold and warm start entries, from WozMon type `I` (or `8018 R`) to start it, and `MONITOR` in BASIC comes back to WozMon. 
- [x] BASIC `LOAD` and `SAVE` over serial, as Intel HEX (`SAVE`, then paste the file after `LOAD`).
- [ ] BASIC `LOAD` and `SAVE` to the SD card, with file names (`BIOS_LOAD` and `BIOS_SAVE` are reserved, they are stubs).
- [x] SPI Interface with a VIA (bit-banged, the VIA is chosen in `defines_simple6502.s`)
- [x] SD Card using SPI: `BIOS_SD_INIT` and `BIOS_SD_READ_BLOCK` (writing a block and a file system are still to do)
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
- [wozmon/](wozmon/README.md): WozMon. [basic/](basic/README.md): MS BASIC. [krusader/](krusader/README.md): Krusader. [userprog/](userprog/README.md): programs that run from RAM. [test/](test/README.md): the BIOS tests.

## Quick start

Build the full 32K ROM (BIOS + WozMon + BASIC + Krusader) and burn it:

```sh
./make_rom.sh                  # build the full ROM, out/simple6502.bin
./burn.sh out/simple6502.bin   # burn it to the EEPROM
```

The terminal must send CR or CR+LF when Enter is pressed (a terminal that sends only LF is not supported).
The BIOS talks 8-N-1 at 28800 bps.

The BIOS prints a banner with its version and the hardware it found (the VIAs), and starts WozMon:

```
## Simple6502 ##
BIOS v0.21.0
## VIA1 on $7F20

> WozMon <

\
```

## License

The code is under different licenses, depending on where it comes from. Each part keeps its own credits and headers.

| Part | Where | License | Source and version used |
|---|---|---|---|
| The BIOS, the changes to WozMon, the glue code of BASIC and Krusader, the tests, the tools and the documentation | this folder | **3-clause BSD**, Copyright 2024 Mariano Luna, see [LICENSE.md](LICENSE.md) | This repository |
| **MS BASIC** | [basic/](basic/README.md) | **2-clause BSD**, as in [mist64/msbasic](https://github.com/mist64/msbasic). That project is built from Microsoft's source, which is under the **MIT license**, Copyright (c) Microsoft Corporation ([microsoft/BASIC-M6502](https://github.com/microsoft/BASIC-M6502/blob/main/LICENSE)) | Based on mist64/msbasic, configured like CONFIG_2A (the CBM2 target). Imported from the `clean_simple6502` branch of [marianol/msbasic](https://github.com/marianol/msbasic), commit `e2b02db`. This build is BASIC 0.1.3 |
| **Krusader** | [krusader/](krusader/README.md) | **No license stated** by the author. Krusader is (c) 2009 Ken Wessen | Krusader 1.3, 65C02 version. The author's site is [thewessens.net](https://thewessens.net/collection/apple1/Krusader.htm), the source repository is [st3fan/krusader](https://github.com/st3fan/krusader). The copy here is the ca65 port 1.3P (portable version) from [marianol/krusader](https://github.com/marianol/krusader), commit `6f60c90` |
| **WozMon** | [wozmon/](wozmon/README.md) | **No license.** It was never published with one: the source was printed in the Apple-1 manual | The Woz Monitor, written by Steve Wozniak in 1976. Adapted to this board by Mariano Luna (see the header of the file) |
| The hardware (the boards) | [../hardware/](../hardware) | **CERN-OHL-S v2**, see [../CERN-OHL-S-v2.txt](../CERN-OHL-S-v2.txt) | This repository |

Krusader and WozMon have no license, so their authors keep all their rights. They are included here, with their credits, for use on this board. If you
are one of the authors and want something changed or removed, please open an issue.

The tools used to build and test it (cc65, minipro, py65) are not part of this repository and have their own licenses.

## Status

**Version 0.21.0** — tested in the simple6502 emulator and on board rev 1.6.

See [CHANGELOG.md](CHANGELOG.md) for the full version history.
