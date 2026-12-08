# Next Build — Planned Features

## Wi-Fi radio schedule

Goal: automatically disable/enable the 2.4 GHz and/or 5 GHz radio on a daily
schedule.

v17 implements the stock `wifischedule` + `luci-app-wifischedule` backend and
LuCI page. It schedules the **whole Wi-Fi stack** (`wifi down`/`wifi up`), not
individual radios. v17 also adds cron/crond, zoneinfo, `Asia/Jerusalem`, and
`crond` OOM protection; the schedule is disabled by default. The per-radio
custom script below remains a later option.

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

## v14 verification checklist

- Flash v14 and confirm both APs start.
- Confirm the baked config has `ifname` set:
  `uci get wireless.default_radio0.ifname` → `phy0-ap0` and
  `wireless.default_radio1.ifname` → `phy1-ap0`.
- On an existing overlay, confirm `99-fix-ap-ifname` adds missing values once.
- `uci get system.led_wifi2g.dev` and
  `/sys/class/leds/blue:wifi2G/device_name` must both be `phy0-ap0`.
- Generate 2.4 GHz traffic and confirm `blue:wifi2G` follows link/tx/rx.
- Edit an LED in LuCI, press **Save & Apply**, reboot, and confirm the change
  persisted in `/etc/config/system`.
- Run `wifi reload` and change the 2.4 GHz channel; confirm both APs return,
  `iw dev` still reports `phy0-ap0`, the LED still uses `phy0-ap0`, and
  `dmesg` shows no tasklet/NAPI warnings.
- Confirm `/sbin/wifi` and `/etc/init.d/network` are the stock versions and do
  not call `mt7603-recover`; the recovery tool is manual-only.
- Soak 2.4 GHz for at least 30 minutes and check for a complete outage, not
  just individual lost pings.

## v15 verification checklist

- Flash v15 with **Keep settings unchecked**.
- `uci get system.ntp.enabled` → `1`; `uci get system.ntp.enable_server` → `0`.
- `ps w | grep [n]tpd` shows the BusyBox NTP client running.
- After the network is up, `date -u` matches the host clock.
- Reboot once and confirm NTP starts again and the clock stays correct.
- Confirm both APs, the 2.4 GHz LED trigger, and DHCP still work after the
  clean flash.

Verified on hardware (2026-12-05): clean flash of v15, NTP enabled and synced
at boot, NTP still running after a reboot, both APs and the 2.4 GHz LED trigger
intact, and 0 kernel warnings. The NTP server remains disabled.

## Other next-build checks

- Test DHCP autodetect (`/usr/sbin/dhcp-autodetect`).
- Capture mt7603 `dmesg`/hostapd logs when 2.4 GHz drops.
- Test `pcie_aspm=off` kernel command line.
- Consider a PCIe rescan / `mt7603e` reload watchdog.
- Verify BusyBox `udhcpd`/autodetect and zram swap on v6.
- Test both APs after a warm reboot and after a hard power cycle.

## v18 (memory/flash trim)

- Removed unused `libmbedtls`, `jansson`, `zlib`, `libuclient` and
  `kmod-crypto-des`: ~797 KB installed, rootfs 2,867,372 → 2,546,104 B.
- zram compression `lzo` → `lzo-rle`; added `vm.swappiness=100` and
  `vm.page-cluster=0` in `/etc/sysctl.d/11-memory.conf`.
- `udhcpd` start guard moved into `start_service()` so the `S19udhcpd` boot
  symlink is a real no-op and only `dhcp-autodetect` starts the server.
- Ship a comment-only `/etc/crontabs/root` so `/etc/init.d/cron` starts
  `crond` on first boot.
- `Asia/Jerusalem` POSIX fallback now includes the IDT DST rules.
- `scripts/build-minimal-image.sh` no longer removes `iw`.
- Factory 5,088,284 B / sysupgrade 5,112,382 B; ~1.05 MB free in the OEM slot.
- Verified on hardware (2026-12-06): clean flash with **Keep settings
  unchecked** to `192.168.1.250`; both APs up (`phy0-ap0` channel 9/HT40,
  `phy1-ap0` channel 36/VHT40); zram `[lzo-rle]`; `vm.swappiness=100`,
  `vm.page-cluster=0`; `crond` running; DST-correct `Asia/Jerusalem`; no
  OOM/tasklet/NAPI warnings. `sysupgrade -n` clears the root password; set it
  again and it survives a warm reboot (JFFS2 overlay healthy).
