import AVFoundation
import AppKit
import MeetScribeCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                newButton.padding(.horizontal, Space.m).padding(.vertical, Space.s)
                List(selection: $model.selection) {
                    Section("Meetings") {
                        ForEach(model.found) { meeting in
                            MeetingRow(meeting: meeting, busy: model.queued.contains(meeting.id), progress: model.progress,
                                       live: model.recordingID == meeting.id,
                                       match: model.search.isEmpty ? nil : meeting.session.match(model.search.trimmingCharacters(in: .whitespaces)))
                                .tag(meeting.id)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                SettingsLink { Label("Keyboard shortcuts…", systemImage: "keyboard") }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .padding(Space.m)
            }
            .background {
                RoundedRectangle(cornerRadius: Metric.card).fill(Theme.panel)
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
                    .padding(Space.s)
                    .ignoresSafeArea()
            }
            .padding(.horizontal, Space.xs)
            .padding(.bottom, Space.s)
            .background(Theme.canvas)
            .searchable(text: $model.search, placement: .sidebar, prompt: "Search meetings")
            .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 340)
        } detail: {
            VStack(spacing: 0) {
                if !model.message.isEmpty { banner }
                if model.recordingID != nil && (model.selection == nil || model.selection == model.recordingID) {
                    LiveRecording(model: model)
                } else if let meeting = model.meeting(model.selection) {
                    MeetingDetail(model: model, meeting: meeting).id(meeting.id)
                } else {
                    NewRecording(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.canvas)
        }
        .tint(Theme.accent)
        .toolbarBackground(.hidden, for: .windowToolbar)
        // Kept here so the window list stays fresh for the record shortcut on every screen.
        .task(id: model.inPerson) { await model.refreshSources() }
        .onAppear { model.refreshQuestionLists() }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)
            .merge(with: NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification))
            .receive(on: RunLoop.main)) { _ in
            Task { await model.refreshSources() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshQuestionLists()
            Task { await model.refreshSources() }
        }
    }

    private var newButton: some View {
        let recording = model.recordingID != nil
        return Button {
            model.selection = model.recordingID
        } label: {
            Label(recording ? "Recording \(Transcript.stamp(model.elapsed))" : "New recording",
                  systemImage: recording ? "record.circle.fill" : "plus")
                .monospacedDigit()
                .foregroundStyle(recording ? Theme.record : Color.primary)
                .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
    }

    private var banner: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: Icon.warning).foregroundStyle(Theme.warning)
            Text(model.message).lineLimit(4).textSelection(.enabled)
            Spacer(minLength: Space.l)
            if model.message.contains("Audio Recording") || model.message.contains("access is off") {
                Button("Privacy settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            Button("Dismiss") { model.message = "" }
        }
        .panel(padding: Space.m)
        .frame(maxWidth: Metric.column)
        .padding(.horizontal, Space.xxl)
        .padding(.top, Space.l)
        .frame(maxWidth: .infinity)
    }
}

/// Centers a narrow column, and scrolls when the window is short.
struct Stage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: Space.l) { content }
                    .frame(maxWidth: Metric.form)
                    .padding(.horizontal, Space.xxl)
                    .padding(.vertical, Space.l)
                    .frame(maxWidth: .infinity, minHeight: space.size.height)
            }
        }
    }
}

