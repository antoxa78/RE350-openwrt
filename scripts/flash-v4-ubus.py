#!/usr/bin/env python3
"""Wait for the RE350, upload a sysupgrade image, and run sysupgrade via ubus.

LEGACY: prefer scripts/flash-ssh.sh. The login-only ubus session created here
may lack the `file` ACL, so `sysupgrade` can return `Access denied`, and
cgi-io uploads can be reset by uhttpd timeouts over Wi-Fi. The SSH flasher
uploads the image, verifies its SHA256 on the device, and runs sysupgrade.

The web UI/rpcd can be hung by the mt7603 issue. This bypasses LuCI: it logs
in through ubus, uploads the sysupgrade image with cgi-io, then runs
`sysupgrade -n --force /tmp/firmware.bin` through the file RPC.

The image defaults to the current v18 sysupgrade build. Override it with
`RE350_IMAGE=/path/to/image.bin`.

Run from the repository root:
    python3 scripts/flash-v4-ubus.py

`RE350_HOST` selects the current management address (default 192.168.1.250).
Because `sysupgrade -n` wipes settings, the device comes back on the baked
192.168.1.250 even if it answered on another address before; `RE350_REBOOT_HOST`
(default 192.168.1.250) selects the address polled after the reboot.

Power-cycle the RE350 when prompted. The script retries until the device
answers, flashes the image, and waits for it to come back.
"""

import json
import os
import subprocess
import time
import urllib.error
import urllib.request

HOST = os.environ.get("RE350_HOST", "192.168.1.250")
REBOOT_HOST = os.environ.get("RE350_REBOOT_HOST", "192.168.1.250")
PASSWORD = os.environ.get("RE350_PASSWORD")
if not PASSWORD:
    raise SystemExit("Set RE350_PASSWORD to the extender root password")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMAGE = os.environ.get("RE350_IMAGE") or os.path.join(
    ROOT,
    "images-custom",
    "openwrt-25.12.6-custom-v18-ramips-mt7621-tplink_re350-v1-squashfs-sysupgrade.bin",
)
UPLOAD = f"http://{HOST}/cgi-bin/cgi-upload"


class LoginError(RuntimeError):
    pass


def ubus(host, session, obj, method, args, timeout=10):
    payload = {
        "jsonrpc": "2.0",
        "id": 1,
        "method": "call",
        "params": [session, obj, method, args],
    }
    req = urllib.request.Request(
        f"http://{host}/ubus/",
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read())


def login(host=HOST, password=PASSWORD):
    r = ubus(
        host,
        "00000000000000000000000000000000",
        "session",
        "login",
        {"username": "root", "password": password},
        timeout=5,
    )
    if r.get("result", [None])[0] != 0:
        raise LoginError(f"login failed on {host}: {r}")
    return r["result"][1]["ubus_rpc_session"]


def http_is_up(host, timeout=3):
    try:
        urllib.request.urlopen(f"http://{host}/", timeout=timeout)
        return True
    except urllib.error.HTTPError:
        return True
    except Exception:
        return False


def wait_for_device(seconds=600):
    print(f"Waiting for {HOST} (power-cycle the RE350 now)...", flush=True)
    end = time.time() + seconds
    while time.time() < end:
        try:
            session = login()
            print(f"Device is up; session {session}", flush=True)
            return session
        except LoginError as exc:
            raise SystemExit(f"{exc} (check RE350_PASSWORD)")
        except Exception as exc:
            print(f"  not ready: {exc}", flush=True)
            time.sleep(5)
    raise SystemExit("timed out waiting for the device")


def upload(session):
    print(f"Uploading {os.path.basename(IMAGE)} ...", flush=True)
    cmd = [
        "curl",
        "-sS",
        "--max-time",
        "300",
        "-F",
        f"sessionid={session}",
        "-F",
        "filename=/tmp/firmware.bin",
        "-F",
        f"filedata=@{IMAGE};type=application/octet-stream",
        UPLOAD,
    ]
    out = subprocess.check_output(cmd, text=True)
    print(f"upload reply: {out}", flush=True)
    try:
        reply = json.loads(out)
    except Exception:
        reply = {}
    if isinstance(reply, dict) and reply.get("failure"):
        raise RuntimeError(f"upload failed: {reply}")
    return reply


def sysupgrade(session):
    print("Starting sysupgrade -n --force ...", flush=True)
    try:
        r = ubus(
            HOST,
            session,
            "file",
            "exec",
            {
                "command": "/sbin/sysupgrade",
                "params": ["-n", "--force", "/tmp/firmware.bin"],
            },
            timeout=8,
        )
        print(f"sysupgrade reply: {json.dumps(r)}", flush=True)
    except Exception as exc:
        print(f"sysupgrade RPC ended: {exc} (device is probably rebooting)", flush=True)


def wait_for_reboot(seconds=240):
    hosts = [REBOOT_HOST]
    if HOST not in hosts:
        hosts.append(HOST)
    print(f"Waiting for the device to reboot (polling {', '.join(hosts)}) ...", flush=True)
    time.sleep(20)
    end = time.time() + seconds
    while time.time() < end:
        for host in hosts:
            for password in (PASSWORD, ""):
                try:
                    session = login(host, password)
                except LoginError:
                    continue
                except Exception:
                    continue
                print(f"Device is back at {host}; session {session}", flush=True)
                r = ubus(host, session, "luci", "getVersion", {}, timeout=5)
                print(f"version: {json.dumps(r)}", flush=True)
                return
            if http_is_up(host):
                print(
                    f"Device is back at {host}, but login failed "
                    "(settings/password may have been wiped).",
                    flush=True,
                )
                return
        time.sleep(5)
    print("Device did not answer yet; check Ethernet link and retry.", flush=True)


def main():
    if not os.path.exists(IMAGE):
        raise SystemExit(f"missing image: {IMAGE}")
    session = wait_for_device()
    upload(session)
    sysupgrade(session)
    wait_for_reboot()


if __name__ == "__main__":
    main()
