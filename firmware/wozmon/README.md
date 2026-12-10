# WozMon for the simple6502

The monitor of the simple6502: WozMon, the Woz Monitor that Steve Wozniak wrote for the Apple 1 in 1976, adapted to this board. It is in the ROM at
$FF00 and it is what starts when the BIOS is done. You examine and change memory with it, run programs, load and save Intel HEX, and start BASIC
and Krusader.

It is a module of the ROM like [BASIC](../basic/README.md) and [Krusader](../krusader/README.md): it assembles on its own and is linked with the
BIOS. It uses the BIOS only through the [jump table](../docs/BIOS_MANUAL.md) (`bios_jumptable.inc`), and the BIOS reaches it through three entry
points at the start of its ROM region.

Original: the source of the Woz Monitor was printed in the Apple-1 Operation Manual (1976) and has no license. See the License section of the
[firmware README](../README.md#license).

## Files

| File | Purpose |
|---|---|
| `wozmon.s` | The monitor: the entry points, the line loop, the parser, and the commands |
| `zeropage_wozmon.s` | The monitor variables, in the range reserved for WozMon |
| `make_simple6502.sh` | Builds WozMon on its own to `out/`. To build the complete ROM use `../make_rom.sh` |

`../bios_jumptable.inc` (the BIOS jump table and public addresses), `../zeropage.s` (the system zero page map and the range reserved for WozMon) and `../simple6502.cfg` (the linker
config) are shared with the BIOS.

## Entry points

Three `JMP`s at the start of the `MONITOR` region ($FF00). They are fixed addresses, like BASIC's, `wozmon.s` checks at link time that they are where
`bios_jumptable.inc` says.

| Address | Symbol | Used by |
|---|---|---|
| $FF00 | `WOZMON_COLD_START` | The BIOS reset: prints `> WozMon <` and starts the monitor |
| $FF03 | `WOZMON_START` | `BIOS_MONITOR`: starts the monitor (BASIC's `MONITOR` statement, the `$` command of Krusader) |
| $FF06 | `WOZMON_RUNLINE_START` | `BIOS_WOZ_RUNLINE`: runs a line of monitor commands and returns |

## Memory

The monitor itself is in $FF09-$FFF7 of the `MONITOR` region ($FF00-$FFF9), with the entry points. That includes the 45 bytes that print the registers
(`REGDISPLAY`), 2 bytes are free. The commands (`R`, `L`, `S`, `P`, `I`, `K`) and the
banner do not fit there, they are in their own segment `WOZCMD`, which the linker puts in the BIOS area of the ROM, right after the BIOS code.

Its variables (`XAML`, `YSAV`, `MODE` and `WOZ_LINE`) are declared in `zeropage_wozmon.s`, in the range that `../zeropage.s` reserves for WozMon, and listed in the
[zero page map](../docs/ZEROPAGE_MAP.md). They are volatile, nothing keeps them between lines. The store address (`STL`/`STH`) and the hex value (`L`/`H`) are not new bytes: they are the range of
`BIOS_IHEX_SAVE` in the BIOS zero page (`BIOS_IHEX_ADDR` and `BIOS_IHEX_END`). "`START.END` `S`" leaves them where the routine wants them, so the `S` command
calls it without copying anything. The line it runs is read into `IN_BUF` ($0200).

## What the BIOS does for it

WozMon does not touch the hardware. It asks the BIOS for everything:

| It needs | The BIOS routine |
|---|---|
| The line, with the prompt, the editing keys and upper case | `BIOS_SERIAL_GETLINE` |
| To print a character, two hex digits, CR + LF, a string | `BIOS_SERIAL_OUT`, `BIOS_SERIAL_HEX`, `BIOS_OUT_CRLF`, `BIOS_SERIAL_STR` |
| The `L` and `S` commands | `BIOS_IHEX_LOAD`, `BIOS_IHEX_SAVE` |
| The `R` command | `BIOS_REG_SAVE` (the registers are shown by WozMon itself, `P` shows them again) |
| The `I` and `K` commands | `BIOS_BASIC_WARM`, `BIOS_BASIC_COLD` (and the `BIOS_BASIC_STARTED` flag), `BIOS_KRUSADER` |

## Changes from the original

- Standard ASCII, not the Apple 1 with bit 7 set. Lowercase is accepted (the BIOS converts it).
- The line is read by the BIOS. A prompt `\` is shown at the start of every line, ESC cancels the line, BS and DEL erase on the screen.
- The parser runs a line from anywhere in memory (`BIOS_WOZ_RUNLINE`), so other programs can use the monitor syntax. It returns the result in the
  carry, like the BIOS routines do: clear = the line ran, set = bad input (the monitor shows a `?`).
- 16 bytes per line in the examine, not 8.
- The commands `R` (run), `L` (load Intel HEX), `S` (save Intel HEX), `P` (show the registers), `I` (the BASIC interpreter, it was `X`) and `K` (Krusader).
- After an `R`, WozMon prints the registers and flags the program left (`BIOS_REG_SAVE` keeps them in the zero page bytes of the Intel HEX
  scratch, the display is in `WOZCMD`), and turns decimal mode off if the program left it on. `P` shows them again.
  The command letters are not hex digits (A-F), so they never clash with an address: `B000` examines $B000.
- The output goes through the BIOS routines, not the ACIA, so it waits for the transmitter and does not use a delay loop.

## Building

    ./make_simple6502.sh        # out/Simple6502-WozMon.bin, a 32 KB image with only WozMon in it
    ../make_rom.sh              # the complete ROM: BIOS, WozMon, BASIC and Krusader

## Tested

By the serial tests (`../test/serial_tests.py`, `../test/README.md`): examine, store, block examine, bad input, the line from different addresses,
the `R`, `L` and `S` commands and their carry, and the stack, running the complete ROM.
