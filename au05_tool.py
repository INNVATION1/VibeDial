#!/usr/bin/env python3
"""AU05 Vibe Key backup, restore, mic control, and diagnostic CLI (zero dependencies)."""
from __future__ import annotations

import argparse
import ctypes
import json
import os
import struct
import sys
import time
from datetime import datetime, timezone

VID = 0xFFF1
PID = 0x00DD
VENDOR_USAGE_PAGE = 0xFFFC
KEY = (3399858890, 3156904557, 3394936506, 2612562890)
DELTA = 0x9E3779B9

SLOT_NAMES = [
    "slot0_mic",
    "slot1_confirm",
    "slot2_reject",
    "slot3_dial_press",
    "slot4_dial_cw",
    "slot5_dial_ccw",
]


def tea_enc(data: bytes) -> bytes:
    assert len(data) % 8 == 0
    out = bytearray()
    for i in range(0, len(data), 8):
        v0, v1 = struct.unpack_from("<II", data, i)
        s = 0
        for _ in range(32):
            s = (s + DELTA) & 0xFFFFFFFF
            v0 = (v0 + ((((v1 << 4) + KEY[0]) & 0xFFFFFFFF) ^ ((v1 + s) & 0xFFFFFFFF) ^ ((((v1 >> 5) + KEY[1]) & 0xFFFFFFFF)))) & 0xFFFFFFFF
            v1 = (v1 + ((((v0 << 4) + KEY[2]) & 0xFFFFFFFF) ^ ((v0 + s) & 0xFFFFFFFF) ^ ((((v0 >> 5) + KEY[3]) & 0xFFFFFFFF)))) & 0xFFFFFFFF
        out += struct.pack("<II", v0, v1)
    return bytes(out)


def tea_dec(data: bytes) -> bytes:
    assert len(data) % 8 == 0
    out = bytearray()
    for i in range(0, len(data), 8):
        v0, v1 = struct.unpack_from("<II", data, i)
        s = 0xC6EF3720
        for _ in range(32):
            v1 = (v1 - ((((v0 << 4) + KEY[2]) & 0xFFFFFFFF) ^ ((v0 + s) & 0xFFFFFFFF) ^ ((((v0 >> 5) + KEY[3]) & 0xFFFFFFFF)))) & 0xFFFFFFFF
            v0 = (v0 - ((((v1 << 4) + KEY[0]) & 0xFFFFFFFF) ^ ((v1 + s) & 0xFFFFFFFF) ^ ((((v1 >> 5) + KEY[1]) & 0xFFFFFFFF)))) & 0xFFFFFFFF
            s = (s - DELTA) & 0xFFFFFFFF
        out += struct.pack("<II", v0, v1)
    return bytes(out)


ReportCB = ctypes.CFUNCTYPE(
    None,
    ctypes.c_void_p,
    ctypes.c_int32,
    ctypes.c_void_p,
    ctypes.c_int32,
    ctypes.c_uint32,
    ctypes.POINTER(ctypes.c_uint8),
    ctypes.c_long,
)


