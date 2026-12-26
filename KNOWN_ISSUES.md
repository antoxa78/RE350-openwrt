# Known Issues — RE350 v1

## 1. 2.4 GHz disappears after a Wi-Fi reload / warm reboot

**Symptom**

- 5 GHz (`OpenWRT_5.0GHz`) stays up.
- 2.4 GHz (`OpenWRT_2.4GHz`) disappears from the scan.
- LuCI shows:
  - `radio0` still present
  - `MediaTek MT7603E 802.11b/g/n`
  - **“Device is not active”**
- The config is correct: `radio0` enabled, channel 1, HT20, country IL,
  `default_radio0` enabled, WPA2-PSK, network `lan`.
- A normal reboot did **not** recover it.
- A **hard power cycle** (unplug power 10 s) did recover it.

**Trigger observed**

- Occurred after changing the 5 GHz radio to channel **149** and restarting
  Wi-Fi via LuCI.
- 5 GHz came back on channel 36 after reboot; 2.4 GHz remained inactive until
  a hard power cycle.

**Suspected cause**

- mt7603 / PCIe warm-reset initialization failure.
- Possibly triggered by the 5 GHz channel 149 change / regulatory event, or by
  the Wi-Fi reload itself. This is a driver/firmware/PCIe issue, not a missing
  or disabled UCI config.

**Workaround**

- v12 restarts the mt7603 beacon timer whenever mac80211 updates a beacon
  without `BSS_CHANGED_BEACON_ENABLED`. This is the reconfiguration path that
  left the hardware timer stopped.
- v14 relies on that timer fix for normal `wifi reload`, channel changes and
  per-radio restarts. The automatic `mt7603e` module-reload recovery from
  v11/v12 was removed: the mt76 unload path logs tasklet/NAPI warnings and was
  followed by a spontaneous reboot during testing.
- v13+ pins the AP interface names to `phy0-ap0`/`phy1-ap0`. cfg80211 never
  reuses a wiphy index, so a manual recovery reload would otherwise rename the
  2.4 GHz AP to `phy2-ap0`, `phy3-ap0`, ... and break the LED trigger.
- If the 2.4 GHz AP is still missing, run `/usr/sbin/mt7603-recover` manually
  (it reloads `mt7603e` once) or power-cycle the RE350. A manual reload can
  still log the one-time `tasklet SCHED state not set` warning.
- Keep 5 GHz on **channel 36** for now; avoid channel 149 until a true driver
  fix is available.

**Next build checks**

- Use SSH `logread` for system/kernel logs; the custom v18 image omits
  `luci-mod-status` to save memory.
- After flashing, capture `logread`/`dmesg` around:
  - boot
  - `wifi reload`
  - 5 GHz channel changes
  - radio0 `Device is not active`
- Test whether the issue reproduces with 5 GHz on 36 after a soft reboot.
- v14 makes the module-reload workaround (`rmmod mt7603e; modprobe mt7603e` +
  Wi-Fi restart) manual-only via `/usr/sbin/mt7603-recover`.
- A true driver fix is still desirable; the remaining issue is in the
  mt7603 hostapd/BSS reconfiguration path.

## 2. LuCI sysupgrade modal stuck after reboot

**Symptom**

- During sysupgrade with **Keep settings unchecked**, the “Verifying the
  uploaded image file…” modal remains visible even after the RE350 has
  rebooted successfully.
- The device is up; refreshing the browser fixes it.

**Cause**

- `luci-mod-system` `flash.js` calls:
  `ui.awaitReconnect('192.168.1.1', 'openwrt.lan')`
  when Keep settings is unchecked.
- v20 and earlier used `192.168.1.250` and hostname `RE350`, so the reconnect
  poll never succeeded and the page never reloaded.
- v21 uses DHCP; the extender's address is whatever the main router leases to
  hostname `re350` (or `192.168.250.1` in fallback mode).

**Workaround**

- Refresh the address you used to open LuCI. On v21, check the main router's
  lease table for `re350`, or use `http://192.168.250.1` if the fallback is
  active.

**Fix**

- `patches/0002-luci-flash-reconnect.patch` changes the reconnect target to
  `window.location.host`.
- `patches/0003-luci-password-notice.patch` hides the stale banner on the
  password page and reloads after a successful change.
