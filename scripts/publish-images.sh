#!/bin/sh
# Copy source-build artifacts into images-custom/ with OpenWrt and custom
# version numbers in the filenames.
#
# Usage: scripts/publish-images.sh <custom-version> [source-dir] [dest-dir]
# Example: scripts/publish-images.sh v2

set -eu

CUSTOM_VERSION="${1:?usage: $0 <custom-version> [source-dir] [dest-dir]}"
SRC="${2:-build/openwrt-src/bin/targets/ramips/mt7621}"
DEST="${3:-images-custom}"

[ -f "$SRC/profiles.json" ] || {
	echo "missing $SRC/profiles.json" >&2
	exit 1
}

read_version() {
	python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$SRC/profiles.json" "$1"
}

OPENWRT_VERSION=$(read_version version_number)
OPENWRT_CODE=$(read_version version_code)

SRC_BASE="openwrt-ramips-mt7621-tplink_re350-v1"
BASE="openwrt-${OPENWRT_VERSION}-custom-${CUSTOM_VERSION}-ramips-mt7621-tplink_re350-v1"

mkdir -p "$DEST"

for suffix in squashfs-factory.bin squashfs-sysupgrade.bin initramfs-kernel.bin; do
	src="$SRC/$SRC_BASE-$suffix"
	[ -f "$src" ] || {
		echo "missing $src" >&2
		exit 1
	}
	cp -f "$src" "$DEST/$BASE-$suffix"
done

cp -f "$SRC/$SRC_BASE.manifest" "$DEST/$BASE.manifest"

cat > "$DEST/VERSION" <<EOF
OpenWrt ${OPENWRT_VERSION} (${OPENWRT_CODE})
Custom build ${CUSTOM_VERSION}
Published $(date -u +%Y-%m-%dT%H:%M:%SZ)
Target: ramips/mt7621
Profile: tplink_re350-v1
EOF

(cd "$DEST" && {
	if [ -f sha256sums ]; then
		grep -F -v -- "$BASE" sha256sums || true
	fi
	sha256sum "$BASE"*.bin
} | sort -k2 > sha256sums.new && mv sha256sums.new sha256sums)

echo "Published $BASE-* to $DEST"
