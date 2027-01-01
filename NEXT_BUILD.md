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

## v33 (flashed 2027-01-01; OpenWrt 25.12.7 + post-release fixes, mt76 r14)

- OpenWrt base/package set unchanged from v32: v25.12.7
  (`r33553-be3d18fc70`, Linux 6.12.122, mac80211 6.18.67). No newer stable
  OpenWrt release or 25.12.8 tag exists yet.
- Added `patches/0006-wifi-scripts-emit-a-raw-64-hex-PSK-unquoted-for-station-mode.patch`
  (upstream `openwrt-25.12` commit `c1ce215`, main `5b47cec`): station-mode
  64-hex raw PSK is emitted unquoted instead of a 64-char quoted passphrase
  rejected by wpa_supplicant. Relevant to same-subnet repeater mode.
- Added targeted mt76 backports `patches/0248`-`0258` and bumped
  `kmod-mt76` to r14:
  - `0248` (`aa7fc239`) check the PN of a BA-session frame at reorder release
  - `0249` (`112d59c5`) take remaining wcids off `sta_poll_list` at reset
  - `0250` (`2c2df658`, adapted to per-phy `tx_lock`) take remaining wcids
    off `phy->tx_list` at reset
  - `0251` (`9f1be1ae`, adapted) set up pairwise RX PN state under `rx_lock`
  - `0252` (backport of `f79265b4` + `cafd1aa8`) keep RX replay counters per
    group key id/TID in the station vif and check group frames against their
    key counters
  - `0253` (`3a3300d4`) mt76x02: check RX PN of group addressed frames
  - `0254` (`d5d79625`) mt7603: check RX PN of group addressed frames
  - `0255` (`5883ff8c`) fix MTD reference leak in `mt76_get_of_data_from_mtd`
  - `0256` (`67c4a20a`) use `IS_REACHABLE(CONFIG_MTD)` for MTD EEPROM lookup
  - `0257` (`b94b75e4`) fix of_node reference leak in
    `mt76_get_rate_power_limits`
  - `0258` (`88c4e1ba`) put band node when MAC address loop ends early
- All new mt76 patches apply cleanly in sequence to the v32 mt76 tree; all
  51 compiled mt76 objects build with the cross compiler (including all
  mt7603/mt76x02/mt76x2 files).
- Local real-key `v33` built and published to `images-custom/`: rootfs
  2,589,236 B; factory 5,287,857 B; sysupgrade 5,308,990 B; initramfs
  5,114,884 B.
  - factory SHA256 `5a80563f9886ed958bc30cd8526ee2017a055db83f8dc36b276a2c9cf90217b6`
  - sysupgrade SHA256 `70e90800fe723af3cdd3eb75d1005686344b1323d3cd422b5c1b402d8c8125d8`
  - initramfs SHA256 `4a99588a0537e66abdc66a2a9aa06b966244747109cdd03c002d8dec5baa1c16`
- Sanitized public `v33-public` built and published to `images-public/`:
  rootfs 2,589,400 B; factory 5,287,857 B; sysupgrade 5,308,990 B; initramfs
  5,116,112 B.
  - factory SHA256 `236dd03322006f84f7ba83823db18352d0f9d6e2c82f3b3314b794e821494cdf`
  - sysupgrade SHA256 `2e3ddd9a54f1c4599d7d74784fdf6f59a084a1d5882b7fd271b956f2060a78e4`
  - initramfs SHA256 `aa4bc1fa1d44a6503d3f3ebc69b52a8a0d4b8f54c188d02a6ed577141933a117`
- Sanitized verifier: placeholder `CHANGE_ME_WIFI_KEY` only, real key absent,
  empty dropbear directory, unset root password (`root:::0:99999:7:::`),
  `v33-public` marker, executable `lan-fallback`, NTP restart hook, the
  `wifi-scripts` 64-hex PSK fix in `supplicant.uc`, and `kmod-mt76* ... r14`
  in the manifest.
- Local real-key v33 flashed over SSH with `--keep-settings`
  (`192.168.1.3`); live verification: `/etc/re350-version` and
  `/rom/etc/re350-version` are `v33`; release `25.12.7 r33553-be3d18fc70`;
  kernel 6.12.122; `/usr/share/ucode/wifi/supplicant.uc` contains the 64-hex
  PSK fix; `lan-fallback prepare` returns 0; `hostapd`, `netifd`, `uhttpd`,
  `dropbear`, `ntpd` and `crond` running; preserved 5 GHz AP on channel
  36/VHT80 (`OpenWRT_5.0GHz`, radio0 preserved disabled); no new warnings or
  errors in `logread`.
