import AVFoundation
import AppKit
import IOKit
import MeetScribeCore
import SwiftUI
import UniformTypeIdentifiers

struct Meeting: Identifiable {
    let folder: URL
    var session: Session
    var id: String { folder.lastPathComponent }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    static let root: URL = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let root = home.appendingPathComponent("Marbles Recordings")
        let old = home.appendingPathComponent("MeetScribe Recordings")   // the app's former name
        guard !FileManager.default.fileExists(atPath: root.path), FileManager.default.fileExists(atPath: old.path) else { return root }
        do { try FileManager.default.moveItem(at: old, to: root) } catch { return old }
        return root
    }()

    @Published var meetings: [Meeting] = []
    @Published var selection: String?
    @Published var recordingID: String?
    @Published var working = false            // starting or stopping
    @Published var queued: Set<String> = []   // waiting for or being transcribed
    @Published var progress: TranscriptionProgress?   // of the one being transcribed
    @Published var message = ""
    @Published var title = ""
    @Published var consent = false
    @Published var otherSpeakers = 0
    @Published var multilingual = UserDefaults.standard.bool(forKey: "multilingual") {
        didSet { UserDefaults.standard.set(multilingual, forKey: "multilingual") }
    }
    @Published var microphones: [AVCaptureDevice] = []
    @Published var microphoneID = UserDefaults.standard.string(forKey: "microphoneID") ?? "" {   // "" = system default
        didSet { UserDefaults.standard.set(microphoneID, forKey: "microphoneID") }
    }
    @Published var search = ""
    @Published var summarizing: Set<String> = []
    @Published var questionLists: [String] = []   // newest first
    @Published var questionList = ""              // used by the next recording; "" = none
    let player = Player()
    private var capturing = false   // a screenshot or photo is being saved
    @Published var deleteAudio = UserDefaults.standard.bool(forKey: "deleteAudio") {
        didSet { UserDefaults.standard.set(deleteAudio, forKey: "deleteAudio") }
    }
    @Published var inPerson = false
    @Published var windows: [WindowChoice] = []
    @Published var windowID: CGWindowID = 0
    @Published var cameras: [AVCaptureDevice] = []
    @Published var cameraID = ""
    let camera = Camera()
    private var captureWindow: WindowChoice?
    @Published var elapsed = 0.0
    @Published var youLevel: Float = 0
    @Published var othersLevel: Float = 0
    @Published var silenceWarning = ""

    private let recorder = Recorder()
    private let transcriber = Transcriber()
    private var timer: Timer?
    private var lastJob: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    private var heardYou = false
    private var heardOthers = false
    private var ticks = 0

    private init() {
        recorder.onLevel = { [weak self] isMic, peak in
            Task { @MainActor in
                guard let self else { return }
                if isMic { self.youLevel = peak; if peak > 0.01 { self.heardYou = true } }
                else { self.othersLevel = peak; if peak > 0.01 { self.heardOthers = true } }
            }
        }
        recorder.onFailure = { [weak self] text in
            Task { @MainActor in
                guard let self, self.recordingID != nil else { return }
                self.message = text
                await self.stop()
            }
        }
        Shortcuts.shared.onPress = { action in
            Task { @MainActor in await AppModel.shared.pressed(action) }
        }
        message = Shortcuts.shared.error
        reload()
        resumeUnfinished()
    }

    /// Picks up transcriptions that a quit or crash interrupted.
    private func resumeUnfinished() {
        for meeting in meetings.reversed() where AudioStore.exists(meeting.folder) {
            let s = meeting.session
            if s.pending == true || (!s.transcribed && s.problem == nil) { transcribe(meeting.id) }
        }
    }

    var microphoneMissing: Bool {
        !microphoneID.isEmpty && !microphones.contains { $0.uniqueID == microphoneID }
    }

    /// The mic to record from, where "" means the system default.
    var activeMicrophoneID: String { microphoneMissing ? "" : microphoneID }

    static let lidAdvice = "The lid is closed, so the Mac's own microphone is off. Open the lid or pick another microphone."

    /// True when the chosen microphone is the built-in one and the lid is closed.
    var builtInMicIsOff: Bool {
        let chosen = activeMicrophoneID.isEmpty ? AVCaptureDevice.default(for: .audio)?.uniqueID : activeMicrophoneID
        guard chosen == "BuiltInMicrophoneDevice" else { return false }
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        let closed = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)
        return closed?.takeRetainedValue() as? Bool == true
    }

    var found: [Meeting] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? meetings : meetings.filter { $0.session.match(query) != nil }
    }

    /// The name the next recording gets if none is typed.
    var suggestedTitle: String? {
        guard !inPerson, let window = windows.first(where: { $0.id == windowID }) else { return nil }
        return Transcript.meetingName(fromWindowTitle: window.title)
    }

    var recording: Meeting? { meeting(recordingID) }

    func pressed(_ action: ShortcutAction) async {
        switch action {
        case .screenshot:
            await takeScreenshot()
        case .record:
            if recordingID != nil {
                await stop()
                NSSound(named: "Bottle")?.play()
            } else if !consent {
                // The shortcut never skips the consent tick.
                message = "Tick the consent box before starting a recording."
                NSSound.beep()
            } else {
                await start()
                if recordingID != nil { NSSound(named: "Pop")?.play() } else { NSSound.beep() }
            }
        }
    }

    /// One Markdown file per list, so another tool can prepare them.
    static let questionsFolder = root.appendingPathComponent("Question Lists")

    /// Picks up new lists. A list that just appeared becomes the next recording's pick.
    func refreshQuestionLists() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.questionsFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func changed(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let names = files.filter { $0.pathExtension == "md" }.sorted { changed($0) > changed($1) }
            .map { $0.deletingPathExtension().lastPathComponent }
        if let newest = names.first, !questionLists.contains(newest) { questionList = newest }
        if !questionList.isEmpty && !names.contains(questionList) { questionList = "" }
        questionLists = names
    }

    func questions(in list: String) -> [Question] {
        guard !list.isEmpty,
              let text = try? String(contentsOf: Self.questionsFolder.appendingPathComponent("\(list).md"), encoding: .utf8)
        else { return [] }
        return Question.list(text)
    }

    /// The live meeting can take another list until a question is marked, reworded or added.
    var canSwapQuestions: Bool {
        let mine = recording?.session.questions ?? []
        return mine.isEmpty || (mine.allSatisfy { $0.asked == nil } && mine == questions(in: questionList))
    }

    /// Swaps the live meeting to another list.
    func useQuestions(_ list: String) {
        guard let id = recordingID, canSwapQuestions else { return }
        questionList = list
        let loaded = questions(in: list)
        update(id) { $0.questions = loaded.isEmpty ? nil : loaded }
    }

    /// Marks a question as asked now, or clears a mark made by mistake.
    func toggleAsked(_ index: Int) {
        guard let id = recordingID else { return }
        let now = recorder.elapsed
        update(id) {
            guard var questions = $0.questions, questions.indices.contains(index) else { return }
            questions[index].asked = questions[index].asked == nil ? now : nil
            $0.questions = questions
        }
    }

    /// Rewords or adds a question for the meeting being recorded. The list file is left alone.
    func rewordQuestion(_ index: Int, to typed: String) {
        guard let id = recordingID, let text = Question.clean(typed) else { return }
        update(id) {
            guard $0.questions?.indices.contains(index) == true else { return }
            $0.questions?[index].text = text
        }
    }

    func addQuestion(_ typed: String) {
        guard let id = recordingID, let text = Question.clean(typed) else { return }
        update(id) { $0.questions = ($0.questions ?? []) + [Question(text: text)] }
    }

    /// Changes the picked list's file before a meeting. With no list picked, starts "My questions".
    func changeList(_ change: (String) -> String) {
        let name = questionList.isEmpty ? "My questions" : questionList
        let file = Self.questionsFolder.appendingPathComponent("\(name).md")
        do {
            try FileManager.default.createDirectory(at: Self.questionsFolder, withIntermediateDirectories: true)
            // Never write over a list that is there but can't be read.
            let old = FileManager.default.fileExists(atPath: file.path) ? try String(contentsOf: file, encoding: .utf8) : ""
            try change(old).write(to: file, atomically: true, encoding: .utf8)
            refreshQuestionLists()
            questionList = name
            objectWillChange.send()
        } catch {
            message = "Could not save the question list: \(error.localizedDescription)"
        }
    }

    func meeting(_ id: String?) -> Meeting? { meetings.first { $0.id == id } }

    /// Refreshes the window and camera lists, keeping the current picks if they still exist.
    func refreshSources() async {
        microphones = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
        cameras = Camera.devices()
        if !cameras.contains(where: { $0.uniqueID == cameraID }) { cameraID = cameras.first?.uniqueID ?? "" }
        guard !inPerson else { return }
        do {
            windows = try await Recorder.windows()
            if !windows.contains(where: { $0.id == windowID }) {
                windowID = windows.first(where: { $0.looksLikeMeet })?.id ?? 0
            }
        } catch {
            message = "Can't list windows. Allow Screen & System Audio Recording, then reopen Marbles."
        }
    }

    func startCamera() async {
        do { try await camera.start(deviceID: cameraID) }
        catch { message = "Camera: \(error.localizedDescription) Audio is still recording." }
    }

    func reload() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: Self.root, includingPropertiesForKeys: nil)) ?? []
        var unreadable: [String] = []
        meetings = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("session.json")) else { return nil }
            do { return Meeting(folder: folder, session: try JSONDecoder().decode(Session.self, from: data)) }
            catch { unreadable.append(folder.lastPathComponent); return nil }
        }.sorted { $0.session.date > $1.session.date }
        if !unreadable.isEmpty {
            message = "Can't read these meetings (their files are untouched): \(unreadable.joined(separator: ", "))"
        }
    }

    /// Changes a meeting and writes session.json, transcript.md and transcript.html.
    func update(_ id: String, _ change: (inout Session) -> Void) {
        guard let i = meetings.firstIndex(where: { $0.id == id }) else { return }
        change(&meetings[i].session)
        let meeting = meetings[i]
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            try encoder.encode(meeting.session).write(to: meeting.folder.appendingPathComponent("session.json"), options: .atomic)
            try Transcript.markdown(meeting.session).write(to: meeting.folder.appendingPathComponent("transcript.md"), atomically: true, encoding: .utf8)
            try Transcript.html(meeting.session).write(to: meeting.folder.appendingPathComponent("transcript.html"), atomically: true, encoding: .utf8)
        } catch {
            message = "Could not save: \(error.localizedDescription)"
        }
    }

    private var freeBytes: Int64 {
        let values = try? FileManager.default.homeDirectoryForCurrentUser
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? .max
    }

    func start() async {
        guard recordingID == nil, !working, consent else { return }
        guard freeBytes > 2_000_000_000 else {
            message = "Less than 2 GB free. Free up some space before recording."
            return
        }
        captureWindow = inPerson ? nil : windows.first { $0.id == windowID }
        guard inPerson || captureWindow != nil else {
            message = "Pick the meeting window first."
            return
        }
        working = true
        defer { working = false }
        message = ""
        player.stop()
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let typed = title.trimmingCharacters(in: .whitespaces)
        var session = Session(title: typed.isEmpty ? suggestedTitle ?? "Meeting" : typed, date: now)
        session.deleteAudio = deleteAudio
        session.multilingual = multilingual
        session.otherSpeakers = otherSpeakers
        session.inPerson = inPerson
        refreshQuestionLists()
        let prepared = questions(in: questionList)
        session.questions = prepared.isEmpty ? nil : prepared
        let safe = String(session.title.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-").prefix(80))
        let folder = Self.root.appendingPathComponent("\(formatter.string(from: now)) \(safe)")
        do {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("screenshots"), withIntermediateDirectories: true)
            heardYou = false; heardOthers = false; ticks = 0; silenceWarning = ""; elapsed = 0
            try await recorder.start(folder: folder, window: captureWindow?.id, microphone: activeMicrophoneID)
            let meeting = Meeting(folder: folder, session: session)
            meetings.insert(meeting, at: 0)
            update(meeting.id) { _ in }
            recordingID = meeting.id
            selection = meeting.id
            title = ""
            keepAwake()
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                Task { @MainActor in AppModel.shared.tick() }
            }
            if inPerson { await startCamera() }
        } catch {
            await recorder.stop()
            try? FileManager.default.removeItem(at: folder)
            message = "\(error.localizedDescription)\nIf macOS just asked for Screen & System Audio Recording, allow it, then quit and reopen Marbles."
        }
    }

    private func tick() {
        guard recordingID != nil else { return }
        elapsed = recorder.elapsed
        ticks += 1
        if ticks > 30 {
            if !heardYou { silenceWarning = builtInMicIsOff ? Self.lidAdvice : "No sound from your microphone yet." }
            else if !heardOthers && !(recording?.session.isInPerson ?? false) { silenceWarning = "No sound from the meeting yet." }
            else { silenceWarning = "" }
        }
        if ticks % 60 == 0, freeBytes < 1_000_000_000 {
            message = "Stopped: less than 1 GB of disk space left."
            Task { await stop() }
        }
    }

    func takeScreenshot() async {
        guard let id = recordingID, let meeting = meeting(id), !capturing else { return }
        let time = recorder.elapsed
        let noun = meeting.session.shotNoun
        let symbol = Icon.shot(inPerson: meeting.session.isInPerson)
        guard !meeting.session.justCaptured(at: time) else {
            CaptureBanner.show("\(noun) already saved", symbol: "checkmark.circle")
            return
        }
        capturing = true
        defer { capturing = false }
        let file = "screenshots/\(Int(time * 1000)).jpg"
        let target = meeting.folder.appendingPathComponent(file)
        do {
            if meeting.session.isInPerson {
                try await camera.photo(to: target)
            } else if let captureWindow {
                try await Recorder.screenshot(of: captureWindow, to: target)
            }
            guard FileManager.default.fileExists(atPath: target.path) else { return }
            update(id) { $0.shots.append(Shot(index: $0.shots.count + 1, time: time, file: file)) }
            NSSound(named: "Tink")?.play()
            CaptureBanner.show("\(noun) \(self.meeting(id)?.session.shots.count ?? 1) saved", symbol: symbol,
                               image: NSImage(contentsOf: target))
        } catch {
            message = error.localizedDescription
            NSSound.beep()
            CaptureBanner.show("\(noun) not saved. See Marbles.", symbol: Icon.warning)
        }
    }

    func stop(thenTranscribe: Bool = true) async {
        guard let id = recordingID, !working else { return }
        working = true
        defer { working = false }
        timer?.invalidate()
        let length = recorder.elapsed
        await recorder.stop()
        camera.stop()
        recordingID = nil
        consent = false
        update(id) { $0.duration = length }
        if thenTranscribe { transcribe(id) }
        releaseIfIdle()
    }

    /// Transcriptions run one at a time, so you can start the next meeting right away.
    func transcribe(_ id: String) {
        guard !queued.contains(id), id != recordingID else { return }
        queued.insert(id)
        if player.meetingID == id { player.stop() }
        update(id) { $0.pending = true }
        keepAwake()
        let previous = lastJob
        lastJob = Task {
            await previous?.value
            await run(id)
            queued.remove(id)
            progress = nil
            releaseIfIdle()
        }
    }

    private func run(_ id: String) async {
        guard let meeting = meeting(id) else { return }
        progress = TranscriptionProgress(meetingID: id, session: meeting.session)
        do {
            let utterances = try await transcriber.transcribe(folder: meeting.folder, session: meeting.session) { step, fraction in
                Task { @MainActor in AppModel.shared.report(id, step, fraction) }
            }
            var lost: [String] = []
            update(id) {
                $0.pending = nil
                // A new pass that hears nothing must not wipe an earlier transcript.
                if utterances.isEmpty && !$0.utterances.isEmpty {
                    $0.problem = "No speech was found this time, so the earlier transcript was kept."
                    return
                }
                lost = $0.replaceTranscript(utterances)
                $0.transcribed = true
                $0.problem = utterances.isEmpty ? "No speech was found. The audio was kept." : nil
            }
            if !lost.isEmpty {
                message = "Speakers changed, so please re-enter these names: \(lost.joined(separator: ", "))"
            }
            if utterances.isEmpty { return }
        } catch {
            update(id) {
                $0.pending = nil
                $0.problem = "Transcription failed: \(error.localizedDescription). The audio is saved."
            }
            return
        }
        if self.meeting(id)?.session.deleteAudio == true {
            AudioStore.delete(meeting.folder)
        } else {
            report(id, .compress, nil)
            let folder = meeting.folder
            do { try await Task.detached { try AudioStore.compress(folder) }.value }
            catch { message = "Audio kept uncompressed: \(error.localizedDescription)" }
        }
        objectWillChange.send()
    }

    private func report(_ id: String, _ step: TranscriptionStep, _ fraction: Double?) {
        guard var next = progress, next.meetingID == id else { return }
        next.report(step, fraction: fraction)
        if next != progress { progress = next }   // don't redraw the app for nothing
    }

    /// Changes one line of a transcript by hand.
    func edit(_ id: String, _ line: Utterance, _ change: (inout Utterance) -> Void) {
        guard !queued.contains(id) else { return }
        update(id) {
            guard let i = $0.utterances.firstIndex(of: line) else { return }
            change(&$0.utterances[i])
            $0.edited = true
        }
    }

    func summarize(_ id: String, as kind: Summarizer.Kind = .summary) async {
        guard let session = meeting(id)?.session, !summarizing.contains(id) else { return }
        summarizing.insert(id)
        defer { summarizing.remove(id) }
        keepAwake()
        do {
            let text = try await Summarizer.summarize(session, as: kind)
            // Skip if the meeting was transcribed again while the model was working.
            if meeting(id)?.session.utterances == session.utterances { update(id) {
                if kind == .summary { $0.summary = text } else { $0.decomp = text }
            } }
        } catch {
            message = error.localizedDescription
        }
        releaseIfIdle()
    }

    /// One HTML file with the screenshots inside it, safe to send on its own.
    func export(_ id: String) {
        guard let meeting = meeting(id) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = "\(meeting.id).html"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var missing = 0
        let page = Transcript.html(meeting.session) { file in
            guard let data = try? Data(contentsOf: meeting.folder.appendingPathComponent(file)) else { missing += 1; return file }
            return "data:image/jpeg;base64,\(data.base64EncodedString())"
        }
        do {
            try page.write(to: url, atomically: true, encoding: .utf8)
            if missing > 0 { message = "Exported, but \(missing) screenshot(s) were missing." }
        } catch { message = "Could not export: \(error.localizedDescription)" }
    }

    func delete(_ id: String) {
        guard id != recordingID, !queued.contains(id), let meeting = meeting(id) else { return }
        if player.meetingID == id { player.stop() }
        do {
            try FileManager.default.trashItem(at: meeting.folder, resultingItemURL: nil)
            meetings.removeAll { $0.id == id }
            if selection == id { selection = nil }
        } catch {
            message = "Could not move to Trash: \(error.localizedDescription)"
        }
    }

    private func keepAwake() {
        guard activity == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled], reason: "Recording or transcribing a meeting")
    }

    private func releaseIfIdle() {
        guard recordingID == nil, queued.isEmpty, summarizing.isEmpty, let activity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        self.activity = nil
    }
}
