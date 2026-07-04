#!/usr/bin/env python3
"""
fwscan.py — dependency-free firmware layout scanner.

Scans a router firmware .bin for known structure magics (U-Boot uImage,
LZMA kernel, SquashFS/JFFS2 rootfs, TRX, RAX/D-Link headers) and prints
their byte offsets. The offsets reconstruct the flash partition layout so
you can fill in an OpenWrt .dts partition table.

Usage:  python3 fwscan.py <firmware.bin>
"""
import sys, struct

# (name, magic bytes, note)
SIGS = [
    ("uImage (U-Boot legacy hdr)", b"\x27\x05\x19\x56", "kernel/image header; next 4B = size"),
    ("LZMA stream",                b"\x5d\x00\x00",     "compressed kernel (props 0x5d)"),
    ("SquashFS LE (hsqs)",         b"hsqs",             "read-only rootfs"),
    ("SquashFS BE (sqsh)",         b"sqsh",             "read-only rootfs (BE)"),
    ("JFFS2 LE",                   b"\x85\x19",         "writable rootfs_data / overlay"),
    ("JFFS2 BE",                   b"\x19\x85",         "writable rootfs_data (BE)"),
    ("TRX header (HDR0)",          b"HDR0",             "Broadcom/D-Link TRX container"),
    ("U-Boot string",             b"U-Boot",           "bootloader region"),
    ("CramFS",                     b"\x45\x3d\xcd\x28", "legacy rootfs"),
    ("uboot-env CRC? (env)",       b"bootcmd",          "u-boot environment vars"),
    ("device tree blob (DTB)",     b"\xd0\x0d\xfe\xed", "flattened device tree"),
    ("D-Link SEAMA",               b"SEAMA",            "D-Link Seama image header"),
    ("D-Link/TBS 'dev='",          b"dev=",             "possible TBS bootloader env"),
]

def human(n): return f"0x{n:08x} ({n/1024:.0f} KiB / {n/1048576:.2f} MiB)"

def valid_lzma(data, off):
    """Real .lzma header: props=0x5d, 4B LE dict size (power of two, 4KiB..64MiB),
    8B LE uncompressed size (plausible or 0xff..ff = unknown)."""
    if off + 13 > len(data): return False
    dict_sz = struct.unpack("<I", data[off+1:off+5])[0]
    if dict_sz == 0 or (dict_sz & (dict_sz - 1)) != 0: return False   # power of two
    if not (0x1000 <= dict_sz <= 0x4000000): return False
    usize = struct.unpack("<Q", data[off+5:off+13])[0]
    return usize == 0xffffffffffffffff or 0 < usize <= 64 * 1048576

def scan(path):
    data = open(path, "rb").read()
    size = len(data)
    print(f"File: {path}")
    print(f"Size: {size} bytes = {human(size)}\n")
    hits = []
    # magics we only want the FIRST meaningful hit of (partition boundaries, not every node)
    once_only = {"JFFS2 LE", "JFFS2 BE", "U-Boot string", "uboot-env CRC? (env)"}
    for name, magic, note in SIGS:
        start = 0
        seen = 0
        while True:
            i = data.find(magic, start)
            if i < 0: break
            start = i + 1
            if name.startswith("LZMA") and not valid_lzma(data, i):
                continue                          # drop false 0x5d 00 00 hits
            hits.append((i, name, note))
            seen += 1
            if name in once_only:                 # boundary markers: first hit is enough
                break
            if seen > 12:
                break
    # collapse LZMA hits closer than 64 KiB (keep first of each cluster)
    hits.sort()
    filtered, last_lzma = [], -1 << 20
    for off, name, note in hits:
        if name.startswith("LZMA"):
            if off - last_lzma < 0x10000:
                continue
            last_lzma = off
        filtered.append((off, name, note))
    hits = filtered
    print(f"{'OFFSET':<14}{'SIZE-FIELD':<14}{'WHAT':<32}NOTE")
    print("-" * 96)
    for off, name, note in hits:
        szf = ""
        if name.startswith("uImage") and off + 12 <= size:
            # uImage: magic(4) hcrc(4) time(4) size(4) at off+12
            imgsz = struct.unpack(">I", data[off+12:off+16])[0]
            szf = f"{imgsz} B" if imgsz < size else "?"
        if name.startswith("SquashFS LE") and off + 40 <= size:
            # squashfs superblock: bytes_used at offset 40 (u64 LE)
            used = struct.unpack("<Q", data[off+40:off+48])[0]
            szf = f"{used} B" if 0 < used <= size else "?"
        print(f"{off:#010x}   {szf:<14}{name:<32}{note}")
    print()
    print("Interpretation hints:")
    print("  * First 'U-Boot' region  -> u-boot partition (offset 0).")
    print("  * First uImage/LZMA      -> start of 'firmware' partition (kernel).")
    print("  * SquashFS 'hsqs'        -> rootfs start; JFFS2 after it = rootfs_data/overlay.")
    print("  * 64 KiB radio/EEPROM ('factory') is usually NOT magic-detectable;")
    print("    confirm its offset via `cat /proc/mtd` over serial, or by comparing")
    print("    with the Archer C20 v1 / RT-AC51U dts (commonly 0x30000, size 0x10000).")

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: python3 fwscan.py <firmware.bin>")
    scan(sys.argv[1])
