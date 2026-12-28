import Foundation

/// Cross-device battery telemetry. `millivolts` is optional because BLE GATT Battery Service (`0x180F`)
/// only exposes percentage (0–100%) without voltage readings.
struct BatteryReading: Equatable {
    let percent: Int
    let millivolts: Int?
    let charging: Bool
    let full: Bool

    init(percent: Int, millivolts: Int? = nil, charging: Bool = false, full: Bool = false) {
        self.percent = percent
        self.millivolts = millivolts
        self.charging = charging
        self.full = full
    }
}

enum DPadDirection: String, Codable, Equatable, Hashable {
    case up, down, left, right
}

/// Stable identifier scoping a physical button channel to its originating hardware provider.
/// Providers MUST emit the exact same `(providerID, channelID)` on both `down: true` and `down: false`.
struct ScopedButtonKey: Hashable, Equatable {
    let providerID: String
    let channelID: String
}

/// Shared semantic slots resolved against the active `ProfileConfig` inside `VibeDialController`.
enum ProfileButtonSlot: String, Codable, Equatable, Hashable {
    case mic
    case confirm
    case secondary
}

/// Declarative per-device boolean toggle rendered automatically in the Settings window's Devices tab.
struct DeviceToggleDescriptor: Identifiable, Equatable {
    var id: String { key }
    let key: String
    let title: String
    let defaultValue: Bool
}

/// Hardware-agnostic input primitives consumed by `VibeDialController`.
/// `VibeDialController` remains the sole owner of `ProfileConfig` resolution so hardware drivers never
/// need to cache or synchronize workflow profiles across threads.
enum HardwareEvent: Equatable {
    /// 1D rotary encoder detent pulse (`+1` = physical CW, `-1` = physical CCW).
    /// `ProfileConfig.dial.invertDirection` applies exclusively to `rotaryStep`, never to `dpad`.
    case rotaryStep(Int)

    /// Rotary dial center press, scoped by `providerID` for multi-device isolation.
    case dialPress(providerID: String, down: Bool)

    /// 2D directional pad physical edge event (`down: true` on press, `down: false` on release).
    case dpad(DPadDirection, down: Bool)

    /// Button bound to one of the active profile's shared semantic slots (`mic`, `confirm`, `secondary`).
    /// When `isMenuConfirm` is `true` (e.g. a D-Pad center `OK` key), pressing in any non-chat navigation
    /// mode confirms immediately at 0ms latency instead of running chat-mode actions such as `acceptStep`.
    case profileButton(key: ScopedButtonKey, slot: ProfileButtonSlot, isMenuConfirm: Bool, down: Bool)

    /// Button bound to a device-specific `ButtonConfig` (e.g. a remote's dedicated `Back` or `Menu` key).
    case customButton(key: ScopedButtonKey, config: ButtonConfig, isMenuConfirm: Bool, down: Bool)
}

enum HardwareState: Equatable {
    case disabled
    case disconnected
    case connecting
    case standby(hint: String)
    case error(String)
    case active

    var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}

struct HardwareStatusSnapshot: Identifiable, Equatable {
    let id: String
    let displayName: String
    let shortName: String
    var state: HardwareState
    var matchedProductName: String?
    var battery: BatteryReading?
    var firmwareVersion: String?
    var lastActivityAt: Date = .distantPast
    var disconnectedHint: String = "未检测到已连接的控制器"
    var settingsToggles: [DeviceToggleDescriptor] = []
    var configError: String?

    var detailLine: String {
        let name = matchedProductName ?? displayName
        if let cfgErr = configError {
            return "⚠️ \(name)：配置错误（\(cfgErr)）"
        }
        switch state {
        case .disabled:
            return "\(name)：已禁用"
        case .disconnected:
            return "\(name)：未连接"
        case .connecting:
            return "\(name)：正在连接…"
        case .standby(let hint):
            return "\(name)：待机中（\(hint)）"
        case .error(let msg):
            return "⚠️ \(name)：\(msg)"
        case .active:
            var parts: [String] = ["\(name)：在线"]
            if let bat = battery {
                var bStr = "\(bat.percent)%"
                if let mv = bat.millivolts {
                    bStr += " (\(mv) mV)"
                }
                if bat.charging {
                    bStr += " ⚡"
                }
                parts.append(bStr)
            }
            if let fw = firmwareVersion {
                parts.append("v\(fw)")
            }
            return parts.joined(separator: " · ")
        }
    }
}

