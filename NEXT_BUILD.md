# Next Build — Planned Features

## Wi-Fi radio schedule

Goal: automatically disable/enable the 2.4 GHz and/or 5 GHz radio on a daily
schedule.

### Design

UCI config `/etc/config/wifi_schedule`:

```uci
config schedule 'main'
	option enabled '0'
	option radio 'all'      # all | radio0 | radio1
	option off '23:00'
	option on '07:00'
```

- Default: **disabled**, so the feature is opt-in.
- Script: `/usr/sbin/wifi-schedule check`, run once per minute from cron.
- State file: `/tmp/wifi_schedule.state`.
- `all`: use `/sbin/wifi down` / `/sbin/wifi up`.
- `radio0`/`radio1`: use:
  ```sh
  uci set wireless.<radio>.disabled=1
  uci commit wireless
  wifi reload
  ```
  and the reverse to enable.
- Add cron entry:
  ```cron
  * * * * * /usr/sbin/wifi-schedule check
  ```
- LuCI: add a small `luci-app-wifi-schedule` form, or document the existing
  **System → Scheduled Tasks** page.

### Caveats

- Requires the correct timezone (`Asia/Jerusalem` for IL).
- `wifi reload` / `wifi down/up` is the same operation that can trigger the
  mt7603 2.4 GHz “Device is not active” bug. Test 5 GHz-only scheduling first.
- If managing the router over Wi-Fi, the schedule will disconnect management
  clients.
- Space: script/config ~2 KB; LuCI app ~10–20 KB compressed. Verify against
  final rootfs size.

## Other next-build checks

- Test DHCP autodetect (`/usr/sbin/dhcp-autodetect`).
- Capture mt7603 `dmesg`/hostapd logs when 2.4 GHz drops.
- Test `pcie_aspm=off` kernel command line.
- Consider a PCIe rescan / `mt7603e` reload watchdog.
- Verify BusyBox `udhcpd`/autodetect and zram swap on v6.
- Test both APs after a warm reboot and after a hard power cycle.

## Included fixes

- `patches/0002-luci-flash-reconnect.patch` — make the LuCI sysupgrade
  reconnect use the current host instead of hardcoded `192.168.1.1`/`openwrt.lan`.
  Included in custom **v3**.

## Versioned images

- `scripts/publish-images.sh <custom-version>` copies the source-build
  artifacts into `images-custom/` as:
  `openwrt-<openwrt-version>-custom-<n>-ramips-mt7621-tplink_re350-v1-*`
- `images-custom/VERSION` records the OpenWrt version/code, custom build
  number and build date.
- Current image set: **custom v11**.

## Included in v3 / v4

- `patches/0003-luci-password-notice.patch` — hide the stale
  “No password set!” banner on the password page and reload after saving.
- `patches/0004-luci-setpassword-timeout.patch` — bound the `passwd` call to
  10 seconds so a stuck password change cannot freeze rpcd/LuCI.
- v4: minimal `/etc/config/firewall` so the DNS page does not fail with
  `uci/get` “Resource not found”.
- v4: `radio0` (2.4 GHz / mt7603) disabled by default to keep the web UI fast
  and avoid disturbing the 5 GHz radio.
- v5: keep `kmod-mt7603` and the radio0 config, switch to `hostapd-mini`
  (no `wpa_supplicant`), add `dropbear` for diagnostics, and reduce memory.
- v11: add a delayed, detached `mt7603e` module-reload recovery after
  wireless reconfiguration (LuCI Save & Apply, `/sbin/wifi reload`, per-radio
  restart). Verified both APs return without rebooting and the device stays
  up. The manual `wifi reload` RPC may time out but the recovery completes.
- v10: first recovery attempt (synchronous module reload inside the network
  reload) caused a reboot on `wifi reload`; superseded by v11.
- v9: replace the local mt7603 patch with upstream `4cc2907f` (immediate
  `mac_work` on failed channel config). It did not fix the hostapd reload
  path.
- v8: fix preinit abort: `99_cleanup_udhcpd` called `exit 0` from a sourced
  preinit script, so `preinit_main` (and therefore `mount_root`/`sysinfo`)
  never ran. The result was a read-only squashfs with no `/overlay`, and both
  radios failed with `retry_setup_failed`. v8 makes the script a no-op;
  verified `/overlay` mounts and both APs beacon after a cold boot and a warm
  reboot. The reload-path beacon stall is handled by the v11 recovery.
- v7: added the first mt7603 watchdog fix; v9 replaced it with the upstream
  `4cc2907f` version.
- v6.1: attempted S19/S99 udhcpd cleanup; superseded by v8 because its
  `exit 0` skipped `mount_root`.
- v6: remove `dnsmasq`, `dhcp-autodetect` (dnsmasq version) and `sysntpd`;
  add BusyBox `udhcpd` + one-shot autodetect, 16 MB zram swap, early OOM
  protection for netifd/hostapd, disable SLUB hardening buckets/freelist,
  remove PPP modules, and set the log buffer to 64 KB.

## Web UI slowness

- Confirmed: LuCI is fast after boot, then slows when the 2.4 GHz (`radio0`)
  mt7603 radio is enabled. Disabling `radio0` restores responsiveness.
- Treat this as part of the mt7603/PCIe issue, not a LuCI bug.
- Next tests: `pcie_aspm=off`, PCIe rescan/`mt7603e` reload watchdog, lower
  2.4 GHz TX power.
