# TP-Link RE350 v1.0 — OpenWrt 25.12.7 minimal LuCI

Status: **custom source build v33 is flashed on the local router (2027-01-01,
Keep settings). v33 is the OpenWrt 25.12.7 base (`r33553-be3d18fc70`, Linux
6.12.122, mac80211 6.18.67) with the same package set and configuration as
v32. v33 keeps the v32 fixes and adds the post-25.12.7 `wifi-scripts` raw
64-hex PSK station-mode fix plus mt76 r14 backports (`patches/0248`-`0258`):
BA-session PN checking at release, reset wcid list cleanup, RX PN setup
locking, per-key GTK replay counters for mt7603/mt76x02, and MTD/of_node
reference leak fixes. Local real-key `v33` and sanitized `v33-public` images
are built in `images-custom/` and `images-public/`; `v33-public` is the
latest GitHub release.**

v21 changes the LAN from the fixed `192.168.1.250/24` address to a DHCP client on `br-lan`
(hostname `re350`). With an Ethernet uplink, the extender receives an address,
gateway and DNS from the main router and bridges Wi-Fi clients transparently.
If no upstream DHCP server answers at boot, it falls back to `192.168.250.1/24`
and starts BusyBox `udhcpd` with pool `192.168.250.100–199`, so the extender
stays manageable but has no internet until the uplink is available. v21 also
regenerates the Wi-Fi Schedule cron entries at boot and fixes schedules that
span midnight. v20 remains the previous build: it bakes 5 GHz channel
36/VHT80 (non-DFS) and adds nine targeted mt76 TX-scheduler/power-save
backports (`patches/0202`–`0210`, `kmod-mt76` r7). v19 remains the older
fallback and keeps v18's memory/flash trim and fixes the OOM kill of `urngd`
under throughput load: it lowers `vm.min_free_kbytes` to 4 MB and protects
`urngd`, leaving the unused serial `askfirst` as the designated OOM victim.
v18 removes unused `libmbedtls`, `jansson`, `zlib`, `libuclient` and
`kmod-crypto-des`, switches zram to `lzo-rle`, and tunes
`vm.swappiness`/`vm.page-cluster`. v17 adds the Wi-Fi Schedule LuCI page
(`wifischedule`), cron/crond and Asia/Jerusalem timezone (schedule disabled by
default), on top of v16's management OOM protection, uhttpd limits, 2.4 GHz
channel 9/HT40, 5 GHz channel 36/VHT40, 32 KB logging, and package trims. NTP
syncs at boot and after reboot; the v12 beacon-timer fix, stable AP netdev
names, and manual-only mt7603 recovery remain. The latest sanitized image is
published as GitHub release `v33-public` (mt76 r14), with the local real-key
`v33` build in `images-custom/`.**

The v33 repeater was flashed with **Keep settings** on 2027-01-01 and
verified live at `192.168.1.3`: `/etc/re350-version` and
`/rom/etc/re350-version` are `v33`, release `25.12.7 r33553-be3d18fc70`,
kernel 6.12.122, the `wifi-scripts` 64-hex PSK fix is baked into
`supplicant.uc`, `lan-fallback prepare` returns 0, `hostapd`, `netifd`,
`uhttpd`, `dropbear`, `ntpd` and `crond` are running, and the preserved
5 GHz AP is up on channel 36/VHT80 (`OpenWRT_5.0GHz`, radio0 preserved
disabled). No new kernel warnings or errors were logged.**

v21 was flashed with **Keep settings** on 2026-12-08. The live LAN moved from
static `192.168.1.250/24` to DHCP. On the current main router
(`192.168.31.0/24`) the extender received `192.168.31.140`, `udhcpd` stayed
off, and the router resolved `re350` to that lease; the old `192.168.1.122`
and `192.168.1.250` addresses are stale. The preserved Wi-Fi schedule had the
global switch off, so the patched script logged `entry 'Night' is enabled but
the global schedule switch is off` and created no cron entries; enabling the
switch generated the 11:00 start and 01:00 next-day stop entries.

Fallback mode was tested by switching `br-lan` to `192.168.250.1/24` and
starting `udhcpd` (with no `udhcpc` client); `lan-fallback retry` restored the
DHCP lease and stopped `udhcpd`. A boot that gets no upstream lease enters
fallback; while it is active, a watchdog probes upstream DHCP once a minute and
returns to DHCP automatically. This matters when the extender boots before the
main router is ready.