/// Extensible hardware input provider protocol (symmetric to `IDEAdapter`).
///
/// Threading contract:
/// - `start()`, `stop()`, `setPaused(_:)`, `handleWillSleep()`, `handleDidWake()`, `forceProbe()`,
///   `applyDeviceConfig(_:)`, `setVoiceRecordingFeedback(_:)`, and `statusSnapshot` are called on the main thread.
/// - Providers running background HID/EventTap queues MAY invoke `onEvent`, `onStateChange`, `onLog`,
///   and `isTargetIDEFrontmost?()` from any thread (`HardwareHub` marshals `onEvent`/`onStateChange` to main,
///   `onLog` is thread-safe, and `isTargetIDEFrontmost` reads a lock-protected cache in O(1)).
/// - If a provider updates internal state on a background queue, it must protect `statusSnapshot` with a lock.
protocol HardwareProvider: AnyObject {
    var id: String { get }
    var displayName: String { get }
    var shortName: String { get }
    var disconnectedHint: String { get }
    var settingsToggles: [DeviceToggleDescriptor] { get }

    /// Set `true` for hardware whose voice button emits a short firmware pulse (e.g. 30–80ms BLE remotes)
    /// so `< 250ms` taps automatically latch dictation ON; default `false` preserves strict hold-to-talk.
    var prefersHybridTapLatchPTT: Bool { get }

    var statusSnapshot: HardwareStatusSnapshot { get }

    var onEvent: ((HardwareEvent) -> Void)? { get set }
    var onStateChange: ((HardwareStatusSnapshot) -> Void)? { get set }
    var onLog: ((String) -> Void)? { get set }
    var isTargetIDEFrontmost: (() -> Bool)? { get set }

    /// Default JSON block seeded under `devices.<id>` in `config.json`. Must include `"enabled": Bool`.
    func defaultConfigJSON() -> JSONValue

    /// Called on startup and whenever `config.devices[id]` changes.
    /// Throw a `DecodingError` or descriptive error if the user entered an invalid field type.
    func applyDeviceConfig(_ raw: JSONValue?) throws

    func start()
    func stop()
    func setPaused(_ paused: Bool)
    func handleWillSleep()
    func handleDidWake()
    func forceProbe()

    /// Optional host-to-hardware recording indicator (default no-op).
    func setVoiceRecordingFeedback(_ active: Bool)
}

extension HardwareProvider {
    var disconnectedHint: String { "未检测到已连接的控制器" }
    var settingsToggles: [DeviceToggleDescriptor] { [] }
    var prefersHybridTapLatchPTT: Bool { false }
    func setVoiceRecordingFeedback(_ active: Bool) {}
}

/// Central factory of compiled hardware providers.
/// Contributors adding a new hardware controller append their provider here and in `build.sh`.
enum HardwareRegistry {
    static func makeDefaultProviders() -> [HardwareProvider] {
        [
            AU05HIDManager(),
        ]
    }
}

/// Multiplexes multiple `HardwareProvider` instances into a single main-thread event & status stream,
/// isolating per-device config errors and emitting explicit cancellation signals whenever a device
/// disconnects, disables, pauses, or enters sleep.
final class HardwareHub {
    let providers: [HardwareProvider]
    private(set) var paused = false
    private(set) var sleeping = false

    private var lastDeviceJSONByProvider: [String: JSONValue] = [:]
    private var hasAppliedInitialConfig = false
    private var latestSnapshots: [String: HardwareStatusSnapshot] = [:]
    private(set) var configErrorsByProvider: [String: String] = [:]

    var onEvent: ((String, HardwareEvent) -> Void)?
    var onCancelProviderInputs: ((String) -> Void)?
    var onStateChange: (() -> Void)?
    var onLog: ((String) -> Void)?
    var onConfigWarningChange: ((String?) -> Void)?