class AU05HID:
    def __init__(self) -> None:
        self.cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
        self.iok = ctypes.CDLL("/System/Library/Frameworks/IOKit.framework/IOKit")
        cf, iok = self.cf, self.iok

        cf.CFStringCreateWithCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]
        cf.CFStringCreateWithCString.restype = ctypes.c_void_p
        cf.CFNumberCreate.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
        cf.CFNumberCreate.restype = ctypes.c_void_p
        cf.CFNumberGetValue.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
        cf.CFNumberGetValue.restype = ctypes.c_bool
        cf.CFDictionarySetValue.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
        cf.CFRelease.argtypes = [ctypes.c_void_p]
        cf.CFRunLoopGetCurrent.restype = ctypes.c_void_p
        cf.CFRunLoopRunInMode.argtypes = [ctypes.c_void_p, ctypes.c_double, ctypes.c_bool]
        cf.CFRunLoopRunInMode.restype = ctypes.c_int32
        self.kCFRunLoopDefaultMode = ctypes.c_void_p.in_dll(cf, "kCFRunLoopDefaultMode")

        iok.IOServiceMatching.argtypes = [ctypes.c_char_p]
        iok.IOServiceMatching.restype = ctypes.c_void_p
        iok.IOServiceGetMatchingServices.argtypes = [ctypes.c_uint32, ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint32)]
        iok.IOServiceGetMatchingServices.restype = ctypes.c_int32
        iok.IOIteratorNext.argtypes = [ctypes.c_uint32]
        iok.IOIteratorNext.restype = ctypes.c_uint32
        iok.IOObjectRelease.argtypes = [ctypes.c_uint32]
        iok.IOHIDDeviceCreate.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
        iok.IOHIDDeviceCreate.restype = ctypes.c_void_p
        iok.IOHIDDeviceGetProperty.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
        iok.IOHIDDeviceGetProperty.restype = ctypes.c_void_p
        iok.IOHIDDeviceOpen.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
        iok.IOHIDDeviceOpen.restype = ctypes.c_int32
        iok.IOHIDDeviceClose.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
        iok.IOHIDDeviceClose.restype = ctypes.c_int32
        iok.IOHIDDeviceScheduleWithRunLoop.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
        iok.IOHIDDeviceUnscheduleFromRunLoop.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
        iok.IOHIDDeviceRegisterInputReportCallback.argtypes = [
            ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint8), ctypes.c_long, ReportCB, ctypes.c_void_p
        ]
        iok.IOHIDDeviceSetReport.argtypes = [
            ctypes.c_void_p, ctypes.c_int32, ctypes.c_long, ctypes.POINTER(ctypes.c_uint8), ctypes.c_long
        ]
        iok.IOHIDDeviceSetReport.restype = ctypes.c_int32

        self.dev = None
        self.rl = None
        self.frames: list[bytes] = []
        self._buf = (ctypes.c_uint8 * 64)()
        self._cb = ReportCB(self._on_report)

    def _cfstr(self, s: str):
        return self.cf.CFStringCreateWithCString(None, s.encode(), 0x08000100)

    def _cfnum(self, n: int):
        v = ctypes.c_int32(n)
        return self.cf.CFNumberCreate(None, 3, ctypes.byref(v))

    def _prop_int(self, dev, name: str):
        k = self._cfstr(name)
        p = self.iok.IOHIDDeviceGetProperty(dev, k)
        self.cf.CFRelease(k)
        if not p:
            return None
        v = ctypes.c_int32(0)
        return v.value if self.cf.CFNumberGetValue(p, 3, ctypes.byref(v)) else None

    def _on_report(self, _ctx, result, _sender, _rtype, rid, report, length):
        if result == 0 and rid == 0x55 and length in (63, 64):
            raw = bytes(report[:length])
            if length == 64 and raw[0] == 0x55:
                raw = raw[1:]
            self.frames.append(tea_dec(raw[:56]))

    def __enter__(self) -> "AU05HID":
        matching = self.iok.IOServiceMatching(b"IOHIDDevice")
        for name, val in [("VendorID", VID), ("ProductID", PID)]:
            k, n = self._cfstr(name), self._cfnum(val)
            self.cf.CFDictionarySetValue(matching, k, n)
            self.cf.CFRelease(k)
            self.cf.CFRelease(n)
        it = ctypes.c_uint32()
        rc = self.iok.IOServiceGetMatchingServices(0, matching, ctypes.byref(it))
        if rc != 0:
            raise RuntimeError(f"IOServiceGetMatchingServices failed: 0x{rc & 0xFFFFFFFF:08X}")
        vendor_dev = None
        while True:
            svc = self.iok.IOIteratorNext(it)
            if not svc:
                break
            dev = self.iok.IOHIDDeviceCreate(None, svc)
            self.iok.IOObjectRelease(svc)
            if dev and self._prop_int(dev, "PrimaryUsagePage") == VENDOR_USAGE_PAGE:
                vendor_dev = dev
            elif dev:
                self.cf.CFRelease(dev)
        self.iok.IOObjectRelease(it)
        if not vendor_dev:
            raise RuntimeError("AU05 vendor HID interface (0xFFFC) not found")
        rc = self.iok.IOHIDDeviceOpen(vendor_dev, 0)
        if rc != 0:
            self.cf.CFRelease(vendor_dev)
            raise RuntimeError(f"IOHIDDeviceOpen failed: 0x{rc & 0xFFFFFFFF:08X}")
        self.dev = vendor_dev
        self.rl = self.cf.CFRunLoopGetCurrent()
        self.iok.IOHIDDeviceRegisterInputReportCallback(self.dev, self._buf, 64, self._cb, None)
        self.iok.IOHIDDeviceScheduleWithRunLoop(self.dev, self.rl, self.kCFRunLoopDefaultMode)
        return self

    def __exit__(self, *_exc) -> None:
        if self.dev:
            self.iok.IOHIDDeviceUnscheduleFromRunLoop(self.dev, self.rl, self.kCFRunLoopDefaultMode)
            self.iok.IOHIDDeviceClose(self.dev, 0)
            self.cf.CFRelease(self.dev)
            self.dev = None

    def send(self, payload: list[int] | bytes) -> None:
        wire = b"\x55" + tea_enc(bytes(payload).ljust(64, b"\x00"))[:63]
        arr = (ctypes.c_uint8 * 64).from_buffer_copy(wire)
        rc = self.iok.IOHIDDeviceSetReport(self.dev, 1, 0x55, arr, 64)
        if rc != 0:
            raise RuntimeError(f"IOHIDDeviceSetReport failed: 0x{rc & 0xFFFFFFFF:08X}")

    def query(self, req: list[int], pred, timeout: float = 1.0) -> bytes | None:
        self.frames.clear()
        self.send(req)
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            self.cf.CFRunLoopRunInMode(self.kCFRunLoopDefaultMode, 0.02, False)
            while self.frames:
                f = self.frames.pop(0)
                if pred(f):
                    return f
        return None


