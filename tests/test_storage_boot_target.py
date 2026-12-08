import importlib.util
from pathlib import Path
import unittest
spec=importlib.util.spec_from_file_location('bcb',Path(__file__).resolve().parents[1]/'scripts/mrr-set-boot-target.py')
bcb=importlib.util.module_from_spec(spec);spec.loader.exec_module(bcb)

class BootTargetTests(unittest.TestCase):
    def test_supported_transitions_preserve_rest(self):
        payload=bytes(range(256))*(bcb.SIZE//256)
        for old in (b'',b'boot-recovery',b'boot-erecovery'):
            before=old.ljust(32,b'\0')+payload[32:]
            for target in ('linux','harmonyos'):
                command=bcb.command_for(before,target)
                self.assertEqual(len(command),32)
                self.assertEqual((command+before[32:])[32:],payload[32:])
                self.assertEqual(command.rstrip(b'\0'),b'boot-recovery' if target=='linux' else b'')
    def test_unknown_operation_refused(self):
        for old in (b'boot-fastboot',b'boot-update',b'wipe-data'):
            with self.assertRaises(ValueError):bcb.command_for(old.ljust(bcb.SIZE,b'\0'),'harmonyos')
    def test_wrong_size_and_target_refused(self):
        for data,target in [(bytes(bcb.SIZE-1),'linux'),(bytes(bcb.SIZE+1),'harmonyos'),(bytes(bcb.SIZE),'invalid')]:
            with self.assertRaises(ValueError):bcb.command_for(data,target)

if __name__=='__main__':unittest.main(verbosity=2)
