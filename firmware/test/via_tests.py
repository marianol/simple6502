"""Tests of userprog/via_test.s, the VIA test program, against the VIA model (via_model.py) in py65.
They check that the program passes on a good VIA with all the wires, and that every test reports a FAIL when
the chip or the wiring is wrong (a missing wire, a stuck bit, a slow timer, an empty socket).
The program is assembled here, with ca65 and ld65 (cc65), in a temporary folder.
Run them with run_tests.sh, or directly:   ROM=../out/simple6502.bin python3 via_tests.py [-v]
Needs py65:  pip install py65
"""
import os
import subprocess
import sys
import tempfile
import unittest
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from board import Board                         # noqa: E402
from via_model import Via6522, attached         # noqa: E402
ROM = os.environ.get('ROM') or os.path.join(HERE, '..', 'out', 'simple6502.bin')
FW = os.path.join(HERE, '..')
USR = os.path.join(FW, 'userprog')
LOAD = 0x1000                                   # where simple6502_RAM-Only.cfg links the program, and the entry point
SLOT4 = 0x7F30                                  # VIA_SLOT = 4 in via_test.s
_board = None
_program = None


def board():
    global _board
    if _board is None:
        _board = Board(ROM)
    return _board


def program():
    """via_test.s assembled and linked for $1000"""
    global _program
    if _program is None:
        tmp = tempfile.mkdtemp()
        obj, out = os.path.join(tmp, 'via_test.o'), os.path.join(tmp, 'via_test.bin')
        subprocess.run(['ca65', '--cpu', '65C02', '-I', FW, '-o', obj, os.path.join(USR, 'via_test.s')], check=True)
        subprocess.run(['ld65', '-C', os.path.join(USR, 'simple6502_RAM-Only.cfg'), obj, '-o', out], check=True)
        with open(out, 'rb') as f:
            _program = f.read()
    return _program


def run(keys, **via):
    """Type these keys in the menu of via_test, with a VIA in slot 4 made with these options. Returns the text sent."""
    b = board()
    b.restore()
    b.poke(LOAD, program())
    model = Via6522(b.cpu, SLOT4, **via)
    with attached(b, model, tocks=True):
        return b.call(LOAD, typed=keys, limit=300000000).out


def results(out):
    """the lines of the results: '1 Registers  PASS', '5 Ports  FAIL ...'"""
    return [l for l in out.split('\r\n') if 'PASS' in l or 'FAIL' in l or l.startswith('All tests') or l.startswith('Failures')]


WIRED = dict(irq_wired=True)


class TestViaProgram(unittest.TestCase):
    def check(self, keys, expect, **via):
        res = results(run(keys, **via))
        self.assertEqual(len(res), 1, res)
        self.assertIn(expect, res[0], res)

    # ---- a good VIA
    def test_all_pass(self):
        res = results(run(b'AQ', **WIRED))
        self.assertEqual(len(res), 7, res)
        for n, name in enumerate(['Registers', 'Timer 2', 'Timer 1', 'IFR/IER', 'Ports', 'Control lines'], 1):
            self.assertTrue(res[n - 1].startswith('%d %s' % (n, name)) and res[n - 1].endswith('PASS'), res)
        self.assertEqual(res[6], 'All tests passed')

    def test_timers_are_timed(self):
        res = results(run(b'23Q', **WIRED))
        self.assertIn('ticks $47 PASS', res[0])         # 20 x 65537 cycles = 71 ticks of 10 ms
        self.assertIn('ticks $64 PASS', res[1])         # 100 x 18432 cycles = 100 ticks

    def test_irq_pin_wired(self):
        self.check(b'7Q', 'PASS', irq_wired=True)

    # ---- every test can fail
    def test_empty_socket(self):
        self.check(b'1Q', 'FAIL', present=False)

    def test_stuck_data_bit(self):
        self.check(b'1Q', 'FAIL reg $03 wrote $FE read $FA', stuck={3: 0x04})

    def test_timers_too_slow_or_fast(self):
        self.check(b'2Q', 'FAIL', speed=0.9)
        self.check(b'2Q', 'FAIL', speed=1.1)
        self.check(b'3Q', 'FAIL', speed=0.9)
        self.check(b'3Q', 'FAIL', speed=1.1)

    def test_ifr_ier_logic(self):
        self.check(b'4Q', 'PASS')
        self.check(b'4Q', 'FAIL', present=False)

    def test_missing_port_wire(self):
        self.check(b'5Q', 'FAIL bad pins, A to B $08, B to A $08', wires=0xF7)

    def test_missing_ca_wire(self):
        self.check(b'6Q', 'FAIL edge step $01 read $00 expected $02', ca=False)

    def test_missing_cb_wire(self):
        self.check(b'6Q', 'FAIL edge step $05 read $00 expected $10', cb=False)

    def test_missing_pb7_wire(self):
        self.check(b'6Q', 'FAIL PB7 does not toggle', wires=0x7F)

    def test_irq_pin_not_wired(self):
        self.check(b'7Q', 'FAIL /IRQ pin, step $03 read $01 expected $00', irq_wired=False)

    # ---- the menu
    def test_slot_3_is_refused(self):
        out = run(b'S3Q', **WIRED)
        self.assertIn('No, slot 3 is VIA1', out)
        self.assertEqual(out.count('the VIA is at $7F30'), 2)   # the slot did not change

    def test_slot_can_change(self):
        out = run(b'S6Q', **WIRED)
        self.assertIn('the VIA is at $7F50', out)

    def test_q_returns_to_the_monitor(self):
        out = run(b'Q', **WIRED)
        self.assertTrue(out.rstrip().endswith('>'), out[-80:])


if __name__ == '__main__':
    unittest.main()
