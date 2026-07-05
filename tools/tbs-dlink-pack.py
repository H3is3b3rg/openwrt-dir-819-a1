#!/usr/bin/env python3
"""
tbs-dlink-pack.py — build a TBS/D-Link recovery-format factory image from a
raw kernel+rootfs body, replicating reference/anlix/tbs_dlink.c:CreateImgFile
(little-endian / LITTLEENDIAN board) but without the buggy host tool.

The upstream tbs_dlink spins on large inputs (it fread()s the whole image into
a malloc(ksize+rsize) buffer); this does the same packing deterministically.

Body = the recipe output of
    append-kernel | pad-to <ksize> | append-rootfs | pad-rootfs
i.e. kernel zero-padded to ksize, then squashfs, then the jffs2 deadc0de
marker. It is copied into a 0xff-filled buffer of (ksize+rsize) and wrapped:

    [144-byte update_hdr_t] + [ksize+rsize body] + [4-byte tail CRC]

image_checksum = tbs_crc over the body; tail = tbs_crc over header+body.
Both accepted by the DIR-819 recovery page (verified format).

Usage:
  tbs-dlink-pack.py <body.bin> <out-factory.bin> \
      --ksize 0x3B0000 --rsize 0x3D0000 -g CA -m DIR819 -p DIR-819
"""
import sys, struct, argparse

def make_table():
    t = []
    for n in range(256):
        c = n
        for _ in range(8):
            c = (0xedb88320 ^ (c >> 1)) if c & 1 else c >> 1
        t.append(c)
    return t
_TAB = make_table()

def tbs_crc(buf):
    crc = 0
    for b in buf:
        crc = ((crc << 8) ^ _TAB[((crc >> 24) ^ b) & 0xff]) & 0xffffffff
    n = len(buf)
    while n:
        crc = ((crc << 8) ^ _TAB[((crc >> 24) ^ (n & 0xff)) & 0xff]) & 0xffffffff
        n >>= 8
    return (~crc) & 0xffffffff

def fixed(s, n):
    b = s.encode()[:n]
    return b + b"\x00" * (n - len(b))

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("body"); ap.add_argument("out")
    ap.add_argument("--ksize", type=lambda x: int(x, 0), required=True)
    ap.add_argument("--rsize", type=lambda x: int(x, 0), required=True)
    ap.add_argument("-g", "--region", default="CA")
    ap.add_argument("-m", "--model", default="DIR819")
    ap.add_argument("-p", "--product", default="DIR-819")
    a = ap.parse_args()

    body = open(a.body, "rb").read()
    total = a.ksize + a.rsize
    if len(body) > total:
        sys.exit(f"body {len(body)} exceeds ksize+rsize {total:#x}")
    buf = bytearray(b"\xff" * total)
    buf[:len(body)] = body                       # 0xff-fill remainder (as tbs_dlink)

    HDR = 144
    image_checksum = tbs_crc(bytes(buf))         # over the ksize+rsize body
    hdr = struct.pack("<6I",
        image_checksum,
        HDR,                                     # kernel_offset
        a.ksize + HDR,                           # rootfs_offset
        a.ksize, a.rsize, total)                 # kernel_size, rootfs_size, image_len
    hdr += fixed("imgs", 8) + fixed("0123456789", 16)
    hdr += fixed(a.product, 32) + fixed("R2", 32)
    hdr += fixed(a.model, 16) + fixed(a.region, 4) + fixed("1.0.6.2", 12)
    assert len(hdr) == HDR, len(hdr)

    out = bytearray(hdr) + buf
    tail = tbs_crc(bytes(out))                    # over header+body
    out += struct.pack("<I", tail)
    open(a.out, "wb").write(out)
    print(f"image_checksum=0x{image_checksum:08x} tail=0x{tail:08x}")
    print(f"body={len(body)} padded_to={total:#x} out={len(out)} bytes "
          f"(144 + {total:#x} + 4)")

if __name__ == "__main__":
    main()
