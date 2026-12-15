#!/usr/bin/env bash
# Flash an OpenWrt sysupgrade image to the RE350 over SSH (dropbear).
#
# This is the reliable alternative to scripts/flash-v4-ubus.py: the ubus
# login-only session may lack the `file` ACL, and cgi-io uploads can be reset
# by uhttpd timeouts over Wi-Fi. SSH upload + local SHA256 verification avoids
# both.
#
# Usage:
#   RE350_PASSWORD='...' ./scripts/flash-ssh.sh
#   RE350_HOST=re350 RE350_REBOOT_HOST='re350 192.168.250.1' \
#       RE350_PASSWORD='...' ./scripts/flash-ssh.sh
#
# Options:
#   --check          upload and verify the image, then stop (does not flash)
#   --yes            do not ask for confirmation
#   --force          skip the board name check
#   --keep-settings  preserve /etc (sysupgrade without -n)
#
# Environment:
#   RE350_HOST            current management address (default re350; set the
#                         DHCP lease address if the host cannot resolve it)
#   RE350_REBOOT_HOST     address(es) polled after reboot, space-separated
#                         (default: 192.168.250.1 re350; v21 uses DHCP, so add
#                         the new lease or use the hostname if the main router
#                         resolves it)
#   RE350_IMAGE           sysupgrade image (default: current v24 image)
#   RE350_PASSWORD        root password (required)
#   RE350_KNOWN_HOSTS     known_hosts file to use (default: temporary file)
#   RE350_REBOOT_TIMEOUT  seconds to wait after reboot (default 300)
#   RE350_ASSUME_YES=1    same as --yes
#   RE350_KEEP_SETTINGS=1 same as --keep-settings
#
# The password is passed to ssh through SSH_ASKPASS, never on the command line.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOST="${RE350_HOST:-re350}"
REBOOT_HOSTS="${RE350_REBOOT_HOST:-192.168.250.1 re350}"
IMAGE="${RE350_IMAGE:-$ROOT/images-custom/openwrt-25.12.6-custom-v24-ramips-mt7621-tplink_re350-v1-squashfs-sysupgrade.bin}"
CHECK_ONLY=0
ASSUME_YES="${RE350_ASSUME_YES:-0}"
FORCE="${RE350_FORCE:-0}"
KEEP_SETTINGS="${RE350_KEEP_SETTINGS:-0}"

while [ $# -gt 0 ]; do
  case "$1" in
    --check) CHECK_ONLY=1 ;;
    --yes|-y) ASSUME_YES=1 ;;
    --force) FORCE=1 ;;
    --keep-settings) KEEP_SETTINGS=1 ;;
    -h|--help) sed -n '2,34p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

[ -n "${RE350_PASSWORD:-}" ] || {
  echo "set RE350_PASSWORD to the root password" >&2
  exit 1
}
export RE350_PASSWORD

[ -f "$IMAGE" ] || { echo "missing image: $IMAGE" >&2; exit 1; }
[ -s "$IMAGE" ] || { echo "empty image: $IMAGE" >&2; exit 1; }
for tool in ssh sha256sum curl; do
  command -v "$tool" >/dev/null || { echo "$tool is required" >&2; exit 1; }
done

TMP_ROOT="${TMPDIR:-/tmp}"
ASKPASS="$(mktemp "$TMP_ROOT/re350-askpass.XXXXXX")"
if [ -n "${RE350_KNOWN_HOSTS:-}" ]; then
  KNOWN="$RE350_KNOWN_HOSTS"
else
  KNOWN="$(mktemp "$TMP_ROOT/re350-known.XXXXXX")"
fi
cleanup() {
  rm -f "$ASKPASS"
  [ -n "${RE350_KNOWN_HOSTS:-}" ] || rm -f "$KNOWN"
}
trap cleanup EXIT

cat > "$ASKPASS" <<'EOF'
#!/bin/sh
printf '%s\n' "$RE350_PASSWORD"
EOF
chmod 700 "$ASKPASS"
export SSH_ASKPASS="$ASKPASS" SSH_ASKPASS_REQUIRE=force DISPLAY="${DISPLAY:-:0}"

SSH=(ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile="$KNOWN" \
     -o PreferredAuthentications=password -o PubkeyAuthentication=no \
     -o ConnectTimeout=5 -o ServerAliveInterval=15 -o ServerAliveCountMax=2)
