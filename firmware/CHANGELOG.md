# Changelog

All notable changes to the simple6502 BIOS are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.1]
### Changed
- `BIOS_SD_INIT` sends CMD0 up to 10 times (`SD_CMD0_TRIES` in `defines_simple6502.s`), with the 80 idle clocks before each try and a 10 ms wait (`SD_CMD0_WAIT_MS`) after a failed one.
  The first `BIOS_SD_INIT` after a cold boot failed once on the board and worked the next time: a card that has just been powered may not answer the first CMD0.
- `BIOS_SD_INIT` returns the step that failed in A when carry is set (`SD_E_INIT_CMD0`, `SD_E_INIT_CMD8`, `SD_E_INIT_ACMD41`, `SD_E_INIT_OCR`, `SD_E_INIT_BLKLEN`, `SD_E_INIT_MMC`).
  Before it returned only carry. Programs that only test carry are not affected.
### Fixed
- `BIOS_SD_INIT` left `BIOS_SD_TYPE` set to `SD_SDSC` or `SD_MMC` when CMD16 failed. It is `SD_ERR` on every failure now.
- `userprog/sd_test.s` shows the step on the LEDs when the init fails (`%1111 cccc`).
## [1.0.0]
### Changed
- The first stable version: the BIOS is no longer 0.x. There is no code change from 0.21.0, only the version number (`BIOS_VERSION` returns A=1, X=0, Y=0).
  The jump table (slots 0 to 28, `bios_jumptable.inc`) is the public ABI. Its contract is the one in `bios_header.s`: the entries are append-only, a slot is never moved, reordered or removed.
  The zero page variables the BIOS publishes in `bios_jumptable.inc` have the addresses in `docs/ZEROPAGE_MAP.md`.
## [0.21.0]
### Added
- The SD card driver, `sd_card.s`, included at the end of the `BIOS` segment (the code before it keeps its addresses). SPI is bit-banged on a VIA port, SPI mode 0.
- `BIOS_SD_INIT` ($8051, slot 27): initializes the card into SPI mode and sets `BIOS_SD_TYPE` (`SD_MMC`, `SD_SDSC`, `SD_SDHC`). Carry clear = ready, set = failed.
- `BIOS_SD_READ_BLOCK` ($8054, slot 28): reads the 512 byte block `BIOS_SD_LBA` (4 bytes) into `BIOS_SD_BUF` (2 bytes), which advances by 512. SDHC and SDXC cards get the block number,
  SDSC and MMC cards get the byte address (block * 512, so the block must be below 2^23). The CMD17 command is built on the stack and removed from it again. Carry clear = OK,
  set = error and A has the code: the data error token ($01-$0F), the R1 of CMD17 with bit 7 set, `SD_E_RANGE` ($FD), `SD_E_NOT_INIT` ($FE) or `SD_E_TIMEOUT` ($FF).
- `SPI_VIA_BASE` and `SPI_ON_PORT_A` in `defines_simple6502.s` choose the VIA (an `IO_x` slot, IO_3 is the default) and the port the SPI bus is on.
- `SD_BUF` ($3A-$3B) and `SD_LBA` ($3C-$3F), the zero page arguments of the SD block routines. `BIOS_SD_BUF` and `BIOS_SD_LBA` are in `bios_jumptable.inc`.
### Changed
- `SD_TYPE` moved from $EE to $39, so all the SD variables are together in $39-$3F, and the top of the zero page ($EE-$FF) is free. `BIOS_SD_TYPE` has the new address:
  a program built with an older `bios_jumptable.inc` has to be assembled again. Krusader has asserts that keep its variables off $39-$3B.
- The SPI and SD routines moved from `userprog/userprg.s` into the BIOS. The SD test is `userprog/sd_test.s` and calls the jump table.
## [0.20.0]
### Added
- `BIOS_REG_SAVE` ($804E, slot 26): saves A, X, Y, the flags and the stack pointer in zero page (`BIOS_REG_A`, `BIOS_REG_X`, `BIOS_REG_Y`, `BIOS_REG_SP`, `BIOS_REG_P`) and keeps
  all of them, so it can be called from anywhere. Showing them is not a BIOS routine: WozMon prints them itself (`A-12 X-34 Y-56 S-FD P-31 nv-bdizC`, in `WOZCMD`).
  They share the bytes of the Intel HEX scratch (only `REG_P` is a new byte), which are never in use while the registers are looked at: a load or a save destroys them.
  The save is for WozMon now, and for the `BRK` handlers next (WozMon and Krusader's mini-monitor will share it, each with its own display).
- WozMon: the `R` command prints the registers and flags the program left when it returns, and the `P` command prints them again. `R` also turns decimal mode off if the
  program left it on (the BIOS routines need it off). The printing is 45 bytes in WozMon's own region at $FF00 (`REGDISPLAY`, a loop over the 5 registers and the 8 flags that reads the saved bytes with a zero page,X
  that wraps), 2 bytes are left there. The new line, the tables and the commands are in `WOZCMD`.
