# SPI Communications

Most of this data comes my reasearch. Ther main sources I used came from:

- <http://elm-chan.org/docs/mmc/mmc_e.html>
- <https://chlazza.nfshost.com/sdcardinfo.html>

## SD Commands

The quick reference:


### Initialization & Card Info Commands

|Label|Hex Bytes|SD Spec Name|What It Does & Expected Response|
|---|---|---|---|
|**CMD0**|`$40 $00 $00 $00 $00 $95`|`GO_IDLE_STATE`|Resets the SD card and puts it into **SPI mode** (when CS is held low). Requires a valid CRC (`$95`). Returns `$01` (In Idle State).|
|**CMD8**|`$48 $00 $00 $01 $AA $87`|`SEND_IF_COND`|Checks voltage compatibility (`$01` = 2.7–3.6V) and sends a test pattern (`$AA`). Requires a valid CRC (`$87`). Distinguishes SDv2/SDHC cards from older SDv1 cards. Returns R7 (5 bytes ending in `$01 $AA`).|
|**CMD55** / **ACMD**|`$77 $00 $00 $00 $00 $FF`|`APP_CMD`|Tells the card that the **very next command** is an application-specific command (`ACMD`) rather than a standard command. (`CMD55` and `ACMD` in your list are the exact same command). Returns `$01`.|
|**ACMD41**|`$69 $40 $00 $00 $00 $FF`|`SD_SEND_OP_COND`|Starts the card's internal initialization. The `$40` bit (`HCS = 1`) tells the card your host supports **SDHC/SDXC** high-capacity cards. Poll repeatedly until it returns `$00` (Ready).|
|**CMD1**|`$41 $00 $00 $00 $00 $FF`|`SEND_OP_COND`|Older fallback initialization command used if `ACMD41` fails (primarily for legacy **MMC** cards or very old SDv1 cards). Returns `$00` when ready.|
|**CMD58**|`$7A $00 $00 $00 $00 $FF`|`READ_OCR`|Reads the 32-bit **Operating Conditions Register (OCR)**. Used after `ACMD41` finishes to check bit 30 (`CCS`): `1` means SDHC/SDXC (block-addressed), `0` means SDSC (byte-addressed).|
|**CMD10**|`$4A $00 $00 $00 $00 $FF`|`SEND_CID`|Reads the 16-byte **Card Identification (CID)** register (manufacturer ID, OEM name, product name, serial number). Sent like a data block starting with token `$FE`.|

---

### Data Transfer & Status Commands

|Label|Hex Bytes|SD Spec Name|What It Does & Expected Response|
|---|---|---|---|
|**CMDBSZ** (`CMD16`)|`$50 $00 $00 $02 $00 $FF`|`SET_BLOCKLEN`|Sets the read/write block size to **`$00000200` (512 bytes)**. Required for older SDSC cards; SDHC/SDXC cards are permanently locked to 512-byte blocks.|
|**CMD17**|`$51 $00 $00 $00 $01 $FF`|`READ_SINGLE_BLOCK`|Reads one 512-byte sector from address **`$00000001`** (Sector 1 on SDHC, or byte offset 1 on SDSC—note that SDSC requires 512-byte alignment like `$00000200`). Wait for `$FE`, then clock out 512 data bytes + 2 CRC bytes.|
|**CMD24**|`$58 $00 $00 $00 $01 $FF`|`WRITE_BLOCK`|Writes one 512-byte sector to address **`$00000001`**. After getting `$00`, send `$FE` + 512 bytes + 2 dummy CRC bytes, then wait for the data response token (`$E5` = accepted) and busy line to go high.|
|**CMD13**|`$4D $00 $00 $00 $00 $FF`|`SEND_STATUS`|Requests the 16-bit internal card status (2-byte `R2` response). Typically called right after `CMD24` to verify the write succeeded with no internal errors (`$00 $00`).|


A Quick Gotcha 17 and 24

Notice that CMD17 and CMD24 in your list have $00 $00 $00 $01 hardcoded as the address argument:
• On SDHC / SDXC cards (2 GB+), that address means Sector 1 (bytes 512–1023).
• On older SDSC cards (≤ 2 GB), the card expects a byte address instead of a sector number, so passing 1 instead of 512 ($00 $00 $02 $00) will trigger an Address Error ($20 in the R1 response).


### More in depth info on SD commands

All data sent through the SPI bus are built around the byte - some items may have padding, but the host and card will alwasy send/recieve some multiple of 8 bits.
All command tokens are six bytes long. The card will always respond to every command token with a response token of some kind.

