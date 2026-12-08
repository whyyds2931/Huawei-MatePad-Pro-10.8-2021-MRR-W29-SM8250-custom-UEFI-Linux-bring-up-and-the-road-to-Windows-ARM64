#!/usr/bin/env python3
"""Decode an existing full patch readback; never access a device or modify it."""
import argparse
import json
from pathlib import Path
import struct

OFFSET = 208 * 1024 * 1024
STAGES = {
    1: "driver_entry", 2: "patch_found", 3: "boot_found",
    4: "full_boot_restored_and_verified", 5: "framebuffer_saved",
    6: "ready_to_boot_enter", 7: "ready_to_boot_done",
    8: "timer_fired", 9: "reset_called", 10: "timer_armed",
    11: "ready_to_boot_registered", 12: "blockio_notification",
}


def decode(block):
    if len(block) != 4096:
        raise ValueError("truncated diagnostic block")
    if block == bytes(4096):
        return {"record_present": False,
                "note": "No persisted record; this does not prove UEFI never executed."}
    magic, version, sequence, count, latest, tick, first, status, failed_stage = struct.unpack_from("<8s8I", block)
    if magic != b"AUTORTN1" or version != 1 or count > 499:
        raise ValueError("invalid diagnostic magic, version or record count")
    records = []
    for index in range(count):
        stage, counter = struct.unpack_from("<II", block, 104 + index * 8)
        records.append(dict(stage=stage & 0x7fffffff,
                            name=STAGES.get(stage & 0x7fffffff, "unknown"),
                            failed=bool(stage & 0x80000000), counter_low32=counter))
    return dict(record_present=True, version=version, sequence=sequence,
                latest_stage=latest, latest_counter_low32=tick,
                first_counter_low32=first, last_status_low32=hex(status),
                last_failed_stage=failed_stage,
                stage_counts=dict(zip((STAGES.get(i, str(i)) for i in range(16)),
                                      struct.unpack_from("<16I", block, 40))),
                records=records,
                note="UEFI records do not prove Linux entry or successful Android boot. "
                     "Counter values are low 32 bits, not seconds; EFI_STATUS is truncated to 32 bits.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("readback", type=Path)
    args = parser.parse_args()
    with args.readback.open("rb") as stream:
        stream.seek(OFFSET)
        result = decode(stream.read(4096))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
