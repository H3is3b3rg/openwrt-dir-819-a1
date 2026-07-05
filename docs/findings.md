# DIR-819 A1 — investigation notes

Detailed log of how every fact in this repo was established, with the evidence
files that back each one (under [`../evidence/`](../evidence/); the raw D-Link
GPL source and device dumps referenced below now live in the private
`sadiqquadri/dir-819-a1-device-evidence` repo).

---

## 1. Device identification

- **Model:** D-Link DIR-819 rev **A1**. Confirmed three ways:
  - sticker/hardware string `Archer... ` n/a — user-reported "DIR-819 A1";
  - decrypted firmware image header contains ASCII `DIR-819` / `R2`
    (`evidence/fw-header-decrypted.txt`);
  - GPL source tree is literally `DIR819_v1.06` (`reference/gpl/`,
    `reference/ralink-flash.*` — private `dir-819-a1-device-evidence` repo).
- **SoC:** MediaTek **MT7620A** @ 580 MHz (integrates 2.4 GHz radio + Ethernet switch).
- **5 GHz:** MediaTek **MT7610E** on PCIe (1×1, U.FL).
- **Flash:** Macronix MX25L6405D, **8 MiB** SPI-NOR. **RAM:** 64 MiB.
- **Console:** `ttyS0` @ 115200 (kernel bootargs), header **J2** (4-pin, unpopulated).

## 2. Closest already-supported OpenWrt board

Base the DTS on **TP-Link Archer C20 v1** (`mt7620a_tplink_archer-c20-v1`):
identical SoC (MT7620A), 5 GHz chip (MT7610E), 8 MiB/64 MiB, and 4×LAN+1×WAN.
Secondary reference: Asus RT-AC51U. The DIR-819 is also the hardware twin of the
**ZyXEL EMG1702-T10A** (same TBS bootloader) per the OpenWrt forum.

## 3. Stock firmware is AES-encrypted (D-Link "SHRS")

The shipping upgrade image (`DIR-819 A1.bin`, 6.49 MiB) is **not** analysable
directly:
- Header magic is `SHRS` (`evidence/shrs-header.txt`).
- Whole-file entropy is **8.000 / 8.0** — maximal, i.e. encrypted/compressed
  (`evidence/entropy-encrypted.txt`).
- binwalk finds **zero** signatures in the encrypted file.

It is **AES-128-CBC**, universal key `c05fbf1936c99429ce2a0781f08d6ad8` (extracted
from the vendor `/bin/imgdecrypt`; see 0xricksanchez/dlink-decrypt). The 16-byte
**IV is stored in the header at offset 0x0C**; ciphertext starts after the
1756-byte (0x6DC) SHRS header. See [`decryption.md`](decryption.md) and
`../tools/decrypt-shrs.sh` (reproduces the decryption byte-for-byte).

## 4. Decrypted firmware structure

After decryption (`tools/decrypt-shrs.sh`), binwalk is clean
(`evidence/binwalk-decrypted.txt`):

| Offset | Item |
|--------|------|
| `0x00` | D-Link image header (magic `313c334a`, board `DIR-819`, rev `R2`) |
| `0x90` | LZMA kernel (uncompressed 6,174,788 B) |
| `0x1E0090` | SquashFS v4.0 / LZMA rootfs (image 4,728,208 B, built 2020-02-07) |

Header fields (`evidence/fw-header-decrypted.txt`): kernel size `0x1E0000`
(1920 KiB), rootfs size `0x483000` (4620 KiB). Standard, OpenWrt-compatible.

## 5. Flash partition layout — see [`flash-layout.md`](flash-layout.md)

Authoritative source: D-Link GPL `drivers/mtd/maps/ralink-flash.{h,c}`
(`reference/ralink-flash.*` in the private `dir-819-a1-device-evidence` repo,
distilled in `evidence/partition-map.txt`):

```
u-boot   0x000000 0x30000  (ro)
config   0x030000 0x10000
factory  0x040000 0x10000   <- radio EEPROM (MT7620 @0x0, MT7610E @0x8000)
firmware 0x050000 0x7b0000  (kernel+rootfs)
```

