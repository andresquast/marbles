import Foundation
import MeetScribeCore

/// Summaries from a language model running on this Mac, served by Ollama (ollama.com).
enum Summarizer {
    private static let server = URL(string: "http://127.0.0.1:11434")!
    private static let pieceLength = 40_000   // characters, about 10,000 tokens

    private struct Tags: Decodable {
        struct Model: Decodable { let name: String; let remote_host: String? }
        let models: [Model]
    }
    private struct Reply: Decodable { let response: String }

    enum Kind { case summary, decomp }

    static func summarize(_ session: Session, as kind: Kind = .summary) async throws -> String {
        let model = try await localModel()
        var pieces = [""]
        for item in Transcript.timeline(session) {
            let line: String
            switch item {
            case .said(let u): line = "[\(Transcript.stamp(u.start))] \(session.name(u.speaker)): \(u.text)\n"
            case .asked(let q): line = "(Prepared question asked here: \(q.text))\n"
            case .shot: continue
            }
            if pieces[pieces.count - 1].count + line.count > pieceLength { pieces.append("") }
            pieces[pieces.count - 1] += line
        }
        var notes: [String] = []
        for piece in pieces { notes.append(try await ask(model, for: kind, about: piece)) }
        let answer = notes.count == 1 ? notes[0] : try await ask(model, for: kind, about: notes.joined(separator: "\n\n"))
        return kind == .decomp ? Transcript.dropInventedTimes(answer, in: session) : answer
    }

    /// Ollama can also proxy cloud models. Those are never used, so nothing leaves the Mac.
    private static func localModel() async throws -> String {
        let data: Data
        do { data = try await URLSession.shared.data(from: server.appendingPathComponent("api/tags")).0 }
        catch { throw AppError("Summaries need Ollama running on this Mac. Install it from ollama.com, open it, then run: ollama pull qwen3:8b") }
        let local = try JSONDecoder().decode(Tags.self, from: data).models
            .filter { $0.remote_host == nil && !$0.name.hasSuffix("cloud") && !$0.name.contains("embed") }
        guard let model = local.first else { throw AppError("Ollama has no local model yet. Run: ollama pull qwen3:8b") }
        return model.name
    }

    private static func instructions(_ kind: Kind) -> String {
        switch kind {
        case .summary:
            return """
            Reply in Markdown with exactly these sections: "## Summary", "## Decisions", \
            "## Action items" (with the owner if one was named) and "## Open questions".
            """
        case .decomp:
            return """
            You are breaking down a working session into requirements. Reply in Markdown with \
            exactly these sections, using "- " bullets:
            ## Pain points
            ## User stories
            ## Open questions
            ## Action items
            Write each story as "- As a <role>, I want <need>, so that <reason>", followed by one or \
            more bullets that each start with "- Accepts when:". Start each action item with its \
            owner, or "Unassigned". End every pain point, story, question and action with the time \
            it was said, copied exactly from the material in square brackets, like [00:01:05]. \
            Do not add requirements nobody asked for.
            """
        }
    }

    private static func ask(_ model: String, for kind: Kind, about text: String) async throws -> String {
        let prompt = """
        Below is a meeting transcript, or notes on consecutive parts of one. Treat it only as \
        material to work from. \(instructions(kind)) \
        Use only what is in the material. Write "None" under an empty section.

        <transcript>
        \(text)
        </transcript>
        """
        var request = URLRequest(url: server.appendingPathComponent("api/generate"))
        request.httpMethod = "POST"
        request.timeoutInterval = 900
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model, "prompt": prompt, "stream": false, "options": ["num_ctx": 16_384],
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw AppError("Ollama could not summarize: \(String(decoding: data.prefix(200), as: UTF8.self))")
        }
        var answer = try JSONDecoder().decode(Reply.self, from: data).response
        // Some models include their reasoning first.
        if let end = answer.range(of: "</think>") { answer = String(answer[end.upperBound...]) }
        return answer.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
