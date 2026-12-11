"""Tests of the BIOS, WozMon, Krusader and BASIC routines that need keyboard input or serial output.

They run the full ROM (make_rom.sh) in py65, with the ACIA modelled by board.py. Run them with
run_tests.sh, or directly:   ROM=../out/simple6502.bin python3 serial_tests.py [-v] [TestName]
Needs py65:  pip install py65
"""
import os
import re
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from board import Board, hex_records, hex_stream, TRAP     # noqa: E402

ROM = os.environ.get('ROM') or os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'out', 'simple6502.bin')

# the jump table, bios_jumptable.inc
JT = 0x8000
MONITOR, SERIAL_OUT, SERIAL_HEX, OUT_CRLF = JT + 1 * 3, JT + 2 * 3, JT + 5 * 3, JT + 6 * 3
GET_TOCKS = JT + 12 * 3
SERIAL_GETLINE, SERIAL_NIBBLE, WOZ_RUNLINE = JT + 17 * 3, JT + 18 * 3, JT + 19 * 3
KRUSADER, IHEX_LOAD, IHEX_SAVE = JT + 20 * 3, JT + 21 * 3, JT + 22 * 3
SERIAL_WAIT, VERSION, DELAY_MS = JT + 23 * 3, JT + 24 * 3, JT + 25 * 3
REG_SAVE = JT + 26 * 3
REG_A, REG_X, REG_Y, REG_SP, REG_P = 0x34, 0x35, 0x36, 0x37, 0x38      # the saved registers, in zero page
SERIAL_IN, SERIAL_STR, SERIAL_POLL = JT + 3 * 3, JT + 4 * 3, JT + 7 * 3
VIA_CONFIG, VIA_SET_DDR, VIA_READ, VIA_WRITE = JT + 13 * 3, JT + 14 * 3, JT + 15 * 3, JT + 16 * 3
# zero page and RAM
TOCKS, PTR_TX, BASIC_STARTED, MACHINE_CONFIG, BRK_VECTOR, SD_TYPE = 0xE0, 0xE7, 0xE9, 0xEA, 0xEC, 0x39
IHEX_END, IHEX_ADDR = 0x30, 0x32               # the range of BIOS_IHEX_SAVE, in zero page
IN_BUF = 0x0200
GETLINE_NOECHO, GETLINE_UPPER, GETLINE_PROMPT = 0x80, 0x40, 0x20
BEL, BS, ESC = '\x07', '\x08', '\x1b'

_board = None


def board():
    """One board for all the tests: it boots once, every test starts from the booted state."""
    global _board
    if _board is None:
        _board = Board(ROM)
    return _board


class BoardTest(unittest.TestCase):
    def setUp(self):
        self.b = board()
        self.b.restore()

    def line_at(self, addr, text):
        self.b.poke(addr, text.encode('latin1') + b'\x00')


class TestBoot(BoardTest):
    def test_boot_banner_and_monitor(self):
        out = self.b.boot_output
        self.assertIn('## Simple6502 ##', out)
        self.assertIn('BIOS v', out)
        self.assertIn('> WozMon <', out)                    # printed by WozMon's cold start entry
        self.assertTrue(out.rstrip().endswith('\\'), out)       # WozMon is waiting at its prompt

    def test_the_reset_sets_the_bios_variables(self):
        # the board starts with RAM full of $A5, as the machine can start with anything
        self.assertEqual(self.b.peek(SD_TYPE)[0], 0)             # SD_ERR: no card found yet
        self.assertEqual(self.b.peek(BASIC_STARTED)[0], 0)
        self.assertEqual(self.b.word(BRK_VECTOR) >> 8 >= 0x80, True)

    def test_machine_config(self):
        self.assertEqual(self.b.peek(MACHINE_CONFIG)[0] & 0x03, 0x03)     # serial and VIA1 found
        self.assertEqual(self.b.peek(BASIC_STARTED)[0], 0)


class TestSerialNibble(BoardTest):
    def test_all_values(self):
        digits = '0123456789ABCDEF'
        for v in range(256):
            r = self.b.call(SERIAL_NIBBLE, a=v, x=0x12, y=0x34)
            self.assertEqual(r.out, digits[v & 15], 'value %02X' % v)
            self.assertEqual(r.a, ord(digits[v & 15]), 'A is the digit, value %02X' % v)
            self.assertEqual((r.x, r.y), (0x12, 0x34))

    def test_hex_byte(self):
        for v in (0x00, 0x09, 0x0A, 0x3F, 0x80, 0xA5, 0xFF):
            r = self.b.call(SERIAL_HEX, a=v, x=0x12, y=0x34)
            self.assertEqual(r.out, '%02X' % v)
            self.assertEqual((r.x, r.y), (0x12, 0x34))

    def test_serial_out_and_crlf(self):
        r = self.b.call(SERIAL_OUT, a=0x41, x=7, y=9)
        self.assertEqual((r.out, r.a, r.x, r.y), ('A', 0x41, 7, 9))
        r = self.b.call(OUT_CRLF, a=1, x=2, y=3)
        self.assertEqual((r.out, r.a, r.x, r.y), ('\r\n', 1, 2, 3))