- Published GitHub release `v33-public` with the sanitized images, manifest,
  `VERSION` and `sha256sums`.

## v32 (flashed 2026-12-29; fixes for v31 boot/schedule/clock issues)

- Fixed `files/usr/sbin/lan-fallback` executable mode (100644 → 100755).
  v21-v31 images installed it non-executable, so `S19lan-fallback` logged
  `Permission denied` twice at boot and neither the fallback preparation nor
  the upstream watchdog ran.
- `files/usr/bin/wifi_schedule.sh`: `hostapd_cli enable/disable` exits 0 even
  when hostapd replies `FAIL`; the script now verifies the reply is `OK`,
  logs failures, and propagates non-zero status from `main` and
  `wifi_soft_disable`. Disabled-schedule startup still returns 0. Mock tests
  verified `OK` → rc 0 and `FAIL` → rc 1 (hostapd_cli exit 1 also rc 1).
- Added `files/etc/hotplug.d/ntp/10-restart-cron`: restarts cron after an NTP
  `step`, avoiding BusyBox crond's large `time disparity` skip on first boot
  sync.
- Sanitized public v32-public published to `images-public/`: rootfs 2,589,040
  B; factory 5,287,857 B; sysupgrade 5,308,990 B; initramfs 5,114,549 B.
  - factory SHA256 `eb32fb7d26f7a488e898abc780a3d5511c6bba75c87781b1371aa15645d728c1`
  - sysupgrade SHA256 `0e09ee257f0d900c353c7ac184d327e17483cdcc76da492e9a1aad2dc14e5a6c`
  - initramfs SHA256 `9fdd0e60c06ce0ac02068776ed210d7cf2db26a0280189b14037d283bb29a433`
- Local real-key v32 published to `images-custom/`: rootfs 2,588,904 B;
  factory 5,287,857 B; sysupgrade 5,308,990 B; initramfs 5,114,689 B.
  - factory SHA256 `b024473d9daba3cbc6e606f87cb8013de93567e71b726d9b412fa8f5db7fddfc`
  - sysupgrade SHA256 `f0f89cda08591de6da30d6beb126b5e087bd805526c124187646cabbd47d18f0`
  - initramfs SHA256 `57a72661c9ebffad6d4b2a2191c474b9244f2a77110e753968ffabe2fb9fbb02`
- Local real-key v32 flashed over SSH with `--keep-settings` (192.168.1.3);
  live verification: `/etc/re350-version` and `/rom/etc/re350-version` are
  `v32`; `/rom/usr/sbin/lan-fallback` is `0755` and
  `/usr/sbin/lan-fallback prepare` returns 0; boot log shows
  `lan-fallback: upstream DHCP lease present; using DHCP` with no permission
  errors; NTP hotplug hook present and cron restarted cleanly after the clock
  step with no time-disparity message; 5 GHz AP enabled on channel 36 with a
  client; schedule/cron preserved.
- Sanitized public v32-public verified placeholder `CHANGE_ME_WIFI_KEY` only,
  real key absent, empty dropbear directory, unset root password, `v32-public`
  marker, and fixed `lan-fallback`, `wifi_schedule.sh` and NTP hook baked in.
  Manifest package names remain identical to v30/v31. Published GitHub
  release `v32-public` with the sanitized images, manifest, `VERSION` and
  `sha256sums`.
- Removed all remaining OpenWrt 25.12.6 artifacts on 2026-12-29: old
  `images-custom/` and `images-public/` v25/v27-v30 images and manifests,
  their `sha256sums` entries, and the old `images/` 25.12.6 ImageBuilder
  baseline (`profiles.json`, `sha256sums`, images, manifest, BOM), plus the
  cached `build/openwrt-25.12.6.tar.gz` source archive. Script defaults now
  point to the v32 image; `images/` is empty and can be rebuilt with
  `scripts/build-minimal-image.sh`.

## v31 (flashed 2026-12-29; OpenWrt 25.12.7 upgrade + sanitized public image)

- Upgraded the build base from OpenWrt 25.12.6 to 25.12.7
  (`r33553-be3d18fc70`): Linux 6.12.122, mac80211 6.18.67, hostapd/uhttpd
  security fixes, dropbear 2026.95, BusyBox `udhcpc`/`tar` security fixes,
  procd hotplug sandbox-escape fixes, mbedTLS 3.6.8 and iwinfo fixes. No new
  mt76 changes affect the RE350 mt7603/mt76x2 drivers beyond the existing r13
  backports.