### Tested
- The saved values and the kept registers and flags, the format, all the flags, the stack pointer, a program that leaves decimal mode on, and that a load destroys them.
## [0.19.0]
### Added
- `BIOS_DELAY_MS` ($804B, slot 25): wait A milliseconds, 0 to 255 (0 returns at once). A, X, Y and all the flags are kept. It is the `delay_ms` of
  `userprog/userprg.s`, now a BIOS routine. It counts cycles (1844 per ms and 43 per call at 1.8432 MHz), never shorter than asked, about 0.35% longer with the
  10 ms timer tick running. Tested for its time (the cycles of every delay), the registers and the flags.
- `SD_TYPE` ($EE, zero page), the type of the SD card the BIOS found. The reset sets it to `SD_ERR`. `BIOS_SD_TYPE` and the values `SD_ERR`, `SD_MMC`, `SD_SDSC`
  and `SD_SDHC` are in `bios_jumptable.inc`. The SPI and SD card constants are in `defines_simple6502.s`.
### Changed
- The `BIOS` segment is aligned to 64 bytes (`align = 64` in `simple6502.cfg`) so that the loops of `delay_ms` cannot cross a page, which would add a cycle to a
  taken branch. The BIOS code starts at $8080 now, it was $804E after the jump table. An assert in `BIOS.s` checks it too.
- `userprog/userprg.s` calls `BIOS_DELAY_MS`, its own `delay_ms` is gone.
- The WozMon variables are declared by the WozMon module, like BASIC's: `wozmon/zeropage_wozmon.s`, in a range that `zeropage.s` reserves for WozMon
  (`WOZMON_ZP_START`, `WOZMON_ZP_END`, $24-$2F), with an assert. They were in `zeropage.s`.
- **`BIOS_IHEX_SAVE` takes its range in zero page, not in registers:** `BIOS_IHEX_ADDR` (first address) and `BIOS_IHEX_END` (last address, inclusive), 2 bytes
  each, in the Intel HEX block of `zeropage.s` (`IHEX_END` first, then `IHEX_ADDR`). It was `PTR_TX` and A/X. `PTR_TX` is now only the input of `BIOS_SERIAL_STR`.
  WozMon's `STL`/`STH` and `L`/`H` are these same bytes (aliases in `zeropage_wozmon.s`), so its `S` command calls the routine without copying anything, and the
  BIOS does not depend on a module's variables. Programs that call it set the two pairs first: BASIC `SAVE` and Krusader's `S` are changed (Krusader copies its
  4 bytes in one loop, which saved 3 bytes). The routine is `save_ihex` itself, 2 bytes less stack (8).
- The unused "monitor register print" block of the zero page (`PC_REG` ... `SR_REG`, 7 bytes) is gone.
- The zero page map lists every address, the other documents link to it.
## [0.18.0]
### Changed
- **The monitor command that starts BASIC is `I` now (the interpreter), it was `X`.** `X` is not a command any more. The commands are `R`, `L`, `S`, `I`
  and `K`: none of them is a hex digit (A-F), so a command never clashes with an address. Everything that said the `X` command (the BASIC warm start
  flag, Krusader, the docs) says `I`.
## [0.17.1]
### Changed
- **WozMon is a module of the ROM now**, like BASIC and Krusader: it is in its own folder, `wozmon/` (`wozmon.s`, `make_simple6502.sh`, `README.md`),
  assembles on its own and is linked by `make_rom.sh`. It was `wozmon_sbc.s`, included by `BIOS.s`.
  - It uses the BIOS only through the jump table. The command decoder (`cmd_dispatch`, `R`, `L`, `S`, `X`, `K`) moved from `BIOS.s` into it, and its
    output goes through `BIOS_SERIAL_OUT`, `BIOS_SERIAL_HEX` and `BIOS_OUT_CRLF` instead of writing to the ACIA with a delay loop. The `S` command
    calls `BIOS_IHEX_SAVE`.
  - Three fixed entry points at the start of its ROM region, like BASIC's: `WOZMON_COLD_START` ($FF00, the BIOS reset, prints the banner),
    `WOZMON_START` ($FF03, `BIOS_MONITOR`) and `WOZMON_RUNLINE_START` ($FF06, `BIOS_WOZ_RUNLINE`), in `bios_jumptable.inc`, checked by asserts in
    `wozmon.s`. The `WOZHEADER` segment is new in `simple6502.cfg`.
  - The commands and the banner (`WOZCMD`, 82 bytes) do not fit in the 250 bytes of the `MONITOR` region and are linked in the BIOS area, after the BIOS code.
- The ABI does not change. The only visible difference: `BIOS_WOZ_RUNLINE` with an `S` command uses 2 more bytes of stack (14 + the program of an `R`).
### Tested
- The serial tests (76) pass unchanged except for the address they examine ($FF00 now holds a `JMP`).
## [0.17.0]
### Changed
- **The carry convention**, stated in the manual, `bios_jumptable.inc` and `bios_header.s`: the routines use the carry like the Apple II ROM, ProDOS and
  the Commodore KERNAL. Carry set (`SEC`, `BCS`) is an error, a failure or a done / end / nothing there condition. Carry clear (`CLC`, `BCC`) is success
  or normal continuation. A routine that cannot fail leaves the carry undefined.
