// PHASE 5 — MeetingRecorder: records system audio (ScreenCaptureKit audio tap)
// plus the microphone (AVAudioEngine), auto-detecting when a meeting app goes
// active. Recordings land in ~/Library/Application Support/MyAlter/Meetings as
// WAV pairs ready for the stt/ transcription server.
// Requires Screen Recording (system audio) and Microphone permissions.
import AVFoundation
import AppKit
import ScreenCaptureKit

final class MeetingRecorder: NSObject {
    static let shared = MeetingRecorder()

    /// Bundle-id prefixes that indicate an active meeting when frontmost.
    private static let meetingApps: [String] = [
        "us.zoom.xos",                 // Zoom
        "com.microsoft.teams",         // Teams (classic + new)
        "com.cisco.webexmeetingsapp",  // Webex
        "com.hnc.Discord",             // Discord
        "com.tinyspeck.slackmacgap",   // Slack (huddles)
    ]
    /// Browser tab meetings (Meet) are detected via window titles in Appsense —
    // kept simple here: frontmost-app polling only.

    private(set) var isRecording = false
    private var stream: SCStream?
    private var systemAudioFile: AVAudioFile?
    private var micEngine: AVAudioEngine?
    private var micFile: AVAudioFile?
    private var observer: NSObjectProtocol?

    private var outputDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MyAlter/Meetings", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    // MARK: - Auto-detect

    func startAutoDetection() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication,
                  let bundleID = app.bundleIdentifier
            else { return }

            let isMeeting = Self.meetingApps.contains { bundleID.hasPrefix($0) }
            if isMeeting && !self.isRecording {
                Task { try? await self.start() }
            }
        }
    }

    // MARK: - Recording

    func start() async throws {
        guard !isRecording else { return }
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")

        try startMicCapture(to: outputDirectory.appendingPathComponent("\(stamp)-mic.wav"))
        try await startSystemAudioCapture(
            to: outputDirectory.appendingPathComponent("\(stamp)-system.wav"))
        isRecording = true
        NSLog("MyAlter: meeting recording started (\(stamp))")
    }

    func stop() {
        guard isRecording else { return }
        stream?.stopCapture { _ in }
        stream = nil
        systemAudioFile = nil
        micEngine?.stop()
        micEngine = nil
        micFile = nil
        isRecording = false
        NSLog("MyAlter: meeting recording stopped")
        // Next step (Phase 6): hand the WAV pair to stt/ then mcp/n8n-bridge.
    }

    private func startMicCapture(to url: URL) throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let file = try AVAudioFile(forWriting: url, settings: format.settings)

        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            try? file.write(from: buffer)
        }
        try engine.start()
        micEngine = engine
        micFile = file
    }

    private func startSystemAudioCapture(to url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(
            true, onScreenWindowsOnly: false)
        guard let display = content.displays.first else { return }

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        // Minimal video config (SCK requires a video stream even for audio-only).
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        systemAudioFile = try AVAudioFile(forWriting: url, settings: format.settings)

        let stream = SCStream(
            filter: SCContentFilter(display: display, excludingWindows: []),
            configuration: config, delegate: nil)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: DispatchQueue(
            label: "myalter.audio"))
        try await stream.startCapture()
        self.stream = stream
    }
}

extension MeetingRecorder: SCStreamOutput {
    func stream(
        _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .audio, sampleBuffer.isValid,
              let file = systemAudioFile,
              let pcm = sampleBuffer.toPCMBuffer()
        else { return }
        try? file.write(from: pcm)
    }
}

private extension CMSampleBuffer {
    /// Converts an SCK audio CMSampleBuffer into an AVAudioPCMBuffer for file writing.
    func toPCMBuffer() -> AVAudioPCMBuffer? {
        guard let desc = formatDescription,
              let asbd = desc.audioStreamBasicDescription,
              let format = AVAudioFormat(streamDescription: withUnsafePointer(to: asbd) { $0 })
        else { return nil }

        let frames = AVAudioFrameCount(numSamples)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)
        else { return nil }
        buffer.frameLength = frames

        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            self, at: 0, frameCount: Int32(frames),
            into: buffer.mutableAudioBufferList)
        return status == noErr ? buffer : nil
    }
}