v20 was flashed with **Keep settings** on 2026-12-06 and the live AP ran
channel 36/VHT80 with `kmod-mt76 ... r7`, no driver errors, and 0% packet loss
to the gateway. The older published v19 images remain channel 36/VHT40 with the
stock 25.12.6 mt76 patch set.

This project's minimal LuCI image uses **`luci-base` + `luci-mod-network` +
`luci-mod-system`, with NO `luci-mod-status` module.** The current v33 source
build in `images-custom/` omits `luci-mod-status` to save memory; use SSH
`logread` for system/kernel logs. It is a size-optimized OpenWrt image for the
TP-Link RE350 v1.0 (`tplink_re350-v1`, MT7621A, 8 MB flash, 64 MB RAM),
intended as a **bridged AP** or **same-subnet Wi-Fi repeater**.

The previous OpenWrt 25.12.6 ImageBuilder baseline that lived in `images/` was
removed during the 25.12.7 cleanup. Run `scripts/build-minimal-image.sh` to
rebuild a 25.12.7 minimal ImageBuilder image into `images/` if needed.

## Custom kernel image (`images-custom/`)

The source-built image adds:

- LAN DHCP client on `br-lan` (`proto dhcp`, hostname `re350`); fallback
  `192.168.250.1/24` and BusyBox `udhcpd` pool `192.168.250.100–199` when no
  upstream lease is available; while in fallback, a watchdog probes upstream
  DHCP once a minute and returns to DHCP automatically
- No `dnsmasq`/`odhcpd`; DNS comes from the upstream DHCP lease (fallback mode
  has no DNS or internet)
- `/usr/sbin/lan-fallback` (DHCP/fallback selection and fallback DHCP server)
- Regenerates Wi-Fi Schedule cron entries at boot; overnight schedule windows
  are evaluated correctly; v30 stops/starts APs via `hostapd_cli` without
  reinitializing the mt76 radios
- Minimal LuCI + Bootstrap theme; use SSH `logread` for system/kernel logs
- Baked AP config: `OpenWRT_2.4GHz` / `OpenWRT_5.0GHz`, WPA2, country IL,
  2.4 GHz channel 9/HT40, 5 GHz channel 36/VHT80 (v20 source default; v19
  images use VHT40); AP interfaces pinned to `phy0-ap0` / `phy1-ap0`
- `/usr/sbin/mt7603-recover` manual 2.4 GHz module-reload fallback
- No firewall/NAT, PPP, odhcpd, or package manager
- `hostapd-mini` (AP-only) instead of `wpad-mini`, plus `hostapd-utils`
  (`hostapd_cli`) for the schedule; `dropbear` included for diagnostics
- 16 MB zram swap and early OOM protection for `netifd`/`hostapd`, plus the
  web UI, LuCI CGI, SSH and NTP processes
- Kernel IPv6 and netfilter disabled; `-Os`; unused drivers disabled
- Unused `libmbedtls`/`jansson`/`zlib`/`libuclient` and `kmod-crypto-des`
  removed; zram uses `lzo-rle` with `vm.swappiness=100`, `vm.page-cluster=0`
- v19 lowers `vm.min_free_kbytes` to 4 MB and protects `urngd`; the serial
  `askfirst` is the designated OOM victim

Images (OpenWrt 25.12.7, custom build v33; older images remain in
`images-custom/` and public releases remain available on GitHub):

```text
images-custom/openwrt-25.12.7-custom-v33-ramips-mt7621-tplink_re350-v1-squashfs-factory.bin
images-custom/openwrt-25.12.7-custom-v33-ramips-mt7621-tplink_re350-v1-squashfs-sysupgrade.bin
images-custom/openwrt-25.12.7-custom-v33-ramips-mt7621-tplink_re350-v1-initramfs-kernel.bin
images-custom/openwrt-25.12.7-custom-v33-ramips-mt7621-tplink_re350-v1.manifest
images-custom/VERSION
images-custom/sha256sums
```

Sizes: rootfs 2,589,236 B, factory 5,287,857 B, sysupgrade 5,308,990 B,
initramfs 5,114,884 B. The 6,160,384-byte OEM slot leaves ~852 KiB free.

Flash from OpenWrt LuCI. Use **Keep settings unchecked** for a clean install,
or **checked** to preserve an existing overlay (for example, a device with
`radio0` disabled and 5 GHz channel 36):

`images-custom/openwrt-25.12.7-custom-v33-ramips-mt7621-tplink_re350-v1-squashfs-sysupgrade.bin`

**Important update notes**

