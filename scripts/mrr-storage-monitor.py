#!/usr/bin/python3
"""Queue next-boot growth only; never reboot, fsck or grow the live filesystem."""
import json
import os
from pathlib import Path
import subprocess

CTL = '/usr/local/sbin/mrr-storagectl'
CONFIG = Path('/etc/mrr-storage-mode')
RUNTIME = Path('/run/mrr-storage/monitor.json')
mode = CONFIG.read_text().strip() if CONFIG.exists() else 'notify'
if mode not in ('off', 'notify', 'next-boot'):
    raise SystemExit('Invalid storage mode; expected off, notify or next-boot')
if mode == 'off':
    raise SystemExit(0)
result = subprocess.run([CTL, 'status'], capture_output=True, text=True)
if result.returncode:
    raise SystemExit('Storage status unavailable; no request generated: ' + result.stderr)
s = json.loads(result.stdout)
if not s['root_matches']:
    raise SystemExit('Managed image is not the running root; no request generated')
previous = json.loads(RUNTIME.read_text()) if RUNTIME.exists() else {}
low = s['root_used_percent'] >= 85 or s['root_available'] < 2 * 1024**3
count = previous.get('count', 0) + 1 if low else 0
message = ''
if s['phase'] not in ('NONE', 'COMMITTED', 'CANCELLED', 'REQUESTED'):
    message = '存储维护需要检查：' + s['phase'] + '，不会自动重试。'
elif s['phase'] == 'REQUESTED':
    message = f'已安排下次启动 Linux 时扩至 {s["target"] // 1024**3} GiB。'
elif count >= 3:
    target = s['length'] + 4 * 1024**3
    plan = subprocess.run([CTL, 'plan', str(target)], capture_output=True, text=True)
    if plan.returncode:
        message = 'Linux 空间不足；共享空间预算或容量上限不允许继续扩容。'
    elif mode == 'next-boot':
        request = subprocess.run([CTL, 'request', str(target)], capture_output=True, text=True)
        if request.returncode:
            raise SystemExit('Could not queue growth: ' + request.stderr)
        message = f'已安排下次启动 Linux 时扩至 {target // 1024**3} GiB。'
    else:
        message = f'Linux 空间不足，可申请下次启动扩至 {target // 1024**3} GiB。'
elif s['phase']=='COMMITTED' and s['length']==s['target']:
    message = f'扩容已完成，Linux 当前容量 {s["length"] // 1024**3} GiB。'
RUNTIME.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
temp = RUNTIME.with_suffix('.tmp')
temp.write_text(json.dumps({'count':count, 'message':message}) + '\n')
os.replace(temp, RUNTIME)
if message and message != previous.get('message'):
    print(message, flush=True)
    import pwd
    user = pwd.getpwnam('mrr')
    subprocess.run(['runuser', '-u', 'mrr', '--', 'env',
                    f'XDG_RUNTIME_DIR=/run/user/{user.pw_uid}',
                    f'DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{user.pw_uid}/bus',
                    'notify-send', 'Linux 存储', message], check=False)
