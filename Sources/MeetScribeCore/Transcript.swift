import Foundation

public struct Word: Sendable {
    public let text: String
    public let start: Double
    public let end: Double
    public init(text: String, start: Double, end: Double) {
        self.text = text; self.start = start; self.end = end
    }
}

public struct SpeakerSpan: Sendable {
    public let speaker: String
    public let start: Double
    public let end: Double
    public init(speaker: String, start: Double, end: Double) {
        self.speaker = speaker; self.start = start; self.end = end
    }
}

public struct Utterance: Codable, Sendable, Equatable {
    public var speaker: String
    public var start: Double
    public var end: Double
    public var text: String
    public init(speaker: String, start: Double, end: Double, text: String) {
        self.speaker = speaker; self.start = start; self.end = end; self.text = text
    }
}

public struct Shot: Codable, Sendable {
    public var index: Int
    public var time: Double
    public var file: String
    public init(index: Int, time: Double, file: String) {
        self.index = index; self.time = time; self.file = file
    }

    /// Seconds after a capture during which another is ignored, so one moment isn't kept twice.
    public static let cooldown = 5.0
}

/// A question prepared ahead of a meeting. `asked` is the recording time it was marked.
public struct Question: Codable, Sendable, Equatable {
    public var text: String
    public var asked: Double?
    public init(text: String, asked: Double? = nil) { self.text = text; self.asked = asked }

    /// A question as typed, on one line, or nil if there is nothing in it.
    public static func clean(_ typed: String) -> String? {
        let text = typed.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    /// A list file with its nth question reworded. Headings and notes stay as they were.
    public static func rewording(_ markdown: String, at index: Int, to typed: String) -> String {
        guard let text = clean(typed) else { return markdown }
        var seen = -1
        var lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        for i in lines.indices where !list(lines[i]).isEmpty {
            seen += 1
            if seen == index { lines[i] = "- " + text }
        }
        return lines.joined(separator: "\n")
    }

    /// A list file with one more question at the end.
    public static func adding(_ typed: String, to markdown: String) -> String {
        guard let text = clean(typed) else { return markdown }
        let gap = markdown.isEmpty || markdown.hasSuffix("\n") ? "" : "\n"
        return markdown + gap + "- " + text + "\n"
    }

    /// Every "- " line of a question list file. Other lines are headings or notes.
    public static func list(_ markdown: String) -> [Question] {
        markdown.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("- ") else { return nil }
            let text = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : Question(text: text)
        }
    }
}

public struct Session: Codable, Sendable {
    public var title: String
    public var date: Date
    public var shots: [Shot] = []
    public var utterances: [Utterance] = []
    public var names: [String: String] = [:]
    public var otherSpeakers: Int = 0   // 0 = detect automatically
    public var duration: Double = 0
    public var transcribed = false
    public var problem: String?
    public var inPerson: Bool?
    public var deleteAudio: Bool?      // chosen when the meeting was recorded
    public var multilingual: Bool?
    public var pending: Bool?          // queued for transcription; resumed after a quit
    public var edited: Bool?           // the transcript was corrected by hand
    public var summary: String?
    public var decomp: String?         // requirements pulled from a working session
    public var questions: [Question]?  // prepared questions, marked as they are asked
    public var isInPerson: Bool { inPerson == true }

    /// Whether a capture at `time` comes too soon after the last one.
    public func justCaptured(at time: Double) -> Bool {
        shots.last.map { time - $0.time < Shot.cooldown } ?? false
    }
    public var shotNoun: String { isInPerson ? "Photo" : "Screenshot" }
    public init(title: String, date: Date) { self.title = title; self.date = date }

