#!/usr/bin/env bash
#
# decrypt-shrs.sh — decrypt a D-Link "SHRS" AES-128-CBC encrypted firmware image.
#
# D-Link SHRS images (magic "SHRS" at offset 0) are AES-128-CBC encrypted with a
# universal key extracted from the vendor /bin/imgdecrypt binary. The 16-byte IV
# is stored in the image header at offset 0x0C. The ciphertext starts after the
# 1756-byte (0x6DC) SHRS header.
#
# Usage: tools/decrypt-shrs.sh <encrypted.bin> <output.bin>
#
set -euo pipefail

IN="${1:?usage: decrypt-shrs.sh <encrypted.bin> <output.bin>}"
OUT="${2:?usage: decrypt-shrs.sh <encrypted.bin> <output.bin>}"

# Universal D-Link SHRS AES-128 key (from imgdecrypt; see 0xricksanchez/dlink-decrypt)
KEY=c05fbf1936c99429ce2a0781f08d6ad8

# sanity: confirm SHRS magic
magic=$(dd if="$IN" bs=1 count=4 2>/dev/null)
if [ "$magic" != "SHRS" ]; then
	echo "warning: '$IN' does not start with 'SHRS' magic (got '$magic')" >&2
fi

# IV is stored in the header at offset 0x0C (16 bytes) — read it from the file
IV=$(xxd -s 12 -l 16 -p "$IN")
echo "key: $KEY"
echo "iv : $IV   (read from header @0x0C)"

# ciphertext follows the 1756-byte SHRS header; feed only whole 16-byte AES-CBC
# blocks (the image has a few unaligned trailing signature bytes to drop).
BYTES=$(( ( $(wc -c < "$IN") - 1756 ) / 16 * 16 ))
tail -c +1757 "$IN" | head -c "$BYTES" \
	| openssl enc -d -aes-128-cbc -nopad -nosalt -K "$KEY" -iv "$IV" -out "$OUT"

echo "decrypted -> $OUT ($(wc -c < "$OUT") bytes)"
echo "verify: 'binwalk $OUT' should show an LZMA kernel @0x90 and a SquashFS rootfs."
