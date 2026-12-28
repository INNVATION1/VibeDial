# 接入新硬件控制器指南 (`HardwareProvider`)

VibeDial 将物理外设输入（`HardwareProvider` → `HardwareHub`）、核心交互状态机（`VibeDialController` / `VoiceDictationCoordinator` / `HistoryScrollEngine` / `SpatialMenuNavigator`）、屏幕弹簧光环（`HUDOverlay`）以及目标客户端无障碍自动化（`IDEAdapter`）完全解耦。

接入一款新的物理控制器（例如 **蓝牙语音遥控器**、**迷你蓝牙手柄**、**QMK 旋钮键盘** 或 **Surface Dial**），只需新建一个遵循 [`HardwareProvider`](../Sources/HardwareProvider.swift) 的 Swift 文件，并在 `HardwareRegistry.makeDefaultProviders()` 与 `build.sh` 中各加一行，**无需修改 `Controller.swift` 或 `Config.swift` 主干逻辑**。

---

## 1. 第一步：用内置嗅探器 30 秒抓出硬件键值

仓库内置了独立的只读 HID 嗅探模式 [`HIDDebugDumper`](../Sources/HIDDebugDumper.swift)（无需暂停菜单栏实例，也不会独占抢走设备）：

```bash
./build.sh
./VibeDial.app/Contents/MacOS/VibeDial --dump-hid
```

将蓝牙遥控器或外设连接 Mac 后依次按下各个按键，终端会实时打印其子接口与原始 `(UsagePage, Usage, Val)`：

```text
[ATTACH] 📡 BLE/BT reg=0x1000009A2 VID=0x2717(10007) PID=0x32B8(12984) Page=0x0001 Usage=0x0006 Product="Xiaomi RC" UID="AA-BB-CC-DD-EE-FF"
[ATTACH] 📡 BLE/BT reg=0x1000009A8 VID=0x2717(10007) PID=0x32B8(12984) Page=0x000C Usage=0x0001 Product="Xiaomi RC" UID="AA-BB-CC-DD-EE-FF"
[EVENT]  VID=0x2717 PID=0x32B8 Product="Xiaomi RC" Page=0x000C Usage=0x0221 Val=1
```

---

## 2. 第二步：理解 `HardwareEvent` 输入原语与推荐键位分工

`VibeDialController` 独揽当前 `ProfileConfig` 的解析，驱动层**不需要缓存 `ProfileConfig`**，只需发出以下语义事件：

| 事件原语 | 适用控件 | `VibeDialController` 现成能力（驱动层无需重复造轮子） |
| --- | --- | --- |
| `.rotaryStep(Int)` | 1D 机械编码器旋钮（顺时针 `+1`，逆时针 `-1`） | 自动应用 `dial.invertDirection` 及 120Hz 旋钮爆发加速曲线 |
| `.dialPress(providerID:down:)` | 旋钮中心按压键 | 按 `providerID` 隔离的单/双击与长按计时器 |
| `.dpad(DPadDirection, down:)` | 2D 五维十字方向键（仅报按下/松开边沿！） | **不受旋钮反转污染**；自动完成横条左右选、列表上下选、子菜单右进左退、按住 `300ms/70ms` 连发与跨模式自动熔断 |
| `.profileButton(key:slot:isMenuConfirm:down:)` | 复用当前方案核心槽位（`.mic` / `.confirm` / `.secondary`） | 切换 `日常协作` / `深度规划` / `步骤审批` 时自动联动；`isMenuConfirm: true` 让遥控器中心 `OK` 键在菜单态 `0ms` 直通确认 |
| `.customButton(key:config:isMenuConfirm:down:)` | 外设专属键（如 `Back`、`Menu`、`Vol+`/`Vol-`） | 完整复用短/长按引擎与按住持续滚历史（`.scrollHistoryUp` / `.scrollHistoryDown`） |

### 推荐的蓝牙语音遥控器零地雷键位分工