- Worked around in **custom v11+**. v8 fixed the preinit abort that left
  `/overlay` unmounted. v12 adds the beacon-timer restart, and v14 removes the
  automatic `mt7603e` module reload so a LuCI Save & Apply or `/sbin/wifi
  reload` reconfigures the radios without unloading the driver. Both APs
  normally return within a few seconds. If the 2.4 GHz AP stays down, run
  `/usr/sbin/mt7603-recover` manually.

## 3. Web UI becomes very slow with 2.4 GHz enabled

**Symptom**

- LuCI is fast immediately after boot.
- Enabling `radio0` (2.4 GHz / mt7603) makes LuCI pages slow and eventually
  unresponsive; ping loss to the management address (`192.168.1.250` on v20
  and earlier, the DHCP lease or `192.168.250.1` on v21) rises.
- Disabling `radio0` restores normal responsiveness.

**Cause**

- The mt7603/PCIe failure documented in issue 1 consumes CPU/interrupts or
  blocks the radio stack. It is not a LuCI rendering problem.

**Workaround**

- Disable `radio0` and use 5 GHz only:

  ```sh
  uci set wireless.radio0.disabled='1'
  uci commit wireless
  wifi reload
  ```

- Power cycle after a hard hang.
- v6 adds zram swap and early OOM protection; both APs can start when
  dnsmasq/ntpd/uhttpd/dhcp-autodetect are not competing for RAM.
  (v21 replaces `dhcp-autodetect` with `lan-fallback`.)
- v9 applies the upstream mt7603 deadlock fix (`4cc2907f`): queue
  `mac_work` immediately after a failed channel configuration instead of
  calling it synchronously.

## 4. LuCI rejects the firmware update

**Symptom**

- LuCI reports an invalid image, an image version mismatch, or the upload
  never starts.

**Causes and fixes**

- Verify the local file is not empty and matches the checksum:

  ```sh
  stat -c '%s %n' images-custom/*sysupgrade.bin
  cd images-custom && sha256sum -c sha256sums
  ```

  A 0-byte file means the copy is incomplete. Re-copy it from
  `build/openwrt-src/bin/targets/ramips/mt7621/` via
  `scripts/publish-images.sh v18` and re-check; do not rewrite a published
  `.bin` in place. The verified **v11** image remains the fallback.
- Use the **sysupgrade** image in LuCI, not the factory image.
- The image is `compat_version 1.1` (DSA); the running config may still report
  `1.0` (swconfig). Uncheck **Keep settings** and, if LuCI still warns about
  an image version mismatch, check **Force**. The custom image already contains
  the baked LAN/AP/DHCP config, so wiping settings is safe.
- If LuCI still fails, use TFTP recovery with the **factory** image.

## 5. Settings → DNS page: `uci/get` RPCError

**Symptom**

```text
RPC call to uci/get failed with ubus code 4: Resource not found
```

**Cause**

- `luci-mod-network` `dns.js` calls `uci.load('firewall')` in its `load()`
  handler.
- The custom image removed `firewall4`, so `/etc/config/firewall` was missing.
  `uci.load()` is implemented as `uci/get`, which returns “Resource not found”.

**Fix**

- v4 ships a minimal `/etc/config/firewall` with only a `defaults` section.
  It does not install or start a firewall; it only satisfies the LuCI UCI
  lookup.

## 6. 5 GHz connection drops

**Symptom**

- A client connected to `OpenWRT_5.0GHz` briefly disconnects, then reconnects.
- The 2.4 GHz `OpenWRT_2.4GHz` AP is often missing at the same time.

**Cause**

- mt7603 (2.4 GHz) and mt76x2 (5 GHz) share the PCIe bus. The failing mt7603
  radio can disturb the whole mt76/PCIe stack.

**Workaround**

- v5+ keeps `radio0` enabled; v8 fixes the overlay/preinit failure that made
  both radios fail. v12 adds the direct beacon-timer restart, and v14 removes
  the automatic module reload that could destabilize the device. Use 5 GHz
  only if the mt7603 radio is still unstable.
- v6 removes dnsmasq/ntpd/dhcp-autodetect, adds 16 MB zram swap and protects
  netifd/hostapd with `oom_score_adj=-1000`.
- If 5 GHz still drops, capture `System → System Log` over Ethernet and test
  `pcie_aspm=off`.

## 7. No overlay and both radios fail after v6.1/v7

**Symptom**

- `/dev/mtdblock4` exists but is not mounted; `/overlay` is missing.
- `/tmp/sysinfo/board_name` is missing.
- `luci-rpc getWirelessDevices` reports `up: false` and
  `retry_setup_failed: true` for both radios.