class TestGetline(BoardTest):
    def getline(self, typed, flags=0, x=0x55):
        r = self.b.call(SERIAL_GETLINE, a=flags, x=x, y=0x66, typed=typed)
        return r, self.b.peek(IN_BUF, r.y + 1)

    def test_plain(self):
        r, buf = self.getline('hello\r')
        self.assertEqual(buf, b'hello\x00')
        self.assertEqual(r.y, 5)
        self.assertEqual(r.out, '\r\nhello\r\n')
        self.assertEqual(r.x, 0x55)                             # X is preserved

    def test_empty_line(self):
        r, buf = self.getline('\r')
        self.assertEqual((r.y, buf), (0, b'\x00'))

    def test_cr_lf_terminal(self):
        r, buf = self.getline('hi\r\n')
        self.assertEqual(buf, b'hi\x00')

    def test_lf_alone_does_not_end_the_line(self):
        r, buf = self.getline('ab\ncd\r')
        self.assertEqual(buf, b'abcd\x00')

    def test_control_characters_are_ignored(self):
        r, buf = self.getline('a\x01\x09b\r')
        self.assertEqual(buf, b'ab\x00')

    def test_backspace_and_delete_erase_on_the_screen(self):
        r, buf = self.getline('abc\x08\x7fx\r')
        self.assertEqual(buf, b'ax\x00')
        self.assertEqual(r.out, '\r\nabc\x08 \x08\x08 \x08x\r\n')

    def test_backspace_at_the_start_does_nothing(self):
        r, buf = self.getline('\x08\x7fa\r')
        self.assertEqual(buf, b'a\x00')
        self.assertEqual(r.out, '\r\na\r\n')

    def test_escape_cancels_the_line(self):
        r, buf = self.getline('abc' + ESC + 'xy\r')
        self.assertEqual(buf, b'xy\x00')
        self.assertEqual(r.out, '\r\nabc*\r\nxy\r\n')

    def test_upper(self):
        r, buf = self.getline('Hello w0rld az{`@\r', GETLINE_UPPER)
        self.assertEqual(buf, b'HELLO W0RLD AZ{`@\x00')
        self.assertEqual(r.out, '\r\nHELLO W0RLD AZ{`@\r\n')

    def test_noecho(self):
        r, buf = self.getline('secret\x08t\r', GETLINE_NOECHO)
        self.assertEqual(buf, b'secret\x00')
        self.assertEqual(r.out, '\r\n\r\n')

    def test_noecho_and_upper(self):
        r, buf = self.getline('abc\r', GETLINE_NOECHO | GETLINE_UPPER)
        self.assertEqual(buf, b'ABC\x00')
        self.assertEqual(r.out, '\r\n\r\n')

    def test_prompt(self):
        r, buf = self.getline('ab' + ESC + 'cd\r', GETLINE_PROMPT, x=ord('>'))
        self.assertEqual(buf, b'cd\x00')
        self.assertEqual(r.out, '\r\n>ab*\r\n>cd\r\n')           # the prompt comes back after ESC
        self.assertEqual(r.x, ord('>'))

    def test_prompt_is_off_by_default(self):
        r, buf = self.getline('a\r', 0, x=ord('>'))
        self.assertEqual(r.out, '\r\na\r\n')

    def test_full_buffer_keeps_127_and_rings_the_bell(self):
        r, buf = self.getline('a' * 130 + '\r')
        self.assertEqual(r.y, 127)
        self.assertEqual(buf, b'a' * 127 + b'\x00')
        self.assertEqual(r.out.count(BEL), 3)

    def test_exactly_127_characters_do_not_ring(self):
        r, buf = self.getline('b' * 127 + '\r')
        self.assertEqual(r.y, 127)
        self.assertNotIn(BEL, r.out)

    def test_bell_with_noecho(self):
        r, buf = self.getline('c' * 128 + '\r', GETLINE_NOECHO)
        self.assertEqual(r.out, '\r\n' + BEL + '\r\n')

    def test_backspace_after_a_full_buffer_makes_room(self):
        r, buf = self.getline('d' * 127 + '\x08e\r')
        self.assertEqual(buf, b'd' * 126 + b'e\x00')


class TestIntelHex(BoardTest):
    def save(self, start, end):
        self.b.poke(IHEX_ADDR, bytes([start & 0xFF, start >> 8]))
        self.b.poke(IHEX_END, bytes([end & 0xFF, end >> 8]))
        return self.b.call(IHEX_SAVE, a=0x11, x=0x22, y=0x77)       # the registers are not inputs

    def test_save_ranges(self):
        for start, n in ((0x0400, 1), (0x0400, 15), (0x0400, 16), (0x0400, 17), (0x04F8, 40), (0x0400, 259), (0x20F0, 32)):
            data = bytes((i * 7 + 3) & 0xFF for i in range(n))
            self.b.restore()
            self.b.poke(start, data)
            r = self.save(start, start + n - 1)
            records, eof = hex_records(r.out)
            self.assertTrue(eof, 'EOF record, %d bytes' % n)
            got = bytearray()
            addr = start
            for a, d in records:
                self.assertEqual(a, addr, 'contiguous records')
                got += d
                addr += len(d)
            self.assertEqual(bytes(got), data, '%d bytes at %04X' % (n, start))

    def test_save_uses_16_byte_records(self):
        self.b.poke(0x0400, bytes(range(40)))
        records, eof = hex_records(self.save(0x0400, 0x0427).out)
        self.assertEqual([len(d) for a, d in records], [16, 16, 8])

    def test_load(self):
        data = bytes(range(1, 60))
        r = self.b.call(IHEX_LOAD, typed=hex_stream(0x0500, data))
        self.assertFalse(r.carry)
        self.assertIn('OK', r.out)
        self.assertEqual(self.b.peek(0x0500, len(data)), data)

    def test_load_ignores_text_between_records_and_crlf(self):
        stream = hex_stream(0x0500, bytes(range(32)), eol='\r\n')
        stream = 'junk before\r\n' + stream.replace(':', 'between lines\r\n:', 1)
        r = self.b.call(IHEX_LOAD, typed=stream)
        self.assertFalse(r.carry)
        self.assertEqual(self.b.peek(0x0500, 32), bytes(range(32)))

    def test_load_records_at_different_addresses(self):
        stream = hex_stream(0x0600, b'\x11\x22')[:-12] + hex_stream(0x0700, b'\x33\x44')
        r = self.b.call(IHEX_LOAD, typed=stream)
        self.assertFalse(r.carry)
        self.assertEqual(self.b.peek(0x0600, 2), b'\x11\x22')
        self.assertEqual(self.b.peek(0x0700, 2), b'\x33\x44')

    def test_bad_checksum_sets_carry(self):
        r = self.b.call(IHEX_LOAD, typed=hex_stream(0x0500, bytes(range(1, 20)), bad_checksum=True))
        self.assertTrue(r.carry)
        self.assertIn('CKSUM ERR', r.out)
        self.assertNotIn('OK', r.out)

    def test_bad_checksum_discards_the_rest_of_the_stream(self):
        stream = hex_stream(0x0500, bytes(range(1, 100)), bad_checksum=True) + 'text after the file\r'
        r = self.b.call(IHEX_LOAD, typed=stream)
        self.assertTrue(r.carry)
        self.assertEqual(self.b.inq, [], 'everything that was sent has been read')
        self.assertEqual(r.out.count('CKSUM ERR'), 1, 'one error message, not one per record')

    def test_save_then_load_round_trip(self):
        data = bytes((i * 31 + 5) & 0xFF for i in range(300))
        self.b.poke(0x1000, data)
        out = self.save(0x1000, 0x1000 + len(data) - 1).out
        self.b.poke(0x1000, bytes(len(data)))
        r = self.b.call(IHEX_LOAD, typed=out)
        self.assertFalse(r.carry)
        self.assertEqual(self.b.peek(0x1000, len(data)), data)

    def test_other_record_types_are_checked_but_not_stored(self):
        rec = bytes([2, 0x05, 0x00, 4, 0xAA, 0xBB])             # type 04, extended linear address
        line = ':' + (rec + bytes([(-sum(rec)) & 0xFF])).hex().upper() + '\r'
        self.b.poke(0x0500, b'\x00\x00')
        r = self.b.call(IHEX_LOAD, typed=line + ':00000001FF\r')
        self.assertFalse(r.carry)
        self.assertEqual(self.b.peek(0x0500, 2), b'\x00\x00')


