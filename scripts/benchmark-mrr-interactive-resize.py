#!/usr/bin/env python3
"""Exercise KWin interactive resizing with a temporary uinput pointer.

Run as root on the tablet. Restores window geometry and destroys virtual input.
Geometry/buffer signals are progress observations, not physical display FPS.
"""
import argparse, fcntl, json, math, os, pathlib, struct, subprocess, time, uuid

p = argparse.ArgumentParser()
p.add_argument('--pid', type=int, required=True)
p.add_argument('--label', required=True)
a = p.parse_args()
uid = int(subprocess.check_output(['id', '-u', 'mrr']))
env = ['runuser', '-u', 'mrr', '--', 'env', f'XDG_RUNTIME_DIR=/run/user/{uid}',
       f'DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{uid}/bus']
def dbus(*args):
    return subprocess.check_output(env + ['qdbus6', 'org.kde.KWin'] + list(args), text=True).strip()
tag = 'MRRINTER_' + uuid.uuid4().hex[:10]
js = r'''
var target=null, oldActive=workspace.activeWindow, oldGeometry=null;
var ws=workspace.windowList(), started=0, changes=[], buffers=[], steps=[], finished=0;
var settle=new QTimer(), cleanupTimer=new QTimer(), guard=new QTimer();
for(var i=0;i<ws.length;i++) if(ws[i].pid===PID && ws[i].normalWindow && !ws[i].minimized) target=ws[i];
function record(arr) { if(started && !finished) arr.push(Date.now()-started); }
function restore() {
 if(oldGeometry) target.frameGeometry=oldGeometry;
 workspace.activeWindow=oldActive;
 print(TAG+' RESTORED');
}
if(target) {
 oldGeometry=target.frameGeometry;
 workspace.activeWindow=target;
 target.frameGeometry={x:120,y:90,width:850,height:500};
 target.interactiveMoveResizeStarted.connect(function(){started=Date.now();print(TAG+' START');});
 target.interactiveMoveResizeStepped.connect(function(){record(steps);});
 target.frameGeometryChanged.connect(function(){record(changes);});
 target.bufferGeometryChanged.connect(function(){record(buffers);});
 target.interactiveMoveResizeFinished.connect(function(){
  if(!started||finished)return; finished=Date.now();
  print(TAG+' RESULT '+JSON.stringify({elapsed:finished-started,changes:changes,buffers:buffers,steps:steps,geometry:target.frameGeometry}));
  cleanupTimer.interval=300;cleanupTimer.singleShot=true;cleanupTimer.timeout.connect(restore);cleanupTimer.start();
 });
 settle.interval=800;settle.singleShot=true;
 settle.timeout.connect(function(){workspace.slotWindowResize();});settle.start();
} else {print(TAG+' ERROR target missing');}
'''
script = pathlib.Path('/tmp/' + tag + '.js')
script.write_text(f'var TAG={json.dumps(tag)},PID={a.pid};\n' + js)
script.chmod(0o644)
fd = os.open('/dev/uinput', os.O_WRONLY | os.O_NONBLOCK)
sid = None
def event(kind, code, value):
    os.write(fd, struct.pack('llHHi', 0, 0, kind, code, value))
def sync(): event(0, 0, 0)
def key(code):
    event(1, code, 1); sync(); time.sleep(.025); event(1, code, 0); sync()
def logs():
    out = subprocess.check_output(['journalctl','-b','_COMM=kwin_wayland','-n','150','--no-pager','-o','cat'],text=True)
    return [line for line in out.splitlines() if tag in line]
try:
    for kind in (1,2): fcntl.ioctl(fd,0x40045564,kind)
    for code in (1,28,272): fcntl.ioctl(fd,0x40045565,code)
    for code in (0,1): fcntl.ioctl(fd,0x40045566,code)
    setup=struct.pack('80sHHHHI',b'MRR temporary resize diagnostic',3,0x1234,0x5678,1,0)+bytes(1024)
    os.write(fd,setup); fcntl.ioctl(fd,0x5501)
    time.sleep(.8)
    subprocess.run(env+['qdbus6','org.freedesktop.ScreenSaver','/ScreenSaver','SimulateUserActivity'],check=True)
    subprocess.run(env+['env','WAYLAND_DISPLAY=wayland-1','kscreen-doctor','--dpms','on'],check=True,stdout=subprocess.DEVNULL)
    sid=dbus('/Scripting','loadScript',str(script),tag)
    dbus('/Scripting/Script'+sid,'run')
    for _ in range(30):
        time.sleep(.1)
        if any(' START' in l for l in logs()): break
    else: raise RuntimeError('Interactive resize did not start: '+str(logs()))
    start=time.monotonic(); last=0
    for n in range(241):
        position=round(160*math.sin(n/240*2*math.pi))
        delta=position-last; last=position
        event(2,0,delta);event(2,1,delta);sync()
        time.sleep(max(0,start+(n+1)/60-time.monotonic()))
    key(28)
    for _ in range(30):
        time.sleep(.1)
        if any(' RESTORED' in l for l in logs()): break
    lines=logs();result={'label':a.label,'pid':a.pid,'log':lines}
    for line in lines:
        if ' RESULT ' in line: result['result']=json.loads(line.split(' RESULT ',1)[1])
    pathlib.Path('/tmp/interactive-'+a.label+'.json').write_text(json.dumps(result,indent=2))
    if 'result' not in result: raise RuntimeError('No completion: '+str(lines))
    r=result['result']; summary={k:r[k] for k in ('elapsed','geometry')}
    for name in ('changes','buffers','steps'):
        ts=r[name]; dt=sorted(y-x for x,y in zip(ts,ts[1:]))
        summary[name]={'count':len(ts),'p95_ms':dt[int(len(dt)*.95)] if dt else None,'max_ms':max(dt) if dt else None}
    print(json.dumps({'label':a.label,**summary},indent=2))
finally:
    if sid is not None:
        if not any(' RESULT ' in l for l in logs()): key(1);time.sleep(.5)
        dbus('/Scripting','unloadScript',tag)
    fcntl.ioctl(fd,0x5502);os.close(fd);script.unlink(missing_ok=True)
