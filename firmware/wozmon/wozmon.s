;  The WOZ Monitor for the Apple 1
;  Written by Steve Wozniak in 1976
;  Adapted to the simple6502 SBC with MC68B50 ACIA by Mariano Luna
;
; This is a module of the ROM, like BASIC and Krusader: it assembles on its own (make_simple6502.sh) and is
; linked with the BIOS (../make_rom.sh). It uses the BIOS only through the jump table (bios_jumptable.inc),
; and the BIOS calls it through the three entry points at the start of its ROM region ($FF00). See README.md.
;
; Changelog:
; - 5 bytes less
; - updated to use BIOS routines for Serial int and some I/O
; - moved Variables to defines_[platform].s
; - updates to use standard ASCII (not Apple 1 bit 7 set)
; - input now case insensitive
; - the line is read by the BIOS (BIOS_SERIAL_GETLINE), and the parser can run a line from anywhere (BIOS_WOZ_RUNLINE)
; - the commands R, L, S, B and K are in this file (they were in the BIOS). B starts BASIC (it was X)
; - the output goes through the BIOS routines (the serial out, the hex digits), not the ACIA
; - 16 bytes per line in the examine
;
; TEST PROGRAM
; 0400: A9 20 20 77 80 18 69 01 C9 7F 30 F6 4C 00 04
;
;                            * = $0400
; 0400   A9 20      L0400     LDA #$20
; 0402   20 77 80   L0402     JSR $8077
; 0405   18                   CLC
; 0406   69 01                ADC #$01
; 0408   C9 7F                CMP #$7F
; 040A   30 F6                BMI L0402
; 040C   4C 00 04             JMP L0400
;                             .END
.debuginfo +
.setcpu "65C02"
; The BIOS jump table and public addresses, and the system zero page map. The monitor variables
; (XAML..MODE and WOZ_LINE) are declared in zeropage.s, the BIOS Intel HEX routines use the same bytes.
.include "bios_jumptable.inc"
.include "zeropage.s"
CR              = $0D
LF              = $0A
; What the monitor takes from the BIOS
ECHO            = BIOS_SERIAL_OUT      ; Print the character in A. Keeps A, X and Y
PRBYTE          = BIOS_SERIAL_HEX      ; Print A as two hex digits. Keeps X and Y
PROMPT          = $5C                  ; "\"
; ----------------------------------------------------------------------------
; Entry points. The BIOS jump table jumps to these, so they must stay at the
; addresses in bios_jumptable.inc. The linker checks it.
; ----------------------------------------------------------------------------
.segment "WOZHEADER"
.assert * = WOZMON_COLD_START, lderror, "WozMon cold start entry is not at WOZMON_COLD_START (bios_jumptable.inc)"
                JMP     WOZMON_COLD    ; $FF00 the BIOS reset: banner, then the monitor
.assert * = WOZMON_START, lderror, "WozMon entry is not at WOZMON_START (bios_jumptable.inc)"
                JMP     WOZMON         ; $FF03 BIOS_MONITOR
.assert * = WOZMON_RUNLINE_START, lderror, "WOZ_RUNLINE entry is not at WOZMON_RUNLINE_START (bios_jumptable.inc)"
                JMP     WOZ_RUNLINE    ; $FF06 BIOS_WOZ_RUNLINE
.segment "WOZMON"
WOZMON_COLD:
                LDA     #<WOZMON_BANNER ; Say that the monitor is starting
                STA     BIOS_PTR_TX
                LDA     #>WOZMON_BANNER
                STA     BIOS_PTR_TX+1
                JSR     BIOS_SERIAL_STR
WOZMON:                                ; Read and run lines until a command leaves WozMon
WOZLINE:
                LDA     #GETLINE_UPPER|GETLINE_PROMPT ; * The BIOS prints the prompt and reads the line:
                LDX     #PROMPT        ; * "\" prompt, echo, BS/DEL, ESC and a-z to A-Z
                JSR     BIOS_SERIAL_GETLINE ; * into IN_BUF, null-terminated, Y = length
                LDA     #<BIOS_IN_BUF  ; * Run the line in IN_BUF
                LDX     #>BIOS_IN_BUF
                JSR     WOZ_RUNLINE
                BCC     WOZLINE        ; * Line done: next prompt
                LDA     #$3F           ; * Bad input: ignore the line, show a "?"
                JSR     ECHO
                BRA     WOZLINE        ; * and the next prompt