def read_snapshot(hid: AU05HID) -> dict:
    online = hid.query([6, 3, 0x0A, 1], lambda f: (f[0] & 0x1F) == 6 and f[1:4] == b"\x03\x0a\x11")
    is_online = bool(online and online[4] == 1)
    snap: dict = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "online": is_online,
    }
    dv = hid.query([6, 2, 3, 1], lambda f: (f[0] & 0x1F) == 6 and f[1:3] == b"\x02\x03")
    if dv:
        snap["dongle_version"] = f"{dv[10]}.{dv[11]}.{dv[12]}"
    if not is_online:
        return snap

    fv = hid.query([1, 4, 4, 1], lambda f: (f[0] & 0x1F) == 1 and f[1:3] == b"\x04\x04")
    if fv:
        snap["device_version"] = f"{fv[10]}.{fv[11]}.{fv[12]}"
    bat = hid.query([1, 1, 2, 1], lambda f: (f[0] & 0x1F) == 1 and f[1:3] == b"\x01\x02")
    if bat:
        snap["battery"] = {
            "voltage_mv": bat[4] | (bat[5] << 8),
            "percent": bat[6] | (bat[7] << 8),
            "charging": bool(bat[10]),
        }

    mic = hid.query([1, 1, 0x2A, 1], lambda f: (f[0] & 0x1F) == 1 and f[1:3] == b"\x01\x2a")
    snap["mic_enable"] = bool(mic[4]) if mic else None

    nr = hid.query([1, 1, 0x90, 1], lambda f: (f[0] & 0x1F) == 1 and f[1:3] == b"\x01\x90")
    if nr:
        snap["mic_nr"] = {
            "level": nr[4],
            "low": nr[5] | (nr[6] << 8),
            "high": nr[7] | (nr[8] << 8),
        }

    flick = hid.query([1, 6, 0x24, 1], lambda f: (f[0] & 0x1F) == 1 and f[1:3] == b"\x06\x24")
    snap["mic_ui_flick"] = bool(flick[4]) if flick else None

    standby = hid.query([1, 1, 0x2C, 1], lambda f: (f[0] & 0x1F) == 1 and f[1:3] == b"\x01\x2c")
    if standby:
        snap["standby_seconds"] = struct.unpack_from("<I", standby, 4)[0]
    sleep = hid.query([1, 1, 0x42, 1], lambda f: (f[0] & 0x1F) == 1 and f[1:3] == b"\x01\x42")
    if sleep:
        snap["sleep_seconds"] = struct.unpack_from("<I", sleep, 4)[0]

    ind = hid.query([1, 0x0B, 0x88, 1], lambda f: (f[0] & 0x1F) == 1 and f[1:3] == b"\x0b\x88")
    if ind:
        snap["indicator_raw_hex"] = ind[4:28].hex()

    slots = []
    for idx in range(6):
        sc = hid.query(
            [1, 6, 0x50, 1, idx],
            lambda f, i=idx: (f[0] & 0x1F) == 1 and f[1:4] == b"\x06\x50\x11" and f[4] == i,
        )
        ff = hid.query(
            [1, 6, 0x10, 1, 0, idx],
            lambda f, i=idx: (f[0] & 0x1F) == 1 and f[1:3] == b"\x06\x10" and f[5] == i,
        )
        entries = []
        sc_flag = 0
        if sc:
            sc_flag = sc[5]
            cnt = sc[6]
            for j in range(min(cnt, 8)):
                entries.append([sc[7 + 2 * j], sc[8 + 2 * j]])
        slots.append(
            {
                "index": idx,
                "name": SLOT_NAMES[idx],
                "shortcut_flag": sc_flag,
                "shortcut_entries": entries,
                "fixed_func": ff[6] if ff else None,
            }
        )
    snap["slots"] = slots
    return snap


