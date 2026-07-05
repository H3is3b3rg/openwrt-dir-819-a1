# Installing OpenWrt on the D-Link DIR-819 A1

> ⚠️ **Not yet performed on real hardware.** The images build and are correct
> for this device, but the flash has not been done on a physical unit. The
> *general* procedure below is standard OpenWrt/ramips; the **device-specific
> bits** (exact U-Boot key/command, recovery IP/filename, MAC/EEPROM offsets)
> must be confirmed from the router's own U-Boot output. Read the whole thing
> before starting.

## The images

Download from [GitHub Releases](https://github.com/sadiqquadri/openwrt-dir-819-a1/releases)
— the `latest-release` tag (stable, recommended) or `latest-snapshot` (main build):

- `…-initramfs-kernel.bin` — a RAM-only OpenWrt you **TFTP-boot** (nothing is
  written to flash; safe to try).
- `…-squashfs-sysupgrade.bin` — the real image you **`sysupgrade`** onto flash
  once the initramfs OpenWrt is running.

**Strategy:** boot the initramfs over the network first (reversible), confirm it
works, *then* commit with `sysupgrade`. This avoids writing anything to flash
until you've seen OpenWrt run.

## Why not the stock web UI

The stock web UI only accepts D-Link **SHRS-encrypted** images (see
[docs/decryption.md](docs/decryption.md)), so it will reject these. Installation
goes through **U-Boot over Ethernet (TFTP)**. Do **not** try to flash over Wi-Fi.

## What you need

- An **Ethernet cable** + a way to plug it into your computer (USB-C→Ethernet on
  a modern Mac). Wi-Fi cannot be used for any of this.
- A **TFTP server** on your computer serving the image files.
- Ability to set a **static IP** on your computer.
- *Strongly recommended:* a **USB-TTL serial adapter** (~$3) on header **J2**
  (`115200 8N1`). Without it you're flashing blind; with it you see exactly what
  U-Boot wants and recovery is trivial. See [docs/findings.md](docs/findings.md).

## Safety / recovery first

- The `u-boot` and `factory` partitions are **read-only** and are never written
  by an OpenWrt flash, so a bad firmware image = a non-booting kernel, **not a
  brick** — you re-run the TFTP recovery.
- **Before overwriting stock**, confirm you can reach the bootloader's TFTP
  recovery over Ethernet *while stock still boots*. If recovery answers now, it
  will answer after a failed flash.
- Keep a copy of the stock firmware (`DIR-819 A1.bin`) to restore if you ever
  want to go back — see [Reverting to stock](#reverting-to-stock).

---

## Method A — with serial console (recommended)

1. **Wire up:** USB-TTL to J2 (TX↔RX crossed, common GND), open a terminal at
   `115200 8N1`. Set your computer to a static IP, e.g. `192.168.1.10/24`.
2. **Serve the image:** run a TFTP server in the folder holding the images
   (e.g. `sudo dnsmasq --enable-tftp --tftp-root=$(pwd) --port=0
   --interface=<eth>` or any TFTP server).
3. **Interrupt U-Boot:** power on the router and, in the serial console, hit the
   interrupt key the moment it prompts (often a specific key like `4`, `t`, or
   any key — **watch the log; it tells you**). You'll get a U-Boot prompt.
4. **Check the environment** (do not assume — read it):
   ```
   printenv        # note ipaddr / serverip / load address / boot commands
   help            # list available commands (tftpboot? bootm?)
   ```
5. **Load and boot the initramfs into RAM:**
   ```
   setenv ipaddr 192.168.1.1
   setenv serverip 192.168.1.10
   tftpboot 0x82000000 openwrt-ramips-mt7620-dlink_dir-819-a1-initramfs-kernel.bin
   bootm 0x82000000
   ```
   Use the **load address and command your U-Boot actually supports** (from step
   4). If it uses `bootz`/a different address, adjust accordingly.
6. OpenWrt boots in RAM. Connect Ethernet to a LAN port; the device is at
   **`192.168.1.1`** (`ssh root@192.168.1.1`, no password on first boot).
7. **Verify, then commit to flash** — see [After boot](#after-boot).

## Method B — HTTP recovery without serial (verified 2026-07-05)

The TBS bootloader's recovery mode was **confirmed on real hardware** — see
[docs/recovery-dryrun.md](docs/recovery-dryrun.md) and
`evidence/bootloader-recovery-page.html`. It is a **web upload page, not
TFTP** (the bootloader runs no TFTP server and fetches nothing):

1. Power off → press and **hold Reset** → power on while holding → keep
   holding **~15 s** → release. The router stays in recovery indefinitely
   (LEDs: power + 2.4 GHz + WPS steady, 5 GHz off; nothing is emitted on the
   wire).
2. Set your computer to a static IP on **`192.168.1.x`** (e.g.
   `192.168.1.10/24`). The bootloader is hardcoded at **`192.168.1.1`**,
   regardless of the stock LAN setting.
3. It answers **ARP and HTTP only — it does not reply to ping**. Verify with
   `curl -i http://192.168.1.1/` (an "Update Firmware" page), not ping.
4. Upload the image via the form ("Update Software", multipart POST, field
   `filename`, no serial needed):
   `curl --interface en5 -F 'filename=@<image>' http://192.168.1.1/`.
   Reply *"New software is being programmed…"* = accepted; it writes flash
   and reboots in ~90 s. Reply *"Checksum validation failed"* = rejected,
   nothing written (safe — try a correctly formatted image).
5. To leave recovery without flashing anything: just power-cycle.

**Accepted image format (verified end-to-end on hardware 2026-07-05):**
`144-byte update_hdr_t header + kernel/rootfs (image_len) + 4-byte tail
CRC`, using the TBS length-appended complemented CRC (see `tbs_dlink.c` in the
private `sadiqquadri/dir-819-a1-device-evidence` repo; NOT zlib CRC32). The
recovery **validates and refuses malformed images without writing**, so a bad
upload can't brick it.

- **Stock revert image:** `tools/decrypt-shrs.sh "DIR-819 A1.bin" dec.bin`
  then `tools/mk-tbs-recovery.py dec.bin stock-recovery.bin`. (A raw
  decrypted image or the encrypted `DIR-819 A1.bin` are both **rejected** —
  they lack the tail CRC / native header the bootloader checks.)
- **OpenWrt:** the build's `factory.bin` (packed by `tbs_dlink`) is already
  in this exact format — upload it to the recovery page directly.

---

## After boot

Once the initramfs OpenWrt is running (`192.168.1.1`):

1. **Sanity-check the hardware** — this also resolves the DTS `TODO`s:
   ```
   cat /proc/mtd                     # confirm u-boot/config/factory/firmware offsets
   hexdump -C /dev/mtd$(...factory)  | head   # MAC + EEPROM location
   dmesg | grep -iE "mt7620|mt7610|eeprom|mac|error"
   iw dev ; ifconfig -a              # both radios + ports present?
   ```
   If the MAC is wrong or a radio is missing, the offsets in the DTS need
   adjusting (`macaddr@4` vs `0x28`, `eeprom@8000`) — fix, rebuild, re-flash.
2. **Commit to flash:**
   ```
   scp openwrt-ramips-mt7620-dlink_dir-819-a1-squashfs-sysupgrade.bin root@192.168.1.1:/tmp/
   ssh root@192.168.1.1
   sysupgrade -n /tmp/openwrt-ramips-mt7620-dlink_dir-819-a1-squashfs-sysupgrade.bin
   ```
   `-n` = don't keep settings (there are none to keep on a fresh install). The
   router writes flash and reboots into OpenWrt permanently.
3. **First setup:** browse to `http://192.168.1.1` (LuCI) or SSH in, **set a root
   password**, then configure Wi-Fi/network.

Verify the file before flashing — download the image and `sha256sums` from
the same [GitHub Release](https://github.com/sadiqquadri/openwrt-dir-819-a1/releases),
then:
```
sha256sum -c sha256sums
```

## Reverting to stock

The bootloader survives, so revert via the same HTTP recovery:

1. Enter recovery (hold Reset through power-on ~15 s); the page is at
   `http://192.168.1.1/` (Method B above).
2. Build the stock recovery image (verified working):
   ```
   tools/decrypt-shrs.sh "DIR-819 A1.bin" dec.bin
   tools/mk-tbs-recovery.py dec.bin stock-recovery.bin
   ```
3. Upload it: `curl --interface en5 -F 'filename=@stock-recovery.bin'
   http://192.168.1.1/`. On *"New software is being programmed…"* it writes
   and reboots to stock in ~90 s.

This exact round-trip was validated on hardware (2026-07-05), so reverting
is known-good.

## Quick reference

| | |
|---|---|
| Serial | J2 header, `115200 8N1` |
| Default OpenWrt IP | `192.168.1.1` (LAN) |
| First login | `root`, no password (set one immediately) |
| Flash from OpenWrt | `sysupgrade -n <…-sysupgrade.bin>` |
| Recover a bad flash | hold Reset through power-on ~15 s → `http://192.168.1.1/` upload page (no ping reply; ARP/HTTP only) |