    /// Only the title and date are required, so meetings saved by an older version
    /// still open after new fields are added. Give every new field a default here.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        date = try c.decode(Date.self, forKey: .date)
        shots = try c.decodeIfPresent([Shot].self, forKey: .shots) ?? []
        utterances = try c.decodeIfPresent([Utterance].self, forKey: .utterances) ?? []
        names = try c.decodeIfPresent([String: String].self, forKey: .names) ?? [:]
        otherSpeakers = try c.decodeIfPresent(Int.self, forKey: .otherSpeakers) ?? 0
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        transcribed = try c.decodeIfPresent(Bool.self, forKey: .transcribed) ?? false
        problem = try c.decodeIfPresent(String.self, forKey: .problem)
        inPerson = try c.decodeIfPresent(Bool.self, forKey: .inPerson)
        deleteAudio = try c.decodeIfPresent(Bool.self, forKey: .deleteAudio)
        multilingual = try c.decodeIfPresent(Bool.self, forKey: .multilingual)
        pending = try c.decodeIfPresent(Bool.self, forKey: .pending)
        edited = try c.decodeIfPresent(Bool.self, forKey: .edited)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        decomp = try c.decodeIfPresent(String.self, forKey: .decomp)
        questions = try c.decodeIfPresent([Question].self, forKey: .questions)
    }

    /// Swaps in a new transcription. A typed name follows the voice it was given to,
    /// judged by when that voice spoke, not by its "Speaker N" number.
    /// Returns the names that could not be matched safely.
    @discardableResult
    public mutating func replaceTranscript(_ new: [Utterance]) -> [String] {
        let named = names.filter { $0.key != "You" && !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
        var pairs: [(old: String, new: String, shared: Double)] = []
        for old in named.keys {
            let before = utterances.filter { $0.speaker == old }
            let talk = before.reduce(0) { $0 + $1.end - $1.start }
            for id in Set(new.map(\.speaker)) where id != "You" {
                let shared = new.filter { $0.speaker == id }.reduce(0.0) { total, u in
                    total + before.reduce(0.0) { $0 + max(0, min($1.end, u.end) - max($1.start, u.start)) }
                }
                if shared > talk / 2 { pairs.append((old, id, shared)) }
            }
        }
        var moved = names["You"].map { ["You": $0] } ?? [:]
        var done: Set<String> = []
        for pair in pairs.sorted(by: { ($0.shared, $1.old) > ($1.shared, $0.old) })
        where !done.contains(pair.old) && moved[pair.new] == nil {
            moved[pair.new] = named[pair.old]
            done.insert(pair.old)
        }
        let same = new.map { [$0.speaker, $0.text] } == utterances.map { [$0.speaker, $0.text] }
        names = moved
        utterances = new
        edited = nil
        if !same { summary = nil; decomp = nil }
        return named.filter { !done.contains($0.key) }.map(\.value).sorted()
    }

    /// A speaker id nobody has yet, for moving a line to someone new.
    public var nextSpeakerID: String {
        var n = 1
        while speakerIDs.contains("Speaker \(n)") { n += 1 }
        return "Speaker \(n)"
    }

    /// The first matching title, name or line, or nil.
    public func match(_ query: String) -> String? {
        if title.localizedCaseInsensitiveContains(query) { return title }
        if let u = utterances.first(where: { $0.text.localizedCaseInsensitiveContains(query) }) {
            return "\(name(u.speaker)): \(u.text)"
        }
        if let n = speakerIDs.map(name).first(where: { $0.localizedCaseInsensitiveContains(query) }) { return n }
        return [summary, decomp].compactMap { $0 }.joined(separator: "\n").split(separator: "\n").first { $0.localizedCaseInsensitiveContains(query) }.map(String.init)
    }

    /// Each question with what was said from when it was marked until the next one was.
    public func answers() -> [(question: Question, lines: [Utterance])] {
        let all = questions ?? []
        let times = all.compactMap(\.asked).sorted()
        return all.map { q in
            guard let from = q.asked else { return (q, []) }
            let next = times.first { $0 > from } ?? .infinity
            return (q, utterances.filter { $0.end > from && $0.start < next })
        }
    }

    public func name(_ id: String) -> String {
        let custom = names[id]?.trimmingCharacters(in: .whitespaces) ?? ""
        return custom.isEmpty ? id : custom
    }

    /// Who spoke when, for the timeline: you first, then speakers by number.
    /// Positions are fractions of the meeting, 0 to 1.
    public func lanes() -> [(speaker: String, spans: [ClosedRange<Double>], share: Double)] {
        let length = timelineLength
        guard length > 0 else { return [] }
        let talk = utterances.reduce(0) { $0 + max(0, $1.end - $1.start) }
        let order = speakerIDs.sorted {
            if ($0 == "You") != ($1 == "You") { return $0 == "You" }
            return $0.localizedStandardCompare($1) == .orderedAscending
        }
        return order.map { id in
            let mine = utterances.filter { $0.speaker == id }
            let spans = mine.map { u -> ClosedRange<Double> in
                let from = min(1, max(0, u.start / length))
                return from...min(1, max(from, u.end / length))
            }
            let spoke = mine.reduce(0) { $0 + max(0, $1.end - $1.start) }
            return (id, spans, talk > 0 ? spoke / talk : 0)
        }
    }

    /// The meeting's length, or the last thing in it if the saved length is short or missing.
    public var timelineLength: Double {
        max(duration, utterances.map(\.end).max() ?? 0)
    }

    /// The line a speaker was saying at a time, or their closest one.
    public func line(by speaker: String, near time: Double) -> Utterance? {
        func gap(_ u: Utterance) -> Double { max(u.start - time, time - u.end, 0) }
        return utterances.filter { $0.speaker == speaker }.min { gap($0) < gap($1) }
    }

    public var speakerIDs: [String] {
        var seen: [String] = []
        for u in utterances where !seen.contains(u.speaker) { seen.append(u.speaker) }
        return seen
    }
}

