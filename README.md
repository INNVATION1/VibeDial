# VibeDial

A native macOS menu bar driver for the **Ulanzi AU05 Vibe Key** tailored to voice-driven workflows in **Google Antigravity**.

Instead of only emitting global hotkeys, VibeDial reads the target window's macOS Accessibility tree so the rotary dial and buttons can navigate the sidebar, composer controls, nested model menus, and chat history, with a lightweight on-screen highlight overlay and configurable profiles.

🌐 **English** · [简体中文](README.zh-CN.md) · [Adding a Hardware Controller](docs/ADDING_HARDWARE.md) · [Adding an IDE Adapter](docs/ADDING_AN_IDE.md) · [Privacy](PRIVACY.md) · [Demo Video (v1.0.0)](https://github.com/INNVATION1/VibeDial/releases/tag/v1.0.0)

[![VibeDial Preferences and AU05 layout](docs/preview.jpg)](https://github.com/INNVATION1/VibeDial/releases/tag/v1.0.0)

---

## Status & Known Limitations

- **Hardware**: Currently ships with **Ulanzi AU05 Vibe Key** (2.4GHz USB dongle `VID 0xFFF1 / PID 0x00DD`, firmware `v4.6.3`). Hardware input sits behind an extensible [`HardwareProvider`](Sources/HardwareProvider.swift) / `HardwareHub` layer (supporting 1D rotary dials, 2D D-Pads, multi-button remotes, and a built-in `--dump-hid` sniffer; see [Adding a Hardware Controller](docs/ADDING_HARDWARE.md)).
- **Target client**: Only **Google Antigravity** is implemented and tested so far. UI interactions sit behind an [`IDEAdapter`](Sources/IDEAdapter.swift) protocol if you want to add another client, but no other adapters are bundled yet.
- **Platform**: **macOS 13+** only (depends on AppKit, IOKit HID, and macOS Accessibility APIs).
- **UI coupling**: Sidebar, toolbar, and transcript discovery rely on Chromium's `AXManualAccessibility` tree and a few layout heuristics. Upstream UI updates in Antigravity may occasionally require updating selectors in [`Sources/AntigravityAX.swift`](Sources/AntigravityAX.swift).
- **Local rebuilds & TCC**: `build.sh` ad-hoc signs the app bundle, so recompiling from source changes the code signature hash and macOS may ask you to re-toggle Accessibility / Input Monitoring permissions.

---

## Features

- **Configurable Profiles (GUI + JSON)**: Remap short/long press actions, hold thresholds, dial gestures, scroll speed, and overlay colors in the SwiftUI Preferences window or by editing `~/.config/vibedial/config.json` (changes reload automatically on save). Ships with 3 starter profiles: `日常协作`, `深度规划`, and `步骤审批`.
- **Accessibility-Assisted Dial Navigation**:
  - **Sidebar session list**: Enumerates sidebar links (including scrolled-offscreen items and top navigation buttons) and calls `AXScrollToVisible` as you turn the dial.
  - **Composer bar & nested menus**: Steps across composer controls, opens the model picker, drills into the Thinking Effort submenu, and steps back level by level on double-click.
  - **Chat history scrolling**: Moves focus out of the text box onto the transcript container and sends smooth pixel scroll events with inertia so you can read long outputs without reaching for the trackpad.
- **Voice & Text Helpers**:
  - **Push-to-talk**: Checks the composer's dictation button state before toggling `⌃+M` to reduce press/release desync, and drives the AU05 mic LED.
  - **Safe input clear**: Verifies focus is on an `AXTextArea` before sending `⌘A + ⌫`.
  - **IME-safe text injection**: Pastes slash commands (e.g. `/btw `, `/swarm `, `/plan `) and restores the previous clipboard contents, avoiding Chinese/CJK IME interference.
- **Non-Destructive HID Session**: Talks to the AU05 over its vendor HID hook (`UsagePage 0xFFFC`) without flashing onboard EEPROM. Pausing, sleeping, or quitting returns the hardware to its onboard mappings.
- **Native & Local-Only**: Written in Swift using system frameworks only (no external dependencies, no network calls). See [PRIVACY.md](PRIVACY.md).

---

## Default Mapping (`日常协作` Profile)

Every binding below can be changed in Preferences or `config.json`.

| Control | Gesture | Default Action |
| --- | --- | --- |
| **Mic button (Slot 0)** | Hold / Release | Push-to-talk (`⌃+M`, UI-state checked) + mic LED |
| **Confirm button (Slot 1)** | Short press | `Enter` in chat/cards; confirm in menus; exit History Scroll mode |
| **Confirm button (Slot 1)** | Hold `0.45s` | Toggle **History Scroll mode** (unfocuses composer; dial scrolls transcript) |
| **Lower button (Slot 2)** | Short press / Hold `1.0s` | Inject `"/btw "` / inject `"/swarm "` |
| **Dial (Slot 3/4/5)** | Rotate (default) | `↑` / `↓` (for option cards and popups) |
| **Dial** | Single-click | Enter left sidebar session list (confirm on click, double-click to exit) |
| **Dial** | Double-click | Enter composer bottom bar (`L1` → click to drill into `L2`/`L3`, double-click to step back) |
| **Dial** | Hold `0.55s` | Clear message input (`⌘A + ⌫`, verified on `AXTextArea`) |

---

## Build & Run

Requirements: macOS 13+ with Xcode Command Line Tools (`swiftc`).

```bash
git clone https://github.com/INNVATION1/VibeDial.git
cd VibeDial

# Build and run locally
./build.sh
open VibeDial.app

# Or build and install to /Applications (needed for Launch at Login)
./install.sh
```

Notes:
- Quit **Ulanzi Studio** if it is running so it does not compete for the AU05 vendor HID interface.
- On first launch, grant **Accessibility** and **Input Monitoring** when prompted.
- VibeDial enables the AU05 onboard microphone without changing macOS's system default input. To use the AU05 mic for dictation, pick **`AU05`** in Antigravity under **Settings (`⌘+,`) → Voice → Microphone**.

---

## Code Overview

- [`Sources/HardwareProvider.swift`](Sources/HardwareProvider.swift) — Hardware-agnostic `HardwareProvider` protocol, `HardwareHub` multiplexer, per-device config error isolation, and telemetry aggregation.
- [`Sources/HIDDebugDumper.swift`](Sources/HIDDebugDumper.swift) — Standalone passive `--dump-hid` CLI sniffer for discovering HID usages on new controllers.
- [`Sources/TEAProtocol.swift`](Sources/TEAProtocol.swift) / [`Sources/AU05HIDManager.swift`](Sources/AU05HIDManager.swift) — Ulanzi AU05 TEA packet codec, IOKit HID lifecycle, keepalive, and sleep/wake handoff.
- [`Sources/IDEAdapter.swift`](Sources/IDEAdapter.swift) / [`Sources/AntigravityAX.swift`](Sources/AntigravityAX.swift) — Target app interface and macOS Accessibility implementation for Google Antigravity.
- [`Sources/Controller.swift`](Sources/Controller.swift) — Top-level `VibeDialController` orchestrating button gestures, 2D D-Pad routing, and action dispatch.
- [`Sources/VoiceDictationCoordinator.swift`](Sources/VoiceDictationCoordinator.swift) — Push-to-talk dictation lifecycle, mic LED feedback, and optional hybrid tap-to-latch mode for pulse-firmware remotes.
- [`Sources/HistoryScrollEngine.swift`](Sources/HistoryScrollEngine.swift) — 120Hz driven-damped physics scroll engine and safe right-margin cursor management.
- [`Sources/SpatialMenuNavigator.swift`](Sources/SpatialMenuNavigator.swift) — Sidebar, composer bottom bar (L1), and nested ARIA / custom popover menu (L2/L3+) navigation.
- [`Sources/HUDOverlay.swift`](Sources/HUDOverlay.swift) — Non-activating `NSPanel` + `CALayer` 120Hz spring focus ring and status pill.
- [`Sources/Config.swift`](Sources/Config.swift) / [`Sources/SettingsWindow.swift`](Sources/SettingsWindow.swift) — v2 JSON config (`devices.<id>` + lossless v1 migration), file-watcher hot-reload, and SwiftUI Preferences UI.
- [`Sources/App.swift`](Sources/App.swift) / [`Sources/OnboardingWindow.swift`](Sources/OnboardingWindow.swift) — Menu bar lifecycle, `--dump-hid` CLI dispatch, and TCC permission onboarding.
- [`au05_tool.py`](au05_tool.py) — Standalone CLI helper for inspecting or backing up onboard AU05 configuration.
- [`demo-video/`](demo-video/) — Remotion project used to render the release demo video.

---

## Acknowledgments

Hardware protocol interoperability builds on earlier community reverse-engineering work:
[MrCroxx/olanzi](https://github.com/MrCroxx/olanzi) · [palaemonboy/OpenVibeKey](https://github.com/palaemonboy/OpenVibeKey) · [elliclee/ulanzi-au05-keys](https://github.com/elliclee/ulanzi-au05-keys) · [arumwu/vibekey-lite](https://github.com/arumwu/vibekey-lite)

No vendor binaries or proprietary SDKs are included.

## License

[MIT](LICENSE)
