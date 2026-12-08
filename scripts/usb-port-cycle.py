#!/usr/bin/env python3
"""Cycle the USB port a wedged fastboot device hangs on.

When a fastboot transfer is interrupted mid-flight, the device's bulk-out
endpoint can be left waiting for data that never arrives.  `fastboot devices`
still works (EP0 is fine) but every command times out after 5 s, and even
`fastboot reboot` cannot be delivered.  WinUSB's reset only aborts pipes, so
the only software fix is to ask the parent hub to electrically cycle the port,
which is what unplugging and replugging the cable does.

Usage:
    python scripts/usb-port-cycle.py                # scan, report, do nothing
    python scripts/usb-port-cycle.py --cycle        # scan and reset the port
    python scripts/usb-port-cycle.py --vid 18d1 --pid d00d

Requires an elevated (administrator) shell: opening a hub with write access is
refused for standard users.  Only the single port whose device descriptor
matches the requested VID/PID is touched.
"""
import ctypes
import sys
from ctypes import wintypes

if sys.platform != "win32":
    sys.exit("hub port cycling is a Windows-only operation")

setupapi = ctypes.WinDLL("setupapi", use_last_error=True)
kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

DIGCF_PRESENT = 0x2
DIGCF_DEVICEINTERFACE = 0x10
HUB_GUID = "{F18A0E88-C30C-11D0-8815-00A0C906BED8}"
IOCTL_GET_CONN_INFO_EX = 0x00220028
IOCTL_CYCLE_PORT = 0x00220078
GENERIC_READ = 0x80000000
GENERIC_WRITE = 0x40000000
OPEN_EXISTING = 3
INVALID = ctypes.c_void_p(-1).value
STATUS = {0: "empty", 1: "connected", 2: "failed-enum", 3: "general-failure",
          4: "overcurrent", 5: "no-power", 6: "no-bandwidth"}


class GUID(ctypes.Structure):
    _fields_ = [("Data1", wintypes.DWORD), ("Data2", wintypes.WORD),
                ("Data3", wintypes.WORD), ("Data4", ctypes.c_ubyte * 8)]


class SP_DEVICE_INTERFACE_DATA(ctypes.Structure):
    _fields_ = [("cbSize", wintypes.DWORD), ("InterfaceClassGuid", GUID),
                ("Flags", wintypes.DWORD), ("Reserved", ctypes.c_void_p)]


setupapi.SetupDiGetClassDevsW.restype = ctypes.c_void_p
setupapi.SetupDiGetClassDevsW.argtypes = [ctypes.POINTER(GUID), wintypes.LPCWSTR,
                                          ctypes.c_void_p, wintypes.DWORD]
setupapi.SetupDiEnumDeviceInterfaces.restype = wintypes.BOOL
setupapi.SetupDiEnumDeviceInterfaces.argtypes = [ctypes.c_void_p, ctypes.c_void_p,
                                                 ctypes.POINTER(GUID), wintypes.DWORD,
                                                 ctypes.POINTER(SP_DEVICE_INTERFACE_DATA)]
setupapi.SetupDiGetDeviceInterfaceDetailW.restype = wintypes.BOOL
setupapi.SetupDiGetDeviceInterfaceDetailW.argtypes = [
    ctypes.c_void_p, ctypes.POINTER(SP_DEVICE_INTERFACE_DATA), ctypes.c_void_p,
    wintypes.DWORD, ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p]
setupapi.SetupDiDestroyDeviceInfoList.argtypes = [ctypes.c_void_p]

kernel32.CreateFileW.restype = ctypes.c_void_p
kernel32.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
                                 ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD,
                                 ctypes.c_void_p]
kernel32.DeviceIoControl.argtypes = [ctypes.c_void_p, wintypes.DWORD, ctypes.c_void_p,
                                     wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD,
                                     ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p]
kernel32.CloseHandle.argtypes = [ctypes.c_void_p]