- Use the **sysupgrade** image in LuCI, not the factory image.
- For a clean install, uncheck **Keep settings**; the custom image contains
  the baked AP / DHCP configuration. To upgrade an existing v20 device and keep
  live changes such as `radio0` disabled and 5 GHz channel 36, check **Keep
  settings** (or use `scripts/flash-ssh.sh --keep-settings`).
- v21 moves LAN to DHCP. On the first boot after a Keep-settings upgrade, the
  `99-lan-dhcp` migration converts the old baked `192.168.1.250/24` address to
  `proto dhcp` (hostname `re350`) and removes the old gateway/DNS. Find the new
  address in the main router's lease table. If no upstream DHCP server answers,
  the extender falls back to `192.168.250.1/24` and serves
  `192.168.250.100–199` itself.
- v21 regenerates the Wi-Fi Schedule cron entries at boot and fixes overnight
  windows. The schedule still needs **Enable Wifi Schedule** in LuCI; enabling
  only an entry is not enough.
- v23 adds `/etc/re350-version` to the LuCI footer and appends it to LuCI
  JavaScript resource URLs, so browser caches cannot hide updated UI files.
- v24 defaults the NTP server list to the four standard OpenWrt pool servers
  when a preserved `system.ntp` section has none, and `sysntpd` falls back to
  those servers if neither UCI nor DHCP provides any. This keeps `ntpd` running
  after Keep-settings upgrades without overwriting an existing server list.
- v25 polishes the Wi-Fi Schedule page: clearer section descriptions/labels,
  equal-size colored manual-action buttons, both event checkboxes on one row,
  group separators, an Event name placeholder, accessible delete labels, and
  bottom-left Delete buttons aligned under each event's input column.
- v33 keeps the OpenWrt 25.12.7 base and package set, adds the post-release
  `wifi-scripts` fix for raw 64-hex PSKs in station/repeater mode, and bumps
  mt76 to r14 (`patches/0248`-`0258`): BA-session PN check at reorder release,
  reset wcid list cleanup, RX PN setup locking, per-key GTK replay counters
  for mt7603/mt76x02, and MTD/of_node reference leak fixes. `v33` local and
  `v33-public` sanitized images are built; v33 was flashed on the local
  repeater with **Keep settings** on 2027-01-01 and verified live.
- v32 fixes the issues found by the v31 hardware bug check:
  - `/usr/sbin/lan-fallback` is executable again, so the `S19lan-fallback`
    preparation and watchdog run at boot (missing mode broke LAN fallback when
    upstream DHCP was absent).
  - `wifi_schedule.sh` verifies the hostapd reply is `OK` (hostapd_cli exits
    0 even on a `FAIL` reply), logs failures, and propagates a non-zero exit
    status; disabled schedules still exit cleanly from cron/startup.
  - `/etc/hotplug.d/ntp/10-restart-cron` restarts cron after an NTP clock
    step, avoiding BusyBox crond's large time-disparity skip on first sync.
  - Flashed on the local repeater with **Keep settings** on 2026-12-29 and
    verified live; published as GitHub release `v32-public`.
- v31 upgrades the base to OpenWrt 25.12.7 (`r33553-be3d18fc70`, Linux
  6.12.122, mac80211 6.18.67), including uhttpd, hostapd, dropbear, BusyBox,
  procd and mbedTLS security fixes. The package set, configuration and mt76
  r13 backports are unchanged from v30 (manifest package names are identical);
  superseded by v32's fixes above. `v31-public` is in `images-public/` and was
  not published as a GitHub release.
- v30 fixes the scheduled off/on 5 GHz failure: `wifi_schedule.sh` now
  disables/enables AP BSSes via `hostapd_cli` instead of toggling
  `wireless.radio*.disabled` and calling `/sbin/wifi`, which reinitialized
  `mt76x2e` and could leave the AP weak/unassociable until reboot. Adds
  `hostapd-utils`, waits for hostapd control sockets at boot, and migrates
  radios left disabled by the old schedule. The sanitized public release is
  published as `v30-public`.
- v29 adds targeted mt76 backports `0242`-`0247` (`kmod-mt76` r13: MMIO copy
  bounds fix, DMA TX cleanup error handling, chain-signal RSSI averaging for
  MT7662E/MT7603E, mt76x02 RX FCS error reporting, mt7603 beacon SKB leak fix,
  and `mt76_tx()` NULL-WCID guard) and adds load average, memory available and
  memory used rows to **System → Device Info**. The sanitized public release is
  published as `v29-public`.
