#!/usr/bin/env bash
#
# Build the minimal LuCI OpenWrt image (no Status module) for the TP-Link RE350 v1.
#
# Usage:
#   ./scripts/build-minimal-image.sh
#   WORKDIR=/tmp/my-build ./scripts/build-minimal-image.sh
#
# Extra make arguments can be passed through, e.g.:
#   ./scripts/build-minimal-image.sh FILES=/path/to/overlay
#
set -euo pipefail

VERSION="${OPENWRT_VERSION:-25.12.6}"
TARGET="ramips/mt7621"
PROFILE="tplink_re350-v1"
IB_NAME="openwrt-imagebuilder-${VERSION}-ramips-mt7621.Linux-x86_64"
IB_URL="https://ftp.halifax.rwth-aachen.de/openwrt/releases/${VERSION}/targets/ramips/mt7621/${IB_NAME}.tar.zst"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${WORKDIR:-/tmp/re350-openwrt-build}"
OUT="$ROOT/images"
IB_DIR="$WORK/$IB_NAME"

# Firmware slot for the RE350 v1 (0x5e0000).
MAX_IMAGE_SIZE=6160384

# Minimal package set. The leading "-pkg" entries remove packages that are
# pulled in by the default target/router profile but are not usable or needed
# in this bridged AP/repeater image.
PACKAGES="\
-ppp -ppp-mod-pppoe -kmod-ppp -kmod-pppoe -kmod-pppox -kmod-slhc \
-odhcp6c -odhcpd-ipv6only -dnsmasq -dropbear -firewall4 -nftables \
-kmod-nft-offload -kmod-nft-core -kmod-nft-fib -kmod-nft-nat \
-kmod-nf-conntrack -kmod-nf-conntrack6 -kmod-nf-flow -kmod-nf-log \
-kmod-nf-log6 -kmod-nf-nat -kmod-nf-reject -kmod-nf-reject6 -kmod-nfnetlink \
-libmnl0 -libnftnl11 -ubi-utils -procd-seccomp -procd-ujail \
-apk -apk-mbedtls -libmbedtls -ca-bundle -uclient-fetch -libustream-mbedtls \
-kmod-crypto-hw-eip93 -wpad-basic-mbedtls -iw \
wpad-mini relayd luci-base luci-mod-network luci-mod-system \
luci-theme-bootstrap uhttpd uhttpd-mod-ubus luci-proto-relay"

command -v curl >/dev/null || { echo "curl is required" >&2; exit 1; }
command -v tar >/dev/null || { echo "tar is required" >&2; exit 1; }
command -v zstd >/dev/null || { echo "zstd is required (tar --zstd)" >&2; exit 1; }

mkdir -p "$WORK" "$OUT"

if [ ! -d "$IB_DIR" ]; then
    echo "Downloading Image Builder: $IB_URL"
    curl -fL --retry 3 --connect-timeout 30 \
        -o "$WORK/$IB_NAME.tar.zst" "$IB_URL"
    echo "Extracting..."
    tar --zstd -xf "$WORK/$IB_NAME.tar.zst" -C "$WORK"
else
    echo "Using existing Image Builder: $IB_DIR"
fi

echo "Building $PROFILE for $TARGET..."
make -C "$IB_DIR" image \
    PROFILE="$PROFILE" \
    PACKAGES="$PACKAGES" \
    BIN_DIR="$WORK/out" \
    "$@"

FACTORY="$WORK/out/openwrt-${VERSION}-ramips-mt7621-${PROFILE}-squashfs-factory.bin"
SYSUPGRADE="$WORK/out/openwrt-${VERSION}-ramips-mt7621-${PROFILE}-squashfs-sysupgrade.bin"

for f in "$FACTORY" "$SYSUPGRADE"; do
    [ -f "$f" ] || { echo "Missing output: $f" >&2; exit 1; }
    size="$(stat -c%s "$f")"
    if [ "$size" -gt "$MAX_IMAGE_SIZE" ]; then
        echo "ERROR: $(basename "$f") is $size bytes, limit is $MAX_IMAGE_SIZE" >&2
        exit 1
    fi
    printf '%s: %s bytes (%s bytes free)\n' \
        "$(basename "$f")" "$size" "$((MAX_IMAGE_SIZE - size))"
done

cp -f "$FACTORY" "$SYSUPGRADE" "$OUT/"
cp -f "$WORK/out/"*.manifest "$OUT/" 2>/dev/null || true
cp -f "$WORK/out/"*.bom.cdx.json "$OUT/" 2>/dev/null || true
cp -f "$WORK/out/profiles.json" "$OUT/" 2>/dev/null || true

(
    cd "$OUT"
    sha256sum \
        "$(basename "$FACTORY")" \
        "$(basename "$SYSUPGRADE")" \
        > sha256sums
)

echo
echo "Images copied to: $OUT"
echo "Checksums:"
cat "$OUT/sha256sums"
