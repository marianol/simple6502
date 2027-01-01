# Tests

There are three kinds of tests, and `run_tests.sh` runs all of them.

- `*_test.s`: tests of the BIOS routines that run in **sim65**, the simulator that comes with cc65. They need no input.
- `serial_tests.py`: tests that need a key to be typed, or look at what is sent over the serial port. They run the complete ROM in
  **py65** (a Python 65C02 simulator) with a model of the ACIA console (`board.py`). They cover `serial_getline` (every flag and key),
  `serial_out_nibble` and `serial_out_hex`, the Intel HEX routines, `BIOS_WOZ_RUNLINE` and the WozMon commands, the BRK vector and the
  timer interrupt (`TOCKS`), Krusader (cold and warm start, assemble and run, `S` and `O`, `H`, the mini-monitor) and BASIC `SAVE` and
  `LOAD`. They need `pip install py65`, and they are skipped without it.
- `via_tests.py`: tests of `userprog/via_test.s`, the VIA test program. It is assembled here and run in py65 against `via_model.py`, a model of a 6522 (ports wired
  PAn-PBn, timers, IFR/IER, CA1/CB1 edges, the /IRQ pin) that the tests can make wrong (a missing wire, a stuck bit, a slow timer, an empty socket) to see that every
  check of the program reports it. `via_model.py` is generic, it can be attached to the board at any address to test any other program that uses a VIA.

## Run

```sh
./run_tests.sh              # build the BIOS and run every *_test.s, then build the full ROM and run the serial tests
./run_tests.sh via_ports    # run only via_ports_test.s
./run_tests.sh serial       # run only the serial tests (py65)
./run_tests.sh via          # run only the VIA test program tests (py65)
TEST_ROM=../out/simple6502.bin ./run_tests.sh   # test a ROM image you already have (the serial tests need the full ROM)
ROM=../out/simple6502.bin python3 serial_tests.py -v   # the serial tests alone, verbose, or one test: ... TestGetline.test_upper
```

It prints `PASS name`, or `FAIL name: check 32, line 97: ...` with the line of the check that
failed. The exit code is 0 only if everything passed.

## How it works

- `run_tests.sh` builds `BIOS.s` in a temporary folder (nothing in `out/` changes), assembles the
  test, and runs it in sim65 with the ROM at $8000 and the test at $0300.
- A test calls the BIOS through the jump table, like a real program does.
- In sim65 all memory is RAM. A test can set up the BIOS state it needs (`BIOS_MACHINE_CONFIG`
  for example) and read back what a routine wrote to a hardware register: a write to the VIA
  at $7F21 can be read at $7F21.

## What the serial tests add

py65 has no peripherals either, `board.py` makes the ACIA: what the test types is what the BIOS receives, what the BIOS sends is collected, and the VIA
registers are plain memory. The board boots the ROM once (POST, banner) and every test starts from that booted state, so the whole suite runs in seconds.
A test can call a routine through the jump table with chosen registers (`call()`), type at WozMon, Krusader or BASIC (`send()`), and raise a hardware
interrupt (`raise_irq()`).

## What it cannot test
Neither simulator has the real hardware, so they test the logic of a routine and the addresses it uses, with the console and the interrupts
that the tests make up. They cannot test how the real ACIA and VIA behave (the 10 ms timer, baud rate, overruns), or timing. Use the board for those.

## Writing a test
For a sim65 test: make `name_test.s`: include `bios_jumptable.inc` and `test.inc`, put the code in the
`USR_PROGRAM` segment and end with `PASS`. `test.inc` has the helpers (`SETREGS`, `CC`, `CS`,
`KEPT`, `AKEPT`, `MEM`, `FAIL`, `PASS`). Give every check a different number from 1 to 125, the
runner refuses a test that repeats one. `via_ports_test.s` is an example.
To see that a new test can fail, patch a byte in a copy of the ROM and run the test with
`TEST_ROM`.

For a serial test: add a method to a class in `serial_tests.py` (they are `unittest` tests). `TestGetline` and `TestIntelHex` are examples.
Run the suite against an older ROM image to see that a new test can fail (`ROM=old.bin python3 serial_tests.py`).
