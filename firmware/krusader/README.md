# Krusader for the simple6502

Krusader is an editor, symbolic assembler, disassembler and debugger for 6502 systems, in about 4 KB. Here it lives
in the ROM next to the BIOS, WozMon and MS BASIC, and uses the BIOS for the console. You can write, assemble,
run and debug 65C02 programs on the board with only a terminal.

The original is **Ken's Rather Useless Symbolic Assembly Development Environment for the Replica 1**, by
Ken Wessen, (c) 2009. The author's site is <https://thewessens.net/collection/apple1/Krusader.htm> and the source is in <https://github.com/st3fan/krusader>.
The original states no license. The portable version in this folder is by Mariano Luna: it assembles with ca65 and has
the platform dependent code split out. It was imported from <https://github.com/marianol/krusader> (the `portable/` folder,
commit `6f60c90`), which has the original sources, the Apple 1 / Replica 1 platform and the porting notes. The manual of
Krusader 1.3 (`krusader13.pdf`) is in that repository.

## Files

| File | Purpose |
|---|---|
| `krusader.asm` | The Krusader source (`portable/src/krusader.asm`). Platform independent. |
| `defines.asm` | Constants and build switches (`portable/src/defines.asm`). |
| `zeropage.asm` | The generic zero page map. Not used here, `zeropage.inc` replaces it. It is kept so this folder is a copy of the source. |
| `platform.inc` | The simple6502 platform: memory layout, console, monitor and the BIOS routines it uses. |
| `rom.asm` | The simple6502 platform code: the entry point, the BRK handler, `GETKEY` and `GETLINE`. |
| `zeropage.inc` | Krusader's zero page map for this board. |
| `make_simple6502.sh` | Builds Krusader on its own, to `out/`. To build the complete ROM use `../make_rom.sh`. |

`../bios_jumptable.inc` is the BIOS jump table include, the same file the other programs use. The linker config is
`../simple6502.cfg`, with the `KRUSADER` region at $CC00.

### Differences from the Krusader repository

The files are the ones in the Krusader repository, except for these changes to the simple6502 platform files:

- `krusader.asm`: the `H` command (help, a list of the commands). The shell can have commands from the platform (`PLATFORM_CMDS`, `PLATFORM_CMD1`, `PLATFORM_CMD2` in `platform.inc`, the routines `PCMD1` and `PCMD2` in `rom.asm`, and their lines of help in `PLATFORM_HELP`). Without them the file builds as before.
- `platform.inc`: no private copy of `IN_BUF`. The BIOS has it as `BIOS_IN_BUF`. It defines the platform commands `S` (save) and `O` (open).
- `rom.asm`: `GETLINE` uses `BIOS_IN_BUF`, and `KENTRY` clears `BIOS_BASIC_STARTED` (see Zero page) and does a warm start when it can. The routines `PCMD1` (save) and `PCMD2` (open) are new.
- `platform.inc` and `zeropage.inc`: comments.
- The `include/bios_jumptable.inc` copy is gone, the BIOS's own file is used.

## Memory

| Area | Address | Notes |
|---|---|---|
| Krusader | $CC00-$DBFF | 4 KB just below BASIC ($DC00). Entry point $CC00. Full: 3 bytes are free. |
| Assembled code | $0300 | Where the BIOS user programs go. |
| Source | $2000 up | |
| Local symbols | $7B00-$7BFF | |
| Forward references | $7C00-$7EFC | RAM ends at $7EFF, so `TABLE_PAGE` ($7B) is the highest possible. |
| Global symbols | grow down from $7B00 | At most 256. |
| WozMon input buffer | $0200-$027F | Untouched. |

BASIC takes the ROM up to the monitor, so Krusader is placed below it rather than next to WozMon. To move it, change the
`KRUSADER` memory region in `../simple6502.cfg` and `KRUSADER_START` in `../bios_jumptable.inc`.

## Using it

From WozMon type `K` (or `CC00 R`, or call `BIOS_KRUSADER`, $803C).
The commands in its shell (the `?` prompt) include `N` new, `L` list, `A` assemble, `R` run and `D` disassemble. `H` lists all the commands. These two are for this board: `S` save the source and `O` open (load) it, as Intel HEX over the serial port. The rest are in
the Krusader manual. Addresses use `$`: `R $300`. `$` goes back to WozMon. The shell `!` and the mini-monitor
`!` read a WozMon line (examine, store, run), run it and come back. An empty line cancels.

### Leaving and coming back, loading and saving

Krusader keeps its source at $2000 (tokenized, ended by a $00) and the assembled code at $0300, in RAM.

