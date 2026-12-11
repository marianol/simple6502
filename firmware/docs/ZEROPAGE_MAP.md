# Zero page map

This is the map of the whole zero page. The variables are declared in these files, addresses checked against the ld65 label file:

* `firmware/zeropage.s`, at the BIOS level: the BIOS variables (including the Intel HEX and monitor ones), and the ranges reserved for WozMon (`WOZMON_ZP_START`, `WOZMON_ZP_END`) and BASIC (`BASIC_ZP_START`, `BASIC_ZP_END`).
* `firmware/wozmon/zeropage_wozmon.s`: the WozMon variables.
* `firmware/basic/zeropage_basic.s`: the BASIC variables.

Some overlaps between modules (WozMon, Krusader, BASIC, etc.) are allowed, since the modules do not run at the same time or call each other. If a module needs some variables to persist between calls, that should be called out in the definition.

## How the zero page is declared

This is the main document that documents zero page addresses. Other documents (the manual, the READMEs) may name the variables but should refer to this one via a link, as the source of truth.

Zero page variables are declared in the `zeropage.s` file at the BIOS root, reserving their space (`.res`), never by declaring them as equates (`NAME = $xx`). The declarations of these variables are in a separate file for each module.

* Each block is anchored with `.org` at a fixed address and its variables follow each other with `.res`. Blocks do not move: programs rely on the addresses (`BIOS_SERIAL_STR` reads `PTR_TX`, WozMon needs the two bytes of each of `XAML/XAMH`, `STL/STH` and `L/H` adjacent).
* Each block ends with an `.assert` that fails the build if the block grows into the next one. `zeropage.s` checks the BIOS blocks against the ranges reserved for WozMon and BASIC, `zeropage_wozmon.s` and `zeropage_basic.s` check that their blocks end inside them.
* `basic/msbasic.s` and `wozmon/wozmon.s` include `zeropage.s` too. That is how BASIC gets `RAM_SIZE` (its `MEMSIZ` is a name for it) and the reserved range, so the same map is checked in every build. The linker sees the BIOS bytes twice in the `ZEROPAGE` segment (once per object), which only counts against the 256 byte limit while linking, it is not real RAM use.
* A variable is declared only if more than one routine uses it, or if programs are meant to read or share it. A value that a single routine uses, and that the routine initializes itself, is not declared or reserved: the routine takes a byte of scratch.
* Zero page that is not declared in these files is scratch. It is marked `free` in the table, and any program running on the machine can use it. The program is responsible for not colliding with the other things it uses.
* To add a BIOS variable: add it with `.res` at the end of the block it belongs to (or a new block in a free range), then update this table.

The registers saved by `BIOS_REG_SAVE` (WozMon prints them) share the Intel HEX scratch, which is never in use while they are looked at: a load or a save, by any
program, destroys them.

Status: `BASIC` = BASIC only, `WozMon volatile` = WozMon only, scratch of the monitor (the BIOS has its own for Intel HEX, and the Krusader `!` command overwrites them), `BIOS state` = BIOS only, kept between calls (programs may read it where the manual says so), `BIOS volatile` = BIOS only, **any BIOS call may change it, do not rely on it being preserved** (it is scratch for the routine that uses it, and `PTR_TX` is an input of `BIOS_SERIAL_STR` and the BIOS changes it when it prints its own messages, set it before each call), `BIOS` = BIOS only, `SHARED` = shared on purpose, `OVERLAP` = BASIC and BIOS share bytes by accident, `free` = not declared, scratch that programs can use.

## Overlaps

None. BASIC's block is $4A-$DD (`BASIC_ZP_START` and `BASIC_ZP_END` in `zeropage.s`). $40-$49 is free below it and $DE-$DF is free above it, before the BIOS `TOCKS` at $E0. `MEMSIZ` at $E3-$E4 is the BIOS `RAM_SIZE`, shared on purpose.

