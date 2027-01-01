#!/usr/bin/env bash
set -euo pipefail

# CI/source build for TP-Link RE350 v1 custom OpenWrt image.
# Produces sanitized public artifacts (example Wi-Fi key).

OPENWRT_VERSION="${OPENWRT_VERSION:-25.12.7}"
OPENWRT_GIT_REF="${OPENWRT_GIT_REF:-v${OPENWRT_VERSION}}"
BUILD_DIR="${BUILD_DIR:-$PWD/build/openwrt-src}"
CUSTOM_VERSION="${CUSTOM_VERSION:-ci}"
JOBS="${JOBS:-$(nproc)}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "==> OpenWrt ${OPENWRT_VERSION} (${OPENWRT_GIT_REF})"
echo "==> Build dir: ${BUILD_DIR}"

if [ ! -d "$BUILD_DIR/.git" ]; then
	mkdir -p "$(dirname "$BUILD_DIR")"
	# CI caches build/openwrt-src/dl, so BUILD_DIR may exist and be non-empty
	# without being a checkout; git clone refuses a non-empty target. Clone
	# next to it and move the cached downloads in afterwards.
	if [ -d "$BUILD_DIR/dl" ]; then
		mv "$BUILD_DIR/dl" "$BUILD_DIR.dl-cache"
	fi
	rm -rf "$BUILD_DIR"
	git clone --depth 1 --branch "$OPENWRT_GIT_REF" \
		https://github.com/openwrt/openwrt.git "$BUILD_DIR"
	if [ -d "$BUILD_DIR.dl-cache" ]; then
		rm -rf "$BUILD_DIR/dl"
		mv "$BUILD_DIR.dl-cache" "$BUILD_DIR/dl"
		echo "==> Restored cached downloads"
	fi
else
	echo "==> Reusing existing OpenWrt checkout"
fi

cd "$BUILD_DIR"

echo "==> Updating feeds"
./scripts/feeds update -a
./scripts/feeds install -a

echo "==> Applying patches"
apply_patch() {
	local p="$1" strip="$2" dir="${3:-.}"
	echo "  - $(basename "$p")"
	if patch -d "$dir" --dry-run -N -p"$strip" < "$p" >/dev/null 2>&1; then
		patch -d "$dir" -N -p"$strip" < "$p"
	elif patch -d "$dir" --dry-run -R -p"$strip" < "$p" >/dev/null 2>&1; then
		echo "    (already applied)"
	else
		echo "    ERROR: patch does not apply cleanly: $p" >&2
		patch -d "$dir" --dry-run -N -p"$strip" < "$p" || true
		return 1
	fi
}

# LuCI patches (paths like feeds/luci/... in patch)
apply_patch "$ROOT/patches/0002-luci-flash-reconnect.patch" 0
apply_patch "$ROOT/patches/0003-luci-password-notice.patch" 0
apply_patch "$ROOT/patches/0004-luci-setpassword-timeout.patch" 0

# Target patch
apply_patch "$ROOT/patches/0005-ramips-re350-fix-led-netdev-names.patch" 1

# OpenWrt wifi-scripts patch (post-25.12.7 fix from openwrt-25.12)
apply_patch "$ROOT/patches/0006-wifi-scripts-emit-a-raw-64-hex-PSK-unquoted-for-station-mode.patch" 1

# mt76 patches: copy into package patch dir (applied during package build)
mkdir -p package/kernel/mt76/patches
for p in "$ROOT"/patches/0077-*.patch "$ROOT"/patches/0078-*.patch "$ROOT"/patches/02*.patch; do
	echo "  - copy $(basename "$p")"
	cp -f "$p" package/kernel/mt76/patches/
done

# Ensure mt76 package release matches repo (backport series marker)
if grep -q '^PKG_RELEASE:=' package/kernel/mt76/Makefile; then
	sed -i 's/^PKG_RELEASE:=.*/PKG_RELEASE:=14/' package/kernel/mt76/Makefile
fi

echo "==> Installing files overlay (sanitized wireless config)"
rm -rf files
cp -a "$ROOT/files" files
cp -f "$ROOT/examples/wireless.example" files/etc/config/wireless
echo "$CUSTOM_VERSION" > files/etc/re350-version

echo "==> Config"
cp -f "$ROOT/configs/re350-v1.diffconfig" .config
make defconfig

echo "==> Download"
make download -j"$JOBS"

echo "==> Build"
make -j"$JOBS" V=sc

echo "==> Publish artifacts"
cd "$ROOT"
scripts/publish-images.sh "$CUSTOM_VERSION" "$BUILD_DIR/bin/targets/ramips/mt7621" images-public

echo "==> Done"
ls -lh "$ROOT/images-public/"*"${CUSTOM_VERSION}"* "$ROOT/images-public/sha256sums" "$ROOT/images-public/VERSION"
