#!/usr/bin/env python3
"""Wire MRR keypad and remove AutoReturnDxe before BDS dispatch."""
import re
import sys
from pathlib import Path

platform = Path(sys.argv[1])

# 1. Apriori: replace generic keypad with MRR source and remove AutoReturnDxe.
# AutoReturnDxe is completely removed from the permanent dual-boot build;
# its presence in the firmware volume / apriori list caused SimpleInit
# synchronous exceptions (translation fault / recursive exception).
apriori = platform / 'Apriori.fdf.inc'
text = apriori.read_text()

# Remove the generic binary keypad if present.
text, removed = re.subn(
    r'  FILE DRIVER = 5bd181db-0487-4f1a-ae73-820e165611b3 \{[^}]+\}\n',
    '', text, flags=re.I)

# Remove any AutoReturnDxe entry from apriori (INF or FILE form).
# The AutoReturnDxe.inf FILE_GUID is DEF1BB3D-78B1-49CD-A169-C2A8D8FFD906.
auto_inf = '  INF Platform/Huawei/sm8250/AutoReturnDxe.inf\n'
auto_file = '  FILE DRIVER = DEF1BB3D-78B1-49CD-A169-C2A8D8FFD906'
removed_auto_inf = text.count(auto_inf)
text = text.replace(auto_inf, '')
text, removed_auto_file = re.subn(
    r'  FILE DRIVER = DEF1BB3D-78B1-49CD-A169-C2A8D8FFD906.*\n',
    '', text, flags=re.I)

# Insert MrrButtonsDxe before BdsDxe.
entry = '  INF Platform/Huawei/sm8250/MrrButtonsDxe.inf\n'
text = text.replace(entry, '')
anchor = '  INF MdeModulePkg/Universal/BdsDxe/BdsDxe.inf\n'
if text.count(anchor) != 1 or removed > 1:
    raise SystemExit('Unexpected apriori layout; refusing to guess')
if text.index('PmicDxe.efi') > text.index(anchor):
    raise SystemExit('PMIC must dispatch before keypad and BDS')
text = text.replace(anchor, entry + anchor)
if 'sm8250/ButtonsDxe/' in text:
    raise SystemExit('Generic keypad still present')
if 'AutoReturnDxe' in text:
    raise SystemExit('AutoReturnDxe still present in apriori')
apriori.write_text(text)

# 2. FV: ensure MrrButtonsDxe is listed and AutoReturnDxe is absent.
fv = platform / 'mrr-w29.fdf.inc'
fv_text = fv.read_text()
fv_entry = entry.strip() + '\n'
if fv_entry not in fv_text:
    fv.write_text(fv_text.rstrip() + '\n' + fv_entry)

msg = 'MRR keypad wired after PMIC and before BDS'
if removed_auto_inf or removed_auto_file:
    msg += f'; AutoReturnDxe removed from apriori (inf={removed_auto_inf}, file={removed_auto_file})'
print(msg)
