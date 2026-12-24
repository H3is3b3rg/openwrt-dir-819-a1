#!/usr/bin/env bash
# Reproducible DIR-819 A1 image build. Applies the port's patches on top of a
# given OpenWrt ref, builds, VERIFIES boot-critical invariants, and emits the
# factory (TBS recovery) + sysupgrade images with checksums.
#
# Used by CI (.github/workflows/build.yml) and locally. Self-contained: pass the
# OpenWrt ref and an output dir; everything else is derived from this repo.
#
#   OPENWRT_REPO   git URL         (default https://github.com/openwrt/openwrt)
#   OPENWRT_REF    branch/tag/sha  (default main)
#   OUT_DIR        artifact dir    (default <repo>/artifacts)
#   OPENWRT_DIR    build tree      (default <repo>/.openwrt-build)
#   JOBS           make -j         (default nproc)
#
# Exit non-zero on any build OR verification failure -> CI publishes nothing.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OPENWRT_REPO="${OPENWRT_REPO:-https://github.com/openwrt/openwrt}"
OPENWRT_REF="${OPENWRT_REF:-main}"
OUT_DIR="${OUT_DIR:-$REPO/artifacts}"
OW="${OPENWRT_DIR:-$REPO/.openwrt-build}"
JOBS="${JOBS:-$(nproc)}"

KSIZE=0x300000        # kernel mtd  (3145728)
RSIZE=0x4b0000        # rootfs mtd
KPAD=3145728          # = KSIZE, sysupgrade kernel pad boundary

log(){ echo ">>> $*"; }

# --- 0. fetch/refresh OpenWrt -------------------------------------------------
if [ ! -d "$OW/.git" ]; then
  log "cloning $OPENWRT_REPO @ $OPENWRT_REF"
  git clone --filter=blob:none "$OPENWRT_REPO" "$OW"
fi
git config --global --add safe.directory "$OW" 2>/dev/null || true
git -C "$OW" fetch origin "$OPENWRT_REF" --tags
git -C "$OW" checkout -f FETCH_HEAD 2>/dev/null || git -C "$OW" checkout -f "$OPENWRT_REF"
git -C "$OW" reset --hard
git -C "$OW" clean -fdx feeds.conf* 2>/dev/null || true
OW_REV="$(git -C "$OW" rev-parse --short HEAD)"
log "OpenWrt at $OW_REV"

cd "$OW"

# --- 1. feeds -----------------------------------------------------------------
./scripts/feeds update -a >/dev/null
./scripts/feeds install -a >/dev/null

# --- 2. DTS -------------------------------------------------------------------
log "[dts]"
cp "$REPO/dts/mt7620a_dlink_dir-819-a1.corrected.dts" \
   target/linux/ramips/dts/mt7620a_dlink_dir-819-a1.dts

# --- 3. kernel load address 0x80010000 (quilt patch, survives re-prepare) -----
log "[loadaddr patch]"
PDIR="$(ls -d target/linux/ramips/patches-* 2>/dev/null | head -1)"
[ -n "$PDIR" ] || { echo "no ramips kernel patches dir"; exit 1; }
printf '%s\n' \
'--- a/arch/mips/ralink/Platform' \
'+++ b/arch/mips/ralink/Platform' \
'@@ -1,2 +1,2 @@' \
'-load-$(CONFIG_SOC_MT7620)	+= 0xffffffff80000000' \
'+load-$(CONFIG_SOC_MT7620)	+= 0xffffffff80010000' \
' cflags-$(CONFIG_SOC_MT7620)	+= -I$(srctree)/arch/mips/include/asm/mach-ralink/mt7620' \
  > "$PDIR/999-dir819-mt7620-loadaddr.patch"

# --- 4. LZMA lc3/lp0 (bootloader decompressor needs props 0x5d) ---------------
log "[lzma props]"
sed -i 's|Build/lzma-no-dict,-lc1 -lp2 -pb2|Build/lzma-no-dict,-lc3 -lp0 -pb2|' \
  include/image-commands.mk

# --- 5. device recipe (raw-LZMA kernel; padded sysupgrade for split upgrade) --
log "[recipe]"
MK=target/linux/ramips/image/mt7620.mk
python3 - "$MK" <<'PY'
import sys,re
p=sys.argv[1]; s=open(p).read()
s=re.sub(r'\n# >>> DIR819 START.*?# <<< DIR819 END\n','\n',s,flags=re.S)
open(p,'w').write(s)
PY
cat >> "$MK" <<'EOF'
# >>> DIR819 START
define Device/dlink_dir-819-a1
  SOC := mt7620a
  IMAGE_SIZE := 7680k
  DEVICE_VENDOR := D-Link
  DEVICE_MODEL := DIR-819
  DEVICE_VARIANT := A1
  # 5G MT7610 driver + LuCI + wifi. 2.4G uses the SoC rt2800soc MAC.
  # No package manager or CA bundle: the overlay needs that flash space.
  DEVICE_PACKAGES := kmod-mt76x0e luci-light wpad-basic-mbedtls \
	-apk-mbedtls -libustream-mbedtls -ca-bundle
  KERNEL := $(KERNEL_DTB)
  IMAGE/sysupgrade.bin := append-kernel | pad-to 3145728 | append-rootfs | \
	pad-rootfs | append-metadata | check-size
