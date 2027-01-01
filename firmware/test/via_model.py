"""A model of a 6522 VIA for the py65 board (board.py), to test programs that use one.
It is the chip alone with some jumper wires, like a protoboard: what a program writes to its
registers and what it reads back follow the 6522 data sheet, it does not add anything else.

What it models:
  - the ports: DDR, output registers, and the level of every pin. The pins of port A and port B are wired one to one
    (PAn-PBn, the wires that are there are the bits of `wires`), a pin nobody drives reads 1.
  - Timer 1 (one-shot, free-run, PB7 output) and Timer 2 (timed mode). They count the CPU cycles of py65.
  - the IFR and the IER (bit 7 set or clear, bit 7 of the IFR, flags cleared by reading the counter low, by writing
    the counter high and by writing a 1 to the IFR bit).
  - CA2 and CB2 as manual outputs, wired to CA1 and CB1 (`ca`, `cb`), and the edge that sets the CA1 and CB1 flags.
  - the /IRQ pin (open drain), wired to the PA0/PB0 node (`irq_wired`).
It does not model the shift register, the handshake modes, the port latches or the interrupt line to the CPU.

`speed` makes the timers count faster (above 1) or slower than the CPU clock, to test a program that checks the timing.
`stuck` gives a register offset and a mask of bits that always read 0 (a broken data bit).
`present=False` is an empty socket: the registers read $FF and ignore writes.
"""