public enum Transcript {
    static let pause = 1.2

    /// Splits a time-ordered word list wherever there is a pause.
    static func phrases(_ words: [Word]) -> [[Word]] {
        var out: [[Word]] = []
        for w in words {
            if let last = out.last?.last, w.start - last.end <= pause {
                out[out.count - 1].append(w)
            } else {
                out.append([w])
            }
        }
        return out
    }

    static func normalized(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// How far apart one word can land on the two tracks and still be the same sound.
    static let echoWindow = 0.4

    /// Without headphones the mic also hears the other people. Drops the mic words that
    /// repeat the meeting audio. It judges word by word, because your own words and
    /// the echo often run together with no pause between them.
    public static func removeEcho(mic: [Word], system: [Word]) -> [Word] {
        var said: [String: [Double]] = [:]
        for w in system { said[normalized(w.text), default: []].append(w.start) }
        let mic = mic.sorted { $0.start < $1.start }
        let heard = mic.map { w in said[normalized(w.text)]?.contains { abs($0 - w.start) < echoWindow } == true }

        // One shared word can be chance ("yeah"). Several close together are an echo.
        var echo = mic.indices.map { i in
            heard[i] && (max(0, i - 4)..<min(mic.count, i + 5))
                .filter { heard[$0] && abs(mic[$0].start - mic[i].start) < 3 }.count >= 3
        }
        // So is a remark of a word or two that was heard in full.
        var first = 0
        for phrase in phrases(mic) {
            let range = first..<first + phrase.count
            if phrase.count <= 2 && range.allSatisfy({ heard[$0] }) {
                for i in range { echo[i] = true }
            }
            first = range.upperBound
        }
        // A word or two misheard in the middle of an echo goes with it.
        var last: Int?
        for i in mic.indices where echo[i] {
            if let last, i - last <= 3, mic[i].start - mic[last].start < 2 {
                for j in last + 1..<i { echo[j] = true }
            }
            last = i
        }
        return mic.indices.filter { !echo[$0] }.map { mic[$0] }
    }

    /// Gives each word the speaker whose span overlaps it most, else the nearest one.
    public static func label(_ words: [Word], with spans: [SpeakerSpan], fallback: String) -> [(String, Word)] {
        var numbers: [String: Int] = [:]
        return words.map { w in
            guard !spans.isEmpty else { return (fallback, w) }
            func score(_ s: SpeakerSpan) -> Double { min(s.end, w.end) - max(s.start, w.start) }
            let best = spans.max { score($0) < score($1) }!
            if numbers[best.speaker] == nil { numbers[best.speaker] = numbers.count + 1 }
            return ("Speaker \(numbers[best.speaker]!)", w)
        }
    }

    /// How long a sentence may run past a screenshot before it is split anyway.
    static let longestWait = 10.0

    /// Builds utterances per speaker, breaking at pauses, and after a screenshot
    /// at the end of the sentence being spoken, so no sentence is cut in two.
    public static func utterances(from labeled: [(String, Word)], shots: [Shot]) -> [Utterance] {
        var result: [Utterance] = []
        for (speaker, items) in Dictionary(grouping: labeled, by: { $0.0 }) {
            var current: Utterance?
            for word in items.map({ $0.1 }).sorted(by: { $0.start < $1.start }) {
                if var u = current,
                   word.start - u.end <= pause,
                   !shots.contains(where: { shot in
                       shot.time > u.start && shot.time <= word.start
                           && (u.text.last.map { ".?!".contains($0) } == true || word.start - shot.time > longestWait)
                   }) {
                    u.text += " " + word.text
                    u.end = word.end
                    current = u
                } else {
                    if let u = current { result.append(u) }
                    current = Utterance(speaker: speaker, start: word.start, end: word.end, text: word.text)
                }
            }
            if let u = current { result.append(u) }
        }
        return result.sorted { ($0.start, $0.speaker) < ($1.start, $1.speaker) }
    }

    public static func stamp(_ t: Double) -> String {
        let s = max(0, Int(t))
        return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    public enum Item: Identifiable {
        case said(Utterance), shot(Shot), asked(Question)
        public var id: String {
            switch self {
            case .said(let u): return "u-\(u.speaker)-\(u.start)"
            case .shot(let s): return "s-\(s.index)-\(s.time)"
            case .asked(let q): return "q-\(q.asked ?? 0)-\(q.text)"
            }
        }
    }

    public static func timeline(_ s: Session) -> [Item] {
        var items: [Item] = []
        var shots = s.shots.sorted { $0.time < $1.time }[...]
        for u in s.utterances {
            while let shot = shots.first, shot.time <= u.start { items.append(.shot(shot)); shots.removeFirst() }
            items.append(.said(u))
        }
        items += shots.map { Item.shot($0) }
        for q in (s.questions ?? []).filter({ $0.asked != nil }).sorted(by: { $0.asked! < $1.asked! }) {
            // Before the first line that was still being said when it was marked.
            let at = items.firstIndex { item in
                switch item {
                case .said(let u): return u.end > q.asked!
                case .shot(let shot): return shot.time > q.asked!
                case .asked: return false
                }
            } ?? items.endIndex
            items.insert(.asked(q), at: at)
        }
        return items
    }

    public static func markdown(_ s: Session) -> String {
        var out = "# \(s.title)\n\n\(s.date.formatted(date: .long, time: .shortened))\n\n"
        let notes = [s.summary, s.decomp].compactMap { $0 }
        if !notes.isEmpty { out += notes.joined(separator: "\n\n") + "\n\n" }
        if let questions = s.questions, !questions.isEmpty {
            out += "## Questions\n\n"
            for (q, lines) in s.answers() {
                out += "### \(q.text)\n\n"
                guard let asked = q.asked else { out += "Not asked.\n\n"; continue }
                out += "Marked asked at \(stamp(asked)).\n\n"
                for u in lines { out += "- [\(stamp(u.start))] \(s.name(u.speaker)): \(u.text)\n" }
                out += "\n"
            }
        }
        if !notes.isEmpty || s.questions?.isEmpty == false { out += "## Transcript\n\n" }
        for item in timeline(s) {
            switch item {
            case .said(let u):
                out += "**[\(stamp(u.start))] \(s.name(u.speaker)):** \(u.text)\n\n"
            case .shot(let shot):
                out += "📸 **[\(stamp(shot.time))] \(s.shotNoun) \(shot.index)**\n\n![\(s.shotNoun) \(shot.index)](\(shot.file))\n\n"
            case .asked(let q):
                out += "❓ **[\(stamp(q.asked ?? 0))] Asked: \(q.text)**\n\n"
            }
        }
        return out
    }

    public enum Block: Equatable {
        case heading(String), bullet(String), paragraph(String)
    }

    /// The little Markdown a summary uses: headings, bullets and plain lines.
    public static func blocks(_ markdown: String) -> [Block] {
        markdown.split(separator: "\n").compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "")
            if line.isEmpty { return nil }
            if line.hasPrefix("#") { return .heading(line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)) }
            if line.hasPrefix("- ") || line.hasPrefix("* ") { return .bullet(String(line.dropFirst(2))) }
            return .paragraph(line)
        }
    }

    private static let citation = #"\[(\d{1,2}):(\d{2}):(\d{2})\]"#

    /// Splits "Ship Friday [00:01:05]" into its text and the times it cites, in seconds.
    public static func citations(_ line: String) -> (text: String, times: [Int]) {
        let regex = try! NSRegularExpression(pattern: citation)
        let ns = line as NSString
        let times = regex.matches(in: line, range: NSRange(location: 0, length: ns.length)).map { m in
            (1...3).reduce(0) { $0 * 60 + (Int(ns.substring(with: m.range(at: $1))) ?? 0) }
        }
        // Take the space before a time with it, so "…back [00:01:05]." doesn't leave "back ."
        let text = line.replacingOccurrences(of: #"\s*"# + citation, with: "", options: .regularExpression)
        return (text.trimmingCharacters(in: .whitespaces), times)
    }

    /// The line spoken at a cited time, or nil if the model made the time up.
    public static func utterance(at time: Int, in s: Session) -> Utterance? {
        s.utterances.first { stamp($0.start) == stamp(Double(time)) }
    }

    /// Removes cited times that match no line, so a link never points somewhere wrong.
    public static func dropInventedTimes(_ text: String, in s: Session) -> String {
        let real = Set(s.utterances.map { "[\(stamp($0.start))]" })
        var out = text
        let regex = try! NSRegularExpression(pattern: citation)
        for m in regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).reversed() {
            let found = (out as NSString).substring(with: m.range)
            if !real.contains(found) { out = (out as NSString).replacingCharacters(in: m.range, with: "") }
        }
        return out
    }

    /// The meeting name in a Google Meet window title, if it has one.
    public static func meetingName(fromWindowTitle title: String) -> String? {
        guard let prefix = ["Meet - ", "Meet – "].first(where: title.hasPrefix) else { return nil }
        var name = String(title.dropFirst(prefix.count))
        // Browsers append tab status, their own name and a profile.
        let suffix = #" [-–—] (Google Chrome|Microsoft Edge|Brave|Camera and microphone recording|Camera recording|Microphone recording|Audio playing|High memory usage)\b.*$"#
        if let range = name.range(of: suffix, options: .regularExpression) { name.removeSubrange(range) }
        name = name.trimmingCharacters(in: .whitespaces)
        // A bare meeting code says nothing about the meeting.
        if name.isEmpty || name.range(of: "^[a-z]{3}-[a-z]{4}-[a-z]{3}$", options: .regularExpression) != nil { return nil }
        return name
    }

    /// `source` turns a screenshot path into the image's address, so an export can embed it.
    public static func html(_ s: Session, source: (String) -> String = { $0 }) -> String {
        func esc(_ t: String) -> String {
            t.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
        }
        var body = "<h1>\(esc(s.title))</h1><p>\(esc(s.date.formatted(date: .long, time: .shortened)))</p>"
        let notes = [s.summary, s.decomp].compactMap { $0 }
        if !notes.isEmpty {
            for block in blocks(notes.joined(separator: "\n\n")) {
                switch block {
                case .heading(let t): body += "<h2>\(esc(t))</h2>"
                case .bullet(let t): body += "<ul><li>\(esc(t))</li></ul>"
                case .paragraph(let t): body += "<p>\(esc(t))</p>"
                }
            }
        }
        let skipped = (s.questions ?? []).filter { $0.asked == nil }
        if !skipped.isEmpty {
            body += "<h2>Not asked</h2>" + skipped.map { "<ul><li>\(esc($0.text))</li></ul>" }.joined()
        }
        if !notes.isEmpty || !skipped.isEmpty {
            body += "<h2>Transcript</h2>"
        }
        for item in timeline(s) {
            switch item {
            case .said(let u):
                body += "<p><small>\(stamp(u.start))</small> <b>\(esc(s.name(u.speaker))):</b> \(esc(u.text))</p>"
            case .shot(let shot):
                body += "<figure><figcaption>📸 \(stamp(shot.time)) \(s.shotNoun) \(shot.index)</figcaption><img src=\"\(esc(source(shot.file)))\"></figure>"
            case .asked(let q):
                body += "<p><small>\(stamp(q.asked ?? 0))</small> <b>❓ \(esc(q.text))</b></p>"
            }
        }
        return """
        <!doctype html><meta charset="utf-8"><title>\(esc(s.title))</title>
        <style>:root{color-scheme:light dark;--bg:#fff;--edge:#e2e2e5;--ink:#1d1d1f;--dim:#6e6e73}
        @media(prefers-color-scheme:dark){:root{--bg:#1c1c1e;--edge:#38383c;--ink:#f2f2f4;--dim:#9a9aa0}}
        body{font:15px/1.55 -apple-system,sans-serif;max-width:720px;margin:0 auto;padding:32px 24px;background:var(--bg);color:var(--ink)}
        h1{font-size:24px;line-height:1.25;margin:0}h2{font-size:17px;margin-top:32px;padding-top:16px;border-top:1px solid var(--edge)}
        img{display:block;max-width:100%;border:1px solid var(--edge);border-radius:6px}
        figure{margin:24px 0}figcaption,small{color:var(--dim);font-size:12px;font-variant-numeric:tabular-nums}ul{margin:4px 0}</style>
        \(body)
        """
    }
}