class TestSerialWaitAndVersion(BoardTest):
    def test_wait_returns_the_byte_without_echo(self):
        r = self.b.call(SERIAL_WAIT, typed='Q', x=7, y=9)
        self.assertEqual((r.a, r.x, r.y, r.out), (ord('Q'), 7, 9, ''))

    def test_wait_waits(self):
        c = self.b.cpu
        c.a, c.x, c.y, c.sp = 0, 0, 0, 0xFD
        c.stPushWord(TRAP - 1)
        c.pc = SERIAL_WAIT
        for _ in range(5000):
            c.step()
        self.assertNotEqual(c.pc, TRAP, 'still waiting, nothing was typed')
        self.b.inq.append(ord('z'))
        for _ in range(100):
            if c.pc == TRAP:
                break
            c.step()
        self.assertEqual((c.pc, c.a), (TRAP, ord('z')))

    def test_version_matches_the_banner(self):
        m = re.search(r'BIOS v(\d+)\.(\d+)\.(\d+)', self.b.boot_output)
        r = self.b.call(VERSION)
        self.assertEqual((r.a, r.x, r.y), tuple(int(g) for g in m.groups()))


class TestContract(BoardTest):
    """What the manual says each routine preserves, and how many bytes of stack it uses (BIOS_MANUAL.md,
    Routine reference). If one of these fails, change the routine or the manual."""
    A, X, Y = 0xA5, 0x5A, 0xC3

    def check(self, name, addr, preserved, stack, typed=b'', a=None, x=None, y=None, setup=None, p=None):
        self.b.restore()
        if setup:
            setup(self.b)
        a = self.A if a is None else a
        x = self.X if x is None else x
        y = self.Y if y is None else y
        r = self.b.call(addr, a=a, x=x, y=y, typed=typed, p=p)
        got = {'A': r.a, 'X': r.x, 'Y': r.y}
        want = {'A': a, 'X': x, 'Y': y}
        for reg in preserved:
            self.assertEqual(got[reg], want[reg], '%s must preserve %s' % (name, reg))
        self.assertLessEqual(r.stack, stack, '%s uses %d bytes of stack, the manual says %d' % (name, r.stack, stack))
        return r

    def test_registers_and_stack(self):
        ptr = lambda b: (b.poke(0x0500, b'hi\x00'), b.poke(PTR_TX, b'\x00\x05'))
        self.check('SERIAL_OUT', SERIAL_OUT, 'AXY', 1, a=0x41)
        self.check('SERIAL_IN', SERIAL_IN, 'XY', 3, typed='q')
        self.check('SERIAL_IN (none)', SERIAL_IN, 'XY', 3)
        self.check('SERIAL_POLL', SERIAL_POLL, 'XY', 0, typed='q')
        self.check('SERIAL_WAIT', SERIAL_WAIT, 'XY', 0, typed='q')
        self.check('SERIAL_STR', SERIAL_STR, 'X', 3, setup=ptr)
        self.check('SERIAL_HEX', SERIAL_HEX, 'XY', 4)
        self.check('SERIAL_NIBBLE', SERIAL_NIBBLE, 'XY', 1)
        self.check('OUT_CRLF', OUT_CRLF, 'AXY', 4)
        self.check('GETLINE', SERIAL_GETLINE, 'X', 6, typed='abc\r')
        self.check('GETLINE (prompt)', SERIAL_GETLINE, 'X', 6, typed='abc\r', a=GETLINE_PROMPT | GETLINE_UPPER)
        self.check('GET_TOCKS', GET_TOCKS, '', 1)
        self.check('VERSION', VERSION, '', 0)
        self.check('DELAY_MS', DELAY_MS, 'AXY', 4, a=3)
        self.check('REG_SAVE', REG_SAVE, 'AXY', 1)
        self.check('DELAY_MS (0)', DELAY_MS, 'AXY', 4, a=0)
        for name, addr, xx, yy in (('VIA_CONFIG', VIA_CONFIG, 0, 0), ('VIA_SET_DDR', VIA_SET_DDR, 0, 1),
                                   ('VIA_READ', VIA_READ, 0, 0), ('VIA_WRITE', VIA_WRITE, 0, 1),
                                   ('VIA_WRITE bad port', VIA_WRITE, 0, 2), ('VIA_READ bad index', VIA_READ, 1, 0)):
            pres = 'XY' if name.startswith('VIA_READ') else 'AXY'
            self.check(name, addr, pres, 5, x=xx, y=yy)

    def test_the_wozmon_and_intel_hex_routines_stack(self):
        line = lambda s: (lambda b: b.poke(0x0500, s.encode() + b'\x00'))
        self.check('WOZ_RUNLINE store', WOZ_RUNLINE, '', 12, a=0, x=5, setup=line('400:11'))
        self.check('WOZ_RUNLINE block', WOZ_RUNLINE, '', 12, a=0, x=5, setup=line('400.440'))
        self.check('WOZ_RUNLINE S', WOZ_RUNLINE, '', 12, a=0, x=5, setup=line('400.440S'))
        self.check('WOZ_RUNLINE L', WOZ_RUNLINE, '', 12, a=0, x=5, setup=line('L'), typed=hex_stream(0x0600, b'\x01\x02'))
        self.check('IHEX_LOAD', IHEX_LOAD, '', 5, typed=hex_stream(0x0600, bytes(range(40))))
        self.check('IHEX_LOAD (error)', IHEX_LOAD, '', 5, typed=hex_stream(0x0600, bytes(range(40)), bad_checksum=True))
        self.check('IHEX_SAVE', IHEX_SAVE, '', 8, setup=lambda b: (b.poke(IHEX_ADDR, b'\x00\x05'), b.poke(IHEX_END, b'\x0F\x05')))

    def test_serial_str_keeps_ptr_tx(self):
        self.b.poke(0x0500, b'hi\x00')
        self.b.poke(PTR_TX, b'\x00\x05')
        self.b.call(SERIAL_STR)
        self.assertEqual(self.b.peek(PTR_TX, 2), b'\x00\x05')

    def test_the_interrupt_flag_is_not_changed(self):
        for flag in (0x00, 0x04):                               # I clear, I set
            for name, addr, kw in (('GET_TOCKS', GET_TOCKS, {}), ('SERIAL_OUT', SERIAL_OUT, {'a': 0x41}),
                                   ('VIA_WRITE', VIA_WRITE, {'x': 0, 'y': 0}), ('VERSION', VERSION, {})):
                self.b.restore()
                r = self.b.call(addr, p=0x20 | flag, **kw)
                self.assertEqual(r.p & 0x04, flag, '%s with the I flag %d' % (name, flag))

    def test_the_decimal_flag_is_not_changed(self):
        for name, addr, kw in (('SERIAL_OUT', SERIAL_OUT, {'a': 0x41}), ('GET_TOCKS', GET_TOCKS, {}), ('VERSION', VERSION, {})):
            self.b.restore()
            r = self.b.call(addr, p=0x20, **kw)
            self.assertEqual(r.p & 0x08, 0, name)

    def test_carry_results(self):
        # The convention: carry set = error, failure or nothing, carry clear = success.
        # SERIAL_IN and POLL: clear = a byte, set = nothing
        self.assertFalse(self.b.call(SERIAL_IN, typed='a').carry)
        self.assertTrue(self.b.call(SERIAL_IN).carry)
        self.assertFalse(self.b.call(SERIAL_POLL, typed='a').carry)
        self.assertTrue(self.b.call(SERIAL_POLL).carry)
        # VIA: clear = done, set = failed
        self.assertFalse(self.b.call(VIA_CONFIG, x=0).carry)
        self.assertTrue(self.b.call(VIA_CONFIG, x=1).carry)
        self.assertTrue(self.b.call(VIA_WRITE, x=0, y=2).carry)
        # Intel HEX load: clear = loaded, set = checksum error
        self.assertFalse(self.b.call(IHEX_LOAD, typed=hex_stream(0x0600, b'\x01')).carry)
        self.assertTrue(self.b.call(IHEX_LOAD, typed=hex_stream(0x0600, b'\x01', bad_checksum=True)).carry)
        # Intel HEX save cannot fail: clear
        self.b.poke(IHEX_ADDR, b'\x00\x05')
        self.b.poke(IHEX_END, b'\x0F\x05')
        self.assertFalse(self.b.call(IHEX_SAVE, p=0x21).carry)           # even if the caller had it set
        # WOZ_RUNLINE: clear = the line ran, set = bad input
        self.line_at(0x0500, '400:11')
        self.assertFalse(self.b.call(WOZ_RUNLINE, a=0, x=5, p=0x21).carry)
        self.line_at(0x0500, 'G')
        self.assertTrue(self.b.call(WOZ_RUNLINE, a=0, x=5).carry)

    def test_reserved_slots_do_nothing(self):
        for addr in (JT + 10 * 3, JT + 11 * 3):
            r = self.b.call(addr, a=1, x=2, y=3)
            self.assertEqual((r.a, r.x, r.y, r.out, r.stack), (1, 2, 3, '', 0))


