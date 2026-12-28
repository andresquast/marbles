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
            .background(Theme.paper)
        }
        .tint(Theme.cobalt)
        // Kept here so the window list stays fresh for the record shortcut on every screen.
        .task(id: model.inPerson) { await model.refreshSources() }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)
            .merge(with: NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification))
            .receive(on: RunLoop.main)) { _ in
            Task { await model.refreshSources() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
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
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(PillButton(color: recording ? Theme.cherry : Theme.cobalt, filled: true))
    }

    private var banner: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: Icon.warning).foregroundStyle(Theme.amber)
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
        .card(padding: Space.m)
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
            HStack(spacing: Space.l) {
                Marble(size: 52, swirl: true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Ready when you are").display(.title)
                    Text("Recorded and transcribed on this Mac.").foregroundStyle(.secondary)
                }
            }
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
            .card(padding: Space.l)
        }
    }

    private var startBar: some View {
        VStack(spacing: Space.s) {
            Button {
                Task { await model.start() }
            } label: {
                Label("Start recording", systemImage: "record.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButton(color: Theme.cherry, filled: true, large: true))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var inPerson: Bool { model.recording?.session.isInPerson ?? false }

    var body: some View {
        Stage {
            VStack(spacing: Space.s) {
                Marble(color: Theme.cherry, size: 76)
                    .scaleEffect(pulse ? 1.08 : 1)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 1).repeatForever(autoreverses: true), value: pulse)
                    .onAppear { pulse = !reduceMotion }
                Text(Transcript.stamp(model.elapsed))
                    .font(.system(size: 52, weight: .bold, design: .rounded).monospacedDigit())
                Text("Recording \(model.recording?.session.title ?? "")")
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: Space.m) {
                if inPerson {
                    meter("Room", model.youLevel, Theme.cobalt)
                    CameraPreview(session: model.camera.session)
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .hairline()
                    CameraPicker(model: model)
                        .onChange(of: model.cameraID) { Task { await model.startCamera() } }
                } else {
                    meter("You", model.youLevel, Theme.cobalt)
                    meter("Others", model.othersLevel, Theme.amber)
                }
                if !model.silenceWarning.isEmpty { Notice(text: model.silenceWarning, kind: .warning) }
            }
            .card()
            Button {
                Task { await model.takeScreenshot() }
            } label: {
                Label("\(inPerson ? "Take photo" : "Screenshot")  \(shortcuts.label(.screenshot))", systemImage: Icon.shot(inPerson: inPerson))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButton(large: true))
            Button {
                Task { await model.stop() }
            } label: {
                Label("Stop and transcribe", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButton(color: Theme.cherry, filled: true, large: true))
            .disabled(model.working)
            shots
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
                    Capsule().fill(color.opacity(0.15))
                    Capsule().fill(color.gradient).frame(width: max(10, bar.size.width * value))
                }
            }
            .frame(height: 10)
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
            status.frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(meeting.session.title).font(.system(.body, design: .rounded, weight: .semibold)).lineLimit(1)
                Text("\(meeting.session.date.formatted(date: .abbreviated, time: .shortened)) · \(state)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                if let match { Text(match).font(.caption).lineLimit(2) }
            }
        }
        .padding(.vertical, Space.xs)
    }

    @ViewBuilder private var status: some View {
        if live {
            Marble(color: Theme.cherry, size: 18)
        } else if busy {
            ProgressView().controlSize(.small)
        } else if meeting.session.problem != nil {
            Image(systemName: Icon.warning).foregroundStyle(Theme.amber)
        } else {
            Marble(size: 18, swirl: true)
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

    private var busy: Bool { model.queued.contains(meeting.id) }
    private var live: Bool { model.recordingID == meeting.id }

    var body: some View {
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
                speakers
                ForEach(Transcript.timeline(meeting.session)) { item in
                    switch item {
                    case .said(let u):
                        line(u)
                    case .shot(let shot):
                        ShotView(url: meeting.folder.appendingPathComponent(shot.file),
                                 label: "\(meeting.session.shotNoun) \(shot.index) at \(Transcript.stamp(shot.time))",
                                 icon: Icon.shot(inPerson: meeting.session.isInPerson))
                    }
                }
            }
            .frame(maxWidth: Metric.column, alignment: .leading)
            .padding(Space.xxl)
            .frame(maxWidth: .infinity)
        }
        .onDisappear { model.player.stop() }
        .confirmationDialog("Transcribe again? Corrections to the text are replaced, and the summary is removed if the transcript changes.", isPresented: $confirmRedo) {
            Button("Transcribe again", role: .destructive) { model.transcribe(meeting.id) }
        }
        .confirmationDialog("Move this meeting to the Trash?", isPresented: $confirmDelete) {
            Button("Move to Trash", role: .destructive) { model.delete(meeting.id) }
        }
    }

    private var header: some View {
        let session = meeting.session
        return VStack(alignment: .leading, spacing: Space.m) {
            TextField("Meeting name", text: Binding(
                get: { model.meeting(meeting.id)?.session.title ?? "" },
                set: { value in model.update(meeting.id) { $0.title = value } }))
                .textFieldStyle(.plain)
                .display(.largeTitle)
            HStack(spacing: Space.s) {
                Chip(text: session.date.formatted(date: .abbreviated, time: .shortened), icon: "calendar")
                if session.duration > 0 { Chip(text: Transcript.stamp(session.duration), icon: "clock") }
                if !session.speakerIDs.isEmpty {
                    Chip(text: "\(session.speakerIDs.count) speaking", icon: session.isInPerson ? Icon.inPerson : Icon.call)
                }
            }
            HStack(spacing: Space.s) {
                if !session.utterances.isEmpty { summarizeButton }
                Button("Copy transcript") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Transcript.markdown(meeting.session), forType: .string)
                }
                .buttonStyle(PillButton())
                Button("Export…") { model.export(meeting.id) }.buttonStyle(PillButton())
                Menu("More") {
                    Button("Open as page") {
                        NSWorkspace.shared.open(meeting.folder.appendingPathComponent("transcript.html"))
                    }
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([meeting.folder.appendingPathComponent("transcript.md")])
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Spacer()
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash").iconTarget() }
                    .buttonStyle(.borderless)
                    .disabled(live || busy)
                    .help("Move to Trash")
                    .accessibilityLabel("Move to Trash")
            }
            if AudioStore.exists(meeting.folder) && !live {
                if session.transcribed && session.problem == nil {
                    DisclosureGroup("Wrong speakers or language?") { transcription.padding(.top, Space.s) }
                        .foregroundStyle(.secondary)
                } else {
                    transcription
                }
            }
        }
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
                if meeting.session.edited == true || meeting.session.summary != nil { confirmRedo = true } else { model.transcribe(meeting.id) }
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
            Label(meeting.session.summary == nil ? "Summarize" : "Summarize again", systemImage: "sparkles")
        }
        .buttonStyle(PillButton(filled: meeting.session.summary == nil))
        .disabled(working || busy || live)
    }

    @ViewBuilder private var summary: some View {
        if model.summarizing.contains(meeting.id) {
            HStack(spacing: Space.s) {
                ProgressView().controlSize(.small)
                Notice(text: "Summarizing on this Mac…")
            }
        }
        if let text = meeting.session.summary {
            VStack(alignment: .leading, spacing: Space.s) {
                Label("Summary", systemImage: "sparkles").display(.title3).foregroundStyle(Theme.cobalt)
                ForEach(Array(Transcript.blocks(text).enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .heading(let t): Text(t).font(.headline).padding(.top, Space.xs)
                    case .bullet(let t): HStack(alignment: .firstTextBaseline, spacing: Space.s) { Text("•"); Text(t) }
                    case .paragraph(let t): Text(t)
                    }
                }
            }
            .textSelection(.enabled)
            .card()
        }
    }

    private func line(_ u: Utterance) -> some View {
        let query = model.search.trimmingCharacters(in: .whitespaces)
        let matched = !query.isEmpty && u.text.localizedCaseInsensitiveContains(query)
        let name = meeting.session.name(u.speaker)
        let number = u.speaker.split(separator: " ").last.map(String.init) ?? ""
        return HStack(alignment: .top, spacing: Space.m) {
        Marble(color: Theme.speaker(u.speaker), size: 32, letter: name == u.speaker && u.speaker != "You" ? number : String(name.prefix(1)).uppercased())
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.s) {
                Text(name).font(.system(.body, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.speaker(u.speaker))
                Text(Transcript.stamp(u.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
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
                Text(u.text).font(.title3).lineSpacing(3).textSelection(.enabled)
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
                Text("Name the speakers").display(.title3)
                ForEach(others, id: \.self) { id in
                    HStack(spacing: Space.s) {
                        Marble(color: Theme.speaker(id), size: 18)
                        Text(id).frame(width: 80, alignment: .leading)
                        TextField("Name", text: Binding(
                            get: { model.meeting(meeting.id)?.session.names[id] ?? "" },
                            set: { value in model.update(meeting.id) { $0.names[id] = value } }))
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }
            .card()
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