- v28 adds targeted mt76 backports `0235`-`0241` (`kmod-mt76` r12: CCMP PN 0
  fix, mt76x02/mt76 bad-FCS handling fixes, mt76x02 TKIP MIC reporting,
  off-channel TXQ rescheduling, early-return `ret_skb` initialization, and LED
  cleanup on `ieee80211_register_hw()` failure).
- v27 adds targeted mt76 backports `0231`-`0234` (`kmod-mt76` r10: mt76x02
  calibration/teardown fixes, mt7603 power-save loopback cleanup, TX status
  field clearing) and a new **System → Device Info** page showing uptime and
  LAN IPv4/DHCP lease data (address, gateway, DNS, DHCP server, lease
  time/remaining, interface uptime).
- v20 bakes 5 GHz channel 36/VHT80 and adds the nine mt76 TX/power-save
  backports (`kmod-mt76` r7). A Keep-settings upgrade keeps the live channel
  and `radio0` state; set `wireless.radio1.channel=36` and
  `wireless.radio1.htmode=VHT80` if the preserved config still uses another
  channel.
- v19 lowers `vm.min_free_kbytes` to 4 MB and protects `urngd`, so heavy
  throughput tests no longer leave the entropy daemon stopped.
- v8 fixes the missing-overlay bug: `99_cleanup_udhcpd` used `exit 0` from a
  sourced preinit script, which skipped `mount_root` and `/tmp/sysinfo`. v8
  makes it a no-op. After flashing v8 or later, `/overlay` should be a mounted JFFS2
  filesystem and both APs should start.
- v12 fixes the stale Wi-Fi LED device names. The stock RE350 defaults used
  `wlan0`/`wlan1`, but netifd creates `phy0-ap0`/`phy1-ap0`, so the 2.4 GHz LED
  never matched a device. v12 patches the board defaults and installs a
  one-shot `99-fix-led-netdev` migration that rewrites only the exact legacy
  values, leaving custom LED settings alone.
- **LED changes:** LuCI's per-row **Save** and the page-level **Save** only
  stage UCI changes. Use **Save & Apply** (or `uci commit system`) before
  rebooting or leaving the page. The page shows `UNSAVED CHANGES` while changes
  are still only pending.
- v13+ pins the AP interfaces to `phy0-ap0` / `phy1-ap0` in
  `/etc/config/wireless`. cfg80211 never reuses a wiphy index, so a reloaded
  `mt7603e` comes back as `phy2`, `phy3`, ... and the AP would otherwise be
  renamed `phy2-ap0`, breaking the LED netdev trigger. A one-shot
  `99-fix-ap-ifname` migration adds the missing `ifname` options on existing
  overlays; custom values are left alone.
- v12 also restarts the mt7603 beacon timer when mac80211 updates a beacon
  without sending `BSS_CHANGED_BEACON_ENABLED`. This targets the 2.4 GHz
  beacon-stall path directly.
- v11/v12 automatically reloaded `mt7603e` after every wireless
  reconfiguration. The mt76 unload path logs kernel tasklet/NAPI warnings and
  was followed by a spontaneous reboot during testing, so **v14 removes the
  automatic recovery**. The v12 timer fix handles reloads and channel changes
  directly. `/usr/sbin/mt7603-recover` remains available as a manual fallback
  if the 2.4 GHz AP ever stays down; it reloads the module once. Use it only
  when the AP is already down: the unload path is the same one that produced
  the warnings.
- The running config may report `compat_version 1.0` (swconfig) while this
  image is `1.1` (DSA). If LuCI reports an image version mismatch, also check
  **Force** (the image is correct for this device; settings are wiped anyway).
- Verify the file first:

  ```sh
  cd images-custom
  sha256sum -c sha256sums
  ```

- If LuCI still rejects the update, use TFTP recovery with the **factory**
  image (`scripts/recover-tftp.sh` serves the v33 factory image).
- v4 fixes the **Settings → DNS** `RPCError` by shipping a minimal
  `/etc/config/firewall` (the DNS page calls `uci.load('firewall')`).
- v5+ keeps both `radio0` and `radio1` enabled. v8 fixes the preinit abort
  that left `/overlay` unmounted and made both radios fail. v12 adds the
  mt7603 beacon-timer fix and corrects the Wi-Fi LED device names; v13+ pins
  the AP netdev names so the LED trigger stays valid. v14 removes the
  automatic `mt7603e` reload, so a LuCI Save & Apply or `wifi reload` now
  reconfigures the radios without a module unload. Both APs normally return
  within a few seconds; if 2.4 GHz does not, run `/usr/sbin/mt7603-recover`
  manually.