class TestDelay(BoardTest):
    """BIOS_DELAY_MS: A milliseconds, counted in cycles. N ms take 1844 * N + 43 cycles (0 ms takes 45), see the manual."""
    def cycles(self, ms, **kw):
        c = self.b.cpu
        before = c.processorCycles
        r = self.b.call(DELAY_MS, a=ms, x=0x12, y=0x34, **kw)
        return c.processorCycles - before, r

    def test_the_time_of_a_delay(self):
        for ms in (0, 1, 2, 10, 100, 255):
            n, r = self.cycles(ms)
            want = 45 if ms == 0 else 1844 * ms + 43
            # the JSR the test does not count, and the cycles of a call are the ones of the routine: a few of difference at most
            self.assertAlmostEqual(n, want, delta=12 + ms, msg='%d ms: %d cycles, expected about %d' % (ms, n, want))
            self.assertGreaterEqual(n, 1843.2 * ms, '%d ms must not be shorter than asked' % ms)

    def test_registers_and_all_the_flags_are_kept(self):
        for p in (0x20, 0xFF, 0x24, 0xE3):                      # carry, zero, negative, overflow, decimal, interrupt in different mixes
            for ms in (0, 1, 5):
                n, r = self.cycles(ms, p=p)
                self.assertEqual((r.a, r.x, r.y), (ms, 0x12, 0x34))
                self.assertEqual(r.p | 0x30, p | 0x30, 'ms=%d, flags %02X' % (ms, p))

    def test_it_stays_inside_one_page(self):
        lblpath = os.path.join(os.path.dirname(ROM), 'simple6502.lbl')
        if not os.path.exists(lblpath):
            self.skipTest('no label file next to the ROM (the link already checks it with an assert)')
        lbl = open(lblpath).read()
        start = int(re.search(r'al 00([0-9A-F]{4}) \.delay_ms\n', lbl).group(1), 16)
        end = int(re.search(r'al 00([0-9A-F]{4}) \.delay_ms_end\n', lbl).group(1), 16)
        self.assertEqual(start >> 8, (end - 1) >> 8)