struct NewRecording: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            form
            startBar
        }
    }

    private var form: some View {
        Stage {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("New recording").font(.title.weight(.bold))
                Text("Audio and transcripts stay on this Mac.").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: Space.m) {
                MeetingTypeSwitch(inPerson: $model.inPerson)
                TextField(model.suggestedTitle ?? "Meeting name", text: $model.title)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                Grid(alignment: .leading, horizontalSpacing: Space.m, verticalSpacing: Space.s) {
                    if model.inPerson {
                        Field(label: "Camera") { CameraPicker(model: model) }
                    } else {
                        Field(label: "Window") {
                            HStack(spacing: Space.xs) {
                                Picker("Window", selection: $model.windowID) {
                                    Text("Choose…").tag(CGWindowID(0))
                                    ForEach(model.windows) { window in
                                        Text("\(window.app): \(window.title.prefix(40))").tag(window.id)
                                    }
                                }
                                .labelsHidden()
                                Button { Task { await model.refreshSources() } } label: {
                                    Image(systemName: "arrow.clockwise").iconTarget()
                                }
                                .buttonStyle(.borderless)
                                .help("Refresh the window list")
                                .accessibilityLabel("Refresh windows")
                            }
                        }
                    }
                    Field(label: "Speakers") {
                        Picker("Speakers", selection: $model.otherSpeakers) {
                            Text("Auto-detect").tag(0)
                            ForEach(1...10, id: \.self) {
                                Text(model.inPerson ? "\($0) in the room" : "\($0) besides you").tag($0)
                            }
                        }
                    }
                    Field(label: "Microphone") {
                        Picker("Microphone", selection: $model.microphoneID) {
                            Text("System default").tag("")
                            ForEach(model.microphones, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                            if model.microphoneMissing { Text("Saved mic (not connected)").tag(model.microphoneID) }
                        }
                    }
                    Field(label: "Questions") {
                        Picker("Questions", selection: $model.questionList) {
                            Text("None").tag("")
                            ForEach(model.questionLists, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    Field(label: "Language") {
                        Picker("Language", selection: $model.multilingual) {
                            Text("English").tag(false)
                            Text("Other (auto-detect)").tag(true)
                        }
                    }
                }
                .panel()
                VStack(alignment: .leading, spacing: Space.m) {
                    Text(model.questionList.isEmpty ? "Questions" : model.questionList).font(.headline)
                    QuestionRows(questions: model.questions(in: model.questionList),
                                 edit: { index, text in model.changeList { Question.rewording($0, at: index, to: text) } },
                                 add: { text in
                                     if Question.clean(text) != nil { model.changeList { Question.adding(text, to: $0) } }
                                 })
                        .id(model.questionList)
                }
                .panel()
                if !model.inPerson {
                    Notice(text: "Audio comes only from that window's app, including its other tabs.")
                }
                if model.microphoneMissing {
                    Notice(text: "Your chosen mic isn't connected, so the system default will be used.", kind: .warning)
                }
                if model.builtInMicIsOff { Notice(text: AppModel.lidAdvice, kind: .warning) }
                VStack(alignment: .leading, spacing: Space.s) {
                    Toggle("Delete audio after transcribing", isOn: $model.deleteAudio)
                    Toggle("Everyone present agrees to be recorded", isOn: $model.consent)
                }
                .panel()
            }
        }
    }

    private var startBar: some View {
        VStack(spacing: Space.s) {
            Button {
                Task { await model.start() }
            } label: {
                Label("Start recording", systemImage: "record.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.record)
            .controlSize(.large)
            .disabled(!model.consent || model.working || (!model.inPerson && model.windowID == 0))
            if model.working {
                HStack(spacing: Space.s) {
                    ProgressView().controlSize(.small)
                    Notice(text: "Starting… If macOS asks for permission, click Allow.")
                }
            } else if !model.inPerson && model.windowID == 0 {
                Notice(text: "Pick the meeting window to start.")
            } else if !model.consent {
                Notice(text: "Tick the consent box to start.")
            }
        }
        .frame(maxWidth: Metric.form)
        .padding(.horizontal, Space.xxl)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity)
    }
}

struct LiveRecording: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var shortcuts = Shortcuts.shared

    private var inPerson: Bool { model.recording?.session.isInPerson ?? false }

    var body: some View {
        Stage {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.s) {
                    Dot(color: Theme.record)
                    Text("Recording").font(.caption.weight(.semibold)).foregroundStyle(Theme.record)
                }
                Text(Transcript.stamp(model.elapsed))
                    .font(.system(size: 40, weight: .medium).monospacedDigit())
                Text(model.recording?.session.title ?? "").foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            checklist
            VStack(alignment: .leading, spacing: Space.m) {
                if inPerson {
                    meter("Room", model.youLevel, Theme.accent)
                    CameraPreview(session: model.camera.session)
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .hairline()
                    CameraPicker(model: model)
                        .onChange(of: model.cameraID) { Task { await model.startCamera() } }
                } else {
                    meter("You", model.youLevel, Theme.accent)
                    meter("Others", model.othersLevel, Theme.speaker("Speaker 1"))
                }
                if !model.silenceWarning.isEmpty { Notice(text: model.silenceWarning, kind: .warning) }
            }
            .panel()
            captureButton
            Button {
                Task { await model.stop() }
            } label: {
                Label("Stop and transcribe", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.record)
            .controlSize(.large)
            .disabled(model.working)
            if model.working {
                HStack(spacing: Space.s) {
                    ProgressView().controlSize(.small)
                    Notice(text: "Saving the recording…")
                }
            }
            shots
        }
    }

    /// Says what was just saved, and waits out the cooldown.
    private var captureButton: some View {
        let session = model.recording?.session
        let saved = session?.justCaptured(at: model.elapsed) == true
        return Button {
            Task { await model.takeScreenshot() }
        } label: {
            Label(saved ? "\(session?.shotNoun ?? "") \(session?.shots.count ?? 0) saved"
                        : "\(inPerson ? "Take photo" : "Screenshot")  \(shortcuts.label(.screenshot))",
                  systemImage: saved ? "checkmark.circle.fill" : Icon.shot(inPerson: inPerson))
                .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .disabled(saved)
    }

    @ViewBuilder private var checklist: some View {
        let questions = model.recording?.session.questions ?? []
        VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Text("Questions").font(.headline)
                Spacer()
                if questions.contains(where: { $0.asked != nil }) {
                    Text("\(questions.filter { $0.asked != nil }.count) of \(questions.count) asked")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else if !model.questionLists.isEmpty && model.canSwapQuestions {
                    Picker("Question list", selection: Binding(
                        get: { questions.isEmpty ? "" : model.questionList },
                        set: { model.useQuestions($0) })) {
                        Text("None").tag("")
                        ForEach(model.questionLists, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            QuestionRows(questions: questions, toggle: model.toggleAsked,
                         edit: model.rewordQuestion, add: model.addQuestion)
                .id(model.recordingID)
        }
        .panel()
    }

    /// What has been captured so far, newest first.
    @ViewBuilder private var shots: some View {
        if let meeting = model.recording, !meeting.session.shots.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: Space.s) {
                    ForEach(meeting.session.shots.reversed(), id: \.index) { shot in
                        if let image = ShotView.load(meeting.folder.appendingPathComponent(shot.file)) {
                            Image(nsImage: image).resizable().scaledToFit().frame(height: 72).hairline()
                                .accessibilityLabel("\(meeting.session.shotNoun) \(shot.index)")
                        }
                    }
                }
            }
        }
    }

    private func meter(_ label: String, _ level: Float, _ color: Color) -> some View {
        let value = CGFloat(min(1, max(0, level.squareRoot())))
        return HStack(spacing: Space.m) {
            Text(label).font(.caption.weight(.semibold)).frame(width: 46, alignment: .leading)
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.edge)
                    Rectangle().fill(color).frame(width: bar.size.width * value)
                }
            }
            .frame(height: 4)
        }
        .accessibilityElement()
        .accessibilityLabel("\(label) level")
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

struct MeetingRow: View {
    let meeting: Meeting
    let busy: Bool
    var progress: TranscriptionProgress?
    let live: Bool
    let match: String?

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(meeting.session.title).fontWeight(.medium).lineLimit(1)
                // While transcribing, the date makes way for how it is going.
                Text(busy && !live ? activity : "\(meeting.session.date.formatted(date: .abbreviated, time: .shortened)) · \(state)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                if let match { Text(match).font(.caption).lineLimit(2) }
            }
            Spacer(minLength: 0)
            status
        }
        .padding(.vertical, Space.xs)
    }

    @ViewBuilder private var status: some View {
        if live {
            Dot(color: Theme.record)
        } else if busy {
            ProgressView().controlSize(.small)
        } else if meeting.session.problem != nil {
            Image(systemName: Icon.warning).foregroundStyle(Theme.warning)
        }
    }

    private var activity: String {
        guard let progress, progress.meetingID == meeting.id else { return "Waiting to transcribe" }
        return ["Transcribing", progress.left].compactMap { $0 }.joined(separator: " · ")
    }

    private var state: String {
        if live { return "Recording" }
        if meeting.session.problem != nil { return "Needs attention" }
        return meeting.session.transcribed ? Transcript.stamp(meeting.session.duration) : "Not transcribed"
    }
}