class Via6522:
    def __init__(self, cpu, base, wires=0xFF, ca=True, cb=True, irq_wired=False, speed=1.0, stuck=None, present=True):
        self.cpu = cpu
        self.base = base
        self.wires = wires
        self.ca = ca
        self.cb = cb
        self.irq_wired = irq_wired
        self.speed = speed
        self.stuck = stuck or {}
        self.present = present
        self.reset()

    def reset(self):
        self.ora = self.orb = self.ddra = self.ddrb = 0
        self.t1ll = self.t1lh = 0xFF
        self.t1_end = None
        self.t1_n = 0
        self.t2_end = None
        self.t2ll = 0
        self.ifr = self.ier = self.acr = self.pcr = self.sr = 0
        self.pb7 = 1
        self.ca2 = self.cb2 = 1

    # ---- time
    def now(self):
        return self.cpu.processorCycles

    def _span(self, n):
        return max(1, int((n + 2) / self.speed))

    def update(self):
        c = self.now()
        if self.t2_end is not None and c >= self.t2_end:
            self.ifr |= 0x20
            self.t2_end = None
        while self.t1_end is not None and c >= self.t1_end:
            self.ifr |= 0x40
            if self.acr & 0x80:
                self.pb7 ^= 1
            if self.acr & 0x40:
                self.t1_end += self._span(self.t1_n)
            else:
                self.t1_end = None
                if self.acr & 0x80:
                    self.pb7 = 1

    def _count(self, end):
        if end is None:
            return 0xFFFF
        return max(0, int((end - self.now() - 1) * self.speed)) & 0xFFFF

    # ---- pins
    def irq_low(self):
        return bool(self.ifr & self.ier & 0x7F)

    def _net(self, i):
        """the level of the wire PAi-PBi"""
        drivers = []
        if self.ddra & (1 << i):
            drivers.append((self.ora >> i) & 1)
        if i == 7 and self.acr & 0x80:
            drivers.append(self.pb7)
        elif self.ddrb & (1 << i):
            drivers.append((self.orb >> i) & 1)
        level = min(drivers) if drivers else 1
        if i == 0 and self.irq_wired and self.irq_low():
            level = 0
        return level

    def _pin(self, i, port_a):
        if port_a and self.ddra & (1 << i):
            return (self.ora >> i) & 1
        if not port_a:
            if i == 7 and self.acr & 0x80:
                return self.pb7
            if self.ddrb & (1 << i):
                return (self.orb >> i) & 1
        return self._net(i) if self.wires & (1 << i) else 1

    # ---- registers
    def read(self, r):
        if not self.present:
            return 0xFF
        self.update()
        if r == 0:
            v = sum(self._pin(i, False) << i for i in range(8))
        elif r in (1, 15):
            v = sum(self._pin(i, True) << i for i in range(8))
        elif r == 2:
            v = self.ddrb
        elif r == 3:
            v = self.ddra
        elif r == 4:
            self.ifr &= ~0x40
            v = self._count(self.t1_end) & 0xFF
        elif r == 5:
            v = self._count(self.t1_end) >> 8
        elif r == 6:
            v = self.t1ll
        elif r == 7:
            v = self.t1lh
        elif r == 8:
            self.ifr &= ~0x20
            v = self._count(self.t2_end) & 0xFF
        elif r == 9:
            v = self._count(self.t2_end) >> 8
        elif r == 10:
            v = self.sr
        elif r == 11:
            v = self.acr
        elif r == 12:
            v = self.pcr
        elif r == 13:
            v = self.ifr | (0x80 if self.irq_low() else 0)
        else:
            v = self.ier | 0x80
        return v & ~self.stuck.get(r, 0) & 0xFF

    def write(self, r, v):
        if not self.present:
            return
        self.update()
        v &= ~self.stuck.get(r, 0) & 0xFF
        if r == 0:
            self.orb = v
        elif r in (1, 15):
            self.ora = v
        elif r == 2:
            self.ddrb = v
        elif r == 3:
            self.ddra = v
        elif r in (4, 6):
            self.t1ll = v
        elif r == 5:
            self.t1lh = v
            self.ifr &= ~0x40
            self.t1_n = self.t1ll | (v << 8)
            self.t1_end = self.now() + self._span(self.t1_n)
            if self.acr & 0x80:
                self.pb7 = 0
        elif r == 7:
            self.t1lh = v
            self.ifr &= ~0x40
        elif r == 8:
            self.t2ll = v
        elif r == 9:
            self.ifr &= ~0x20
            self.t2_end = self.now() + self._span(self.t2ll | (v << 8))
        elif r == 10:
            self.sr = v
        elif r == 11:
            self.acr = v
        elif r == 12:
            self._set_pcr(v)
        elif r == 13:
            self.ifr &= ~(v & 0x7F)
        elif r == 14:
            if v & 0x80:
                self.ier |= v & 0x7F
            else:
                self.ier &= ~(v & 0x7F)

    def _set_pcr(self, v):
        """CA2 and CB2 as manual outputs (110 low, 111 high), wired to CA1 and CB1"""
        self.pcr = v
        m = (v >> 1) & 7
        if m in (6, 7):
            new = m & 1
            if new != self.ca2:
                self.ca2 = new
                if self.ca and new == (v & 1):          # CA1 edge select: 1 = rising, 0 = falling
                    self.ifr |= 0x02
        m = (v >> 5) & 7
        if m in (6, 7):
            new = m & 1
            if new != self.cb2:
                self.cb2 = new
                if self.cb and new == ((v >> 4) & 1):
                    self.ifr |= 0x10


class attached:
    """with attached(board, via): ...   the VIA answers at its 16 addresses on the board. `tocks` makes the
    low byte of TOCKS ($E0) follow the CPU cycles (one tick per 18432 cycles = 10 ms), because the board
    generates no interrupts, so the BIOS clock would not run."""
    def __init__(self, board, via, tocks=False):
        self.board, self.via, self.tocks = board, via, tocks

    def __enter__(self):
        board, via, tocks = self.board, self.via, self.tocks
        self.old = board.cpu.memory
        old = self.old

        class Mem:
            def __getitem__(self, a):
                if via.base <= a < via.base + 16:
                    return via.read(a - via.base)
                if tocks and a == 0xE0:
                    return (board.cpu.processorCycles // 18432) & 0xFF
                return old[a]

            def __setitem__(self, a, v):
                if via.base <= a < via.base + 16:
                    via.write(a - via.base, v)
                else:
                    old[a] = v
        board.cpu.memory = Mem()
        return via

    def __exit__(self, *args):
        self.board.cpu.memory = self.old
