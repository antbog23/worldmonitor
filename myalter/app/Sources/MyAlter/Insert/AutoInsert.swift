// PHASE 1 — Auto-insert: places result text into the app the user came from by
// swapping it onto the clipboard, refocusing the source app, synthesizing ⌘V,
// then restoring the previous clipboard contents.
import AppKit
import Carbon.HIToolbox

enum AutoInsert {
    /// Delay between refocusing the target app and sending ⌘V, and again before
    /// restoring the clipboard (the paste must have been consumed by then).
    private static let focusDelay: TimeInterval = 0.15
    private static let restoreDelay: TimeInterval = 0.35

    static func insert(_ text: String, into app: NSRunningApplication?) {
        let pasteboard = NSPasteboard.general
        let savedItems = snapshot(pasteboard)

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        app?.activate()

        DispatchQueue.main.asyncAfter(deadline: .now() + focusDelay) {
            synthesizeCmdV()
            DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay) {
                restore(pasteboard, items: savedItems)
            }
        }
    }

    /// Posts ⌘V as CGEvents. Requires the Accessibility permission.
    private static func synthesizeCmdV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey = CGKeyCode(kVK_ANSI_V)

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    // MARK: - Clipboard preservation

    private static func snapshot(_ pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (pasteboard.pasteboardItems ?? []).map { item in
            var copy: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { copy[type] = data }
            }
            return copy
        }
    }

    private static func restore(
        _ pasteboard: NSPasteboard, items: [[NSPasteboard.PasteboardType: Data]]
    ) {
        pasteboard.clearContents()
        let restored = items.map { entry -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in entry { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty {
            pasteboard.writeObjects(restored)
        }
    }
}