- Bumped default OpenWrt version to `25.12.7` (`v25.12.7` ref) in
  `scripts/ci-build.sh`, `scripts/build-minimal-image.sh` and
  `.github/workflows/build.yml`, and `files/etc/re350-version` to `v31`.
- Package set, configuration and patches are unchanged from v30: the v31
  manifest has the same package names as v30 (only versions updated), and the
  local and public manifests are identical. `dnsmasq`/`odhcpd`, firewall and
  PPP remain excluded.
- Local real-key v31 image built from the same source tree and published to
  `images-custom/`: rootfs 2,588,492 B; factory 5,287,857 B; sysupgrade
  5,308,990 B; initramfs 5,114,780 B.
  - factory SHA256 `d092163296bfe2361d83e4db30b35d0d532445b6979c92e6545f2650d94566d1`
  - sysupgrade SHA256 `9db91bc0afd683fe0efa8841009291d298a9c4d3097c99934f8f73a283dfddbc`
  - initramfs SHA256 `c10b78a898dd780e7eee279ebaf58c8b4b4eba0ec3495272884c5b9c9907852c`
- Sanitized public v31-public image built from `examples/wireless.example`
  (key `CHANGE_ME_WIFI_KEY`), verified placeholder key only, real key absent,
  empty dropbear directory, unset root password, `v31-public` version marker,
  `hostapd-utils` in the manifest, and baked patched schedule files; published
  to `images-public/*-custom-v31-public-*`: public rootfs 2,588,648 B; factory
  5,287,857 B; sysupgrade 5,308,990 B; initramfs 5,115,248 B.
  - factory SHA256 `9e45a98da8b8eb2b99d6223e4222d2700e64a311fa949f73f386d59f452a951f`
  - sysupgrade SHA256 `a65005097703bb21e2e2679dc202f6b9a294ffc460ec75e835f9d2e26507d92a`
  - initramfs SHA256 `b9a3b427fca37d058e749923ff84e1f197c7757cf277271b0e481830a9dd4f47`
- Local real-key v31 image flashed over SSH with `--keep-settings`
  (`192.168.1.3`); live verification: `/etc/re350-version` and
  `/rom/etc/re350-version` are `v31`, release `25.12.7 r33553-be3d18fc70`,
  kernel 6.12.122, `hostapd_cli` and patched `wifi_schedule.sh` baked in
  `/rom`, preserved wireless config retained (`radio0` disabled, 5 GHz
  channel 36/VHT80 AP up), Wi-Fi Schedule entries and global switch retained,
  and `hostapd`/`netifd`/`uhttpd`/`dropbear` running normally. Only the known
  PCIe BAR and `EOPNOTSUPP (-122)` log lines remain.
- Sanitized public `v31-public` image built and verified locally; GitHub
  release `v31-public` not yet published.

## v30 (flashed 2026-12-26; Wi-Fi Schedule hostapd control + sanitized public release)

- Root cause: the schedule toggled `wireless.radio*.disabled` and called
  `/sbin/wifi`, which tears down/reinitializes `mt76x2e`. After the overnight
  off/on the 5 GHz AP came back `AP-ENABLED` but weak (scan ~17% vs ~80–90%)
  with no association attempts from any client; reboot restored normal signal.
- `files/usr/bin/wifi_schedule.sh` now disables/enables AP BSSes through
  `hostapd_cli` (`disable`/`enable`, state-checked and idempotent) and leaves
  the radio devices initialized. The old rfkill path remains only as a
  fallback if hostapd control is unavailable, and for `unload_modules`.
- `hostapd-utils` is added to `configs/re350-v1.diffconfig` for
  `/usr/sbin/hostapd_cli`.
- `files/etc/init.d/wifi_schedule` waits up to 10 s for the expected number of
  hostapd control sockets before running `wifi_schedule.sh cron`, so boot-time
  schedule application also avoids the full radio teardown.
- `files/etc/uci-defaults/99-wifi-schedule-hostapd` re-enables radio devices
  left disabled by the old schedule when the global schedule switch is on.
- Bumped `files/etc/re350-version` to `v30`; local real-key v30 image built and
  published to `images-custom/`: rootfs 2,565,948 B; factory 5,153,820 B;
  sysupgrade 5,112,382 B; initramfs 4,963,095 B.
  - factory SHA256 `f6608d211cbd2ce829ecad205c838f6c291b39d997bedd763bcdf2333983f6ad`
  - sysupgrade SHA256 `a07a0f396fe186494ff014ba1b8242288dd74d611c6946e6cfaa1cb0dfd7af35`