    var isTargetIDEFrontmost: (() -> Bool)? {
        didSet {
            for p in providers {
                p.isTargetIDEFrontmost = isTargetIDEFrontmost
            }
        }
    }

    init(providers: [HardwareProvider] = HardwareRegistry.makeDefaultProviders()) {
        self.providers = providers
        for p in providers {
            let pid = p.id
            latestSnapshots[pid] = p.statusSnapshot
            p.onLog = { [weak self] msg in
                self?.onLog?("[HW:\(pid)] \(msg)")
            }
            p.onEvent = { [weak self] ev in
                if Thread.isMainThread {
                    self?.handleProviderEvent(providerID: pid, event: ev)
                } else {
                    DispatchQueue.main.async {
                        self?.handleProviderEvent(providerID: pid, event: ev)
                    }
                }
            }
            p.onStateChange = { [weak self] snap in
                if Thread.isMainThread {
                    self?.handleProviderStateChange(providerID: pid, snapshot: snap)
                } else {
                    DispatchQueue.main.async {
                        self?.handleProviderStateChange(providerID: pid, snapshot: snap)
                    }
                }
            }
        }
    }

    func provider(forID id: String) -> HardwareProvider? {
        providers.first(where: { $0.id == id })
    }

    func prefersHybridPTT(for providerID: String) -> Bool {
        provider(forID: providerID)?.prefersHybridTapLatchPTT ?? false
    }

    func defaultDeviceConfigs() -> [String: JSONValue] {
        var map: [String: JSONValue] = [:]
        for p in providers {
            map[p.id] = p.defaultConfigJSON()
        }
        return map
    }

    /// Diffs `appConfig.devices[id]` per provider so appearance/profile edits never needlessly reload hardware.
    func applyConfig(_ appConfig: AppConfig, forceAll: Bool = false) {
        var warnings: [String] = []
        var anyChanged = false

        for p in providers {
            let raw = appConfig.devices[p.id] ?? .null
            let changed = forceAll || !hasAppliedInitialConfig || (lastDeviceJSONByProvider[p.id] != raw)
            if changed {
                anyChanged = true
                lastDeviceJSONByProvider[p.id] = raw
                do {
                    try p.applyDeviceConfig(appConfig.devices[p.id])
                    configErrorsByProvider.removeValue(forKey: p.id)
                } catch {
                    let readable = ConfigErrorFormatter.describe(error)
                    configErrorsByProvider[p.id] = readable
                    onLog?("[HW:\(p.id)] Config error: \(readable)")
                }
                let snap = p.statusSnapshot
                latestSnapshots[p.id] = snap
                if !snap.state.isActive {
                    onCancelProviderInputs?(p.id)
                }
            }
            if let existingErr = configErrorsByProvider[p.id] {
                warnings.append("devices.\(p.id): \(existingErr)")
            }
        }

        hasAppliedInitialConfig = true
        let combined = warnings.isEmpty ? nil : warnings.joined(separator: "；")
        onConfigWarningChange?(combined)
        if anyChanged {
            onStateChange?()
        }
    }

    func start() {
        for p in providers {
            p.start()
            latestSnapshots[p.id] = p.statusSnapshot
        }
        onStateChange?()
    }

    func stop() {
        for p in providers {
            onCancelProviderInputs?(p.id)
            p.stop()
            latestSnapshots[p.id] = p.statusSnapshot
        }
        onStateChange?()
    }

    func setPaused(_ flag: Bool) {
        guard paused != flag else { return }
        paused = flag
        if flag {
            for p in providers {
                onCancelProviderInputs?(p.id)
            }
        }
        for p in providers {
            p.setPaused(flag)
            latestSnapshots[p.id] = p.statusSnapshot
        }
        onStateChange?()
    }

    func handleWillSleep() {
        sleeping = true
        for p in providers {
            onCancelProviderInputs?(p.id)
            p.handleWillSleep()
            latestSnapshots[p.id] = p.statusSnapshot
        }
        onStateChange?()
    }

