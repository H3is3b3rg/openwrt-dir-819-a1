#!/bin/bash
# Integrate DIR-819 A1 into the OpenWrt 25.12 tree. Idempotent.
set -e
OW=/build/openwrt
cd "$OW"

echo ">>> [1] DTS"
cp /repo/dts/mt7620a_dlink_dir-819-a1.dts target/linux/ramips/dts/

echo ">>> [2] tbs_dlink host-tool package"
mkdir -p tools/tbs_dlink/src
cp /repo/reference/anlix/tbs_dlink.c tools/tbs_dlink/src/
cp /repo/reference/anlix/tbs_dlink.h tools/tbs_dlink/src/
cat > tools/tbs_dlink/Makefile <<'EOF'
include $(TOPDIR)/rules.mk

PKG_NAME:=tbs_dlink
PKG_VERSION:=1
PKG_RELEASE:=1

include $(INCLUDE_DIR)/host-build.mk

define Host/Prepare
	mkdir -p $(HOST_BUILD_DIR)
	$(CP) ./src/tbs_dlink.c ./src/tbs_dlink.h $(HOST_BUILD_DIR)/
endef

define Host/Configure
endef

define Host/Compile
	$(HOSTCC) $(HOST_CFLAGS) -o $(HOST_BUILD_DIR)/tbs_dlink $(HOST_BUILD_DIR)/tbs_dlink.c
endef

define Host/Install
	$(INSTALL_DIR) $(STAGING_DIR_HOST)/bin
	$(INSTALL_BIN) $(HOST_BUILD_DIR)/tbs_dlink $(STAGING_DIR_HOST)/bin/tbs_dlink
endef

define Host/Clean
	rm -rf $(HOST_BUILD_DIR)
endef

$(eval $(call HostBuild))
EOF
grep -q "tools-y += tbs_dlink" tools/Makefile || \
  sed -i '/^tools-y += automake$/a tools-y += tbs_dlink' tools/Makefile
echo "  tools/Makefile: $(grep -c 'tbs_dlink' tools/Makefile) ref"

echo ">>> [3] device recipe in mt7620.mk"
MK=target/linux/ramips/image/mt7620.mk
if ! grep -q "dlink_dir-819-a1" "$MK"; then
{
  echo ""
  echo "define Build/tbs-dlink"
  printf '\t$(STAGING_DIR_HOST)/bin/tbs_dlink $(1) $@\n'
  echo "endef"
  echo ""
  echo "define Device/dlink_dir-819-a1"
  echo "  SOC := mt7620a"
  echo "  IMAGE_SIZE := 7872k"
  echo "  DEVICE_VENDOR := D-Link"
  echo "  DEVICE_MODEL := DIR-819"
  echo "  DEVICE_VARIANT := A1"
  echo "  DEVICE_PACKAGES := kmod-mt76x0e"
  echo "  KERNEL := \$(KERNEL_DTB)"
  # factory.bin (tbs_dlink) intentionally omitted — buggy tool + unverified boot.
  # Install path is TFTP initramfs -> sysupgrade. See docs/image-recipe.md.
  echo "  IMAGE/sysupgrade.bin := append-kernel | pad-to 1900544 | append-rootfs | \\"
  echo "	pad-rootfs | append-metadata | check-size"
  echo "endef"
  echo "TARGET_DEVICES += dlink_dir-819-a1"
} >> "$MK"
fi
echo "  recipe present: $(grep -c dlink_dir-819-a1 "$MK")"

echo ">>> [4] configure (this device only)"
cat > .config <<'EOF'
CONFIG_TARGET_ramips=y
CONFIG_TARGET_ramips_mt7620=y
CONFIG_TARGET_ramips_mt7620_DEVICE_dlink_dir-819-a1=y
EOF
make defconfig >/dev/null 2>&1
grep -q "DEVICE_dlink_dir-819-a1=y" .config && echo "  device selected OK" || echo "  !! NOT selected"
echo PATCH_DONE