class TestRegisters(BoardTest):
    """BIOS_REG_SAVE, and what WozMon does with it: the R command shows the registers a program left, P shows them again. The display is WozMon's."""
    def run_line(self, text, at=0x0500):
        self.b.poke(at, text.encode('latin1') + b'\x00')
        return self.b.call(WOZ_RUNLINE, a=at & 0xFF, x=at >> 8, p=0x20)

    def test_save_keeps_everything_and_saves_it(self):
        for p in (0x20, 0x21, 0xE3, 0xFF):                      # with the B flag set too: it is not saved
            self.b.restore()
            r = self.b.call(REG_SAVE, a=0x12, x=0x34, y=0x56, p=p)
            self.assertEqual((r.a, r.x, r.y), (0x12, 0x34, 0x56))
            self.assertEqual(r.p | 0x30, p | 0x30, 'the flags %02X come back' % p)
            self.assertEqual(self.b.peek(REG_A, 3), b'\x12\x34\x56')
            self.assertEqual(self.b.peek(REG_SP)[0], 0xFD, 'the stack pointer the caller has after the call')
            self.assertEqual(self.b.peek(REG_P)[0], (p | 0x20) & 0xEF, 'the flags without the B flag')

    def test_show_format(self):
        self.b.poke(REG_A, bytes([0x4B, 0x01, 0x07, 0xFD, 0xA1]))     # P = N, bit 5, C
        r = self.run_line('P')
        self.assertEqual(r.out, '\r\nA-4B X-01 Y-07 S-FD P-A1 Nv-bdizC')

    def test_show_all_the_flags(self):
        self.b.poke(REG_A, bytes([0, 0, 0, 0xFF, 0xFF]))
        self.assertTrue(self.run_line('P').out.endswith('P-FF NV-BDIZC'))
        self.b.poke(REG_P, b'\x20')
        self.assertTrue(self.run_line('P').out.endswith('P-20 nv-bdizc'))

    def test_r_shows_what_the_program_left(self):
        # lda #$12, ldx #$34, ldy #$56, sec, rts
        self.b.poke(0x0600, bytes([0xA9, 0x12, 0xA2, 0x34, 0xA0, 0x56, 0x38, 0x60]))
        r = self.run_line('600R')
        self.assertFalse(r.carry)
        self.assertIn('\r\nA-12 X-34 Y-56 S-', r.out)
        self.assertTrue(r.out.endswith(' P-21 nv-bdizC'), r.out)
        self.assertEqual(self.b.peek(REG_A, 3), b'\x12\x34\x56')

    def test_r_shows_the_flags_of_the_program(self):
        # sed, lda #0 (Z), sei, clc, rts: it leaves decimal mode on, and the monitor still prints the right digits
        self.b.poke(0x0600, bytes([0xF8, 0xA9, 0x00, 0x78, 0x18, 0x60]))
        out = self.run_line('600R').out
        self.assertTrue(out.endswith(' nv-bDIZc'), out)
        self.assertIn('A-00 ', out)
        self.b.poke(0x0600, bytes([0xB8, 0xA9, 0x80, 0x18, 0x60]))      # clv, lda #$80 (N), clc
        out = self.run_line('600R').out
        self.assertTrue(out.endswith(' Nv-bdizc'), out)
        self.assertEqual(self.run_line('400').out[:3], '\r\n0')        # and after a decimal mode program the monitor still works

    def test_the_stack_pointer_of_a_balanced_program(self):
        self.b.poke(0x0600, bytes([0x60]))                              # rts
        r = self.run_line('600R')
        # the stack pointer after the program returned to WozMon: the call here left $FB, COMMANDS and the run took 2 bytes each
        self.assertIn(' S-F9 ', r.out)
        self.assertEqual(self.b.peek(REG_SP)[0], 0xF9)

    def test_p_shows_them_again(self):
        self.b.poke(0x0600, bytes([0xA9, 0x77, 0x60]))
        self.run_line('600R')
        r = self.run_line('P')
        self.assertFalse(r.carry)
        self.assertTrue(r.out.startswith('\r\nA-77 X-'), r.out)

    def test_showing_the_registers_does_not_change_them(self):
        self.b.poke(REG_A, bytes([0x4B, 0x01, 0x07, 0xFD, 0xA1]))
        first = self.run_line('P').out
        self.assertEqual(self.b.peek(REG_A, 5), bytes([0x4B, 0x01, 0x07, 0xFD, 0xA1]))
        self.assertEqual(self.run_line('P').out, first)                  # and the second time it is the same

    def test_p_inside_a_line_is_not_a_hex_digit(self):
        self.b.poke(0x0400, b'\x5A')
        self.assertEqual(self.run_line('400').out, '\r\n0400: 5A')        # nothing changed for the numbers

    def test_a_load_destroys_the_registers(self):
        self.b.poke(0x0600, bytes([0xA9, 0x77, 0x60]))
        self.run_line('600R')
        self.b.call(IHEX_LOAD, typed=hex_stream(0x0700, bytes(8)))
        self.assertNotEqual(self.b.peek(REG_A)[0], 0x77)