endef
TARGET_DEVICES += dlink_dir-819-a1
# <<< DIR819 END
EOF

# --- 6. board.d switch config -------------------------------------------------
log "[board.d]"
python3 - target/linux/ramips/mt7620/base-files/etc/board.d/02_network <<'PY'
p=__import__('sys').argv[1]; s=open(p).read()
if "dlink,dir-819-a1" not in s:
    s=s.replace("\tdlink,dir-806a-b1|\\\n",
                "\tdlink,dir-819-a1|\\\n\tdlink,dir-806a-b1|\\\n",1)
if "eth0/address)\" 3)" not in s:
    a="\thiwifi,hc5661|\\\n\thiwifi,hc5761|\\\n"
    assert s.count(a)==1, "02_network: MAC anchor not found"
    s=s.replace(a,"\tdlink,dir-819-a1)\n\t\twan_mac=$(macaddr_add \"$(cat /sys/class/net/eth0/address)\" 3)\n\t\t;;\n"+a,1)
open(p,'w').write(s)
assert s.count("dlink,dir-819-a1")==2, "02_network: board entries missing"
PY

# --- 7. sysupgrade support (split kernel/rootfs) ------------------------------
log "[sysupgrade platform.sh]"
python3 - target/linux/ramips/mt7620/base-files/lib/upgrade/platform.sh <<'PY'
import sys
p=sys.argv[1]; s=open(p).read()
case='''	dlink,dir-819-a1)
		# Separate NOR partitions: kernel (mtd "kernel", 0x300000) + rootfs
		# (mtd "rootfs"). Image = kernel padded to 0x300000 then rootfs. Config
		# lives in the separate rootfs_data overlay (untouched here).
		# fullblock is required: a plain dd gets short reads from the pipe and writes a corrupt kernel.
		get_image "$1" | dd bs=65536 count=48 iflag=fullblock 2>/dev/null | mtd write - kernel || exit 1
		if [ -n "$UPGRADE_BACKUP" ]; then
			get_image "$1" | dd bs=65536 skip=48 iflag=fullblock 2>/dev/null | mtd -j "$UPGRADE_BACKUP" write - rootfs || exit 1
		else
			get_image "$1" | dd bs=65536 skip=48 iflag=fullblock 2>/dev/null | mtd write - rootfs || exit 1
		fi
		;;
'''
if "dlink,dir-819-a1)" not in s:
    s=s.replace('\t*)\n\t\tdefault_do_upgrade "$1"\n\t\t;;',
                case+'\t*)\n\t\tdefault_do_upgrade "$1"\n\t\t;;',1)
    open(p,'w').write(s)
assert "dlink,dir-819-a1)" in open(p).read(), "platform.sh case not inserted"
PY

# --- 8. custom files ----------------------------------------------------------
log "[files]"
mkdir -p files
cp -a "$REPO/files/." files/

# --- 9. config + build --------------------------------------------------------
log "[config]"
cat > .config <<EOF
CONFIG_TARGET_ramips=y
CONFIG_TARGET_ramips_mt7620=y
CONFIG_TARGET_ramips_mt7620_DEVICE_dlink_dir-819-a1=y
CONFIG_PACKAGE_luci-light=y
CONFIG_PACKAGE_wpad-basic-mbedtls=y
CONFIG_PACKAGE_kmod-mt76x0e=y
# CONFIG_PACKAGE_apk-mbedtls is not set
# CONFIG_PACKAGE_libustream-mbedtls is not set
# CONFIG_PACKAGE_ca-bundle is not set
CONFIG_PACKAGE_sqm-scripts=y
CONFIG_PACKAGE_luci-app-sqm=y
CONFIG_PACKAGE_tc-tiny=y
# CONFIG_PACKAGE_kmod-mt7603 is not set
EOF
make defconfig >/dev/null
grep -q "DEVICE_dlink_dir-819-a1=y" .config || { echo "device not selected"; exit 1; }

log "[build -j$JOBS]  (this is the long part)"
make -j"$JOBS" FORCE_UNSAFE_CONFIGURE=1 || {
  echo "build failed; retrying single-threaded for a clean error";
  make -j1 V=s FORCE_UNSAFE_CONFIGURE=1; exit 1; }