Cross-checks: the stock kernel builds `mtdparts=spi_flash:...boot,kernel,rootfs,
multi_lang,deflang` and reads Wi-Fi calibration from `/dev/mtd0`
(`evidence/kernel-mtd-eeprom-strings.txt`); the vendor code reads the kernel
image header at `BOOT+CONFIG+FACTORY = 0x50000`.

## 6. The third-party anlix DTS is WRONG (do not trust its offsets)

`anlix-io/openwrt` (branch `anlix-openwrt-18.06.5`) ships a `DIR-819-A1.dts`
(kept as `reference/anlix-DIR-819-A1.dts.wrong` in the private
`dir-819-a1-device-evidence` repo, as counter-evidence). Its partition table
is wrong and would break Wi-Fi / lose calibration:

| | anlix (wrong) | GPL-verified (correct) |
|---|---|---|
| factory/EEPROM | `0x7e0000` / 128 K (a language-pack region!) | **`0x40000` / 64 K** |
| `config` partition | missing | `0x30000` / 64 K |
| kernel start | `0x30000` (clobbers Config+Factory) | `0x50000` |
| `mediatek,mtd-eeprom` wiring | absent (radios uncalibrated) | wired to `&factory` |

Only its GPIO/LED/button/ethernet values are reused (lower risk):
reset `gpio0.12`, wps `gpio0.2`; leds wan `gpio2.0` / wlan `gpio3.0` / wps
`gpio1.15`; eth portmap `llllw`; PCIe on.

## 7. Radio calibration data

D-Link's GPL ships the real per-model default EEPROMs (512 B each,
`reference/eeprom/` in the private `dir-819-a1-device-evidence` repo):
`MT7620_EEPROM_20160816.bin` (2.4 GHz), `MT7610_EEPROM_20160816.bin` (5 GHz),
`RT30xxEEPROM.bin`. Usable to re-seed a wiped `factory` partition if needed.

## 8. Flashing / recovery consequences

- Stock web UI only accepts SHRS-encrypted images → OpenWrt must be flashed
  via the bootloader over Ethernet (bootloader has no Wi-Fi; Wi-Fi flashing
  impossible and unsafe).
- `u-boot` + `factory` stay read-only → a bad firmware flash = non-booting kernel,
  not a brick; recover via the bootloader's recovery mode.
- **Recovery mode verified end-to-end on hardware (2026-07-05):** hold Reset
  through power-on ~15 s → HTTP "Update Firmware" page at hardcoded
  `192.168.1.1` (ARP + HTTP only, no ping reply, no TFTP). LEDs: power +
  2.4 GHz + WPS. Uploaded a correctly packaged stock image → it programmed
  flash and rebooted to working stock. **Full Ethernet-only unbrick
  confirmed.**
- **Accepted recovery image format:** `144-byte update_hdr_t header +
  kernel/rootfs (image_len) + 4-byte tail CRC`, TBS length-appended
  complemented CRC (`reference/anlix/tbs_dlink.c` in the private
  `dir-819-a1-device-evidence` repo, not zlib). Recovery validates and
  refuses malformed images without writing (SHRS and raw decrypted both
  rejected). Build with `tools/mk-tbs-recovery.py`; OpenWrt's
  `tbs_dlink`-packed `factory.bin` already matches and flashes directly.
  Details: `docs/recovery-dryrun.md`, `evidence/bootloader-recovery-page.html`.

## 9. Open items (verify on hardware; safe defaults assumed in the DTS)

- MT7610E (5 GHz) EEPROM sub-offset inside `factory` — assumed `0x8000`.
- MAC address offset inside `factory` — assumed `0x4` (D-Link sometimes `0x28`).
- Confirm runtime `boot` mtd0 spans `0x0–0x50000`.

All three come from one `cat /proc/mtd` + a `hexdump` of the factory partition
once on serial (optional — the port should still boot with the defaults).