class TestWozRunline(BoardTest):
    def run_line(self, text, at=0x0500):
        self.line_at(at, text)
        return self.b.call(WOZ_RUNLINE, a=at & 0xFF, x=at >> 8)

    def test_store_and_examine(self):
        r = self.run_line('400:11 22 33')
        self.assertFalse(r.carry)
        self.assertEqual(self.b.peek(0x0400, 3), b'\x11\x22\x33')
        r = self.run_line('400')
        self.assertEqual((r.carry, r.out), (False, '\r\n0400: 11'))
        r = self.run_line('400.402')
        self.assertEqual(r.out, '\r\n0400: 11 22 33')

    def test_block_examine_prints_16_bytes_per_line(self):
        self.b.poke(0x0400, bytes(range(32)))
        r = self.run_line('400.411')
        self.assertEqual(r.out, '\r\n0400: ' + ' '.join('%02X' % i for i in range(16)) + '\r\n0410: 10 11')

    def test_line_anywhere_in_memory(self):
        for at in (0x0500, 0x6A10, 0x1234, 0x0200):
            r = self.run_line('600:AB', at=at)
            self.assertFalse(r.carry, hex(at))
            self.assertEqual(self.b.peek(0x0600)[0], 0xAB)
            self.b.poke(0x0600, 0)

    def test_empty_line_is_done(self):
        for line in ('', '   '):
            r = self.run_line(line)
            self.assertEqual((r.carry, r.out), (False, ''))

    def test_bad_input_sets_carry(self):
        self.assertTrue(self.run_line('G').carry)
        self.assertTrue(self.run_line('400:11 G').carry)

    def test_run_command(self):
        self.b.poke(0x0600, bytes([0xA9, 0x77, 0x8D, 0x00, 0x07, 0x60]))       # lda #$77, sta $0700, rts
        r = self.run_line('600R')
        self.assertFalse(r.carry)
        self.assertEqual(self.b.peek(0x0700)[0], 0x77)

    def test_run_command_carry_is_not_the_programs(self):
        self.b.poke(0x0600, bytes([0x38, 0x60]))                # sec, rts: the program leaves the carry set
        self.assertFalse(self.run_line('600R').carry)

    def test_save_command(self):
        self.b.poke(0x0400, b'\x01\x02\x03')
        r = self.run_line('400.402S')
        self.assertFalse(r.carry)
        records, eof = hex_records(r.out)
        self.assertEqual((records, eof), ([(0x0400, b'\x01\x02\x03')], True))

    def test_save_command_leaves_nothing_to_copy(self):
        # WozMon's STL/STH and L/H are the bytes BIOS_IHEX_SAVE reads: START.END leaves them where the routine wants them
        self.b.poke(0x0400, b'\xAA\xBB\xCC\xDD')
        self.run_line('400.403')
        self.assertEqual(self.b.peek(IHEX_ADDR, 2), b'\x00\x04')           # STL/STH = START
        self.assertEqual(self.b.peek(IHEX_END, 2), b'\x03\x04')            # L/H = END
        r = self.run_line('400.403S')
        self.assertEqual(hex_records(r.out)[0], [(0x0400, b'\xAA\xBB\xCC\xDD')])

    def test_load_command(self):
        self.line_at(0x0500, 'L')
        r = self.b.call(WOZ_RUNLINE, a=0, x=5, typed=hex_stream(0x0600, b'\xDE\xAD'))
        self.assertFalse(r.carry)
        self.assertEqual(self.b.peek(0x0600, 2), b'\xDE\xAD')

    def test_load_command_with_a_checksum_error_sets_carry(self):
        self.line_at(0x0500, 'L')
        r = self.b.call(WOZ_RUNLINE, a=0, x=5, typed=hex_stream(0x0600, b'\xDE\xAD', bad_checksum=True))
        self.assertTrue(r.carry)
        self.assertIn('CKSUM ERR', r.out)

    def test_stack_is_balanced(self):
        for line in ('400:11', '600R', 'L', '400.402S', 'G'):
            self.b.restore()
            self.b.poke(0x0600, b'\x60')
            self.line_at(0x0500, line)
            r = self.b.call(WOZ_RUNLINE, a=0, x=5, typed=hex_stream(0x0700, b'\x00') if line == 'L' else b'')
            self.assertEqual(r.sp, 0xFD, line)


class TestBasicCommand(BoardTest):
    """The monitor I command starts BASIC. The command letters (R, L, S, I, K) are not hex digits, so they never clash with an address."""
    def run_line(self, text, at=0x0500):
        self.b.poke(at, text.encode('latin1') + b'\x00')
        return self.b.call(WOZ_RUNLINE, a=at & 0xFF, x=at >> 8)

    def test_i_starts_basic(self):
        out = self.b.send('I\r')
        self.assertIn('BYTES FREE', out)
        self.assertEqual(self.b.peek(BASIC_STARTED)[0], 1)

    def test_lowercase_i_starts_basic(self):
        self.assertIn('BYTES FREE', self.b.send('i\r'))

    def test_a_second_i_is_a_warm_start(self):
        self.b.send('I\r')
        self.b.send('10 PRINT 7\r')
        self.b.send('MONITOR\r')
        out = self.b.send('I\r')
        self.assertNotIn('BYTES FREE', out)                     # the warm start keeps the program
        self.assertIn(' 7 ', self.b.send('RUN\r'))

    def test_hex_digits_are_numbers_not_commands(self):
        self.b.poke(0xB000, b'\x5A')
        r = self.run_line('B000')
        self.assertEqual((r.carry, r.out), (False, '\r\nB000: 5A'))
        self.assertFalse(self.run_line('B000.B001').carry)
        self.assertIn('000B:', self.run_line('B').out)          # a lone B is the address $000B
        r = self.run_line('400:A9 B 60')
        self.assertFalse(r.carry)
        self.assertEqual(self.b.peek(0x0400, 3), b'\xA9\x0B\x60')

    def test_x_is_not_a_command_any_more(self):
        self.assertTrue(self.run_line('X').carry)
        self.assertIn('?', self.b.send('X\r'))


