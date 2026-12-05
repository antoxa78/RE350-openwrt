#!/usr/bin/env bash
# Serve the v11 fallback factory image to the RE350 U-Boot TFTP recovery client.
# On this unit the reset button is broken; TFTP recovery requires J1 or SPI
# flash access.
#
# Run as root:
#   sudo ./scripts/recover-tftp.sh
#
# The PC must be connected by Ethernet to the RE350 LAN port.
# Power off the RE350, hold Reset, power it on, and keep holding Reset until
# the TFTP transfer starts.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${RE350_IMAGE:-$ROOT/images-custom/openwrt-25.12.6-custom-v11-ramips-mt7621-tplink_re350-v1-squashfs-factory.bin}"
IFACE="${IFACE:-enp2s0}"
SERVER_IP="${SERVER_IP:-192.168.0.66}"
TFTP_ROOT="${TFTP_ROOT:-/tmp/opencode/re350-tftp}"

if [ ! -f "$IMAGE" ]; then
	echo "missing image: $IMAGE" >&2
	exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
	echo "run this script as root: sudo $0" >&2
	exit 1
fi

mkdir -p "$TFTP_ROOT"

# U-Boot asks for a model-specific name; provide the common variants.
for name in \
	re350v1_tp_recovery.bin \
	RE350v1_tp_recovery.bin \
	re350_v1_tp_recovery.bin \
	re350v1_tp_recovery.bin \
	tp_recovery.bin \
	recovery.bin
do
	cp -f "$IMAGE" "$TFTP_ROOT/$name"
done

if ! ip -4 addr show dev "$IFACE" | grep -q "inet $SERVER_IP/"; then
	ip addr add "$SERVER_IP/24" dev "$IFACE"
fi
ip link set "$IFACE" up

echo
echo "Serving: $IMAGE"
echo "Interface: $IFACE    Server IP: $SERVER_IP"
echo "TFTP root: $TFTP_ROOT"
echo
echo "1. Connect the PC Ethernet cable to the RE350 LAN port."
echo "2. Power off the RE350."
echo "3. Hold Reset, power on, keep holding until the transfer starts."
echo "   Note: this unit's reset button is broken; use J1/SPI recovery access."
echo "4. Watch this log; the requested filename appears here."
echo

exec dnsmasq \
	--no-daemon \
	--port=0 \
	--interface="$IFACE" \
	--bind-interfaces \
	--enable-tftp \
	--tftp-root="$TFTP_ROOT" \
	--user=root \
	--log-queries \
	--log-dhcp