struct MeetingDetail: View {
    @ObservedObject var model: AppModel
    let meeting: Meeting
    @State private var confirmDelete = false
    @State private var confirmRedo = false
    @State private var editing: Utterance?
    @State private var draft = ""
    @State private var jump: String?
    @State private var tab = Tab.transcript

    private enum Tab: String, CaseIterable { case transcript = "Transcript", summary = "Summary", decomp = "Decomp" }

    private var busy: Bool { model.queued.contains(meeting.id) }
    private var live: Bool { model.recordingID == meeting.id }

    var body: some View {
        GeometryReader { space in
            let wide = space.size.width >= Metric.wide
            VStack(spacing: Metric.gap) {
                actions
                HStack(alignment: .top, spacing: Metric.gap) {
                    reader(wide: wide)
                    if wide && hasSide { inspector }
                }
            }
            .padding([.horizontal, .bottom], Metric.gap)
        }
        .onDisappear { model.player.stop() }
        .confirmationDialog("Transcribe again? Corrections to the text are replaced, and the summary and decomp are removed if the transcript changes.", isPresented: $confirmRedo) {
            Button("Transcribe again", role: .destructive) { model.transcribe(meeting.id) }
        }
        .confirmationDialog("Move this meeting to the Trash?", isPresented: $confirmDelete) {
            Button("Move to Trash", role: .destructive) { model.delete(meeting.id) }
        }
    }

