# VibeDial

> **A 120Hz spatial click-wheel & voice controller for AI coding clients** — out-of-the-box support for **Ulanzi AU05 Vibe Key** + **Google Antigravity** (extensible to Cursor, Claude Code, VS Code, Zed via [`IDEAdapter`](Sources/IDEAdapter.swift)).

🌐 **English** · [简体中文](README.zh-CN.md) · [Add Another IDE](docs/ADDING_AN_IDE.md) · [Privacy](PRIVACY.md) · [Watch 1080p Demo Video](https://github.com/INNVATION1/VibeDial/releases/tag/v1.0.0)

[![VibeDial Native SwiftUI Configurator & AU05 Hardware](docs/preview.jpg)](https://github.com/INNVATION1/VibeDial/releases/tag/v1.0.0)

---

## Why VibeDial Isn't Just Another Key Remapper

Most AU05 / macro-pad drivers map buttons to blind global keystrokes. **VibeDial** understands your AI coding client's live UI hierarchy via native macOS Accessibility + GPU-accelerated `CALayer` overlays, turning a desk dial into a tactile **120Hz Click Wheel** engineered for voice-first Vibe Coding:

| Capability | Generic Key Remappers | **VibeDial** |
| --- | --- | --- |
| **Push-to-Talk Voice** | Blind `Ctrl+M` toggle (easy to desync) | Strict press-to-record / release-to-stop with **live UI recording-state sync** + hardware mic LED feedback |
| **Spatial Dial Navigation** | Fixed Up/Down arrow only | **Hierarchical Click Wheel**: Sidebar sessions (auto-scrolling offscreen items!) ↔ Bottom Composer Bar (L1) ↔ Model List (L2) ↔ **Thinking Effort Flyout (L3)** + **120Hz Inertial History Reading** |
| **Visual Feedback** | None (blind turning) | **120Hz analytically critically-damped spring ring** (`CALayer` glow) + frosted-glass HUD pill, 0% idle CPU |
| **Bad Dictation Recovery** | Manually `⌘A` + `⌫` | **Hold Dial 0.55s** → verified message-box-only clear (`⌘A + ⌫`) ready to re-speak immediately |
| **Slash Command Injection** | Broken under Chinese/CJK IMEs | Clipboard-preserving injection (`"/btw "`, `"/swarm "`, `"/plan "`, ...) — **100% CJK IME immune** |
| **Configuration** | Hardcoded or heavy Electron app | **Native SwiftUI Settings Window** + multi-profile switcher + **hot-reloading `~/.config/vibedial/config.json`** |
| **Hardware Safety** | Flashes device EEPROM | Non-destructive vendor hook session (`v4.6.3` compatible) — pause/quit/sleep cleanly hands back native keys |

---

## Default Controls (`日常协作` Profile)

| Physical Control | Gesture | Behavior |
| --- | --- | --- |
| **🎙 Mic Button (Slot 0)** | Hold / Release | **Strict Push-to-Talk**: press to start voice dictation (`⌃+M`) + blink mic LED; release to stop immediately |
| **✅ Confirm Button (Slot 1)** | Short Press / Hold 0.45s | **Short**: `Enter` in chat/cards (or confirm in menus; returns to composer from History Reading) · **Hold ≥ 0.45s**: toggle **120Hz Inertial History Reading Mode** (moves focus out of the composer so the dial smoothly scrolls chat history with velocity-adaptive inertia) |
| **💬 Reject Button (Slot 2)** | Short Press / Hold 1.0s | **Short**: inject `"/btw "` · **Hold ≥ 1.0s**: inject `"/swarm "` (customizable to any slash command or shortcut!) |
| **🎛 Rotary Dial (Slot 3/4/5)** | Rotate (Default) | Select options in Agent cards & menus (`↑` / `↓`) |
| **🎛 Rotary Dial** | **Single-Click** | Enter **Left Sidebar Session Picker** (Teal ring · starts on current conversation · auto-scrolls offscreen sessions & `Automations`) |
| **🎛 Rotary Dial** | **Double-Click** | Enter **Composer Bottom Bar (L1)** (Blue ring) → Single-Click drills into **L2** (Indigo) → **L3 Thinking Effort** (Pink ring!) → Double-Click steps back level-by-level (`L3 → L2 → L1 → Chat`) |
| **🎛 Rotary Dial** | **Hold 0.55s** | **Clear Message Box** (safely verifies `AXTextArea` focus before `⌘A + ⌫`, cursor stays ready to re-dictate) |

---

## Architecture

```mermaid
flowchart LR
    HW["Ulanzi AU05 Vibe Key<br/>USB HID 0xFFF1:0x00DD<br/>Vendor Page 0xFFFC"] --> HID["AU05HIDManager<br/>TEA Codec + Keepalive"]
    HID --> CTRL["AU05Controller<br/>Click-Wheel State Machine"]
    CFG["ConfigStore<br/>~/.config/vibedial/config.json<br/>Hot Reload + Profiles"] <--> CTRL
    UI["SwiftUI Settings &<br/>Permission Onboarding"] <--> CFG
    CTRL --> ADAPTER["IDEAdapter Protocol<br/>(AntigravityAX built-in)"]
    CTRL --> HUD["HUDOverlay<br/>120Hz Analytical Spring Ring + Pill"]
    ADAPTER --> APP["AI Code Client<br/>(Antigravity / Cursor / ...)"]
```

- **Pure Native Swift** (`AppKit` + `SwiftUI` + `QuartzCore` + `IOKit` + `ApplicationServices` + `ServiceManagement`) — **zero third-party dependencies**.
- **Built-in Starter Profiles**: `日常协作` (`/btw` + `/swarm`), `深度规划` (`/plan` + `/grill-me`), `步骤审批` (`⌥↩` accept + `⌥⇧⌫` reject / `⌃C` cancel), plus unlimited custom profiles.

---

## Quick Start (macOS 13+)

```bash
git clone https://github.com/INNVATION1/VibeDial.git
cd VibeDial

# Option 1: Build locally and run
./build.sh
open VibeDial.app

# Option 2: Build and install into /Applications (enables Launch at Login)
./install.sh
```

On first launch, a native **Permission Onboarding** window guides you to grant **Accessibility** and **Input Monitoring**.

> **Microphone tip**: VibeDial enables the AU05 onboard microphone without changing your macOS system default input. Select **`AU05`** inside Antigravity under **Settings (`⌘+,`) → Voice → Microphone**.

---

## Demo Video (Code-to-Video with Remotion)

Watch the full 1080p demo with English neural narration & bilingual subtitles on the [v1.0.0 Release page](https://github.com/INNVATION1/VibeDial/releases/tag/v1.0.0), or reproduce it locally from [`demo-video/`](demo-video/) (Remotion + `edge-tts` + synthesized tactile SFX).

---

## Acknowledgments

Built upon the Ulanzi AU05 hardware interoperability research pioneered by the open-source community:
[MrCroxx/olanzi](https://github.com/MrCroxx/olanzi) · [palaemonboy/OpenVibeKey](https://github.com/palaemonboy/OpenVibeKey) · [elliclee/ulanzi-au05-keys](https://github.com/elliclee/ulanzi-au05-keys) · [arumwu/vibekey-lite](https://github.com/arumwu/vibekey-lite)

No vendor binaries, SDKs, or proprietary assets are included.

## License

[MIT](LICENSE)
