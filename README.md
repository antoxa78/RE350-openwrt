# TP-Link RE350 v1.0 — OpenWrt 25.12.6 minimal LuCI

Status: **minimal LuCI build (no Status module) is built and verified, not yet flashed.**

This project currently starts with the **minimal LuCI image: `luci-base` +
`luci-mod-network` + `luci-mod-system`, with NO `luci-mod-status` module.** That is
the only image in `images/` right now. It is a size-optimized OpenWrt image for the
TP-Link RE350 v1.0 (`tplink_re350-v1`, MT7621A, 8 MB flash, 64 MB RAM), intended as
a **bridged AP** or **same-subnet Wi-Fi repeater**.

## Image summary

| Item | Value |
|---|---|
| OpenWrt | 25.12.6 (r33311-981c978eff) |
| Kernel | 6.12.112 |
| Wi-Fi driver | `mt76` 2026.03.19 (`kmod-mt7603`, `kmod-mt76x2`) |
| LuCI | 26.336.75555, Bootstrap theme |
| Rootfs (squashfs) | 2,617,904 bytes |
| Factory image | 5,956,736 bytes |
| Sysupgrade image | 5,964,350 bytes |
| OEM firmware slot | 6,160,384 bytes (`0x5e0000`) |
| Free space in slot | factory: 203,648 bytes; sysupgrade: 196,034 bytes |

The rootfs is only ~3.5 KB below the next 64 KiB alignment boundary, so this
image is intentionally minimal. Do not add packages without rebuilding and
re-checking the size.

## Custom kernel image (`images-custom/`)

The source-built image adds:

- BusyBox `udhcpd` DHCP server with one-shot upstream autodetect
- No `dnsmasq`/`odhcpd`; DNS is forwarded to the main router `192.168.1.1`
- `/usr/sbin/dhcp-autodetect` (automatic DHCP server on/off based on upstream)
- `luci-mod-status` (System Log / kernel log pages)
- Minimal LuCI + Bootstrap theme
- Baked AP/LAN config: `192.168.1.250`, `OpenWRT_2.4GHz` / `OpenWRT_5.0GHz`,
  WPA2, country IL, 5 GHz channel 36
- No firewall/NAT, PPP, odhcpd, or package manager
- `hostapd-mini` (AP-only) instead of `wpad-mini`; `dropbear` included for diagnostics
- 16 MB zram swap and early OOM protection for `netifd`/`hostapd`
- Kernel IPv6 and netfilter disabled; `-Os`; unused drivers disabled

Images (OpenWrt 25.12.6, custom build v11):

```text
images-custom/openwrt-25.12.6-custom-v11-ramips-mt7621-tplink_re350-v1-squashfs-factory.bin
images-custom/openwrt-25.12.6-custom-v11-ramips-mt7621-tplink_re350-v1-squashfs-sysupgrade.bin
images-custom/openwrt-25.12.6-custom-v11-ramips-mt7621-tplink_re350-v1-initramfs-kernel.bin
images-custom/openwrt-25.12.6-custom-v11-ramips-mt7621-tplink_re350-v1.manifest
images-custom/VERSION
images-custom/sha256sums
```

Sizes: factory 5,481,500 B, sysupgrade 5,440,062 B, initramfs 5,289,670 B.
The 6,160,384-byte OEM slot leaves ~524–547 KB free.

Flash from OpenWrt LuCI with **Keep settings unchecked**:

`images-custom/openwrt-25.12.6-custom-v11-ramips-mt7621-tplink_re350-v1-squashfs-sysupgrade.bin`

**Important update notes**

- Use the **sysupgrade** image in LuCI, not the factory image.
- Uncheck **Keep settings**. The custom image already contains the baked
  `192.168.1.250` / AP / DHCP configuration.
- v8 fixes the missing-overlay bug: `99_cleanup_udhcpd` used `exit 0` from a
  sourced preinit script, which skipped `mount_root` and `/tmp/sysinfo`. v8
  makes it a no-op. After flashing v8 or later, `/overlay` should be a mounted JFFS2
  filesystem and both APs should start.
- v11 automatically recovers the 2.4 GHz radio after a wireless
  reconfiguration. A LuCI Save & Apply, `/sbin/wifi reload`, or a per-radio
  restart schedules a delayed `mt7603e` module reload and Wi-Fi restart
  (~10 s later). Both APs return automatically; clients briefly reconnect.
  A manual `wifi reload` RPC may time out but the recovery still completes.
