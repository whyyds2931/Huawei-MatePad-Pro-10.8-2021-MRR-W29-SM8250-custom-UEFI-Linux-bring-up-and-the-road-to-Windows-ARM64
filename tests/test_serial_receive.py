"""Linux PTY integration tests for the real RAM-only raw receiver binary."""
import os
from pathlib import Path
import pty
import secrets
import select
import struct
import subprocess
import unittest
import zlib


class ReceiverTest(unittest.TestCase):
    def setUp(self):
        self.path = Path('/run/mrr-upload-' + secrets.token_hex(8))
        self.master, self.slave = pty.openpty()
        self.process = None

    def tearDown(self):
        if self.process and self.process.poll() is None:
            self.process.terminate()
            self.process.wait(timeout=5)
        os.close(self.master)
        os.close(self.slave)
        self.path.unlink(missing_ok=True)

    def start(self, size):
        self.process = subprocess.Popen(
            [os.environ['MRR_RECEIVER'], str(self.path), str(size)],
            stdin=self.slave, stdout=self.slave, stderr=self.slave)

    def line(self):
        result = b''
        while not result.endswith(b'\n'):
            if not select.select([self.master], [], [], 5)[0]:
                self.fail('receiver timed out')
            result += os.read(self.master, 1)
        return result.strip()

    def send(self, data):
        while data:
            count = os.write(self.master, data)
            data = data[count:]

    def test_binary_roundtrip(self):
        data = bytes(range(256)) * 4097  # Includes NUL, CR, LF and terminal signals.
        self.start(len(data))
        self.assertEqual(self.line(), b'MRR_RAW_READY')
        for seq, offset in enumerate(range(0, len(data), 65536)):
            chunk = data[offset:offset + 65536]
            self.send(struct.pack('!III', seq, len(chunk), zlib.crc32(chunk)) + chunk)
            self.assertEqual(self.line(), f'ACK {seq}'.encode())
        self.assertEqual(self.process.wait(timeout=5), 0)
        self.assertEqual(self.path.read_bytes(), data)

    def test_corrupt_frame_removed(self):
        self.start(4)
        self.assertEqual(self.line(), b'MRR_RAW_READY')
        self.send(struct.pack('!III', 0, 4, 0) + b'test')
        self.assertNotEqual(self.process.wait(timeout=5), 0)
        self.assertFalse(self.path.exists())

    def test_out_of_order_removed(self):
        self.start(4)
        self.assertEqual(self.line(), b'MRR_RAW_READY')
        self.send(struct.pack('!III', 1, 4, zlib.crc32(b'test')))
        self.assertNotEqual(self.process.wait(timeout=5), 0)
        self.assertFalse(self.path.exists())

    def test_no_overwrite(self):
        self.path.write_bytes(b'keep')
        self.start(4)
        self.assertNotEqual(self.process.wait(timeout=5), 0)
        self.assertEqual(self.path.read_bytes(), b'keep')

    def test_interruption_restores_terminal_and_removes_file(self):
        import termios
        before = termios.tcgetattr(self.slave)
        self.start(4)
        self.assertEqual(self.line(), b'MRR_RAW_READY')
        self.process.terminate()
        self.assertNotEqual(self.process.wait(timeout=5), 0)
        self.assertEqual(termios.tcgetattr(self.slave), before)
        self.assertFalse(self.path.exists())


if __name__ == '__main__':
    unittest.main()
