import XCTest
@testable import MeetScribeCore

final class TranscriptTests: XCTestCase {
    private func words(_ text: String, at start: Double) -> [Word] {
        text.split(separator: " ").enumerated().map {
            Word(text: String($0.element), start: start + Double($0.offset) * 0.3, end: start + Double($0.offset) * 0.3 + 0.2)
        }
    }

    func testScreenshotWaitsForTheSentenceToEnd() {
        let labeled = words("one two. three four", at: 0).map { ("You", $0) }
        var session = Session(title: "t", date: Date())
        session.shots = [Shot(index: 1, time: 0.1, file: "a.jpg")]
        session.utterances = Transcript.utterances(from: labeled, shots: session.shots)
        XCTAssertEqual(session.utterances.map(\.text), ["one two.", "three four"])
        let order = Transcript.timeline(session).map { item -> String in
            if case .said(let u) = item { return u.text }
            return "shot"
        }
        XCTAssertEqual(order, ["one two.", "shot", "three four"])
    }

    func testEchoIsRemovedButRealSpeechStays() {
        let system = words("we should ship on friday", at: 1)
        XCTAssertTrue(Transcript.removeEcho(mic: words("we should ship on friday", at: 1.1), system: system).isEmpty)
        XCTAssertEqual(Transcript.removeEcho(mic: words("no monday is better", at: 1.1), system: system).count, 4)
    }

    func testSpeakersAreNumberedInOrderOfAppearance() {
        let spans = [SpeakerSpan(speaker: "b", start: 0, end: 1), SpeakerSpan(speaker: "a", start: 5, end: 6)]
        let labeled = Transcript.label(words("hi", at: 0) + words("yo", at: 5), with: spans, fallback: "x")
        XCTAssertEqual(labeled.map { $0.0 }, ["Speaker 1", "Speaker 2"])
    }

    private func line(_ speaker: String, _ start: Double, _ end: Double) -> Utterance {
        Utterance(speaker: speaker, start: start, end: end, text: "hello there")
    }

    func testNamesFollowTheVoiceWhenSpeakersAreRenumbered() {
        var session = Session(title: "t", date: Date())
        session.utterances = [line("Speaker 1", 0, 10), line("Speaker 2", 20, 30)]
        session.names = ["Speaker 1": "Ana", "Speaker 2": "Bob"]
        let lost = session.replaceTranscript([line("Speaker 1", 20, 30), line("Speaker 2", 0, 10)])
        XCTAssertEqual(session.names, ["Speaker 1": "Bob", "Speaker 2": "Ana"])
        XCTAssertEqual(lost, [])
    }

    func testNameIsDroppedRatherThanGuessed() {
        var session = Session(title: "t", date: Date())
        session.utterances = [line("Speaker 1", 0, 10), line("Speaker 2", 20, 30)]
        session.names = ["Speaker 1": "Ana", "Speaker 2": "Bob"]
        let lost = session.replaceTranscript([line("Speaker 1", 0, 30)])
        XCTAssertEqual(session.names.count, 1)
        XCTAssertEqual(lost.count, 1)
    }

    func testOldSavedMeetingStillOpens() throws {
        let json = Data(#"{"title":"Old","date":0}"#.utf8)
        let session = try JSONDecoder().decode(Session.self, from: json)
        XCTAssertEqual(session.title, "Old")
        XCTAssertNil(session.deleteAudio)
    }

    func testSearchAndWindowTitle() {
        var session = Session(title: "Standup", date: Date())
        session.utterances = [line("Speaker 1", 0, 1)]
        session.names = ["Speaker 1": "Ana"]
        XCTAssertEqual(session.match("HELLO"), "Ana: hello there")
        XCTAssertNil(session.match("zebra"))
        XCTAssertEqual(Transcript.meetingName(fromWindowTitle: "Meet - Design - review - Camera and microphone recording - Google Chrome"), "Design - review")
        XCTAssertNil(Transcript.meetingName(fromWindowTitle: "Meet - abc-defg-hij"))
        XCTAssertNil(Transcript.meetingName(fromWindowTitle: "Inbox"))
    }

    func testSummaryMarkdownAndItsSurvival() {
        XCTAssertEqual(Transcript.blocks("## Decisions\n- **Ana**: ship\n\nDone."),
                       [.heading("Decisions"), .bullet("Ana: ship"), .paragraph("Done.")])
        var session = Session(title: "t", date: Date())
        session.utterances = [line("Speaker 1", 0, 10)]
        session.summary = "s"
        session.replaceTranscript([line("Speaker 1", 0.1, 10)])
        XCTAssertEqual(session.summary, "s")
        session.replaceTranscript([line("Speaker 2", 0, 10)])
        XCTAssertNil(session.summary)
    }

    func testHtmlEscapesText() {
        let session = Session(title: "<script>", date: Date())
        XCTAssertFalse(Transcript.html(session).contains("<script>"))
    }
}
