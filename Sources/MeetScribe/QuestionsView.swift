import MeetScribeCore
import SwiftUI

/// Questions you can reword and add to. With `toggle`, each can also be marked as asked.
struct QuestionRows: View {
    let questions: [Question]
    var toggle: ((Int) -> Void)?
    let edit: (Int, String) -> Void
    let add: (String) -> Void

    @State private var editing: Int?
    @State private var draft = ""
    @State private var new = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(Array(questions.enumerated()), id: \.offset) { index, question in
                if editing == index {
                    HStack(spacing: Space.s) {
                        TextField("Question", text: $draft, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .focused($focused)
                            .onSubmit { save(index) }
                            .onExitCommand { editing = nil }
                        Button("Save") { save(index) }
                        Button("Cancel") { editing = nil }
                    }
                } else {
                    row(index, question)
                }
            }
            HStack(spacing: Space.s) {
                TextField("Add a question", text: $new)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addNew)
                Button("Add", action: addNew)
                    .disabled(new.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        // A different set of questions must not inherit a half-typed rewording.
        .onChange(of: questions.count) { editing = nil }
    }

    private func row(_ index: Int, _ question: Question) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            if let toggle {
                Button { toggle(index) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Image(systemName: question.asked == nil ? "circle" : "checkmark.circle.fill")
                        text(question)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(question.asked == nil ? "Mark as asked" : "Clear the mark")
            } else {
                text(question)
                Spacer(minLength: 0)
            }
            Button {
                draft = question.text
                editing = index
                focused = true
            } label: { Image(systemName: "pencil").iconTarget() }
                .buttonStyle(.borderless)
                .help("Edit this question")
                .accessibilityLabel("Edit question")
        }
    }

    private func text(_ question: Question) -> some View {
        Text(question.text)
            .foregroundStyle(question.asked == nil ? Color.primary : Color.secondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func save(_ index: Int) {
        edit(index, draft)
        editing = nil
    }

    private func addNew() {
        add(new)
        new = ""
    }
}
