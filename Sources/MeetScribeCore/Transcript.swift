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
    public var isInPerson: Bool { inPerson == true }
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
        if !same { summary = nil }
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
        return summary?.split(separator: "\n").first { $0.localizedCaseInsensitiveContains(query) }.map(String.init)
    }

    public func name(_ id: String) -> String {
        let custom = names[id]?.trimmingCharacters(in: .whitespaces) ?? ""
        return custom.isEmpty ? id : custom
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

    /// Without headphones the mic also hears the other people. Drops mic phrases
    /// that mostly repeat what the meeting audio said at the same moment.
    public static func removeEcho(mic: [Word], system: [Word]) -> [Word] {
        phrases(mic).flatMap { phrase -> [Word] in
            guard phrase.count >= 3 else { return phrase }
            let repeated = phrase.filter { m in
                system.contains { abs($0.start - m.start) < 1.0 && normalized($0.text) == normalized(m.text) }
            }.count
            return Double(repeated) / Double(phrase.count) >= 0.6 ? [] : phrase
        }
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
        case said(Utterance), shot(Shot)
        public var id: String {
            switch self {
            case .said(let u): return "u-\(u.speaker)-\(u.start)"
            case .shot(let s): return "s-\(s.index)-\(s.time)"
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
        return items
    }

    public static func markdown(_ s: Session) -> String {
        var out = "# \(s.title)\n\n\(s.date.formatted(date: .long, time: .shortened))\n\n"
        if let summary = s.summary { out += "\(summary)\n\n## Transcript\n\n" }
        for item in timeline(s) {
            switch item {
            case .said(let u):
                out += "**[\(stamp(u.start))] \(s.name(u.speaker)):** \(u.text)\n\n"
            case .shot(let shot):
                out += "📸 **[\(stamp(shot.time))] \(s.shotNoun) \(shot.index)**\n\n![\(s.shotNoun) \(shot.index)](\(shot.file))\n\n"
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
        if let summary = s.summary {
            for block in blocks(summary) {
                switch block {
                case .heading(let t): body += "<h2>\(esc(t))</h2>"
                case .bullet(let t): body += "<ul><li>\(esc(t))</li></ul>"
                case .paragraph(let t): body += "<p>\(esc(t))</p>"
                }
            }
            body += "<h2>Transcript</h2>"
        }
        for item in timeline(s) {
            switch item {
            case .said(let u):
                body += "<p><small>\(stamp(u.start))</small> <b>\(esc(s.name(u.speaker))):</b> \(esc(u.text))</p>"
            case .shot(let shot):
                body += "<figure><figcaption>📸 \(stamp(shot.time)) \(s.shotNoun) \(shot.index)</figcaption><img src=\"\(esc(source(shot.file)))\"></figure>"
            }
        }
        return """
        <!doctype html><meta charset="utf-8"><title>\(esc(s.title))</title>
        <style>:root{color-scheme:light dark;--paper:#f7f3ec;--card:#fff;--edge:#e7dfd1;--ink:#1d2433;--blue:#1f62a8}
        @media(prefers-color-scheme:dark){:root{--paper:#121826;--card:#1b2336;--edge:#2c3751;--ink:#e8ecf5;--blue:#78bdf0}}
        body{font:17px/1.6 -apple-system,sans-serif;max-width:720px;margin:0 auto;padding:32px 24px;background:var(--paper);color:var(--ink)}
        h1,h2{font-family:ui-rounded,-apple-system,sans-serif;line-height:1.2}h2{color:var(--blue);margin-top:32px}b{color:var(--blue)}
        img{display:block;max-width:100%;border:1px solid var(--edge);border-radius:12px}
        figure{margin:24px 0}figcaption,small{opacity:.7;font-size:13px;font-variant-numeric:tabular-nums}ul{margin:4px 0}</style>
        \(body)
        """
    }
}