- Sysupgrade and `firstboot -r -y` complete but do not restore the overlay.

**Cause**

- `files/lib/preinit/99_cleanup_udhcpd` ended with `exit 0`. Preinit sources
  every file in `/lib/preinit/`; the `exit` terminated the preinit shell
  before `preinit_main` ran, so `02_sysinfo` and `mount_root` never executed.
- Without `mount_root`, the squashfs stayed read-only, `rootfs_data` was never
  mounted or formatted, and both Wi-Fi drivers failed during setup.

**Fix**

- v8 makes `99_cleanup_udhcpd` a no-op. Verified on hardware:
  - `/dev/mtdblock4` is mounted as JFFS2 on `/overlay`.
  - `overlayfs:/overlay /` is the root.
  - Both `OpenWRT_2.4GHz` and `OpenWRT_5.0GHz` beacon after a cold boot.
  - A warm reboot after a cold boot also restores both APs.
  - v12 restarts the mt7603 beacon timer on beacon updates, and v13 pins the
    AP netdev names so a manual recovery does not break the LED trigger. v14
    removes the automatic `mt7603e` module reload; both APs normally return
    from a reconfiguration without a power cycle.

## 8. LED Configuration changes appear not to save

**Symptom**

- A Wi-Fi LED does not light even though it is enabled in
  **System → LED Configuration**.
- Editing the 2.4 GHz LED and rebooting can appear to lose the change.

**Causes**

- The stock RE350 `01_leds` board defaults used `wlan0`/`wlan1`, but netifd
  names the AP interfaces `phy0-ap0`/`phy1-ap0`. The netdev LED trigger
  therefore never matched a device and the LED stayed dark.
- cfg80211 wiphy indices are monotonic and are not reused. Every `mt7603e`
  recovery reload creates a new `phyN`, so without an explicit `ifname` the
  2.4 GHz AP becomes `phy2-ap0`, `phy3-ap0`, ... and the LED trigger no longer
  matches even though the UCI value still says `phy0-ap0`.
- LuCI's per-LED modal **Save** only stages the section in the form, and the
  page-level **Save** only stages UCI changes. Only **Save & Apply** (or
  `uci commit system`) writes `/etc/config/system`. A reboot discards
  delta-only changes, and the page keeps showing `UNSAVED CHANGES`.

**Fix**

- v12 patches the RE350 board defaults to use `phy0-ap0`/`phy1-ap0`.
- `files/etc/uci-defaults/99-fix-led-netdev` rewrites only the exact legacy
  `wlan0`/`wlan1` values once on the next boot, so existing overlays are
  migrated without touching custom LED sections.
- v13 adds `option ifname 'phy0-ap0'` / `phy1-ap0` to the AP sections and a
  one-shot `99-fix-ap-ifname` migration. The AP netdev names stay stable
  across manual `mt7603e` recovery reloads, so the LED trigger keeps working.
- Use **Save & Apply** after editing an LED. Verify with:

  ```sh
  uci get system.led_wifi2g.dev
  cat /sys/class/leds/blue:wifi2G/device_name
  ```

  Expected: `phy0-ap0` in both.

## 9. LuCI login lost after a Wi-Fi Save & Apply (OOM)

**Symptom**

- After changing the 5 GHz bandwidth or another Wi-Fi setting and pressing
  **Save & Apply**, the LuCI management address (`192.168.1.250` on v20 and
  earlier) refuses connections or shows a blank/error page.
- Ping and SSH still work. `logread` shows `Out of memory` kills of `uhttpd`,
  `ucode`, `dropbear` or `modprobe`, and `procd: Instance uhttpd::instance1 ...
  in a crash loop`.
- The Wi-Fi APs may still be up; only the web UI is gone.

**Cause**

- The 64 MB RE350 runs close to its memory limit. A Wi-Fi reload spawns
  mac80211/hostapd helpers while LuCI is using a CGI process, and the OOM
  killer selects the highest `oom_score_adj` process.
- The old `oom-protect` deliberately set `uhttpd`/`ucode` to `500`
  (expendable) and `dropbear` to `-500`, so the web server was killed first and
  procd could not keep it alive.

**Fix**

- `oom-protect` now sets `-1000` for `netifd`, `hostapd`, `wpad`, `procd`,
  `ubusd`, `rpcd`, `uhttpd`, `ntpd`, `ucode`, `logd`, `dropbear` and `crond`; only
  `udhcpd`, firmware helpers and the serial `askfirst` remain expendable.