- Local real-key v30 image flashed with `--keep-settings`; live verification:
  `/etc/re350-version` and `/rom/etc/re350-version` are `v30`, `hostapd_cli`
  and the patched `wifi_schedule.sh`/init script are baked in `/rom`, the
  preserved Wi-Fi Schedule and jobs remain enabled, AP is on channel 36/VHT80,
  `forcestop`/`start` only log `AP-DISABLED`/`AP-ENABLED` (no `Tearing down
  phy`/`Starting`), client reconnects with DHCP, and boot with the schedule
  active leaves the AP enabled.
- Sanitized public v30-public image built from `examples/wireless.example`
  (key `CHANGE_ME_WIFI_KEY`), verified placeholder key only, real key absent,
  empty dropbear directory, unset root password, `v30-public` version marker,
  `hostapd-utils` in the manifest, and baked patched schedule files; published
  to `images-public/*-custom-v30-public-*` and released on GitHub as
  `v30-public`: public rootfs 2,566,124 B; factory 5,153,820 B; sysupgrade
  5,112,382 B; initramfs 4,962,651 B.
  - factory SHA256 `820b4ff09c8e63dd6eae310b79332738b48d97db7e31230999849ebdf8f9d84c`
  - sysupgrade SHA256 `fec1ffdc90de97f18eb162cabaa69cbf647b665908bb470d34d91a1e757db52c`
  - initramfs SHA256 `e57d3c1821538d0c23df2f07114a297394e31ea4feebb0bb3112bfccc995f660`
- Published GitHub release `v30-public`.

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

## v29 (flashed 2026-12-24; mt76 r13 backports + Device Info load/memory)

- Added targeted mt76 backports `patches/0242-*` through `patches/0247-*`,
  copied into the build tree with `kmod-mt76` bumped to `r13`:
  - `0242` (`04017929`) mt76: fix out-of-bounds access in MMIO copy helpers
  - `0243` (`e0d23f35`) mt76: DMA: avoid reclaiming unread TX descriptors on
    register error
  - `0244` (`ed623597`) mt76: feed the station RSSI average from the chain
    signals (fixes AGC/gain-control input for MT7662E and station RSSI input
    for MT7603E)
  - `0245` (`f5dc4270`) mt76x02: report RX FCS errors to mac80211
  - `0246` (`099844ec`) mt7603: free beacon SKB on error
  - `0247` (`2ca4d428`) mt76: fix possible NULL access in `mt76_tx()`
- Added **Load Average**, **Memory Available** and **Memory Used** rows to the
  **System → Device Info** page (`files/www/luci-static/resources/view/system/info.js`),
  using the existing `system.info` RPC and read-only ACL (no `luci-mod-status`).
- Bumped `PKG_RELEASE` to `13` (`scripts/ci-build.sh` and the build tree's
  `package/kernel/mt76/Makefile`) and `files/etc/re350-version` to `v29`.
- Clean `package/kernel/mt76` rebuild passed with all patches applied; full
  local real-key v29 image built and published to `images-custom/` with
  `kmod-mt76* ... r13` modules. Image sizes: rootfs 2,555,260 B; factory
  5,088,284 B; sysupgrade 5,112,382 B; initramfs 4,948,694 B.
  - factory SHA256 `6e56671f34d8fc150fd671e1ff30d94659d9ee5ad972a9e3d0c32afbf05bb3ca`
  - sysupgrade SHA256 `614f286e24385d81b5f4309ccc1068942ea96164c95cf237dccc39399fadb8ef`
  - initramfs SHA256 `52fffb8f94727ae4380eaeb2486c1f7e253ac764cfb1ba7dba6c3ee4c11c20de`
- Local real-key v29 image flashed with `--keep-settings`; live verification:
  `/etc/re350-version` is `v29`, 5 GHz remains channel 36/VHT80, the Device
  Info view on the device contains the load/memory rows, and dmesg has no mt76
  errors.
- Sanitized public v29 image built from `examples/wireless.example` (key
  `CHANGE_ME_WIFI_KEY`), verified placeholder key only, real key absent, empty
  dropbear directory, unset root password, `v29-public` version marker, and
  r13 modules in the manifest; published to
  `images-public/*-custom-v29-public-*` and released on GitHub as
  `v29-public`: public rootfs 2,555,276 B; factory 5,088,284 B; sysupgrade
  5,112,382 B; initramfs 4,948,702 B.
  - factory SHA256 `b196741570480a7a5087617f7887b12678daf8d756e580f55bf29a961d3b1bc3`
  - sysupgrade SHA256 `146fdfd81aa78e9ee293fc70339ba35c67d7346e3a6c8de92dd651e597300346`
  - initramfs SHA256 `4f0b880c89c41df150d74590c5f82cfb170134b54313050a873b3b86bf0884b9`