- `scripts/flash-ssh.sh` is the tested flasher: SSH upload, on-device SHA256
  verification, `sysupgrade -n --force`, reboot polling. The older
  `scripts/flash-v4-ubus.py` is kept as legacy (cgi-io resets and missing
  `file` ACL on the login-only ubus session).
- `v18-public`: sanitized release built with `examples/wireless.example`
  (Wi-Fi key `CHANGE_ME_WIFI_KEY`), published as GitHub release `v18-public`.

## v19 (OOM fix)

- Lower `vm.min_free_kbytes` from 8192 to 4096, freeing ~4 MB of the 56 MB
  usable RAM.
- Protect `urngd` in `oom-protect`; set the serial `askfirst` to
  `oom_score_adj=500` as the designated victim.
- Verified with 3x sequential and 2x parallel 50 MB downloads: no new OOM,
  `MemAvailable` rose from ~7.8 MB to ~12.8 MB, and `urngd` stayed alive.
- Flash with **Keep settings** to preserve the live `radio0` disabled,
  5 GHz channel 100/VHT80 config; the repo's baked wireless config is
  unchanged.
- Verified on hardware (2026-12-06): flashed with **Keep settings**;
  `radio0` stayed disabled, 5 GHz stayed on channel 100/VHT80,
  `vm.min_free_kbytes=4096`, `urngd` protected, and no OOM after the 50 MB
  tests.
- `v19-public`: sanitized release built with `examples/wireless.example`
  (Wi-Fi key `CHANGE_ME_WIFI_KEY`), published as GitHub release `v19-public`.
  Public rootfs 2,545,928 B; factory 5,088,284 B; sysupgrade 5,112,382 B;
  initramfs 4,938,966 B.

## v21 (current)

### LAN DHCP with fallback

- `lan` is now a DHCP client on `br-lan` (`proto dhcp`, hostname `re350`).
  With an Ethernet uplink to the main router, the extender receives an address,
  gateway and DNS from that router and bridges Wi-Fi clients transparently.
- `files/usr/sbin/lan-fallback` waits for an upstream lease at boot. If none is
  available, it stops the DHCP client, switches `lan` to `192.168.250.1/24`,
  and starts BusyBox `udhcpd` with pool `192.168.250.100–199` and router
  `192.168.250.1`. This is management-only: no internet and no DNS.
- The DHCP client and fallback DHCP server are never active together, so the
  extender cannot lease an address from itself.
- `/usr/sbin/lan-fallback retry` tries DHCP again without rebooting after the
  uplink is connected or the main router is powered on.
- `99-lan-dhcp` migrates the old baked `192.168.1.250/24` config to DHCP on the
  first boot after a Keep-settings upgrade. A custom static LAN config is left
  alone.
- Removed `dhcp-autodetect`; `udhcpd` is started only by `lan-fallback`.
- Verification: boot with the uplink connected and confirm the lease, gateway,
  DNS, and that `udhcpd` is not running. Then boot without an upstream DHCP
  server and confirm `192.168.250.1`, a `192.168.250.x` client lease, and no
  DHCP client process. Reconnect the uplink and run `lan-fallback retry`.

### Wi-Fi Schedule fix

The live v20 device had `wifi_schedule.Night.enabled='1'` but
`wifi_schedule.@global[0].enabled='0'` and an empty (comment-only) crontab.
The backend creates no cron jobs when the global switch is off, and the stock
`wifi_schedule` init script only applies the current window; it does not
regenerate cron entries. As a result, nothing happened at the configured
10:00/01:00 times.

v21:

- The local `/etc/init.d/wifi_schedule` override calls
  `/usr/bin/wifi_schedule.sh cron` at boot, so cron entries are regenerated
  after a sysupgrade or a crontab replacement.
- The local `wifi_schedule.sh` override fixes the time-window check for
  schedules that span midnight (for example 10:00–01:00), including the
  previous-day check in the early-morning part.
- `wifi_schedule.sh cron` logs a warning when an entry is enabled but the
  global switch is off.
- The global switch is still required: enabling only an entry does not start
  the schedule.

### Build results

- Built on 2026-12-08. Sizes: rootfs 2,549,500 B, factory 5,088,284 B,
  sysupgrade 5,112,382 B, initramfs 4,941,792 B.