    private var hasSide: Bool { !meeting.session.shots.isEmpty || meeting.session.speakerIDs.contains { $0 != "You" } }

    /// The tabs and what you can do with the whole meeting.
    private var actions: some View {
        HStack(spacing: Space.s) {
            Picker("Show", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: Space.s)
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Transcript.markdown(meeting.session), forType: .string)
            }
            .help("Copy the transcript")
            Button("Export…") { model.export(meeting.id) }
            Menu("More") {
                Button("Open as page") {
                    NSWorkspace.shared.open(meeting.folder.appendingPathComponent("transcript.html"))
                }
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([meeting.folder.appendingPathComponent("transcript.md")])
                }
            }
            .fixedSize()
            Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash").iconTarget() }
                .buttonStyle(.borderless)
                .disabled(live || busy)
                .help("Move to Trash")
                .accessibilityLabel("Move to Trash")
        }
    }

    /// The card you read in: the name and who spoke when stay put, the chosen tab scrolls.
    private func reader(wide: Bool) -> some View {
        ScrollViewReader { page in
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Space.m) {
                    header
                    SpeakerTimeline(session: meeting.session) { show($0) }
                }
                .padding([.horizontal, .top], Space.xl)
                .padding(.bottom, Space.m)
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Space.l) {
                        status
                        switch tab {
                        case .transcript: transcript(wide: wide)
                        case .summary: summary
                        case .decomp: decomp
                        }
                    }
                    .frame(maxWidth: Metric.column, alignment: .leading)
                    .padding(Space.xl)
                    .frame(maxWidth: .infinity)
                }
                .id(tab)   // each tab starts at its top
            }
            .background(Theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: Metric.card))
            .task(id: jump) {
                guard let target = jump else { return }
                // Give the transcript tab a moment to appear before scrolling in it.
                try? await Task.sleep(for: .milliseconds(60))
                withAnimation { page.scrollTo(target, anchor: .center) }
                jump = nil
            }
        }
    }

    @ViewBuilder private var status: some View {
        if busy { transcribing }
        if let problem = meeting.session.problem { Notice(text: problem, kind: .warning) }
        if model.summarizing.contains(meeting.id) {
            HStack(spacing: Space.s) {
                ProgressView().controlSize(.small)
                Notice(text: "Working on this Mac. This can take a minute or two…")
            }
        }
        if AudioStore.exists(meeting.folder) && !live {
            if meeting.session.transcribed && meeting.session.problem == nil {
                if tab == .transcript {
                    DisclosureGroup("Wrong speakers or language?") { transcription.padding(.top, Space.s) }
                        .foregroundStyle(.secondary)
                }
            } else if !busy {
                transcription
            }
        }
    }

    /// Every step that will run, ticked off as it really finishes.
    private var transcribing: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let progress = model.progress, progress.meetingID == meeting.id {
                let current = progress.steps.firstIndex(of: progress.current) ?? 0
                ForEach(Array(progress.steps.enumerated()), id: \.element) { index, step in
                    HStack(spacing: Space.s) {
                        Group {
                            if index < current {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                            } else if index == current {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "circle").foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: Space.l, height: Space.l)
                        Text(step.title(inPerson: meeting.session.isInPerson))
                            .foregroundStyle(index == current ? Color.primary : Color.secondary)
                        if index == current, let left = progress.left {
                            Text(left).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(index < current ? "Done" : index == current ? "In progress" : "Not started")
                }
            } else {
                HStack(spacing: Space.s) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for the meeting ahead of it to finish…")
                }
            }
            Notice(text: "You can read other meetings or record a new one meanwhile.")
        }
    }

    @ViewBuilder private func transcript(wide: Bool) -> some View {
        if !wide { speakers }
        notAsked
        ForEach(Transcript.timeline(meeting.session)) { item in
            switch item {
            case .said(let u):
                line(u)
            case .shot(let shot):
                if wide {
                    // The picture is in the side column; this marks where it was taken.
                    Button { open(shot) } label: { Label(label(shot), systemImage: Icon.shot(inPerson: meeting.session.isInPerson)) }
                        .buttonStyle(.link)
                        .font(.caption.monospacedDigit())
                        .padding(.leading, Metric.gutter + Space.m)
                        .help("Open full size")
                } else {
                    ShotView(url: url(shot), label: label(shot), icon: Icon.shot(inPerson: meeting.session.isInPerson))
                }
            case .asked(let q):
                Label("\(Transcript.stamp(q.asked ?? 0))  \(q.text)", systemImage: "questionmark.circle")
                    .font(.headline)
            }
        }
    }

    private var inspector: some View {
        ScrollView {
            VStack(spacing: Metric.gap) {
                speakers
                if !meeting.session.shots.isEmpty {
                    VStack(alignment: .leading, spacing: Space.m) {
                        Text("\(meeting.session.shotNoun)s").font(.headline)
                        ForEach(meeting.session.shots, id: \.index) { shot in
                            ShotView(url: url(shot), label: label(shot), icon: Icon.shot(inPerson: meeting.session.isInPerson))
                        }
                    }
                    .panel(padding: Space.m)
                }
            }
        }
        .frame(width: Metric.inspector)
    }

    private func url(_ shot: Shot) -> URL { meeting.folder.appendingPathComponent(shot.file) }
    private func open(_ shot: Shot) { NSWorkspace.shared.open(url(shot)) }
    private func label(_ shot: Shot) -> String {
        "\(meeting.session.shotNoun) \(shot.index) at \(Transcript.stamp(shot.time))"
    }

    @ViewBuilder private var notAsked: some View {
        let skipped = (meeting.session.questions ?? []).filter { $0.asked == nil }
        if !skipped.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Not asked").font(.headline)
                ForEach(Array(skipped.enumerated()), id: \.offset) { Text("• \($0.element.text)") }
            }
            .textSelection(.enabled)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            TextField("Meeting name", text: Binding(
                get: { model.meeting(meeting.id)?.session.title ?? "" },
                set: { value in model.update(meeting.id) { $0.title = value } }))
                .textFieldStyle(.plain)
                .font(.title.weight(.bold))
            Text(facts).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private var facts: String {
        let session = meeting.session
        var parts = [session.date.formatted(date: .abbreviated, time: .shortened)]
        if session.duration > 0 { parts.append(Transcript.stamp(session.duration)) }
        let people = session.speakerIDs.count
        if people > 0 { parts.append(people == 1 ? "1 speaker" : "\(people) speakers") }
        return parts.joined(separator: "  ·  ")
    }

    private var transcription: some View {
        HStack {
            Picker(meeting.session.isInPerson ? "People in room" : "Others on call", selection: Binding(
                get: { meeting.session.otherSpeakers },
                set: { value in model.update(meeting.id) { $0.otherSpeakers = value } })) {
                Text("Auto-detect").tag(0)
                ForEach(1...10, id: \.self) { Text("\($0)").tag($0) }
            }
            .fixedSize()
            Picker("Language", selection: Binding(
                get: { meeting.session.multilingual == true },
                set: { value in model.update(meeting.id) { $0.multilingual = value } })) {
                Text("English").tag(false)
                Text("Other").tag(true)
            }
            .fixedSize()
            Button(meeting.session.transcribed ? "Transcribe again" : "Transcribe") {
                if meeting.session.edited == true || meeting.session.summary != nil || meeting.session.decomp != nil { confirmRedo = true } else { model.transcribe(meeting.id) }
            }
            if meeting.session.deleteAudio == true {
                Notice(text: "Audio is deleted after transcribing.")
            }
        }
        .disabled(busy)
    }

    private var cannotSummarize: Bool {
        model.summarizing.contains(meeting.id) || busy || live || meeting.session.utterances.isEmpty
    }

    @ViewBuilder private var decomp: some View {
        if let text = meeting.session.decomp {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(Array(Transcript.blocks(text).enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .heading(let t): Text(t).font(.headline).padding(.top, Space.s)
                    case .bullet(let t): cited(t, bullet: true)
                    case .paragraph(let t): cited(t, bullet: false)
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Run decomp again") { Task { await model.summarize(meeting.id, as: .decomp) } }
                .disabled(cannotSummarize)
        } else {
            Text("Pull out pain points, user stories, open questions and action items.")
                .foregroundStyle(.secondary)
            Button("Decomp") { Task { await model.summarize(meeting.id, as: .decomp) } }
                .buttonStyle(.borderedProminent)
                .disabled(cannotSummarize)
        }
    }

    /// A decomp line, with a button for each moment it came from.
    private func cited(_ line: String, bullet: Bool) -> some View {
        let parts = Transcript.citations(line)
        let criterion = parts.text.hasPrefix("Accepts when")
        return HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            if bullet { Text(criterion ? "◦" : "•") }
            Text(parts.text).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(Set(parts.times)).sorted(), id: \.self) { time in
                if let u = Transcript.utterance(at: time, in: meeting.session) {
                    Button(Transcript.stamp(u.start)) { show(u) }
                        .buttonStyle(.link)
                        .font(.caption.monospacedDigit())
                        .help("\(meeting.session.name(u.speaker)): \(u.text)")
                }
            }
        }
        .padding(.leading, criterion ? Space.xl : 0)
    }

    /// Scrolls to the line, and plays it if the audio was kept.
    private func show(_ u: Utterance) {
        tab = .transcript
        jump = Transcript.Item.said(u).id
        if AudioStore.exists(meeting.folder) && !live && !busy {
            if model.player.start != u.start || model.player.meetingID != meeting.id {
                model.player.toggle(meetingID: meeting.id, folder: meeting.folder, from: u.start, to: u.end)
            }
        }
    }

    @ViewBuilder private var summary: some View {
        if let text = meeting.session.summary {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(Array(Transcript.blocks(text).enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .heading(let t): Text(t).font(.headline).padding(.top, Space.xs)
                    case .bullet(let t): HStack(alignment: .firstTextBaseline, spacing: Space.s) { Text("•"); Text(t) }
                    case .paragraph(let t): Text(t)
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Summarize again") { Task { await model.summarize(meeting.id) } }
                .disabled(cannotSummarize)
        } else {
            Text("Write up the summary, decisions, action items and open questions.")
                .foregroundStyle(.secondary)
            Button("Summarize") { Task { await model.summarize(meeting.id) } }
                .buttonStyle(.borderedProminent)
                .disabled(cannotSummarize)
        }
    }

    private func line(_ u: Utterance) -> some View {
        let query = model.search.trimmingCharacters(in: .whitespaces)
        let matched = !query.isEmpty && u.text.localizedCaseInsensitiveContains(query)
        let name = meeting.session.name(u.speaker)
        return HStack(alignment: .firstTextBaseline, spacing: Space.m) {
        Text(Transcript.stamp(u.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            .frame(width: Metric.gutter, alignment: .leading)
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.s) {
                Dot(color: Theme.speaker(u.speaker))
                Text(name).font(.body.weight(.semibold))
                if AudioStore.exists(meeting.folder) && !live && !busy {
                    PlayButton(player: model.player, meeting: meeting, line: u)
                }
                Menu {
                    Button("Edit text") { editing = u; draft = u.text }
                    Menu("Move to speaker") {
                        ForEach(Array(Set(meeting.session.speakerIDs + ["You"])).sorted(), id: \.self) { id in
                            Button(meeting.session.name(id)) { model.edit(meeting.id, u) { $0.speaker = id } }
                                .disabled(id == u.speaker)
                        }
                        Button("New speaker") {
                            let id = meeting.session.nextSpeakerID
                            model.edit(meeting.id, u) { $0.speaker = id }
                        }
                    }
                } label: { Image(systemName: "ellipsis").iconTarget() }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(busy || live)
                    .help("Edit this line")
                    .accessibilityLabel("Line options")
            }
            if editing == u {
                TextField("Line", text: $draft, axis: .vertical)
                    .onSubmit { save(u) }
                    .onExitCommand { editing = nil }
                HStack {
                    Button("Save") { save(u) }
                    Button("Cancel") { editing = nil }
                }
                .controlSize(.small)
            } else {
                Text(u.text).font(.body).lineSpacing(4).textSelection(.enabled)
                    .background(matched ? Color.yellow.opacity(0.3) : Color.clear)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func save(_ u: Utterance) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty && text != u.text { model.edit(meeting.id, u) { $0.text = text } }
        editing = nil
    }

    @ViewBuilder private var speakers: some View {
        // By number, so the boxes stay put when a line moves to another speaker.
        let others = meeting.session.speakerIDs.filter { $0 != "You" }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Name the speakers").font(.headline)
                ForEach(others, id: \.self) { id in
                    HStack(spacing: Space.s) {
                        Dot(color: Theme.speaker(id))
                        TextField(id, text: Binding(
                            get: { model.meeting(meeting.id)?.session.names[id] ?? "" },
                            set: { value in model.update(meeting.id) { $0.names[id] = value } }))
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Name for \(id)")
                    }
                }
            }
            .panel(padding: Space.m)
        }
    }
}

/// Who spoke when: a row for each speaker. Click a row to jump to what they said there.
struct SpeakerTimeline: View {
    let session: Session
    let show: (Utterance) -> Void
    private let nameWidth: CGFloat = 76

    var body: some View {
        let lanes = session.lanes()
        if !lanes.isEmpty {
            // Many speakers scroll, so the transcript keeps its room.
            if lanes.count > 5 {
                ScrollView { rows(lanes) }.frame(height: 100)
            } else {
                rows(lanes)
            }
        }
    }

    private func rows(_ lanes: [(speaker: String, spans: [ClosedRange<Double>], share: Double)]) -> some View {
        VStack(spacing: Space.xs) {
            ForEach(lanes, id: \.speaker) { lane in
                HStack(spacing: Space.s) {
                    Text(session.name(lane.speaker))
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.speaker(lane.speaker))
                        .lineLimit(1).frame(width: nameWidth, alignment: .leading)
                    track(lane.speaker, lane.spans)
                    Text(lane.share.formatted(.percent.precision(.fractionLength(0))))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
                .accessibilityElement()
                .accessibilityLabel("\(session.name(lane.speaker)) spoke \(Int((lane.share * 100).rounded())) percent")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { if let u = session.line(by: lane.speaker, near: 0) { show(u) } }
            }
            if !session.shots.isEmpty {
                HStack(spacing: Space.s) {
                    Color.clear.frame(width: nameWidth, height: 1)
                    GeometryReader { bar in
                        ForEach(session.shots, id: \.index) { shot in
                            Image(systemName: Icon.shot(inPerson: session.isInPerson))
                                .font(.caption2).foregroundStyle(.secondary)
                                .position(x: bar.size.width * min(1, max(0, shot.time / session.timelineLength)), y: 6)
                        }
                    }
                    .frame(height: 12)
                    Color.clear.frame(width: 34, height: 1)
                }
                .accessibilityHidden(true)
            }
        }
    }

    private func track(_ speaker: String, _ spans: [ClosedRange<Double>]) -> some View {
        GeometryReader { bar in
            Canvas { context, size in
                context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3), with: .color(Theme.canvas))
                for span in spans {
                    let x = size.width * span.lowerBound
                    // At least 2 points, so a short remark still shows.
                    let width = max(2, size.width * (span.upperBound - span.lowerBound))
                    context.fill(Path(roundedRect: CGRect(x: min(x, size.width - width), y: 0, width: width, height: size.height),
                                      cornerRadius: 2), with: .color(Theme.speaker(speaker)))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { point in
                let time = session.timelineLength * point.x / max(1, bar.size.width)
                if let u = session.line(by: speaker, near: time) { show(u) }
            }
            .help("Click to jump to what \(session.name(speaker)) said")
        }
        .frame(height: 10)
    }
}

struct PlayButton: View {
    @ObservedObject var player: Player
    let meeting: Meeting
    let line: Utterance

    var body: some View {
        let playing = player.meetingID == meeting.id && player.start == line.start
        Button {
            player.toggle(meetingID: meeting.id, folder: meeting.folder, from: line.start, to: line.end)
        } label: { Image(systemName: playing ? "stop.circle.fill" : "play.circle").iconTarget() }
            .buttonStyle(.borderless)
            .help(playing ? "Stop" : "Hear this line")
            .accessibilityLabel(playing ? "Stop" : "Play")
    }
}

struct ShotView: View {
    let url: URL
    let label: String
    let icon: String
    @MainActor private static let cache = NSCache<NSURL, NSImage>()

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label(label, systemImage: icon).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if let image = Self.load(url) {
                Button { NSWorkspace.shared.open(url) } label: {
                    Image(nsImage: image).resizable().scaledToFit().hairline()
                }
                .buttonStyle(.plain)
                .help("Open full size")
                .accessibilityLabel("Open \(label) full size")
            }
        }
    }

    @MainActor static func load(_ url: URL) -> NSImage? {
        if let hit = Self.cache.object(forKey: url as NSURL) { return hit }
        guard let image = NSImage(contentsOf: url) else { return nil }
        Self.cache.setObject(image, forKey: url as NSURL)
        return image
    }
}

extension NSScreen {
    var number: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

struct CameraPicker: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Picker("Camera", selection: $model.cameraID) {
            if model.cameras.isEmpty { Text("None found").tag("") }
            ForEach(model.cameras, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
        }
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
