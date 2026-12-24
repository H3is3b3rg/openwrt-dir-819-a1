# Changes in this fork

Based on [sadiqquadri/openwrt-dir-819-a1](https://github.com/sadiqquadri/openwrt-dir-819-a1)
at commit `bafc4d6fc75e0ff5eca338c5005a842bc17a46d0`. The port itself (boot format, flash
layout, recovery method) is the work of Sadiq Ahmed Mohiuddin Quadri. License: GPL-2.0.

> **Status: NOT tested on hardware.** Do not flash unless you can reach the
> bootloader recovery page over Ethernet and have a stock recovery image ready.

## Fixed

| Area | Before | Now |
|---|---|---|
| `sysupgrade` | `dd bs=3M` reading from a pipe gets short reads, so the kernel partition was written corrupted | `iflag=fullblock` with 64 KB blocks; checked byte for byte against a real image (on a PC, with GNU dd) |
| Keeping settings on upgrade | Backup was never passed to `mtd` | Passed with `-j`, as OpenWrt's default upgrade does |
| Ethernet MAC | Hardcoded to the original author's unit | Read from the device (`0x10526`) |
| Wi-Fi MACs | Taken from the chip's template EEPROM, so likely identical on every unit | Derived per device: LAN +0, 2.4 GHz +1, 5 GHz +2, WAN +3, the scheme seen on a stock unit |
| Login | Blank `root` password plus a blank `Admin` account, advertised on the login page | `root` password is the Wi-Fi key printed on the label; `Admin` removed |
| LAN address | `192.168.0.1`, which clashes with many ISP modems | `192.168.50.1` |
| Low memory (64 MB) | Default Wi-Fi queue limits up to 20 MB | About 1.7 MB per radio, following the idea in openwrt/openwrt PR #25733 |
| Channel selection | Could restart Wi-Fi every 6 hours | Only at boot |

## Added

- SQM/CAKE (`sqm-scripts`, `luci-app-sqm`), installed but **disabled**: set your own rates.
- Build checks: enough flash erase blocks for settings, SQM present, no hardcoded MAC.

## Removed

- On-device auto-updater and its rollback script.
- Package manager (`apk`) and CA certificates. With SQM included, keeping them left only four
  64 KB erase blocks; jffs2 needs at least five, so settings would be lost on every reboot.
  Packages cannot be installed on the device: add them to `build/build.sh` instead.
- Scheduled builds and automatic releases. Actions are pinned by commit hash.

## Still to confirm on hardware

1. The image boots.
2. MAC at `0x10526` and radio calibration at `0x10220` / `0x10012` are valid on other units.
3. `sysupgrade` keeps settings.
4. Wi-Fi stays stable under load, and SQM keeps up with the line.

## Notes

- **Never use `sysupgrade` from the original 25.12.7 image**; install through the recovery page.
- Turn off *software flow offloading* before enabling SQM, otherwise traffic can bypass it.
- The Wi-Fi region is set to Brazil (`BR`). Change it to your country.
