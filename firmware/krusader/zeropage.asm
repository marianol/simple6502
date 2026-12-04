; KRUSADER - zeropage.asm
; This file contains the ZP variables definition used in the portable 
; version of KRUSADER (krusader.asm)
; 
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
; to test code etc, so put them right up high
; these 6 locations must be contiguous
GSYMTL        = $E9             ; address of the global symbol table
GSYMTH        = $EA
NGSYM         = $EB             ; number of global symbols
LSYMTL        = $EC             ; address of the local symbol table
LSYMTH        = $ED
NLSYM         = $EE             ; number of local symbols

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

