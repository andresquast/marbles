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

    func testDecompKeepsOnlyRealTimes() {
        var session = Session(title: "t", date: Date())
        session.utterances = [line("Speaker 1", 65, 70)]
        let cleaned = Transcript.dropInventedTimes("- Export [00:01:05] [00:09:00]", in: session)
        XCTAssertEqual(Transcript.citations(cleaned).times, [65])
        XCTAssertEqual(Transcript.citations(cleaned).text, "- Export")
        session.decomp = cleaned
        XCTAssertTrue(Transcript.markdown(session).contains("Export [00:01:05]"))
        session.replaceTranscript([line("Speaker 2", 65, 70)])
        XCTAssertNil(session.decomp)
    }

    func testHtmlEscapesText() {
        let session = Session(title: "<script>", date: Date())
        XCTAssertFalse(Transcript.html(session).contains("<script>"))
    }

    func testQuestionListReadsOnlyBullets() {
        XCTAssertEqual(Question.list("# Intake\r\n\n- First?\nnote\n  - Second?\n- \n").map(\.text), ["First?", "Second?"])
    }

    func testAnswersRunUntilTheNextQuestionAndSurviveSaving() throws {
        var session = Session(title: "t", date: Date())
        session.utterances = [
            Utterance(speaker: "You", start: 0, end: 2, text: "hello"),
            Utterance(speaker: "You", start: 10, end: 13, text: "how do you schedule?"),
            Utterance(speaker: "Speaker 1", start: 14, end: 30, text: "in a sheet"),
            Utterance(speaker: "Speaker 1", start: 40, end: 50, text: "vendors email me"),
        ]
        session.questions = [Question(text: "Vendors?", asked: 35), Question(text: "Tool?", asked: 12), Question(text: "Skipped?")]
        let answers = session.answers()
        XCTAssertEqual(answers[0].lines.map(\.text), ["vendors email me"])
        XCTAssertEqual(answers[1].lines.map(\.text), ["how do you schedule?", "in a sheet"])
        XCTAssertTrue(answers[2].lines.isEmpty)
        let order = Transcript.timeline(session).map { item -> String in
            switch item {
            case .said(let u): return u.text
            case .asked(let q): return q.text
            case .shot: return "shot"
            }
        }
        XCTAssertEqual(order, ["hello", "Tool?", "how do you schedule?", "in a sheet", "Vendors?", "vendors email me"])
        XCTAssertTrue(Transcript.markdown(session).contains("### Skipped?\n\nNot asked."))
        let saved = try JSONDecoder().decode(Session.self, from: JSONEncoder().encode(session))
        XCTAssertEqual(saved.questions, session.questions)
    }

    func testLanesPutYouFirstAndStayInsideTheMeeting() {
        var session = Session(title: "t", date: Date())
        XCTAssertTrue(session.lanes().isEmpty)
        session.duration = 100
        session.utterances = [
            Utterance(speaker: "Speaker 10", start: 0, end: 10, text: "a"),
            Utterance(speaker: "Speaker 2", start: 20, end: 40, text: "b"),
            Utterance(speaker: "You", start: 50, end: 60, text: "c"),
            Utterance(speaker: "Speaker 2", start: 90, end: 120, text: "d"),
        ]
        let lanes = session.lanes()
        XCTAssertEqual(lanes.map(\.speaker), ["You", "Speaker 2", "Speaker 10"])
        XCTAssertEqual(session.timelineLength, 120)
        XCTAssertEqual(lanes[1].spans.last, 0.75...1)
        XCTAssertEqual(lanes.reduce(0) { $0 + $1.share }, 1, accuracy: 0.001)
        XCTAssertEqual(session.line(by: "Speaker 2", near: 30)?.text, "b")
        XCTAssertEqual(session.line(by: "Speaker 2", near: 80)?.text, "d")
        XCTAssertNil(session.line(by: "Nobody", near: 0))
    }

    func testASecondCaptureWaitsOutTheCooldown() {
        var session = Session(title: "t", date: Date())
        XCTAssertFalse(session.justCaptured(at: 0))
        session.shots = [Shot(index: 1, time: 100, file: "a.jpg")]
        XCTAssertTrue(session.justCaptured(at: 103))
        XCTAssertFalse(session.justCaptured(at: 105))
    }

    func testEditingAListKeepsItsHeadingsAndNotes() {
        let list = "# Intake\r\n- First?\nnote\n  - Second?"
        let reworded = Question.rewording(list, at: 1, to: " Better\nsecond? ")
        XCTAssertEqual(reworded, "# Intake\n- First?\nnote\n- Better second?")
        XCTAssertEqual(Question.adding("Third?", to: reworded), reworded + "\n- Third?\n")
        XCTAssertEqual(Question.adding("Only?", to: ""), "- Only?\n")
        XCTAssertEqual(Question.adding("  ", to: list), list)
        XCTAssertEqual(Question.rewording(list, at: 0, to: ""), list)
    }

    private func kept(_ mic: [Word], _ system: [Word]) -> String {
        Transcript.removeEcho(mic: mic, system: system).map(\.text).joined(separator: " ")
    }

    func testEchoRunningIntoYourOwnWordsIsCutOut() {
        let system = words("the plan goes out on friday", at: 1)
        // No pause between the echo and the reply, and most of the stretch is the reply.
        let mic = system + words("who is going to send it to the client and when", at: 4.2)
        XCTAssertEqual(kept(mic, system), "who is going to send it to the client and when")
    }

    func testAMisheardWordInsideAnEchoGoesWithIt() {
        let system = words("send the floor plan to them today", at: 1)
        XCTAssertEqual(kept(words("send the floor plant to them today", at: 1.1), system), "")
    }

    func testAChanceSharedWordStaysInYourSentence() {
        let system = words("so yeah we could", at: 1)
        let mic = [Word(text: "well", start: 1, end: 1.3), Word(text: "yeah", start: 1.5, end: 1.8),
                   Word(text: "absolutely", start: 2, end: 2.3)]
        XCTAssertEqual(kept(mic, system), "well yeah absolutely")
    }

    func testAShortEchoGoesAndTheSameWordsSaidLaterStay() {
        let system = words("sounds good", at: 1)
        XCTAssertEqual(kept(words("Sounds good.", at: 1.1), system), "")
        XCTAssertEqual(kept(words("Sounds good.", at: 4), system), "Sounds good.")
    }
}