- **语音键 (`Voice`)** → `.profileButton(key: ..., slot: .mic, isMenuConfirm: false, down:)`，且在驱动类中覆写 **`let prefersHybridTapLatchPTT = true`**：即使遥控器固件在未握手 ATV 语音流时只发 `30~80ms` 短脉冲，`VoiceDictationCoordinator` 也会自动转为锁定录音态（再按停止 / 按 `OK` 先停麦再发送）。
- **五维方向环 (`Up/Down/Left/Right`)** → `.dpad(dir, down:)`（只报物理 `down/up` 边沿，不要自己写连发定时器）。
- **中心确定键 (`OK`)** → `.profileButton(key: ..., slot: .confirm, isMenuConfirm: true, down:)`：导航态 `0ms` 直通菜单确认，不被「步骤审批」的 `⌥↩` 劫持。
- **返回键 (`Back`)** → `.customButton` 绑定 `ButtonConfig(shortAction: .navigateBack, longAction: .none)`（按下 `0ms` 瞬发且 100% 幂等安全，切勿给返回键绑长按清空输入框）。
- **菜单键 (`Menu`)** → `.customButton` 绑定 `shortAction: .toggleComposerBar, longAction: .toggleSidebar, longPressMs: 450`。
- **主页键 (`Home`)** → `.profileButton(key: ..., slot: .secondary, isMenuConfirm: false, down:)`（自动同步当前方案第 3 槽位）。
- **音量加/减 (`Vol+ / Vol-`)** → `.customButton` 绑定 `ButtonConfig(shortAction: .scrollHistoryUp / .scrollHistoryDown)`（不抢输入框焦点，按住驱动 120Hz 阻尼滚屏，停稳后自动归还鼠标）。

---

## 3. 第三步：最小可编译 `HardwareProvider` 骨架

每个新硬件在自己的文件（如 `Sources/BluetoothRemoteProvider.swift`）中定义强类型 `Codable` 配置与 `HardwareProvider` 实现。`HardwareHub` 会自动在启动时将 `defaultConfigJSON()` 补全到 `~/.config/vibedial/config.json` 的 `devices.<id>` 下，并在用户编辑其他外观/方案设置时跳过无变更的驱动重载：

