# VibeDial

一个给 **Ulanzi AU05 Vibe Key** 写的 macOS 原生菜单栏驱动，目前围绕 **Google Antigravity** 的语音与对话操作流程实现。

和常规快捷键映射工具相比，VibeDial 额外结合了 macOS Accessibility（辅助功能）接口去读取当前窗口的界面控件，让旋钮和实体键可以直接操作侧栏会话列表、输入框下沿工具条、模型多级菜单和历史消息滚动，同时提供轻量屏幕高亮框和可自定义的配置文件。

🌐 [English](README.md) · **简体中文** · [适配新硬件](docs/ADDING_HARDWARE.md) · [适配其他客户端](docs/ADDING_AN_IDE.md) · [隐私说明](PRIVACY.md) · [演示视频 (v1.0.0)](https://github.com/INNVATION1/VibeDial/releases/tag/v1.0.0)

[![VibeDial 偏好设置与 AU05 映射预览](docs/preview.jpg)](https://github.com/INNVATION1/VibeDial/releases/tag/v1.0.0)

---

## 当前支持范围与局限

- **硬件**：目前内置支持 **Ulanzi AU05 Vibe Key**（2.4GHz USB 接收器 `VID 0xFFF1 / PID 0x00DD`，固件 `v4.6.3`）。输入层已抽成可扩展的 [`HardwareProvider`](Sources/HardwareProvider.swift) / `HardwareHub` 架构（支持 1D 旋钮、2D 方向键、多键遥控器并内置 `--dump-hid` 键值嗅探器，详见 [适配新硬件](docs/ADDING_HARDWARE.md)）。
- **目标客户端**：目前只实现了 **Google Antigravity** 适配。界面操作已抽成 [`IDEAdapter`](Sources/IDEAdapter.swift) 协议方便后续扩展，但仓库里尚未内置其他 IDE 适配器。
- **系统**：仅支持 **macOS 13+**（依赖 AppKit、IOKit HID 和 Accessibility API）。
- **UI 依赖说明**：侧栏、下沿控件和历史消息区的定位依赖 Chromium 的 `AXManualAccessibility` 树与部分布局规则；如果 Antigravity 后续大改前端结构，可能需要同步调整 [`Sources/AntigravityAX.swift`](Sources/AntigravityAX.swift) 中的选择器。
- **本地重新编译**：`build.sh` 使用 ad-hoc 签名，本地改代码重编后签名哈希会变化，macOS 可能需要你在「隐私与安全性」里重新勾选一次权限。

---

## 主要功能

- **多方案可配置（界面 + JSON 热重载）**：在原生 SwiftUI 偏好设置窗口或 `~/.config/vibedial/config.json` 中自由调整按键短按/长按动作、触发时长、滚轮手势、滚动速度和光环配色，外部保存 JSON 会自动热加载。内置 3 套示例方案：`日常协作`、`深度规划`、`步骤审批`。
- **基于辅助功能的旋钮导航**：
  - **侧栏会话选择**：读取侧栏全部会话与顶部入口，滚到可视区外时调用 `AXScrollToVisible` 自动滚动定位。
  - **下沿工具条与多级菜单**：支持在输入框下沿控件间移动，进入模型列表和思考力度子菜单，双击逐级回退。
  - **聊天历史滚动**：将焦点移出输入框并切到历史消息区，通过平滑像素滚动事件（带惯性与速度自适应）浏览长对话，不用频繁去碰触摸板。
- **语音与文本辅助**：
  - **按住说话**：切换 `⌃+M` 前检查界面上的录音按钮状态，减少按下/松开状态反相，并联动机身麦灯。
  - **安全清空输入框**：确认当前焦点落在 `AXTextArea` 后再发送 `⌘A + ⌫`，语音识别出错时方便重说。
  - **避开中文输入法干扰**：通过剪贴板临时粘贴并还原的方式注入斜杠命令（如 `/btw `、`/swarm `、`/plan `），避免在中文输入法下拼成汉字。
- **不改写设备板载配置**：通过厂商 HID Hook 会话（`UsagePage 0xFFFC`）接管事件，不刷写 Flash；暂停、系统休眠或退出后自动交还设备原按键行为。
- **本地离线、零第三方依赖**：纯 Swift + macOS 系统框架编写，不发起任何网络请求，详见 [PRIVACY.md](PRIVACY.md)。

---

## 默认键位示例（`日常协作` 方案）

以下映射均可在设置窗口或 `config.json` 中按个人习惯修改。

| 控件 | 手势 | 默认行为 |
| --- | --- | --- |
| **麦克风键（Slot 0）** | 按住 / 松开 | 按住开始语音输入（`⌃+M`），松开停止 |
| **确认键（Slot 1）** | 短按 | 对话/卡片态发 `Enter`；菜单态确认；历史阅读态回到输入框 |
| **确认键（Slot 1）** | 长按 `0.45s` | 切换 **历史消息阅读模式**（移出输入焦点，旋钮改为平滑滚动历史上下文） |
| **下键（Slot 2）** | 短按 / 长按 `1.0s` | 输入 `"/btw "` / 输入 `"/swarm "` |
| **旋钮（Slot 3/4/5）** | 默认旋转 | 发送 `↑` / `↓`（用于选项卡片和列表） |
| **旋钮** | 单击 | 进入左侧会话列表（再次单击打开，双击返回） |
| **旋钮** | 双击 | 进入输入框下沿选择条（单击进入下级菜单，双击逐级回退） |
| **旋钮** | 长按 `0.55s` | 清空当前输入框（`⌘A + ⌫`） |

---

## 编译与运行

环境要求：macOS 13+，已安装 Xcode Command Line Tools（`swiftc`）。

```bash
git clone https://github.com/INNVATION1/VibeDial.git
cd VibeDial

# 本地编译并运行
./build.sh
open VibeDial.app

# 或编译并安装到 /Applications（支持开机自启）
./install.sh
```

使用前注意：
- 如果正在运行官方 **Ulanzi Studio**，请先退出以免争夺 AU05 的 HID 厂商通道。
- 首次启动按引导窗口提示授予 **辅助功能** 和 **输入监控** 权限。
- VibeDial 只会开启 AU05 机身麦克风开关，不会修改系统默认输入设备；如需用 AU05 麦听写，请在 Antigravity 的 **设置（`⌘+,`）→ 语音 → 麦克风** 中手动选择 **`AU05`**。

---

## 代码结构

- [`Sources/HardwareProvider.swift`](Sources/HardwareProvider.swift) — 通用 `HardwareProvider` 协议、`HardwareHub` 多设备聚合器与分设备配置隔离。
- [`Sources/HIDDebugDumper.swift`](Sources/HIDDebugDumper.swift) — 独立只读 `--dump-hid` 终端键值嗅探工具。
- [`Sources/TEAProtocol.swift`](Sources/TEAProtocol.swift) / [`Sources/AU05HIDManager.swift`](Sources/AU05HIDManager.swift) — Ulanzi AU05 私有 TEA 协议编解码、IOKit HID 会话保活与休眠交还。
- [`Sources/IDEAdapter.swift`](Sources/IDEAdapter.swift) / [`Sources/AntigravityAX.swift`](Sources/AntigravityAX.swift) — 目标客户端接口与 Google Antigravity 无障碍适配实现。
- [`Sources/Controller.swift`](Sources/Controller.swift) — `VibeDialController` 顶层事件分发、2D 方向键路由与动作执行。
- [`Sources/VoiceDictationCoordinator.swift`](Sources/VoiceDictationCoordinator.swift) — 按住说话状态机、麦灯反馈及面向脉冲固件遥控器的可选轻点锁定模式。
- [`Sources/HistoryScrollEngine.swift`](Sources/HistoryScrollEngine.swift) — 120Hz 驱动阻尼物理滚屏引擎与右侧安全留白光标管理。
- [`Sources/SpatialMenuNavigator.swift`](Sources/SpatialMenuNavigator.swift) — 侧栏、输入框下沿工具栏（L1）与多级弹层菜单（L2/L3+）导航。
- [`Sources/HUDOverlay.swift`](Sources/HUDOverlay.swift) — 鼠标穿透、不抢焦点的 120Hz 弹簧光环与底部状态胶囊。
- [`Sources/Config.swift`](Sources/Config.swift) / [`Sources/SettingsWindow.swift`](Sources/SettingsWindow.swift) — v2 分设备 JSON 配置（无损兼容 v1 自动迁移）、热重载与原生 SwiftUI 偏好设置窗口。
- [`Sources/App.swift`](Sources/App.swift) / [`Sources/OnboardingWindow.swift`](Sources/OnboardingWindow.swift) — 菜单栏生命周期、`--dump-hid` 入口与权限引导窗。
- [`au05_tool.py`](au05_tool.py) — 零依赖 AU05 板载配置备份/还原诊断脚本。
- [`demo-video/`](demo-video/) — Remotion 演示视频渲染工程。

---

## 致谢与许可

AU05 通信协议参考了开源社区此前的研究成果：
[MrCroxx/olanzi](https://github.com/MrCroxx/olanzi) · [palaemonboy/OpenVibeKey](https://github.com/palaemonboy/OpenVibeKey) · [elliclee/ulanzi-au05-keys](https://github.com/elliclee/ulanzi-au05-keys) · [arumwu/vibekey-lite](https://github.com/arumwu/vibekey-lite)

仓库不包含任何厂商二进制文件或闭源 SDK，代码按 [MIT License](LICENSE) 开源。
