p='logs/log.txt'
terms=[b'v35',b'candidate-v35',b'SmartPA',b'AW882']
f=open(p,'rb'); pos=0; hits=[]; chunk=1024*1024; tail=b''
while True:
 d=f.read(chunk)
 if not d: break
 b=tail+d
 for t in terms:
  i=b.lower().find(t.lower())
  if i>=0: hits.append((pos-len(tail)+i,t.decode()))
 tail=b[-200:]
 pos+=len(d)
 if len(hits)>=30: break
print(hits[:30])