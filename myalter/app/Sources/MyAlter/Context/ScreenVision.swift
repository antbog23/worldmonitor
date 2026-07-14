// PHASE 1 — Screenshot fallback via ScreenCaptureKit. Used when the AX tree
// yields no text (Electron apps, canvases, protected content). The PNG is
// attached to AppContext and ActionRunner routes it through a vision model.
// Requires the Screen Recording permission.
import AppKit
import ScreenCaptureKit

enum ScreenVision {
    /// Synchronous wrapper for call sites on the hotkey path (fast: one frame).
    static func captureFrontWindowPNGSync(timeout: TimeInterval = 2.0) -> Data? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: Data?
        Task.detached {
            result = try? await captureFrontWindowPNG()
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + timeout)
        return result
    }

    /// Captures the frontmost app's focused window; falls back to the full display.
    static func captureFrontWindowPNG() async throws -> Data? {
        let content = try await SCShareableContent.excludingDesktopWindows(
            true, onScreenWindowsOnly: true)

        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let filter: SCContentFilter
        var width = 1920
        var height = 1080

        if let window = content.windows.first(where: {
            $0.owningApplication?.processID == frontPID && $0.isOnScreen
                && $0.frame.width > 100 && $0.frame.height > 100
        }) {
            filter = SCContentFilter(desktopIndependentWindow: window)
            width = Int(window.frame.width)
            height = Int(window.frame.height)
        } else if let display = content.displays.first {
            filter = SCContentFilter(display: display, excludingWindows: [])
            width = display.width
            height = display.height
        } else {
            return nil
        }

        let config = SCStreamConfiguration()
        // Cap resolution — vision models don't need Retina, and it halves upload size.
        let scale = min(1.0, 1600.0 / Double(max(width, 1)))
        config.width = Int(Double(width) * scale)
        config.height = Int(Double(height) * scale)
        config.showsCursor = false

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter, configuration: config)
        return pngData(from: image)
    }

    private static func pngData(from image: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .png, properties: [:])
    }
}