## Krusader
Krusader (`krusader/zeropage.inc`) uses $00-$61 and $F0-$FF. It overlaps WozMon ($24-$29), Intel HEX ($30-$37) and BASIC ($4A-$DD), none of which run at the same time. It never touches the BIOS system variables ($E0-$ED), or SD_TYPE and SD_BUF ($39-$3B), and the asserts in `zeropage.inc` check that. SD_LBA ($3C-$3F) is overlapped by `CURMNE`..`LVALH`, temporaries of the assembler that nothing keeps between commands. Its global symbol table pointers are at $5C-$61, moved there from $E9-$EE for that reason. The `!` command runs WozMon's parser, which overwrites a few of Krusader's temporary variables (at $29 and $30), and Krusader uses those only while it assembles or searches a table. Krusader overwrites BASIC's variables in $4A-$61, which include the jump vectors BASIC sets up at its cold start, so a BASIC warm start after Krusader would crash. Its IOBUF at $00 is also used by the POST fault beacon, which only writes it when the POST fails. Krusader overwrites the BASIC variables, so its entry clears `BASIC_STARTED` and the monitor `I` command cold starts BASIC afterwards. This map has no Krusader column, the table below is for BASIC and the BIOS.
## Map

| Bytes | Size | BASIC | BIOS / WozMon | Status | Notes |
| ----- | ---- | ----- | ---- | ------ | ----- |
| $00 | 1 |  | ZP_START | BIOS volatile | fault beacon scratch (post_fail only) |
| $01-$23 | 35 |  |  | free |  |
| $24-$25 | 2 |  | XAML/XAMH | WozMon volatile | WozMon |
| $26 | 1 |  | YSAV | WozMon volatile | WozMon |
| $27 | 1 |  | MODE | WozMon volatile | WozMon |
| $28-$29 | 2 |  | WOZ_LINE | WozMon volatile | WozMon, address of the line `WOZ_RUNLINE` runs |
| $2A-$2F | 6 |  |  | free | inside the range reserved for WozMon |
| $30-$31 | 2 |  | IHEX_END | BIOS volatile | Intel HEX save: the last address, an input of `BIOS_IHEX_SAVE` (public, `BIOS_IHEX_END`). WozMon uses these bytes as its `L`/`H`, so its `S` command copies nothing |
| $32-$33 | 2 |  | IHEX_ADDR | BIOS volatile | Intel HEX save: the first address, an input of `BIOS_IHEX_SAVE` (public, `BIOS_IHEX_ADDR`), it advances as the records go out. Load: the address of the record. WozMon uses these bytes as its `STL`/`STH` |
| $34 | 1 |  | IHEX_LEN / REG_A | BIOS volatile | Intel HEX scratch. The same byte holds A saved by `BIOS_REG_SAVE` (public, `BIOS_REG_A`) |
| $35 | 1 |  | IHEX_TYPE / REG_X | BIOS volatile | Intel HEX scratch / X saved |
| $36 | 1 |  | IHEX_SUM / REG_Y | BIOS volatile | Intel HEX scratch / Y saved |
| $37 | 1 |  | IHEX_TMP / REG_SP | BIOS volatile | Intel HEX scratch / the stack pointer saved (the one the caller has after the call returns) |
| $38 | 1 |  | REG_P | BIOS volatile | the flags saved (without the B flag). The only byte of the saved registers that is not shared |
| $39 | 1 |  | SD_TYPE | BIOS state | the type of the SD card the BIOS found: `SD_ERR` (none or failed, the reset sets it), `SD_MMC`, `SD_SDSC` or `SD_SDHC`. Programs may read it (public, `BIOS_SD_TYPE`) |
| $3A-$3B | 2 |  | SD_BUF | BIOS volatile | SD block routines: the address of the 512 byte buffer, low byte first (public, `BIOS_SD_BUF`). Set it before each call |
| $3C-$3F | 4 |  | SD_LBA | BIOS volatile | SD block routines: the block number, 32 bits, low byte first (public, `BIOS_SD_LBA`). Set it before each call. SDSC and MMC cards get it times 512 as a byte address, SDHC and SDXC as it is |
| $40-$49 | 10 |  |  | free |  |
| $4A-$4C | 3 | USR |  | BASIC | `USR(x)` vector, a `JMP`. Set to IQERR at startup. POKE USR+1 (low) and USR+2 (high) to set the routine address |
| $4D-$4F | 3 | GORESTART |  | BASIC |  |
| $50-$52 | 3 | GOSTROUT |  | BASIC |  |
| $53-$54 | 2 | GOAYINT |  | BASIC |  |
| $55-$56 | 2 | GOGIVEAYF |  | BASIC |  |
| $57 | 1 | Z15 |  | BASIC | null count after CR; unused in this build |
| $58 | 1 | POSX |  | BASIC | cursor column |
| $59-$5A | 2 | LINNUM / TXPSV |  | BASIC | TXPSV (INPUT/READ text pointer save) shares LINNUM |
| $5B | 1 | CHARAC |  | BASIC |  |
| $5C | 1 | ENDCHR |  | BASIC |  |
| $5D | 1 | EOLPNTR |  | BASIC |  |
| $5E | 1 | DIMFLG |  | BASIC |  |
| $5F-$60 | 2 | VALTYP |  | BASIC |  |
| $61 | 1 | DATAFLG |  | BASIC |  |
| $62 | 1 | SUBFLG |  | BASIC |  |
| $63 | 1 | INPUTFLG |  | BASIC |  |
| $64 | 1 | CPRMASK |  | BASIC |  |
| $65 | 1 | Z14 |  | BASIC | output suppress flag (Ctrl-O) |
| $66 | 1 | TEMPPT |  | BASIC |  |
| $67-$68 | 2 | LASTPT |  | BASIC |  |
| $69-$71 | 9 | TEMPST |  | BASIC |  |
| $72-$73 | 2 | INDEX |  | BASIC |  |
| $74-$75 | 2 | DEST |  | BASIC |  |
| $76-$7A | 5 | RESULT |  | BASIC |  |
| $7B-$7C | 2 | TXTTAB |  | BASIC |  |
| $7D-$7E | 2 | VARTAB |  | BASIC |  |
| $7F-$80 | 2 | ARYTAB |  | BASIC |  |
| $81-$82 | 2 | STREND |  | BASIC |  |
| $83-$84 | 2 | FRETOP |  | BASIC |  |
| $85-$86 | 2 | FRESPC |  | BASIC |  |
| $87-$88 | 2 | CURLIN |  | BASIC |  |
| $89-$8A | 2 | OLDLIN |  | BASIC |  |
| $8B-$8C | 2 | OLDTEXT |  | BASIC |  |
| $8D-$8E | 2 | Z8C |  | BASIC | line number of the DATA statement being read |
| $8F-$90 | 2 | DATPTR |  | BASIC |  |
| $91-$92 | 2 | INPTR |  | BASIC |  |
| $93-$94 | 2 | VARNAM |  | BASIC |  |
| $95-$96 | 2 | VARPNT |  | BASIC |  |
| $97-$98 | 2 | FORPNT |  | BASIC |  |
| $99-$9A | 2 | LASTOP |  | BASIC |  |
| $9B | 1 | CPRTYP |  | BASIC |  |
| $9C-$9D | 2 | FNCNAM / TEMP3 |  | BASIC |  |
| $9E-$A0 | 3 | DSCPTR |  | BASIC |  |
| $A1-$A2 | 2 | DSCLEN |  | BASIC | JMPADRS = DSCLEN+1 (3 bytes): a `JMP` used to call the functions (`eval.s` stores the address in JMPADRS+1/+2). Overlaps Z52 and ARGEXTENSION on purpose |
| $A3 | 1 | Z52 |  | BASIC | scratch for garbage collection and LEFT$/RIGHT$/MID$ |
| $A4 | 1 | ARGEXTENSION |  | BASIC |  |
| $A5 | 1 | TEMP1 |  | BASIC |  |
| $A6-$A7 | 2 | HIGHDS |  | BASIC |  |
| $A8-$A9 | 2 | HIGHTR |  | BASIC |  |
| $AA | 1 | TEMP2 |  | BASIC |  |
| $AB | 1 | INDX / TMPEXP |  | BASIC |  |
| $AC | 1 | EXPON |  | BASIC |  |
| $AD | 1 | LOWTR / LOWTRX |  | BASIC | LOWTR+1 is EXPSGN |
| $AE | 1 | EXPSGN |  | BASIC |  |
| $AF-$B3 | 5 | FAC |  | BASIC |  |
| $B4 | 1 | FACSIGN |  | BASIC |  |
| $B5 | 1 | SERLEN |  | BASIC |  |
| $B6 | 1 | SHIFTSIGNEXT |  | BASIC |  |
| $B7-$BB | 5 | ARG |  | BASIC |  |
| $BC | 1 | ARGSIGN |  | BASIC |  |
| $BD-$BE | 2 | STRNG1 |  | BASIC | SGNCPR = STRNG1, FACEXTENSION = STRNG1+1 |
| $BF-$C0 | 2 | STRNG2 |  | BASIC |  |
| $C1-$D8 | 24 | CHRGET code |  | BASIC | CHRGOT=$C7, CHRGOT2=$CE, TXTPTR=$C8-$C9 |
| $D9-$DD | 5 | RNDSEED |  | BASIC | part of the CHRGET block (RND writes the seed here) |
| $DE-$DF | 2 |  |  | free |  |
| $E0-$E2 | 3 |  | TOCKS | BIOS state | jiffy clock |
| $E3-$E4 | 2 | MEMSIZ | RAM_SIZE ($E3-$E4) | SHARED | top of memory, first address that is not RAM. The BIOS POST writes it (its RAM_SIZE), BASIC reads it. Shared on purpose |
| $E5 | 1 |  | PTR_RD_RX_BUF | BIOS state |  |
| $E6 | 1 |  | PTR_WR_RX_BUF | BIOS state |  |
| $E7-$E8 | 2 |  | PTR_TX | BIOS volatile | string pointer |
| $E9 | 1 | BASIC_STARTED | BASIC_STARTED | SHARED | non-zero once BASIC has been cold started. The BIOS reset clears it, BASIC's cold start sets it. The monitor `I` command warm starts BASIC only if it is set. Krusader's entry clears it, because it overwrites the BASIC variables. |
| $EA | 1 |  | MACHINE_CONFIG | BIOS state | one bit per peripheral the BIOS initialized (bit 0 serial, bit 1 VIA1, bit 2 VIA2). Programs may read it, see `bios_jumptable.inc` |
| $EB | 1 |  | GETLINE_FLAGS | BIOS volatile | option flags of the `serial_getline` call in progress (bit 7 no echo, bit 6 uppercase, bit 5 prompt) |
| $EC-$ED | 2 |  | BRK_VECTOR | BIOS state | where the IRQ handler jumps for a `BRK` (low byte first). The reset points it at an `RTI`. Krusader sets it to its own handler. See `BIOS_BRK_VECTOR` in `bios_jumptable.inc` |
| $EE-$FF | 18 |  |  | free | Krusader uses $F0-$FF while it runs, see above |

