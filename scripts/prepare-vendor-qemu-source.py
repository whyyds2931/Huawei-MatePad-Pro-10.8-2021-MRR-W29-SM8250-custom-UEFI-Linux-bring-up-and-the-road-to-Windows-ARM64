#!/usr/bin/env python3
"""Minimal host-VM build fixes; never alter the supplied archive or hw_f2fs."""
from pathlib import Path
import sys

root = Path(sys.argv[1]).resolve()
if root != Path('/home/whyyds/mrr-vendor-kernel-src'):
    raise SystemExit('Only the dedicated extracted QEMU source copy is allowed')

def replace_once(relative, old, new):
    path = root / relative
    text = path.read_text()
    if new in text:
        return
    if text.count(old) != 1:
        raise SystemExit(f'Unexpected source: {relative}')
    path.write_text(text.replace(old, new))

replace_once('kernel/sched/hw_schedutil/sched_hw.h',
             'static inline void sched_set_io_is_busy(int val) {}',
             '/* QEMU non-WALT build: stub already supplied by linux/sched.h. */')
replace_once('fs/proc/hw_sensor_info.c', 'static int app_info_node_init()',
             'static int app_info_node_init(void)')
replace_once('kernel/sched/walt.h',
             'static inline bool prefer_spread_on_idle(int cpu)\n',
             'static inline bool prefer_spread_on_idle(int cpu, bool new_ilb) /* QEMU stub */\n')
replace_once('kernel/sched/fair.c', '#else /* CONFIG_SCHED_TUNE */\n',
             '#else /* CONFIG_SCHED_TUNE */\n\n'
             'long schedtune_task_margin(struct task_struct *task) { return 0; }\n')
for function in ('vmap_lock', 'vmap_unlock', 'vmap_get_list'):
    replace_once('mm/vmalloc.c', function+'()\n', function+'(void)\n')
path = root / 'drivers/Makefile'
lines = path.read_text().splitlines(keepends=True)
for index, line in enumerate(lines):
    if line.startswith('obj-y') and line.split()[-1] in (
            'huawei/', 'hwpower/', 'huawei_platform/', 'hwsensor/', 'devkit/tpkit/', 'lbs/'):
        lines[index] = '# QEMU has no Huawei physical peripherals: ' + line
path.write_text(''.join(lines))
path = root / 'fs/proc/Makefile'
lines = path.read_text().splitlines(keepends=True)
for index, line in enumerate(lines):
    if line.startswith('proc-') and line.split()[-1] in ('ddr_info.o', 'manufacture_app_info.o', 'hw_sensor_info.o'):
        lines[index] = '# QEMU has no Qualcomm SMEM DDR information: ' + line
path.write_text(''.join(lines))
for path in root.rglob('Kconfig*'):
    if path.is_file():
        data = path.read_bytes()
        if b'\r\n' in data:
            path.write_bytes(data.replace(b'\r\n', b'\n'))
print('Prepared QEMU build copy; fs/hw_f2fs is unchanged')
