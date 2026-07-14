// PHASE 1 — Accessibility (AX) context capture: walks the frontmost app's AX tree
// to collect visible window text and the current selection. Requires the
// Accessibility permission (see scripts/permissions-check.sh).
import AppKit
import ApplicationServices

struct AppContext {
    var sourceApp: NSRunningApplication?
    var windowTitle: String
    var selectedText: String
    var visibleText: String
    /// Set by ScreenVision when AX yields nothing and we fall back to a screenshot.
    var screenshotPNG: Data?

    static let empty = AppContext(
        sourceApp: nil, windowTitle: "", selectedText: "", visibleText: "", screenshotPNG: nil)

    var summaryLine: String {
        var parts: [String] = []
        if let name = sourceApp?.localizedName { parts.append(name) }
        if !windowTitle.isEmpty { parts.append(windowTitle) }
        if !selectedText.isEmpty { parts.append("\(selectedText.count) chars selected") }
        if screenshotPNG != nil { parts.append("screenshot context") }
        return parts.joined(separator: " · ")
    }
}

enum Appsense {
    /// Character budget so we don't ship an entire document to the model.
    private static let maxVisibleTextLength = 12_000
    private static let maxTreeDepth = 12

    static func captureFrontmostContext() -> AppContext {
        guard let app = NSWorkspace.shared.frontmostApplication else { return .empty }

        var context = AppContext.empty
        context.sourceApp = app

        guard AXIsProcessTrusted() else {
            // No AX permission — fall back straight to a screenshot for vision.
            context.screenshotPNG = ScreenVision.captureFrontWindowPNGSync()
            return context
        }

        let axApp = AXUIElementCreateApplication(app.processIdentifier)

        if let window: AXUIElement = copyAttribute(axApp, kAXFocusedWindowAttribute) {
            context.windowTitle = copyAttribute(window, kAXTitleAttribute) ?? ""
            var collected: [String] = []
            walk(window, depth: 0, budget: maxVisibleTextLength, into: &collected)
            context.visibleText = collected.joined(separator: "\n")
        }

        if let focused: AXUIElement = copyAttribute(axApp, kAXFocusedUIElementAttribute) {
            context.selectedText = copyAttribute(focused, kAXSelectedTextAttribute) ?? ""
        }

        // AX gave us nothing useful (Electron apps, games, protected views) →
        // screenshot fallback so the vision path can still see the screen.
        if context.visibleText.isEmpty && context.selectedText.isEmpty {
            context.screenshotPNG = ScreenVision.captureFrontWindowPNGSync()
        }
        return context
    }

    /// Depth-first AX tree walk collecting text-bearing attributes.
    private static func walk(
        _ element: AXUIElement, depth: Int, budget: Int, into collected: inout [String]
    ) {
        guard depth < maxTreeDepth else { return }
        let used = collected.reduce(0) { $0 + $1.count }
        guard used < budget else { return }

        for attribute in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
            if let text: String = copyAttribute(element, attribute),
               !text.isEmpty, text.count > 2, !collected.contains(text) {
                collected.append(String(text.prefix(budget - used)))
            }
        }

        if let children: [AXUIElement] = copyAttribute(element, kAXChildrenAttribute) {
            for child in children {
                walk(child, depth: depth + 1, budget: budget, into: &collected)
            }
        }
    }

    private static func copyAttribute<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
        else { return nil }
        return value as? T
    }
}
