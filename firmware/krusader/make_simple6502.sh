#!/bin/sh
# Assembles and links Krusader on its own, without the BIOS. Output (.o, .lst, .bin, .lbl and
# .map) goes to krusader/out/. The rest of the 32K image is left empty (zeros), only the KRUSADER
# region ($CC00-$DBFF) has code.
# To build the complete ROM (BIOS + BASIC + Krusader) use ../make_rom.sh.
#
# -I .   finds the Krusader files: platform.inc, rom.asm, defines.asm and zeropage.inc.
# -I ..  finds the files Krusader shares with the BIOS: bios_jumptable.inc.
# ../simple6502.cfg is the linker config for the whole ROM.
cd "$(dirname "$0")" || exit 1
NAME=Simple6502-Krusader
mkdir -p out &&
ca65 --cpu 65C02 -I . -I .. krusader.asm -o out/$NAME.o -l out/$NAME.lst &&
ld65 -C ../simple6502.cfg out/$NAME.o -o out/$NAME.bin -Ln out/$NAME.lbl -m out/$NAME.map