- Published GitHub release `v29-public`.

## v28 (flashed 2026-12-21; mt76 r12 backports + sanitized public release)

- Added targeted mt76 backports `patches/0235-*` through `patches/0241-*`,
  copied into the build tree with `kmod-mt76` bumped to `r12`:
  - `0235` (`db325d8a`) mt76x02: do not send a CCMP PN of 0
  - `0236` (`efd7a496`) mt76x02: keep frames with a bad FCS away from the station
  - `0237` (`50935bd3`) mt76: don't let frames with a bad FCS update station state
  - `0238` (`35222c00`) mt76x02: report TKIP MIC failures
  - `0239` (`0616de4a`) mt76: keep skipped txqs scheduled while off-channel
    (backport drops the `vif->txq_mgmt` return, absent in 6.12 mac80211)
  - `0240` (`d784970c`) mt76: clear `ret_skb` on early return in
    `mt76_mcu_send_and_get_msg()`
  - `0241` (`a0276c97`) mt76: unregister the LED when
    `ieee80211_register_hw()` fails
- Bumped `files/etc/re350-version` to `v28`.
- Local real-key v28 image built and flashed with `--keep-settings`; live
  verification: `/etc/re350-version` is `v28`, `kmod-mt76` r12 modules are
  installed, 5 GHz remains channel 36/VHT80, the preserved 2.4 GHz AP disable
  state remains, Wi-Fi Schedule config/cron entries are preserved, and dmesg
  has no mt76 errors. Real-key image sizes: rootfs 2,554,448 B; factory
  5,088,284 B; sysupgrade 5,112,382 B; initramfs 4,947,697 B.
  - factory SHA256 `a311c602cacbf3218e4314f9d57e9ce1cccfa1213ba2f1c3a3f1c3c31936d725`
  - sysupgrade SHA256 `4dc291f287c7cb3786cd70894de98e733c481340bccdaa29fb449daeb8e3c397`
  - initramfs SHA256 `fff40528514216e6b7c5f9631b8c5fe29698dedf98e498e5bfa89d1e717b0cd1`
- Sanitized public image built from `examples/wireless.example` (key
  `CHANGE_ME_WIFI_KEY`), verified `v28-public` version, no real Wi-Fi key,
  empty dropbear directory, unset root password, and r12 modules in the
  manifest; published to `images-public/*-custom-v28-public-*` and released on
  GitHub as `v28-public`: public rootfs 2,554,380 B; factory 5,088,284 B;
  sysupgrade 5,112,382 B; initramfs 4,947,391 B.
  - factory SHA256 `c871bed8fef9b06c36ba4c32c5420b81c4b35e26bd1534e6dc120061a358eb3a`
  - sysupgrade SHA256 `7fcea979dfc2d981323f2252674125cc869b4e6bb9b1bbde887c6a0963f1569a`
  - initramfs SHA256 `f59e532f99a1d2f03da2ef1f366ec6a004b5e4480a1b7f5af399ff14e4b877ec`
- Published GitHub release `v28-public`.

## v27 (flashed 2026-12-18; mt76 r10 + Device Info page + sanitized public release)

- Added targeted mt76 backports `patches/0231-*` through `patches/0234-*`,
  copied into the build tree with `kmod-mt76` bumped to `r10`:
  - `0231` (`5414afe9`) mt76x02: stop calibration work on a channel change
  - `0232` (`6c215f9b`) mt7603: discard power-save loopbacks after wakeup
  - `0233` (`425c543b`) mt76x02: drain tasklets during teardown
  - `0234` (`57d177d3`) mt76: clear TX status fields left over from control data
- Added **System → Device Info** page showing live system uptime and LAN
  IPv4/DHCP details: interface/protocol, address/prefix, gateway, DNS, DHCP
  server/hostname, lease time/remaining, and interface uptime. It uses a
  dedicated read-only ACL (`luci-mod-system-info`) and needs no
  `luci-mod-status` package. Fixed an initial v26 bug where the
  `network.interface` RPC `expect` unwrapped the reply to an array while the
  view looked for `.interface`.