- `uhttpd` is capped at 10 connections, 3 requests and 1 script request, with
  30 s script and 15 s network timeouts, reducing the number of concurrent
  CGI/ucode processes.
- The updated helper is baked into the v16-v18 images (the running v15
  device only had it in its overlay).
- If the web UI is already down, reboot via SSH or restart `uhttpd`; after the
  helper update it will stay at `-1000` across restarts.
- v18 removes unused `libmbedtls`/`jansson`/`zlib`/`libuclient`/
  `kmod-crypto-des` (~797 KB less installed size, ~321 KB smaller squashfs)
  and switches zram to `lzo-rle` with `vm.swappiness=100`/`vm.page-cluster=0`,
  leaving more RAM for LuCI and the AP stack.

## 10. Wi-Fi Schedule (v17, fixed in v21)

- The stock `wifischedule` backend controls the whole Wi-Fi stack
  (`wifi down`/`wifi up`), not individual radios.
- Turning Wi-Fi off drops Wi-Fi management; use the Ethernet/main-router path.
- The 2.4 mt7603 reload is the risky path; test 5 GHz-only with a custom
  per-radio script if needed, and keep `/usr/sbin/mt7603-recover` available.
- The schedule is disabled by default. v17 adds `zoneinfo-core`/`zoneinfo-asia`
  and sets `Asia/Jerusalem`; use the LuCI **WiFi Schedule** page.
- The stock backend needs `crontab`/`crond`; v17 adds them and protects
  `crond` in `oom-protect`.
- v18 ships an empty (comment-only) `/etc/crontabs/root` so
  `/etc/init.d/cron` starts `crond` on first boot even with the schedule
  disabled; `wifischedule` and LuCI **Scheduled Tasks** add entries at runtime.
- **The global “Enable Wifi Schedule” switch must be on.** Enabling only a
  schedule entry does not create cron jobs. v21 logs
  `entry '...' is enabled but the global schedule switch is off` when this
  happens.
- v21 overrides the stock init script: `/usr/bin/wifi_schedule.sh cron` runs at
  boot, so the cron entries are regenerated after a sysupgrade or a replaced
  `/etc/crontabs/root`.
- v21 also fixes the time-window calculation for schedules that span midnight
  (for example 10:00–01:00). The stock code only checked the evening part and
  could disable Wi-Fi on a reboot between midnight and the stop time.
- **Wrong weekday/clock with the schedule enabled.** netifd replaces
  `/tmp/resolv.conf.d/resolv.conf.auto` via rename after DHCP, so the jailed
  `ntpd` kept a bind mount of the old, deleted inode (empty DNS). Its pool
  hostnames never resolved, the clock stayed at the `sysfixtime` timestamp and
  the weekday was wrong; saving the Wi-Fi Schedule then applied the schedule
  for the wrong day and shut Wi-Fi down (for example unchecking a day that was
  "unrelated" to the real current day but was the device's believed current
  day). The local `/etc/init.d/sysntpd` override restarts ntpd on reload so it
  rebinds the current `resolv.conf` after DHCP/DNS changes. Keep `START=98`
  and `USE_PROCD=1` within the first 10 lines of that override: rpcd's `rc`
  plugin scans only that header, so a longer comment block makes
  `ubus call rc list` report `sysntpd` as disabled and the LuCI "Enable NTP
  client" checkbox appear unchecked even while ntpd runs. Verify with `date`,
  `ubus call rc list '{"name":"sysntpd"}'`, and
  `cat /proc/$(pidof ntpd | awk '{print $1}')/mountinfo | grep resolv.conf`
  (the path must not contain `//deleted`).
- **NTP can be enabled without a running client after Keep settings.** An older
  preserved `system.ntp` section may contain no `server` list, and some DHCP
  servers do not advertise NTP servers. In that case `sysntpd` has no instance.
  The source fallback now uses the four standard OpenWrt pool servers; on an
  existing device, verify `uci get system.ntp.server` and restart
  `/etc/init.d/sysntpd` if the list is absent.