Image filenames include the OpenWrt version and a custom build number. Publish
a later build with:

```sh
scripts/publish-images.sh v33
```

## Credentials and publishing

- The real AP passphrase lives only in `files/etc/config/wireless`, which is
  ignored by git. Copy `examples/wireless.example` to
  `files/etc/config/wireless` and set the key before building.
- Prebuilt images in `images-custom/` contain the baked passphrase and are
  ignored by git. Do not publish the `.bin` files.
- The root password is set on the device after flashing; it is not baked into
  the image. Use `scripts/flash-ssh.sh`, which uploads the sysupgrade image
  over SSH, verifies its SHA256 on the device, and runs
  `sysupgrade -n --force` (or `sysupgrade --force` with `--keep-settings`):

  ```sh
  RE350_PASSWORD='...' ./scripts/flash-ssh.sh
  ```

  `RE350_HOST` is the current management address (default `re350`; if the
  host's DNS cannot resolve it, use the address from the main router's lease
  table). `RE350_REBOOT_HOST` is polled after reboot and accepts a
  space-separated list of addresses or a hostname (default
  `192.168.250.1 re350`). If v21 receives a different DHCP lease, set
  `RE350_REBOOT_HOST` to that address, or add a DHCP reservation for hostname
  `re350`. After the HTTP check, the script verifies the board name over SSH
  before declaring the device back. `RE350_IMAGE` overrides the image. Use
  `--check` to upload and verify without flashing, and `--keep-settings` to
  preserve the existing overlay.
- `scripts/flash-v4-ubus.py` is the older ubus/cgi-io path. It is unreliable
  on current images: cgi-io uploads can be reset by uhttpd timeouts, and the
  login-only ubus session may lack the `file` ACL (`sysupgrade` returns
  `Access denied`). Prefer `scripts/flash-ssh.sh`.
- `images-public/` holds sanitized images built with the
  `CHANGE_ME_WIFI_KEY` placeholder; these are the ones suitable for a GitHub
  release. Build one by copying `examples/wireless.example` over the build
  tree's `files/etc/config/wireless`, rebuilding, copying the artifacts to
  `images-public/` with the `-public` suffix, then restoring the real
  `files/etc/config/wireless`. The current public image is `v33-public` in
  `images-public/` (built 2027-01-01), with placeholder `CHANGE_ME_WIFI_KEY`,
  no real key, empty dropbear directory, unset root password and `v33-public`
  version marker; it is published as GitHub release `v33-public` (`v32-public`
  remains available as the previous release).

## What is included

The list below describes the custom source image in `images-custom/` unless
noted. The normal `images/` ImageBuilder image has a different package set.

- `luci-base`, `luci-mod-network`, `luci-mod-system`, Bootstrap theme, `uhttpd`
- `hostapd-mini` — AP only, **WPA/WPA2-PSK only**
- `relayd` + `luci-proto-relay` in the normal `images/` ImageBuilder image (not
  the custom source image) for same-subnet repeater mode
- `mt76` drivers for the RE350 radios
- BusyBox `ntpd` NTP client enabled by default (client only; NTP server disabled)
- `uhttpd` capped at 10 connections and 1 script request to reduce OOM risk
- Wi-Fi Schedule LuCI page (`wifischedule`) with Asia/Jerusalem timezone;
  disabled by default; controls the whole Wi-Fi stack. Enabling an entry is
  not enough: **Enable Wifi Schedule** must also be on. v21 regenerates cron
  entries at boot and handles schedules that span midnight.
- `iw`, `iwinfo`, basic diagnostics
- **System → Device Info** page (no `luci-mod-status` required): shows system
  uptime, load average, memory available/used, and LAN IPv4/DHCP details
  (address, gateway, DNS, DHCP server, lease time/remaining, interface uptime),
  refreshed while the page is open.

## What is NOT included

The exclusions below describe the custom source image unless noted.

- **No `luci-mod-status`** — no Overview/Firewall/Log dashboard in either
  image; use SSH `logread` for system/kernel logs. The Wireless page still
  shows radios, SSIDs and Associated Stations.
- **No `dnsmasq`/`odhcpd`** — `lan` is a DHCP client. BusyBox `udhcpd` runs
  only in fallback mode, when no upstream DHCP server responds; fallback mode
  has no DNS or internet.
- **No firewall/NAT** — this is a bridged AP/repeater image, not a router.
- **SSH** is included in the custom source image (`dropbear`) for diagnostics;
  the normal `images/` image removes it. Disable it later if not wanted.
