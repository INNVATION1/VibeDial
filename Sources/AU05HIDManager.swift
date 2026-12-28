import Foundation
import IOKit
import IOKit.hid

struct AU05DeviceConfig: Codable, Equatable {
    var enabled: Bool
    var keepMicEnabled: Bool

    init(enabled: Bool = true, keepMicEnabled: Bool = true) {
        self.enabled = enabled
        self.keepMicEnabled = keepMicEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        keepMicEnabled = try c.decodeIfPresent(Bool.self, forKey: .keepMicEnabled) ?? true
    }

    static let `default` = AU05DeviceConfig()
}

final class AU05HIDManager: HardwareProvider {
    let id = "au05"
    let displayName = "Ulanzi AU05 Vibe Key"
    let shortName = "AU05"
    let disconnectedHint = "未检测到 AU05 接收器"
    let settingsToggles: [DeviceToggleDescriptor] = [
        DeviceToggleDescriptor(
            key: "keepMicEnabled",
            title: "连接 AU05 时自动保持机身麦克风开启（不改系统默认输入）",
            defaultValue: true
        )
    ]

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var vendorDevice: IOHIDDevice?
    private let inputBufferSize = 64
    private let inputBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    private var decoder = AU05EventDecoder()
    private var started = false
    private(set) var enabled = true

    private var timer: Timer?
    private var lastOnlineQuery = Date.distantPast
    private var lastBatteryQuery = Date.distantPast
    private var lastHeartbeat = Date.distantPast
    private var lastActivity = Date.distantPast

    private(set) var dongleConnected = false
    private(set) var deviceOnline = false
    private(set) var sessionActive = false
    private(set) var paused = false
    private(set) var sleeping = false
    private(set) var battery: BatteryReading?
    private(set) var firmwareVersion: String?
    private(set) var micEnabled: Bool?
    private(set) var lastError: String?

    var wantMicEnabled: Bool = true

    var onEvent: ((HardwareEvent) -> Void)?
    var onStateChange: ((HardwareStatusSnapshot) -> Void)?
    var onLog: ((String) -> Void)?
    var isTargetIDEFrontmost: (() -> Bool)?

    deinit {
        stop()
        inputBuffer.deallocate()
    }

    var statusSnapshot: HardwareStatusSnapshot {
        let state: HardwareState
        if !enabled {
            state = .disabled
        } else if let err = lastError {
            state = .error(err)
        } else if !dongleConnected {
            state = .disconnected
        } else if paused {
            state = .standby(hint: "已暂停")
        } else if !deviceOnline {
            state = .standby(hint: "按任意键或转滚轮即唤醒")
        } else if sessionActive {
            state = .active
        } else {
            state = .connecting
        }
        return HardwareStatusSnapshot(
            id: id,
            displayName: displayName,
            shortName: shortName,
            state: state,
            matchedProductName: "Ulanzi AU05",
            battery: battery,
            firmwareVersion: firmwareVersion,
            lastActivityAt: lastActivity,
            disconnectedHint: disconnectedHint,
            settingsToggles: settingsToggles
        )
    }

    func defaultConfigJSON() -> JSONValue {
        JSONValue.fromEncodable(AU05DeviceConfig.default) ?? .object([
            "enabled": .bool(true),
            "keepMicEnabled": .bool(true),
        ])
    }

    func applyDeviceConfig(_ raw: JSONValue?) throws {
        let cfg: AU05DeviceConfig
        if let raw, raw != .null {
            cfg = try raw.decode(AU05DeviceConfig.self)
        } else {
            cfg = .default
        }

        let wasEnabled = enabled
        enabled = cfg.enabled
        let micChanged = (wantMicEnabled != cfg.keepMicEnabled)
        wantMicEnabled = cfg.keepMicEnabled

        if !cfg.enabled && wasEnabled {
            onLog?("Disabled via config; releasing host control")
            stopPollTimer()
            endSession(sendOffline: true)
            deviceOnline = false
            notifyStateChange()
            return
        }

        if cfg.enabled && !wasEnabled {
            onLog?("Enabled via config; probing AU05")
            lastOnlineQuery = .distantPast
            lastBatteryQuery = .distantPast
            if started {
                startPollTimerIfNeeded()
                tick()
            }
            notifyStateChange()
        }

        if cfg.enabled && micChanged {
            applyMicEnable(cfg.keepMicEnabled)
        }
    }

