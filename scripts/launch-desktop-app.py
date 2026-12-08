#!/usr/bin/env python3
"""Inside the desktop chroot, launch an app on the existing mrr Xfce session."""
import os
from pathlib import Path
import pwd
import sys

if len(sys.argv) < 2:
    raise SystemExit('usage: launch-desktop-app.py PROGRAM [ARG ...]')
user = pwd.getpwnam('mrr')
selected = None
for process in Path('/proc').iterdir():
    if not process.name.isdigit():
        continue
    try:
        if process.stat().st_uid != user.pw_uid:
            continue
        command = (process/'comm').read_text().strip()
        if command != 'xfce4-session':
            continue
        values = dict(entry.split(b'=', 1) for entry in (process/'environ').read_bytes().split(b'\0') if b'=' in entry)
        selected = {key: os.fsdecode(values[key.encode()]) for key in
                    ('DISPLAY', 'XAUTHORITY', 'DBUS_SESSION_BUS_ADDRESS', 'XDG_RUNTIME_DIR') if key.encode() in values}
        break
    except (FileNotFoundError, PermissionError, ProcessLookupError):
        continue
if not selected or not selected.get('DBUS_SESSION_BUS_ADDRESS'):
    raise SystemExit('Existing mrr Xfce session not found')
env = dict(os.environ, **selected, HOME=user.pw_dir, USER='mrr', LOGNAME='mrr')
if os.geteuid() == 0:
    os.initgroups('mrr', user.pw_gid)
    os.setgid(user.pw_gid)
    os.setuid(user.pw_uid)
os.chdir(user.pw_dir)
os.execvpe(sys.argv[1], sys.argv[1:], env)