; WOZ_RUNLINE: run the WozMon command line at the address in A (low) and X (high).
; Also public as BIOS_WOZ_RUNLINE.
; The line must be null-terminated, in UPPER CASE, and shorter than 255 characters.
; Returns C=0 when the line was run (an R or S command that ended also counts, and an L that
; loaded). C=1 when the line has something that is not a command or a hex number, the rest of
; the line is ignored, or when an L command ended with a checksum error. A, X, Y are not preserved.
; It uses the WozMon zero page variables (XAML..MODE and WOZ_LINE). The B and K commands do not return.
WOZ_RUNLINE:
                STA     WOZ_LINE       ; Keep the address of the line
                STX     WOZ_LINE+1
                LDY     #$FF           ; Reset text index.
                LDA     #$00           ; For XAM mode.
                TAX                    ; 0->X.
SETBLOCK:
                ASL
SETSTOR:
                ASL                    ; Leaves $7B if setting STOR mode.
                STA     MODE           ; $00 = XAM, $74 = STOR, $B8 = BLOCK XAM.
BLSKIP:
                INY                    ; Advance text index.
NEXTITEM:
                LDA     (WOZ_LINE),Y   ; Get character.
                BNE     NOTEOL         ; Not the null that ends the line.
                CLC                    ; * Done this line: carry clear.
                RTS
NOTEOL:
                CMP     #$2E           ; "."?
                BCC     BLSKIP         ; Skip delimiter.
                BEQ     SETBLOCK       ; Set BLOCK XAM mode.
                CMP     #$3A           ; ":"?
                BEQ     SETSTOR        ; Yes, set STOR mode.
                JSR     COMMANDS       ;* Handle the R/L/S/X/K letter commands.
                                       ;* Returns (A,X preserved) if not a command.
                STX     L              ; $00 -> L. * Woz is relying on X being zero
                STX     H              ;    and H.
                STY     YSAV           ; Save Y for comparison
NEXTHEX:
                LDA     (WOZ_LINE),Y   ; Get character for hex test.
                EOR     #$30           ; Map digits to $0-9.
                CMP     #$0A           ; Digit?
                BCC     DIG            ; Yes.
                ADC     #$88           ; Map letter "A"-"F" to $FA-FF.
                CMP     #$FA           ; Hex letter?
                BCC     NOTHEX         ; No, character not hex.
DIG:
                ASL
                ASL                    ; Hex digit to MSD of A.
                ASL
                ASL
                LDX     #$04           ; Shift count.
HEXSHIFT:
                ASL                    ; Hex digit left, MSB to carry.
                ROL     L              ; Rotate into LSD.
                ROL     H              ; Rotate into MSD's.
                DEX                    ; Done 4 shifts?
                BNE     HEXSHIFT       ; No, loop.
                INY                    ; Advance text index.
                BNE     NEXTHEX        ; Always taken. Check next character for hex.
NOTHEX:
                CPY     YSAV           ; Check if L, H empty (no hex digits).
                BNE     HEXOK          ; No, there is a number.
                SEC                    ; * Yes, ignore the line: carry set (the caller shows a "?").
                RTS
HEXOK:
                BIT     MODE           ; Test MODE byte.
                BVC     NOTSTOR        ; B6=0 is STOR, 1 is XAM and BLOCK XAM.
                LDA     L              ; LSD's of hex data.
                STA     (STL,X)        ; Store current 'store index'.
                INC     STL            ; Increment store index.
                BNE     NEXTITEM       ; Get next item (no carry).
                INC     STH            ; Add carry to 'store index' high order.
TONEXTITEM:     JMP     NEXTITEM       ; Get next command item.
NOTSTOR:
                BMI     XAMNEXT        ; B7 = 0 for XAM, 1 for BLOCK XAM.
                LDX     #$02           ; Byte count.
SETADR:         LDA     L-1,X          ; Copy hex data to
                STA     STL-1,X        ;  'store index'.
                STA     XAML-1,X       ; And to 'XAM index'.
                DEX                    ; Next of 2 bytes.
                BNE     SETADR         ; Loop unless X = 0.
NXTPRNT:
                BNE     PRDATA         ; NE means no address to print.
                JSR     BIOS_OUT_CRLF  ; Send CR+LF
                LDA     XAMH           ; 'Examine index' high-order byte.
                JSR     PRBYTE         ; Output it in hex format.
                LDA     XAML           ; Low-order 'examine index' byte.
                JSR     PRBYTE         ; Output it in hex format.
                LDA     #$3A           ; ":".
                JSR     ECHO           ; Output it.
PRDATA:
                LDA     #$20           ; Blank.
                JSR     ECHO           ; Output it.
                LDA     (XAML,X)       ; Get data byte at 'examine index'.
                JSR     PRBYTE         ; Output it in hex format.