    func start() {
        guard !started else { return }
        started = true
        let match: [String: Any] = [
            kIOHIDVendorIDKey as String: AU05Protocol.vendorID,
            kIOHIDProductIDKey as String: AU05Protocol.productID,
            kIOHIDPrimaryUsagePageKey as String: AU05Protocol.vendorUsagePage,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()

        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, result, _, device in
            guard result == kIOReturnSuccess, let ctx else { return }
            let me = Unmanaged<AU05HIDManager>.fromOpaque(ctx).takeUnretainedValue()
            me.handleAttach(device)
        }, ctx)

        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            let me = Unmanaged<AU05HIDManager>.fromOpaque(ctx).takeUnretainedValue()
            me.handleRemoval(device)
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let rc = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if rc != kIOReturnSuccess {
            lastError = String(format: "HID 打开失败 (0x%08X)，请检查输入监控权限", UInt32(bitPattern: rc))
            onLog?(lastError!)
        } else {
            onLog?("HID Manager started for AU05 (0xFFF1:0x00DD / 0xFFFC)")
        }

        if enabled {
            startPollTimerIfNeeded()
        }
    }

    func stop() {
        guard started || vendorDevice != nil else { return }
        started = false
        stopPollTimer()
        endSession(sendOffline: true)
        if let dev = vendorDevice {
            IOHIDDeviceRegisterInputReportCallback(dev, inputBuffer, inputBufferSize, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(dev, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
            vendorDevice = nil
        }
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        dongleConnected = false
        deviceOnline = false
        sessionActive = false
        notifyStateChange()
    }

    func setPaused(_ flag: Bool) {
        guard paused != flag else { return }
        paused = flag
        if paused {
            onLog?("Paused by user; releasing host control")
            endSession(sendOffline: true)
        } else {
            onLog?("Resumed by user")
            lastOnlineQuery = .distantPast
            lastActivity = Date()
        }
        notifyStateChange()
    }

    func handleWillSleep() {
        sleeping = true
        onLog?("System sleeping; releasing host control")
        endSession(sendOffline: true)
        notifyStateChange()
    }

    func handleDidWake() {
        sleeping = false
        lastOnlineQuery = .distantPast
        lastActivity = Date()
        onLog?("System woke; probing AU05")
        notifyStateChange()
    }

    func setVoiceRecordingFeedback(_ active: Bool) {
        guard enabled, dongleConnected, deviceOnline else { return }
        if active && wantMicEnabled {
            _ = sendPayload(AU05Protocol.setMicEnable(true))
        }
        setMicFlick(active)
    }

    func setMicFlick(_ on: Bool) {
        guard enabled, dongleConnected, deviceOnline else { return }
        _ = sendPayload(AU05Protocol.setMicUiFlick(on))
    }

    func applyMicEnable(_ on: Bool) {
        wantMicEnabled = on
        guard enabled, dongleConnected, deviceOnline else { return }
        _ = sendPayload(AU05Protocol.setMicEnable(on))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, self.enabled, self.sessionActive else { return }
            _ = self.sendPayload(AU05Protocol.queryMicEnable)
        }
    }

    func forceProbe() {
        guard enabled else { return }
        lastOnlineQuery = .distantPast
        lastBatteryQuery = .distantPast
        lastActivity = Date()
        tick()
    }

    private func startPollTimerIfNeeded() {
        guard timer == nil else { return }
        let t = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopPollTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func notifyStateChange() {
        onStateChange?(statusSnapshot)
    }

    private func emitHardwareEvent(_ ev: AU05KeyEvent) {
        switch ev.slot {
        case 0:
            let key = ScopedButtonKey(providerID: id, channelID: "slot0")
            onEvent?(.profileButton(key: key, slot: .mic, isMenuConfirm: false, down: ev.down))
        case 1:
            let key = ScopedButtonKey(providerID: id, channelID: "slot1")
            onEvent?(.profileButton(key: key, slot: .confirm, isMenuConfirm: false, down: ev.down))
        case 2:
            let key = ScopedButtonKey(providerID: id, channelID: "slot2")
            onEvent?(.profileButton(key: key, slot: .secondary, isMenuConfirm: false, down: ev.down))
        case 3:
            onEvent?(.dialPress(providerID: id, down: ev.down))
        case 4:
            if ev.down { onEvent?(.rotaryStep(+1)) }
        case 5:
            if ev.down { onEvent?(.rotaryStep(-1)) }
        default:
            break
        }
    }

    private func handleAttach(_ device: IOHIDDevice) {
        if vendorDevice != nil { return }
        let rc = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        if rc != kIOReturnSuccess {
            lastError = String(format: "无法打开 AU05 厂商通道 (0x%08X)", UInt32(bitPattern: rc))
            onLog?(lastError!)
            notifyStateChange()
            return
        }
        vendorDevice = device
        dongleConnected = true
        lastError = nil
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(
            device,
            inputBuffer,
            inputBufferSize,
            { ctx, result, _, _, reportID, report, reportLength in
                guard result == kIOReturnSuccess, let ctx else { return }
                let me = Unmanaged<AU05HIDManager>.fromOpaque(ctx).takeUnretainedValue()
                let bytes = Array(UnsafeBufferPointer(start: report, count: reportLength))
                me.handleInputReport(reportID: reportID, bytes: bytes)
            },
            ctx
        )
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        onLog?("AU05 USB dongle attached")
        lastOnlineQuery = .distantPast
        lastBatteryQuery = .distantPast
        lastActivity = Date()
        notifyStateChange()
        if enabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.tick()
            }
        }
    }

    private func handleRemoval(_ device: IOHIDDevice) {
        guard vendorDevice == device else { return }
        endSession(sendOffline: false)
        IOHIDDeviceRegisterInputReportCallback(device, inputBuffer, inputBufferSize, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        vendorDevice = nil
        dongleConnected = false
        deviceOnline = false
        battery = nil
        onLog?("AU05 USB dongle detached")
        notifyStateChange()
    }

    private func handleInputReport(reportID: UInt32, bytes: [UInt8]) {
        guard enabled, !paused, !sleeping else { return }
        guard reportID == UInt32(AU05Protocol.reportID) else { return }
        guard let d = AU05Protocol.decodeReport(bytes) else { return }

        // Dongle online status reply
        if let online = AU05Protocol.parseOnlineReply(d) {
            let changed = (online != deviceOnline)
            deviceOnline = online
            if online {
                if !sessionActive {
                    onLog?("AU05 handheld online -> starting vendor hook session")
                    beginSession()
                }
            } else {
                if sessionActive {
                    onLog?("AU05 handheld went offline/standby")
                    endSession(sendOffline: false)
                }
            }
            if changed { notifyStateChange() }
            return
        }

        // Any reply/notice from device class 0x01 or 0x0B implies handheld is awake
        let cmd = d[0] & 0x1F
        if (cmd == 0x01 || cmd == 0x0B) && !deviceOnline {
            deviceOnline = true
            onLog?("AU05 handheld woke via notice (cmd=0x\(String(format: "%02x", cmd)))")
            if !sessionActive {
                beginSession()
            }
            notifyStateChange()
        }

        if let bat = AU05Protocol.parseBattery(d) {
            battery = bat
            notifyStateChange()
            return
        }

        if let mic = AU05Protocol.parseMicEnable(d) {
            micEnabled = mic
            onLog?("AU05 mic_enable readback: \(mic)")
            notifyStateChange()
            return
        }

        if let ver = AU05Protocol.parseVersion(d) {
            firmwareVersion = ver
            notifyStateChange()
            return
        }

        // Key / Dial events
        let events = decoder.consume(d)
        if !events.isEmpty {
            lastActivity = Date()
            if !sessionActive {
                sessionActive = true
                notifyStateChange()
            }
            for ev in events {
                emitHardwareEvent(ev)
            }
        }
    }

    private func beginSession() {
        guard enabled, dongleConnected, !paused, !sleeping else { return }
        lastActivity = Date()
        sessionActive = true
        lastHeartbeat = Date()
        _ = sendPayload(AU05Protocol.handshake(UInt32.random(in: 0...UInt32.max)))
        _ = sendPayload(AU05Protocol.hostOnline(true))
        _ = sendPayload(AU05Protocol.hooksMode(true))
        _ = sendPayload(AU05Protocol.heartbeat)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, self.sessionActive else { return }
            _ = self.sendPayload(AU05Protocol.queryDeviceVersion)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak self] in
            guard let self, self.sessionActive else { return }
            _ = self.sendPayload(AU05Protocol.queryBattery)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.sessionActive else { return }
            if self.wantMicEnabled {
                _ = self.sendPayload(AU05Protocol.setMicEnable(true))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    guard let self, self.sessionActive else { return }
                    _ = self.sendPayload(AU05Protocol.queryMicEnable)
                }
            } else {
                _ = self.sendPayload(AU05Protocol.queryMicEnable)
            }
        }
        notifyStateChange()
    }

    private func endSession(sendOffline: Bool) {
        // Clear internal button latch set; `HardwareHub` emits an explicit cancellation to `VibeDialController`
        // rather than synthetic `down: false` releases so disconnect/sleep never misfires short actions.
        _ = decoder.reset()
        if sendOffline && dongleConnected {
            _ = sendPayload(AU05Protocol.setMicUiFlick(false))
            _ = sendPayload(AU05Protocol.hooksMode(false))
            _ = sendPayload(AU05Protocol.hostOnline(false))
        }
        sessionActive = false
    }

    private func tick() {
        guard enabled, dongleConnected, !sleeping, !paused else { return }
        let now = Date()

        // Poll dongle online status every 1s when asleep/offline (USB dongle only, zero handheld radio draw), or every 6s while active
        let onlineInterval: TimeInterval = deviceOnline ? 6.0 : 1.0
        if now.timeIntervalSince(lastOnlineQuery) >= onlineInterval {
            lastOnlineQuery = now
            _ = sendPayload(AU05Protocol.queryOnline)
        }

        guard deviceOnline else { return }

        if sessionActive {
            if now.timeIntervalSince(lastHeartbeat) >= 1.0 {
                lastHeartbeat = now
                let rc = sendPayload(AU05Protocol.heartbeat)
                if rc != kIOReturnSuccess {
                    onLog?(String(format: "Heartbeat failed (0x%08X)", UInt32(bitPattern: rc)))
                    endSession(sendOffline: false)
                    notifyStateChange()
                    return
                }
            }

            if now.timeIntervalSince(lastBatteryQuery) >= 45.0 {
                lastBatteryQuery = now
                _ = sendPayload(AU05Protocol.queryBattery)
            }
        }
    }

    @discardableResult
    func sendPayload(_ payload: [UInt8]) -> IOReturn {
        guard let dev = vendorDevice else { return kIOReturnNoDevice }
        let wire = AU05Protocol.encodeReport(payload: payload)
        return wire.withUnsafeBufferPointer { ptr in
            IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(AU05Protocol.reportID), ptr.baseAddress!, wire.count)
        }
    }
}
