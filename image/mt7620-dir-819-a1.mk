# D-Link DIR-819 A1 — OpenWrt image recipe (snippet)
#
# Merge these blocks into: target/linux/ramips/image/mt7620.mk
#
# Requires the `tbs_dlink` host tool (builds the D-Link/TBS 144-byte header).
# It is NOT in mainline OpenWrt — add reference/anlix/tbs_dlink.{c,h} to
# tools/firmware-utils/src/ and register it in tools/firmware-utils/Makefile,
# or the `tbs-dlink` build step below will fail.
#
# All parameters below are cross-verified against the real firmware / GPL source
# (see docs/verification.md): region/model/product from this unit's firmware
# header (CA / DIR819 / DIR-819); partition offsets from D-Link GPL ralink-flash.

define Build/tbs-dlink
	$(STAGING_DIR_HOST)/bin/tbs_dlink $(1) $@
endef

define Device/dlink_dir-819-a1
  SOC := mt7620a
  IMAGE_SIZE := 7872k
  DEVICE_VENDOR := D-Link
  DEVICE_MODEL := DIR-819
  DEVICE_VARIANT := A1
  DEVICE_PACKAGES := kmod-mt76x0e
  KERNEL := $(KERNEL_DTB)
  IMAGES += factory.bin
  # factory.bin carries the D-Link/TBS header so the STOCK bootloader/recovery
  # accepts it on the first flash. pad-to 1900544 (0x1D0000) fixes the kernel
  # region so tbs_dlink records the right kernel/rootfs offsets; mtdsplit-uimage
  # then scans past the padding to find the squashfs at runtime.
  IMAGE/factory.bin := append-kernel | pad-to 1900544 | append-rootfs | \
	pad-rootfs | tbs-dlink -g CA -m DIR819 -p DIR-819 | check-size
  # sysupgrade.bin is header-less (raw firmware-partition content).
  IMAGE/sysupgrade.bin := append-kernel | pad-to 1900544 | append-rootfs | \
	pad-rootfs | append-metadata | check-size
endef
TARGET_DEVICES += dlink_dir-819-a1

# NOTES / caveats (see docs/image-recipe.md):
#  * pad-to 1900544 = 0x1D0000 caps the kernel at ~1856 KiB. A large modern
#    OpenWrt kernel may exceed this; if the build errors on pad-to, raise this
#    value (and it stays consistent because the DTS uses a single combined
#    `firmware` partition with mtdsplit-uimage, not a fixed kernel partition).
#  * -g CA is this unit's region (verified from the firmware header). A unit
#    from another region needs its own code; via U-Boot TFTP recovery the region
#    check may not apply at all.