# --- 10. pack factory (TBS recovery) image ------------------------------------
log "[pack factory]"
B=bin/targets/ramips/mt7620
SYS="$(ls "$B"/*-squashfs-sysupgrade.bin)"
FWTOOL="$(find staging_dir/host build_dir/host -name fwtool -type f 2>/dev/null | head -1)"
cp "$SYS" /tmp/dir819-body.bin
"$FWTOOL" -t -i /tmp/dir819-meta.json /tmp/dir819-body.bin   # strip sysupgrade metadata
python3 "$REPO/tools/tbs-dlink-pack.py" /tmp/dir819-body.bin \
  "$B/openwrt-ramips-mt7620-dlink_dir-819-a1-factory.bin" \
  --ksize "$KSIZE" --rsize "$RSIZE" -g CA -m DIR819 -p DIR-819

# --- 11. VERIFY boot-critical invariants (fail closed) ------------------------
log "[verify]"
FAIL=0
chk(){ if eval "$2"; then echo "  ok: $1"; else echo "  FAIL: $1"; FAIL=1; fi; }

FACT="$B/openwrt-ramips-mt7620-dlink_dir-819-a1-factory.bin"
KBIN="build_dir/target-mipsel_24kc_musl/linux-ramips_mt7620/dlink_dir-819-a1-kernel.bin"
MAN="$(ls "$B"/*.manifest)"
props(){ od -An -j "${2:-0}" -N1 -t x1 "$1" | tr -d ' '; }

chk "kernel LZMA props 0x5d (lc3/lp0)"      '[ "$(props "$SYS" 0)" = 5d ]'
chk "factory kernel@144 LZMA props 0x5d"    '[ "$(props "$FACT" 144)" = 5d ]'
chk "load addr 0x80010000 in target kernel" 'grep -q 0xffffffff80010000 "$(find build_dir -path "*target-*linux-ramips*linux-*/arch/mips/ralink/Platform"|head -1)"'
chk "kmod-mt7603 absent from manifest"      '! grep -q mt7603 "$MAN"'
chk "kmod-mt76x0e present (5G driver)"       'grep -q kmod-mt76x0e "$MAN"'
chk "kernel fits 0x300000 partition"        '[ "$(stat -c%s "$KBIN")" -le '"$KPAD"' ]'
chk "sysupgrade metadata names this board"  'grep -q "dlink,dir-819-a1" /tmp/dir819-meta.json'
chk "factory header total = 0x7b0000"       'od -An -j20 -N4 -t x1 "$FACT" | tr -d " " | grep -qi "00007b00"'
SQ="$(ls build_dir/target-mipsel_24kc_musl/linux-ramips_mt7620/root.squashfs* 2>/dev/null | head -1)"
chk "SQM/CAKE included"                     'grep -q "^kmod-sched-cake" "$MAN" && grep -q "^sqm-scripts" "$MAN"'
# jffs2 refuses to mount with fewer than 5 erase blocks (64 KB each) and keeps
# about 3 in reserve. Too few and the router forgets its settings on reboot.
RSTART=0x330000
SQSIZE="$([ -n "$SQ" ] && stat -c%s "$SQ" || echo 999999999)"
OVL=$(( (RSTART + RSIZE) / 65536 - (RSTART + SQSIZE + 65535) / 65536 ))
echo "  overlay erase blocks: $OVL (squashfs $SQSIZE bytes)"
chk "at least 7 erase blocks for settings"   '[ "$OVL" -ge 7 ]'
chk "no hardcoded MAC in the DTS"            '! grep -q "local-mac-address" target/linux/ramips/dts/mt7620a_dlink_dir-819-a1.dts'
[ "$FAIL" = 0 ] || { echo "VERIFICATION FAILED — not publishing"; exit 1; }

# --- 12. collect artifacts ----------------------------------------------------
log "[collect -> $OUT_DIR]"
mkdir -p "$OUT_DIR"
cp "$B"/openwrt-ramips-mt7620-dlink_dir-819-a1-squashfs-sysupgrade.bin \
   "$B"/openwrt-ramips-mt7620-dlink_dir-819-a1-initramfs-kernel.bin \
   "$B"/openwrt-ramips-mt7620-dlink_dir-819-a1-factory.bin \
   "$B"/openwrt-ramips-mt7620-dlink_dir-819-a1.manifest \
   "$OUT_DIR"/
( cd "$OUT_DIR" && sha256sum openwrt-*.bin openwrt-*.manifest > sha256sums )
# revision stamps the updater/publisher read
echo "$OW_REV" > "$OUT_DIR/openwrt-rev.txt"
echo "$OPENWRT_REF" > "$OUT_DIR/openwrt-ref.txt"   # the ref built (e.g. v24.10.3) - CI's new-release check compares this
# image-rev = DISTRIB_REVISION, straight from getver.sh (authoritative; the
# device compares this). MUST be non-empty or the release-asset upload 400s.
IMG_REV="$(./scripts/getver.sh 2>/dev/null | tr -d '[:space:]')"
[ -n "$IMG_REV" ] || IMG_REV="$OW_REV"
echo "$IMG_REV" > "$OUT_DIR/image-rev.txt"
echo "image-rev=$IMG_REV"

log "DONE  (OpenWrt $OW_REV)"
cat "$OUT_DIR/sha256sums"
