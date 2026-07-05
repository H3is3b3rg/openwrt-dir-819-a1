#!/bin/bash
# OpenWrt MAIN (snapshot) build-env setup on a case-sensitive volume (/build).
set -e
export DEBIAN_FRONTEND=noninteractive
echo ">>> [1/4] apt deps"
apt-get update -qq
apt-get install -y -qq \
  build-essential clang flex bison g++ gawk \
  gettext git libncurses-dev libssl-dev python3 python3-setuptools \
  rsync unzip zlib1g-dev file wget swig time sudo ca-certificates >/dev/null
echo ">>> [2/4] non-root build user"
id builder >/dev/null 2>&1 || useradd -m -s /bin/bash builder
chown -R builder:builder /build
echo ">>> [3/4] clone OpenWrt main (snapshot)"
sudo -u builder bash -euc '
  cd /build
  [ -d openwrt/.git ] || git clone -b main --single-branch --depth 1 \
    https://github.com/openwrt/openwrt.git openwrt
  cd openwrt
  echo "HEAD: $(git log --oneline -1)"
'
echo ">>> [4/4] feeds update+install"
sudo -u builder bash -euc '
  cd /build/openwrt
  ./scripts/feeds update -a >/dev/null 2>&1
  ./scripts/feeds install -a >/dev/null 2>&1
  echo "feeds done"
'
echo "SETUP_DONE"
