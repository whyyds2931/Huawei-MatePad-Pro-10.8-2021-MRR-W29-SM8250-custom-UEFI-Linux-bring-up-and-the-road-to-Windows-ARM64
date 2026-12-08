#!/usr/bin/env python3
"""Build an isolated PM8150B correction against the existing ABI cache (WSL)."""
from pathlib import Path
import hashlib
import subprocess
import difflib

root = Path('/mnt/h/matepad-linux')
src = Path('/home/whyyds/matepad-linux-kernel')
cache = Path('/home/whyyds/matepad-linux-build-gravity-v1')
work = Path('/home/whyyds/mrr-usb7-charger')
out = Path('/mnt/c/Users/聆语/matepad-usb7')
work.mkdir(exist_ok=True)
out.mkdir(exist_ok=True)
original = (src/'drivers/power/supply/qcom_pm8150b_charger.c').read_text()
s = original
def replace(old, new):
    global s
    assert s.count(old) == 1, old
    s = s.replace(old, new)

replace('#define CDP_CURRENT_UA\t\t\t3000000', '#define CDP_CURRENT_UA\t\t\t1500000')
replace('#define DCP_CURRENT_UA\t\t\t3300000', '#define DCP_CURRENT_UA\t\t\t1500000')
replace('/* pmi8150b registers represent current in increments of 1/40th of an amp */',
        '/* PM8150B USB input current: 50 mA per code, per vendor smb5 params. */')
replace('TRICKLE_CHARGE = 0,\n\tPRE_CHARGE,\n\tFAST_CHARGE,\n\tFULLON_CHARGE,\n\tTAPER_CHARGE,\n\tTERMINATE_CHARGE,\n\tINHIBIT_CHARGE,',
        'INHIBIT_CHARGE = 0,\n\tTRICKLE_CHARGE,\n\tPRE_CHARGE,\n\tFULLON_CHARGE,\n\tTAPER_CHARGE,\n\tTERMINATE_CHARGE,\n\tPAUSE_CHARGE,')
replace('\tcase FAST_CHARGE:\n', '')
replace('\tcase DISABLE_CHARGE:\n', '\tcase PAUSE_CHARGE:\n\tcase DISABLE_CHARGE:\n')
replace('} else if (stat & FLOAT_CHARGER_BIT){\n\t\t*val = POWER_SUPPLY_USB_TYPE_DCP;',
        '} else if (stat & FLOAT_CHARGER_BIT){\n\t\t*val = POWER_SUPPLY_USB_TYPE_UNKNOWN;')
replace('if (val > 4950000)', 'if (val > CURRENT_MAX_UA)')
replace('"Can\'t set current limit higher than 4950000uA"', '"Current limit exceeds validated 1500000uA ceiling"')
replace('regmap_write(chip->regmap, BARK_BITE_WDOG_PET,',
        'regmap_write(chip->regmap, chip->base + BARK_BITE_WDOG_PET,')