- **No package manager** (`apk`) — cannot install packages at runtime.
- **No WPA3/SAE, 802.11r/k/v, 802.11w, mesh or WPS** — `hostapd-mini`
  (custom image) / `wpad-mini` (`images/`) are WPA/WPA2-PSK only.
- **No IPv6 DHCP/RA services** — IPv4 in practice.

## Files

```
images/               # empty after 25.12.6 cleanup; build-minimal-image.sh writes here
screenshots/
  index.html          # visual preview of the minimal LuCI UI
images-public/        # sanitized public images (placeholder Wi-Fi key)
  openwrt-25.12.7-custom-v33-public-ramips-mt7621-tplink_re350-v1-*
  VERSION
  sha256sums
scripts/
  build-minimal-image.sh
  flash-ssh.sh
  flash-v4-ubus.py
  publish-images.sh
  recover-tftp.sh
```

Verify the custom v33 images before flashing:

```sh
cd images-custom
sha256sum -c sha256sums
```

Factory SHA256:
`5a80563f9886ed958bc30cd8526ee2017a055db83f8dc36b276a2c9cf90217b6`

Sysupgrade SHA256:
`70e90800fe723af3cdd3eb75d1005686344b1323d3cd422b5c1b402d8c8125d8`

Initramfs SHA256:
`4a99588a0537e66abdc66a2a9aa06b966244747109cdd03c002d8dec5baa1c16`

---

## Flashing from the stock TP-Link firmware

The stock web UI is at `192.168.0.1` with the usual `admin` / `admin` login.
If the PC does not get an address from the stock firmware, set a static address
such as `192.168.0.2/24`.

1. Connect the PC to the RE350 Ethernet port.
2. Open `http://192.168.0.1` and log in.
3. Go to **System Tools → Firmware Upgrade**.
4. Select a **factory** image (build the minimal ImageBuilder image with
   `scripts/build-minimal-image.sh` and use `images/...-squashfs-factory.bin`,
   or use the v33 factory image), not sysupgrade.
5. Start the upgrade and **do not power off** for at least 2–3 minutes.
6. The device reboots into OpenWrt. Its LAN address is `192.168.1.1`.
7. Set the PC to a static address `192.168.1.2/24` (there is **no DHCP server**
   in this image) and open `http://192.168.1.1`.

If the stock UI rejects the file with “invalid checksum”, check that you selected
the **factory** image and try another browser. As a fallback, flash the official
OpenWrt **21.02.7 factory** image first, then use LuCI → **System → Backup /
Flash Firmware** to sysupgrade to this 25.12.7 image.

Do not use the sysupgrade image from the stock TP-Link UI.

Recovery methods are documented on the OpenWrt device page:
<https://openwrt.org/toh/tp-link/re350_v1>

---

## First boot (custom image)

1. Connect the Ethernet port to a LAN port of the main router **before**
   powering on, so the DHCP client can obtain a lease.
2. Find the extender in the main router's DHCP lease table by hostname
   `re350`, then open `http://<leased-address>`.
   - If no upstream DHCP server answers, the extender uses
     `192.168.250.1/24` and serves `192.168.250.100–199`; open
     `http://192.168.250.1`.
3. **Set a root password immediately**: System → Administration → Router Password.
   The LuCI page reloads after saving; the “No password set!” banner should
   disappear.
4. Set the correct timezone and hostname (System → System).
5. If LuCI becomes slow after boot, disable the 2.4 GHz radio (`radio0`); see
   `KNOWN_ISSUES.md`. There is no firewall/NAT in this image.

---

## Mode A — bridged access point (Ethernet uplink)

Use this when the RE350 is connected by Ethernet to the main router. The LAN is
a DHCP client by default, so no static address is needed.

1. Connect the RE350 Ethernet port to a LAN port of the main router.
2. **Network → Wireless**
   - Edit each radio: set **Country Code**, **Channel** and width.
   - Edit the AP interface: set **ESSID**, **Encryption: WPA2-PSK**, and **Key**.
   - Enable the radio/interface and Save & Apply.
3. Clients connect to the new SSID and receive DHCP from the main router.
4. The RE350 management address is the lease it received. For a stable address,
   add a DHCP reservation for hostname `re350` on the main router.

If the main router has no DHCP server, or the cable is connected after boot, the
extender uses or falls back to `192.168.250.1/24`. Run
`/usr/sbin/lan-fallback retry` after the uplink is available to try DHCP again
without rebooting.

---

## Mode B — same-subnet repeater with relayd

