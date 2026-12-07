; KRUSADER - rom.asm (platform: simple6502 SBC)
;
; Included at the end of krusader.asm. The platform code for the simple6502:
;   - the entry point, in its own segment at the start of Krusader's ROM region
;   - the BRK handler that the BIOS jumps to
;   - GETKEY, on top of the BIOS serial routines
;   - GETLINE, for the ! command
; There is no RESET code and there are no vectors: the BIOS owns them, it initialises the
; hardware, and starts Krusader (monitor command K, or $CC00 R) through BIOS_KRUSADER.

; ---------------------------------------------------------------------------
; Entry point: the first bytes of the ROM region. The BIOS jump table jumps here
; (BIOS_KRUSADER -> KRUSADER_START), so it must stay at KRUSADER_START.
; ---------------------------------------------------------------------------
.segment "KRUSHEADER"
.assert * = KRUSADER_START, lderror, "Krusader's entry point is not at KRUSADER_START (bios_jumptable.inc)"
        JMP KENTRY

.segment KRUSADER_SEGMENT
; ---------------------------------------------------------------------------
; KENTRY: forget that BASIC was started, then start Krusader.
;
; The first time after a reset (BRK_VECTOR is not ours yet) it takes over BRK and does the
; cold start, MAIN, which prints the banner and empties the source. That writes one byte of
; memory, the $00 at the start of the source (SRC_PAGE).
; Every other time it is a warm start: nothing is written but the Krusader variables in zero
; page. The source and the assembled code are where they were, so you can leave to WozMon or
; BASIC and come back, load a source with the monitor L command and use Krusader on it, or
; just disassemble. Only the current line goes back to the start.
; ---------------------------------------------------------------------------
KENTRY:
        STZ BIOS_BASIC_STARTED  ; Krusader overwrites the BASIC variables: the monitor I command must cold start BASIC
        LDX #$FF
        TXS                     ; the stack is ours
        LDA BIOS_BRK_VECTOR
        CMP #<KBRK
        BNE @COLD
        LDA BIOS_BRK_VECTOR+1
        CMP #>KBRK
        BEQ @WARM
@COLD:  LDA #<KBRK              ; take over BRK, this also marks Krusader as started
        STA BIOS_BRK_VECTOR
        LDA #>KBRK
        STA BIOS_BRK_VECTOR+1
        JMP MAIN                ; banner, empty source, then the shell
@WARM:  LDA #CODE_PAGE          ; the memory map does not change, but the zero page can be
        STA CODEH               ; overwritten (WozMon, BASIC), so set it again
        LDA #SRC_PAGE
        STA SRCSTH
        LDA #TABLE_PAGE
        STA TABLEH
        STZ SRCSTL
        JSR TOSTRT              ; the current line is the first one, the source is not touched
        JMP SHELL

; ---------------------------------------------------------------------------
; KBRK: the BIOS IRQ handler jumps here for a BRK, with A, X, Y and the stack
; exactly as they were at the BRK. It stays set after leaving Krusader, which is
; harmless: RUNFLAG is only set while a program that Krusader started is running.
; ---------------------------------------------------------------------------
KBRK:
.if MINIMONITOR
        BIT RUNFLAG             ; bit 7 set: a program started from Krusader
        BPL @OTHER
        JMP DEBUG               ; the mini-monitor
@OTHER:
.endif
        RTI                     ; not ours: return, like the BIOS default

; ---------------------------------------------------------------------------
; GETKEY: non-blocking key read. C=1 and A=the character, or C=0 if none. X and Y preserved.
; BIOS_SERIAL_POLL does the read (no echo). The conversions Krusader relies on:
;   lowercase -> uppercase
;   DEL ($7F) -> BS ($08)
; Enter arrives as CR. Line feeds are dropped by Krusader's GETCH.
; ---------------------------------------------------------------------------
GETKEY:
        JSR BIOS_SERIAL_POLL
        BCS @NONE               ; the BIOS sets the carry when there is no character
        AND #$7F                ; 7-bit ASCII
        CMP #$7F                ; DEL?
        BNE @CASE
        LDA #BS                 ; yes, make it a backspace
        BNE @KEY                ; always taken
@CASE:  CMP #'a'
        BCC @KEY
        CMP #'z'+1
        BCS @KEY
        AND #$DF                ; lowercase to uppercase
@KEY:   SEC                     ; Krusader wants C=1 for a key
        RTS
@NONE:  CLC                     ; and C=0 for none
        RTS

; ---------------------------------------------------------------------------
; PCMD1, the shell S command: save the source as an Intel HEX stream on the serial port.
; The source is at SRCSTH:SRCSTL ($2000) and ends with the $00 that TOEND finds, the same range
; the M command shows. Capture what the terminal shows into a file.
; ---------------------------------------------------------------------------
PCMD1:
        JSR TOEND               ; CURLNL,H = the end of the source
        LDX #$03                ; the range of BIOS_IHEX_SAVE is BIOS_IHEX_END (last address) and BIOS_IHEX_ADDR (first address)
@COPY:  LDA CURLNL,X            ; and Krusader has CURLNL,H (the end) and SRCSTL,H (the start) in the same order: copy the 4 bytes
        STA BIOS_IHEX_END,X
        DEX
        BPL @COPY
        JMP BIOS_IHEX_SAVE      ; returns to our caller
.assert SRCSTL = CURLNL+2, error, "Krusader's CURLNL and SRCSTL are not in the order the S command copies"
; ---------------------------------------------------------------------------
; PCMD2, the shell O command: open a source, load an Intel HEX stream from the serial port.
; The records go to the addresses they carry, a source saved with S goes back to where it was.
; The source is not checked: only load what S saved. L lists it and A assembles it.
; ---------------------------------------------------------------------------
PCMD2:
        JMP BIOS_IHEX_LOAD      ; returns to our caller
; ---------------------------------------------------------------------------
; GETLINE: used by the shell ! command (and the mini-monitor): read one WozMon line, run it
; and return. The BIOS reads the line into IN_BUF (echo, BS and DEL, ESC restarts the line,
; a-z to A-Z) and WozMon's parser runs it. An empty line does nothing, so that is how to
; cancel. Returns C=0 if the line ran, C=1 if it was not a command (the BIOS convention, Krusader ignores it).
; ---------------------------------------------------------------------------
GETLINE:
        LDA #GETLINE_UPPER
        JSR BIOS_SERIAL_GETLINE ; the line is in IN_BUF, null-terminated
        LDA #<BIOS_IN_BUF
        LDX #>BIOS_IN_BUF
        JMP BIOS_WOZ_RUNLINE    ; returns to our caller