# Leave connector role/VCONN policy to firmware or TCPM. The charger must not
# reset it during a later probe. Keep BC1.2 detection and AICL logic.
start = s.index('\t/*\n\t * By default configure us as an upstream facing port', s.index('smb5_init_seq[]'))
end = s.index('\t/* Configure VBUS for software control */', start)
s = s[:start] + '\t/* Type-C role and VCONN are owned by TCPM, not this charger. */\n' + s[end:]
# Validate/program the board voltage before enabling charging. Vendor
# qpnp-smb5.c smb5_pm8150b_params: (uV - 3600000) / 10000, max 4790000.
old = '''\trc = (chip->batt_info->voltage_max_design_uv - 3487500) / 7500 + 1;
\trc = regmap_update_bits(chip->regmap, chip->base + FLOAT_VOLTAGE_CFG,
\t\t\t\tFLOAT_VOLTAGE_SETTING_MASK, rc);
\tif (rc < 0)
\t\treturn dev_err_probe(chip->dev, rc, "Couldn't set vbat max\\n");
'''
replace(old, '''\tif (chip->batt_info->voltage_max_design_uv < 3600000 ||
\t    chip->batt_info->voltage_max_design_uv > 4400000)
\t\treturn dev_err_probe(chip->dev, -EINVAL, "Invalid MRR battery voltage\\n");
\trc = (chip->batt_info->voltage_max_design_uv - 3600000) / 10000;
\trc = regmap_update_bits(chip->regmap, chip->base + FLOAT_VOLTAGE_CFG,
\t\t\t\tFLOAT_VOLTAGE_SETTING_MASK, rc);
\tif (rc < 0)
\t\treturn dev_err_probe(chip->dev, rc, "Couldn't set vbat max\\n");
\trc = smb5_init_hw(chip);
\tif (rc < 0)
\t\treturn rc;
''')
replace('\trc = smb5_init_hw(chip);\n\tif (rc < 0)\n\t\treturn rc;\n\n\tsupply_config', '\tsupply_config')
replace('"qcom,pm8150b-charger"', '"huawei,mrr-pm8150b-charger"')
replace('.name = "qcom-pm8150b-charger"', '.name = "mrr-pm8150b-charger"')
# MRR sets usb-thd-bc-12 in the vendor DT: an external FSA9685/RT8979
# owns D+/D- detection. Never run the PMIC detector concurrently with USB.
start=s.index('static int smb5_apsd_get_charger_type(')
end=s.index('\nstatic ',start+1)
s=s[:start]+'''static int smb5_apsd_get_charger_type(struct smb5_chip *chip, int *val)
{
\t/* External detector is not integrated yet. Do not reuse stale APSD bits. */
\t*val = POWER_SUPPLY_USB_TYPE_UNKNOWN;
\treturn 0;
}
'''+s[end:]
start=s.index('static void smb5_status_change_work(')
end=s.index('\nstatic ',start+1)
s=s[:start]+'''static void smb5_status_change_work(struct work_struct *work)
{
\tstruct smb5_chip *chip = container_of(work, struct smb5_chip,
\t\t\t\t\t    status_change_work.work);
\t/* Preserve firmware current limits until the external detector is ported. */
\tpower_supply_changed(chip->chg_psy);
}
'''+s[end:]
start=s.index('static const struct smb5_register smb5_init_seq[] = {')
end=s.index('\n};',start)+len('\n};')
s=s[:start]+'''static const struct smb5_register smb5_init_seq[] = {
\t/* Vendor smblib_apsd_enable: usb_third_bc_12 forces this bit off. */
\t{ .addr = USBIN_OPTIONS_1_CFG, .mask = BC1P2_SRC_DETECT_BIT, .val = 0 },
\t/* Keep the firmware's AICL, current, watchdog, Type-C and VCONN policy. */
};'''+s[end:]
# SMB5 vendor status uses the state field, not the inherited SMB2 inhibit bit.
replace('''\tif (stat[1] & VBATT_GTET_INHIBIT_BIT) {
\t\t*val = POWER_SUPPLY_STATUS_NOT_CHARGING;
\t\treturn 0;
\t}

''','')
replace('''\tif (stat & CHARGER_ERROR_STATUS_BAT_OV_BIT) {
\t\tdev_err(chip->dev, "battery over-voltage");
\t}''','''\tif (stat & CHARGER_ERROR_STATUS_BAT_OV_BIT) {
\t\t*val = POWER_SUPPLY_HEALTH_OVERVOLTAGE;
\t\treturn 0;
\t}''')
# USB_IN_I is a voltage measurement (0.2 V/A in PM8150B buck mode),
# not a current in microamps. Vendor smb5-lib.c multiplies it by five.
replace('''\tcase POWER_SUPPLY_PROP_CURRENT_NOW:
\t\treturn smb5_get_iio_chan(chip, chip->usb_in_i_chan,
\t\t\t\t\t &val->intval);''','''\tcase POWER_SUPPLY_PROP_CURRENT_NOW: {
\t\tint ret = smb5_get_iio_chan(chip, chip->usb_in_i_chan,
\t\t\t\t\t    &val->intval);
\t\tif (!ret)
\t\t\tval->intval *= 5; /* Board is currently peripheral/sink only. */
\t\treturn ret;
\t}''')
(work/'mrr_pm8150b_charger.c').write_text(s)
(work/'Makefile').write_text('obj-m += mrr_pm8150b_charger.o\n')
(out/'qcom_pm8150b_charger.original.c').write_text(original)
(out/'mrr_pm8150b_charger.c').write_text(s)
(root/'patches/usb7-pm8150b-corrections.patch').write_text(''.join(difflib.unified_diff(
    original.splitlines(True), s.splitlines(True),
    fromfile='a/drivers/power/supply/qcom_pm8150b_charger.c',
    tofile='b/drivers/power/supply/qcom_pm8150b_charger.c')))
subprocess.run(['make','-C',str(src),'O='+str(cache),'M='+str(work),
                'ARCH=arm64','CROSS_COMPILE=aarch64-linux-gnu-','-j4','modules'],check=True)
subprocess.run(['aarch64-linux-gnu-strip','--strip-debug',str(work/'mrr_pm8150b_charger.ko')],check=True)
(out/'mrr_pm8150b_charger.ko').write_bytes((work/'mrr_pm8150b_charger.ko').read_bytes())
print(hashlib.sha256((out/'mrr_pm8150b_charger.ko').read_bytes()).hexdigest())
