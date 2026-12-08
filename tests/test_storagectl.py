"""Exercise real ext4 growth/data retention and interrupted transaction recovery.

Run on Linux as root for loop and namespace visibility. All fixtures are temporary;
the TEST binary requires an explicit fixture root and is never a deployable artifact.
"""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[1] / 'scripts/mrr-storagectl.c'
UUID = '2c7d9e14-8b6a-4f3d-9a51-0e5c7b1d3f60'
SIZE = 64 * 1024**2
TARGET = 96 * 1024**2


class StorageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.build = tempfile.TemporaryDirectory(prefix='mrr-storage-build-')
        cls.bin = Path(cls.build.name) / 'storage-test'
        subprocess.run(['gcc', '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror',
                        '-DMRR_STORAGE_TEST', str(SOURCE), '-o', str(cls.bin)], check=True)
        cls.seed = Path(cls.build.name) / 'seed.img'
        with cls.seed.open('wb') as f:
            f.truncate(SIZE)
        subprocess.run(['mkfs.ext4', '-q', '-F', '-U', UUID, '-L', 'ARCHROOT', str(cls.seed)], check=True)
        cls.sentinel = Path(cls.build.name) / 'sentinel'
        cls.sentinel.write_bytes(os.urandom(128 * 1024))
        subprocess.run(['debugfs', '-w', '-R', f'write {cls.sentinel} /sentinel', str(cls.seed)],
                       check=True, capture_output=True)
        cls.hash = hashlib.sha256(cls.sentinel.read_bytes()).hexdigest()

    @classmethod
    def tearDownClass(cls):
        cls.build.cleanup()

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='mrr-storage-case-')
        self.root = Path(self.temp.name)
        self.directory = self.root / 'mrr-linux'
        self.directory.mkdir()
        self.img = self.directory / 'arch-root.img'
        subprocess.run(['cp', '--sparse=always', str(self.seed), str(self.img)], check=True)
        self.state = self.directory / 'storage-state-v1'
        self.env = os.environ | {'MRR_TEST_AVAILABLE': str(8 * 1024**3),
                                 'MRR_TEST_RESERVE': str(SIZE), 'MRR_TEST_HEADROOM': str(SIZE)}

    def tearDown(self):
        self.temp.cleanup()

    def call(self, command, target=None, rc=0, env=None):
        args = [str(self.bin), command, '--root', str(self.root)]
        if target is not None:
            args.append(str(target))
        r = subprocess.run(args, env=self.env | (env or {}), text=True, capture_output=True)
        self.assertEqual(r.returncode, rc, r.stdout + r.stderr)
        return r

    def status(self):
        return json.loads(self.call('status').stdout)

    def verify_data(self):
        result = self.root / 'read-back'
        subprocess.run(['debugfs', '-R', f'dump /sentinel {result}', str(self.img)],
                       check=True, capture_output=True)
        self.assertEqual(hashlib.sha256(result.read_bytes()).hexdigest(), self.hash)
        subprocess.run(['e2fsck', '-fn', str(self.img)], check=True, capture_output=True)

    def test_plan_really_readonly(self):
        before = self.img.read_bytes()
        self.call('plan', TARGET)
        self.assertFalse(self.state.exists())
        self.assertEqual(self.img.read_bytes(), before)

    def test_growth_retains_contents_and_is_idempotent(self):
        self.call('request', TARGET)
        seq = self.status()['sequence']
        self.call('request', TARGET)
        self.assertEqual(self.status()['sequence'], seq)
        self.call('apply')
        s = self.status()
        self.assertEqual((s['length'], s['ext4_bytes'], s['phase']), (TARGET, TARGET, 'COMMITTED'))
        self.call('apply')
        self.assertEqual(self.status()['sequence'], s['sequence'])
        self.verify_data()

    def test_budget_exact_boundary(self):
        need = TARGET + 2 * SIZE
        self.call('plan', TARGET, env={'MRR_TEST_AVAILABLE': str(need)})
        self.call('plan', TARGET, rc=10, env={'MRR_TEST_AVAILABLE': str(need - 1)})

    def test_consistent_backup_before_growth(self):
        self.call('request-backup', TARGET)
        self.call('apply')
        backups=list(self.state.glob('root-before-*.img'))
        self.assertEqual(len(backups),1)
        self.assertEqual(backups[0].stat().st_size,SIZE)
        subprocess.run(['e2fsck','-fn',str(backups[0])],check=True,capture_output=True)
        result=self.root/'backup-sentinel'
        subprocess.run(['debugfs','-R',f'dump /sentinel {result}',str(backups[0])],check=True,capture_output=True)
        self.assertEqual(hashlib.sha256(result.read_bytes()).hexdigest(),self.hash)
        self.verify_data()

    def test_backup_budget_includes_copy(self):
        self.call('request-backup',TARGET,rc=20,env={'MRR_TEST_AVAILABLE':str(TARGET+3*SIZE-1)})
        self.assertEqual(self.img.stat().st_size,SIZE)

    def test_shrink_cap_alignment(self):
        for size in (SIZE, SIZE - 4096, 49 * 1024**3, TARGET + 1):
            self.call('request', size, rc=20)
        self.assertEqual(self.img.stat().st_size, SIZE)

    def test_stale_inode_same_uuid_rejected(self):
        self.call('request', TARGET)
        replacement = self.directory / 'replacement'
        shutil.copy2(self.seed, replacement)
        replacement.replace(self.img)
        self.call('apply', rc=20)
        self.assertEqual(self.img.stat().st_size, SIZE)

    def test_symlink_hardlink_wrong_uuid_rejected(self):
        original = self.directory / 'original'
        self.img.rename(original)
        self.img.symlink_to(original)
        self.call('plan', TARGET, rc=20)
        self.img.unlink()
        os.link(original, self.img)
        self.call('plan', TARGET, rc=20)
        original.unlink()
        subprocess.run(['tune2fs', '-U', 'random', str(self.img)], check=True, capture_output=True)
        self.call('request', TARGET, rc=20)

    def test_corrupt_journal_never_falls_back_to_older_generation(self):
        self.call('request', TARGET)
        self.call('cancel')
        newest = self.state / 'journal.0'
        data = bytearray(newest.read_bytes())
        data[50] ^= 1
        newest.write_bytes(data)
        self.call('apply', rc=20)

    def test_space_and_power_defer_without_modification(self):
        self.call('request', TARGET)
        before = hashlib.sha256(self.img.read_bytes()).hexdigest()
        self.call('apply', rc=10, env={'MRR_TEST_LOW_POWER': '1'})
        self.call('apply', rc=10, env={'MRR_TEST_AVAILABLE': '0'})
        self.assertEqual(self.status()['phase'], 'REQUESTED')
        self.assertEqual(hashlib.sha256(self.img.read_bytes()).hexdigest(), before)

    def test_cancel_and_lock(self):
        self.call('request', TARGET)
        with (self.state / 'manager.lock').open('r+') as f:
            fcntl.flock(f, fcntl.LOCK_EX)
            self.call('cancel', rc=20)
        self.call('cancel')
        self.assertEqual(self.status()['phase'], 'CANCELLED')
        self.call('apply')

    def test_interrupt_each_pre_resize_stage_requires_explicit_recovery(self):
        for phase in ('CHECKING', 'PREPARED', 'EXTENDING', 'after-truncate', 'FILE_EXTENDED'):
            with self.subTest(phase=phase):
                # Independent fixture and journal for every fault.
                shutil.rmtree(self.state, ignore_errors=True)
                shutil.copyfile(self.seed, self.img)
                self.call('request', TARGET)
                self.call('apply', rc=99, env={'MRR_STORAGE_FAIL_AT': phase})
                self.call('apply', rc=20)
                self.call('recover')
                self.assertEqual(self.status()['ext4_bytes'], TARGET)
                self.verify_data()

    def test_resize_intent_without_resize_is_not_retried(self):
        self.call('request', TARGET)
        self.call('apply', rc=99, env={'MRR_STORAGE_FAIL_AT': 'RESIZING'})
        self.call('apply', rc=20)
        self.call('recover', rc=20)
        self.assertEqual(self.status()['ext4_bytes'], SIZE)
        self.assertEqual(self.img.stat().st_size, TARGET)

    def test_completed_resize_missing_commit_can_be_verified(self):
        self.call('request', TARGET)
        self.call('apply', rc=99, env={'MRR_STORAGE_FAIL_AT': 'after-resize'})
        self.call('apply', rc=20)
        self.call('recover')
        self.assertEqual(self.status()['phase'], 'COMMITTED')
        self.verify_data()

    def test_final_verification_is_idempotent(self):
        self.call('request', TARGET)
        self.call('apply', rc=99, env={'MRR_STORAGE_FAIL_AT': 'VERIFYING'})
        self.call('apply')
        self.verify_data()

    def test_attached_image_refused(self):
        loop = subprocess.check_output(['losetup', '--find', '--show', str(self.img)], text=True).strip()
        try:
            self.call('request', TARGET)
            self.call('apply', rc=20)
        finally:
            subprocess.run(['losetup', '-d', loop], check=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
