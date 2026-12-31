import XCTest
@testable import MeetScribeCore

final class ProgressTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)

    func testStepsMatchWhatWillRun() {
        var session = Session(title: "Call", date: start)
        XCTAssertEqual(TranscriptionStep.plan(for: session), [.model, .voices, .you, .speakers, .compress])
        session.inPerson = true
        session.otherSpeakers = 1
        session.deleteAudio = true
        XCTAssertEqual(TranscriptionStep.plan(for: session), [.model, .voices])
    }

    func testTimeLeftIsRoundedUpAndWaitsForEnoughToGoOn() {
        XCTAssertNil(TranscriptionProgress.timeLeft(fraction: 0, elapsed: 30))
        XCTAssertNil(TranscriptionProgress.timeLeft(fraction: 0.5, elapsed: 1))
        XCTAssertNil(TranscriptionProgress.timeLeft(fraction: 1, elapsed: 30))
        XCTAssertEqual(TranscriptionProgress.timeLeft(fraction: 0.5, elapsed: 30), "under a minute left")
        XCTAssertEqual(TranscriptionProgress.timeLeft(fraction: 0.25, elapsed: 30), "about 2 min left")
    }

    func testALateReportNeverGoesBack() {
        var progress = TranscriptionProgress(meetingID: "a", session: Session(title: "Call", date: start), now: start)
        progress.report(.voices, now: start)
        progress.report(.voices, fraction: 0.25, now: start + 30)
        XCTAssertEqual(progress.left, "about 2 min left")
        progress.report(.you, now: start + 120)
        XCTAssertNil(progress.left)
        progress.report(.voices, fraction: 0.9, now: start + 121)
        XCTAssertEqual(progress.current, .you)
        XCTAssertNil(progress.left)
    }
}
