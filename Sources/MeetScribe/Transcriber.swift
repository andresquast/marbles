import AVFoundation
import FluidAudio
import MeetScribeCore

/// Runs speech-to-text and speaker separation on this Mac.
actor Transcriber {
    private var asr: (version: AsrModelVersion, manager: AsrManager)?

    func transcribe(folder: URL, session: Session,
                    report: @escaping @Sendable (TranscriptionStep, Double?) -> Void) async throws -> [Utterance] {
        report(.model, nil)
        let manager = try await loadASR(session.multilingual == true ? .v3 : .v2)   // v2 is English only

        // A call has two tracks. In person, everyone is on the mic track.
        let inPerson = session.isInPerson
        let shared = inPerson ? "you" : "others"
        report(.voices, nil)
        let voices = try await words(AudioStore.url(folder, shared), manager) { report(.voices, $0) }
        var mine: [Word] = []
        if !inPerson {
            report(.you, nil)
            let mic = try await words(AudioStore.url(folder, "you"), manager) { report(.you, $0) }
            mine = Transcript.removeEcho(mic: mic, system: voices)
        }

        var spans: [SpeakerSpan] = []
        if !voices.isEmpty && session.otherSpeakers != 1 {
            report(.speakers, nil)
            var config = OfflineDiarizerConfig.default
            config.exclusiveSegments = true
            if session.otherSpeakers > 1 { config.clustering.numSpeakers = session.otherSpeakers }
            let diarizer = OfflineDiarizerManager(config: config)
            try await diarizer.prepareModels()
            let result = try await diarizer.process(AudioStore.url(folder, shared))
            spans = result.segments.map {
                SpeakerSpan(speaker: $0.speakerId, start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds))
            }
        }

        let labeled = Transcript.label(voices, with: spans, fallback: "Speaker 1") + mine.map { ("You", $0) }
        return Transcript.utterances(from: labeled, shots: session.shots)
    }

    private func loadASR(_ version: AsrModelVersion) async throws -> AsrManager {
        if let asr, asr.version == version { return asr.manager }
        let models = try await AsrModels.downloadAndLoad(version: version)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        asr = (version, manager)
        return manager
    }

    private func words(_ url: URL, _ manager: AsrManager,
                       done: @escaping @Sendable (Double) -> Void) async throws -> [Word] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let file = try AVAudioFile(forReading: url)
        guard Double(file.length) / file.fileFormat.sampleRate >= 1 else { return [] }
        var state = try TdtDecoderState(decoderLayers: await manager.decoderLayerCount)
        let progress = await manager.transcriptionProgressStream   // subscribe before transcribing
        let watch = Task { for try await fraction in progress { done(fraction) } }
        defer { watch.cancel() }
        let result = try await manager.transcribe(url, decoderState: &state)
        return buildWordTimings(from: result.tokenTimings ?? []).map {
            Word(text: $0.word, start: $0.startTime, end: $0.endTime)
        }
    }
}