- Factory SHA256:
  `191c0634fd933ef55086a27d89a866f9e8ea3a2e39e0da49d14c0e7666a4b510`
- Sysupgrade SHA256:
  `42a4890a8563efd0c920e7c92831a1507ebdb2d07be27d251faf75657702585b`
- Verified in the squashfs: DHCP LAN config, `lan-fallback` init/service,
  `99-lan-dhcp`, boot rc.d links, the patched `wifi_schedule.sh` (executable
  init script, BusyBox-compatible time arithmetic), and no `dhcp-autodetect`
  files.
- Hardware test (2026-12-08): the final image (`42a4890a…`) was flashed with
  Keep settings. On the 192.168.31.0/24 main router it received
  `192.168.31.140`, `udhcpd` stayed off, and `re350` resolved to that lease.
  The crontab was cleared before flashing; the boot hook regenerated the
  11:00 start / 01:00 next-day `forcestop` pair (`global=1`). An earlier boot
  with `global=0` had logged `entry 'Night' is enabled but the global schedule
  switch is off` and created no entries.
- Fallback was exercised by switching `br-lan` to `192.168.250.1/24`, starting
  `udhcpd`, and leaving no `udhcpc` client; `lan-fallback retry` restored the
  DHCP lease and stopped `udhcpd`.
- Watchdog test (2026-12-08): forcing fallback produced
  `proto=static 192.168.250.1/24`, `udhcpd` running, flag `1`, and a watcher
  PID. After 61 s the watcher logged `upstream DHCP detected while in
  fallback; retrying` and returned to `proto=dhcp 192.168.31.140/24`;
  `udhcpd` stopped and the watchdog PID file was removed.
- Custom-static guards unit-tested: both `retry` and `boot` log and leave a
  static LAN configuration untouched.
- `v21-public` (sanitized): built from `examples/wireless.example` (key
  `CHANGE_ME_WIFI_KEY`); rootfs 2,549,612 B, factory 5,088,284 B, sysupgrade
  5,112,382 B, initramfs 4,942,084 B.
  - factory SHA256
    `f40e137a21073d509b9f548fd6f7ac8e4a85923dd2836d037b9774b0ab21de7e`
  - sysupgrade SHA256
    `09d1f7e7886e411fef1a7c9b7a4a08853607cafe61f641c66b003abdd1fe6c9e`
  - initramfs SHA256
    `631d2ed24cda387be4ecf863d2b0a1d0129382e4a4d6597d7febd381bd771823`
- Published as GitHub release `v21-public` (latest); v20-public and
  v19-public remain as fallbacks. The old v17-public and v18-public releases
  were removed during the v21 cleanup.

## v20

- Bakes 5 GHz **channel 36/VHT80** (non-DFS) as the source default in
  `files/etc/config/wireless` and `examples/wireless.example`. Channel 36
  avoids the 60 s DFS CAC and radar-triggered channel changes on channel 100;
  VHT80 keeps the 867 Mbps PHY rate. v19 images remain channel 36/VHT40.
- Built and flashed on 2026-12-06 with **Keep settings**. The preserved overlay
  had `radio1.channel='auto'`; it was set to 36/VHT80 after the upgrade. Live
  AP state: channel 36 (5180 MHz), 80 MHz, center 5210 MHz, 23 dBm,
  `kmod-mt76* ... r7`, no mt76 errors, and 0% ping loss to the gateway.
  AP-side client RSSI was about −74 to −83 dBm with NSS1/NSS2 clients.
- Still to verify on hardware: compare channel 36/VHT80 with channel 100/VHT80
  and with narrower VHT40/VHT20 at the same location (AP-side RSSI, NSS,
  retries, ping and throughput).
- Prepared nine mt76 TX/power-save backports in `patches/0202-*` through
  `patches/0210-*`, also copied into the build tree with `kmod-mt76` bumped to
  `r7`:
  - `0202` EOSP bit in the QoS header of the last U-APSD frame
  - `0203` preserve the more-data bit when releasing buffered frames
  - `0204` serialise mt76x02 wcid drop-mask updates
  - `0205` clear the mt76x02 wcid drop mask for all PS responses
  - `0206` lock/validate the wcid in `mt76_tx_status_skb_add()`
  - `0207` destroy `wcid->pktid` under `status_lock`
  - `0208` clear `dev->wcid[]` before `mt76_wcid_cleanup()` at reset
  - `0209` keep mt76x02 A-MSDU subframe buffers at even addresses
  - `0210` validate mt76x02 TX-status rate indexes
