"""Desktop extension inside unused v2 patch regions; legacy offsets unchanged."""
MIB = 1024 * 1024
HEAD_BYTES = 40 * MIB
HOME_OFFSET = 161 * MIB
HOME_BYTES = 24 * MIB
HOME_UUID = '4d525248-4f4d-4531-8000-000000000014'
GAP_OFFSET = 185 * MIB
GAP_BYTES = 6 * MIB
TAIL_OFFSET = 209 * MIB
TAIL_BYTES = 47 * MIB
MAX_ROOTFS_BYTES = HEAD_BYTES + GAP_BYTES + TAIL_BYTES

def split_sizes(total):
    if not HEAD_BYTES + GAP_BYTES < total <= MAX_ROOTFS_BYTES:
        raise ValueError('desktop archive must be >46 MiB and <=93 MiB for this layout')
    return HEAD_BYTES, GAP_BYTES, total - HEAD_BYTES - GAP_BYTES
