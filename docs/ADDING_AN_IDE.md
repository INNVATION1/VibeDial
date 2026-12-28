# Adding Support for Another AI Code Client (`IDEAdapter`)

**VibeDial** separates hardware input providers (`HardwareProvider` / `HardwareHub`), spatial interaction control (`VibeDialController`), 120Hz visual overlays (`HUDOverlay`), and client-specific Accessibility automation behind the [`IDEAdapter`](../Sources/IDEAdapter.swift) protocol.

Adding support for **Cursor**, **Claude Code (Terminal / Desktop)**, **VS Code**, **Windsurf**, or **Zed** only requires implementing one Swift class conforming to `IDEAdapter` and registering it in `IDEAdapterRegistry`.

## 1. Create a New Adapter

Create `Sources/CursorAdapter.swift` (for example):

```swift
import AppKit
import ApplicationServices
import Carbon.HIToolbox

final class CursorAdapter: IDEAdapter {
    let id = "cursor"
    let displayName = "Cursor"
    let bundleID = "com.todesktop.230313mzl4w4u92" // verify via PlistBuddy on Info.plist

    // 1. Enable AXManualAccessibility on Electron/Chromium apps
    // 2. Implement sidebarSessionItems() & composerBottomBarItems()
    // 3. Map IDE shortcuts (model selector, voice input, accept/reject diff, cancel)
    // ...
}
```

## 2. Key macOS Electron Accessibility Tips

1. **Always enable `AXManualAccessibility`**: Electron hides its DOM accessibility tree until you set `"AXManualAccessibility" = kCFBooleanTrue` on `AXUIElementCreateApplication(pid)`.
2. **Don't filter out `height == 1` items in scrollable lists**: Chromium clips scrolled-offscreen items to 1px height while keeping them in DOM order. Collect them with `height >= 1`, then call `AXScrollToVisible` when the user scrolls to them!
3. **Nested flyout submenus**: If a Base UI / Radix nested popup reports a clipped `1px` width, read `AXDOMClassList` on the parent `AXMenu` / `AXGroup` (`min-w-[...px]`, `min-w-40`) to reconstruct the real highlight ring bounds.
4. **Locale-agnostic discovery**: Match both English and CJK labels, and always provide a geometric fallback relative to the main `AXTextArea` composer frame.
5. **Thread-safe `isFrontmost()`**: Background HID / `CGEventTap` hardware providers may call `isFrontmost()` off the main thread. Cache the active `bundleIdentifier` via `NSWorkspace.didActivateApplicationNotification` behind a lock (see `Sources/AntigravityAX.swift`) instead of reading `NSWorkspace.shared.frontmostApplication` on background threads.
6. **Tag synthetic `CGEvent`s**: Always attach `event.setIntegerValueField(.eventSourceUserData, value: VibeDialSyntheticEvent.userDataTag)` inside `sendKey` and `sendSmoothScroll` so Bluetooth HID providers using `CGEventTap` never swallow VibeDial's own synthetic events.

## 3. Register Your Adapter

Add your adapter to `IDEAdapterRegistry.init()` in `Sources/IDEAdapter.swift`, add the new `.swift` file to `build.sh`, and open a PR!
