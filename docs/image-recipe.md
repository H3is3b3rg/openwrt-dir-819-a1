# DIR-819 A1 — OpenWrt image recipe & build

The recipe snippet is [`../image/mt7620-dir-819-a1.mk`](../image/mt7620-dir-819-a1.mk);
merge it into `target/linux/ramips/image/mt7620.mk` of an OpenWrt checkout.

## The D-Link/TBS header (`tbs_dlink`)

D-Link/TBS firmware carries a 144-byte header (`update_hdr_t` in
`../reference/anlix/tbs_dlink.h`) — a CRC, kernel/rootfs offsets & sizes, and
ASCII product/model/region/version fields. The stock bootloader and web UI
validate it, so **`factory.bin` must carry it**; `sysupgrade.bin` does not (it is
raw firmware-partition content).

Verified against your firmware (`docs/verification.md`): the header the tool
writes matches your image's real header, and its flags map to your unit:

```
-p DIR-819    product     (header @0x30 = "DIR-819")
-m DIR819     model_name  (header @0x70 = "DIR819")
-g CA         region      (header @0x80 = "CA")
```

### Build the host tool
`tbs_dlink` is not in mainline OpenWrt. Before building:
1. copy `reference/anlix/tbs_dlink.{c,h}` → `tools/firmware-utils/src/`
2. add a `tbs_dlink` target to `tools/firmware-utils/Makefile`

Otherwise the `tbs-dlink` build step fails.

## Build

```sh
# in an OpenWrt source tree, after adding the DTS, the .mk snippet, and the tool:
cp .../mt7620a_dlink_dir-819-a1.dts target/linux/ramips/dts/
make menuconfig      # Target: ramips / mt7620 ; select D-Link DIR-819 A1
make -j$(nproc)
# outputs:
#   bin/targets/ramips/mt7620/*dlink_dir-819-a1-squashfs-factory.bin
#   bin/targets/ramips/mt7620/*dlink_dir-819-a1-squashfs-sysupgrade.bin
```

### Kernel-size caveat
`pad-to 1900544` caps the kernel at ~1856 KiB. Modern OpenWrt kernels can exceed
this. If the build errors at `pad-to`, raise the value in the recipe (the DTS uses
a single combined `firmware` partition with `mtdsplit-uimage`, so no matching DTS
change is needed — the splitter scans for the rootfs).

## Flash (Ethernet only — see docs/findings.md §8)

1. **Validate recovery first**: put the router in U-Boot TFTP recovery over
   Ethernet and confirm it responds *before* overwriting stock.
2. TFTP the `factory.bin` via U-Boot recovery. (The stock web UI will reject it —
   it wants an SHRS-encrypted image; the raw OpenWrt image is not.)
3. Thereafter use `sysupgrade.bin` from within OpenWrt.

`u-boot` and `factory` stay read-only, so a bad flash = non-booting kernel,
recoverable via the same TFTP path — not a brick.
