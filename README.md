> ## Community fork - NOT TESTED ON HARDWARE
> Fixes a kernel-corrupting `sysupgrade`, cloned MAC addresses and passwordless
> logins, and adds SQM/CAKE. Read [CHANGES.md](CHANGES.md) before anything else;
> where it disagrees with the text below, CHANGES.md is right.
>
> **PT-BR:** versao da comunidade, ainda **nao testada em aparelho real**. Corrige a
> atualizacao que corrompia o kernel, os enderecos MAC repetidos e o acesso sem
> senha. Instale so por cabo e com a imagem original de recuperacao em maos.

# OpenWrt port — D-Link DIR-819 rev A1

Work-in-progress port of OpenWrt to the **D-Link DIR-819 A1** (MediaTek MT7620A + MT7610E, 8 MiB flash / 64 MiB RAM).

> Status: **builds successfully on OpenWrt 25.12.5; not yet flashed on hardware.**
> The DTS compiles, the image fits the 8 MiB flash, and `sysupgrade.bin` +
> `initramfs-kernel.bin` are produced (see [BUILD.md](BUILD.md)). Flash layout,
> GPIOs, and decryption are cross-verified against D-Link's own GPL source
> ([docs/verification.md](docs/verification.md)). Remaining: the on-hardware TFTP
> flash + confirming the three DTS `TODO`s.

## Prebuilt images

Published as [GitHub Releases](https://github.com/sadiqquadri/openwrt-dir-819-a1/releases)
— **stable release** and **snapshot** both build and fit the 8 MiB flash:

- `latest-release` — **OpenWrt 25.12.5** (recommended)
- `latest-snapshot` — **OpenWrt main** (dev snapshot)

Each release holds `openwrt-ramips-mt7620-dlink_dir-819-a1-initramfs-kernel.bin`
(TFTP-boot first), `openwrt-ramips-mt7620-dlink_dir-819-a1-squashfs-sysupgrade.bin`
(then `sysupgrade`), the `-factory.bin`, and `sha256sums`. Verify e.g. download
both files from the same release, then `sha256sum -c sha256sums`.
Rebuild either: see [BUILD.md](BUILD.md).

## Hardware

| | |
|---|---|
| SoC / 2.4 GHz | MediaTek **MT7620A** @ 580 MHz (`rt2860v2` driver) |
| 5 GHz | MediaTek **MT7610E** (1×1, PCIe, U.FL) |
| Flash | Macronix MX25L6405D — **8 MiB** SPI-NOR |
| RAM | Winbond — **64 MiB** |
| Ethernet | 4× LAN + 1× WAN, all **10/100** (portmap `llllw`) |
| Serial | header **J2**, 4-pin, `115200 8N1`, `console=ttyS0` |

## Verified flash layout

From D-Link's GPL source `drivers/mtd/maps/ralink-flash.{h,c}` (authoritative),
cross-checked against the decrypted stock firmware:

| Partition | Offset | Size | Notes |
|-----------|--------|------|-------|
| `u-boot`   | `0x000000` | `0x30000` (192K) | bootloader, read-only |
| `config`   | `0x030000` | `0x10000` (64K)  | |
| `factory`  | `0x040000` | `0x10000` (64K)  | radio EEPROM/cal — MT7620 @ `0x0`, MT7610E @ `0x8000` |
| `firmware` | `0x050000` | `0x7b0000`       | kernel + rootfs (OpenWrt auto-split) |

See [`docs/flash-layout.md`](docs/flash-layout.md) for evidence and why the
third-party `anlix-io/openwrt` DIR-819 DTS (`factory @ 0x7e0000`) is **wrong**.

## Stock firmware is encrypted (D-Link SHRS)

The shipping `.bin` is AES-128-CBC encrypted (`SHRS` magic). Decrypt with the
community-known universal key:

```sh
tools/decrypt-shrs.sh "DIR-819 A1.bin" dir819_dec.bin
```

Consequence: the stock web UI only accepts SHRS images, so **OpenWrt must be
flashed via U-Boot TFTP**, not the web page.

## Repo layout

```
BUILD.md                           # how to build the images (verified on 25.12.5)
INSTALL.md                         # how to flash (TFTP initramfs -> sysupgrade)
build/                             # setup.sh, patch.sh (reproducible build)
dts/mt7620a_dlink_dir-819-a1.dts   # device tree (GPL-verified partitions + GPIOs)
image/mt7620-dir-819-a1.mk         # OpenWrt image recipe (verified -g/-m/-p flags)
tools/decrypt-shrs.sh              # SHRS firmware decryptor
tools/fwscan.py                    # dependency-free firmware structure scanner
docs/findings.md                   # investigation log
docs/flash-layout.md               # partition table + evidence
docs/decryption.md                 # SHRS decryption
docs/image-recipe.md               # recipe + tbs_dlink tool + build/flash
docs/verification.md               # source cross-verification (claim-by-claim)
evidence/                          # binwalk / header / kernel-string / entropy analysis
```

Prebuilt images are no longer committed here — CI publishes them to
[GitHub Releases](https://github.com/sadiqquadri/openwrt-dir-819-a1/releases) instead
(see [Prebuilt images](#prebuilt-images) above). The D-Link GPL reference material
(`reference/gpl/`, `reference/eeprom/`, `reference/anlix/`, the wrong third-party
DTS) and the raw device dumps (`evidence/live-stock/`) have moved to the private
`sadiqquadri/dir-819-a1-device-evidence` repo, since they contain third-party
vendor/SDK material with unclear licensing that doesn't belong in this GPL-2.0
public repo.

The encrypted vendor image (`DIR-819 A1.bin`) is git-ignored (D-Link copyright —
obtain it from D-Link support for your region, then decrypt with the script).

## Remaining work

Everything up to working images is **done**: DTS, flash layout, and decryption
are cross-verified ([docs/verification.md](docs/verification.md)), and the images
build cleanly on 25.12.5 ([BUILD.md](BUILD.md)). What's left is the physical step:

1. **Flash on hardware** — TFTP-boot the initramfs, then `sysupgrade`. Full
   procedure in [INSTALL.md](INSTALL.md). (Needs an Ethernet cable; a USB-TTL
   serial adapter is strongly recommended but optional.)
2. **Confirm three DTS `TODO`s** once booted (`cat /proc/mtd` + factory hexdump):
   the MT7610E EEPROM sub-offset, the MAC offset, and the port order. All have
   safe defaults, so they don't block first boot.

## Safety / recovery

The bootloader (`u-boot`) and `factory` stay read-only, so a bad firmware flash
only yields a non-booting kernel, not a brick. Recovery is via U-Boot's hardcoded
TFTP. **Before overwriting stock, verify you can reach TFTP recovery over Ethernet**
— if it answers while stock still works, it will answer after a failed flash.

## Sources

- D-Link DIR-819 GPL source: `abdullah-azab/Dir819gpl_code`
- SHRS decryption: `0xricksanchez/dlink-decrypt`, key `c05fbf19…6ad8`
- Closest supported board / DTS base: TP-Link Archer C20 v1 (`mt7620a_tplink_archer-c20-v1`)

## License

GPL-2.0 — see [LICENSE](LICENSE). Copyright (C) 2026 Sadiq Ahmed Mohiuddin
Quadri. Derived from OpenWrt, also GPL-2.0.
