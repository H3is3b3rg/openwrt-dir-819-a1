# DIR-819 A1 — stock firmware decryption (D-Link SHRS)

D-Link's shipping upgrade images for this generation are AES-encrypted and tagged
with the `SHRS` magic. This blocks direct analysis/modding via the web UI and is
why binwalk sees nothing but high-entropy data on the raw `.bin`.

## Format

```
offset 0x000  "SHRS"                     magic (4 bytes)
offset 0x004  <u32> encrypted size
offset 0x008  <u32> padded size
offset 0x00C  16-byte AES-CBC IV         (stored in the header)
offset 0x01C  64-byte digest / signature
...           (SHRS header total = 1756 bytes / 0x6DC)
offset 0x6DC  AES-128-CBC ciphertext ... (+ a few unaligned trailing bytes)
```

- **Cipher:** AES-128-CBC, `-nopad`.
- **Key (universal):** `c05fbf1936c99429ce2a0781f08d6ad8`
  (extracted from the vendor `/bin/imgdecrypt`; ref: 0xricksanchez/dlink-decrypt,
  nstarke gist, fwanalysis.blogspot "Decrypting D-Link SHRS").
- **IV:** read from the header at `0x0C`. For DIR-819 v1.06 this is
  `67c6697351ff4aec29cdbaabf2fbe346`.

## Reproduce

```sh
tools/decrypt-shrs.sh "DIR-819 A1.bin" dir819_dec.bin
binwalk dir819_dec.bin      # -> LZMA kernel @0x90, SquashFS rootfs @0x1E0090
```

Equivalent one-liner:
```sh
KEY=c05fbf1936c99429ce2a0781f08d6ad8
IV=$(xxd -s 12 -l 16 -p "DIR-819 A1.bin")
BYTES=$(( ( $(wc -c < "DIR-819 A1.bin") - 1756 ) / 16 * 16 ))
tail -c +1757 "DIR-819 A1.bin" | head -c "$BYTES" \
  | openssl enc -d -aes-128-cbc -nopad -nosalt -K "$KEY" -iv "$IV" -out dir819_dec.bin
```

Verified: the script output is byte-for-byte identical across runs and binwalk
parses it cleanly (`../evidence/binwalk-decrypted.txt`).

## Consequence for flashing

The stock bootloader/web-UI expects SHRS-wrapped images, so an unencrypted
OpenWrt image will **not** flash through the web UI — install via **U-Boot TFTP**
over Ethernet instead.
