// PHASE 1 — Menu-bar shell: ⌥Space global hotkey + floating prompt panel.
import AppKit
import Carbon.HIToolbox
import SwiftUI

@main
struct MyAlterMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // menu-bar only, no Dock icon
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var hotKeyRef: EventHotKeyRef?
    private let panel = PromptPanel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        registerHotKey()
        MeetingRecorder.shared.startAutoDetection()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "sparkle", accessibilityDescription: "MyAlter")

        let menu = NSMenu()
        menu.addItem(
            NSMenuItem(title: "Ask MyAlter  ⌥Space", action: #selector(togglePanel),
                       keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(title: "Quit MyAlter", action: #selector(NSApplication.terminate(_:)),
                       keyEquivalent: "q"))
        statusItem.menu = menu
    }

    /// Registers ⌥Space via Carbon RegisterEventHotKey — works system-wide,
    /// even when another app is frontmost, without Input Monitoring permission.
    private func registerHotKey() {
        let hotKeyID = EventHotKeyID(signature: OSType(0x4D_41_4C_54) /* 'MALT' */, id: 1)
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData -> OSStatus in
                let delegate = Unmanaged<AppDelegate>.fromOpaque(userData!).takeUnretainedValue()
                DispatchQueue.main.async { delegate.togglePanel() }
                return noErr
            },
            1, &eventType, Unmanaged.passUnretained(self).toOpaque(), nil)

        RegisterEventHotKey(
            UInt32(kVK_Space), UInt32(optionKey), hotKeyID,
            GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    @objc func togglePanel() {
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            // Capture context from the app the user was in BEFORE we take focus.
            let context = Appsense.captureFrontmostContext()
            panel.present(with: context)
        }
    }
}

/// Floating, non-activating panel so the previous app keeps its window state.
final class PromptPanel: NSPanel {
    private let viewModel = PromptViewModel()

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 220),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered, defer: true)
        level = .floating
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = NSHostingView(rootView: PromptView(model: viewModel))
    }

    func present(with context: AppContext) {
        viewModel.context = context
        center()
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    override var canBecomeKey: Bool { true }
}

@MainActor
final class PromptViewModel: ObservableObject {
    @Published var prompt = ""
    @Published var result = ""
    @Published var isRunning = false
    var context = AppContext.empty

    func submit() {
        guard !prompt.isEmpty, !isRunning else { return }
        isRunning = true
        let prompt = prompt
        let context = context
        Task {
            do {
                let output = try await ActionRunner.shared.run(prompt: prompt, context: context)
                self.result = output
            } catch {
                self.result = "Error: \(error.localizedDescription)"
            }
            self.isRunning = false
        }
    }

    func insertResult() {
        guard !result.isEmpty else { return }
        AutoInsert.insert(result, into: context.sourceApp)
    }
}

struct PromptView: View {
    @ObservedObject var model: PromptViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Ask MyAlter…", text: $model.prompt)
                .textFieldStyle(.plain)
                .font(.title2)
                .onSubmit { model.submit() }

            if !model.context.summaryLine.isEmpty {
                Text(model.context.summaryLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if model.isRunning {
                ProgressView().controlSize(.small)
            } else if !model.result.isEmpty {
                ScrollView {
                    Text(model.result).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button("Insert  ⌘↩") { model.insertResult() }
                        .keyboardShortcut(.return, modifiers: .command)
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.result, forType: .string)
                    }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 120, alignment: .topLeading)
    }
}