| Command Index | Argument | Response | Data | Abbreviation | Description
| -------- | ---------- | --- | --- | --- | ------------ | ------------------- |
| CMD0     | None(0)     | R1 | No | GO_IDLE_STATE             | Software reset.
| CMD1     | None(0)     | R1 | No | SEND_OP_COND             | Initiate initialization process.
| ACMD41 <sub>*1</sub>  | <sub>*2</sub> | R1 | No | APP_SEND_OP_COND         | For only SDC. Initiate initialization process.
| CMD8     | <sub>*3</sub> | R7 | No | SEND_IF_COND             | For only SDC V2. Check voltage range.
| CMD9     | None(0)     | R1 | Yes | SEND_CSD                 | Read CSD register.
| CMD10     | None(0)     | R1 | Yes | SEND_CID                 | Read CID register.
| CMD12     | None(0)     | R1b | No | STOP_TRANSMISSION         | Stop to read data.
| CMD16     | Block         | R1 | No | SET_BLOCKLEN             | Change R/W block size. 
|             | length[31:0] |       |       |                           |
| CMD17     | Address[31:0] | R1 | Yes | READ_SINGLE_BLOCK         | Read a block.
| CMD18     | Address[31:0] | R1 | Yes | READ_MULTIPLE_BLOCK       | Read multiple blocks.
| CMD23     | Number of     | R1 | No | SET_BLOCK_COUNT         | For only MMC. Define number of blocks to transfer
|             | blocks[15:0] |       |       |                           | with next multi-block read/write command.
| ACMD23(*1)  | Number of     | R1 | No | SET_WR_BLOCK_ERASE_COUNT | For only SDC. Define number of blocks to pre-erase
|             | blocks[22:0]  |       |       |                           | with next multi-block write command.
| CMD24     | Address[31:0] | R1 | Yes | WRITE_BLOCK             | Write a block.
| CMD25     | Address[31:0] | R1 | Yes | WRITE_MULTIPLE_BLOCK     | Write multiple blocks.
| CMD55(*1) | None(0)     | R1 | No | APP_CMD                 | Leading command of ACMD\<n> command.
| CMD58     | None(0)     | R3 | No | READ_OCR                 | Read OCR.

*1: ACMD\<n> means a command sequense of CMD55-CM\<n>.
*2: Rsv(0) [31], HCS[30], Rsv(0) [29:0]
*3: Rsv(0) [31:12], Supply Voltage(1) [11:8], Check Pattern(0xAA) [7:0]

## SPI Response

MMC and SDC
There are some command response formats, R1, R2, R3 and R7, depends on the command index. A byte of response, R1, is returned for most commands. The bit field of the R1 response is shown below, the value 0x00 means successful. When any error occured, corresponding status bit in the response will be set. The R3/R7 response (R1 + trailing 32-bit data) is for only CMD58 and CMD8.

Some commands take a time longer than NCR and it responds R1b. It is an R1 response followed by busy flag (DO is driven to low as long as internal process is in progress). The host controller should wait for end of the process until DO goes high (a 0xFF is received).

### R1

| bit 7 | bit 6 | bit 5 | bit 4 | bit 3 | bit 2 | bit 1 | bit 0 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Always Zero | Parameter Error | Address Error | Erase sequence Error | Command CRC Error | Illegal command | Erase reset | In IDLE state |

### R2

Two bytes in width. The first byte sent is identical to R1. The second byte sent is as follows:

Bit 0: Card is locked > Set when the card is locked by the user. Reset when it is unlocked.
Bit 1: Write protect erase skip | lock/unlock command failed > This status bit has two functions overloaded. It is set when the host attempts to erase a write-protected sector or makes a sequence or password errors during card lock/unlock operation.
Bit 2: Error > A general or an unknown error occurred during the operation.
Bit 3: CC error > Internal card controller error.
Bit 4: Card ECC failed > Card internal ECC was applied but failed to correct the data.
Bit 5: Write protect violation > The command tried to write a write-protected block.
Bit 6: Erase param > An invalid selection for erase, sectors or groups.
Bit 7: out of range | csd overwrite.

### R3

Five bytes in width. The first byte sent is identical to R1. The following four bytes are the contents of the OCR register.

### R7

R7 is 5 bytes long, and the first byte is identical to R1. Following that we have a command version field, a voltage accepted field, and an "echo-back" of the check pattern we sent in the command. Note that if you are using a first generation card, it will only return R1 with the illegal bit command set.

