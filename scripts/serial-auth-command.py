#!/usr/bin/env python3
"""Authenticate if necessary and execute once, in a single COM connection."""
import argparse, re, secrets, time
from pathlib import Path
import serial

p=argparse.ArgumentParser()
p.add_argument('--port',default='COM27')
p.add_argument('--command',required=True)
p.add_argument('--output',required=True)
p.add_argument('--timeout',type=float,default=20)
a=p.parse_args()
if hasattr(__import__('sys').stdout,'reconfigure'):
    __import__('sys').stdout.reconfigure(errors='replace')
log=bytearray()
with serial.Serial(a.port,115200,timeout=.2,write_timeout=3) as port:
    def read_until(pattern, seconds):
        data=bytearray(); end=time.monotonic()+seconds
        while time.monotonic()<end:
            b=port.read(max(1,min(port.in_waiting,65536)))
            data.extend(b); log.extend(b)
            if re.search(pattern,data): return bytes(data)
        raise RuntimeError('Serial prompt timeout; command NOT retried')
    port.write(b'\r')
    prompt=read_until(rb'(?:login:|Password:|\]# |root@[^\r\n]*# )',10)
    if b'login:' in prompt:
        port.write(b'root\r')
        read_until(rb'Password:',8)
        port.write(b'mrr\r')
        read_until(rb'(?:\]# |root@[^\r\n]*# )',10)
    elif b'Password:' in prompt:
        raise RuntimeError('Unidentified existing password prompt; refusing to submit a command')
    tag=secrets.token_hex(6)
    start='AUTH_BEGIN_'+tag; end='AUTH_END_'+tag
    cmd=f"stty clocal -hupcl -echo -onlcr; printf '\\n{start}\\n'; ( {a.command} ); rc=$?; printf '\\n{end}:%s\\n' \"$rc\"; stty echo onlcr\r"
    port.write(cmd.encode('ascii'))
    result=read_until(end.encode()+rb':\d+\r?\n',a.timeout).replace(b'\r\n',b'\n')
    match=re.search(end.encode()+rb':(\d+)\n',result)
    begin=result.find((start+'\n').encode())
    if begin<0: raise RuntimeError('Missing start marker')
    payload=result[begin+len(start)+1:match.start()]
    dest=Path(a.output); dest.parent.mkdir(exist_ok=True,parents=True)
    dest.write_bytes(payload)
    dest.with_suffix(dest.suffix+'.raw').write_bytes(log)
    print(payload.decode('utf-8','replace'))
    raise SystemExit(int(match[1]))
