#!/bin/sh
# Assembles and links WozMon on its own, without the BIOS. Output (.o, .lst, .bin, .lbl and
# .map) goes to wozmon/out/. The rest of the 32K image is left empty (zeros), only the MONITOR
# region ($FF00-$FFF9) has code.
# To build the complete ROM (BIOS + WozMon + BASIC + Krusader) use ../make_rom.sh.
#
# -I ..  finds the files WozMon shares with the BIOS: bios_jumptable.inc and zeropage.s. The variables are in zeropage_wozmon.s.
# ../simple6502.cfg is the linker config for the whole ROM.
cd "$(dirname "$0")" || exit 1
NAME=Simple6502-WozMon
mkdir -p out &&
ca65 --cpu 65C02 -I .. wozmon.s -o out/$NAME.o -l out/$NAME.lst &&
ld65 -C ../simple6502.cfg out/$NAME.o -o out/$NAME.bin -Ln out/$NAME.lbl -m out/$NAME.map
