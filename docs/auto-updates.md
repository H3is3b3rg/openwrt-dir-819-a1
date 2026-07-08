# Automated updates

This port isn't in upstream OpenWrt, so "update" means **rebuild the image from
these patches on a newer OpenWrt and reflash**. Two pieces do that:

## 1. Build + publish (GitHub Actions) — `.github/workflows/build.yml`

Runs `build/build.sh` on an **ARM64 runner** (`ubuntu-26.04-arm`), which:
applies the port (DTS, load-addr patch, LZMA lc3/lp0, board.d, split-partition
`platform_do_upgrade`, `files/`, drops `kmod-mt7603`), builds, and **verifies
boot-critical invariants** — LZMA props `0x5d`, load addr `0x80010000`,
`mt7603`-free manifest, factory-header checksums, kernel fits its partition. If
any gate fails the job errors and **nothing is published** (fail-closed).

On success it publishes a GitHub **Release**:
- immutable `‹channel›-‹rev›` (e.g. `snapshot-r0-abc1234`) — the rollback target,
- moving `latest-‹channel›` — what the device polls.

By default it tracks **OpenWrt main (snapshots)**. A cheap `check` job runs
**weekly** (~15 s) and only starts the ~50-min `build` job when **main's HEAD has
advanced** past the last published snapshot — so no wasted builds if main hasn't
moved. (`channel=release`, via manual dispatch, instead tracks the newest final
`vX.Y.Z` tag and gates on a new release.) Also triggers on **push** to
`build/ files/ dts/ tools/` and manual **Run workflow** (blank ref = main for
snapshot / latest tag for release; or pass `main`/a tag; `force` rebuilds even if
unchanged). Free on public repos. These images are for **manual flashing** —
on-device auto-update is off by default.

> If GitHub hasn't yet GA'd the `ubuntu-26.04-arm` image, switch `runs-on` to
> `ubuntu-24.04-arm` (one line).

## 2. On-device auto-flash + rollback

Config: `/etc/config/autoupdate` (`enabled`, `channel` snapshot|release,
`repo`, `keep_config`, `auto_rollback`, `health_wait`).

- **`dir819-autoupdate`** (cron, daily 03:30): compares the published
  `image-rev.txt` to the running revision; if different, downloads the image and
  runs the **pre-flash gate** — sha256 match, LZMA props `0x5d`, and
  `sysupgrade -T` (board/metadata/size compat). Only then does it write a
  rollback breadcrumb and `sysupgrade` (config preserved by default).
- **`dir819-bootcheck`** (init, each boot): if the last boot flashed an update,
  it waits out a grace period checking health (ubus, rpcd, LAN up, both radios
  up — WAN not required). Healthy → confirmed. Unhealthy → downloads the
  previous version and reflashes it.

### What rollback can and cannot do

This board has a **single** kernel+rootfs slot (no A/B), a full 8 MB flash (no
room to stash a backup image), and a bootloader with no failsafe we control.

- ✅ **Boots-but-broken** (driver/service/network regression) → auto-rolled-back
  by re-downloading the last good release.
- ❌ **Dead kernel** (won't boot) → nothing on the device can help; recover with
  the **TBS recovery web page over Ethernet** (see `docs/recovery-dryrun.md` /
  `INSTALL.md`). The pre-flash gate + verified CI builds make this unlikely.

On-device auto-update is **off by default** (`enabled=0`) — on this single-slot
device a bad auto-flash that breaks networking can't self-roll-back (rollback
needs the network it just lost), so updates are manual. If you opt back in
(`uci set autoupdate.settings.enabled=1; uci commit`), it defaults to
`channel=snapshot` (matches what CI publishes); set `channel=release` for stable
tags.

## Bootstrap

The **currently running image predates this** (no updater, no HTTPS libs). So:
1. Merge this; CI (or Run-workflow) publishes a release with the updater baked in.
2. Flash that image **once** over WiFi (LuCI → Flash image, or `sysupgrade`).
3. From then on the device self-updates on its channel, with rollback.
