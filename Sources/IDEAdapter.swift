import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Represents a discovered interactive accessibility element in a target IDE/AI app.
struct AXNodeInfo {
    let element: AXUIElement
    let role: String
    let subrole: String
    let label: String
    let frame: CGRect
    let hasPopup: Bool

    var signature: String {
        "\(role)|\(label)|\(Int(frame.minX / 6))|\(Int(frame.minY / 6))|\(Int(frame.width / 6))|\(Int(frame.height / 6))"
    }
}

/// Extensible adapter protocol so AU05's spatial Click-Wheel controller can drive
/// Antigravity today and community-contributed AI IDEs (Cursor, Claude Code, VS Code, Zed, etc.) next.
protocol IDEAdapter: AnyObject {
    var id: String { get }
    var displayName: String { get }
    var bundleID: String { get }

    func isRunning() -> Bool
    func isFrontmost() -> Bool
    @discardableResult func activateIfNeeded() -> Bool
    func mainWindowFrame() -> CGRect?
    func activeWindowTitle() -> String

    func sidebarSessionItems() -> [AXNodeInfo]
    func composerBottomBarItems() -> [AXNodeInfo]
    func chatHistoryViewport() -> AXNodeInfo?
    func focusedElement() -> AXNodeInfo?
    func snapshotInteractiveSignatures() -> Set<String>
    func findPopupItems(beforeSignatures: Set<String>, excludeBelowY: CGFloat?) -> [AXNodeInfo]
    func isElementAlive(_ el: AXUIElement) -> Bool
    func elementFrame(_ el: AXUIElement) -> CGRect

    func isVoiceDictationRecording() -> Bool?
    func isModelSelectorControl(_ item: AXNodeInfo, indexInBar: Int) -> Bool
    func openModelSelector()
    func toggleVoiceDictation()
    func acceptWaitingStep()
    func rejectWaitingStep()
    func cancelGeneration()
    func newConversation()
    func toggleVoiceModeMute()

    func pressElement(_ el: AXUIElement) -> Bool
    @discardableResult func focusElement(_ el: AXUIElement) -> Bool
    func scrollElementToVisible(_ el: AXUIElement)
    func focusMessageBox()
    func focusMessageBoxVerified() -> Bool
    func sendKey(keyCode: CGKeyCode, flags: CGEventFlags)
    func sendSmoothScroll(pixelDeltaY: Int32)
    func injectTextPreservingClipboard(_ text: String)
}

extension IDEAdapter {
    func sendKey(keyCode: CGKeyCode) {
        sendKey(keyCode: keyCode, flags: [])
    }

    func findPopupItems(beforeSignatures: Set<String>) -> [AXNodeInfo] {
        findPopupItems(beforeSignatures: beforeSignatures, excludeBelowY: nil)
    }
}

/// Registry of available target IDE adapters.
final class IDEAdapterRegistry {
    static let shared = IDEAdapterRegistry()
    let adapters: [IDEAdapter]

    private init() {
        adapters = [
            AntigravityAX(),
        ]
    }

    func adapter(forID id: String) -> IDEAdapter {
        adapters.first(where: { $0.id == id }) ?? adapters[0]
    }
}
