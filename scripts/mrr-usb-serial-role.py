#!/usr/bin/env python3
"""Release ttyGS0 before g_serial unbind; restore login on a configured PC link."""
from pathlib import Path
import subprocess
import time

UNIT = "serial-getty@ttyGS0.service"

def read(path):
    try:
        return path.read_text().strip()
    except OSError:
        return ""

def active():
    return subprocess.run(["systemctl", "is-active", "--quiet", UNIT]).returncode == 0

def main():
    disconnected = 0
    configured = 0
    while True:
        host = any("[host]" in read(p) for p in Path("/sys/class/typec").glob("port*/data_role"))
        connected = any(read(p) == "configured" for p in Path("/sys/class/udc").glob("*/state"))
        disconnected = 0 if connected else disconnected + 1
        configured = configured + 1 if connected and not host else 0
        try:
            if (host or disconnected >= 3) and active():
                print("Release USB serial login for disconnected/host role", flush=True)
                subprocess.run(["systemctl", "stop", UNIT], check=True, timeout=15)
            elif configured == 2 and not active() and Path("/dev/ttyGS0").exists():
                print("Restore USB serial login on configured PC link", flush=True)
                subprocess.run(["systemctl", "start", "--no-block", UNIT], check=True, timeout=5)
        except (subprocess.SubprocessError, OSError) as exc:
            print(f"USB serial role update failed: {exc}", flush=True)
        time.sleep(0.25)

if __name__ == "__main__":
    main()
