import os
import struct
import time

SRC = "E:/matepad/super_GMS.img"
DST = "E:/matepad/super_GMS.raw"
BLK = 4096

CHUNK_RAW, CHUNK_FILL, CHUNK_SKIP, CHUNK_CRC = 0xCAC1, 0xCAC2, 0xCAC3, 0xCAC4


def main():
    t0 = time.time()
    with open(SRC, "rb") as f, open(DST, "wb") as o:
        magic, maj, mi, fhs, chs, blk, tb, tc, cs = struct.unpack("<IHHHHIIII", f.read(28))
        assert magic == 0xED26FF3A and blk == BLK
        pos = fhs
        for i in range(tc):
            f.seek(pos)
            ctype, _, csz, tsz = struct.unpack("<HHII", f.read(12))
            nbytes = csz * BLK
            if ctype == CHUNK_RAW:
                left = nbytes
                while left:
                    b = f.read(min(left, 8 << 20))
                    if not b:
                        raise SystemExit("truncated chunk %d" % i)
                    o.write(b)
                    left -= len(b)
            elif ctype == CHUNK_FILL:
                val = f.read(4)
                o.write((val * (BLK // 4)) * csz)
            elif ctype == CHUNK_SKIP:
                o.seek(nbytes, 1)          # 空洞，不占空间也不耗时
            elif ctype == CHUNK_CRC:
                pass
            else:
                raise SystemExit("unknown chunk 0x%x at %d" % (ctype, i))
            pos += tsz
        size = o.seek(0, 2)

    expect = tb * BLK
    print("展开完成: %d bytes  (期望 %d)  %s" % (size, expect, "OK" if size == expect else "MISMATCH"))
    print("耗时 %.1fs" % (time.time() - t0))
    if size != expect:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