- The running config may report `compat_version 1.0` (swconfig) while this
  image is `1.1` (DSA). If LuCI reports an image version mismatch, also check
  **Force** (the image is correct for this device; settings are wiped anyway).
- Verify the file first:

  ```sh
  cd images-custom
  sha256sum -c sha256sums
  ```

- If LuCI still rejects the update, use TFTP recovery with the **factory**
  image, or flash the valid fallback sysupgrade in `images/`.
- v4 fixes the **Settings → DNS** `RPCError` by shipping a minimal
  `/etc/config/firewall` (the DNS page calls `uci.load('firewall')`).
- v5+ keeps both `radio0` and `radio1` enabled. v8 fixes the preinit abort
  that left `/overlay` unmounted and made both radios fail. v11 adds automatic
  recovery after Wi-Fi reconfiguration: both APs should return on their own
  within roughly 10–20 seconds after a LuCI Save & Apply or a radio restart.

Image filenames include the OpenWrt version and a custom build number. Publish
a later build with:

```sh
scripts/publish-images.sh v12
```

## Credentials and publishing

- The real AP passphrase lives only in `files/etc/config/wireless`, which is
  ignored by git. Copy `examples/wireless.example` to
  `files/etc/config/wireless` and set the key before building.
- Prebuilt images in `images-custom/` contain the baked passphrase and are
  ignored by git. Do not publish the `.bin` files.
- The root password is set on the device after flashing; it is not baked into
  the image. `scripts/flash-v4-ubus.py` requires `RE350_PASSWORD` in the
  environment.

## What is included

- `luci-base`, `luci-mod-network`, `luci-mod-system`, Bootstrap theme, `uhttpd`
- `hostapd-mini` — AP only, **WPA/WPA2-PSK only**
- `relayd` + `luci-proto-relay` — same-subnet repeater via relay bridge
- `mt76` drivers for the RE350 radios
- `iw`, `iwinfo`, `relayd`, basic diagnostics

## What is NOT included

- **No `luci-mod-status`** — no Overview/Firewall/Log dashboard. The Wireless
  page still shows radios, SSIDs and Associated Stations.
- **No `dnsmasq`/`odhcpd`** — DHCP is provided by BusyBox `udhcpd`, which the
  autodetect script starts only when no upstream DHCP server responds.
- **No firewall/NAT** — this is a bridged AP/repeater image, not a router.
- **SSH is included in v6** (`dropbear`) for diagnostics; disable it later if not wanted.
- **No package manager** (`apk`) — cannot install packages at runtime.
- **No WPA3/SAE, 802.11r/k/v, 802.11w, mesh or WPS** — `wpad-mini` is WPA2-PSK only.
- **No IPv6 DHCP/RA services** — IPv4 in practice.

## Files

```
images/
  openwrt-25.12.6-ramips-mt7621-tplink_re350-v1-squashfs-factory.bin
  openwrt-25.12.6-ramips-mt7621-tplink_re350-v1-squashfs-sysupgrade.bin
  openwrt-25.12.6-ramips-mt7621-tplink_re350-v1.manifest
  openwrt-25.12.6-ramips-mt7621-tplink_re350-v1.bom.cdx.json
  profiles.json
  sha256sums
screenshots/
  index.html          # visual preview of the minimal LuCI UI
scripts/
  build-minimal-image.sh
```

Verify the images before flashing:

```sh
cd images
sha256sum -c sha256sums
```

Factory SHA256:
`a7234e358241ea234e5c460a4b589f1fbc0f83d50a4913e4920710c27a125cec`

Sysupgrade SHA256:
`cb2da2f2f4e5dfb047d25712a41ac0267109f40f22bd9478625f488812358c1f`

---

## Flashing from the stock TP-Link firmware

The stock web UI is at `192.168.0.1` with the usual `admin` / `admin` login.
If the PC does not get an address from the stock firmware, set a static address
such as `192.168.0.2/24`.

1. Connect the PC to the RE350 Ethernet port.
2. Open `http://192.168.0.1` and log in.
3. Go to **System Tools → Firmware Upgrade**.
4. Select `images/...-squashfs-factory.bin` (**factory**, not sysupgrade).
5. Start the upgrade and **do not power off** for at least 2–3 minutes.
6. The device reboots into OpenWrt. Its LAN address is `192.168.1.1`.
7. Set the PC to a static address `192.168.1.2/24` (there is **no DHCP server**
   in this image) and open `http://192.168.1.1`.

