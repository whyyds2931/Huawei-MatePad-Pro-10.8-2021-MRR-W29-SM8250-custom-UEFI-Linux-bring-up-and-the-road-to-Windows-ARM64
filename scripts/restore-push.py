"""Stream backup payloads to the tablet over the USB NCM link.

The restore environment runs `nc` on the device side, so the host only has to
write bytes to a socket in the right order. Nothing is materialised on disk:
the 16 GiB root image is decompressed segment by segment straight into the
socket, which keeps the host free of a 16 GiB temporary file.

Device side (in the restore shell):
    nc -l -p 9000 > /mnt/userdata/mrr-linux/arch-root.img

Host side:
    python scripts/restore-push.py host-ip rootfs
    python scripts/restore-push.py host-ip udmeta
"""
import glob
import gzip
import os
import socket
import sys
import time

BACKUP = "C:/mrr-backup"


def send_stream(addr, port, chunks):
    """Open a connection and write an iterable of byte chunks to it."""
    s = socket.create_connection((addr, port), timeout=30)
    s.settimeout(120)
    total = 0
    t0 = time.time()
    last = t0
    try:
        for chunk in chunks:
            s.sendall(chunk)
            total += len(chunk)
            now = time.time()
            if now - last >= 10:
                mb = total / 1048576
                print("  sent %8.1f MiB  %5.1f MiB/s" % (mb, mb / (now - t0)), flush=True)
                last = now
    finally:
        s.shutdown(socket.SHUT_WR)
        s.close()
    dt = time.time() - t0
    print("done: %.1f MiB in %.1fs (%.1f MiB/s)"
          % (total / 1048576, dt, total / 1048576 / dt))
    return total


def rootfs_chunks():
    segs = sorted(glob.glob(os.path.join(BACKUP, "rootfs", "seg*.gz")))
    if not segs:
        sys.exit("no rootfs segments found")
    print("rootfs: %d segments" % len(segs))
    for path in segs:
        print("  %s" % os.path.basename(path), flush=True)
        with gzip.open(path, "rb") as f:
            while True:
                b = f.read(1 << 20)
                if not b:
                    break
                yield b


def udmeta_chunks():
    """f2fs metadata only: 256 MB sparse head, compressed to ~1.2 MB."""
    path = os.path.join(BACKUP, "ud-meta.img.gz")
    if not os.path.exists(path):
        sys.exit("missing %s (run scripts/make-udmeta.sh first)" % path)
    with gzip.open(path, "rb") as f:
        while True:
            b = f.read(1 << 20)
            if not b:
                break
            yield b


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    addr = sys.argv[1]
    what = sys.argv[2]
    port = int(sys.argv[3]) if len(sys.argv) > 3 else 9000

    if what == "rootfs":
        chunks = rootfs_chunks()
    elif what == "udmeta":
        chunks = udmeta_chunks()
    else:
        sys.exit("unknown payload: %s" % what)
    send_stream(addr, port, chunks)
    return 0


if __name__ == "__main__":
    sys.exit(main())