- Bumped `files/etc/re350-version` to `v27`.
- Local real-key v27 image built and flashed with `--keep-settings`; live
  verification: `/etc/re350-version` is `v27`, `kmod-mt76` r10 modules are
  installed, 5 GHz remains channel 36/VHT80, radio0 remains disabled, and
  Wi-Fi Schedule config/cron entries are preserved.
- Sanitized public image built from `examples/wireless.example` (key
  `CHANGE_ME_WIFI_KEY`), verified no real key in the extracted rootfs, empty
  dropbear directory, and unset root password, published to
  `images-public/*-custom-v27-public-*`, and released on GitHub as
  `v27-public`: public rootfs 2,554,132 B; factory 5,088,284 B; sysupgrade
  5,112,382 B; initramfs 4,946,768 B.
  - factory SHA256 `48c4a970e3fd7950a0a127fa4937fbbe1ebf09793b9d2d771ee4811d4df2e69e`
  - sysupgrade SHA256 `746a4be31663a4457811eec86a7c051c40a34d3fda0685d83286f39ad860078f`
  - initramfs SHA256 `ba5f8d14b4720a27f388c04a44983b219635356ca7ddd98c099414724692b55a`
- Published GitHub release `v27-public`.

## v25 (flashed 2026-12-15; Wi-Fi Schedule polish + sanitized public release)

- `files/www/luci-static/resources/view/wifischedule/wifischedule.js`: polished
  the Wi-Fi Schedule page with clearer titles/labels and section help text,
  equal-size colored manual-action buttons (`120×28`), both event checkboxes on
  the same row with matching vertical alignment, group separators, an Event
  name placeholder, accessible delete-button labels, and Delete buttons at the
  bottom-left of each event group aligned under the input column (`x=205`).
- Bumped `files/etc/re350-version` to `v25`.
- Local real-key image built and published as `images-custom/*-custom-v25-*`:
  rootfs 2,552,768 B; factory 5,088,284 B; sysupgrade 5,112,382 B;
  initramfs 4,944,918 B.
  - factory SHA256 `16bca94c00c287a99603bd94d9e6f848e86280d66cd0f1c322aab28286cb4a92`
  - sysupgrade SHA256 `0493c681a61fe3e1d3fae38c3f42e3d4fdaa9491de95eab17352fbff1f724c64`
  - initramfs SHA256 `b020ca6eba099822c48bd2c64602896e25daca147c5cfbbcd24fdadfd264e9d0`
- Sanitized public image built from `examples/wireless.example` (key
  `CHANGE_ME_WIFI_KEY`), with the real key verified absent from the extracted
  rootfs and empty dropbear/shadow checks passing, published to
  `images-public/*-custom-v25-public-*`, and released on GitHub as
  `v25-public`: public rootfs 2,552,732 B; factory 5,088,284 B; sysupgrade
  5,112,382 B; initramfs 4,944,775 B.
  - factory SHA256 `2cca7f78fd6fb29b35b00601e3671689c01271d57a85330b9c448fe3053cc9c7`
  - sysupgrade SHA256 `39c0d505945d36a14d4bb493e6229d5dc14cb179d5eafec651ab8537879add24`
  - initramfs SHA256 `d61573038ce6e2f151ad0b2c084b0b928d201d59b3161456d808dd8118f9ae90`
- Flashed to the extender with `scripts/flash-ssh.sh --keep-settings`; the
  helper waited for a new boot ID and reported `custom build v25`. Live
  verification: `/etc/re350-version` is `v25`; LuCI footer shows
  `Custom build v25` and the JS asset URL ends in `-v25`; page renders with no
  console errors, equal `120×28` manual buttons, both event checkboxes at the
  same y-coordinate, Delete buttons at `x=205`, and section separators; NTP is
  running with the four pool servers; Night/Weekend cron entries, radio0
  disabled, and 5 GHz channel 36/VHT80 remain preserved; no mt76 dmesg errors.
- Published GitHub release `v25-public`.

## v24 (flashed 2026-12-15; NTP fallback + sanitized public release)

- `files/etc/uci-defaults/99-time-ntp` now adds the four standard OpenWrt pool
  servers on clean setup only when `system.ntp.server` is empty, preserving any
  administrator-provided list.
- `files/etc/init.d/sysntpd` falls back to those four pool servers when neither
  UCI nor the upstream DHCP lease provides NTP servers, so a preserved
  Keep-settings config with an empty server list still starts `ntpd`.
- Bumped `files/etc/re350-version` to `v24`; the LuCI footer and versioned JS
  asset URL now identify the new image.
