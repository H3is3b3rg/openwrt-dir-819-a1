# OpenWrt port — D-Link DIR-819 rev A1

Work-in-progress port of OpenWrt to the **D-Link DIR-819 A1** (MediaTek MT7620A + MT7610E, 8 MiB flash / 64 MiB RAM).

> Status: **desk work complete, not yet build-tested or flashed.** The device tree,
> flash layout, and stock-firmware decryption are done and cross-verified against
> D-Link's own GPL source. Remaining: image recipe, build, and TFTP flash.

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
dts/mt7620a_dlink_dir-819-a1.dts   # the device tree (GPL-verified partitions)
tools/decrypt-shrs.sh              # SHRS firmware decryptor
tools/fwscan.py                    # dependency-free firmware structure scanner
reference/ralink-flash.{h,c}       # D-Link GPL source — flash-map ground truth
docs/flash-layout.md               # layout evidence + anlix DTS debunk
```

The encrypted vendor image (`DIR-819 A1.bin`) is git-ignored (D-Link copyright —
obtain it from D-Link support for your region, then decrypt with the script). The
small GPL calibration blobs under `reference/eeprom/` are intentionally tracked.

## Remaining work

1. **Image recipe** — `target/linux/ramips/image/mt7620.mk` entry with the 90-byte
   D-Link header (magic `313c334a`) so U-Boot accepts the image.
2. **Build** in an OpenWrt tree.
3. **Flash** via U-Boot TFTP over Ethernet (see safety note below).
4. Confirm two DTS `TODO`s on hardware (`cat /proc/mtd` + factory hexdump): the
   MT7610E EEPROM sub-offset and the MAC offset. Both have safe standard defaults.

## Safety / recovery

The bootloader (`u-boot`) and `factory` stay read-only, so a bad firmware flash
only yields a non-booting kernel, not a brick. Recovery is via U-Boot's hardcoded
TFTP. **Before overwriting stock, verify you can reach TFTP recovery over Ethernet**
— if it answers while stock still works, it will answer after a failed flash.

## Sources

- D-Link DIR-819 GPL source: `abdullah-azab/Dir819gpl_code`
- SHRS decryption: `0xricksanchez/dlink-decrypt`, key `c05fbf19…6ad8`
- Closest supported board / DTS base: TP-Link Archer C20 v1 (`mt7620a_tplink_archer-c20-v1`)