    func handleDidWake() {
        sleeping = false
        for p in providers {
            p.handleDidWake()
            latestSnapshots[p.id] = p.statusSnapshot
        }
        onStateChange?()
    }

    func forceProbe() {
        for p in providers {
            p.forceProbe()
            latestSnapshots[p.id] = p.statusSnapshot
        }
        onStateChange?()
    }

    func setVoiceRecordingFeedback(_ active: Bool) {
        for p in providers {
            p.setVoiceRecordingFeedback(active)
        }
    }

    // MARK: - Aggregated Telemetry

    var snapshots: [HardwareStatusSnapshot] {
        providers.map { p in
            var snap = latestSnapshots[p.id] ?? p.statusSnapshot
            snap.settingsToggles = p.settingsToggles
            snap.disconnectedHint = p.disconnectedHint
            if let cfgErr = configErrorsByProvider[p.id] {
                snap.configError = cfgErr
            }
            return snap
        }
    }

    /// Prioritizes low-battery (<20%) active device, otherwise most recently active device with battery info.
    func primaryBatteryForMenuBar() -> BatteryReading? {
        guard !paused else { return nil }
        let candidates = snapshots.filter { $0.state.isActive && $0.battery != nil }
        guard !candidates.isEmpty else { return nil }
        if let low = candidates.first(where: { ($0.battery?.percent ?? 100) < 20 }) {
            return low.battery
        }
        return candidates.max(by: { $0.lastActivityAt < $1.lastActivityAt })?.battery
    }

    func primaryFirmwareVersion() -> String? {
        let activeWithFW = snapshots.filter { $0.state.isActive && $0.firmwareVersion != nil }
        if let best = activeWithFW.max(by: { $0.lastActivityAt < $1.lastActivityAt }) {
            return best.firmwareVersion
        }
        return snapshots.first(where: { $0.firmwareVersion != nil })?.firmwareVersion
    }

    func statusSummary(targetAppName: String) -> String {
        if paused {
            return "已暂停（已交还硬件原生按键）"
        }
        let snaps = snapshots
        let actives = snaps.filter { $0.state.isActive }
        if actives.count == 1, let dev = actives.first {
            if snaps.count == 1 {
                return "已连接 · \(targetAppName) 映射激活"
            }
            let name = dev.matchedProductName ?? dev.shortName
            return "已连接（\(name)）· \(targetAppName) 映射激活"
        }
        if actives.count > 1 {
            let names = actives.map { $0.matchedProductName ?? $0.shortName }.joined(separator: "、")
            return "已连接 \(actives.count) 台设备（\(names)）· \(targetAppName) 映射激活"
        }
        for s in snaps {
            if let cfgErr = s.configError {
                return snaps.count == 1 ? "⚠️ 配置错误：\(cfgErr)" : "⚠️ \(s.shortName) 配置错误：\(cfgErr)"
            }
            if case .error(let msg) = s.state {
                return snaps.count == 1 ? "⚠️ \(msg)" : "⚠️ \(s.shortName)：\(msg)"
            }
        }
        for s in snaps {
            if case .standby(let hint) = s.state {
                return "\(s.shortName) 待机中（\(hint)）"
            }
        }
        for s in snaps {
            if case .connecting = s.state {
                return "正在连接 \(s.shortName)…"
            }
        }
        if !snaps.isEmpty && snaps.allSatisfy({ $0.state == .disabled }) {
            return "所有硬件驱动已禁用"
        }
        if snaps.count == 1, let only = snaps.first {
            return only.disconnectedHint
        }
        return "未检测到已连接的控制器"
    }

    // MARK: - Event & State Dispatch

    private func handleProviderEvent(providerID: String, event: HardwareEvent) {
        guard !paused, !sleeping else { return }
        onEvent?(providerID, event)
    }

    private func handleProviderStateChange(providerID: String, snapshot: HardwareStatusSnapshot) {
        latestSnapshots[providerID] = snapshot
        if !snapshot.state.isActive {
            onCancelProviderInputs?(providerID)
        }
        onStateChange?()
    }
}