def restore_snapshot(hid: AU05HID, snap: dict) -> None:
    if snap.get("mic_enable") is not None:
        hid.send([1, 1, 0x2A, 0, 1 if snap["mic_enable"] else 0])
        time.sleep(0.08)
    for slot in snap.get("slots", []):
        idx = int(slot["index"])
        ff = slot.get("fixed_func")
        entries = slot.get("shortcut_entries", [])
        if ff is not None:
            hid.send([1, 6, 0x10, 4, 0, idx, int(ff)])
            time.sleep(0.10)
        if entries:
            payload = [1, 6, 0x50, 4, idx, 1, len(entries)]
            for page_sign, val in entries:
                payload += [int(page_sign), int(val)]
            hid.send(payload)
            time.sleep(0.10)
        else:
            hid.send([1, 6, 0x50, 4, idx, 1, 0])
            time.sleep(0.10)


def main() -> None:
    ap = argparse.ArgumentParser(description="AU05 Vibe Key backup/restore & mic utility")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("status", help="Read current AU05 status and config")
    p_bak = sub.add_parser("backup", help="Backup current AU05 config to JSON")
    p_bak.add_argument("path", help="Output JSON path")
    p_res = sub.add_parser("restore", help="Restore AU05 config from JSON backup")
    p_res.add_argument("path", help="Input JSON path")
    p_mic = sub.add_parser("mic", help="Enable or disable AU05 onboard microphone")
    p_mic.add_argument("state", choices=["on", "off"])
    p_off = sub.add_parser("host-offline", help="Return AU05 to native offline mode")
    args = ap.parse_args()

    with AU05HID() as hid:
        if args.cmd == "status":
            print(json.dumps(read_snapshot(hid), indent=2, ensure_ascii=False))
        elif args.cmd == "backup":
            snap = read_snapshot(hid)
            os.makedirs(os.path.dirname(os.path.abspath(args.path)), exist_ok=True)
            with open(args.path, "w", encoding="utf-8") as f:
                json.dump(snap, f, indent=2, ensure_ascii=False)
            print(f"Backup saved to {args.path}")
            print(json.dumps(snap, indent=2, ensure_ascii=False))
        elif args.cmd == "restore":
            with open(args.path, encoding="utf-8") as f:
                snap = json.load(f)
            restore_snapshot(hid, snap)
            print("Restore completed. Verified state:")
            print(json.dumps(read_snapshot(hid), indent=2, ensure_ascii=False))
        elif args.cmd == "mic":
            want = 1 if args.state == "on" else 0
            hid.send([1, 1, 0x2A, 0, want])
            time.sleep(0.15)
            check = hid.query([1, 1, 0x2A, 1], lambda f: (f[0] & 0x1F) == 1 and f[1:3] == b"\x01\x2a")
            got = bool(check[4]) if check else None
            print(f"mic_enable set to {args.state} -> readback: {got}")
        elif args.cmd == "host-offline":
            hid.send([1, 1, 0x10, 0, 0])
            print("Sent host-offline (01 01 10 00 00)")


if __name__ == "__main__":
    main()