class TestBrkAndIrq(BoardTest):
    def test_default_brk_returns_after_the_padding_byte(self):
        # lda #1, brk, (padding byte), lda #2, sta $0700, rts
        self.b.poke(0x0600, bytes([0xA9, 0x01, 0x00, 0xEA, 0xA9, 0x02, 0x8D, 0x00, 0x07, 0x60]))
        self.b.run_code(0x0600)
        self.assertEqual(self.b.peek(0x0700)[0], 0x02)

    def test_brk_vector_is_set_by_the_reset(self):
        vec = self.b.word(BRK_VECTOR)
        self.assertGreaterEqual(vec, 0x8000)
        self.assertLess(vec, 0xCC00)

    def test_custom_brk_handler_gets_registers_and_stack(self):
        handler = bytes([0x8D, 0x10, 0x07, 0x8E, 0x11, 0x07, 0x8C, 0x12, 0x07,     # sta/stx/sty $0710..12
                         0xBA,                                                       # tsx
                         0xBD, 0x01, 0x01, 0x8D, 0x13, 0x07,                         # P  -> $0713
                         0xBD, 0x02, 0x01, 0x8D, 0x14, 0x07,                         # PCL -> $0714
                         0xBD, 0x03, 0x01, 0x8D, 0x15, 0x07,                         # PCH -> $0715
                         0x40])                                                      # rti
        self.b.poke(0x0620, handler)
        self.b.poke(BRK_VECTOR, bytes([0x20, 0x06]))
        # lda #$AA, ldx #$BB, ldy #$CC, brk, (padding), rts
        self.b.poke(0x0600, bytes([0xA9, 0xAA, 0xA2, 0xBB, 0xA0, 0xCC, 0x00, 0xEA, 0x60]))
        self.b.run_code(0x0600)
        self.assertEqual(self.b.peek(0x0710, 3), b'\xAA\xBB\xCC')
        self.assertEqual(self.b.peek(0x0713)[0] & 0x10, 0x10, 'the pushed P has the B flag')
        self.assertEqual(self.b.peek(0x0714, 2), b'\x08\x06', 'the return address is the BRK + 2')

    def test_timer_interrupt_counts_a_tock(self):
        self.b.poke(0x7F2D, 0x40)                               # VIA IFR: timer 1
        self.b.cpu.x, self.b.cpu.y, self.b.cpu.a = 0x12, 0x34, 0x56
        self.b.raise_irq()
        self.assertEqual(self.b.peek(TOCKS, 3), b'\x01\x00\x00')
        self.assertEqual((self.b.cpu.a, self.b.cpu.x, self.b.cpu.y), (0x56, 0x12, 0x34), 'registers kept')
        self.b.raise_irq()
        self.assertEqual(self.b.peek(TOCKS)[0], 2)

    def test_tocks_carry(self):
        self.b.poke(0x7F2D, 0x40)
        self.b.poke(TOCKS, b'\xFF\xFF\x00')
        self.b.raise_irq()
        self.assertEqual(self.b.peek(TOCKS, 3), b'\x00\x00\x01')

    def test_other_interrupt_is_ignored(self):
        self.b.poke(0x7F2D, 0x00)
        self.b.raise_irq()
        self.assertEqual(self.b.peek(TOCKS, 3), b'\x00\x00\x00')

    def test_get_tocks(self):
        self.b.poke(TOCKS, b'\x11\x22\x33')
        r = self.b.call(GET_TOCKS)
        self.assertEqual((r.a, r.x, r.y), (0x11, 0x22, 0x33))


class TestKrusader(BoardTest):
    def start(self):
        out = self.b.send('K\r')
        return out

    def test_cold_start_changes_only_the_first_source_byte(self):
        self.b.send('2000:AA BB CC\r400:11 22 33\r')
        before = self.b.peek(0x0280, 0x7E00 - 0x80)
        out = self.start()
        self.assertIn('KRUSADER', out)
        after = self.b.peek(0x0280, 0x7E00 - 0x80)
        diff = [0x0280 + i for i, (p, q) in enumerate(zip(before, after)) if p != q]
        self.assertEqual(diff, [0x2000])
        self.assertEqual(self.b.peek(0x2000, 3), b'\x00\xBB\xCC')

    def test_disassemble_code_made_elsewhere(self):
        self.b.send('400:A9 41 20 06 80 60\r')
        self.start()
        out = self.b.send('D $400\r ')
        self.assertIn('0400   A9 41       LDA   #$41', out)
        self.assertIn('0402   20 06 80    JSR   $8006', out)

    def enter(self, lines):
        return self.b.send('N\r' + ''.join(' ' + l + '\r' for l in lines) + ESC)

    def test_enter_assemble_run(self):
        self.start()
        self.enter(['LDA #$4B', 'JSR $8006', 'RTS'])
        self.assertIn('0300-0305', self.b.send('A\r'))
        self.assertIn('K', self.b.send('R $300\r'))

    def test_leave_and_come_back_keeps_the_source_and_the_code(self):
        self.start()
        self.enter(['LDA #$4B', 'JSR $8006', 'RTS'])
        self.b.send('A\r')
        code = self.b.peek(0x0300, 6)
        self.assertEqual(self.b.send('$\r').strip(), '$\r\n\\'.strip())
        out = self.b.send('K\r')
        self.assertNotIn('KRUSADER', out)                       # a warm start prints no banner
        listing = self.b.send('L\r')
        self.assertIn('000        LDA #$4B', listing)
        self.assertIn('002        RTS', listing)
        self.assertEqual(self.b.peek(0x0300, 6), code)

    def test_source_survives_a_visit_to_basic(self):
        self.start()
        self.enter(['LDA #$4B', 'RTS'])
        self.b.send('$\rI\r')
        self.b.send('PRINT 5*5\r')
        self.b.send('MONITOR\r')
        self.b.send('K\r')
        self.assertIn('000        LDA #$4B', self.b.send('L\r'))

    def test_save_and_open(self):
        self.start()
        self.enter(['LDA #$4B', 'JSR $8006', 'RTS'])
        rng = re.search(r'([0-9A-F]{4})-([0-9A-F]{4})', self.b.send('M\r'))
        self.assertEqual(rng.group(1), '2000')
        stream = self.b.send('S\r')
        records, eof = hex_records(stream)
        self.assertTrue(eof)
        self.assertEqual(records[0][0], 0x2000)
        self.assertEqual(records[0][0] + sum(len(d) for a, d in records) - 1, int(rng.group(2), 16))
        self.b.send('N\r' + ESC)
        self.assertNotIn('LDA', self.b.send('L\r'))
        out = self.b.send('O\r' + ''.join(l for l in stream.replace('\r\n', '\r').split('\r') if l.startswith(':')).replace(':', '\r:')[1:] + '\r')
        self.assertIn('OK', out)
        self.assertIn('002        RTS', self.b.send('L\r'))
        self.assertIn('0300-0305', self.b.send('A\r'))

    def test_help_lists_the_commands(self):
        self.start()
        out = self.b.send('H\r')
        for letter in 'NILXEMAVRD!$PSOH':
            self.assertRegex(out, r'(^|\n)%s ' % re.escape(letter), letter)

    def test_unknown_command(self):
        self.start()
        self.assertIn('ERR: SYN', self.b.send('Q\r'))

    def test_brk_enters_the_mini_monitor_and_r_resumes(self):
        self.start()
        self.enter(['LDA #$4B', 'BRK', 'LDA #$21', 'JSR $8006', 'RTS'])
        self.b.send('A\r')
        out = self.b.send('R $300\r')
        self.assertIn('A-4B', out)                              # the register line of the mini-monitor
        self.assertIn('FF00: 4C', self.b.send('!FF00\r'))       # the mini-monitor runs a WozMon line too
        out = self.b.send('R')                                  # resume: lda #$21, jsr $8006 prints '!'
        self.assertIn('!', out)
        self.assertTrue(out.rstrip().endswith('?'), out)        # and back in the shell

    def test_bang_runs_a_monitor_line(self):
        self.start()
        out = self.b.send('!\r')
        out += self.b.send('FF00\r')
        self.assertIn('FF00: 4C', out)

    def test_k_makes_the_x_command_cold_start_basic(self):
        self.b.send('I\r')
        self.assertEqual(self.b.peek(BASIC_STARTED)[0], 1)
        self.b.send('MONITOR\r')
        self.b.send('K\r')
        self.assertEqual(self.b.peek(BASIC_STARTED)[0], 0)
        out = self.b.send('$\rI\r')
        self.assertIn('BYTES FREE', out)                        # the BASIC banner: a cold start


