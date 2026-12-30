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
                            MeetingRow(meeting: meeting, busy: model.queued.contains(meeting.id),
                                       live: model.recordingID == meeting.id,
                                       match: model.search.isEmpty ? nil : meeting.session.match(model.search.trimmingCharacters(in: .whitespaces)))
                                .tag(meeting.id)
                        }
                    }
                }
                SettingsLink { Label("Keyboard shortcuts…", systemImage: "keyboard") }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .padding(Space.m)
            }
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
            Text("New recording").font(.title2.weight(.semibold))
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
                if !model.inPerson {
                    Notice(text: "Audio comes only from that window's app, including its other tabs.")
                }
                if model.microphoneMissing {
                    Notice(text: "Your chosen mic isn't connected, so the system default will be used.", kind: .warning)
                }
                if model.builtInMicIsOff { Notice(text: AppModel.lidAdvice, kind: .warning) }
                Divider()
                Toggle("Delete audio after transcribing", isOn: $model.deleteAudio)
                Toggle("Everyone present agrees to be recorded", isOn: $model.consent)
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
            Button {
                Task { await model.takeScreenshot() }
            } label: {
                Label("\(inPerson ? "Take photo" : "Screenshot")  \(shortcuts.label(.screenshot))", systemImage: Icon.shot(inPerson: inPerson))
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            Button {
                Task { await model.stop() }
            } label: {
                Label("Stop and transcribe", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.record)
            .controlSize(.large)
            .disabled(model.working)
            shots
        }
    }

    @ViewBuilder private var checklist: some View {
        let questions = model.recording?.session.questions ?? []
        if !model.questionLists.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack {
                    Text("Questions").font(.headline)
                    Spacer()
                    if questions.contains(where: { $0.asked != nil }) {
                        Text("\(questions.filter { $0.asked != nil }.count) of \(questions.count) asked")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    } else {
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
                ForEach(Array(questions.enumerated()), id: \.offset) { index, question in
                    Button { model.toggleAsked(index) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                            Image(systemName: question.asked == nil ? "circle" : "checkmark.circle.fill")
                            Text(question.text)
                                .foregroundStyle(question.asked == nil ? Color.primary : Color.secondary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(question.asked == nil ? "Mark as asked" : "Clear the mark")
                }
            }
            .panel()
        }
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
    let live: Bool
    let match: String?

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(meeting.session.title).fontWeight(.medium).lineLimit(1)
                Text("\(meeting.session.date.formatted(date: .abbreviated, time: .shortened)) · \(state)")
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

    private var state: String {
        if live { return "Recording" }
        if busy { return "Transcribing" }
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

    private var busy: Bool { model.queued.contains(meeting.id) }
    private var live: Bool { model.recordingID == meeting.id }

    var body: some View {
        ScrollViewReader { page in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.l) {
                header
                if busy {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(model.status.isEmpty ? "Waiting…" : model.status)
                    }
                }
                if let problem = meeting.session.problem { Notice(text: problem, kind: .warning) }
                summary
                decomp
                speakers
                notAsked
                ForEach(Transcript.timeline(meeting.session)) { item in
                    switch item {
                    case .said(let u):
                        line(u)
                    case .shot(let shot):
                        ShotView(url: meeting.folder.appendingPathComponent(shot.file),
                                 label: "\(meeting.session.shotNoun) \(shot.index) at \(Transcript.stamp(shot.time))",
                                 icon: Icon.shot(inPerson: meeting.session.isInPerson))
                    case .asked(let q):
                        Label("\(Transcript.stamp(q.asked ?? 0))  \(q.text)", systemImage: "questionmark.circle")
                            .font(.headline)
                    }
                }
            }
            .frame(maxWidth: Metric.column, alignment: .leading)
            .padding(Space.xxl)
            .frame(maxWidth: .infinity)
        }
        .onChange(of: jump) {
            guard let target = jump else { return }
            withAnimation { page.scrollTo(target, anchor: .center) }
            jump = nil
        }
        }
        .onDisappear { model.player.stop() }
        .confirmationDialog("Transcribe again? Corrections to the text are replaced, and the summary and decomp are removed if the transcript changes.", isPresented: $confirmRedo) {
            Button("Transcribe again", role: .destructive) { model.transcribe(meeting.id) }
        }
        .confirmationDialog("Move this meeting to the Trash?", isPresented: $confirmDelete) {
            Button("Move to Trash", role: .destructive) { model.delete(meeting.id) }
        }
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
        let session = meeting.session
        return VStack(alignment: .leading, spacing: Space.m) {
            TextField("Meeting name", text: Binding(
                get: { model.meeting(meeting.id)?.session.title ?? "" },
                set: { value in model.update(meeting.id) { $0.title = value } }))
                .textFieldStyle(.plain)
                .font(.title.weight(.semibold))
            Text(facts).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            HStack(spacing: Space.s) {
                if !session.utterances.isEmpty { summarizeButton; decompButton }
                Button("Copy transcript") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Transcript.markdown(meeting.session), forType: .string)
                }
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
                Spacer()
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash").iconTarget() }
                    .buttonStyle(.borderless)
                    .disabled(live || busy)
                    .help("Move to Trash")
                    .accessibilityLabel("Move to Trash")
            }
            .padding(.top, Space.xs)
            if AudioStore.exists(meeting.folder) && !live {
                if session.transcribed && session.problem == nil {
                    DisclosureGroup("Wrong speakers or language?") { transcription.padding(.top, Space.s) }
                        .foregroundStyle(.secondary)
                } else {
                    transcription
                }
            }
            Divider().padding(.top, Space.s)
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

    private var summarizeButton: some View {
        let working = model.summarizing.contains(meeting.id)
        return Button {
            Task { await model.summarize(meeting.id) }
        } label: {
            Text("Summarize")
        }
        .disabled(working || busy || live)
    }

    private var decompButton: some View {
        Button {
            Task { await model.summarize(meeting.id, as: .decomp) }
        } label: {
            Text("Decomp")
        }
        .disabled(model.summarizing.contains(meeting.id) || busy || live)
        .help("Pull out pain points, user stories, questions and actions")
    }

    @ViewBuilder private var decomp: some View {
        if let text = meeting.session.decomp {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Decomp").font(.title3.weight(.semibold))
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
            Divider()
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
        jump = Transcript.Item.said(u).id
        if AudioStore.exists(meeting.folder) && !live && !busy {
            if model.player.start != u.start || model.player.meetingID != meeting.id {
                model.player.toggle(meetingID: meeting.id, folder: meeting.folder, from: u.start, to: u.end)
            }
        }
    }

    @ViewBuilder private var summary: some View {
        if model.summarizing.contains(meeting.id) {
            HStack(spacing: Space.s) {
                ProgressView().controlSize(.small)
                Notice(text: "Working on this Mac. This can take a minute or two…")
            }
        }
        if let text = meeting.session.summary {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Summary").font(.title3.weight(.semibold))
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
            Divider()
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
                        Text(id).frame(width: 80, alignment: .leading)
                        TextField("Name", text: Binding(
                            get: { model.meeting(meeting.id)?.session.names[id] ?? "" },
                            set: { value in model.update(meeting.id) { $0.names[id] = value } }))
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }
            .panel()
        }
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
                Image(nsImage: image).resizable().scaledToFit()
                    .hairline()
                    .onTapGesture { NSWorkspace.shared.open(url) }
                    .help("Open full size")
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