if command -v setsid >/dev/null; then
  run_ssh() { setsid -w "${SSH[@]}" "$@"; }
else
  run_ssh() { "${SSH[@]}" -T "$@"; }
fi

echo "== target =="
BOARD="$(run_ssh "root@$HOST" 'cat /tmp/sysinfo/board_name 2>/dev/null || true')"
if [ "$BOARD" != "tplink,re350-v1" ] && [ "$FORCE" != 1 ]; then
  echo "unexpected board '$BOARD' on $HOST (use --force to override)" >&2
  exit 1
fi
echo "board:   $BOARD"
run_ssh "root@$HOST" '. /etc/openwrt_release; echo "release: $DISTRIB_RELEASE $DISTRIB_REVISION"'

LOCAL_HASH="$(sha256sum "$IMAGE" | awk '{print $1}')"
echo "image:   $IMAGE"
echo "sha256:  $LOCAL_HASH"

echo "== upload =="
run_ssh "root@$HOST" 'rm -f /tmp/firmware.bin'
run_ssh "root@$HOST" 'cat > /tmp/firmware.bin' < "$IMAGE"
REMOTE_HASH="$(run_ssh "root@$HOST" 'sha256sum /tmp/firmware.bin' | awk '{print $1}')"
if [ "$REMOTE_HASH" != "$LOCAL_HASH" ]; then
  echo "SHA256 mismatch on device: $REMOTE_HASH" >&2
  run_ssh "root@$HOST" 'rm -f /tmp/firmware.bin' || true
  exit 1
fi
echo "upload verified: $REMOTE_HASH"

if [ "$CHECK_ONLY" = 1 ]; then
  run_ssh "root@$HOST" 'rm -f /tmp/firmware.bin' || true
  echo "check only: upload and SHA256 verified; not flashing"
  exit 0
fi

if [ "$KEEP_SETTINGS" = 1 ]; then
  SYSUPGRADE_FLAGS="--force"
else
  SYSUPGRADE_FLAGS="-n --force"
fi

if [ "$ASSUME_YES" != 1 ]; then
  printf 'Flash %s to %s with sysupgrade %s? [y/N] ' "$(basename "$IMAGE")" "$HOST" "$SYSUPGRADE_FLAGS"
  read -r reply
  case "$reply" in
    y|Y|yes|YES) ;;
    *) echo "aborted"; exit 1 ;;
  esac
fi

OLD_BOOT_ID="$(run_ssh "root@$HOST" 'cat /proc/sys/kernel/random/boot_id')"

echo "== sysupgrade $SYSUPGRADE_FLAGS =="
run_ssh "root@$HOST" "sysupgrade $SYSUPGRADE_FLAGS /tmp/firmware.bin" || true

echo "== waiting for reboot =="
sleep 15
HOSTS=()
for h in $REBOOT_HOSTS "$HOST"; do
  case " ${HOSTS[*]} " in
    *" $h "*) ;;
    *) HOSTS+=("$h") ;;
  esac
done
deadline=$((SECONDS + ${RE350_REBOOT_TIMEOUT:-300}))
while [ "$SECONDS" -lt "$deadline" ]; do
  for h in "${HOSTS[@]}"; do
    if curl -s -o /dev/null --max-time 2 --noproxy '*' "http://$h/"; then
      # Confirm this is the RE350, not a stale/other device on the same address,
      # and require a new boot so we do not accept the pre-upgrade system.
      board="$(run_ssh "root@$h" 'cat /tmp/sysinfo/board_name 2>/dev/null || true' 2>/dev/null || true)"
      boot_id="$(run_ssh "root@$h" 'cat /proc/sys/kernel/random/boot_id 2>/dev/null || true' 2>/dev/null || true)"
      if [ "$board" = "tplink,re350-v1" ] && [ -n "$boot_id" ] && [ "$boot_id" != "$OLD_BOOT_ID" ]; then
        version="$(run_ssh "root@$h" 'cat /etc/re350-version 2>/dev/null || true' 2>/dev/null || true)"
        if [ -n "$version" ]; then
          echo "device is back at $h (custom build $version)"
        else
          echo "device is back at $h"
        fi
        exit 0
      fi
    fi
  done
  sleep 5
done

echo "device did not answer within ${RE350_REBOOT_TIMEOUT:-300}s." >&2
echo "v21 obtains its LAN address by DHCP; check the main router's lease table" >&2
echo "or set RE350_REBOOT_HOST to the new address." >&2
exit 1