Use this when the RE350 has no Ethernet uplink. Best practice: use **one radio
for the upstream client (STA)** and the **other radio for the local AP**. Using
the same radio for both halves throughput.

1. **Network → Wireless → Scan** on the radio you want as uplink.
2. Select the main router's SSID → **Join Network**.
   - Enter the upstream **WPA2-PSK** passphrase.
   - Mode: **Client**.
   - Create/select network `wwan`.
   - Save & Apply.
3. On the other radio, edit the AP interface:
   - Set **ESSID**, **Encryption: WPA2-PSK**, **Key**.
   - Network: `lan`.
   - Enable and Save & Apply.
4. **Network → Interfaces → Add new interface**
   - Name: `stabridge`
   - Protocol: **Relay bridge**
   - Relay between networks: `lan` and `wwan`
   - Local IPv4 address: an unused address in the **upstream** subnet,
     e.g. `192.168.1.2`.
   - Create/Save & Apply.
5. Set the LAN management address to something that does not conflict with the
   upstream router, e.g. `192.168.8.1/24`. Do not enable a DHCP server (none is
   installed).
6. Reboot and connect a client to the new AP SSID. DHCP is relayed from the
   upstream router.

If the upstream router uses **WPA3 only**, this image cannot connect. The image
has `wpad-mini`, which supports WPA/WPA2-PSK only.

---

## LAN DHCP and fallback (custom build)

The custom source build uses netifd's DHCP client on `br-lan`:

- `/etc/config/network` — `lan` uses `proto dhcp`, hostname `re350`.
- `/usr/sbin/lan-fallback` — waits for an upstream lease and selects fallback.
- `/etc/udhcpd.conf` — fallback pool `192.168.250.100–199`,
  gateway `192.168.250.1`, no DNS.
- `/etc/config/udhcpd` — `enabled` switch for the fallback DHCP server.

At boot:

1. `lan-fallback prepare` undoes an automatic fallback from the previous boot,
   so `lan` tries DHCP again.
2. netifd runs `udhcpc` on `br-lan`.
3. `lan-fallback boot` waits up to 30 seconds for a lease. If one appears,
   `udhcpd` stays off.
4. If no lease appears, it stops the DHCP client, switches `lan` to
   `192.168.250.1/24`, and starts `udhcpd`.
5. While fallback is active, a background watchdog stops `udhcpd` briefly once
   a minute, sends a DHCP probe, and runs `retry` if an upstream server
   answers. If the probe fails, it starts `udhcpd` again.
6. The fallback DHCP server and the DHCP client are never active together, so
   the extender cannot lease an address from itself.

Commands:

```sh
# Retry DHCP after connecting the uplink (no reboot)
/usr/sbin/lan-fallback retry

# Disable the fallback DHCP server (the static fallback address still applies)
uci set udhcpd.lan.enabled='0'
uci commit udhcpd

# Check the current state
ip -4 addr show dev br-lan
logread | grep lan-fallback
```

Caveats:

- The first fallback decision is made once per boot, but the watchdog probes
  upstream DHCP once a minute and returns to DHCP automatically. Use
  `lan-fallback retry` to probe immediately after connecting the uplink.
- Each watchdog probe stops the fallback DHCP server for a few seconds; DHCP
  clients simply retry.
- Fallback mode has no internet and no DNS; it is for management only.
- Keep only one DHCP server active on the LAN. If another router with DHCP is
  connected, the extender gets a lease and keeps its own server off.
- A custom static LAN is left untouched at boot; fallback and the fallback DHCP
  server are not applied to it, and `lan-fallback retry` refuses to change it.
- A Keep-settings upgrade from v20 migrates the old baked `192.168.1.250/24`
  address to DHCP on first boot. A custom static LAN configuration is left
  untouched.

## Recovery

- **Failsafe**: hold the reset button while powering on; OpenWrt failsafe uses
  `192.168.1.1`. If LuCI is broken, use the failsafe console.
- **TFTP**: the RE350 bootloader supports a TFTP recovery method; see the
  OpenWrt device page linked above.
- **Serial console (J1)**: 57600 8N1. Pin 1 TX, pin 2 RX, pin 3 GND,
  pin 4 3.3V. Connect a 3.3V USB-TTL adapter (GND-GND, adapter RX-pin 1,
  adapter TX-pin 2). U-Boot can load the factory image with `tftpboot` or
  `loady`; this works when the reset button is broken.
- **Broken reset button**: the reset switch is GPIO 31 (active-low). With the
  unit unplugged, bridge the switch contacts while applying power; this is
  equivalent to holding Reset for bootloader recovery.
