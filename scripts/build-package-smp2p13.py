#!/usr/bin/env python3
"""Build the isolated SMP2P fix after verifying all bytes except GNU build ID."""
from pathlib import Path
import hashlib, json, os, shutil, subprocess

root=Path('/mnt/h/matepad-linux')
src=Path('/home/whyyds/matepad-linux-kernel')
cache=Path('/home/whyyds/matepad-linux-build-gravity-v1')
audit=Path('/home/whyyds/mrr-smp2p13-audit')
base=Path('/mnt/c/Users/聆语/matepad-otg10/mic4-otg10')
out=root/'out/mic4-smp2p13'
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
expected='358a6bf36df674bccdd9e8537698d5811e1be249fae104bf3b19f5c1767c3fbc'
assert not out.exists(), 'Refusing to overwrite candidate'
assert sha(base/'Image-mrr-w29')==expected
x=(base/'Image-mrr-w29').read_bytes()
y=(audit/'Image-repro-baseline').read_bytes()
note=bytes.fromhex('040000001400000003000000474e5500')
build_id_offset=0x2255928  # GNU build ID note in the audited mic4 kernel.
assert x[build_id_offset-len(note):build_id_offset]==note
assert y[build_id_offset-len(note):build_id_offset]==note
assert x[:build_id_offset]==y[:build_id_offset] and x[build_id_offset+20:]==y[build_id_offset+20:], 'Baseline differs beyond GNU build ID'
baseline_audit={'original_sha256':sha(base/'Image-mrr-w29'),'rebuilt_sha256':sha(audit/'Image-repro-baseline'),'all_bytes_identical_except_gnu_build_id':True,'build_id_offset':build_id_offset,'original_build_id':x[build_id_offset:build_id_offset+20].hex(),'rebuilt_build_id':y[build_id_offset:build_id_offset+20].hex()}
(audit/'baseline-verified.json').write_text(json.dumps(baseline_audit,indent=2)+'\n')
patch=root/'patches/smp2p-reset-history-only-on-ssr.patch'
subprocess.run(['git','-C',str(src),'apply','--check','-R',str(patch)],check=True)
assert not subprocess.check_output(['git','-C',str(src),'diff','--','drivers/remoteproc/qcom_q6v5.c','drivers/remoteproc/qcom_q6v5.h'])
env=os.environ.copy()
env.update(PATH='/usr/bin:/bin:/usr/sbin:/sbin',KBUILD_BUILD_USER='whyyds',KBUILD_BUILD_HOST='DESKTOP-C0LLDDA')
env.pop('KBUILD_BUILD_VERSION',None)
env.pop('KBUILD_BUILD_TIMESTAMP',None)
(cache/'.version').write_text('30\n')
subprocess.run(['make','-C',str(src),'O='+str(cache),'ARCH=arm64','CROSS_COMPILE=aarch64-linux-gnu-','-j8','Image'],env=env,check=True)
for rel in ['drivers/remoteproc/qcom_q6v5.c','drivers/remoteproc/qcom_q6v5.h','drivers/gpu/drm/panel/panel-auo-otm1901a.c','drivers/soc/qcom/smp2p.c']:
    target=audit/'final-source'/rel
    target.parent.mkdir(parents=True,exist_ok=True)
    shutil.copy2(src/rel,target)
for name in ['vmlinux','System.map','.config','Module.symvers']:
    shutil.copy2(cache/name,audit/('final-'+name.lstrip('.')))
(audit/'final-source.diff').write_bytes(subprocess.check_output(['git','-C',str(src),'diff']))
env.update(PKG_NAME='mic4-smp2p13',OUT=str(out),KERNEL=str(cache/'arch/arm64/boot/Image'),
           DTB=str(base/'mic4-otg10.dtb'),RAMDISK=str(base/'initramfs-mic4-loopfix.img'),
           RECOVERY_BASE=str(base/'recovery-mic4-otg10.img'),
           VBMETA_BASE=str(base/'recovery_vbmeta-mic4-otg10-unlocked.img'),
           FIT_DESCRIPTION='MRR-W29 mic4-smp2p13: SMP2P SSR history fix, verified mic4-otg10 baseline')
subprocess.run(['bash',str(root/'scripts/package-arch-flash.sh')],env=env,check=True)
manifest={
 'name':'mic4-smp2p13', 'baseline_image_sha256':expected,
 'baseline_audit':baseline_audit,
 'kernel_image_sha256':sha(out/'Image-mrr-w29'),
 'recovery_sha256':sha(out/'recovery-mic4-smp2p13.img'),
 'uts_version':(cache/'include/generated/utsversion.h').read_text().strip(),
 'change':'Only clear SMP2P inbound edge history on an actual SSR flag transition.',
 'excluded':'OTG11 q6v5 IRQ masking and unrelated stale panel DCS sleep changes.',
 'preserved':'mic4-otg10 DTB, initramfs, first 32 MiB recovery, vbmeta; OTG12 rootfs modules.',
 'status':'Built, not yet flashed or runtime-verified',
 'known_unresolved':['SDDM VT/session collision','Type-C active-source unbind teardown Oops']
}
(out/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
(out/'STATUS.txt').write_text(json.dumps(manifest,indent=2)+'\nRollback: C:/Users/聆语/matepad-otg10/mic4-otg10/recovery-mic4-otg10.img + matching vbmeta; reboot recovery.\n')
shutil.copy2(patch,out/patch.name)
print(json.dumps(manifest,indent=2),flush=True)