def hub_paths():
    """Return the registered device interface path of every present USB hub."""
    guid = GUID()
    ctypes.windll.ole32.CLSIDFromString(ctypes.c_wchar_p(HUB_GUID), ctypes.byref(guid))
    hdev = setupapi.SetupDiGetClassDevsW(ctypes.byref(guid), None, None,
                                        DIGCF_PRESENT | DIGCF_DEVICEINTERFACE)
    if not hdev or hdev == INVALID:
        raise OSError(f"SetupDiGetClassDevs failed ({ctypes.get_last_error()})")
    paths, index = [], 0
    try:
        while True:
            did = SP_DEVICE_INTERFACE_DATA()
            did.cbSize = ctypes.sizeof(did)
            if not setupapi.SetupDiEnumDeviceInterfaces(hdev, None, ctypes.byref(guid),
                                                        index, ctypes.byref(did)):
                break
            need = wintypes.DWORD(0)
            setupapi.SetupDiGetDeviceInterfaceDetailW(hdev, ctypes.byref(did), None, 0,
                                                      ctypes.byref(need), None)
            buf = ctypes.create_string_buffer(need.value or 1024)
            # cbSize for SP_DEVICE_INTERFACE_DETAIL_DATA_W is 8 on x64: a DWORD
            # followed by alignment padding before Path[1].
            ctypes.memmove(buf, ctypes.byref(wintypes.DWORD(8)), 4)
            if setupapi.SetupDiGetDeviceInterfaceDetailW(hdev, ctypes.byref(did), buf,
                                                         need.value, ctypes.byref(need), None):
                paths.append(ctypes.wstring_at(ctypes.addressof(buf) + 4))
            index += 1
    finally:
        setupapi.SetupDiDestroyDeviceInfoList(hdev)
    return paths


def conn_info(handle, port):
    """Return (status, vid, pid) for one downstream port, or None on failure."""
    buf = ctypes.create_string_buffer(2048)
    ctypes.memmove(buf, ctypes.byref(wintypes.DWORD(port)), 4)
    got = wintypes.DWORD(0)
    if not kernel32.DeviceIoControl(handle, IOCTL_GET_CONN_INFO_EX, buf, 4,
                                    buf, 2048, ctypes.byref(got), None):
        return None
    return (wintypes.DWORD.from_buffer(buf, 32).value,
            wintypes.USHORT.from_buffer(buf, 12).value,
            wintypes.USHORT.from_buffer(buf, 14).value)


def find_target(vid, pid):
    for path in hub_paths():
        handle = kernel32.CreateFileW(path, GENERIC_READ | GENERIC_WRITE, 0x3,
                                      None, OPEN_EXISTING, 0, None)
        if handle == INVALID:
            print(f"skip {path.split('#')[1] if '#' in path else path}: "
                  f"needs an elevated shell (err={ctypes.get_last_error()})")
            continue
        try:
            for port in range(1, 16):
                info = conn_info(handle, port)
                if info is None:
                    break
                status, pvid, ppid = info
                if status == 0:
                    continue
                print(f"  {path.split('#')[1]} port {port}: "
                      f"{STATUS.get(status, status)} {pvid:04x}:{ppid:04x}"
                      f"{'  <== target' if (pvid, ppid) == (vid, pid) else ''}")
                if (pvid, ppid) == (vid, pid):
                    return handle, port, path
        except Exception:
            pass
        kernel32.CloseHandle(handle)
    return None, None, None


def main():
    args = sys.argv[1:]
    vid, pid = 0x18D1, 0xD00D
    if "--vid" in args:
        vid = int(args[args.index("--vid") + 1], 16)
    if "--pid" in args:
        pid = int(args[args.index("--pid") + 1], 16)

    handle, port, path = find_target(vid, pid)
    if handle is None:
        print(f"device {vid:04x}:{pid:04x} not found on any hub port")
        return 2
    print(f"target {vid:04x}:{pid:04x} on port {port} of {path}")
    if "--cycle" not in args:
        kernel32.CloseHandle(handle)
        print("dry run; pass --cycle to reset that port")
        return 0

    par = ctypes.create_string_buffer(8)
    ctypes.memmove(par, ctypes.byref(wintypes.DWORD(port)), 4)
    got = wintypes.DWORD(0)
    ok = kernel32.DeviceIoControl(handle, IOCTL_CYCLE_PORT, par, 8, par, 8,
                                  ctypes.byref(got), None)
    err = ctypes.get_last_error()
    kernel32.CloseHandle(handle)
    print(f"cycle_port: {'OK' if ok else f'FAILED (err={err})'}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