```swift
import Foundation
import IOKit
import IOKit.hid

struct BluetoothRemoteConfig: Codable, Equatable {
    var enabled: Bool
    var onlyWhenTargetFrontmost: Bool
    var allowVoiceActivateFromBackground: Bool
    var matchVendorIDs: [Int]
    var matchProductIDs: [Int]
    var matchNameKeywords: [String]
    var backButton: ButtonConfig
    var menuButton: ButtonConfig
    var volumeUpButton: ButtonConfig
    var volumeDownButton: ButtonConfig

    static let `default` = BluetoothRemoteConfig(
        enabled: true,
        onlyWhenTargetFrontmost: false,
        allowVoiceActivateFromBackground: true,
        matchVendorIDs: [0x2717],
        matchProductIDs: [],
        matchNameKeywords: ["小米", "Xiaomi", "Mi RC"],
        backButton: ButtonConfig(shortAction: .navigateBack, longAction: .none),
        menuButton: ButtonConfig(shortAction: .toggleComposerBar, longAction: .toggleSidebar, longPressMs: 450),
        volumeUpButton: ButtonConfig(shortAction: .scrollHistoryUp),
        volumeDownButton: ButtonConfig(shortAction: .scrollHistoryDown)
    )

    init(
        enabled: Bool,
        onlyWhenTargetFrontmost: Bool,
        allowVoiceActivateFromBackground: Bool,
        matchVendorIDs: [Int],
        matchProductIDs: [Int],
        matchNameKeywords: [String],
        backButton: ButtonConfig,
        menuButton: ButtonConfig,
        volumeUpButton: ButtonConfig,
        volumeDownButton: ButtonConfig
    ) {
        self.enabled = enabled
        self.onlyWhenTargetFrontmost = onlyWhenTargetFrontmost
        self.allowVoiceActivateFromBackground = allowVoiceActivateFromBackground
        self.matchVendorIDs = matchVendorIDs
        self.matchProductIDs = matchProductIDs
        self.matchNameKeywords = matchNameKeywords
        self.backButton = backButton
        self.menuButton = menuButton
        self.volumeUpButton = volumeUpButton
        self.volumeDownButton = volumeDownButton
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.default
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        onlyWhenTargetFrontmost = try c.decodeIfPresent(Bool.self, forKey: .onlyWhenTargetFrontmost) ?? d.onlyWhenTargetFrontmost
        allowVoiceActivateFromBackground = try c.decodeIfPresent(Bool.self, forKey: .allowVoiceActivateFromBackground) ?? d.allowVoiceActivateFromBackground
        matchVendorIDs = try c.decodeIfPresent([Int].self, forKey: .matchVendorIDs) ?? d.matchVendorIDs
        matchProductIDs = try c.decodeIfPresent([Int].self, forKey: .matchProductIDs) ?? d.matchProductIDs
        matchNameKeywords = try c.decodeIfPresent([String].self, forKey: .matchNameKeywords) ?? d.matchNameKeywords
        backButton = try c.decodeIfPresent(ButtonConfig.self, forKey: .backButton) ?? d.backButton
        menuButton = try c.decodeIfPresent(ButtonConfig.self, forKey: .menuButton) ?? d.menuButton
        volumeUpButton = try c.decodeIfPresent(ButtonConfig.self, forKey: .volumeUpButton) ?? d.volumeUpButton
        volumeDownButton = try c.decodeIfPresent(ButtonConfig.self, forKey: .volumeDownButton) ?? d.volumeDownButton
    }
}

final class BluetoothRemoteProvider: HardwareProvider {
    let id = "ble_remote"
    let displayName = "蓝牙语音遥控器"
    let shortName = "遥控器"
    let disconnectedHint = "未检测到已配对的蓝牙遥控器"
    let prefersHybridTapLatchPTT = true
    let settingsToggles: [DeviceToggleDescriptor] = [
        DeviceToggleDescriptor(key: "onlyWhenTargetFrontmost", title: "仅在目标 IDE 前台时接管遥控器（切去看视频自动放行）", defaultValue: false),
        DeviceToggleDescriptor(key: "allowVoiceActivateFromBackground", title: "允许语音键在后台一键唤醒 IDE 说话", defaultValue: true),
    ]

    var onEvent: ((HardwareEvent) -> Void)?
    var onStateChange: ((HardwareStatusSnapshot) -> Void)?
    var onLog: ((String) -> Void)?
    var isTargetIDEFrontmost: (() -> Bool)?

    private let lock = NSLock()
    private var config: BluetoothRemoteConfig = .default
    private var state: HardwareState = .disconnected
    private var matchedName: String?
    private var battery: BatteryReading? // BLE 电量仅百分比时传 BatteryReading(percent: pct)
    private var lastActivityAt: Date = .distantPast

    var statusSnapshot: HardwareStatusSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return HardwareStatusSnapshot(
            id: id,
            displayName: displayName,
            shortName: shortName,
            state: state,
            matchedProductName: matchedName,
            battery: battery,
            firmwareVersion: nil,
            lastActivityAt: lastActivityAt,
            disconnectedHint: disconnectedHint,
            settingsToggles: settingsToggles
        )
    }

    func defaultConfigJSON() -> JSONValue {
        JSONValue.fromEncodable(BluetoothRemoteConfig.default) ?? .object(["enabled": .bool(true)])
    }

    func applyDeviceConfig(_ raw: JSONValue?) throws {
        let parsed: BluetoothRemoteConfig
        if let raw, raw != .null {
            parsed = try raw.decode(BluetoothRemoteConfig.self)
        } else {
            parsed = .default
        }
        lock.lock()
        config = parsed
        if !parsed.enabled { state = .disabled }
        lock.unlock()
        onStateChange?(statusSnapshot)
    }

    func start() { /* 打开被动 IOHIDManager（后台高优 DispatchQueue）并按需启用后台 CGEventTap */ }
    func stop() { /* 释放 IOHIDManager 与 CGEventTap */ }
    func setPaused(_ paused: Bool) { /* 暂停时关闭 CGEventTap，交还原生按键 */ }
    func handleWillSleep() { /* 系统休眠前关闭 CGEventTap */ }
    func handleDidWake() { /* 系统唤醒后检查 CGEvent.tapIsEnabled 并按需重开 */ }
    func forceProbe() {}

    /// 示例：按键配对上报（`down: true` 与 `down: false` 必须使用完全相同的 `channelID`）
    private func emitButton(channelID: String, slot: ProfileButtonSlot, isMenuConfirm: Bool, down: Bool) {
        lock.lock()
        lastActivityAt = Date()
        lock.unlock()
        let key = ScopedButtonKey(providerID: id, channelID: channelID)
        onEvent?(.profileButton(key: key, slot: slot, isMenuConfirm: isMenuConfirm, down: down))
    }
}
```

最后只需做两处 1 行注册：
1. 在 [`HardwareRegistry.makeDefaultProviders()`](../Sources/HardwareProvider.swift) 数组中追加 `BluetoothRemoteProvider()`；
2. 在 [`build.sh`](../build.sh) 的 `swiftc` 文件列表中追加 `"$ROOT/Sources/BluetoothRemoteProvider.swift"`。

### 线程安全契约说明
- `HardwareHub` 会自动把 `onEvent` 和 `onStateChange` 封送到主线程，`onLog` 底层走串行队列线程安全，`isTargetIDEFrontmost?()` 由 `NSWorkspace.didActivateApplicationNotification` + 锁缓存实现（**后台线程 `O(1)` 安全可读**）。
- 你只需要保证自己驱动内部对 `config` / `state` / `battery` / `lastActivityAt` 的读写加锁即可。

