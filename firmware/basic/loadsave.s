.segment "CODE"
; LOAD and SAVE statements. For now they use the BIOS Intel HEX routines over the serial
; port (BIOS_IHEX_SAVE and BIOS_IHEX_LOAD in bios_jumptable.inc), the same as the monitor
; S and L commands. BIOS_LOAD and BIOS_SAVE (still stubs) are kept for the SD card routines.
; Neither statement takes a file name, there is none on a serial port.
; @todo when the SD card routines are written, parse the file name here (the text after the
; keyword, with FRMEVL) and pass it to BIOS_LOAD and BIOS_SAVE.
; ----------------------------------------------------------------------------
; "SAVE" STATEMENT
; Sends the program text, TXTTAB to VARTAB-1, as an Intel HEX stream. Capture what the
; terminal shows into a file. The records carry the addresses of the program.
; ----------------------------------------------------------------------------
SAVE:
        lda     TXTTAB
        sta     BIOS_IHEX_ADDR          ; first address
        lda     TXTTAB+1
        sta     BIOS_IHEX_ADDR+1
        sec
        lda     VARTAB                  ; last address, inclusive: VARTAB-1
        sbc     #$01
        sta     BIOS_IHEX_END
        lda     VARTAB+1
        sbc     #$00
        sta     BIOS_IHEX_END+1
        jmp     BIOS_IHEX_SAVE          ; its RTS returns to the statement dispatcher
; ----------------------------------------------------------------------------
; "LOAD" STATEMENT
; Loads an Intel HEX stream from the terminal (paste a file made by SAVE). The records go
; to the addresses they carry, so a program saved at TXTTAB goes back to TXTTAB. Then the
; links of the lines are fixed, which finds the end of the program, and the variables are
; cleared. It ends at the READY prompt, like NEW. If the stream has a bad checksum (CKSUM ERR) the
; program is cleared, as the records before the error are already in memory. Load only what SAVE made:
; the fixing of the links does not check what it is given.
; ----------------------------------------------------------------------------
LOAD:
        jsr     BIOS_IHEX_LOAD          ; carry set = checksum error
        bcc     @LOADED
        jsr     SCRTCH                  ; the program is damaged by the records that did load: NEW
        jmp     RESTART
@LOADED:
        jsr     LE33D                   ; fix the line links, INDEX = the terminating $0000 link
        clc
        lda     INDEX
        adc     #$02
        sta     VARTAB                  ; the program ends after it
        lda     INDEX+1
        adc     #$00
        sta     VARTAB+1
        jsr     SETPTRS                 ; TXTPTR to the start of the program, clear the variables
        jmp     RESTART                 ; READY.