- This changes three routines (the VIA routines and `BIOS_IHEX_LOAD` already followed it). **Programs that call them need the branch flipped:**
  - `BIOS_SERIAL_IN` and `BIOS_SERIAL_POLL`: carry is now clear when a byte arrived and set when there is none (it was the other way round).
  - `BIOS_WOZ_RUNLINE`: carry is now clear when the line was run and set for bad input (it was the other way round).
  The callers in this repository are changed: BASIC (`MONRDKEY`, `MONRDKEY2` and the Ctrl-C check `ISCNTC`), Krusader (`GETKEY`, which still returns
  C=1 for a key to Krusader), and WozMon's loop.
- The monitor `L` command, and so `BIOS_WOZ_RUNLINE` with an `L`, passes the carry of the load on: it is set for a checksum error. The `R` and `S` commands
  return carry clear (the carry the program of an `R` leaves is not passed on). The monitor shows a `?` after an `L` with a checksum error.
- `BIOS_IHEX_SAVE` returns carry clear.
- Krusader's region has 3 bytes free (it was 5).
### Tested
- The serial tests (76 now) check the carry of every routine that sets it, in both directions, against the convention, and BASIC's Ctrl-C and
  Krusader's keyboard through the flipped routines. 10 of them fail against the 0.16.0 ROM.
## [0.16.0]
### Added
- `BIOS_SERIAL_WAIT` ($8045, slot 23): wait for a byte from serial, no echo (a blocking read). A = the byte, X and Y preserved.
- `BIOS_VERSION` ($8048, slot 24): A = major, X = minor, Y = patch. The numbers are `VERSION_MAJOR`, `VERSION_MINOR` and
  `VERSION_PATCH` in `BIOS.s`, and the banner text is built from them.
- The manual has a **Calling conventions and routine reference** section: for every routine the input, the output, the registers it preserves,
  the meaning of the carry, the stack it uses, and the rules for the other flags (undefined, decimal mode must be off, the I flag is not changed).
  `BIOS_LOAD` and `BIOS_SAVE` are documented as reserved for the SD card: do not call.
- The zero page map marks each BIOS variable as `BIOS state` (kept between calls) or `BIOS volatile` (any BIOS call may change it, for example `PTR_TX`),
  also in `zeropage.s` and the manual.
### Changed
- `BIOS_IHEX_LOAD` discards what is still arriving after a checksum error, until the line has been quiet for about 100 ms. Before, the rest of a
  pasted file reached whatever read the keyboard next (BASIC printed a syntax error for each line).
### Tested
- `test/serial_tests.py` has 72 tests that run the complete ROM in py65 with a simulated ACIA console, for what sim65 cannot do (it has no input).
  They cover `serial_getline` (all the flags and keys), `serial_out_nibble` and `serial_out_hex`, the Intel HEX routines (save ranges, load, noise between
  records, bad checksum and what follows it, round trip), `BIOS_WOZ_RUNLINE` and the monitor commands, the BRK vector (default and custom handler),
  the timer interrupt and `TOCKS`, `BIOS_SERIAL_WAIT` and `BIOS_VERSION`, Krusader (cold and warm start, assemble and run, `S` and `O`, `H`, the mini-monitor,
  the `X` command after `K`) and BASIC `SAVE` and `LOAD`. A contract test checks what the manual says about each routine: the registers it preserves, the
  meaning of the carry, the interrupt and decimal flags, and the stack it uses. `test/run_tests.sh` builds the full ROM and runs them when py65 is installed.
  Run against the 0.13.0 ROM, 23 of the first 61 fail, as they should.
## [0.15.0]
### Added
- BASIC `LOAD` and `SAVE` work over the serial port as Intel HEX, using `BIOS_IHEX_LOAD` and `BIOS_IHEX_SAVE` (`basic/loadsave.s`).
  They take no file name. `SAVE` sends the program text as Intel HEX, `LOAD` loads a pasted file, fixes the line links, clears the
  variables and prints `READY.`. With a checksum error the program is cleared.
### Changed
- `BIOS_IHEX_LOAD` (`load_ihex`) returns carry clear after `OK` and carry set after `CKSUM ERR`. The monitor `L` command ignores it.
- `BIOS_LOAD` and `BIOS_SAVE` are no longer called by BASIC. They stay reserved for the SD card, and they are still stubs.
### Tested
- In a 6502 simulator (py65) with a simulated ACIA: `SAVE`, `NEW`, `LOAD` of the captured stream, `LIST` and `RUN` give the same program and
  results, an empty program, and a record with a bad checksum (`CKSUM ERR`, then the program is cleared and BASIC keeps working).
  Not run on the board.
