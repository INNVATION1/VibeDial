import Foundation
import IOKit
import IOKit.hid

/// Standalone read-only HID sniffer (`--dump-hid` / `VIBEDIAL_HID_DEBUG=1`) for hardware contributors
/// discovering `VID`, `PID`, `Transport`, `UsagePage`, and `Usage` codes on new remotes or controllers.
enum HIDDebugDumper {
    private static func strProp(_ dev: IOHIDDevice, _ key: String) -> String {
        (IOHIDDeviceGetProperty(dev, key as CFString) as? String) ?? ""
    }

    private static func intProp(_ dev: IOHIDDevice, _ key: String) -> Int {
        (IOHIDDeviceGetProperty(dev, key as CFString) as? Int) ?? 0
    }

    private static func registryEntryID(of device: IOHIDDevice) -> UInt64 {
        let svc = IOHIDDeviceGetService(device)
        guard svc != IO_OBJECT_NULL else { return 0 }
        var regID: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(svc, &regID)
        return regID
    }

    static func runNeverReturning() -> Never {
        setbuf(stdout, nil)
        print("======================================================================")
        print(" VibeDial HID Sniffer (--dump-hid)")
        print(" Passive listen-only mode (stdout only, never writes to disk/network)")
        print(" Note: observes all HID devices while open; avoid typing passwords.")
        print(" Press buttons on your Bluetooth remote / controller. Ctrl+C to quit.")
        print("======================================================================")

        let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
        if access != kIOHIDAccessTypeGranted {
            print("⚠️  Input Monitoring permission not yet granted to this binary (status=\(access.rawValue)).")
            print("    Grant Input Monitoring in System Settings -> Privacy & Security if events do not appear.")
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        }

        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(mgr, nil)

        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { _, _, _, device in
            let transport = HIDDebugDumper.strProp(device, kIOHIDTransportKey)
            let vid = HIDDebugDumper.intProp(device, kIOHIDVendorIDKey)
            let pid = HIDDebugDumper.intProp(device, kIOHIDProductIDKey)
            let up = HIDDebugDumper.intProp(device, kIOHIDPrimaryUsagePageKey)
            let u = HIDDebugDumper.intProp(device, kIOHIDPrimaryUsageKey)
            let product = HIDDebugDumper.strProp(device, kIOHIDProductKey)
            let uid = HIDDebugDumper.strProp(device, kIOHIDPhysicalDeviceUniqueIDKey)

            // Skip noisy Apple internal sensor/backlight virtual devices
            if vid == 0 && transport.isEmpty && product.hasPrefix("Apple") { return }

            let regID = HIDDebugDumper.registryEntryID(of: device)
            let tag = transport.lowercased().contains("bluetooth") ? "📡 BLE/BT" : "🔌 \(transport.isEmpty ? "HID" : transport)"
            print(String(
                format: "[ATTACH] %@ reg=0x%llX VID=0x%04lX(%ld) PID=0x%04lX(%ld) Page=0x%04lX Usage=0x%04lX Product=\"%@\" UID=\"%@\"",
                tag, regID, vid, vid, pid, pid, up, u, product, uid
            ))
        }, nil)

        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { _, _, _, device in
            let vid = HIDDebugDumper.intProp(device, kIOHIDVendorIDKey)
            let pid = HIDDebugDumper.intProp(device, kIOHIDProductIDKey)
            let product = HIDDebugDumper.strProp(device, kIOHIDProductKey)
            let regID = HIDDebugDumper.registryEntryID(of: device)
            print(String(format: "[DETACH] reg=0x%llX VID=0x%04lX PID=0x%04lX Product=\"%@\"", regID, vid, pid, product))
        }, nil)

        IOHIDManagerRegisterInputValueCallback(mgr, { _, _, _, value in
            let elem = IOHIDValueGetElement(value)
            let page = Int(IOHIDElementGetUsagePage(elem))
            let usage = Int(IOHIDElementGetUsage(elem))

            // Filter only invalid usages, Keyboard rollover pseudo-elements (0x07:0x00..0x03),
            // and pointer X/Y axis spam (0x01:0x30/0x31), preserving Gamepad buttons (0x09) & rotary wheels (0x01:0x38).
            if usage == 0 || usage == 0xFFFFFFFF || usage >= 0xFFFF { return }
            if page == 0x07 && usage <= 0x03 { return }
            if page == 0x01 && (usage == 0x30 || usage == 0x31) { return }

            let len = IOHIDValueGetLength(value)
            guard len > 0 && len <= 4 else { return }
            let intVal = IOHIDValueGetIntegerValue(value)

            let dev = IOHIDElementGetDevice(elem)
            let prod = HIDDebugDumper.strProp(dev, kIOHIDProductKey)
            let vid = HIDDebugDumper.intProp(dev, kIOHIDVendorIDKey)
            let pid = HIDDebugDumper.intProp(dev, kIOHIDProductIDKey)
            print(String(
                format: "[EVENT]  VID=0x%04lX PID=0x%04lX Product=\"%@\" Page=0x%04lX Usage=0x%04lX Val=%ld",
                vid, pid, prod, page, usage, intVal
            ))
        }, nil)

        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        let rc = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        if rc != kIOReturnSuccess {
            print(String(format: "❌ IOHIDManagerOpen failed: 0x%08X", UInt32(bitPattern: rc)))
        }
        withExtendedLifetime(mgr) {
            CFRunLoopRun()
        }
        exit(0)
    }
}
