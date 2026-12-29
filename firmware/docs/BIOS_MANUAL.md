# simple6502 BIOS Manual

The reference for the simple6502 BIOS: the jump table other programs call, the serial and VIA routines,
the monitor, and how to build and burn the ROM. The overview, the checklist and the version are in the
[firmware README](../README.md). The version history is in [CHANGELOG.md](../CHANGELOG.md).

## Contents

- [Memory map](#memory-map)
- [BIOS jump table (ABI)](#bios-jump-table-abi)
- [Calling conventions and routine reference](#calling-conventions-and-routine-reference)
- [Serial routines](#serial-routines)
- [Jiffy clock](#jiffy-clock)
- [Machine configuration byte](#machine-configuration-byte)
- [VIA ports](#via-ports)
- [SD card](#sd-card)
- [Monitor (WozMon)](#monitor-wozmon)
- [Intel HEX routines](#intel-hex-routines)
- [BASIC LOAD and SAVE](#basic-load-and-save)
- [BRK vector](#brk-vector)
- [Krusader](#krusader)
- [Zero page](#zero-page)
- [Building and burning](#building-and-burning)
- [Tests](#tests)

## Memory map

The whole 64 KB address space, then what is in the ROM and how RAM is used. Only what is there, not byte by byte: the exact addresses of the
BIOS routines are in the jump table below, and the zero page has its own map in [ZEROPAGE_MAP.md](ZEROPAGE_MAP.md).

### Address space

| Address | Size | What |
|---|---|---|
| $0000-$00FF | 256 B | Zero page: variables of the BIOS, WozMon, BASIC and Krusader, see [ZEROPAGE_MAP.md](ZEROPAGE_MAP.md) |
| $0100-$01FF | 256 B | The 6502 stack |
| $0200-$7EFF | 31.75 KB | RAM (see below) |
| $7F00-$7F7F | 128 B | I/O: the serial port, the VIA and the expansion slots (see below) |
| $7F80-$7FFF | 128 B | Not decoded |
| $8000-$FFFF | 32 KB | ROM: BIOS, Krusader, MS BASIC and WozMon (see below) |

### ROM

| Address | Size | What |
|---|---|---|
| $8000-$8056 | 87 B | **BIOS jump table**: the public entry points programs call, 29 `JMP`s of 3 bytes ($8000 is the cold start) |
| $8080-$CBFF | about 19 KB | **BIOS code**: reset and POST, serial port, VIA and jiffy clock, line input, Intel HEX load and save, interrupt handler, and the WozMon commands (`R`, `L`, `S`, `I`, `K`, which do not fit in WozMon's own space). It uses about 1.4 KB of this, the rest is empty (filled with $00) and free for more BIOS |
| $CC00-$DBFF | 4 KB | **Krusader**: editor, assembler, disassembler and debugger. Entry point at $CC00 (monitor command `K`) |
| $DC00-$FEFF | about 9 KB | **MS BASIC**. Entry points at $DC00 (cold start) and $DC03 (warm start). A little free space at the end |
| $FF00-$FFF9 | 250 B | **WozMon**, the monitor: its three entry points at $FF00 ([wozmon/](../wozmon/README.md)) |
| $FFFA-$FFFF | 6 B | **Vectors**: NMI, RESET and IRQ/BRK |

### RAM

RAM is shared: the programs use different parts, and some use the same part at different times.

| Address | What |
|---|---|
| $0200-$027F | **Line buffer** (`IN_BUF`, 128 bytes): where `BIOS_SERIAL_GETLINE` puts the line, and what WozMon and BASIC type into |
| $0280-$02FF | Free |
| $0300-up | **Your programs**: the place for programs loaded from RAM (`userprog/`), and where Krusader puts the code it assembles |
| $0400-up | **BASIC**: the program starts at $0401 and grows up, then the variables. Strings are built from the top of RAM down |
| $2000-up | **Krusader source**: the tokenized source of the program being edited (`S` saves it, `O` loads it) |
| $7B00-$7EFC | **Krusader symbol tables** (the global symbols grow down from $7B00) |
| top of RAM, $7EFF | RAM ends here. The BIOS tests the RAM at reset and keeps the top in `RAM_SIZE`, which BASIC uses as its memory size |

BASIC and Krusader both use RAM from $0400 up, and a BASIC program over about 7.5 KB would overwrite the Krusader source at $2000. After a visit to
Krusader, BASIC starts again with a cold start (the monitor `I` command does it), see [Krusader](#krusader).

### I/O

| Address | What |
|---|---|
| $7F00-$7F0F | `IO_1`: expansion slot 1 |
| $7F10-$7F1F | `IO_2`: expansion slot 2 |
| $7F20-$7F2F | `IO_3`: **VIA 1** (6522): the jiffy clock timer and the I/O ports (`BIOS_VIA_*`) |
| $7F30-$7F6F | `IO_4` to `IO_7`: free, for expansion cards |
| $7F70-$7F7F | `IO_8`: **ACIA** (MC68B50), the serial console |

## BIOS jump table (ABI)

Like a C64 KERNAL, the BIOS exposes its routines through a fixed-address jump
table at the start of ROM ($8000). Each entry is a 3-byte `JMP`, so external
programs call stable addresses that do not change when the BIOS is rebuilt.

The BIOS routines use the same convention for the carry flag as the Apple II ROM, ProDOS and the Commodore KERNAL: carry set (`BCS`) is an error, failure or "nothing there", carry clear (`BCC`) is success. The details of each routine are below.

Call the BIOS from your own programs through the jump table:

```asm
.include "bios_jumptable.inc"
        lda #'A'
        jsr BIOS_SERIAL_OUT
```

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
| $8009 | `BIOS_SERIAL_IN`  | Receive a byte (carry clear = byte in A, set = none) |
| $800C | `BIOS_SERIAL_STR` | Transmit null-terminated string at `PTR_TX`     |
| $800F | `BIOS_SERIAL_HEX` | Transmit A as two ASCII hex digits              |
| $8012 | `BIOS_OUT_CRLF`   | Transmit CR + LF                                |
| $8015 | `BIOS_SERIAL_POLL` | Receive a byte, no echo (carry clear = byte in A, set = none) |
| $8018 | `BIOS_SD_INIT` | | `BIOS_SD_TYPE` (`SD_MMC`, `SD_SDSC` or `SD_SDHC`, `SD_ERR` if it failed). On failure A = the step that failed (`SD_E_INIT_*`) | | clear = card ready, set = failed | 8 | Needs the SPI VIA (see [SD card](#sd-card)). A, X, Y and `PTR_TX` change. Sends the 80 clocks the card needs to wake up and then CMD0, up to 10 times (a card that was just powered may not answer the first one), then a few more commands, ACMD41 can take a second. |
| `BIOS_SD_READ_BLOCK` | `BIOS_SD_LBA` (4 bytes) = the block, `BIOS_SD_BUF` (2 bytes) = where to put the 512 bytes | the block in memory, `BIOS_SD_BUF` advanced by 512 | | clear = OK, set = error with the code in A | 12 | Run `BIOS_SD_INIT` first. A, X, Y and `PTR_TX` change. About 0.11 s for the 512 bytes. See [SD card](#sd-card) for the error codes. |
| `BIOS_BASIC_COLD` | Cold start MS BASIC (new program, memory cleared) |
| $801B | `BIOS_BASIC_WARM` | Warm start MS BASIC (keeps the program and variables) |
| $801E | `BIOS_LOAD`       | Reserved for the SD card LOAD (stub for now, just `RTS`, do not call) |
| $8021 | `BIOS_SAVE`       | Reserved for the SD card SAVE (stub for now, just `RTS`, do not call) |
| $8024 | `BIOS_GET_TOCKS`  | Read the TOCKS jiffy clock: A = low, X = middle, Y = high |
| $8027 | `BIOS_VIA_CONFIG`  | Check VIA (X = VIA index): carry clear = found       |
| $802A | `BIOS_VIA_SET_DDR` | Set DDR (X = VIA index, Y = port 0/1, A = pattern)   |
| $802D | `BIOS_VIA_READ`    | Read port (X = VIA index, Y = port 0/1) -> A         |
| $8030 | `BIOS_VIA_WRITE`   | Write port (X = VIA index, Y = port 0/1, A = data)   |
| $8033 | `BIOS_SERIAL_GETLINE` | Read a line into `IN_BUF`, null-terminated (A = `GETLINE_*` flags, 0 = defaults, X = prompt character), returns Y = length (0..127) |
| $8036 | `BIOS_SERIAL_NIBBLE` | Transmit the low nibble of A as one ASCII hex digit (A = the digit on return, X and Y preserved) |
| $8039 | `BIOS_WOZ_RUNLINE` | Run the WozMon line at A (low) / X (high): null-terminated, UPPER CASE. Carry clear = line run, set = bad input. A, X, Y not preserved |
| $803C | `BIOS_KRUSADER` | Start Krusader, the editor / assembler / disassembler. Does not return |
| $803F | `BIOS_IHEX_LOAD` | Load an Intel HEX stream from serial into memory (the monitor `L` command). Carry clear = OK, set = checksum error |
| $8042 | `BIOS_IHEX_SAVE` | Send memory as an Intel HEX stream (the monitor `S` command): `BIOS_IHEX_ADDR` = first address, `BIOS_IHEX_END` = last address, inclusive, in zero page |
| $8045 | `BIOS_SERIAL_WAIT` | Wait for a byte from serial, no echo (A = the byte, X and Y preserved) |
| $8048 | `BIOS_VERSION` | The BIOS version: A = major, X = minor, Y = patch |
| $804B | `BIOS_DELAY_MS` | Wait A milliseconds (0-255). A, X, Y and the flags are kept |
| $804E | `BIOS_REG_SAVE` | Save A, X, Y, the flags and the stack pointer in zero page. All of them are kept |
| $8051 | `BIOS_SD_INIT` | Initialize the SD card (SPI mode) and set `BIOS_SD_TYPE`. Carry clear = ready, set = failed |
| $8054 | `BIOS_SD_READ_BLOCK` | Read the 512 byte block `BIOS_SD_LBA` into the buffer at `BIOS_SD_BUF`. Carry clear = OK, set = error, A = the code |

```asm
.include "bios_jumptable.inc"
        lda #'A'
        jsr BIOS_SERIAL_OUT
```

## Calling conventions and routine reference

### The carry convention

**Routines use the carry flag the way the Apple II ROM, ProDOS and the Commodore KERNAL do: Carry = 1 (set, `SEC`, test with `BCS`) means an
error, a failure, or a "done / end / nothing there" condition, and Carry = 0 (clear, `CLC`, test with `BCC`) means success or normal continuation.**

So after a call, `BCS` is the error path and `BCC` the normal one. Where a routine has nothing that can fail it says that the carry is not
defined. In this BIOS:

| Carry set (1) | Carry clear (0) |
|---|---|
| `BIOS_SERIAL_IN`, `BIOS_SERIAL_POLL`: no byte arrived | a byte arrived, it is in A |
| `BIOS_VIA_*`: failed (no such VIA, VIA not found, bad port) | done |
| `BIOS_IHEX_LOAD`: checksum error | loaded |
| `BIOS_WOZ_RUNLINE`: bad input, or an `L` command with a checksum error | the line was run |
| `BIOS_IHEX_SAVE`: never | always (it cannot fail) |

### Rules for every routine

- Call with `JSR`. The jump table entries are `JMP`s, so the routine returns straight to you. The ones that do not return say so.
- **Decimal mode must be off** (`CLD`) when you call. The BIOS does not change the D flag, and the hex conversions use `ADC` in binary mode.
- **Interrupts** stay enabled. The 10 ms timer interrupt can happen inside any routine, and it needs 6 more bytes of stack (3 for the
  interrupt, 3 for the registers it saves). It keeps A, X and Y. The I flag is never changed, except for a few cycles inside `BIOS_GET_TOCKS`,
  which gives it back as you had it.
- **Flags:** the carry follows the convention above where the table has an entry for it. Every other flag (N, Z, V, and the carry where the table
  has no entry, and D and I as above) is **not defined** on return, do not test them. The BIOS never sets D.
- **Registers:** A, X and Y are preserved only where the table says so. Everything else may change.
- **Stack:** the bytes used below the return address, measured in the tests, at their worst. It does not include the interrupt.
- **Zero page:** the routines use the BIOS zero page. Some of it is state that the BIOS keeps between calls, and some is volatile: any BIOS call may change it,
  so do not keep anything there. The map marks each variable. `PTR_TX` is the one a program meets: it is an input of `BIOS_SERIAL_STR`,
  and the BIOS changes it when it prints its own messages (the Intel HEX routines do). Set it before every call and do not expect it to be as you left it. The addresses are in [ZEROPAGE_MAP.md](ZEROPAGE_MAP.md).

### Reference

| Routine | Input | Output | Preserved | Carry | Stack | Notes |
|---|---|---|---|---|---|---|
| `BIOS_COLD_START` | | | | | | Does not return. Resets the machine: POST, the BIOS variables, the serial port, then WozMon. |
| `BIOS_MONITOR` | | | | | | Does not return. Enters WozMon. |
| `BIOS_SERIAL_OUT` | A = character | | A, X, Y | | 1 | Waits until the transmitter is ready. |
| `BIOS_SERIAL_IN` | | A = the byte | X, Y | **clear = a byte arrived**, A = it. **Set = none**, A undefined | 3 | Does not wait. Echoes the byte. |
| `BIOS_SERIAL_POLL` | | A = the byte | X, Y | the same | 0 | Does not wait. No echo. |
| `BIOS_SERIAL_WAIT` | | A = byte | X, Y | | 0 | Waits for a byte. No echo. |
| `BIOS_SERIAL_STR` | `PTR_TX` = the string, null-terminated, up to 255 characters | | X, `PTR_TX` | | 3 | A and Y change. |
| `BIOS_SERIAL_HEX` | A = byte | A = the second digit | X, Y | | 4 | Sends two hex digits. |
| `BIOS_SERIAL_NIBBLE` | A = value, only the low 4 bits | A = the digit sent | X, Y | | 1 | Sends one hex digit, 0-9 and A-F. |
| `BIOS_OUT_CRLF` | | | A, X, Y | | 4 | Sends CR and LF. |
| `BIOS_SERIAL_GETLINE` | A = `GETLINE_*` flags (0 = defaults). X = prompt character if `GETLINE_PROMPT` | `IN_BUF` = the line, null-terminated. Y = its length (0-127) | X | | 6 | Waits for CR. Uses all of `IN_BUF` (128 bytes). A and Y change, A is not a result. |
| `BIOS_WOZ_RUNLINE` | A (low), X (high) = the line: null-terminated, upper case, under 255 characters | | none | **clear = the line was run** (an `R` or `S` that ended counts, and an `L` that loaded). **Set = bad input**, the rest of the line is ignored, **or an `L` with a checksum error** | 14 + the program for `R` | Uses the WozMon zero page variables. `I` and `K` do not return. `L` and `S` use the serial port and the registers of the Intel HEX routines. The carry the program of an `R` leaves is not passed on: it is clear. |
| `BIOS_IHEX_LOAD` | the stream, typed on the terminal | | none | **clear = loaded** (after the EOF record). **Set = checksum error** | 5 | Waits for the EOF record. Prints `Paste Intel HEX..`, and `OK` or `CKSUM ERR`. After an error it discards what is still arriving until the line has been quiet for about 100 ms. The records before the error, and the data of that record, are in memory. `PTR_TX` changes. |
| `BIOS_IHEX_SAVE` | `BIOS_IHEX_ADDR` = first address, `BIOS_IHEX_END` = last address, inclusive (2 bytes each in zero page, set them before the call, no registers) | | none | **clear** (it cannot fail) | 8 | `BIOS_IHEX_ADDR` advances as the records go out, and `PTR_TX` changes. If the last address is below the first, only the EOF record is sent. |
| `BIOS_GET_TOCKS` | | A = low, X = middle, Y = high byte of the 10 ms counter | | | 1 | Without a VIA the counter does not run and reads 0. I flag kept. |
| `BIOS_VIA_CONFIG` | X = VIA index (0 = VIA1) | | A, X, Y | clear = found and initialized. Set = failed | 1 | |
| `BIOS_VIA_SET_DDR` | X = VIA index, Y = port (0 = A, 1 = B), A = direction bits (1 = output) | | A, X, Y | clear = done. Set = failed: no such VIA, VIA not found, or port not 0 or 1 | 5 | A failed call does nothing. |
| `BIOS_VIA_READ` | X = VIA index, Y = port | A = the value | X, Y | the same | 5 | |
| `BIOS_VIA_WRITE` | X = VIA index, Y = port, A = the value | | A, X, Y | the same | 5 | |
| `BIOS_VERSION` | | A = major, X = minor, Y = patch | | | 0 | 1.0.1 is A=1, X=0, Y=1. |
| `BIOS_DELAY_MS` | A = milliseconds, 0 to 255 (0 returns at once) | | A, X, Y and **all the flags** | | 4 | Counts cycles at 1.8432 MHz: N ms take 1844 * N + 43 cycles, never shorter than asked. The 10 ms timer tick makes it about 0.35% longer. For more than 255 ms call it again. |
| `BIOS_REG_SAVE` | | `BIOS_REG_A`, `BIOS_REG_X`, `BIOS_REG_Y`, `BIOS_REG_P` (the flags without the B flag) and `BIOS_REG_SP` (the stack pointer the caller has after the call) in zero page | A, X, Y and **all the flags** | | 1 | Shares the bytes of the Intel HEX scratch: a load or a save destroys what it saved. |
| `BIOS_BASIC_COLD` | | | | | | Does not return. MS BASIC cold start (new program, memory cleared). Sets `BASIC_STARTED`. |
| `BIOS_BASIC_WARM` | | | | | | Does not return. Keeps the program and variables. Only after BASIC has been started and nothing overwrote its zero page (check `BASIC_STARTED`, the monitor `I` command does). |
| `BIOS_KRUSADER` | | | | | | Does not return. Starts Krusader. |
| `BIOS_LOAD`, `BIOS_SAVE` | | | all | | 0 | **Reserved for the SD card, do not call.** They are stubs: they return at once and do nothing. What they will take is not defined. |

## Serial routines

The on board serial port is the 68B50 ACIA at IO_8 ($7F70), set to 8-N-1 at 28800 bps by `serial_init`
(the reset calls it). All routines poll the ACIA, there is no interrupt driven receive buffer.

| Routine | What it does |
|---------|--------------|
| `BIOS_SERIAL_OUT` | Waits for the transmitter to be empty and sends A. A, X and Y are preserved. |
| `BIOS_SERIAL_IN` | Reads a byte if there is one and echoes it. Carry clear = byte in A, set = nothing received. |
| `BIOS_SERIAL_POLL` | The same without the echo. For programs that poll the keyboard and echo on their own. |
| `BIOS_SERIAL_STR` | Sends the null-terminated string at `PTR_TX`. Y is not preserved. |
| `BIOS_SERIAL_HEX` | Sends A as two ASCII hex digits. |
| `BIOS_SERIAL_NIBBLE` | Sends the low nibble of A as one ASCII hex digit (0-9, A-F). The high nibble is ignored. A holds the digit on return, X and Y are preserved. This is WozMon's `PRHEX`. |
| `BIOS_OUT_CRLF` | Sends CR + LF. All registers are preserved. |

### Reading a line: `BIOS_SERIAL_GETLINE`

Reads a line of text from the serial terminal into `IN_BUF` for command interpreters and other programs
that need a whole line.

- **Output:** `IN_BUF` holds the line, null-terminated, with the CR stripped. Y = the length (0 to 127).
  The line is at most 127 characters.
- **Input:** A = option flags, 0 for the defaults. OR the flags together. X = the prompt character when
  `GETLINE_PROMPT` is set. X is preserved. A and Y are not.
- **Start of a line:** the routine sends CR + LF first, so the line starts on a fresh line, and CR + LF
  again when the line ends.

| Flag | Value | Effect |
|------|-------|--------|
| `GETLINE_NOECHO` | $80 | The typed characters and backspaces are not echoed (passwords). The newlines, the prompt, the bell and the `*` that ESC prints are still sent. |
| `GETLINE_UPPER` | $40 | a-z are stored and echoed as A-Z. |
| `GETLINE_PROMPT` | $20 | The character in X is printed at the start of every line, also after ESC restarts the line. |

Keys:

| Key | Action |
|-----|--------|
| CR | Ends the line. |
| BS or DEL | Deletes the last character. The routine sends BS, SPACE, BS so it also erases on the screen. At the start of a line it does nothing. |
| ESC | Cancels the line, prints `*` and starts over (with the prompt, if there is one). The flags stay. |
| LF | Ignored, for terminals that send CR + LF. |
| Other control characters | Ignored. |

When the buffer is full, more characters are dropped and a Bell ($07) is sent for each one.

**Terminal setup:** a line ends only with CR. A terminal that sends only LF when Enter is pressed is not
supported, the LF is ignored and the line never ends. Set the terminal to send CR or CR + LF.

```asm
.include "bios_jumptable.inc"
        lda #GETLINE_UPPER|GETLINE_PROMPT
        ldx #'>'                    ; the prompt
        jsr BIOS_SERIAL_GETLINE     ; the line is in IN_BUF, Y = its length
```

## Saved registers

`BIOS_REG_SAVE` saves A, X, Y, the flags and the stack pointer in zero page (`BIOS_REG_A`, `BIOS_REG_X`, `BIOS_REG_Y`, `BIOS_REG_SP`, `BIOS_REG_P`), and gives them all back, so a
program or a handler can call it without changing anything. Showing them is up to the program: WozMon prints them like this after an `R`, and with `P`:

```
A-12 X-34 Y-56 S-FD P-31 nv-bdizC
```

The flags are N V - B D I Z C, a capital letter when the flag is set and lower case when it is clear. `S` is the stack pointer the caller has after the call returns, so it shows a program
that returned with the stack unbalanced. The B flag does not exist in the processor (the `PHP` instruction always pushes it), so it is not saved. WozMon calls `BIOS_REG_SAVE` after an `R` and prints what it saved.

The saved bytes are the Intel HEX scratch of the zero page, which is not in use while you look at them. A load or a save, by any program, destroys them.

## Delay

`BIOS_DELAY_MS` waits A milliseconds and does nothing else, 0 to 255 of them (0 returns at once). A, X, Y and all the flags come back as they were, so it can go anywhere:

```asm
        lda #15
        jsr BIOS_DELAY_MS       ; about 15 ms later
```

It counts cycles, so it needs the 1.8432 MHz clock of the board. Each millisecond takes 1844 cycles (1843.2 are one ms), so it is never shorter than asked, and the
call itself adds 43 cycles once. Interrupts are not masked: the 10 ms timer tick adds about 65 cycles each time, about 0.35% to a delay. For a wait that
does not depend on the clock speed, or more than a quarter of a second, use the jiffy clock below.

## Jiffy clock

When the VIA is found, VIA1 Timer 1 interrupts every ~10 ms and `irq_handler` counts the ticks in
the 3-byte `TOCKS` counter. Use `BIOS_GET_TOCKS` to read it: the interrupt can change `TOCKS`
between two reads of its bytes, so reading the bytes yourself can give a value that is off by 256
ticks. The routine reads the three bytes with interrupts masked and keeps your interrupt state.
Without a VIA the clock does not run and reads 0.

## Machine configuration byte

`BIOS_MACHINE_CONFIG` (in zero page) has one bit per peripheral, set when the BIOS found and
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

## VIA ports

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

## SD card

The SD card is driven by the BIOS (`sd_card.s`) through SPI, bit-banged on a VIA port in SPI mode 0. How the bus works and its timing are in [SPI Communication.md](SPI%20Communication.md).

### Which VIA

The VIA and the port are chosen in `defines_simple6502.s`, so the SD card can be moved to another I/O slot or to port B:

```asm
SPI_VIA_BASE  = IO_3    ; the VIA, one of the IO_x slots (IO_3 is VIA1)
SPI_ON_PORT_A = 1       ; 1 = port A, 0 = port B
```

The pins inside the port are fixed by the code, because the timing and the `BIT`/V flag read depend on them: bit 0 SCLK, bit 1 ~CS1, bit 6 MISO, bit 7 MOSI. SCLK and MOSI should have pull-ups so
they do not float before `BIOS_SD_INIT` runs. If the port is on the VIA that runs the TOCKS clock (VIA1) nothing changes for the clock, the SD routines only touch the port and its DDR. On port B,
bit 7 of the ACR must be 0 (the BIOS sets the ACR to $40 for the timer). The SD routines own the whole port while the card is used: `BIOS_VIA_WRITE` or `BIOS_VIA_SET_DDR` on it would disturb the bus.
The BIOS does not know a VIA other than VIA1 yet (`BIOS_VIA_*` and the machine configuration byte), so a second VIA is only used by these routines.

### Using it

The arguments are zero page variables (addresses in [ZEROPAGE_MAP.md](ZEROPAGE_MAP.md)), set them before every call, the BIOS changes them:

```asm
        jsr BIOS_SD_INIT        ; once, after power on or when the card is changed
        bcs no_card
        lda BIOS_SD_TYPE        ; SD_MMC, SD_SDSC or SD_SDHC
        lda #1                  ; block 1, a 32 bit number, low byte first
        sta BIOS_SD_LBA
        stz BIOS_SD_LBA+1
        stz BIOS_SD_LBA+2
        stz BIOS_SD_LBA+3
        stz BIOS_SD_BUF         ; read it to $0300
        lda #$03
        sta BIOS_SD_BUF+1
        jsr BIOS_SD_READ_BLOCK
        bcs error               ; A = the code
```

- `BIOS_SD_INIT` is not called at reset: it needs a card and takes a while. It sets `BIOS_SD_TYPE`, and `SD_ERR` if it failed. With no card it gives up after about 0.2 s of CMD0 tries, with the error `SD_E_INIT_CMD0`.
- SDHC and SDXC cards are block addressed, the block number goes to the card as it is. SDSC and MMC cards are byte addressed, the BIOS sends block * 512. The card must be 2 GB or less, so the block number
  has to be below 2^23, otherwise the routine returns `SD_E_RANGE`.
- `BIOS_SD_BUF` is advanced by 512 after a good read, so reading the next block at once fills the next 512 bytes. `BIOS_SD_LBA` is not changed.
- The 6 bytes of the CMD17 command are built on the stack and removed before the routine returns.
- Only reading is there for now. Writing a block will be added to the same file.

### Errors of `BIOS_SD_INIT`

On failure carry is set and A has the step that failed (`SD_E_INIT_*` in `bios_jumptable.inc`), and `BIOS_SD_TYPE` is `SD_ERR`:

| A | Meaning |
|---|---|
| `SD_E_INIT_CMD0` $01 | CMD0 did not get $01 after 10 tries: no card, or it does not answer (wiring, power, pull-ups) |
| `SD_E_INIT_CMD8` $02 | CMD8 was answered but the voltage or the echo pattern is wrong |
| `SD_E_INIT_ACMD41` $03 | CMD55 was refused, or the card did not become ready in time |
| `SD_E_INIT_OCR` $04 | CMD58 (read the OCR) failed |
| `SD_E_INIT_BLKLEN` $05 | CMD16 (block size 512) failed |
| `SD_E_INIT_MMC` $06 | An MMC card did not become ready in time (CMD1) |

### Errors of `BIOS_SD_READ_BLOCK`

`BIOS_SD_READ_BLOCK` returns carry set and one of these in A (the `SD_E_*` ones are in `bios_jumptable.inc`):

| A | Meaning |
|---|---|
| $01-$0F | A data error token from the card: bit 0 error, bit 1 card controller error, bit 2 card ECC failed, bit 3 out of range |
| $81-$FC | The R1 response of CMD17 was not $00. Bit 7 is set to tell it from a data token, the rest are the R1 bits ($84 illegal command, $A0 address error, $C0 parameter error) |
| `SD_E_RANGE` $FD | SDSC or MMC card and the block number is too big for a byte address |
| `SD_E_NOT_INIT` $FE | The card was not initialized (`BIOS_SD_TYPE` is `SD_ERR`) |
| `SD_E_TIMEOUT` $FF | The card did not answer in time |

`userprog/sd_test.s` is a test that shows the stages and the result on the Port B LEDs.

## Monitor (WozMon)

WozMon is Steve Wozniak's monitor from the Apple 1, adapted for this board. Enter it from a cold start,
with `BIOS_MONITOR` ($8003), or from BASIC with the `MONITOR` statement.

Every line starts with a `\` prompt, and you type on the same line. The BIOS reads the line with
`serial_getline` (upper case, with the editing keys above), then WozMon runs it. A line with something
that is not a command or a hex number prints `?` and the next prompt. Examine, store and block examine are
as in the original WozMon (`FF00`, `FF00.FF0F`, `0300:A9 00 60`).

### Monitor commands

The single-letter commands are in the WozMon module ([wozmon/](../wozmon/README.md)), which uses the BIOS only through the jump table (the
`L` and `S` commands are `BIOS_IHEX_LOAD` and `BIOS_IHEX_SAVE`). In addition to WozMon's examine/store syntax:

- `R` - run the program at the last examined address (returns to the monitor on `RTS`). When it returns, the monitor prints the registers and flags the
  program left (`A-12 X-34 Y-56 S-F9 P-21 nv-bdizC`, see [Saved registers](#saved-registers)). If the program left decimal mode on, the monitor turns it off.
- `P` - show the registers and flags again, the ones saved by the last `R`. A load or a save (`L`, `S`) destroys them.
- `I` - the BASIC interpreter. It warm starts BASIC (`READY.`, the program and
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
- `K` - start Krusader (see [Krusader](#krusader)). It does not come back, `$` in Krusader returns to the monitor.

### Running a monitor line from a program: `BIOS_WOZ_RUNLINE`

Runs one WozMon command line, so a program can use the monitor syntax and commands (for example to
expand BASIC or to build a command interpreter).

- **Input:** A (low) and X (high) = the address of the line. The line must be null-terminated, in
  **upper case** and shorter than 255 characters. `BIOS_SERIAL_GETLINE` with `GETLINE_UPPER` makes such a
  line in `IN_BUF`.
- **Output:** carry clear = the line was run, to its end (an `R` or `S` command that ended counts too, and an `L` that loaded).
  Carry set = the line has something that is not a command or a hex number and the rest of it is ignored, or an `L` command ended with a checksum error.
- A, X and Y are not preserved. It uses the WozMon zero page variables (`WOZ_LINE` holds the
  address of the line), see [ZEROPAGE_MAP.md](ZEROPAGE_MAP.md).
- The `I` and `K` commands jump away and do not return.

```asm
        lda #GETLINE_UPPER
        jsr BIOS_SERIAL_GETLINE     ; read a line into IN_BUF
        lda #<IN_BUF
        ldx #>IN_BUF
        jsr BIOS_WOZ_RUNLINE        ; run it
        bcs not_valid               ; carry set: it was not valid
```

## Intel HEX routines

The monitor `L` and `S` commands are also in the jump table, so a program can load and save memory without the monitor's syntax.

- `BIOS_IHEX_LOAD`: prints `Paste Intel HEX..`, loads the stream the terminal sends (each record goes to the address it carries) and prints `OK`
  at the EOF record, or `CKSUM ERR` for a record with a bad checksum (the bytes of the records before it, and of that one, are in memory by then).
  Carry is clear after `OK` and set after `CKSUM ERR`. A, X and Y are not preserved.
- `BIOS_IHEX_SAVE`: the range is in zero page, `BIOS_IHEX_ADDR` = the first address and `BIOS_IHEX_END` = the last address, inclusive, 2 bytes each,
  low byte first. There are no register inputs. `BIOS_IHEX_END` comes first and `BIOS_IHEX_ADDR` follows it, so a caller that has its range in two
  adjacent pairs can copy it in one loop, and WozMon uses these bytes as its own pointers so that its `S` command copies nothing. It sends 16-byte
  records and the EOF record. A, X and Y are not preserved.

```asm
        lda #<$2000
        sta BIOS_IHEX_ADDR      ; save $2000-$20FF
        lda #>$2000
        sta BIOS_IHEX_ADDR+1
        lda #<$20FF
        sta BIOS_IHEX_END
        lda #>$20FF
        sta BIOS_IHEX_END+1
        jsr BIOS_IHEX_SAVE
```

## BASIC LOAD and SAVE

The BASIC `LOAD` and `SAVE` statements use these two routines, over the serial port, with no file name (there is no file on a serial port).
`BIOS_LOAD` and `BIOS_SAVE` stay reserved for the SD card.

- `SAVE` sends the program text (`TXTTAB` to `VARTAB`-1) as an Intel HEX stream. Capture what the terminal shows into a file.
- `LOAD` loads a stream: type `LOAD` and paste the file. The records go to the addresses they carry, so a program goes back to where it was saved. BASIC then fixes the links of the lines, which finds the end of the program, clears the variables and prints `READY.`. With `CKSUM ERR` the program is cleared (NEW), because the records before the error are already in memory.
- Load only what `SAVE` made: the fixing of the links does not check what it is given.

## BRK vector

A `BRK` instruction goes through `BIOS_BRK_VECTOR` (2 bytes in zero page, low byte first). The IRQ handler checks the B flag of the
pushed status: for a `BRK` it gives A, X and Y back and does `JMP (BRK_VECTOR)`, so the handler is entered with the registers and
the stack (P, PCL, PCH on top) exactly as they were at the `BRK`. A hardware interrupt (the 10 ms tick) takes the old path.

The reset points the vector at an `RTI`, so a `BRK` returns to the byte after its padding byte until a program sets its own
handler. A handler may do `RTI` to continue after the `BRK`. Krusader sets the vector to its own handler, to enter its debugger.

```asm
        lda #<my_brk
        sta BIOS_BRK_VECTOR
        lda #>my_brk
        sta BIOS_BRK_VECTOR+1
```

## Krusader

Krusader is an editor, symbolic assembler, disassembler and debugger (by Ken Wessen) in the ROM at $CC00-$DBFF. From WozMon type
`K`, or call `BIOS_KRUSADER` ($803C). `H` in Krusader lists its commands. It uses the BIOS serial routines for the console, and the BIOS reads the lines for its `!` command
with `BIOS_SERIAL_GETLINE` and `BIOS_WOZ_RUNLINE`. `$` goes back to WozMon.

The first `K` after a reset starts it cold: the banner, and an empty source (it writes one byte, the $00 at $2000). Every other `K` is a warm start
that writes nothing to memory, so you can go to WozMon or BASIC and come back to the same source and assembled code, or use `D` to disassemble
anything in memory. The source is at $2000: `M` in Krusader prints its range, and its `S` and `O` commands save it and load it back as
Intel HEX. Krusader overwrites some of BASIC's variables, so after it the `I` command cold starts BASIC.
Its memory map, zero page use and how it is built are in [krusader/README.md](../krusader/README.md).

## Zero page

All zero page variables are declared in `zeropage.s` with `.res`, not as equates in `defines_simple6502.s`. The map of the whole zero page, with the
addresses, who uses what, and which BIOS variables are state and which are volatile, is in [ZEROPAGE_MAP.md](ZEROPAGE_MAP.md). It is the only place that lists
them, the rest of the documentation links to it.

## Building and burning

### Building the full ROM (BIOS + BASIC + Krusader)

`make_rom.sh` assembles `BIOS.s`, `basic/msbasic.s` and `krusader/krusader.asm` and links the three with
`simple6502.cfg` into one 32K image, `out/simple6502.bin` (with a `.lbl` label file
and a `.map`). The same `simple6502.cfg` also links the BIOS alone (`make.sh`) and
BASIC alone (`basic/make_simple6502.sh`) and Krusader alone (`krusader/make_simple6502.sh`).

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

### Building loadable programs

The tools to write programs that run from RAM are in [userprog/](../userprog/README.md).
`userprog/make_usr.sh` assembles a program and generates an Intel HEX file. Paste that
`.hex` into the terminal after the `L` command to load it. It is independent of the ROM
build.

## Tests

`test/` has tests of the BIOS routines that run in sim65 (cc65's simulator), in seconds and with no
emulator or board. Run `test/run_tests.sh`, see [test/README.md](../test/README.md).
