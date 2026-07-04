# Building the DIR-819 A1 OpenWrt image

**Status: builds successfully on OpenWrt 25.12.5 (ramips/mt7620).** Produces a
flashable `sysupgrade.bin` and an `initramfs-kernel.bin`. The DTS compiles clean
and the image fits the 8 MiB flash.

## Environment

OpenWrt must build on a **case-sensitive Linux filesystem**. On macOS (APFS is
case-insensitive) use Docker with a **named volume** for the tree — a bind mount
to the Mac filesystem will fail the prereq check. Apple Silicon (arm64) works;
no `*-multilib` packages are needed.

```sh
docker volume create owrt-vol
docker run -d --name owrt-build \
  -v owrt-vol:/build \                       # case-sensitive tree lives here
  -v "$PWD":/repo:ro \                        # this repo (DTS, tool, recipe)
  -v /tmp/owrt-out:/out \                     # logs + extracted images
  debian:bookworm sleep infinity
```

## Steps

`build/setup.sh` and `build/patch.sh` automate this (run them inside the container
as a non-root user):

1. **setup.sh** — apt deps, create a `builder` user, clone OpenWrt `v25.12.5`
   into `/build`, `./scripts/feeds update -a && install -a`.
2. **patch.sh** — copy the DTS into `target/linux/ramips/dts/`, add `tbs_dlink`
   as a `tools/` host package (harmless; only needed for the optional factory
   image), append the `Device/dlink_dir-819-a1` recipe to `mt7620.mk`, write a
   minimal `.config`, `make defconfig`.
3. **build** — `make -j$(nproc)`.

```sh
docker exec -d -u builder owrt-build bash -c 'bash /out/setup.sh > /out/setup.log 2>&1'
# wait for SETUP_DONE, then:
docker exec -u builder owrt-build bash -c 'cd /build && bash /repo/build/patch.sh'
docker exec -u builder owrt-build bash -c 'cd /build/openwrt && make -j$(nproc)'
```

Outputs land in `/build/openwrt/bin/targets/ramips/mt7620/`.

## Result (25.12.5)

| Image | Size | Purpose |
|-------|------|---------|
| `...-squashfs-sysupgrade.bin` | 7,471,377 B | flash from OpenWrt (`sysupgrade`) |
| `...-initramfs-kernel.bin` | 6,278,904 B | TFTP-boot into RAM for first install |

`sysupgrade` metadata: `supported_devices=["dlink,dir-819-a1"]`, version
`25.12.5`. Package list in `build/manifest.txt`; hashes in `build/SHA256SUMS`.

## Notes / gotchas hit during bring-up

- **Case-sensitive FS** — the #1 blocker on macOS (see above).
- **25.12 DTS conventions** — radio EEPROM + MAC use `nvmem-cells`/`nvmem-layout`
  (not the old `ralink,mtd-eeprom`/`mtd-mac-address`), and LEDs use
  `function`/`color`. The DTS here already follows these.
- **factory.bin dropped** — the `tbs_dlink` header tool is buggy (spins unless
  given `-k`/`-r` sized to fit) and a header-wrapped factory image isn't verified
  to boot under `denx,uimage`. Not needed for the TFTP-initramfs install path.
- **Kernel size** — the 25.12 kernel fits under the `pad-to 1900544` cap; if a
  future/heavier config overflows it, raise the pad value.