- **The first `K` after a reset** is a cold start: it prints the banner and sets the byte at $2000 to $00 (an empty source). That is the only memory it writes. It also takes over the BRK vector, which is how Krusader knows it has been started.
- **Every other `K`** is a warm start: no banner, and it writes nothing to memory (only Krusader's own zero page variables). Use `$` to go to WozMon, or `B` to BASIC from there, and `K` to come back. The source and the assembled code are still there, and `L` lists them. Use it as a disassembler (`D $addr`) on anything in memory, in any state, and it does not touch it.
- `N` (new) empties the source. A reset makes the next `K` a cold start again.
- **Save the source** with the `S` command: it sends the source as an Intel HEX stream on the serial port. Capture what the terminal shows into a file.
- **Load it** with the `O` command (open): paste the HEX file into the terminal. The records go to the addresses they carry, so a source saved with `S` goes back to where it was. Then `L` lists it and `A` assembles it. Load only what `S` saved: the source is not checked, and a record with a bad checksum is reported (`CKSUM ERR`) after its bytes are already in memory.
- `M` prints the range of the source, like `2000-2012`: the range `S` saves.
- `S` and `O` use the BIOS routines `BIOS_IHEX_SAVE` and `BIOS_IHEX_LOAD`, the same ones as the monitor `S` and `L` commands. They work any time after the first `K` since the reset, also to load a source from WozMon with `L` and then `K`.

What can overwrite the source: a BASIC program larger than about 7.5 KB (BASIC's memory starts at $0400, the source is at $2000), another program that uses that RAM, and the monitor `L` command loading over it. BASIC's strings at the top of RAM can overwrite Krusader's symbol tables ($7B00 and up). Those are rebuilt every time you assemble. BASIC itself does not survive a visit to Krusader (see Zero page).

The terminal must send CR for Enter. Lowercase is converted to uppercase and DEL is converted to backspace, by `GETKEY`.
Line feeds are dropped.

The sample programs in the manual call `JSR $FFEF`. Here call `BIOS_SERIAL_OUT` ($8006).

## Console and WozMon routines

| Krusader | Provided by |
|---|---|
| `OUTCH` | `BIOS_SERIAL_OUT` ($8006). |
| `GETKEY` | `BIOS_SERIAL_POLL` ($8015), plus the conversions above. The BIOS sets the carry when there is no key and Krusader wants it clear, so `GETKEY` inverts it. |
| `OUTHEX` (`W_PRBYTE`) | `BIOS_SERIAL_HEX` ($800F), as WozMon's `PRBYTE`. |
| `PRHEX` (`W_PRHEX`) | `BIOS_SERIAL_NIBBLE` ($8036). |
| `MONTOR` | `BIOS_MONITOR` ($8003). |
| `GETLINE` | `BIOS_SERIAL_GETLINE` ($8033) reads the line, then `BIOS_WOZ_RUNLINE` ($8039) runs it. |

`WOZMON_IN_ROM` is 1 with `W_PRBYTE` and `W_PRHEX` overridden, so Krusader carries no copy of the hex routines.

## Zero page

`zeropage.inc` is `zeropage.asm` with the global symbol table pointers moved from $E9-$EE to $5C-$61. The BIOS has
`BASIC_STARTED` and `MACHINE_CONFIG` at $E9-$EA, `GETLINE_FLAGS` at $EB and the BRK vector at $EC-$ED. Krusader's variables
overlap WozMon ($24-$2D), Intel HEX ($30-$35), the register print scratch ($40-$46) and BASIC ($4A-$DD), none of which run
at the same time. The IOBUF at $00 is also used by the POST fault beacon, which only writes it when the POST fails. Two
asserts check that no Krusader variable is in $E0-$ED. The full map is in `../docs/ZEROPAGE_MAP.md`.

Krusader overwrites BASIC's variables in $4A-$61, which include the jump vectors BASIC set up at its cold start, so a BASIC warm
start after Krusader would crash. `KENTRY` clears `BASIC_STARTED`, so the monitor `B` command **cold starts** BASIC after
Krusader. The Krusader source is not affected by that: the BASIC cold start does not clear RAM.

The `!` command runs WozMon's parser in the middle of a Krusader session. The parser uses $24-$2D, and Krusader
uses $29-$2D only while it assembles or searches a table, so it does no harm between commands.

## BRK and the debugger

The BIOS IRQ handler jumps through `BIOS_BRK_VECTOR` ($EC) for a `BRK`. Krusader's entry sets it to `KBRK` (`rom.asm`),
which goes to `DEBUG` when `RUNFLAG` is set (a program started from Krusader is running) and returns with `RTI` otherwise,
as the BIOS does by default. Leaving Krusader does not restore the vector: it keeps behaving as the default unless
`RUNFLAG` is still set.

## Building

    ./make_simple6502.sh        # out/Simple6502-Krusader.bin, a 32 KB image with only Krusader in it
    ../make_rom.sh              # the complete ROM: BIOS, BASIC and Krusader

The object has the BIOS jump table addresses built in, so Krusader is rebuilt with the BIOS by `make_rom.sh`.

## Tested

In an emulator (py65 with a simulated ACIA), with the complete ROM: `K` from WozMon, entering, listing, assembling and
running a program that prints through `BIOS_SERIAL_OUT`, leaving to WozMon and to BASIC and coming back with the source and the
assembled code intact, `D` on code made in WozMon on the first `K` after a reset (only $2000 changed), saving the source as Intel HEX
with `S`, wiping it with `N` and loading it back with `O`, `D` (hex through the BIOS routines), a `BRK` into the mini-monitor
and `R` back to the shell, the mini-monitor `!` command (examine, an empty line, bad input), the shell `!` command, `$` to
WozMon, `K` again, and `B` to BASIC after Krusader (a cold start). Without Krusader, a `BRK` in a program returns, as before.
The BIOS tests (`../test/run_tests.sh`) pass. Not run on the board.

## License

Krusader is (c) 2009 Ken Wessen, who states no license. The changes to make it portable and the simple6502
platform files are by Mariano Luna.