XAMNEXT:        STX     MODE           ; 0 -> MODE (XAM mode).
                LDA     XAML
                CMP     L              ; Compare 'examine index' to hex data.
                LDA     XAMH
                SBC     H
                BCS     TONEXTITEM     ; Not less, so no more data to output.
                INC     XAML
                BNE     MOD8CHK        ; Increment 'examine index'.
                INC     XAMH
MOD8CHK:
                LDA     XAML           ; Check low-order 'examine index' byte
                AND     #$0F           ; * Changed to display 16 bytes per line AND #$07 ; For MOD 8 = 0  #%0000.0111
                BPL     NXTPRNT        ; Always taken.
; ----------------------------------------------------------------------------
; The commands and the banner do not fit in the MONITOR region at $FF00 (it is 250 bytes), they are in
; their own segment, in the BIOS region of the ROM.
; ----------------------------------------------------------------------------
.segment "WOZCMD"
; ----------------------------------------------------------------------------
; COMMANDS: the single letter commands. Called with the current character of the line in A.
; R (run), L (load Intel HEX), S (save Intel HEX), B (BASIC) and K (Krusader).
; If the character is none of these it returns with A and X unchanged, and WozMon continues with its
; hex parse. R, L and S end the line: WOZ_EXIT returns to the caller of WOZ_RUNLINE with the carry of
; the command (clear, or set for an L with a checksum error). B and K do not return.
; The BIOS routines are called through the jump table, this file knows nothing else of the BIOS.
; ----------------------------------------------------------------------------
COMMANDS:
                CMP     #'R'           ; run the program at the last examined address?
                BEQ     CMDRUN
                CMP     #'L'           ; load Intel HEX?
                BEQ     CMDLOAD
                CMP     #'S'           ; save Intel HEX?
                BEQ     CMDSAVE
                CMP     #'B'           ; BASIC?
                BEQ     CMDB
                CMP     #'K'           ; start Krusader?
                BEQ     CMDKRUSADER
                RTS                    ; not a command, back to the hex parse (A,X intact)
CMDRUN:
                JSR     RUNSUB         ; JSR so an RTS from the user program returns here
                CLC                    ; the command ran: carry clear
                BCC     WOZ_EXIT       ; always
RUNSUB:         JMP     (XAML)         ; run at the last XAM address
CMDLOAD:
                JSR     BIOS_IHEX_LOAD ; carry: clear = loaded, set = checksum error. It is the result of the command
                BRA     WOZ_EXIT
CMDSAVE:
                LDA     STL            ; the range was set with the block syntax, START.END S
                STA     BIOS_PTR_TX    ; BIOS_IHEX_SAVE: PTR_TX = first address
                LDA     STH
                STA     BIOS_PTR_TX+1
                LDA     L              ; and A (low), X (high) = last address
                LDX     H
                JSR     BIOS_IHEX_SAVE
                CLC                    ; the command ran: carry clear
WOZ_EXIT:       PLA                    ; Ends an R, L or S command. COMMANDS was called from WOZ_RUNLINE, so drop its
                PLA                    ; return address and return to the caller of WOZ_RUNLINE. The carry is the result
                RTS                    ; of the command
CMDB:                                  ; B is also a hex digit, so it is the command only on its own at the
                CPY     #$00           ; start of the line: B, or B and a space. B000 and 300:A9 B 60 are numbers.
                BNE     NOTB           ; not the first character of the line
                INY                    ; look at the next character
                LDA     (WOZ_LINE),Y
                DEY                    ; (Y back, the Z flag of the DEY is not the one we want)
                CMP     #$00           ; the end of the line?
                BEQ     CMDBASIC
                CMP     #' '           ; or a space?
                BEQ     CMDBASIC
NOTB:           LDA     #'B'           ; a number: not a command, A and X as they came
                RTS
CMDBASIC:
                ; BASIC resets the stack itself, so the return address of the JSR to COMMANDS can stay.
                LDA     BIOS_BASIC_STARTED ; has BASIC been started since reset?
                BEQ     CMDBASICCOLD   ; no, its variables are not set up, a warm start would crash
                JMP     BIOS_BASIC_WARM ; yes, back to the READY prompt, program and variables kept
CMDBASICCOLD:
                JMP     BIOS_BASIC_COLD ; first time, start BASIC
CMDKRUSADER:
                JMP     BIOS_KRUSADER  ; Krusader resets the stack itself, like BASIC
WOZMON_BANNER:
                .byte   CR,LF,"> WozMon <",CR,LF,$00
