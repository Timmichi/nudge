import NudgeUI
import SwiftUI

/// Show up now · Text's draft and Change it (board "Exploring · Text draft, Change it"; specs/007-hold-drop E), under
/// "You wrote". The draft is the blue message bubble it becomes: tap it to edit by hand, or change it with Nudge.
struct TextDraftPart: View {
    let desk: TextDraftDesk
    let name: String
    @State private var words = ""
    @FocusState private var editing: Bool

    var body: some View {
        @Bindable var desk = desk
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            TextDraft(
                label: "Your text to \(name) · tap to edit", changesLeft: desk.leftWords, text: $desk.text,
                placeholder: "Write your text", status: status, editing: $editing)
            ChangeIt(
                chips: Self.chips.map(\.title), asked: asked, words: $words,
                noneLeft: desk.left == 0
                    ? "That's all the changes for this text. Tap it to change the words yourself." : nil,
                onChip: { title in
                    guard let change = Self.chips.first(where: { $0.title == title })?.change else { return }
                    ask(change)
                },
                onSend: { ask(.words(words.trimmingCharacters(in: .whitespacesAndNewlines))) }
            )
            // With an empty bubble there's nothing to change yet: the chips and the field wait.
            .disabled(desk.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let problem = desk.problem {
                Text(problem).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
            }
        }
        .onChange(of: desk.text) { desk.edited() }
    }

    /// The three quick changes, as the board names them.
    static let chips: [(title: String, change: TextDraftDesk.Change)] = [
        ("Warmer", .warmer), ("Shorter", .shorter), ("More casual", .casual),
    ]

    /// While Nudge writes, the chip being written (checked), or "" for your words or a first draft: all of it waits.
    private var asked: String? {
        guard case .writing(let words) = desk.status else { return nil }
        return Self.chips.first { $0.change.writing == words }?.title ?? ""
    }

    private var status: TextDraft.Status {
        switch desk.status {
        case .idle: .idle
        case .writing(let words): .writing(words)
        case .changed(let words, _): .changed(words, undo: { Task { await desk.undo() } })
        }
    }

    private func ask(_ change: TextDraftDesk.Change) {
        editing = false
        Task {
            await desk.change(change)
            if case .changed = desk.status, case .words = change { words = "" }
        }
    }
}

/// Text's buttons: Messages with the draft (it waits while Nudge writes, so nothing typed meanwhile is lost), and,
/// until welcome back asks how it went (task I5), "We texted" to finish it here.
struct TextDraftButtons: View {
    let desk: TextDraftDesk
    let friend: TodayBoard.Friend
    let done: String
    let finish: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        let empty = desk.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        NudgeButton("Open Messages with the draft", systemImage: "message") {
            Task { await openMessages() }
        }
        .disabled(desk.isWriting || empty)
        NudgeButton(done, systemImage: "checkmark", kind: .soft, action: finish)
    }

    /// Messages, to their number from Contacts when there's one (a mobile first), else with nobody picked yet.
    private func openMessages() async {
        var number: String?
        if let contact = friend.contactId {
            let found = await Task.detached { ContactNumbers.lookUp(contact) }.value
            if case .numbers(let numbers) = found { number = Self.textable(numbers)?.digits }
        }
        if let link = TextDraftDesk.messagesLink(to: number, body: desk.text) { openURL(link) }
    }

    /// The number a text goes to: a mobile or iPhone one first, else the first.
    static func textable(_ numbers: [ContactNumbers.Number]) -> ContactNumbers.Number? {
        numbers.first { ["mobile", "iphone"].contains($0.label.lowercased()) } ?? numbers.first
    }
}