- Local real-key image built and published as `images-custom/*-custom-v24-*`:
  rootfs 2,551,988 B; factory 5,088,284 B; sysupgrade 5,112,382 B;
  initramfs 4,944,697 B.
  - factory SHA256 `3f324f56e1c59a966b724a8638eb4e42cef1ffb7d5a1811ecd9e45acfa0b6213`
  - sysupgrade SHA256 `363ec35532903e0ad4bfa7017a092f21f75421575e699bdf899a8dfc737b6315`
  - initramfs SHA256 `2b2f552df0a60bf8bb5ea79e9dba1741324e5f670ffc9b65840999ab8fa86cea`
- Sanitized public image built from `examples/wireless.example` (key
  `CHANGE_ME_WIFI_KEY`), with the real key verified absent from the extracted
  rootfs, published to `images-public/*-custom-v24-public-*`, and released on
  GitHub as `v24-public`: public rootfs 2,551,944 B; factory 5,088,284 B;
  sysupgrade 5,112,382 B; initramfs 4,945,470 B.
  - factory SHA256 `62e9e44feb0409041f56ac071e294b6af387cb4fd8f54c70d24204ca1834a16c`
  - sysupgrade SHA256 `00cbc495475dcbe1b0e84b3fb8bdfe0c304574b96464701c5c577f4f656646e7`
  - initramfs SHA256 `684e60b5d3a3f1e6c59b81ca1b0f94508bedea3a515214c675979a3d831711ec`
- First Keep-settings flash attempt reached `Commencing upgrade` but the
  router came back on v23; the flash helper had accepted the still-old system
  before reboot. A retry of the same SHA256-verified image with a wait for a
  fresh boot succeeded. `scripts/flash-ssh.sh` now compares
  `/proc/sys/kernel/random/boot_id` before/after and prints the installed
  `/etc/re350-version`.
- Live v24 verified after the retry: `/etc/re350-version` is `v24`; LuCI
  footer shows `Custom build v24` and the JS asset URL ends in `-v24`; NTP is
  enabled, running, and its fallback to the four pool servers was tested with
  the UCI server list cleared and then restored; Night/Weekend cron entries,
  general/global schedule settings, disabled radio0, and 5 GHz channel
  36/VHT80 are preserved; no mt76 errors in dmesg.

## v23 (flashed 2026-12-15; LuCI cache/version fixes)

- Added `files/etc/re350-version` (`v23`), a LuCI header override that appends
  the custom version to the `luci.js` resource URL, and a Bootstrap footer
  override that displays `Custom build v23`.
- Verified on the live router that the fixed Wi-Fi Schedule layout loads through
  the versioned asset URL with no browser console errors; the footer displays
  the custom version.
- Built and published as `images-custom/*-custom-v23-*`, then flashed with
  `scripts/flash-ssh.sh --keep-settings`. The router returned successfully,
  retained the Night/Weekend schedules and the disabled 2.4 GHz AP, and the
  5 GHz AP remained active on channel 36/VHT80.
- Post-flash testing found that the preserved `/etc/config/system` had NTP
  enabled but no static servers, while the upstream DHCP lease advertised no
  NTP server. As a result, `sysntpd` reported enabled but had no running
  instance. The live config was repaired with the four standard OpenWrt pool
  servers and verified running. The follow-up source changes for this issue
  are included in v24.

## v22 (flashed 2026-12-14; post-v21 fixes)

- `files/etc/init.d/sysntpd`: restart ntpd on reload so the jailed process
  rebinds the current `/tmp/resolv.conf.d/resolv.conf.auto` after DHCP/DNS
  changes. Fixes the stale clock/wrong-weekday problem that made Wi-Fi
  Schedule apply the wrong day and shut Wi-Fi down. Keep `START=98` and
  `USE_PROCD=1` in the first 10 lines of the script: `rpcd`'s `rc` plugin reads
  only that header for `ubus call rc list`, which is what the LuCI NTP checkbox
  uses to display/save its state.
- `files/www/luci-static/resources/view/wifischedule/wifischedule.js`: align the
  "New event" input/Add button with the Day(s) of Week / time value column and
  place "Force disabling wifi even if stations associated" next to Enable mode.
  Keep a `data-field` wrapper bound to the option instance when moving the
  checkbox; otherwise LuCI's `isActive()` treats it as hidden and removes the
  option on save.
