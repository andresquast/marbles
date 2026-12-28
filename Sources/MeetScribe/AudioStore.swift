import AVFoundation

/// Recordings are captured uncompressed (survives a crash), then shrunk to AAC.
enum AudioStore {
    static let tracks = ["others", "you"]

    static func url(_ folder: URL, _ track: String) -> URL {
        let raw = folder.appendingPathComponent("\(track).caf")
        return FileManager.default.fileExists(atPath: raw.path) ? raw : folder.appendingPathComponent("\(track).m4a")
    }

    static func exists(_ folder: URL) -> Bool {
        tracks.contains { FileManager.default.fileExists(atPath: url(folder, $0).path) }
    }

    static func delete(_ folder: URL) {
        for track in tracks {
            for ext in ["caf", "m4a"] {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(track).\(ext)"))
            }
        }
    }

    /// Replaces each .caf with a .m4a about one eighth the size. The original is
    /// removed only after the new file has been read back at full length.
    static func compress(_ folder: URL) throws {
        for track in tracks {
            let source = folder.appendingPathComponent("\(track).caf")
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            let target = folder.appendingPathComponent("\(track).m4a")
            let input = try AVAudioFile(forReading: source)
            guard input.length > 0 else { continue }
            try encode(input, to: target)
            let written = try AVAudioFile(forReading: target).length
            guard written >= input.length - 16_000 else { throw AppError("Audio compression came out short.") }
            try FileManager.default.removeItem(at: source)
        }
    }

    // A separate function so the output file is closed before it is checked.
    private static func encode(_ input: AVAudioFile, to target: URL) throws {
        let format = input.processingFormat
        let output = try AVAudioFile(
            forWriting: target,
            settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate,
                       AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000],
            commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else {
            throw AppError("Out of memory while compressing audio.")
        }
        while input.framePosition < input.length {
            try input.read(into: buffer)
            if buffer.frameLength == 0 { break }
            try output.write(from: buffer)
        }
    }
}
