import AVFoundation
import AppKit
import ScreenCaptureKit

/// Writes one audio source to a 16 kHz mono file whose position matches meeting time.
final class TrackWriter {
    private let file: AVAudioFile
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?
    private var frames: Int = 0

    init(url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    /// Returns the loudest sample in this chunk, for the level meter.
    func append(_ sample: CMSampleBuffer, startedAt t0: CMTime) throws -> Float {
        guard sample.isValid, var asbd = sample.formatDescription?.audioStreamBasicDescription,
              let inputFormat = AVAudioFormat(streamDescription: &asbd) else { return 0 }
        var peak: Float = 0
        try sample.withAudioBufferList { list, _ in
            guard let input = AVAudioPCMBuffer(pcmFormat: inputFormat, bufferListNoCopy: list.unsafePointer) else { return }
            if converter?.inputFormat != inputFormat { converter = AVAudioConverter(from: inputFormat, to: format) }
            let capacity = AVAudioFrameCount(Double(input.frameLength) * 16_000 / inputFormat.sampleRate) + 64
            guard let converter, let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            var fed = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true
                status.pointee = .haveData
                return input
            }
            if let error { throw error }

            // Fill any gap with silence so timestamps stay true.
            let elapsed = CMTimeGetSeconds(CMTimeSubtract(sample.presentationTimeStamp, t0))
            var gap = Int(elapsed * 16_000) - frames
            while gap > 1_600 {
                let n = min(gap, 16_000)
                guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { break }
                silence.frameLength = AVAudioFrameCount(n)
                memset(silence.floatChannelData![0], 0, n * MemoryLayout<Float>.size)
                try file.write(from: silence)
                frames += n
                gap -= n
            }
            if output.frameLength > 0 {
                try file.write(from: output)
                frames += Int(output.frameLength)
                for i in 0..<Int(output.frameLength) { peak = max(peak, abs(output.floatChannelData![0][i])) }
            }
        }
        return peak
    }
}

/// Captures meeting audio (what you hear) and your microphone as two separate tracks.
final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "meetscribe.audio")
    private var system: TrackWriter?
    private var mic: TrackWriter?
    private var t0 = CMTime.zero

    var onLevel: ((_ isMic: Bool, _ peak: Float) -> Void)?
    var onFailure: ((String) -> Void)?

    var elapsed: Double {
        CMTimeGetSeconds(CMTimeSubtract(CMClockGetTime(CMClockGetHostTimeClock()), t0))
    }

    /// `window` set: a call. Only that window's app is heard. `window` nil: in person, mic only.
    func start(folder: URL, window: CGWindowID?, microphone: String) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw AppError("Microphone access is off. Turn it on in System Settings > Privacy & Security > Microphone.")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw AppError("No display found.") }

        var apps: [SCRunningApplication] = []
        if let window {
            guard let app = content.windows.first(where: { $0.windowID == window })?.owningApplication else {
                throw AppError("That window is gone. Press Refresh and pick the meeting window again.")
            }
            apps = [app]
        }

        let config = SCStreamConfiguration()
        config.capturesAudio = window != nil
        config.captureMicrophone = true
        if !microphone.isEmpty { config.microphoneCaptureDeviceID = microphone }
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 1
        config.width = 2            // audio only; video is as small as allowed
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        // Including only the meeting app keeps every other app's sound out.
        let filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        mic = try TrackWriter(url: folder.appendingPathComponent("you.caf"))
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: queue)
        if window != nil {
            system = try TrackWriter(url: folder.appendingPathComponent("others.caf"))
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        }
        t0 = CMClockGetTime(CMClockGetHostTimeClock())
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
        queue.sync { system = nil; mic = nil }   // closes the files
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        let isMic = type == .microphone
        guard type != .screen, let writer = isMic ? mic : system else { return }
        do { onLevel?(isMic, try writer.append(sample, startedAt: t0)) }
        catch { onFailure?("Audio write failed: \(error.localizedDescription)") }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onFailure?("Recording stopped: \(error.localizedDescription)")
    }

    /// Windows you could be meeting in, likely Google Meet windows first.
    static func windows() async throws -> [WindowChoice] {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        return content.windows.compactMap { window -> WindowChoice? in
            guard window.windowLayer == 0, window.frame.width > 200, window.frame.height > 150,
                  let app = window.owningApplication, app.processID != ProcessInfo.processInfo.processIdentifier,
                  let title = window.title, !title.isEmpty else { return nil }
            return WindowChoice(id: window.windowID, app: app.applicationName, title: title)
        }.sorted { ($0.looksLikeMeet ? 0 : 1, $0.app) < ($1.looksLikeMeet ? 0 : 1, $1.app) }
    }

    /// Captures one window and nothing else. There is deliberately no whole-screen fallback.
    static func screenshot(of choice: WindowChoice, to url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == choice.id }) else {
            throw AppError("The meeting window is closed, minimized or on another desktop.")
        }
        // A browser window's title follows its active tab.
        if choice.looksLikeMeet && !WindowChoice.isMeet(window.title ?? "") {
            throw AppError("Another tab is showing in the meeting window, so nothing was captured.")
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        let pixels = CGFloat(filter.pointPixelScale)
        let fit = min(1, 2560 / (filter.contentRect.width * pixels))   // enough to read, small on disk
        config.width = Int(filter.contentRect.width * pixels * fit)
        config.height = Int(filter.contentRect.height * pixels * fit)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let jpeg = NSBitmapImageRep(cgImage: image)
            .representation(using: .jpeg, properties: [.compressionFactor: 0.75]) else {
            throw AppError("Could not encode the screenshot.")
        }
        try jpeg.write(to: url, options: .atomic)
    }
}

struct WindowChoice: Identifiable, Hashable {
    let id: CGWindowID
    let app: String
    let title: String
    var looksLikeMeet: Bool { Self.isMeet(title) }

    /// Meet tabs are titled "Meet - name" or "Google Meet".
    static func isMeet(_ title: String) -> Bool {
        title.hasPrefix("Meet - ") || title.hasPrefix("Meet – ") || title.contains("Google Meet")
    }
}

struct AppError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
