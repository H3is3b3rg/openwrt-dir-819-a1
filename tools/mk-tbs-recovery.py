#!/usr/bin/env python3
"""
mk-tbs-recovery.py — build a TBS-bootloader recovery image the DIR-819 A1
HTTP recovery page ("Update Firmware" at http://192.168.1.1/) will accept.

VERIFIED on hardware 2026-07-05: the recovery validates two checksums and
rejects anything malformed (so a bad upload cannot brick — it just refuses
to write). A valid image is:

    [ 144-byte update_hdr_t header ]   (image_checksum over the body)
    [ kernel+rootfs body, image_len ]  (NO trailing language packs)
    [ 4-byte tail file_checksum ]      (over header+body)

The checksum is a length-appended, complemented CRC (POSIX cksum-style)
using the reflected 0xedb88320 table applied MSB-first — see
reference/anlix/tbs_dlink.c:tbs_crc_file(). It is NOT standard zlib CRC32.

Input is a *decrypted* D-Link stock image (magic: an update_hdr_t header,
i.e. what tools/decrypt-shrs.sh emits) that already carries a valid
update_hdr_t. This strips any trailing data beyond image_len and appends the
correct tail checksum.

Usage:
    tools/mk-tbs-recovery.py <decrypted-stock.bin> <out-recovery.bin>

Note: OpenWrt's own factory.bin (built by the tbs_dlink tool) is ALREADY in
this format, so it can be flashed through the same recovery page directly —
no repacking needed.
"""
import sys, struct

def make_table():
    tab = []
    for n in range(256):
        c = n
        for _ in range(8):
            c = (0xedb88320 ^ (c >> 1)) if c & 1 else c >> 1
        tab.append(c)
    return tab

_TAB = make_table()

def tbs_crc(buf):
    """CRC per reference/anlix/tbs_dlink.c:tbs_crc_file — MSB-first over the
    table, then the byte-length folded in LSB-first, then complemented."""
    crc = 0
    for b in buf:
        crc = ((crc << 8) ^ _TAB[((crc >> 24) ^ b) & 0xff]) & 0xffffffff
    length = len(buf)
    while length:
        crc = ((crc << 8) ^ _TAB[((crc >> 24) ^ (length & 0xff)) & 0xff]) & 0xffffffff
        length >>= 8
    return (~crc) & 0xffffffff

def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    data = open(sys.argv[1], 'rb').read()
    HDR = 144
    if len(data) < HDR:
        sys.exit("input too small to hold a 144-byte header")
    chk, koff, roff, ksz, rsz, ilen = struct.unpack('<6I', data[:24])
    if koff != HDR or ilen != ksz + rsz or HDR + ilen > len(data):
        sys.exit(f"input does not look like a decrypted TBS image "
                 f"(kernel_off=0x{koff:x} image_len=0x{ilen:x} size={len(data)})")

    body = data[HDR:HDR + ilen]
    got = tbs_crc(body)
    if got != chk:
        sys.exit(f"header image_checksum 0x{chk:08x} != computed 0x{got:08x} "
                 f"— input body is not byte-correct; re-decrypt the source")

    recon = bytearray(data[:HDR] + body)
    recon += struct.pack('<I', tbs_crc(bytes(recon)))
    open(sys.argv[2], 'wb').write(recon)
    print(f"image_checksum 0x{chk:08x} verified over body (0x{ilen:x} bytes)")
    print(f"wrote {sys.argv[2]}: {len(recon)} bytes = 144 + 0x{ilen:x} + 4")
    print("Upload to recovery: "
          "curl --interface <eth> -F 'filename=@%s' http://192.168.1.1/" % sys.argv[2])

if __name__ == '__main__':
    main()
