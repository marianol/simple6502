.feature org_per_seg
.zeropage
; The WozMon zero page variables. WOZMON_ZP_START and WOZMON_ZP_END come from the system zero page
; map (../zeropage.s), which reserves $24-$2F for WozMon and checks that the BIOS blocks stay outside it.
; The check on the WozMon side is at the end of this file.
; They are volatile: the BIOS never uses them (its Intel HEX routines have their own), and nothing keeps
; them between lines. The Krusader ! command runs the WozMon parser and overwrites them, see ../docs/ZEROPAGE_MAP.md.
.org WOZMON_ZP_START
XAML:                   ; Last "opened" location Low
  .res 1
XAMH:                   ; Last "opened" location High
  .res 1
YSAV:                   ; Used to see if hex value is given
  .res 1
MODE:                   ; $00=XAM, $7F=STOR, $AE=BLOCK XAM
  .res 1
WOZ_LINE:               ; Address of the line WOZ_RUNLINE is running (BIOS_WOZ_RUNLINE)
  .res 2
; STL/STH (the store address) and L/H (the hex value parsed) are not new bytes: they are the range of BIOS_IHEX_SAVE
; (BIOS_IHEX_ADDR and BIOS_IHEX_END, bios_jumptable.inc). "START.END S" leaves START in STL/STH and END in L/H, which is
; where the routine wants them, so the S command calls it without copying anything. They are only used while a line runs.
STL = BIOS_IHEX_ADDR
STH = BIOS_IHEX_ADDR + 1
L   = BIOS_IHEX_END
H   = BIOS_IHEX_END + 1
.assert * <= WOZMON_ZP_END + 1, error, "zero page: WozMon variables run past WOZMON_ZP_END (see ../zeropage.s)"