## [0.14.0]
### Added
- Krusader, the editor, symbolic assembler, disassembler and debugger by Ken Wessen, is built into the ROM at
  $CC00-$DBFF (`krusader/`, the portable version from <https://github.com/marianol/krusader>). The monitor command
  `K` starts it, and so does `BIOS_KRUSADER` (jump table slot 20, $803C). `$` in Krusader goes back to WozMon, and its
  `!` command runs a WozMon line (through `BIOS_SERIAL_GETLINE` and `BIOS_WOZ_RUNLINE`). The first `K` after a reset
  is a cold start (banner, empty source, it writes only the $00 at $2000). Every other `K` is a warm start that writes
  nothing to memory: you can leave to WozMon or BASIC and come back to the same source and assembled code, and use
  Krusader as a disassembler on anything in memory. The source is at $2000, `M` shows its range. See `krusader/README.md`.
- Krusader shell command `H` lists the commands (help). The Krusader ROM region is now full, 5 bytes are free.
- Krusader shell commands `S` (save the source as Intel HEX) and `O` (open: load it back), so the source can be saved and loaded without
  the monitor and its addresses. The generic `krusader.asm` can take commands from the platform (`PLATFORM_CMDS`).
- `BIOS_IHEX_LOAD` ($803F, slot 21) and `BIOS_IHEX_SAVE` ($8042, slot 22): the monitor `L` and `S` commands as jump table routines.
  `BIOS_IHEX_SAVE` takes the first address in `BIOS_PTR_TX` and the last one in A (low) / X (high). `BIOS_PTR_TX` ($E7) is in
  `bios_jumptable.inc`, checked by an assert.
- BRK vector: `BIOS_BRK_VECTOR` ($EC-$ED, zero page, `BRK_VECTOR` in `zeropage.s`). The IRQ handler checks the B flag of
  the pushed status and, for a `BRK`, gives A, X and Y back and jumps through the vector, so the handler gets the
  registers and the stack as they were at the `BRK`. The reset points it at `brk_default`, an `RTI`, so a `BRK`
  returns as before until a program sets its own handler. A hardware interrupt takes the old path, with 4 more
  instructions (about 11 cycles) in the 10 ms tick.
- `BIOS_IN_BUF` ($0200) and `BIOS_BASIC_STARTED` ($E9) in `bios_jumptable.inc`, checked against `IN_BUF` and
  `BASIC_STARTED` by asserts in `bios_header.s`, so Krusader has no private copy of them.
- `krusader/make_simple6502.sh` builds Krusader on its own.
### Changed
- The `ROM` region in `simple6502.cfg` is $8000-$CBFF (it was $8000-$DBFF), and a new `KRUSADER` region has $CC00-$DBFF.
  The BIOS uses about 1.2 KB of the 19 KB.
- `make_rom.sh` assembles Krusader too, and links BIOS, BASIC and Krusader.
- Krusader overwrites the BASIC variables, so its entry clears `BASIC_STARTED`: the `X` command cold starts BASIC after it.
### Tested
- In a 6502 simulator (py65) with a simulated ACIA, with the complete ROM: `K` from WozMon, entering, listing, assembling and
  running a program that prints through `BIOS_SERIAL_OUT`, `D`, leaving to WozMon and BASIC and coming back with the source
  intact, saving the source with `S` and loading it back with `O`, a `BRK` into the mini-monitor and `R` back to the shell,
  the mini-monitor and shell `!` commands, `$` to WozMon, `K` again, `X` to BASIC after Krusader (cold start), and a `BRK`
  in a program without Krusader (returns). The BIOS tests (`test/run_tests.sh`) pass, and BASIC alone still builds and
  matches its reference image. Not run on the board.
## [0.13.0]
### Added
- `BIOS_WOZ_RUNLINE` (jump table slot 19, $8039): runs the WozMon command line at the address in A (low) and
  X (high). The line must be null-terminated, in upper case and shorter than 255 characters. C=1 when the
  line was run (an R, L or S command that ended counts too), C=0 for bad input (the rest of the line is
  ignored). A, X and Y are not preserved. The X and K commands do not return. It uses the new zero page
  pointer `WOZ_LINE` ($2C-$2D).
- `GETLINE_PROMPT` ($20) flag for `serial_getline`: X is a prompt character that is printed at the start of
  every line, also after ESC restarts it. X is preserved.
- `WOZ_EXIT` in `BIOS.s`: the end of the R, L and S monitor commands. It drops the return address of
  `cmd_dispatch` and returns from `WOZ_RUNLINE`.
### Changed
- WozMon reads its lines with `serial_getline` (upper case, with the prompt) and runs them with `WOZ_RUNLINE`.
  The line input code of WozMon is gone and the `WOZMON` segment is 25 bytes smaller ($D5, it was $EE).
- Every WozMon line starts with a `\` prompt, on the same line as the typed text. A line with something that
  is not a command or a hex number prints `?` and then the next prompt.
- ESC cancels the line with `*` and a new prompt (the BIOS routine), BS and DEL erase on screen, and a line
  longer than 127 characters rings the bell and drops the extra characters.
- After the R, L and S commands the monitor goes straight to the next prompt, with no extra `\` line.
### Notes
- Tested in a 6502 simulator (py65) with a simulated ACIA: examine, store, block examine, bad input, ESC,
  backspace, lower case input and the R command in the monitor, and `BIOS_WOZ_RUNLINE` called through the
  jump table with the line at different addresses. The L, S, X and K commands were not tested in the simulator.
- Tested on the board (rev 1.6): works as expected.
- An empty line leaves a blank line before the next prompt, because `serial_getline` starts a line with CR+LF.
## [0.12.1]
### Added
- `serial_out_nibble`, public as `BIOS_SERIAL_NIBBLE` (jump table slot 18, $8036): transmits the low nibble
  of A as one ASCII hex digit (0-9, A-F). The high nibble is ignored. A holds the digit on return, X and Y
  are preserved.
### Changed
- `serial_out_hex` sends its high nibble through `serial_out_nibble` and falls into it for the low nibble,
  replacing the duplicated conversion code.
### Tested
- In a 6502 simulator (py65): `serial_out_nibble` for $00, $09, $0A, $0F, $F3 and $AB, and `serial_out_hex`
  for $00, $3F, $A5 and $FF. Not run on the board.
## [0.12.0]
### Added
- `serial_getline`, public as `BIOS_SERIAL_GETLINE` (jump table slot 17, $8033): reads a line from serial
  into `IN_BUF` (null-terminated, CR ends the line, Y = length 0..127), for command interpreters.
  BS and DEL erase the character on screen (BS, SPACE, BS), ESC cancels the line and starts over,
  other control characters are ignored, and a Bell is sent when the buffer is full.
- Option flags in A: `GETLINE_NOECHO` ($80, no echo, for passwords) and `GETLINE_UPPER` ($40, a-z stored
  and echoed as A-Z). A = 0 gives the defaults. The flags are kept in the new zero page byte
  `GETLINE_FLAGS` ($EB).
- `IN_BUF` (WozMon input buffer, $0200), `BUF_LEN` and `BEL` in `defines_simple6502.s`.
### Changed
- The WozMon input buffer `IN` is now `IN_BUF`, declared in `defines_simple6502.s`.
### Notes
- A terminal must send CR or CR+LF on Enter. A terminal that sends only LF is not supported.
- Tested in a 6502 simulator (py65) with a simulated ACIA. Not run on the board.
## [0.11.1]

### Changed

- `via_report` is now `via1_report`, it only reports VIA1. Comments in `BIOS.s`, `bios_jumptable.inc` and
  `defines_simple6502.s` were made more concise, and the equates in `bios_jumptable.inc` are aligned.

### Fixed

- Typos in comments (`interrumpt`, `chech`, `caanot`, `doen`, `Thats`).

### Added

- `test/`: tests of the BIOS routines that run in sim65, cc65's simulator. `test/run_tests.sh` builds the
  BIOS in a temporary folder and runs every `*_test.s`, printing the line of the check that failed.
  `test/test.inc` has the helpers and `test/via_ports_test.s` tests the four VIA port routines through the
  jump table of the real ROM (55 checks). See `test/README.md`.

## [0.11.0]

### Added

- Four public VIA port routines, jump table slots 13 to 16: `BIOS_VIA_CONFIG` ($8027, check VIA X),
  `BIOS_VIA_SET_DDR` ($802A), `BIOS_VIA_READ` ($802D) and `BIOS_VIA_WRITE` ($8030). One convention for
  all four: X = VIA index (0 = VIA1), Y = port (0 = A, 1 = B), A = DDR pattern or data. Carry is the
  result, clear = done and set = failed. They fail, and do nothing, if the VIA was not found at boot
  (its `MACHINE_CONFIG` bit), if the index is not a VIA the BIOS knows, or if the port is not 0 or 1.
  A, X and Y come back unchanged (A holds the value for `BIOS_VIA_READ`), other flags are not defined.
- `VIA_COUNT` in `defines_simple6502.s`: how many VIAs the port routines know. Only VIA1 for now, so
  index 1 and up fail until VIA2 has an address.

### Changed

- `via_init` returns carry clear when it finds the VIA and set when it does not (it was the other way
  round), like the VIA port routines. The reset ignores it.
- These replace the internal port helpers added in 0.10.2 (`via_init_ports`, `via_write_a`,
  `via_write_b`, `via_read_a`, `via_read_b`). Those were never in the jump table. The presence check
  is part of the new routines.

### Tested

- In sim65 (where $7F20-$7F23 are plain memory, so a write can be read back), with a program that calls
  the four routines through the jump table of the real ROM image: 55 checks pass. They cover carry on
  success and failure, A/X/Y preserved, the right register address hit for each port, failures writing
  nothing (bad port, bad index, VIA not found, a VIA2 bit alone), and the stack balanced. Two deliberate
  breakages of the ROM are caught: the port A write moved to port B's address fails the register check,
  and a "found" reported with carry set fails the first check.
- Not run on the emulator or the board.

## [0.10.2]

### Added

- VIA1 port helper routines in the BIOS: `via_init_ports` (A = $00 sets both data direction
  registers, $01 only DDRA, $02 only DDRB; X = DDRA mask, Y = DDRB mask; carry set if A is not a
  valid mode, nothing else changes), `via_write_a` and `via_write_b` (write A to the port),
  `via_read_a` and `via_read_b` (read the port into A). They are not in the jump table yet, so only
  BIOS code can call them.

### Changed

- BASIC: `ENTROPY` in `basic/defines_basic.s` now points at `BIOS_GET_TOCKS`, the planned source for the `RND`
  seed. It is not wired into `RND` yet (there is a todo in the file), and the BASIC binary is unchanged.

### Fixed

- Typos in comments in `BIOS.s`, `wozmon_sbc.s`, `defines_simple6502.s` and `userprog/userprg.s`, including the part
  number in the WozMon header (`MC60B50` is `MC68B50`) and the `ACIA_TDRE` comment. The label of the serial
  transmit loop is `poll_acia` (it was `pool_acia`), it polls the ACIA status.

### Tested

- Assembled, and the opcodes, register addresses and branch targets of the new routines were
  checked in the listing. Not run: nothing calls them yet.

## [0.10.1]

### Changed

- Removed `VIA_PRESENT`: it was the same information as `BIOS_CFG_VIA1` in `MACHINE_CONFIG`.
  `via_report` now reads the config byte. That moved the variables after it down by 1:
  `BASIC_STARTED` is at $E9 and `MACHINE_CONFIG` at $EA (`BIOS_MACHINE_CONFIG` follows, rebuild
  programs that use the symbol).

### Tested

- In the emulator: with the VIA the banner has the VIA line and `$E9`-`$EA` read 00 03; with no VIA at
  $7F20 the banner has no VIA line, the ROM still boots to the monitor and `$E9`-`$EA` read 00 01.

## [0.10.0]

### Added

- `BIOS_GET_TOCKS` (jump table slot 12, $8024): reads the 24-bit TOCKS clock as a consistent value,
  A = low byte, X = middle, Y = high. The interrupt can increment TOCKS between two reads of its
  bytes, which makes a program reading $E0-$E2 itself see a value off by 256 ticks. The routine masks
  interrupts for the three loads and restores the caller's I flag.
- Machine configuration byte, `MACHINE_CONFIG` ($EB, `BIOS_MACHINE_CONFIG` in `bios_jumptable.inc`):
  one bit per peripheral, set when the BIOS found and initialized it. Bit 0 `BIOS_CFG_SERIAL`
  (set by `serial_init`), bit 1 `BIOS_CFG_VIA1` (set by `via_init` when it finds the VIA, cleared
  if not), bit 2 `BIOS_CFG_VIA2` reserved. The reset clears the byte. The linker checks that the
  address in `zeropage.s` and in the include agree.

### Changed

- `init_serial` is now `serial_init`. The ROM identification string at the start of the BIOS is
  `BIOS-simple6502-v<version>` (it was `simple6502 BIOS Ver: <version>`). The reset also clears
  `RAM_SIZE` before the POST sets it.
- The POST's RAM walk pointer is a scratch local to `post`, no longer declared in `zeropage.s`
  (a value only one routine uses, which it initializes itself, is not declared). That moved the
  variables after it down by 2: `VIA_PRESENT` is at $E9, `BASIC_STARTED` at $EA and
  `MACHINE_CONFIG` at $EB (`BIOS_MACHINE_CONFIG` follows). `docs/ZEROPAGE_MAP.md` now says that zero
  page that is not declared is scratch, free for programs to use.
- The TOCKS jiffy clock is verified in the emulator, which now delivers VIA interrupts.
  This replaces the note in 0.7.0 that said it could not be tested. With the tick running:
  `TOCKS` counts up during the monitor, an Intel HEX `L` load, a loaded program, `S` save,
  BASIC (a `FOR` loop, Ctrl-C, `MONITOR` and `X`) and keyboard input, and none of them is
  disturbed by the interrupt. Measured against the emulator's cycle counter, one tick is
  about 18,500 cycles, which is 10 ms (18,432) within the 1% the measurement can resolve.
- Removed the "STUB" block in `post` that said the timer was still to do. `via_init` starts it.
- `irq_handler` now saves A, X and Y on entry (`pha`, `phx`, `phy`) and restores them before the
  `RTI`, so the sources that will be added to it can use any register. Before, it only saved A
  because it only used A. Checked with a program that keeps known values in A, X and Y in a loop
  while the tick fires: it stays intact with the real handler, and with a test handler that
  trashes X and Y but saves them. It breaks with the same test handler without the X/Y save.

### Fixed

- `via_init` clears TOCKS before it looks for the VIA. Before, TOCKS was only cleared when a VIA was
  found, so without the I/O card it kept what the memory tests left in zero page ($AA) and never ran.
  It now reads 0.

### Tested

- After the zero page change (emulator, with the VIA): the ROM reaches the monitor and prints the new banner,
  `RAM_SIZE` is $7F00 (the POST RAM walk works with its scratch pointer), `VIA_PRESENT`, `BASIC_STARTED` and
  `MACHINE_CONFIG` read 01, 00 and 03 at their new addresses, and `X`, `MONITOR`, `X` start BASIC, return to
  the monitor and warm start BASIC without the banner.
- In the emulator, with the VIA: a program that calls `BIOS_GET_TOCKS` 6000 times while the tick runs
  never sees the clock go backwards, sees the carry from the low to the middle byte (the clock is
  set to $0000FE first) and gets A, X and Y in the right order; the I flag is kept when it is set
  and when it is clear. The config byte is $03 and BASIC still starts.
- Without a VIA at $7F20: the ROM boots to the monitor, no VIA banner line, TOCKS reads 0, the config
  byte is $01, and BASIC still starts.
- The atomic read is by construction (interrupts masked), sampling cannot show it. For a program that
  reads the three bytes itself, a bad value needs a tick to land in the ~6 cycles between its first and
  last read (about 1 in 3000 reads) and that tick to carry out of the low byte (1 in 256), so about
  1 in 800,000 reads. It is rare, but the value then jumps by about 2.5 seconds.

### Not verified

- On the board. The emulator reloads the timer with N cycles, a real 6522 takes N+2, so the
  `-2` in `VIA_T1_10MS` can only be confirmed with a scope. The I/O card's /IRQ line reaching
  the CPU is also untested.

## [0.9.0]

### Added

- `X` monitor command, like the PET monitor: exit to BASIC. It warm starts BASIC if it has
  been started since reset, and cold starts it if not (a warm start needs what the cold start
  sets up, otherwise it would jump through uninitialized zero page vectors).
- `BASIC_STARTED` ($EC) in the zero page map: cleared by the BIOS reset, set by BASIC's cold
  start.
- BASIC: `MONITOR` statement (jumps to WozMon through `BIOS_MONITOR`) and the `READY.`
  prompt instead of `OK`. See `basic/CHANGELOG.md`.

## [0.8.0]

### Added

- Jump table slots 8 to 11: `BIOS_BASIC_COLD` ($8018) and `BIOS_BASIC_WARM` ($801B) jump
  to BASIC's cold and warm start (`BASIC_COLD_START` $DC00 and `BASIC_WARM_START` $DC03 in
  `bios_jumptable.inc`). `BIOS_LOAD` ($801E) and `BIOS_SAVE` ($8021) call the new
  `bios_load` and `bios_save` routines, which are stubs (just `RTS`) for now. Slots 0 to 7 did
  not move.
- The jump table is checked at link time against `bios_jumptable.inc`, so a slot that is
  added to one and not the other fails the build. BASIC's `header.s` has the same check for
  its two entry points.
- MS BASIC source in `basic/`, imported from the `clean_simple6502` branch of
  [marianol/msbasic](https://github.com/marianol/msbasic) (commit `e2b02db`). It uses the
  BIOS through the jump table (`BIOS_SERIAL_OUT`, `BIOS_SERIAL_POLL`) and reads the top of
  memory from the BIOS `RAM_SIZE`. It builds into the ROM at $DC00.
- `make_rom.sh`: builds the full 32K ROM (BIOS + WozMon + BASIC) into `out/simple6502.bin`.
- `zeropage.s`: the zero page map. It replaces the zero page equates that were in
  `defines_simple6502.s`. Variables are declared with `.res` in fixed-address blocks, and
  `.assert` checks fail the build if a block grows into another one or into the range
  reserved for BASIC ($4A-$DD).
- `docs/ZEROPAGE_MAP.md`: the map of the whole zero page (BIOS and BASIC).

### Removed

- `board_test.s` and its build files in `out/`.

### Changed

- The jump table moved from `BIOS.s` to its own file, `bios_header.s`, included by `BIOS.s`.
- BASIC's `LOAD` and `SAVE` statements now jump to `BIOS_LOAD` and `BIOS_SAVE` instead of
  having their own empty stubs. The BASIC binary grew 5 bytes and its reference binary was
  rebuilt (the only differences were the new glue and the `LOAD` entry in its statement table).
- The user program tools moved to their own folder, `userprog/`, so they build
  independently of the ROM: `userprg.s`, `make_usr.sh`, `simple6502_RAM-Only.cfg` and
  `SPI_prg.txt`. `make_usr.sh` runs from any directory, writes to `userprog/out/` (ignored
  by git, the old `out/userprg.*` files were removed) and finds `bios_jumptable.inc` in the
  folder or in `BIOS_INC` (default `..`). The program binary is unchanged.
- `simple6502.cfg` now also has the `BASROM` region ($DC00-$FEFF) for BASIC, and the
  `ROM` region ends at $DBFF. All segments are optional, so the same file links the BIOS
  alone, BASIC alone or both.
- `defines_simple6502.s` only has hardware definitions now, the zero page variables moved
  to `zeropage.s`. The BIOS code was byte-identical to 0.7.0 after this change (checked).
- `bios_jumptable.inc` is the only copy; BASIC uses it from here.

## [0.7.0]

### Added

- VIA1 support (external I/O card at $7F20):
  - `via_init` detects the VIA by writing/reading two patterns to DDRB, and if
    present configures Timer 1 as a free-running ~10ms periodic interrupt and
    enables it. Sets the `VIA_PRESENT` flag (and carry) when found.
  - The IRQ handler now services VIA1 Timer 1: it checks the IFR, clears the
    flag by reading T1C-L, and increments the 3-byte `TOCKS` jiffy counter.
  - On boot, when the VIA is detected, a line is printed under the BIOS banner:
    `## VIA1 on $7F20`.
- VIA helper constants (ACR/IER/IFR masks, Timer 1 10ms reload) and a
  `VIA_PRESENT` zero-page flag.

### Notes

- VIA Timer 1 interrupts are not yet delivered by the simple6502 emulator, so
  the TOCKS tick can only be fully verified on real hardware for now. VIA
  detection and the boot banner are verified in the emulator.

## [0.6.1]

### Fixed

- The Zero Page and Stack (Page 1) checkerboard POST test is now actually run
  in the reset vector. It was described in the 0.5.0 comments and changelog but
  never wired in, which left `post_fail` unreachable. A mismatch now jumps to
  the `post_fail` data-bus fault beacon as intended. `post_fail` was moved to
  just before `post` so the four checks reach it with direct branches.
- Verified in the emulator: normal boot is unchanged, and a deliberately
  broken stack compare hangs in `post_fail` before the stack pointer is set up.

## [0.6.0]

### Added

- `serial_poll`: non-blocking, non-echoing serial read. Returns the byte in A
  with carry set if one was waiting, or carry clear if not. Preserves X and Y.
  Exposed as jump table slot 7 (`BIOS_SERIAL_POLL`, $8015) for programs that
  poll the keyboard and do their own echoing (BASIC GET / Ctrl-C check, games,
  editors).

### Changed

- `serial_in` now calls `serial_poll` and then echoes. Behavior is unchanged
  (slot 3, `BIOS_SERIAL_IN`).

## [0.5.0]

### Added

- Power-On Self Test (POST):
  - Zero Page and Stack (Page 1) checkerboard test ($55/$AA), run in the reset
    vector before the stack is used, so Page 1 can be tested without clobbering
    a live return address.
  - RAM walk from $0200 upward; the detected top of RAM (first non-RAM address)
    is stored in the `RAM_SIZE` zero-page variable. The walk stops at the I/O
    boundary ($7F00) so it never writes into hardware registers.
  - `post_fail` fault beacon: on a ZP/stack failure (before serial is up and
    with no onboard indicator in rev 1.6), it drives a ~1 kHz pattern on data
    bit D0 by repeatedly writing to a Zero Page location, observable with a
    scope or logic probe. Placeholder until a real indicator is designed.
- Reserved `TOCKS` as a 3-byte jiffy counter ($E0-$E2) and `POST_PTR`
  ($E9-$EA) in the zero-page map. The VIA Timer 1 tick that drives TOCKS is
  left as a stub until the VIA routines are implemented.

## [0.4.0]

### Added

- Fixed-address BIOS jump table at the start of ROM ($8000), exposing stable
  entry points for external programs (cold start, monitor, and the serial
  routines). The table is append-only so addresses never change across BIOS
  rebuilds.
- `bios_jumptable.inc` with public `BIOS_*` address equates for programs to
  include instead of hardcoding BIOS addresses.
- `burn.sh` to flash a ROM image to an AT28C256 EEPROM via minipro.

### Changed

- `userprg.s` now calls BIOS routines through the jump table include rather
  than hardcoded (and stale) addresses.

## [0.3.0]

### Added

- Intel HEX `LOAD` (`L`) and `SAVE` (`S`) commands over serial.
  - `L` reads an Intel HEX stream and stores each record at the address carried
    in the record itself (no manual deposit address needed). Each record's
    checksum is verified; a bad record aborts with `CKSUM ERR`, and the EOF
    record ends the load with `OK`.
  - `S` dumps a memory range as 16-byte Intel HEX data records plus an EOF
    record, using WozMon's block syntax to set the range (e.g. `0300.0314 S`).
- `cmd_dispatch` BIOS routine that decodes the `R`/`L`/`S` monitor commands, so
  they can be reused from other code.
- `make_usr.sh` now emits an Intel HEX file (via `srec_cat`) alongside the
  binary for easy paste-loading with `L`.

### Changed

- WozMon's inline per-letter command compares were replaced by a single call to
  `cmd_dispatch` in the BIOS. This frees space in the tight MONITOR segment and
  keeps the command logic reusable.

### Tested

- Verified end-to-end on board rev 1.6 and in the simple6502 emulator: load,
  run, checksum-error detection, and save round-trip.

## [0.1.0]

### Added

- Initial BIOS for the simple6502 SBC.
- Serial (ACIA) routines: init, polled transmit/receive, string and hex output.
- WozMon memory monitor adapted to the MC68B50 ACIA, with an `R` command to run
  a program and return to the monitor on `RTS`.

[0.3.0]: https://github.com/marianol/simple6502
[0.1.0]: https://github.com/marianol/simple6502