## What the Zxx variables do

These have no descriptive name in the MS BASIC source. Descriptions come from reading the code that uses them.

| Name | Address | Size | Purpose | Used in this build |
| ---- | ------- | ---- | ------- | ------------------ |
| Z14 | $65 | 1 | Output suppress flag. `OUTDO` checks bit 7 and skips printing when it is set. Ctrl-O typed at a line prompt toggles it (`inline.s`). It is cleared at `ERROR`, `RESTART` and `INPUT` (`lsr Z14`), and by a break/STOP (`stx Z14`). Set up at startup by `init.s`. | Yes |
| Z15 | $57 | 1 | Number of NUL characters to send after a carriage return. Set by the `NULL` statement and at startup, read by `CRDO` in `print.s`. | No. Only assembled with `CONFIG_NULL` or `CONFIG_PRINTNULLS`, neither is defined, so nothing reads or writes it. Kept so NULL can be switched on |
| Z8C | $8D | 2 | Line number of the `DATA` statement `READ` is working in. `FINDATA` in `input.s` stores it; the syntax error path for bad data puts it in `CURLIN` so the error is reported against the `DATA` line. | Yes |
| Z52 | $A3 | 1 | Scratch byte used in `string.s` in two unrelated places. In garbage collection it keeps the offset from a variable entry to its string descriptor (0 for an array element, 2 for a simple variable, taken from `DSCLEN`). In `SUBSTRING_SETUP` (`LEFT$`, `RIGHT$`, `MID$`) it holds the high byte of the return address while the parameters are popped off the stack. | Yes |

`Z17` (terminal width) and `Z18` (last comma print zone) were removed. Nothing read them with `CONFIG_NO_CR` on, and the code in `init.s` that wrote them is commented out. `WIDTH` and `WIDTH2` in the defines are not used now either.

## Totals

* BASIC uses 150 bytes ($4A-$DD in one block, plus MEMSIZ at $E3-$E4, shared with the BIOS RAM_SIZE).
* The BIOS uses 31 bytes, and WozMon 6.
* 71 bytes are free in both. Krusader is not counted: it overlaps the others (see above).
* `BASIC_ZP_START` = $4A (in `zeropage.s`). The variables in `zeropage_basic.s` follow each other from there.
* `STACK_TOP` ($FA) is a stack page offset, not a zero page address.
