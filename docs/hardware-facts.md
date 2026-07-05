# DIR-819 A1 — hardware facts extracted from the running device (2026-07-05)

All of this was recovered **without a serial console**, by flashing a modified
stock firmware through the TBS HTTP recovery that added a root-run CGI
(`webproc`/`webupg` replaced — the only cgi-bin names mini_httpd whitelists),
then reading `/proc` and dumping flash over HTTP. Raw data in
the private dir-819-a1-device-evidence repo.

## Flash layout (ACTUAL — the earlier repo DTS was wrong)

From the live `/proc/mtd` + `/proc/cmdline`:

```
mtd0 boot        0x000000  0x30000
mtd1 kernel      0x030000  0x1e0000
mtd2 rootfs      0x210000  0x5d0000    (root=31:2)
mtd3 multi_lang  0x7e0000  0x20000
cmdline: console=ttyS0,115200 root=31:2 mtdparts=spi_flash:196608(boot),
         1966080(kernel),6094848(rootfs),131072(multi_lang)
```

- The kernel lives at **0x30000**, not 0x50000. There is **no** `config` or
  `factory` partition in the layout; the repo's original DTS
  (config@0x30000, factory@0x40000, firmware@0x50000, denx,uimage) is wrong.
- The recovery **strips the 144-byte TBS header** and writes the raw LZMA
  kernel to 0x30000; rootfs follows. Verified: mtd1 starts with `5d 00 00 80`
  (raw LZMA), not the update_hdr_t header.
- rootfs is a **separate squashfs partition** mounted via `root=31:2` — no
  uImage/mtdsplit involved.

## SoC / kernel

- Ralink/MTK **MT7620A**, MIPS 24Kc V5.0. Stock kernel Linux **2.6.36.x**
  (MediaTek SDK), 64 MiB RAM (`System RAM 0x0–0x3ffffff`).
- **Kernel load/link address = 0x80010000** (from iomem: "Kernel code
  00010000…" = phys 0x10000 = virt 0x80010000). NOT the ramips default
  0x80000000.

## Bootloader kernel format (what it takes to boot)

The TBS bootloader boots a **raw LZMA** kernel from 0x30000 (no uImage), using
its own built-in decompressor, then jumps. To match stock, an OpenWrt kernel
must be **all three** of:

1. **linked at 0x80010000** — `arch/mips/ralink/Platform`,
   `load-$(CONFIG_SOC_MT7620) = 0xffffffff80010000`
   (see `build/patches/01-…`).
2. **LZMA lc3/lp0/pb2 (props byte 0x5d)** — stock uses 0x5d; OpenWrt's
   `Build/lzma` uses lc1/lp2 (0x6d) which the bootloader can't decode
   (see `build/patches/02-…`).
3. raw LZMA (no uImage wrapper): `KERNEL := $(KERNEL_DTB)`.

Status: with all three applied the built image still did not visibly boot
(no network) — the remaining unknown (bootloader's fixed jump/entry offset,
or appended-DTB handling) is the kind of thing a **serial console** resolves
in the first lines of boot output. See [openwrt-flash-attempt.md](openwrt-flash-attempt.md).

## Radio calibration (RF EEPROM)

Located inside the boot partition config block (there is no standalone factory
partition). Extracted to the private dir-819-a1-device-evidence repo:

- **2.4 GHz MT7620** EEPROM @ flash **0x10220** (byte-exact vs
  MediaTek's MT7620 EEPROM template). Backup copy @0x20220.
- **5 GHz MT7610** EEPROM structure @ **0x10012** (near-exact vs reference).
- The device MAC (below) is stored in the config block at 0x10526/0x20526; the
  EEPROM itself carries the reference template default MAC.

## Label / default credentials (unit S/N QXOE1J4005606)

Photo: in the private dir-819-a1-device-evidence repo.

| | |
|---|---|
| Default IP | 192.168.0.1 |
| Admin login | user **"Admin"**, password **blank** |
| MAC | **EC:AD:E0:38:C7:7C** |
| 2.4G SSID | `dlink-<last 2 bytes of MAC>` (e.g. dlink-XXXX) |
| 5G SSID | `dlink-<last 2 bytes of MAC>-5GHz` |
| WiFi password | WPA2; stock value in mtd0 devdata `wlan_2.4Gpasswd` (redacted) |
| H/W · F/W | A1 · 1.04 |

On every OpenWrt factory reset `files/etc/uci-defaults/99-dir819-label-defaults`
reproduces these by DERIVING them from the device (SSID from the eth MAC, WPA2
key read from the mtd0 devdata) — the actual credential values are never stored
in this repo.

## Corrected device tree

`dts/mt7620a_dlink_dir-819-a1.corrected.dts` — real partition map
(boot / kernel@0x30000 / rootfs / factory), ethernet MAC hardcoded, WiFi
nvmem pointed at the extracted EEPROM offsets. Use this instead of the
original `dts/mt7620a_dlink_dir-819-a1.dts`.

## RESULT: fully working OpenWrt (2026-07-05)

OpenWrt main (r0-9716066, kernel 6.18.37) boots and runs. The four fixes,
all derived from device data, none guessed:

1. **Partition map** — kernel@0x30000, rootfs separate (corrected DTS).
2. **Kernel load address 0x80010000** — `arch/mips/ralink/Platform`.
3. **LZMA lc3/lp0/pb2 (props 0x5d)** — `Build/lzma`; the bootloader's
   decompressor can't decode OpenWrt's default 0x6d.
4. **Switch/port config** — board.d entry (LAN ports 1-4, WAN port 0);
   without it the MT7620 switch passes no traffic.

Verified live over SSH:
- LAN 192.168.0.1, WAN dhcp/dhcpv6.
- WiFi both bands up: `dlink-<MAC suffix>` (2.4G, phy1) + `…-5GHz` (5G, phy0),
  WPA2 key read from mtd0 devdata, calibrated from the real EEPROMs (no errors).
- LuCI reachable; login **Admin / blank** (rpcd login entry added).
- LEDs: Internet=netdev(wan), 2.4G=phy1tpt, WPS (Power+5G are hardware).
- On factory reset, `files/etc/uci-defaults/99-dir819-label-defaults`
  reproduces all of the above.

Working factory image: the `…-factory.bin` asset on the latest
[GitHub Release](https://github.com/sadiqquadri/openwrt-dir-819-a1/releases)
(flash via TBS recovery). Build it yourself with `build/build.sh`.