- Keep the factory image and a copy of the stock firmware available before
  flashing.

---

## Rebuilding the normal image

Use the script:

```sh
./scripts/build-minimal-image.sh
```

It downloads the OpenWrt 25.12.7 `ramips/mt7621` Image Builder, builds the
`tplink_re350-v1` profile with the minimal package set, and copies the factory
and sysupgrade images into `images/`.

Key parameters:

- Target: `ramips/mt7621`
- Profile: `tplink_re350-v1`
- Firmware slot limit: `6,160,384` bytes
- Effective rootfs budget: ~`2,621,440` bytes (64 KiB alignment)

Package set used:

```
wpad-mini relayd luci-base luci-mod-network luci-mod-system
luci-theme-bootstrap uhttpd uhttpd-mod-ubus luci-proto-relay
```

The script removes `ppp`, `dnsmasq`, `odhcp*`, `firewall4`, `nftables`,
`dropbear`, `apk`, `ca-bundle`, mbedTLS/libustream, and `wpad-basic-mbedtls`.
See the script for the complete `-package` list.

## Rebuilding the custom source image

The `images-custom/` images are built from the OpenWrt 25.12.7 source tree,
not from the Image Builder. The checkout is kept in `build/openwrt-src/`,
which is git-ignored because it contains the baked Wi-Fi PSK and all build
artifacts.

To reproduce a custom build:

1. Check out OpenWrt 25.12.7 and select `ramips/mt7621` /
   `DEVICE_tplink_re350-v1` with the package set described above.
2. Copy the repository's `files/` directory into the source root. This also
   installs the local `wifi_schedule.sh` override (overnight-window fix), the
   `wifi_schedule` init script that regenerates cron entries at boot, the
   `sysntpd` init script override that restarts ntpd after DHCP/DNS changes so
   the clock and schedule weekday stay correct, and the LuCI header/footer
   template overrides. The footer shows the version from
   `files/etc/re350-version`, and the header appends it to LuCI asset URLs to
   bust stale browser caches. Set `files/etc/re350-version` to the new custom
   version before building.
3. Apply the custom patches:
   - `patches/0002-*.patch`, `0003-*.patch`, `0004-*.patch` to the LuCI feed
   - `patches/0005-*.patch` to
     `target/linux/ramips/mt7621/base-files/etc/board.d/01_leds`
   - `patches/0006-*.patch` to
     `package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/supplicant.uc`
   - `patches/0077-*.patch` and `patches/0078-*.patch` to
     `package/kernel/mt76/patches/`
   - `patches/0202-*.patch` through `patches/0258-*.patch` to
     `package/kernel/mt76/patches/`, then set `PKG_RELEASE:=14` in
     `package/kernel/mt76/Makefile`
4. Build and republish as the next release version (do not reuse an existing
   release; `v21` is the r7 release, `v28` is r12, `v29` is r13, `v30` is
   the Wi-Fi Schedule/hostapd fix on top of r13, `v31` is the OpenWrt
   25.12.7 upgrade on top of r13, `v32` fixes the v31 boot/schedule issues,
   and `v33` is the mt76 r14/wifi-scripts fix build):

   ```sh
   cd build/openwrt-src
   make -j"$(nproc)"
   cd ../..
   scripts/publish-images.sh v33
   ```

The LED board patch only affects freshly generated configs. Existing overlays
keep their old `wlan0`/`wlan1` values; the `99-fix-led-netdev` uci-defaults
script migrates those once on the next boot. v13+ also installs
`99-fix-ap-ifname`, which fills in missing `ifname` options so the AP netdev
names stay `phy0-ap0` / `phy1-ap0` if the manual recovery reloads `mt7603e`.

---

## Ideas for later custom builds

These are measured/estimated from this image:

- Removing hidden LuCI pages (`dhcp.js`, `dns.js`, `switch.js`): **~15.5 KB**
  compressed.
- Pruning unsupported Wi-Fi UI options (WPA3/SAE, EAP/RADIUS, 802.11r/k/v,
  802.11w, mesh, WPS, 6 GHz/EHT): **~5 KB** compressed.
- Full `luci-mod-status`: **~40 KB** compressed. Both images omit it; use SSH
  `logread` for logs.
- WPA3 via `wpad-basic-mbedtls`: **~315 KB** compressed — needs a custom kernel
  and package build, not just UI pruning.
- Custom kernel/BusyBox trimming: potentially **hundreds of KB**, the best route
  if more functionality is needed.
