import NudgeUI
import Observation
import SwiftUI
import os

/// One day's page, read from GET /v1/notes/:day. A day with no note reads as an empty page; it's made on the first save.
@MainActor @Observable final class NotePageStore {
    enum State: Equatable {
        case loading
        case loaded(NotePage)
        case failed
    }

    let day: String
    private(set) var state = State.loading
    private let api: Client
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client, day: String) {
        self.api = api
        self.day = day
    }

    func load() async {
        do {
            let page = try NotePage(await api.getNote(path: .init(day: day)).ok.body.json)
            state = .loaded(page)
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("GET /v1/notes/:day failed: \(String(describing: type(of: error)), privacy: .public)")
            if case .loaded = state { return }
            state = .failed
        }
    }
}

/// A day's page (frame `Notes/today`): back, the day, its title, then its lines, each with what Nudge read from it.
struct NotePageView: View {
    @State var store: NotePageStore
    let friends: FriendsStore
    let photos: ContactPhotos
    @Environment(\.dismiss) private var dismiss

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
        .nudgeSoftPage()
        .toolbar(.hidden, for: .navigationBar)
        .task { await store.load() }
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
        case .loaded(let page):
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                Text(TodayView.headerDate(page.day)).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                Text(page.title).font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            if page.lines.isEmpty {
                Text("Write anything. Type a friend's name to tag that line to them.")
                    .font(NoteLineFont.words).foregroundStyle(NudgeColor.quiet)
            }
            ForEach(page.lines) { line in
                NoteLine(line.text, tags: tags(line), dates: dates(line), act: nil)
            }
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
