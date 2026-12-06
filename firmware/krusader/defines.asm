; KRUSADER - defines.asm 
; This file contains constants and definitions used in the portable 
; version of KRUSADER (krusader.asm)
; 
;
; KRUSADER - An Editor/Assembler/Disassembler for the Replica 1
; 65C02 version 1.3 - 24 December, 2007
; (c) Ken Wessen (ken.wessen@gmail.com)
; Modified by Mariano Luna - https://github.com/marianol



TABTOSPACE    = 1
UNK_ERR_CHECK = 0

MINIMONITOR   = 1               ; Include the debugger. Needs MONTOR and GETLINE from the platform
BRKAS2        = 1               ; if 1, BRK will assemble to two $00 bytes
                                ; if set, then minimonitor will work unchanged
                                ; for both hardware and software interrupts

; ---------------------------------------------------------------------------
; WozMon entry points. With WozMon in ROM they are inferred from its standard
; location at the top of memory, so Krusader does not carry its own copies.
; OUTCH (ECHO) comes from the platform.
; ---------------------------------------------------------------------------
; A WozMon that is somewhere else can be used by setting W_PRBYTE and W_PRHEX
; in platform.inc.
.if WOZMON_IN_ROM
.ifndef W_PRBYTE
W_PRBYTE      = $FFDC           ; WozMon PRBYTE: print A as two hex digits
.endif
.ifndef W_PRHEX
W_PRHEX       = $FFE5           ; WozMon PRHEX: print the low nibble of A as a hex digit
.endif
OUTHEX        = W_PRBYTE
PRHEX         = W_PRHEX
.endif
; Constants

BS            = $08             ; backspace
SP            = $20             ; space
CR            = $0D             ; carriage return
LF            = $0A             ; line feed
ESC           = $1B             ; escape

LNMSZ         = $03
LBLSZ         = $06             ; labels are up to 6 characters
MNESZ         = $03             ; mnemonics are always 3 characters
ARGSZ         = $0E             ; arguments are up to 14 characters
COMSZ         = $0A             ; comments fill the rest - up to 10 characters

ENDLBL        = LNMSZ+LBLSZ+1
ENDMNE        = ENDLBL+MNESZ+1
ENDARG        = ENDMNE+ARGSZ+1
ENDLN         = ENDARG+COMSZ+1

SYMSZ         = $06             ; size of labels

LINESZ        = $27             ; size of a line
USESZ         = LINESZ-LNMSZ-1  ; usable size of a line
CNTSZ         = COMM-LABEL-1    ; size of content in a line

MAXSYM        = $20             ; at most 32 local symbols (256B) and
MAXFRF        = $55             ; 85 forward references (896B)
                                ; globals are limited by 1 byte index => max of 256 (2K)
                                ; global symbol table grows downwards

; Symbols used in source code

IMV           = '#'             ; Indicates immediate mode value
HEX           = '$'             ; Indicates a hex value
OPEN          = '('             ; Open bracket for indirect addressing
CLOSE         = ')'             ; Close bracket for indirect addressing
PC            = '*'             ; Indicates PC relative addressing
LOBYTE        = '<'             ; Indicates lo-byte of following word
HIBYTE        = '>'             ; Indicates hi-byte of following word
PLUS          = '+'             ; Plus in simple expressions
MINUS         = '-'             ; Minus in simple expressions
DOT           = '.'             ; Indicates a local label
QUOTE         = '''             ; delimits a string
COMMA         = ','
CMNT          = ';'             ; indicates a full line comment

PROMPT        = '?'

EOL           = $00             ; end of line marker
EOFLD         = $01             ; end of field in tokenised source line
BLANK         = $02             ; used to mark a blank line

PRGEND        = $FE             ; used to flag end of program parsing
FAIL          = $FF             ; used to flag failure in various searches
