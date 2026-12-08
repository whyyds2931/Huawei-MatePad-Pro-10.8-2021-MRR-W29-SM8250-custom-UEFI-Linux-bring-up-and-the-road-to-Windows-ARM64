#!/usr/bin/env python3
"""Measure application geometry updates, KWin timer delivery and CPU over SSH.

Run as root in the live MRR system with its unlocked desktop visible. This moves
and resizes one app window, restores its geometry/activation, and writes
/tmp/lag-LABEL.json. Geometry changes are not a presented-frame counter.
"""
import argparse, json, os, pathlib, subprocess, time, uuid
p=argparse.ArgumentParser()
p.add_argument('--mode', choices=['list','resize','move'], default='list')
p.add_argument('--label', default='baseline')
p.add_argument('--width', type=int, default=900)
p.add_argument('--height', type=int, default=550)
p.add_argument('--pid', type=int, default=0)
p.add_argument('--app', default='dolphin')
a=p.parse_args()
uid=int(subprocess.check_output(['id','-u','mrr']))
prefix=['runuser','-u','mrr','--','env',f'XDG_RUNTIME_DIR=/run/user/{uid}',f'DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{uid}/bus','qdbus6','org.kde.KWin']
if a.mode!='list':
 subprocess.run(prefix[:-2]+['qdbus6','org.freedesktop.ScreenSaver','/ScreenSaver','SimulateUserActivity'],check=True)
 subprocess.run(prefix[:-2]+['env','WAYLAND_DISPLAY=wayland-1','kscreen-doctor','--dpms','on'],check=True,stdout=subprocess.DEVNULL)
 time.sleep(1)
def dbus(*args): return subprocess.check_output(prefix+list(args),text=True).strip()
tag='MRRLAG_'+uuid.uuid4().hex[:10]
js='''
var windows=workspace.windowList();
var target=null;
var tickTimer=null;
for(var i=0;i<windows.length;i++) {
 var w=windows[i];
 print(TAG+" WINDOW "+JSON.stringify({app:w.resourceClass.toString(),caption:w.caption,geometry:w.frameGeometry,minimized:w.minimized,normal:w.normalWindow}));
 if(w.resourceClass.toString().toLowerCase().indexOf(APP)>=0 && w.normalWindow && !w.minimized && (!PID || w.pid===PID)) target=w;
}
if(MODE!=="list" && target) {
 var previousActive=workspace.activeWindow;
 workspace.activeWindow=target;
 var original=target.frameGeometry;
 var base={x:120,y:90,width:WIDTH,height:HEIGHT};
 target.frameGeometry=base;
 var settle=new QTimer(); settle.interval=700; settle.singleShot=true;
 settle.timeout.connect(function(){
  var last=Date.now(),start=last,dt=[],n=0,changes=0;
  function changed(){changes++;}
  target.frameGeometryChanged.connect(changed);
  var timer=tickTimer=new QTimer(); timer.interval=16;
  timer.timeout.connect(function(){
   var now=Date.now(); dt.push(now-last); last=now;
   var d=Math.round(Math.sin(n/240*2*Math.PI)*70);
   target.frameGeometry=MODE==="resize" ? {x:base.x,y:base.y,width:base.width+d,height:base.height+d} : {x:base.x+d,y:base.y,width:base.width,height:base.height};
   n++;
   if(n>=240) {
    timer.stop(); target.frameGeometryChanged.disconnect(changed);
    var finalGeometry=target.frameGeometry;
    target.frameGeometry=original;
    workspace.activeWindow=previousActive;
    print(TAG+" RESULT "+JSON.stringify({mode:MODE,elapsed:now-start,steps:n,changes:changes,dt:dt,geometry:finalGeometry}));
   }
  }); timer.start();
 }); settle.start();
} else { print(TAG+" LIST_END target="+(target!==null)); }
'''
js='var TAG='+json.dumps(tag)+';var MODE='+json.dumps(a.mode)+';var APP='+json.dumps(a.app.lower())+f';var WIDTH={a.width};var HEIGHT={a.height};var PID={a.pid};\n'+js
script=pathlib.Path('/tmp/'+tag+'.js'); script.write_text(js)
os.chmod(script,0o644)
pids={}
for path in pathlib.Path('/proc').glob('[0-9]*/comm'):
 try:
  comm=path.read_text().strip()
  if comm=='kwin_wayland' or (comm==a.app and (not a.pid or int(path.parent.name)==a.pid)): pids[comm]=int(path.parent.name)
 except OSError: pass
def ticks(pid):
 try:
  fields=pathlib.Path(f'/proc/{pid}/stat').read_text().rsplit(')',1)[1].split()
  return int(fields[11])+int(fields[12])
 except OSError: return 0
begin={k:ticks(v) for k,v in pids.items()}
sid=dbus('/Scripting','loadScript',str(script),tag)
start=time.monotonic(); samples=[]; logs=''
try:
 dbus('/Scripting/Script'+sid,'run')
 for _ in range(100):
  time.sleep(.1)
  samples.append({k:ticks(v) for k,v in pids.items()} | {'gpu':pathlib.Path('/sys/class/devfreq/3d00000.gpu/cur_freq').read_text().strip()})
  if len(samples)%5==0:
   logs=subprocess.check_output(['journalctl','-b','_COMM=kwin_wayland','-n','80','--no-pager','-o','cat'],text=True)
   if any(tag+end in logs for end in (' RESULT ',' LIST_END ')): break
finally:
 dbus('/Scripting','unloadScript',tag)
 script.unlink()
elapsed=time.monotonic()-start
result={'label':a.label,'mode':a.mode,'pids':pids,'sample_seconds':round(elapsed,3),'cpu_ticks':{k:ticks(v)-begin[k] for k,v in pids.items()},'samples':samples,'log':[l for l in logs.splitlines() if tag in l]}
for line in result['log']:
 if ' RESULT ' in line:
  data=json.loads(line.split(' RESULT ',1)[1]); times=sorted(data['dt'])
  result['timing']={k:data[k] for k in ('elapsed','steps','changes','geometry')}
  result['timing'].update({'mean_ms':round(sum(times)/len(times),2),'p95_ms':times[int(len(times)*.95)],'max_ms':max(times),'over25ms':sum(x>25 for x in times)})
pathlib.Path('/tmp/lag-'+a.label+'.json').write_text(json.dumps(result,indent=2))
print(json.dumps({k:v for k,v in result.items() if k not in ('samples','log')},indent=2))
print('\n'.join(result['log']) if a.mode=='list' else '')
if a.mode!='list' and 'timing' not in result: raise SystemExit('No benchmark completion result')
if a.mode!='list' and result['timing']['changes']==0: raise SystemExit('Invalid benchmark: window did not update')
