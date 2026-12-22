import NudgeUI
import SwiftUI

/// A day's page (frame `Notes/today`): back, the day, its title, then its lines, each with what Nudge read from it.
/// Every line is typed in place; Return starts a new line, and the page saves a moment after typing stops.
struct NotePageView: View {
    @State var store: NotePageStore
    let friends: FriendsStore
    let photos: ContactPhotos
    /// Back to the list: what was typed is sent, the list reads again, and a page that couldn't save is kept.
    let left: (NotePageStore) async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// The line with the keyboard, by id.
    @FocusState private var typing: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                HStack {
                    Chip(systemImage: "chevron.left", label: "Notes") { dismiss() }
                    Spacer()
                }
                .padding(.top, NudgeSpace.s)
                content
            }
            .padding(.horizontal, NudgeSpace.page).padding(.bottom, NudgeSpace.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .nudgeSoftPage()
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottom) { problem.padding(.bottom, NudgeSpace.l).padding(.horizontal, NudgeSpace.l) }
        .fullScreenCover(isPresented: $store.crisisShown) { CrisisScreen { store.crisisShown = false } }
        .task { await store.load() }
        .onChange(of: typing) { left, _ in if let left { store.leave(left) } }
        .onChange(of: store.moved) { _, moved in if let moved, typing == moved.from { typing = moved.to } }
        // Whatever waits for the pause is saved on the way out, and when the app goes to the background.
        .onDisappear { Task { await left(store) } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { Task { await store.flush() } } }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .failed:
            VStack(spacing: NudgeSpace.m) {
                Text("Couldn't open this note.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                NudgeButton("Try again", kind: .outlined) { Task { await store.load() } }.fixedSize()
            }
            .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .loaded:
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                Text(TodayView.headerDate(store.day)).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                TextField(
                    "Title",
                    text: Binding {
                        store.title
                    } set: {
                        store.rename($0)
                    }
                )
                .font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                .submitLabel(.next).onSubmit { typing = store.lines.first?.id }
                .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                ForEach(store.lines) { line in self.line(line) }
            }
        }
    }

    /// A line being typed: its words in a field, and under them the tags and dates the server last sent for it. An
    /// empty line is only the field. The field stays the same view as the chips come and go, so the keyboard stays on
    /// it; `NoteLine` draws the chips under no words of its own, at its usual gap.
    private func line(_ typed: NotePageStore.Typed) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField(placeholder(typed), text: words(typed.id), axis: .vertical)
                .font(NoteLineFont.words).foregroundStyle(NudgeColor.ink)
                .focused($typing, equals: typed.id)
            if !typed.isBlank {
                let saved = store.page?.lines.first { $0.id == typed.id }
                NoteLine(tags: saved.map(tags) ?? [], dates: saved.map(dates) ?? [], act: nil) { EmptyView() }
            }
        }
    }

    private func words(_ id: String) -> Binding<String> {
        Binding {
            store.lines.first { $0.id == id }?.text ?? ""
        } set: { typed in
            if let next = store.type(typed, into: id) { typing = next }
        }
    }

    private func placeholder(_ typed: NotePageStore.Typed) -> String {
        guard store.lines.count == 1 else { return typed.id == store.lines.last?.id ? "Add a line" : "" }
        return "Write anything. Type a friend's name to tag that line to them."
    }

    /// Why the page isn't saved, over the bottom of the page.
    @ViewBuilder private var problem: some View {
        let note = store.isToday ? "Today's note" : "This note"
        switch store.problem {
        case .couldntSave:
            Button {
                Task { await store.save() }
            } label: {
                Toast("Couldn't save · Try again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.plain)
        case .full:
            Toast("\(note) is full", detail: "Delete some lines to add more.")
        case .inRecentlyDeleted:
            Toast(
                "\(note) is in Recently deleted", detail: "Restore it to add to it.",
                next: .init("Restore") { Task { await store.restore() } })
        case nil:
            EmptyView()
        }
    }

    /// The line's tags in NudgeUI's words: its friends, Me, then each "Sam?" or "Who?".
    private func tags(_ line: NotePage.Line) -> [NoteTag] {
        var tags: [NoteTag] = line.tags.compactMap { tag in
            guard let friend = friends.all.first(where: { $0.id == tag.friendId }) else { return nil }
            return NoteTag(id: tag.friendId, .friend(person(friend), pips: friend.pips))
        }
        if line.me != nil { tags.append(NoteTag(id: "me", .me)) }
        for unsure in line.unsure {
            let choices = unsure.friendIds.compactMap { id in friends.all.first { $0.id == id }.map(person) }
            let named = Self.isName(unsure.said, of: choices.map(\.name))
            tags.append(
                NoteTag(
                    id: "unsure:\(unsure.said)",
                    named ? .unsure(said: unsure.said, choices: choices) : .who(said: unsure.said, choices: choices)))
        }
        return tags
    }

    /// Two friends whose names start with the word ("Sam" for Sam Kim and Sam Ortiz) is "Sam?"; any other word ("she",
    /// "her sister"), even one a name starts with ("he" for Henry), is "Who?".
    static func isName(_ said: String, of names: [String]) -> Bool {
        let word = said.lowercased()
        guard !names.isEmpty, let first = word.split(separator: " ").first, !pronouns.contains(String(first)) else {
            return false
        }
        return names.allSatisfy { $0.lowercased().hasPrefix(word) }
    }

    private static let pronouns: Set<String> = ["he", "she", "they", "him", "her", "them", "his", "hers", "their"]

    private func dates(_ line: NotePage.Line) -> [NoteDate] {
        line.dates.sorted { $0.place < $1.place }.map {
            NoteDate(shown: $0.shown, reading: $0.reading(writtenOn: line.writtenOn), sure: $0.sure)
        }
    }

    private func person(_ friend: FriendItem) -> Bubble.Person {
        Bubble.Person(name: friend.name, shortName: friend.name, photo: photos.photo(for: friend.contactId))
    }
}