Bits 39..32: R1 response
Bits 31..28: Command version
Bits 27..12: Reserved bits
Bits 11..8:  Voltage accepted
Bits 7..0:   Check pattern

The Voltage accepted pattern is as follows:
0b00000001  Voltage 2.7v to 3.3v
0b00000010  Low Voltage
0b00000100  Reserved
0b00001000  Reserved

Check pattern is an echo of the check pattern

## SD Initialization in SPI mode

<http://elm-chan.org/docs/mmc/mmc_e.html#spiinit>

1. Put thr card in native mode ready for commands, this should be done after
power On or card insertion:

- De-select CS (i.e. make it HIGH)
- Send 10 bytes of 0xFF (i.e. keep MOSI high, toggle CLK 80 times).
  
1. Set SPI mode sending a CMD0 with CS low to reset the card. Since the CMD0 must be sent as a native command, the CRC field must have a valid value.

- Assert CS (set it LOW)
- Send CMD0, then keep reading (by toggling CLK) until a 0x01 response is received

Send a CMD55 (indicates the next byte will be application specific)
Send a CMD41. If the response is not 0 then loop from CMD55 again
Once a zero comes back, the card is ready, send a CMD16 and set block size to 512 bytes

## Block Length

Read and write operations are performed on SD cards in blocks of set lengths. Block length can be set in Standard Capacity SD cards using CMD16 (SET_BLOCKLEN). For SDHC and SDXC cards cards the block length is always set to 512 bytes.

## R1 values seen after CMD0

The R1 byte always has bit 7 clear, so a byte with bit 7 set is not a response yet.

| R1 | Meaning |
|---|---|
| `$01` | Expected after CMD0. Bit 0 (in idle state) is set: the card received CMD0, entered SPI mode and is idle, ready for CMD8. |
| `$FF` | The card has not answered yet (MISO stays high, the NCR wait). Clock out dummy `$FF` bytes, typically 1 to 8, with CS still low until a byte with bit 7 clear arrives. |
| `$05` | Illegal command + idle. An unrecognized command. Often caused by missing the 74+ wake-up clocks or a bad CRC. On CMD8 it means the card is SDv1 or MMC. |
| `$09` | Command CRC error + idle. The checksum byte did not match, usually a bit shift, wrong SPI mode or wiring noise. |

## R3 layout (CMD58, 5 bytes)

Byte 1 is R1 (`$00` ready, `$01` idle). Bytes 2 to 5 are the 32-bit OCR register, most significant byte first.

```text
 Byte 1     Byte 2      Byte 3      Byte 4     Byte 5
+----------+-----------+-----------+----------+----------+
|    R1    | OCR[31:24]| OCR[23:16]| OCR[15:8]| OCR[7:0] |
+----------+-----------+-----------+----------+----------+
 39......32 31......24  23......16  15......08 07......00
```

OCR byte 2 (bits 31..24), the status flags:

```text
   7   6   5   4   3   2   1   0
 +---+---+---+---+---+---+---+---+
 |   |   |   |   |   |   |   |   |
 +---+---+---+---+---+---+---+---+
   ^   ^   ^   ^   ^   ^   ^   ^
   |   |   |   |   |   |   |   +--- Bit 24 ($01): S18A (switching to 1.8V)
   |   |   |   |   +---+---+------- Bits 27..25: Reserved
   |   |   |   +------------------- Bit 28 ($10): Reserved
   |   |   +----------------------- Bit 29 ($20): UHS-II card status
   |   +--------------------------- Bit 30 ($40): CCS (card capacity status)
   +------------------------------- Bit 31 ($80): power-up status (busy)
```

- Bit 31: 0 = card still initializing, 1 = power-up complete.
- Bit 30 (CCS): 0 = SDSC (byte-addressed), 1 = SDHC/SDXC (512-byte block-addressed).

OCR byte 3 (bits 23..16) is the voltage window, one bit per 0.1V step:

| Bit | Value | Range |
|---|---|---|
| 16 | `$01` | 2.8V to 2.9V |
| 17 | `$02` | 2.9V to 3.0V |
| 18 | `$04` | 3.0V to 3.1V |
| 19 | `$08` | 3.1V to 3.2V |
| 20 | `$10` | 3.2V to 3.3V |
| 21 | `$20` | 3.3V to 3.4V |
| 22 | `$40` | 3.4V to 3.5V |
| 23 | `$80` | 3.5V to 3.6V |