---

## 4. macOS 标准蓝牙 HID（BLE HOGP）开发五大避坑铁律

与走 `0xFFFC` 私有厂商协议的 Ulanzi AU05 不同，蓝牙遥控器在 macOS 上暴露的是**标准键盘与多媒体设备**。实现时请务必遵守以下 5 条系统级规范：

1. **禁止使用 `kIOHIDOptionsTypeSeizeDevice`，采用「`IOHIDManager` 被动真值源 + `CGEventTap` 旁路消音」**：
   - 在 macOS 13+ 非 `root` 进程中对键盘页调用 `SeizeDevice` 必报 `kIOReturnNotPrivileged (0xE00002C1)` 导致设备打不开；且遥控器的 `Voice (0x0221)`、`AC Back (0x0224)`、`AC Home (0x0223)` 会被 `WindowServer` 静默丢弃，根本不会进入 `CGEventTap`。
   - 正确做法：`IOHIDManager` 以 `IOOptionBits(kIOHIDOptionsTypeNone)` 挂在独立高优 `DispatchQueue` 上作为**唯一事件源**；单独在后台线程 `CFRunLoop` 上挂 `.cgSessionEventTap`（掩码含 `keyDown`、`keyUp` 及 `CGEventType(rawValue: 14)!` 即 `NX_SYSDEFINED` subtype `8` 音量键）**仅用于吞掉遥控器产生的原生系统按键/音量条**。
   - 放行原事件时**必须返回 `Unmanaged.passUnretained(event)`**（切勿写 `passRetained` 造成全局内存泄漏）；并在回调中处理 `type == .tapDisabledByTimeout || type == .tapDisabledByUserInput` 立即调 `CGEvent.tapEnable(tap: tap, enable: true)` 自恢复；当设备未连接、禁用或 `paused` 时调 `CGEvent.tapEnable(tap: tap, enable: false)` 保持零钩子开销。
2. **放行 VibeDial 自身发出的合成按键（防自吞死循环）**：
   - `AntigravityAX.sendKey` 与 `sendSmoothScroll` 发出的合成事件已统一打上 `VibeDialSyntheticEvent.userDataTag` (`0x5644_4941`)。在 `CGEventTap` 回调第一行判断 `event.getIntegerValueField(.eventSourceUserData) == VibeDialSyntheticEvent.userDataTag` 直接放行。
3. **Apple Silicon 时间戳纳秒换算与系统连发抑制**：
   - `IOHIDValueGetTimeStamp` 返回 Mach `AbsoluteTime` ticks（M 系列芯片 24MHz，1 tick ≈ 41.67ns），必须先乘 `mach_timebase_info` 转为纳秒才能与 `CGEvent.timestamp` 比对；
   - 物理键按住期间，在 `CGEventTap` 持续吞掉该键 `event.getIntegerValueField(.keyboardEventAutorepeat) == 1`（以及 `NX_SYSDEFINED` subtype `8` 的 repeat bit `(data1 & 0x1) != 0`）的系统合成连发。
4. **多 `IOHIDDevice` 子接口聚合与鼠标排除**：
   - 一支蓝牙遥控器通常会同时注册 2~4 个 `IOHIDDevice`（Keyboard `0x01/0x06` + Consumer `0x0C/0x01` + Vendor），必须按 `IORegistryEntryGetRegistryEntryID` 全部挂载，不能只存单指针；
   - 按宽泛厂商号（如 `0x2717`）匹配时，务必校验 `Transport` 为 Bluetooth，且若同一 `kIOHIDPhysicalDeviceUniqueIDKey`（`--dump-hid` 输出中的 `UID`）下存在 Mouse `(0x01, 0x02)` 接口则整机排除，防止误劫持同品牌无线鼠标。
5. **按下归属锁存（Per-Key `PressDisposition` Latching）**：
   - 实现 `onlyWhenTargetFrontmost`（配合 `allowVoiceActivateFromBackground` 仅放行语音键后台唤醒）时，**仅在物理 `DOWN` 边沿决策并锁存到该键松开**：
     ```swift
     enum PressDisposition { case intercepted, passedThrough }
     // DOWN: 决定归属并写入 latchedDisposition[usageKey]
     // UP / Repeat: 严格沿用 DOWN 时锁存的归属，绝不在松手时重算 isTargetIDEFrontmost
     ```
     设备断连、禁用、暂停或系统休眠时，`HardwareHub` 会自动向 `VibeDialController` 发出显式取消信号（`cancelInputs`），绝不会误触发短按或卡死录音。
