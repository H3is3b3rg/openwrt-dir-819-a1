# DIR-819 A1 — Bootloader Recovery Dry-Run (offline guide)

> ## ✅ RESULT (2026-07-05): recovery mode CONFIRMED on this unit
>
> The TBS bootloader has an **HTTP web recovery**:
>
> - **Trigger:** power off → hold reset → power on while holding → keep
>   holding ~15 s → release. The router stays in recovery indefinitely
>   (verified >10 min) instead of booting stock.
> - **Address:** `192.168.1.1/24` (bootloader-hardcoded; independent of the
>   stock LAN config, which was 192.168.2.1). MAC in recovery: same as
>   stock, `ec:ad:e0:38:c7:7c`.
> - **Interface:** answers **ARP + HTTP (port 80) only**. Does NOT answer
>   ICMP ping (ping sweeps show it "down" — probe with ARP or curl). No
>   TFTP server (probed), no TFTP client behaviour, no traffic emitted —
>   fully silent listener.
> - **UI:** "Update Firmware" page, multipart POST, file field `filename`
>   — saved at `evidence/bootloader-recovery-page.html`.
> - **LED signature in recovery:** power + 2.4 GHz + WPS steady, 5 GHz off.
> - **Exit without flashing:** just power-cycle; stock boots (flash
>   untouched).
> - **Probe from macOS** (en5 = the USB Ethernet adapter, needs an alias on
>   192.168.1.x — turn Wi-Fi off first if your Wi-Fi LAN overlaps):
>   `curl --interface en5 -i http://192.168.1.1/`
> - Normal boots are bootloader-silent (no every-boot recovery window);
>   stock takes ~55 s to boot and then chatters mDNS.
> - **Accepted image format — VERIFIED end-to-end 2026-07-05.** The recovery
>   validates checksums and **refuses malformed images without writing**
>   (rejects SHRS-encrypted and raw-decrypted alike: *"Checksum validation
>   failed"*), so a bad upload cannot brick. A correctly packaged stock image
>   was uploaded, written, and **booted back to working stock** — full
>   Ethernet-only unbrick confirmed. Accepted format:
>
>   ```
>   [ 144-byte update_hdr_t header ]   image_checksum over the body
>   [ kernel+rootfs, image_len bytes ] NO trailing language packs
>   [ 4-byte tail file_checksum ]      over header+body
>   ```
>
>   Checksum = length-appended, complemented CRC, reflected 0xedb88320 table
>   applied MSB-first (POSIX cksum-style; NOT zlib CRC32) — see
>   `tbs_dlink.c` (private dir-819-a1-device-evidence repo). Build one from a decrypted stock image with
>   `tools/mk-tbs-recovery.py`; upload with
>   `curl --interface en5 -F 'filename=@img' http://192.168.1.1/`. The reply
>   *"New software is being programmed…"* means accepted; it reboots in ~90 s.
>   **OpenWrt's own factory.bin (built by tbs_dlink) is already in this exact
>   format**, so it flashes through the same recovery page directly.
>
> The original (pre-result) procedure follows, kept for re-runs on other
> units.

Self-contained procedure to answer one question **without flashing anything**:

> Does the TBS bootloader on this DIR-819 A1 expose a recovery mode over
> Ethernet (TFTP or HTTP) that can be triggered without a serial console?

If yes → a failed OpenWrt flash is recoverable with just a USB-C→Ethernet
adapter. If no → **do not flash this unit without a serial adapter**; a bad
flash would only be recoverable with an SPI flash programmer.

Background: the `u-boot` and `factory` partitions are read-only and survive
any flash, so the bootloader always runs. The unknown is whether it will talk
to you blind. No public source documents a recovery mode for this bootloader
(checked: OpenWrt PR #3862, the TBS-routers forum thread, the anlix port, the
GPL drop, the decrypted stock image). Generic "D-Link recovery GUI at
192.168.0.1" advice found online is from *other* D-Link platforms with
different bootloaders — do not assume it applies.

---

## Facts already established (2026-07-05)

| | |
|---|---|
| Mac Ethernet interface | `en5` ("USB 10/100/1000 LAN", MAC `00:e0:4c:68:09:5f`) |
| DIR-819 stock LAN IP (STOCK_IP) | **192.168.2.1** — user-configured, not factory default. After the first reset-hold run (B/C) factory-resets the config, expect stock to come back at **192.168.0.1** instead. Both are monitored. |
| DIR-819 MAC | **`ec:ad:e0:38:c7:7c`** ← tcpdump marker |
| DIR-819 stock web UI | `WebServer` → `/cgi-bin/webproc` (TBS), fw dated 2020-02-07 |
| DIR-819 stock DHCP | active, hands out 192.168.2.x |
| DIR-819 stock boot time | measure in the Baseline run (typically 30–60 s) |

> ⚠️ Do NOT confuse the DIR-819 with your internet router. The device seen
> at `192.168.1.1` (MAC `64:fb:92:9b:ab:4d`, Boa web server, domain
> `bbrouter`) during guide preparation was the **internet-access router**,
> not the DIR-819. Unplug en5 from any other network before starting — the
> DIR-819 must be the **only** device on that cable, or every
> interpretation rule below is invalid. And never run the reset-hold tests
> with the internet router connected: they would factory-wipe it.

If the adapter re-enumerates on another port after replugging, find it again:

```sh
networksetup -listallhardwareports        # look for "USB 10/100/1000 LAN"
ifconfig en5 | grep status                # "active" = link up
```

---

## Step 0 — identify the DIR-819's stock IP (once)

Cable: adapter → DIR-819 **LAN port**, DIR-819 powered, booted ~60 s.
Nothing else on the wire.

```sh
sudo ipconfig set en5 DHCP                 # let the DIR-819 hand you a lease
sleep 15
ipconfig getpacket en5 | grep -E "yiaddr|server_identifier|router"
arp -an | grep en5                         # note the DIR-819's IP and MAC
```

- `server_identifier` / `router` = the DIR-819's stock LAN IP.
- The MAC next to it in `arp -an` = the DIR-819's MAC — your tcpdump marker.
- No lease? Set `sudo ipconfig set en5 MANUAL 192.168.0.2 255.255.255.0`
  and try `ping -b en5 192.168.0.1` (always `-b en5` — see Rule 3), then the
  same on 192.168.1.x.

Record both values here before continuing:

- DIR-819 stock IP: `__________` (call it STOCK_IP below)
- DIR-819 MAC: `__________`

If STOCK_IP is neither 192.168.1.1 nor 192.168.0.1, pass it to the ping
logger as a target by editing `T1=` in `tools/dryrun-pinglog.sh` — keep
192.168.0.1 as the other target (bootloaders often sit on the factory
default even when stock was reconfigured).

---

## Rules (read first)

1. **Characterize only. Upload nothing.** During these tests, never answer a
   TFTP request with a file, never `tftp put`, never submit a file to a
   recovery web page. If the bootloader fetches/receives an image it may
   write it to flash immediately — feeding it the wrong format is how you
   create the brick you're testing for. This session only *records* what the
   bootloader asks for.
2. **Holding reset while stock is running factory-resets the DIR-819's
   settings.** Export its config from the stock web UI first if you care
   (probably not, since you're about to flash it).
3. **Wi-Fi may stay connected** (handy for internet access during the test)
   — tcpdump and the ping logger are pinned to en5, so Wi-Fi cannot
   contaminate them. But the home network overlaps the candidate subnets
   (verified 2026-07-05): the **Wi-Fi LAN is 192.168.0.x** (main router at
   192.168.0.1 — the same address as the DIR-819's factory default!), and a
   second wired router ("bbrouter") lives at 192.168.1.1. So **only
   interface-pinned tools count as evidence**: never use a browser or a
   bare `ping`/`curl` for probing — an unpinned `curl http://192.168.0.1/`
   reaches the Wi-Fi-side router, not the DIR-819.

   Because en0 (Wi-Fi) owns the unscoped 192.168.0.0/24 route, en5 probes
   to that subnet need an **interface-scoped route** on top of the alias:

   ```sh
   sudo route add -ifscope en5 -net 192.168.0.0/24 -interface en5
   ```

   (Or simply turn Wi-Fi off while working with the DIR-819 at
   192.168.0.1.) Aliases must be added with the `netmask` keyword:
   `sudo ifconfig en5 alias 192.168.0.2 netmask 255.255.255.0`.

---

## Setup (once per sitting)

Cable: adapter → **LAN port** on the router.

```sh
# 1. Static IP on STOCK_IP's subnet (DHCP dies when the bootloader is
#    running). STOCK_IP is 192.168.2.1, so:
sudo ipconfig set en5 MANUAL 192.168.2.10 255.255.255.0

# 2. Alias on the D-Link factory-default subnet (common bootloader home):
sudo ifconfig en5 alias 192.168.0.2 255.255.255.0

# Do NOT also alias 192.168.1.x while Wi-Fi is connected — your Wi-Fi LAN
# is 192.168.1.x and a duplicate en5 route can hijack the Mac's internet
# traffic. If evidence later points at a 192.168.1.x bootloader, turn
# Wi-Fi off first, then: sudo ifconfig en5 alias 192.168.1.10 255.255.255.0

# Verify — expect an inet line per subnet:
ifconfig en5 | grep "inet "
```

Open **two terminals** and leave both running through ALL tests:

**Terminal 1 — packet watcher (primary evidence):**

```sh
sudo tcpdump -i en5 -n -e -l -Q in | tee ~/dir819-dryrun.txt
```

- `-Q in` = only packets *received* on en5 (the router talking), not the
  Mac's own chatter.
- `-e` = show MAC addresses, so you can attribute packets.
- Output is timestamped and saved to `~/dir819-dryrun.txt`.

**Terminal 2 — reachability logger (timing evidence):**

```sh
cd /Users/sadiq/Downloads/openwrt-dir-819-a1
./tools/dryrun-pinglog.sh
```

Prints a timestamped line whenever 192.168.2.1 (STOCK_IP) or 192.168.0.1
changes between UP/down, pinned to en5 (Wi-Fi can't fake a result). Log:
`~/dir819-pinglog.txt`.

---

## The test runs

Before each run, type a marker so the logs are easy to split later — in a
third terminal:

```sh
echo "=== $(date '+%H:%M:%S') RUN <name> — power applied now ===" >> ~/dir819-dryrun.txt
```

(or just note the wall-clock second you apply power; tcpdump lines carry
timestamps.)

### Run 0 — Baseline (learn what "stock booting" looks like)

Unplug power, wait 5 s, plug back in. **Don't touch reset.** Watch ~90 s.

Record: seconds from power-on until (a) first packet in tcpdump, (b)
`STOCK_IP -> UP` in the ping log. That's your stock boot time. Everything
in later runs that happens well before this is the bootloader.

### Run A — early-boot window

Repeat Run 0, but scrutinize the **first 10 seconds** in tcpdump. Some
bootloaders emit a TFTP request or ARP probe on every boot before loading
the kernel.

### Run B — reset held through power-on (~15 s)

Power off → press and **hold reset** → apply power while holding → keep
holding ~15 s → release. Watch 30 s. Note any unusual LED pattern while
holding (steady-blinking power LED etc. = recovery-mode hint).

### Run C — long hold (~30 s)

Same as B but hold reset a full 30 s after power-on. Watch 60 s.

### If all of A–C are silent (before the stock-boot traffic starts)

- **Other subnets:** some bootloaders sit on 10.10.10.x or 192.168.2.x. You
  don't need to guess IPs to *detect* it — tcpdump sees ARPs from any subnet.
  Silence in tcpdump = silence, full stop.
- **WAN port:** move the cable to the WAN port and repeat runs A–C (some
  bootloaders serve only one port). The ping targets stay the same.
- **HTTP probe during the reset-hold window** (NOT a browser — browsers
  route via Wi-Fi and hit the wrong device):

  ```sh
  curl -s -m 2 --interface en5 -i http://<STOCK_IP>/ | head -20
  curl -s -m 2 --interface en5 -i http://192.168.0.1/ | head -20
  ```

  Any HTTP response here is en5-only, i.e. genuinely from the DIR-819. A
  response while reset is held (or seconds after power-on) = recovery web
  server; save the output. If you later want to *view* a recovery page in a
  browser, turn Wi-Fi off first.

---

## Reading the tcpdump output

Packets from the DIR-819 MAC you recorded in Step 0 are the router. (The
bootloader might use a slightly different MAC — any packet arriving on en5
is the DIR-819 regardless, since it is the only device on that wire. The
example lines below use `64:fb:92:…` as a stand-in for its MAC.)

**Jackpot — bootloader is a TFTP client:**

```
09:12:03.4 64:fb:92:… > ff:ff:…, ARP, Request who-has 192.168.0.66 tell 192.168.0.1
09:12:03.5 64:fb:92:… > 00:e0:4c:…, IPv4, 192.168.0.1.2048 > 192.168.0.66.69: TFTP, RRQ "recovery.bin" octet
```

Record: the **server IP it wants** (here 192.168.0.66 — if it's not one of
your two configured IPs, add it: `sudo ifconfig en5 alias <ip>
255.255.255.0` and re-run), the **filename** (here `recovery.bin`), and the
**bootloader's own IP**. This fully characterizes Method B. Stop here —
don't serve the file yet.

**Bootloader looking for a server (ARP only):**

```
ARP, Request who-has 192.168.0.x tell 192.168.0.1
```

In the first seconds of boot or during reset-hold → a recovery client
exists. Give the Mac the IP being asked for and re-run to see what protocol
follows.

**Bootloader listening (TFTP/HTTP server mode):** no spontaneous packets,
but the ping log shows `-> UP` within ~3 s of power-on or while reset is
held (long before stock's boot time from Run 0). Try the en5-pinned curl
probe from the section above; note which IP answered and when. Don't upload.

**BOOTP/DHCP from the router early in boot:**

```
IPv4, 0.0.0.0.68 > 255.255.255.255.67: BOOTP/DHCP, Request from 64:fb:92:…
```

Also a recovery indicator (bootloader wants an address). Record it.

**Ignore (this is stock, not the bootloader):** anything at/after the
stock-boot time from Run 0 — gratuitous ARP for STOCK_IP, mDNS/SSDP/IGMP
multicast, DHCP *offers* (server→you), IPv6 router advertisements.

**Timing rule of thumb:** bootloader activity happens in the first ~1–5 s
after power-on (or while reset is held). Stock activity starts at the time
you measured in Run 0. The gap between them is usually 20+ seconds — easy to
tell apart.

---

## Verdict

| Observation | Meaning | Next step |
|---|---|---|
| TFTP RRQ seen | Recovery exists; filename + IPs known | Ethernet-only unbrick is viable. Plan the *served-file* dry-run carefully (image format is the remaining unknown — likely candidates: raw kernel, 90-byte TBS-header factory.bin, or SHRS stock image). |
| ARP/BOOTP in bootloader window | Recovery client exists, protocol TBD | Re-run with the requested IP configured; capture what follows. |
| Ping UP in bootloader window / recovery web page | Recovery server exists | Note IP + page contents (view-source, save it). Don't upload. |
| Silence in all runs, both ports | No blind Ethernet recovery | **Don't flash without serial.** With no serial adapter, a bad flash means an SPI programmer or a dead router. |

## What to save / bring back

- `~/dir819-dryrun.txt` (tcpdump, primary)
- `~/dir819-pinglog.txt` (timing)
- Stock boot time from Run 0, LED observations, which runs you did on which
  port

## Cleanup (restore normal networking)

```sh
# drop whichever alias(es) you added in Setup, e.g.:
sudo ifconfig en5 -alias 192.168.1.10
sudo ipconfig set en5 DHCP                # back to DHCP
```
