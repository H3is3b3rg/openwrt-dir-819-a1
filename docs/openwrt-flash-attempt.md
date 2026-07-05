# OpenWrt flash attempt via TBS recovery — result (2026-07-05)

**Outcome (updated): OpenWrt main now BOOTS and runs fully — WiFi, LuCI, LAN
192.168.0.1, WAN DHCP. See docs/hardware-facts.md for the four fixes that
cracked it. The "does not boot" notes below are the historical first attempt.**

## What was done

1. Built OpenWrt **main** (HEAD `9716066`, kernel 6.18.37) for `dlink_dir-819-a1`
   in a Debian container (`build/setup-main.sh` + a patched recipe). The stock
   `tbs_dlink` host tool **spins** on this image size, so the `factory.bin` was
   packed instead with `tools/tbs-dlink-pack.py` (a faithful, non-buggy
   reimplementation of `tbs_dlink.c:CreateImgFile`). Header fields + both CRCs
   verified; artifacts in `build-main/targets/ramips/mt7620/`.
2. Entered recovery (hold Reset through power-on ~15 s), uploaded
   `…-factory.bin` to `http://192.168.1.1/`. Recovery **accepted** it
   (*"New software is being programmed…"*) and wrote flash.
3. Result: link came up (device powered) but **total network silence** — no
   ping, no ARP, no HTTP, no boot chatter across a 4-min watch + two tcpdump
   windows, on 192.168.0.x / 192.168.1.x / 192.168.2.x / 10.10.10.x.
4. Re-entered recovery, flashed `stock-recovery.bin` → stock booted normally at
   `192.168.0.1`. **Full revert confirmed (again).**

## Why it didn't boot (best analysis, unconfirmed without serial)

The port has an internal contradiction the build masks:

- The DIR-819 TBS bootloader boots like stock: reads the 144-byte
  `update_hdr_t` at flash `0x50000`, loads a **raw LZMA** kernel at
  `kernel_offset`. It is **not** standard U-Boot `bootm` (stock has no uImage).
- So the kernel must be raw LZMA — the repo's `KERNEL := $(KERNEL_DTB)` is
  correct for booting. **But** the DTS firmware partition is `denx,uimage`,
  which needs a **uImage** for `mtdsplit-uimage` to locate the rootfs. Raw LZMA
  + `denx,uimage` cannot coexist: even if the kernel boots, rootfs isn't found.

Total silence suggests the kernel didn't boot at all (a rootfs-only failure
usually still brings the PHY up). The unknowns that decide the fix —
does the bootloader strip the header on write? what load address does it expect
for the raw LZMA kernel? — are readable in ~2 min on a serial console and
effectively unknowable without one.

## What a serial-equipped next attempt would resolve

1. Watch the boot log: does it parse `update_hdr_t`, what does it load/where,
   does it reach the kernel, where does it stop.
2. From that: pick raw-LZMA vs uImage, header-stripped vs not, and set the DTS
   rootfs split (fixed offset or a matching splitter) accordingly.
3. Or skip factory entirely: `tftpboot` the initramfs into RAM (reversible),
   verify hardware, then `sysupgrade` — the canonical, low-risk path the repo
   recommends, which also needs serial to drive U-Boot.

## Reusable artifacts from this attempt

- `tools/tbs-dlink-pack.py` — reliable TBS factory-image packer (replaces the
  spinning `tbs_dlink`).
- `build-main/targets/ramips/mt7620/` — the built main images (factory does not
  boot as-is; kept for the serial-equipped retry).
- Build env: container `dir819build` + volume `dir819_build` (OpenWrt main tree,
  patched, toolchain built — reusable for fast rebuilds).