- Clean `package/kernel/mt76` rebuild passed with all patches applied and
  produced `mt76.ko`, `mt76x02-lib.ko`, `mt7603e.ko`, `mt76x2-common.ko` and
  `mt76x2e.ko`.
- Not included: `41b98d77` is already backported by OpenWrt patch `0130`;
  `f8b59ca3` depends on HW PS-buffering support that is not present in the
  25.12.6 mt76 tree. RSSI averaging, DFS/recovery, and mt7603-specific PS
  fixes remain outside this targeted set.
- `v20-public`: sanitized release built from `examples/wireless.example`
  (Wi-Fi key `CHANGE_ME_WIFI_KEY`), published as GitHub release `v20-public`.
  Public rootfs 2,546,400 B; factory 5,088,284 B; sysupgrade 5,112,382 B;
  initramfs 4,939,481 B.
  - factory SHA256 `a9edf8b2f774bf9c0e0a6c56864c4b6ad2dce782fcbf0e79f20396fd3fb18f49`
  - sysupgrade SHA256 `8ff9c976c5a5ce65b7da9824650fce995e62ac2abb34dc0f170531f70823bfe4`
  - initramfs SHA256 `abdea6bba3b1b6fa7900d4791ae2406fce953f6d5e6e0f81e78c7820e62fea42`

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
- Current image set: **custom v21** (GitHub releases: `v21-public` latest,
  `v20-public` and `v19-public` kept as fallbacks). Local `images-custom/`
  keeps v21; old local binaries were removed. The old `v17-public` and
  `v18-public` releases were deleted during cleanup.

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
- v16: bake the management OOM protection, reduced uhttpd limits, VHT40,
  32 KB log buffer and 5 s OOM polling. Completed package trims:
  `luci-mod-status`, `libmnl0`, `libnftnl11`, BusyBox
  `FEATURE_NTPD_SERVER`/`NC`. Kept `luci-lib-uqr` (luci-mod-network
  dependency), `procd-seccomp`/`ubi-utils` (base-files dependencies), serial
  recovery, and the custom `wireless.js` (already smaller than stock).
- v15: enable the BusyBox NTP client by default. `99-system-tuning` used to
  set `system.ntp.enabled=0`; the new `99-time-ntp` uci-defaults script runs
  after it and sets `enabled=1`, `enable_server=0`, `use_dhcp=1`. The NTP
  client uses the configured OpenWrt pool servers and also picks up
  DHCP-provided NTP servers when available. This restores the correct clock
  after boot without adding a package (BusyBox `ntpd` is already built in).
- v14: remove the automatic `mt7603e` module-reload recovery from
  `/sbin/wifi` and `/etc/init.d/network`. The mt76 unload path logs
  tasklet/NAPI warnings and was followed by a spontaneous reboot during
  testing. The v12 beacon-timer fix and v13 ifname pinning remain;
  `/usr/sbin/mt7603-recover` is now a manual fallback.
- v13: pin the AP netdev names to `phy0-ap0`/`phy1-ap0` in the baked wireless
  config and migrate existing overlays with `99-fix-ap-ifname`. cfg80211 never
  reuses wiphy indices, so without this a manual recovery reload renames the AP
  to `phy2-ap0` and the LED trigger stops matching.
- v12: fix the Wi-Fi LED netdev defaults (`phy0-ap0`/`phy1-ap0`) and add a
  one-shot migration for existing overlays; restart the mt7603 beacon timer
  when mac80211 sends `BSS_CHANGED_BEACON` without a beacon-enabled change.
  Automatic recovery was removed in v14.
- v11: add a delayed, detached `mt7603e` module-reload recovery after
  wireless reconfiguration (LuCI Save & Apply, `/sbin/wifi reload`, per-radio
  restart). Verified both APs return without rebooting and the device stays
  up. The manual `wifi reload` RPC may time out but the recovery completes.
  Removed in v14 because repeated module reloads destabilized the device.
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
  reboot. The reload-path beacon stall is handled by the v12 beacon-timer
  restart; v14 makes the module reload manual-only.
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
