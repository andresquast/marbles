import Foundation

/// The real stages of a transcription, in the order they run.
public enum TranscriptionStep: CaseIterable, Sendable {
    case model, voices, you, speakers, compress

    public static func plan(for session: Session) -> [TranscriptionStep] {
        allCases.filter {
            switch $0 {
            case .model, .voices: true
            case .you: !session.isInPerson             // in person, everyone is on one track
            case .speakers: session.otherSpeakers != 1
            case .compress: session.deleteAudio != true
            }
        }
    }

    public func title(inPerson: Bool) -> String {
        switch self {
        case .model: "Load the speech model (the first time, it downloads)"
        case .voices: inPerson ? "Transcribe the room" : "Transcribe the others"
        case .you: "Transcribe you"
        case .speakers: "Work out who said what"
        case .compress: "Compress the audio"
        }
    }
}

public struct TranscriptionProgress: Equatable, Sendable {
    public let meetingID: String
    public let steps: [TranscriptionStep]
    public private(set) var current = TranscriptionStep.model
    public private(set) var left: String?   // for the current step
    private var started: Date

    public init(meetingID: String, session: Session, now: Date = Date()) {
        self.meetingID = meetingID
        steps = TranscriptionStep.plan(for: session)
        started = now
    }

    /// `fraction` is how much of the step is done, where that is really known.
    public mutating func report(_ step: TranscriptionStep, fraction: Double? = nil, now: Date = Date()) {
        // Reports can arrive late, so never go back.
        guard let new = steps.firstIndex(of: step), let old = steps.firstIndex(of: current), new >= old else { return }
        if new > old {
            current = step
            started = now
            left = nil
        }
        if let fraction { left = Self.timeLeft(fraction: fraction, elapsed: now.timeIntervalSince(started)) }
    }

    /// Rounded up, and nothing until there is enough to go on.
    public static func timeLeft(fraction: Double, elapsed: Double) -> String? {
        guard fraction >= 0.05, fraction < 1, elapsed >= 2 else { return nil }
        let seconds = elapsed * (1 - fraction) / fraction
        return seconds <= 60 ? "under a minute left" : "about \(Int((seconds / 60).rounded(.up))) min left"
    }
}
