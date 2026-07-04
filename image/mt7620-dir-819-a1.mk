# D-Link DIR-819 A1 — OpenWrt image recipe (snippet)
#
# Merge into: target/linux/ramips/image/mt7620.mk
#
# VERIFIED BUILT on OpenWrt 25.12.5 (ramips/mt7620) — produces:
#   *-squashfs-sysupgrade.bin   (flash from OpenWrt)
#   *-initramfs-kernel.bin      (TFTP-boot into RAM for the initial install)
#
# Install path (no factory image needed): TFTP-boot the initramfs via U-Boot,
# then `sysupgrade` the sysupgrade.bin. See docs/image-recipe.md.

define Device/dlink_dir-819-a1
  SOC := mt7620a
  IMAGE_SIZE := 7872k
  DEVICE_VENDOR := D-Link
  DEVICE_MODEL := DIR-819
  DEVICE_VARIANT := A1
  DEVICE_PACKAGES := kmod-mt76x0e
  KERNEL := $(KERNEL_DTB)
  IMAGE/sysupgrade.bin := append-kernel | pad-to 1900544 | append-rootfs | \
	pad-rootfs | append-metadata | check-size
endef
TARGET_DEVICES += dlink_dir-819-a1

# --- OPTIONAL: D-Link/TBS "factory" image (for flashing FROM stock) ----------
# NOT enabled above. It needs the external `tbs_dlink` host tool AND its boot
# correctness is UNVERIFIED (the 144-byte D-Link header vs OpenWrt's
# denx,uimage split — needs on-hardware confirmation). The bundled tbs_dlink is
# also buggy: it mallocs (ksize+rsize) and reads the whole image into it, so it
# MUST be given -k/-r (hex) large enough to hold the padded image or it spins.
# If you want to try it, add the tool (reference/anlix/tbs_dlink.{c,h}) and:
#
#   define Build/tbs-dlink
#   	$(STAGING_DIR_HOST)/bin/tbs_dlink $(1) $@
#   endef
#
#   # inside Device/dlink_dir-819-a1:
#   IMAGES += factory.bin
#   IMAGE/factory.bin := append-kernel | pad-to 1900544 | append-rootfs | \
#   	pad-rootfs | tbs-dlink -k 0x1D0000 -r 0x5D0000 -g CA -m DIR819 -p DIR-819
#
# Region/model/product (CA / DIR819 / DIR-819) are verified from the stock
# firmware header (docs/verification.md).
