;  The WOZ Monitor for the Apple 1
;  Written by Steve Wozniak in 1976
;  Adapted to the simple6502 SBC with MC68B50 ACIA by Mariano Luna
;
; Changelog:
; - 5 bytes less
; - updated to use BIOS routines for Serial int and some I/O
; - moved Variables to defines_[platform].s
; - updates to use standard ASCII (not Apple 1 bit 7 set) 
; - input now case insensitive
; - 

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
; Page 0 Variables (XAML..MODE) are declared in zeropage.s so that
; the BIOS Intel HEX routines can share them as zero page.


; The input buffer (IN_BUF) is declared in defines_simple6502.s, WOZ_LINE in zeropage.s

.segment "WOZMON"  
WOZMON:
                ; Run out of mem so assuming serial is initialized by BIOS
                ; with only one of this JSRs 'WOZMON' overflows the
                ; 'MONITOR' segment memory area by 1 byte
                ; if you are running this independently of the bios you
                ; will need to uncomment the next line or 2 lines if you fancy a CR + LF
                ; JSR     serial_init    ; Initialize ACIA
                ; JSR     out_crlf       ; send CR+LF
WARMWOZ:                               ; Read and run lines until a command leaves WozMon
WOZLINE:
                LDA     #GETLINE_UPPER|GETLINE_PROMPT ; * The BIOS prints the prompt and reads the line:
                LDX     #$5C           ; * "\" prompt, echo, BS/DEL, ESC and a-z to A-Z
                JSR     serial_getline ; * into IN_BUF, null-terminated, Y = length
                LDA     #<IN_BUF       ; * Run the line in IN_BUF
                LDX     #>IN_BUF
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
; the line is ignored, or when an L command ended with a checksum error. A, X, Y are not preserved. It uses the WozMon zero page
; variables (XAML..MODE and WOZ_LINE). The X and K commands do not return.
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
                JSR     cmd_dispatch   ;* Handle R/L/S letter commands in BIOS.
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
; R (run), L (Intel HEX load) and S (Intel HEX save) commands are now
; handled by cmd_dispatch in the BIOS segment. This frees WozMon space and
; lets those routines be reused from other code. See BIOS.s.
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
                JSR     out_crlf       ; Send CR+LF 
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
PRBYTE:
                PHA                    ; Save A for LSD.
                LSR
                LSR
                LSR                    ; MSD to LSD position.
                LSR
                JSR     PRHEX          ; Output hex digit.
                PLA                    ; Restore A.
PRHEX:
                AND     #$0F           ; Mask LSD for hex print.
                ORA     #$30           ; Add "0".
                CMP     #$3A           ; Digit?
                BCC     ECHO           ; Yes, output it.
                ADC     #$06           ; Add offset for letter.
ECHO:
                PHA                    ; Save A.
                STA     ACIA_DATA      ; Output character.
                LDA     #$FF           ; Initialize delay loop.
TXDELAY:        DEC                    ; Decrement A.
                BNE     TXDELAY        ; Until A gets to 0.
                PLA                    ; Restore A.
                RTS                    ; Return.


