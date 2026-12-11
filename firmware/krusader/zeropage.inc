; KRUSADER - zeropage.inc (platform: simple6502)
; The zero page map of Krusader on the simple6502 SBC. It is src/zeropage.asm with one change:
; the global symbol table pointers (6 bytes) are at $5C-$61 instead of $E9-$EE, because
; $E9 and $EA are BASIC_STARTED and MACHINE_CONFIG, $EB is GETLINE_FLAGS and $EC-$ED are the BRK vector.
;
; Krusader's variables overlap the BIOS monitor ($24-$29 WozMon, $30-$37 Intel HEX) and BASIC ($4A-$DD). None of them run at the same time as Krusader, and
; their variables are initialised by each of them when they start. The ! command runs WozMon's parser
; in the middle of a Krusader session: it overwrites $29 and $30, which Krusader only uses while it
; assembles or searches a table, so it does no harm between commands. The BIOS system variables
; ($E0-$ED: TOCKS, RAM_SIZE, the RX pointers, PTR_TX, BASIC_STARTED, MACHINE_CONFIG,
; GETLINE_FLAGS and the BRK vector) are never touched. Nor are SD_TYPE and SD_BUF ($39-$3B). SD_LBA ($3C-$3F) is overlapped by CURMNE..LVALH, temporaries
; of the assembler that nothing keeps between commands. BASIC's variables are overwritten, so the
; entry point (KENTRY in rom.asm) clears BASIC_STARTED and the monitor I command cold starts BASIC.
;
; KRUSADER - An Editor/Assembler/Disassembler for the Replica 1
; 65C02 version 1.3 - 24 December, 2007
; (c) Ken Wessen (ken.wessen@gmail.com)
; Modified by Mariano Luna - https://github.com/marianol


; Zero page storage

IOBUF         = $00             ; I/O buffer for source code input and analysis
LABEL         = $04             ; label starts here
MNE           = $0B             ; mnemonic starts here
ARGS          = $0F             ; arguments start here
COMM          = $1D             ; comments start here
FREFTL        = $29             ; address of forward reference table
FREFTH        = $2A
NFREF         = $2B             ; number of forward symbols
RECNM         = $2C             ; number of table entries
RECSZ         = $2D             ; size of table entries
RECSIG        = $2E             ; significant characters in table entries
XSAV          = $2F
YSAV          = $30
CURMNE        = $3C             ; Holds the current mne index
CURADM        = $3D             ; Holds the current addressing mode
LVALL         = $3E             ; Storage for a label value
LVALH         = $3F
TBLL          = $40             ; address of search table
TBLH          = $41
STRL          = $42             ; address of search string
STRH          = $43
SCRTCH        = $44             ; scratch location
NPTCH         = $45             ; counts frefs when patching
PTCHTL        = $46             ; address of forward reference being patched
PTCHTH        = $47
FLGSAV        = $48

MISCL         = $50             ; Miscellaneous address pointer
MISCH         = $51
MISC2L        = $52             ; And another
MISC2H        = $53
TEMP1         = $54             ; general purpose storage
TEMP2         = $55
TEMP3         = $56
TEMP4         = $57
LMNE          = TEMP3           ; alias for compression and expansion routines
RMNE          = TEMP4
FRFLAG        = $58             ; if nonzero, disallow forward references
ERFLAG        = $59             ; if nonzero, do not report error line
HADFRF        = $5A             ; if nonzero, handled a forward reference
PRFLAG        = $5B

; want these to persist if possible when going into the monitor
; to test code etc. (here they are right after the other low variables)
; these 6 locations must be contiguous
GSYMTL        = $5C             ; address of the global symbol table
GSYMTH        = $5D
NGSYM         = $5E             ; number of global symbols
LSYMTL        = $5F             ; address of the local symbol table
LSYMTH        = $60
NLSYM         = $61             ; number of local symbols

.if MINIMONITOR
    ; these 7 locations must be contiguous
    REGS          = $F0
    SAVP          = REGS
    SAVS          = $F1
    SAVY          = $F2
    SAVX          = $F3
    SAVA          = $F4
.endif

CURPCL        = $F5             ; Current PC
CURPCH        = $F6
RUNFLAG       = $F7             ; nonzero while a program started from Krusader (R or mini-monitor R) runs.
                                ; Cleared on entry to the shell. A platform IRQ/BRK handler can test it
                                ; to decide whether a BRK belongs to the mini-monitor (DEBUG).
CODEH         = $F8             ; hi byte of code storage area (low is $00)
TABLEH        = $F9             ; hi byte of symbol table area

; these 4 locations must be contiguous
LINEL         = $FA             ; Current source line number (starts at 0)
LINEH         = $FB
CURLNL        = $FC             ; Current source line address
CURLNH        = $FD

SRCSTL        = $FE             ; source code start address
SRCSTH        = $FF

; for disassembler
FORMAT        = FREFTL          ; re-use spare locations
LENGTH        = FREFTH
COUNT         = NFREF
PCL           = CURPCL
PCH           = CURPCH
; The BIOS system variables must be left alone: every Krusader variable is below $E0 or at
; $F0 and up, clear of $E0-$EF (the BIOS zero page block and the BRK vector).
.assert NLSYM < $E0, error, "zero page: the global symbol table pointers run into the BIOS system variables"
.assert CURPCL >= $F0, error, "zero page: the high variables run into the BIOS system variables"
; SD_TYPE and SD_BUF ($39-$3B) are kept between calls, so no Krusader variable may use them.
.assert YSAV < $39, error, "zero page: a Krusader variable runs into SD_TYPE or SD_BUF"
.assert CURMNE >= $3C, error, "zero page: a Krusader variable runs into SD_TYPE or SD_BUF"