- **5 GHz AP broadcasts after the schedule but clients cannot associate
  (fixed after v29).** The old backend toggled `wireless.radio*.disabled` and
  ran `/sbin/wifi`, which tears down and reinitializes `mt76x2e`. After an
  overnight off/on cycle the AP could come back `AP-ENABLED` with weak TX
  (scan signal ~17% instead of ~80–90%) and hostapd received no association
  attempts, although the bridge/DHCP config was intact; a reboot restored it.
  The schedule now disables/enables the AP BSS through `hostapd_cli`
  (`hostapd-utils`) without touching the radio devices. `/etc/init.d/wifi_schedule`
  waits for the hostapd control sockets at boot, and `99-wifi-schedule-hostapd`
  re-enables radio devices left blocked by the old script once. Verified:
  `forcestop`/`start` only log `AP-DISABLED`/`AP-ENABLED` (no
  `Tearing down phy`/`Starting`), signal stays ~80–90%, and a client reconnects
  and gets DHCP; boot with the schedule active leaves the AP enabled.

## 11. Harmless boot-time `iw`/PCIe messages

**Symptom**

- `logread` shows:
  `netifd: radio0 (...): command failed: Not supported (-122)`
- `dmesg` shows:
  `pci 0000:00:00.0: BAR 0 [mem size 0x80000000]: failed to assign`
  and the same for `0000:00:01.0`.

**Cause**

- The stock `wifi-scripts` setup probes optional phy settings with
  `iw phy <phy> set antenna/distance/txpower`. mt7603 does not implement one
  of those settings, so it returns `EOPNOTSUPP` (-122). hostapd still applies
  country `IL` and both APs come up on channel 1 / 36.
- The BAR messages come from the MT7621 PCIe bridge's large fixed BARs; the
  Wi-Fi devices still enumerate and work.

**Action**

- None. v18 boots with both APs, 0 kernel warnings, and a stable 2.4 GHz link.

## 12. OOM kills `urngd` during throughput tests

**Symptom**

- `logread` shows `Out of memory: Killed process ... (urngd)` during a 50 MB
  speed test. The AP and SSH keep working.

**Cause**

- The 64 MB device keeps ~15 MB of unreclaimable kernel slab. `oom-protect` marks
  every service `-1000`, so the OOM killer has no good victim and picks the
  only unprotected process, `urngd`.
- `vm.min_free_kbytes` was 8192, reserving 8 MB of the 56 MB usable RAM.

**Fix**

- Lower `vm.min_free_kbytes` to 4096 in `/etc/sysctl.d/11-memory.conf`, freeing
  ~4 MB of headroom for allocations.
- Protect `urngd` in `oom-protect` and set the serial `askfirst` to
  `oom_score_adj=500`, making the unused console the designated victim instead
  of the entropy daemon.

## 13. LAN DHCP fallback (v21)

**Normal behavior**

- `lan` is a DHCP client on `br-lan` (`proto dhcp`, hostname `re350`). The
  extender gets its address, gateway and DNS from the main router, and Wi-Fi
  clients are bridged to that router.
- The old baked `192.168.1.250/24` config is migrated to DHCP once by
  `99-lan-dhcp`. A custom static LAN config is not changed.

**Fallback behavior**

- If no upstream DHCP lease is available at boot, `lan-fallback` switches
  `br-lan` to `192.168.250.1/24` and starts BusyBox `udhcpd` with pool
  `192.168.250.100–199`.
- The fallback is management-only: no internet and no DNS.
- The extender must not run its DHCP server and DHCP client on the same bridge
  at the same time, or it would lease an address from itself. `lan-fallback`
  stops `udhcpd` before enabling the client and stops the client before
  starting `udhcpd`.

**Known limitations**

- The first fallback decision is made once per boot. While fallback is active,
  a watchdog probes upstream DHCP once a minute and switches back
  automatically. Each probe stops `udhcpd` for a few seconds, so clients may
  need to retry a renewal. Use `/usr/sbin/lan-fallback retry` to probe
  immediately.
- The boot wait is 30 seconds. If the extender boots before the main router
  finishes booting, it can enter fallback even though the Ethernet link is
  connected. The watchdog recovers within about a minute after the upstream
  server appears.
- A custom static LAN is left alone at boot: fallback and the fallback DHCP
  server are not applied, and `lan-fallback retry` refuses to change it.
- `lan-fallback retry` in DHCP/fallback mode resets `lan` to DHCP and removes
  any static address/gateway/DNS fields on the managed interface.
- During fallback, devices on the upstream L2 can receive `192.168.250.x`
  leases if the upstream router has no DHCP server. This is the same risk as
  the old autodetect design. Keep the extender isolated from a DHCP-less
  upstream network.
- After v21 the LAN address is a DHCP lease. Add a reservation for hostname
  `re350` on the main router if the management address should be stable.
