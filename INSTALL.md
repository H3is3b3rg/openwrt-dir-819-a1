# Installing OpenWrt on the D-Link DIR-819 A1

> ⚠️ **Not yet performed on real hardware.** The images build and are correct
> for this device, but the flash has not been done on a physical unit. The
> *general* procedure below is standard OpenWrt/ramips; the **device-specific
> bits** (exact U-Boot key/command, recovery IP/filename, MAC/EEPROM offsets)
> must be confirmed from the router's own U-Boot output. Read the whole thing
> before starting.

## The images

From [`releases/25.12.5/targets/ramips/mt7620/`](releases/25.12.5/targets/ramips/mt7620/)
(stable; or `snapshots/…` for the main build):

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

## Method B — TFTP recovery without serial

Only if you have no serial adapter. Less certain, because the exact trigger and
filename are set by the TBS bootloader and are **not confirmed here**:

1. Set your computer to a static IP (commonly the recovery expects the PC at
   `192.168.0.x` **or** `192.168.1.x` — confirm for your unit).
2. Put the **initramfs** image in your TFTP root. The bootloader fetches a
   **fixed filename** — this is device-specific and unverified; likely candidates
   are a name embedded in U-Boot (check with serial, or community notes for the
   TBS/DIR-819 bootloader).
3. Power on while **holding the Reset button** for ~10 s to enter recovery; the
   bootloader TFTP-fetches the file and boots/writes it.
4. If the LEDs/behaviour don't indicate a fetch, recovery isn't triggering the
   way you assumed — **stop and get the serial adapter** rather than guessing.

> This is exactly the case the earlier porters got stuck on without serial.
> Method A is the reliable path.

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

Verify the file before flashing:
```
sha256sum -c releases/25.12.5/targets/ramips/mt7620/sha256sums
```

## Reverting to stock

The bootloader survives, so recovery is the same TFTP path in reverse:

1. Boot into U-Boot (serial) or the TFTP recovery.
2. TFTP the **decrypted** stock firmware image (regenerate it with
   `tools/decrypt-shrs.sh` from your `DIR-819 A1.bin`) and write it to the
   firmware partition — or, if the bootloader's recovery expects the D-Link
   header, use the original encrypted `DIR-819 A1.bin`.
3. Because the exact recovery format is unconfirmed, **do a recovery dry-run
   before you ever flash OpenWrt** so you know reverting works.

## Quick reference

| | |
|---|---|
| Serial | J2 header, `115200 8N1` |
| Default OpenWrt IP | `192.168.1.1` (LAN) |
| First login | `root`, no password (set one immediately) |
| Flash from OpenWrt | `sysupgrade -n <…-sysupgrade.bin>` |
| Recover a bad flash | re-run U-Boot TFTP with the initramfs image |
