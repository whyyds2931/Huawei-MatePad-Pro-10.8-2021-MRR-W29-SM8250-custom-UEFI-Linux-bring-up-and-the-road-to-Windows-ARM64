cd /mnt/h/matepad-linux
for spec in "out/candidate-v54-usb-stable/sm8250-huawei-mrr-w29-gpu-only.dtb gpuonly" "out/candidate-v54-usb-stable/sm8250-huawei-mrr-w29-gpu-audio-full.dtb full" "out/gpu-audio-profile/sm8250-huawei-mrr-w29-gpu-audio.dtb old" "out/gpu-audio-profile/sm8250-huawei-mrr-w29-bringup.dtb oldbring"; do set -- $spec; dtc -I dtb -O dts -o /tmp/$2.dts $1 2>/dev/null; done
python3 - <<'PY'
from pathlib import Path
import re
files=['gpuonly','full','old','oldbring']
for name in files:
 s=Path('/tmp/'+name+'.dts').read_text()
 print('\n====',name)
 for pat in ['gpu@3d00000','gmu@3d6a000','gpu_mem','zap-shader']:
  i=s.find(pat)
  print('--',pat,'at',i)
  if i>=0: print(s[max(0,i-120):i+1800])
PY