- Added targeted mt76 backports `patches/0211-*` through `patches/0230-*`,
  copied into the build tree with `kmod-mt76` bumped to `r9`:
  - `0211` restart mt76x02 `mac_work` after channel change
  - `0212`–`0214` mt7603 PSE reset tracking, watchdog timeout trigger, dead
    broadcast recovery
  - `0215`–`0219` mt7603 U-APSD/PS buffering and loopback fixes
  - `0220`–`0221` mt76x02 watchdog station retention and group-key PN sync
  - `0222`–`0224` mt76x02 group-wcid handling, RX padding validation, QoS
    control parsing
  - `0225`–`0228` mt7603 MCU response validation, TXS OOB read, RX header-gap
    guard, global station WCID initialization
  - `0229` (`0241c2bd`) remove a replayed station from the driver before the
    add, opting mt76x0/mt76x2 into keeping replayed WCIDs
  - `0230` (`331cd72f`) keep an unpublished WCID off the TX and poll lists
- Deferred `55797bf6` and `d5d79625` (group-addressed RX PN checks for
  mt76x02/mt7603): they depend on the larger upstream RX PN rework
  (`59b149d2`, `aa7fc239`, `3c17c4d9`, `f79265b4`, `cdb5300c`, `db66b9ab`,
  `fe35e552`) and do not compile against the 25.12 mt76 core.
- Clean `package/kernel/mt76` rebuild passed with all 20 patches applied and
  produced r9 `mt76.ko`, `mt76x02-lib.ko`, `mt7603e.ko`, `mt76x2-common.ko`
  and `mt76x2e.ko`.
- Additional compile check of the normally disabled mt76x0e/mt76x0u/mt76x2u
  paths succeeded (`mt76x0/main.o`, `mt76x0/usb.o`, `mt76x2/usb_main.o` and
  related objects built with `CONFIG_MT76_USB`/`CONFIG_MT76x02_USB` enabled);
  modpost only lacked USB-core symbols because USB kernel modules are disabled
  in the RE350 image.
- Full `make -C build/openwrt-src` image build passed with the updated
  `sysntpd` and `wifischedule.js` overlays baked into `root.squashfs`
  (hashes match the repository files) and r9 modules installed:
  rootfs 2,551,724 B, factory 5,088,284 B, sysupgrade 5,112,382 B,
  initramfs 4,943,563 B.
- Published as `images-custom/*-custom-v22-*` and flashed to the router on
  2026-12-14 with `scripts/flash-ssh.sh --keep-settings` (SHA256 verified
  before flashing). Post-flash verification: `kmod-mt76-core` and
  `kmod-mt7603` are `r9`; installed module hashes match the build tree;
  `/etc/init.d/sysntpd` and `/www/luci-static/resources/view/wifischedule/
  wifischedule.js` match the repository; NTP is enabled and running; the
  preserved Wi-Fi Schedule config/cron entries and 5 GHz AP are active. The
  preserved `wireless.default_radio0.disabled='1'` setting remains in place.

## v21 (historical)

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
- `patches/0006-wifi-scripts-emit-a-raw-64-hex-PSK-unquoted-for-station-mode.patch`
  — post-25.12.7 stable fix (`c1ce215`) making a 64-hex raw PSK work in
  station/repeater mode (emitted unquoted). Included in custom **v33**.
- `patches/0248`-`0258` — targeted mt76 backports (`kmod-mt76` r14):
  BA-session PN check at reorder release, reset wcid list cleanup, RX PN setup
  locking, per-key GTK replay counters for mt7603/mt76x02, and MTD/of_node
  reference leak fixes. Included in custom **v33**.

## Versioned images

- `scripts/publish-images.sh <custom-version>` copies the source-build
  artifacts into `images-custom/` as:
  `openwrt-<openwrt-version>-custom-<n>-ramips-mt7621-tplink_re350-v1-*`
- `images-custom/VERSION` records the OpenWrt version/code, custom build
  number and build date.
- Current image set: **custom v33** (flashed 2027-01-01 on OpenWrt 25.12.7;
  sanitized `v33-public` published as GitHub release). `v32-public` and earlier
  `v30-public`, `v29-public`, `v28-public`, `v27-public`, `v25-public`,
  `v24-public`, `v21-public`, `v20-public`, `v19-public` remain on GitHub as
  fallbacks; `v31-public` was not released. Local `images-custom/` keeps v33
  and v32 (both OpenWrt 25.12.7; v31 local copy removed); local
  `images-public/` keeps v33-public, v32-public and v31-public.
  All local OpenWrt 25.12.6 images/manifests and the old `images/` 25.12.6
  ImageBuilder baseline were removed on 2026-12-29; `images/` is empty and can
  be rebuilt with `scripts/build-minimal-image.sh`.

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