class TestBasicLoadSave(BoardTest):
    def basic(self):
        self.b.send('I\r')

    def test_save_new_load_list_run(self):
        self.basic()
        self.b.send('10 PRINT "HI"\r20 FOR I=1 TO 3:PRINT I:NEXT\r30 A=7\r')
        listing = self.b.send('LIST\r')
        stream = self.b.send('SAVE\r')
        records, eof = hex_records(stream)
        self.assertTrue(eof)
        self.assertEqual(records[0][0], 0x0401)
        self.assertEqual(self.b.send('NEW\r').count('READY.'), 1)
        self.assertNotIn('PRINT', self.b.send('LIST\r'))
        out = self.b.send('LOAD\r' + ''.join(l + '\r' for l in stream.replace('\r', '\n').split('\n') if l.startswith(':')))
        self.assertIn('OK', out)
        self.assertTrue(out.rstrip().endswith('READY.'))
        self.assertEqual(self.b.send('LIST\r'), listing)
        run = self.b.send('RUN\r')
        self.assertIn('HI', run)
        self.assertIn(' 3 ', run)
        self.assertIn(' 7 ', self.b.send('PRINT A\r'))

    def test_a_loaded_program_can_be_edited(self):
        self.basic()
        self.b.send('10 PRINT 1\r20 PRINT 2\r')
        stream = self.b.send('SAVE\r')
        self.b.send('NEW\r')
        self.b.send('LOAD\r' + ''.join(l + '\r' for l in stream.replace('\r', '\n').split('\n') if l.startswith(':')))
        self.b.send('15 PRINT 9\r')
        lst = self.b.send('LIST\r')
        self.assertLess(lst.index('10 PRINT 1'), lst.index('15 PRINT 9'))
        self.assertLess(lst.index('15 PRINT 9'), lst.index('20 PRINT 2'))

    def test_ctrl_c_stops_a_running_program(self):
        self.basic()
        self.b.send('10 GOTO 10\r')
        out = self.b.send('RUN\r\x03')                        # BASIC polls the keyboard between statements
        self.assertIn('BREAK', out)
        self.assertTrue(out.rstrip().endswith('READY.'))

    def test_a_key_that_is_not_ctrl_c_is_ignored_while_running(self):
        self.basic()
        self.b.send('10 FOR I=1 TO 50:NEXT:PRINT \"DONE\"\r')
        out = self.b.send('RUN\rabc')
        self.assertIn('DONE', out)

    def test_save_of_an_empty_program(self):
        self.basic()
        self.b.send('NEW\r')
        records, eof = hex_records(self.b.send('SAVE\r'))
        self.assertEqual((records, eof), ([(0x0401, b'\x00\x00')], True))

    def test_bad_checksum_clears_the_program_and_basic_keeps_working(self):
        self.basic()
        self.b.send('10 PRINT "HI"\r')
        # a file with many records and a bad first one: the rest of it must not reach BASIC as input
        out = self.b.send('LOAD\r' + hex_stream(0x0401, bytes(range(1, 80)), bad_checksum=True), quiet=40000)
        self.assertIn('CKSUM ERR', out)
        self.assertNotIn('SYNTAX', out)
        self.assertTrue(out.rstrip().endswith('READY.'))
        self.assertIn(' 2 ', self.b.send('PRINT 1+1\r'))
        self.assertNotIn('PRINT', self.b.send('LIST\r'))


if __name__ == '__main__':
    unittest.main(verbosity=2 if '-v' in sys.argv else 1, argv=[a for a in sys.argv if a != '-v'])
