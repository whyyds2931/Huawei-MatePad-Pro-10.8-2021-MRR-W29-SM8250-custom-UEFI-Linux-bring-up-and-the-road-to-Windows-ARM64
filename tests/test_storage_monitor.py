"""Exercise queue policy without executing a storage command or reboot."""
import json
from pathlib import Path
import runpy
import subprocess
import tempfile
import types
import unittest
from unittest.mock import patch

SCRIPT=Path(__file__).resolve().parents[1]/'scripts/mrr-storage-monitor.py'
GIB=1024**3

class MonitorTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.config=Path(self.tmp.name)/'mode'
        self.runtime=Path(self.tmp.name)/'monitor.json'
        self.config.write_text('next-boot\n')
        self.state=dict(root_matches=True,root_used_percent=86,root_available=GIB,
                        phase='COMMITTED',length=20*GIB,target=20*GIB)
        self.calls=[]
        self.plan_rc=0
        self.status_rc=0

    def run_monitor(self):
        def path(name):
            return {'/etc/mrr-storage-mode':self.config,
                    '/run/mrr-storage/monitor.json':self.runtime}[name]
        def run(args,**kwargs):
            self.calls.append(args)
            if args[0]=='runuser':return subprocess.CompletedProcess(args,0)
            self.assertEqual(args[0],'/usr/local/sbin/mrr-storagectl')
            command=args[1]
            self.assertIn(command,('status','plan','request'))
            if command=='status':return subprocess.CompletedProcess(args,self.status_rc,json.dumps(self.state),'test unavailable' if self.status_rc else '')
            if command=='plan':return subprocess.CompletedProcess(args,self.plan_rc,'{}','')
            self.assertEqual(args[2],str(24*GIB))
            self.state['phase']='REQUESTED';self.state['target']=24*GIB
            return subprocess.CompletedProcess(args,0,'{}','')
        with patch('pathlib.Path',side_effect=path),patch('subprocess.run',side_effect=run),patch('pwd.getpwnam',return_value=types.SimpleNamespace(pw_uid=1000)):
            runpy.run_path(str(SCRIPT),run_name='__main__')

    def requests(self):return [c for c in self.calls if len(c)>1 and c[1]=='request']

    def test_three_low_samples_queue_once_without_reboot(self):
        for _ in range(2):self.run_monitor()
        self.assertEqual(self.requests(),[])
        self.run_monitor();self.run_monitor()
        self.assertEqual(len(self.requests()),1)

    def test_healthy_sample_resets_count(self):
        self.run_monitor();self.run_monitor()
        self.state.update(root_used_percent=62,root_available=7*GIB)
        self.run_monitor()
        self.state.update(root_used_percent=86,root_available=GIB)
        self.run_monitor();self.run_monitor()
        self.assertEqual(self.requests(),[])

    def test_notify_and_budget_failure_do_not_queue(self):
        self.config.write_text('notify\n')
        for _ in range(3):self.run_monitor()
        self.assertEqual(self.requests(),[])
        self.config.write_text('next-boot\n');self.plan_rc=10
        self.run_monitor()
        self.assertEqual(self.requests(),[])

    def test_missing_or_wrong_root_does_not_queue(self):
        self.status_rc=20
        with self.assertRaises(SystemExit):self.run_monitor()
        self.status_rc=0;self.state['root_matches']=False
        with self.assertRaises(SystemExit):self.run_monitor()
        self.assertEqual(self.requests(),[])

    def test_interrupted_transaction_never_queues(self):
        self.state['phase']='RESIZING'
        for _ in range(4):self.run_monitor()
        self.assertEqual(self.requests(),[])

if __name__=='__main__':unittest.main(verbosity=2)
