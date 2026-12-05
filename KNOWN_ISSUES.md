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

- v11 automatically reloads `mt7603e` after Wi-Fi reconfiguration; allow
  roughly 10–20 seconds for both APs to return. Clients briefly reconnect.
- If the 2.4 GHz AP is still missing, run `/usr/sbin/mt7603-recover` or
  power-cycle the RE350.
- Keep 5 GHz on **channel 36** for now; avoid channel 149 until a true driver
  fix is available.

**Next build checks**

- Include `luci-mod-status` so `System → System Log` and kernel messages are
  available.
- After flashing, capture `logread`/`dmesg` around:
  - boot
  - `wifi reload`
  - 5 GHz channel changes
  - radio0 `Device is not active`
- Test whether the issue reproduces with 5 GHz on 36 after a soft reboot.
- v11 implements the module-reload workaround (`rmmod mt7603e; modprobe
  mt7603e` + Wi-Fi restart) automatically after reconfiguration.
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
- This device uses `192.168.1.250` and hostname `RE350`, so the reconnect
  poll never succeeds and the page never reloads.

**Workaround**

- Refresh `http://192.168.1.250`.

**Fix**

- `patches/0002-luci-flash-reconnect.patch` changes the reconnect target to
  `window.location.host`.
- `patches/0003-luci-password-notice.patch` hides the stale banner on the
  password page and reloads after a successful change.
- Worked around in **custom v11**. v8 fixed the preinit abort that left
  `/overlay` unmounted. v11 adds a delayed, detached `mt7603e` module-reload
  recovery after wireless reconfiguration. Both APs return automatically after
  a LuCI Save & Apply, `/sbin/wifi reload`, or a per-radio restart; the device
  stays up. A manual `wifi reload` RPC may time out, but the recovery still
  completes.

## 3. Web UI becomes very slow with 2.4 GHz enabled

**Symptom**

- LuCI is fast immediately after boot.
- Enabling `radio0` (2.4 GHz / mt7603) makes LuCI pages slow and eventually
  unresponsive; ping loss to `192.168.1.250` rises.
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

  Older custom/baked sysupgrade files were found truncated to 0 bytes; use the
  verified **v11** image.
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
  both radios fail. v11 recovers the 2.4 GHz radio automatically after Wi-Fi
  reconfiguration. Use 5 GHz only if the mt7603 radio is still unstable.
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
  - v11 automatically reloads `mt7603e` and restarts Wi-Fi after a wireless
    reconfiguration, so both APs return without a power cycle.