OCR byte 4 (bits 15..8): bit 15 is 2.7V to 2.8V (`$80`), bits 14..8 are reserved. OCR byte 5 (bits 7..0): bit 7 is reserved for low voltage, bits 6..0 are reserved.

## R7 layout (CMD8, 5 bytes)

```text
 Byte 1     Byte 2      Byte 3     Byte 4      Byte 5
+----------+-----------+----------+-----------+----------+
|    R1    | Ver | Rsvd| Reserved | Rsvd | Volt| CheckPat |
+----------+-----------+----------+-----------+----------+
 39......32 31......24  23......16 15......08  07......00
```

- Byte 1: R1 (`$01` = valid, in idle state).
- Byte 2: command version (bits 31..28) and reserved (bits 27..24).
- Byte 3: reserved (`$00`).
- Byte 4: voltage accepted in bits 11..8: `$01` = 2.7V to 3.6V, `$02` = reserved for low voltage, `$04` and `$08` reserved.
- Byte 5: echo of the check pattern sent in the command (`$AA`).

`sd_init` reads the 4 bytes after R1 and checks that byte 4 is `$01` and byte 5 is `$AA`.

## Bit-banged SPI on VIA1 (how it works)

The SPI master is bit-banged on one VIA port, SPI mode 0, in the BIOS (`sd_card.s`). The VIA and the port are chosen in `defines_simple6502.s` (`SPI_VIA_BASE`, `SPI_ON_PORT_A`), the default is VIA1 port A (`$7F21`). Reference: <https://wilsonminesco.com/6502primer/potpourri.html#BITBANG_SPI>

| Pin | Signal |
|---|---|
| PA0 | SCLK |
| PA1 | ~CS1 |
| PA6 | MISO (input) |
| PA7 | MOSI |

SCLK and MOSI should have pull-ups so they do not float before `SPI_setup` runs.

Design choices that make the loop short:

- SCLK is toggled with `INC` / `DEC` on the port, since PA0 is the only bit that changes (CS and MOSI are 0 or held by the value written before).
- MISO is on PA6, so `BIT port` copies it into the V flag and `BVC` / `BVS` tests it.
- MOSI is on PA7, so the bit to send is the sign of the value written to the port, and `BMI` / `BPL` branch on it.

### Mode 0 and the shift loop

In mode 0 the master changes MOSI while SCLK is low, the card samples MOSI on the rising edge, and the master samples MISO on the rising edge too.

`spi_transfer` uses A as the shift register in both directions. On each pass `ROL A` shifts the next bit to send out of the MSB into Carry, and the MISO bit read on the previous pass comes in at the LSB. One more `ROL A` after the 8 passes brings in the last bit, so the Carry on entry does not matter. `PLY` and `PLX` change N and Z, so the routine ends with `ORA #$00` to set N and Z from the received byte, as `LDA` would. Callers can then use `BPL` or `BEQ` right after a call. (Without it, the R1 poll in `sd_send_cmd` accepted `$FF` as a response.)

### Timing

Cycle counts are for the W65C02S at 1.8432 MHz, so one cycle is 542.5 ns. The per-line counts are in the comments of `spi_transfer`.

- One bit takes 37 to 41 cycles depending on the data (the MOSI and MISO bit values change which branches are taken), without delays.
- `spi_transfer` has 4 `NOP`s per bit (to let MOSI and MISO settle), 8 cycles more: 45 to 49 cycles per bit, so SCLK is about 37.6 to 41 kHz.
- A whole call is about 385 to 417 cycles with the `ORA` (about 209 to 226 us), plus 6 cycles for the `JSR`.
- These counts come from adding up the instruction cycles. They have not been measured on a scope.

`sd_idle_clocks` toggles SCLK with `INC`/`DEC` (6 cycles each), 2 `NOP`s, `DEX` (2) and a taken `BNE` (3): 21 cycles per pulse, about 88 kHz. The SD card needs SCLK of 400 kHz or less during initialization, so both are well inside the limit.

### Testing against an Arduino slave

An Arduino Uno used as an SPI slave needs ~CS toggled after every byte. That forces its SPI hardware bit counter back to 0, so a single glitch cannot corrupt the rest of the stream. A stress test that sent bytes `$00` to `$FF` this way (CS low, transfer, CS high, 100 ms delay, store the received byte) was used for timing and stress testing. It was removed from the code when the SPI routines moved into the BIOS.