If the stock UI rejects the file with “invalid checksum”, check that you selected
the **factory** image and try another browser. As a fallback, flash the official
OpenWrt **21.02.7 factory** image first, then use LuCI → **System → Backup /
Flash Firmware** to sysupgrade to this 25.12.6 image.

Do not use the sysupgrade image from the stock TP-Link UI.

Recovery methods are documented on the OpenWrt device page:
<https://openwrt.org/toh/tp-link/re350_v1>

---

## First boot (custom image)

1. Open `http://192.168.1.250`.
2. **Set a root password immediately**: System → Administration → Router Password.
   The LuCI page reloads after saving; the “No password set!” banner should
   disappear.
3. Set the correct timezone and hostname (System → System).
4. DHCP autodetect checks for an upstream DHCP server on `br-lan`. If one
   answers, BusyBox `udhcpd` stays off; otherwise it starts automatically.
5. If LuCI becomes slow after boot, disable the 2.4 GHz radio (`radio0`); see
   `KNOWN_ISSUES.md`. There is no firewall/NAT in this image.

---

## Mode A — bridged access point (Ethernet uplink)

Use this when the RE350 is connected by Ethernet to the main router.

1. **Network → Interfaces → LAN → Edit**
   - Set **Protocol: Static address**.
   - Use an address in the upstream LAN that is outside the upstream DHCP pool,
     e.g. `192.168.1.2/24` if the main router is `192.168.1.1`.
   - Save & Apply.
2. Connect the RE350 Ethernet port to a LAN port of the main router.
3. **Network → Wireless**
   - Edit each radio: set **Country Code**, **Channel** and width.
   - Edit the AP interface: set **ESSID**, **Encryption: WPA2-PSK**, and **Key**.
   - Enable the radio/interface and Save & Apply.
4. Clients connect to the new SSID and receive DHCP from the main router.

If the main router is also `192.168.1.1`, do not give the RE350 the same address;
use `192.168.1.2` or a management address in another subnet.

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

## DHCP autodetect (custom build)

The custom source build uses BusyBox `udhcpd` and a one-shot autodetect:

- `/usr/sbin/dhcp-autodetect`
- `/etc/init.d/dhcp-autodetect`
- `/etc/udhcpd.conf` — pool `192.168.1.100–199`, gateway/DNS `192.168.1.1`
- `/etc/config/udhcpd` — `enabled` / `autodetect` switches

At boot it:

1. Stops `udhcpd` so it cannot detect itself.
2. Sends a DHCP probe on `br-lan` using BusyBox `udhcpc`.
3. If another DHCP server answers, it leaves `udhcpd` **stopped**.
4. If no DHCP server answers, it starts `udhcpd`.

Opt out or force it:

```sh
# Disable the local DHCP server entirely
uci set udhcpd.lan.enabled='0'
uci commit udhcpd

# Skip autodetection and always start udhcpd
uci set udhcpd.lan.autodetect='0'
uci set udhcpd.lan.enabled='1'
uci commit udhcpd

# Manual start (the init guard requires this flag)
UDHCPD_MANUAL=1 /etc/init.d/udhcpd start
```

Caveats:

- Detection runs at boot only. If the main router’s DHCP state changes later,
  reboot the RE350 or run `/usr/sbin/dhcp-autodetect` again.
- The upstream DHCP server must be on the same L2/`br-lan`.
- The local DHCP server is off for a few seconds while probing.
- Keep only one DHCP server active on the LAN.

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

It downloads the OpenWrt 25.12.6 `ramips/mt7621` Image Builder, builds the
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

---

## Ideas for later custom builds

These are measured/estimated from this image:

- Removing hidden LuCI pages (`dhcp.js`, `dns.js`, `switch.js`): **~15.5 KB**
  compressed.
- Pruning unsupported Wi-Fi UI options (WPA3/SAE, EAP/RADIUS, 802.11r/k/v,
  802.11w, mesh, WPS, 6 GHz/EHT): **~5 KB** compressed.
- Full `luci-mod-status`: **~40 KB** compressed — does not fit without removing
  other pages or shrinking the kernel.
- WPA3 via `wpad-basic-mbedtls`: **~315 KB** compressed — needs a custom kernel
  and package build, not just UI pruning.
- Custom kernel/BusyBox trimming: potentially **hundreds of KB**, the best route
  if more functionality is needed.
