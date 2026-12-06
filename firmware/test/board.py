"""A simulated simple6502 for the serial tests (see README.md in this folder).

It runs the real ROM image in py65 (a 65C02 simulator) with a model of the ACIA console:
characters you type are what the BIOS receives, and what it sends is collected. RAM is $0000-$7FFF,
the VIA registers at $7F20 are plain memory, the ROM is $8000-$FFFF. Interrupts are not generated
by the board, a test raises one with raise_irq().

sim65 (run_tests.sh) cannot do this: it has no peripherals, so a routine that waits for a key would
read its own output back. Use py65 for anything that needs input.
"""
from py65.devices.mpu65c02 import MPU

ACIA_STATUS = 0x7F72
ACIA_DATA = 0x7F73
TRAP = 0x0300                   # a routine called with call() returns here
STACK_TOP = 0xFD                # the stack pointer when a routine is called (the return address is above it)


class Board:
    def __init__(self, rom_path):
        with open(rom_path, 'rb') as f:
            self.rom = f.read()
        if len(self.rom) != 0x8000:
            raise ValueError('the ROM image must be 32768 bytes')
        self.ram = bytearray(0x10000)
        self.ram[0:0x7F00] = bytes([0xA5]) * 0x7F00     # RAM is not zero at power-up: the reset must set what it relies on
        self.ram[0x8000:] = self.rom
        self.inq = []
        self.out = bytearray()
        self.idle = 0
        board = self

        class Mem:
            def __getitem__(self, a):
                if a == ACIA_STATUS:
                    if not board.inq:
                        board.idle += 1
                    return 0x02 | (1 if board.inq else 0)       # TDRE always, RDRF when a key is waiting
                if a == ACIA_DATA:
                    board.idle = 0
                    return board.inq.pop(0) if board.inq else 0
                return board.ram[a]

            def __setitem__(self, a, v):
                if a == ACIA_DATA:
                    board.out.append(v)
                elif a < 0x8000:
                    board.ram[a] = v

        self.cpu = MPU(memory=Mem())
        self.cpu.pc = self.word(0xFFFC)
        self.cpu.sp = 0xFF
        self.run_until_idle()           # boot: POST, banner, WozMon waiting for a line
        self.boot_output = self.take()
        self._snap = self.snapshot()

    # ---- state
    def snapshot(self):
        c = self.cpu
        return (bytes(self.ram), c.a, c.x, c.y, c.sp, c.pc, c.p)

    def restore(self, snap=None):
        ram, a, x, y, sp, pc, p = snap or self._snap
        self.ram[:] = ram
        c = self.cpu
        c.a, c.x, c.y, c.sp, c.pc, c.p = a, x, y, sp, pc, p
        self.inq = []
        self.out = bytearray()
        self.idle = 0

    def word(self, a):
        return self.ram[a] | (self.ram[a + 1] << 8)

    def poke(self, addr, data):
        if isinstance(data, int):
            data = bytes([data])
        for i, b in enumerate(data):
            self.ram[addr + i] = b

    def peek(self, addr, n=1):
        return bytes(self.ram[addr:addr + n])

    # ---- running
    def take(self):
        """The characters the BIOS sent since the last call, as text."""
        s = bytes(self.out).decode('latin1')
        self.out.clear()
        return s

    def run_until_idle(self, limit=6000000, quiet=200):
        """Run until the program is waiting for a key that nobody typed (quiet = how many status
        reads without a key make it idle: a routine that waits for the line to go quiet needs more)."""
        self.idle = 0
        for _ in range(limit):
            self.cpu.step()
            if self.idle > quiet and not self.inq:
                return True
        raise AssertionError('the program did not finish or wait for a key (output so far: %r)'
                             % bytes(self.out).decode('latin1')[-200:])

    def send(self, text, quiet=200):
        """Type text and return what the BIOS sent while it handled it."""
        self.inq.extend(text if isinstance(text, (bytes, bytearray)) else text.encode('latin1'))
        self.run_until_idle(quiet=quiet)
        return self.take()

    def call(self, addr, a=0, x=0, y=0, typed=b'', limit=6000000, p=None):
        """JSR to addr with these registers, like a program does. Returns a Result when it returns."""
        c = self.cpu
        c.a, c.x, c.y = a, x, y
        if p is not None:
            c.p = p
        c.sp = STACK_TOP
        c.stPushWord(TRAP - 1)          # the RTS goes to TRAP
        c.pc = addr
        self.inq.extend(typed if isinstance(typed, (bytes, bytearray)) else typed.encode('latin1'))
        self.out.clear()
        low = c.sp
        for _ in range(limit):
            if c.pc == TRAP:
                break
            c.step()
            if c.sp < low:
                low = c.sp
        else:
            raise AssertionError('call $%04X did not return (output so far: %r)'
                                 % (addr, bytes(self.out).decode('latin1')[-200:]))
        res = Result(c.a, c.x, c.y, bool(c.p & c.CARRY), c.p, self.take(), c.sp)
        res.stack = (STACK_TOP - 2) - low         # the bytes of stack the routine used, below its return address
        return res

    def run_code(self, addr, limit=2000000):
        """Run machine code at addr (it ends with RTS)."""
        return self.call(addr, limit=limit)

    def raise_irq(self, return_to=TRAP, limit=100000):
        """Do what the 6502 does for a hardware interrupt (B flag clear), and run the handler to its RTI."""
        c = self.cpu
        c.stPushWord(return_to)
        c.stPush(0x20)                  # P with the B flag clear
        c.pc = self.word(0xFFFE)
        for _ in range(limit):
            if c.pc == return_to:
                return
            c.step()
        raise AssertionError('the IRQ handler did not return')


class Result:
    def __init__(self, a, x, y, carry, p, out, sp):
        self.a, self.x, self.y, self.carry, self.p, self.out, self.sp = a, x, y, carry, p, out, sp

    def __repr__(self):
        return 'Result(a=%02X x=%02X y=%02X carry=%d out=%r)' % (self.a, self.x, self.y, self.carry, self.out)


def hex_records(text):
    """The Intel HEX records in text, checked: returns (list of (address, bytes), eof_seen)."""
    data, eof = [], False
    for line in text.replace('\r', '\n').split('\n'):
        if not line.startswith(':'):
            continue
        raw = bytes.fromhex(line[1:])
        assert sum(raw) & 0xFF == 0, 'bad checksum in %s' % line
        n, addr, typ = raw[0], (raw[1] << 8) | raw[2], raw[3]
        assert len(raw) == n + 5, 'bad length in %s' % line
        if typ == 0:
            assert n <= 16
            data.append((addr, raw[4:4 + n]))
        elif typ == 1:
            eof = True
    return data, eof


def hex_stream(addr, data, chunk=16, bad_checksum=False, eol='\r'):
    """An Intel HEX stream for data at addr, like a terminal program sends it."""
    lines = []
    for i in range(0, len(data), chunk):
        part = data[i:i + chunk]
        rec = bytes([len(part), (addr + i) >> 8 & 0xFF, (addr + i) & 0xFF, 0]) + bytes(part)
        lines.append(':' + (rec + bytes([(-sum(rec)) & 0xFF])).hex().upper())
    lines.append(':00000001FF')
    if bad_checksum:
        lines[0] = lines[0][:-2] + '%02X' % (int(lines[0][-2:], 16) ^ 0x55)
    return eol.join(lines) + eol
