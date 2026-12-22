import NudgeUI
import SwiftUI

/// A day's page to open, at one of its lines.
struct OpenNote: Hashable, Identifiable {
    let day: String
    let line: String?
    var id: String { "\(day) \(line ?? "")" }
}

/// "Notes about Noah" (spec 015, "What you can do" 4; frame `Friend/tagged-lines`): every line tagged to them, newest
/// day first, each day with Open, and search within them at the bottom.
struct FriendNotesView: View {
    let friend: FriendItem
    let notes: NotesStore
    let friends: FriendsStore
    let photos: ContactPhotos
    @State private var lines: NoteLinesStore
    @State private var found: NoteLinesStore
    @State private var searchOpen = false
    @State private var typed = ""
    @FocusState private var searching: Bool
    @State private var opened: OpenNote?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(friend: FriendItem, notes: NotesStore, friends: FriendsStore, photos: ContactPhotos) {
        self.friend = friend
        self.notes = notes
        self.friends = friends
        self.photos = photos
        _lines = State(initialValue: notes.lines(of: friend.id))
        _found = State(initialValue: NoteLinesStore("GET /v1/notes/search", read: notes.search("", of: friend.id)))
    }

    private var name: String { plainName(friend.name) }
    private var search: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                HStack {
                    Chip(systemImage: "chevron.left", label: friend.name) { dismiss() }
                    Spacer()
                }
                .padding(.top, NudgeSpace.s)
                HStack(spacing: 10) {
                    FriendFace(name: friend.initialsName, photo: photos.photo(for: friend.contactId), size: 34)
                    Text("Notes about \(name)").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                        .accessibilityAddTraits(.isHeader)
                }
                if search.isEmpty {
                    list(
                        lines,
                        empty: "No lines about \(name) yet. Write \(name)'s name on a day's page to tag a line to them."
                    )
                } else {
                    list(found, empty: "No lines about \(name) with \u{201C}\(search)\u{201D}.")
                }
            }
            .padding(.horizontal, NudgeSpace.page)
            // Room for search at the bottom.
            .padding(.bottom, NudgeChrome.rowHeight + NudgeSpace.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .nudgeSoftPage()
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottom) { searchBar }
        .task { await lines.load() }
        // A moment after typing stops, so a search isn't sent for every letter.
        .task(id: search) {
            guard !search.isEmpty else {
                found.clear()
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await found.show(notes.search(search, of: friend.id))
        }
        // Back from a page: a line changed or untagged there shows as it is now.
        .onChange(of: opened) { _, now in
            guard now == nil else { return }
            Task { await lines.load() }
            Task { await found.reloadShown() }
        }
        .navigationDestination(item: $opened) { open in
            NotePageView(store: notes.page(open.day), friends: friends, photos: photos, at: open.line) { page in
                await notes.left(page)
            }
        }
    }

    @ViewBuilder private func list(_ store: NoteLinesStore, empty: String) -> some View {
        switch store.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .failed:
            VStack(spacing: NudgeSpace.m) {
                Text("Couldn't load these notes.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                NudgeButton("Try again", kind: .outlined) { Task { await store.load() } }.fixedSize()
            }
            .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .loaded(let days, _) where days.isEmpty:
            Text(empty).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
        case .loaded(let days, let more):
            FoundDays(days: days, more: more, store: store, matching: search) { day, line in
                searching = false
                opened = OpenNote(day: day, line: line)
            }
        }
    }

    /// Search at the bottom right, which grows into the field docked on the keyboard (spec 009).
    @ViewBuilder private var searchBar: some View {
        let motion = NudgeMotion.chrome(reduceMotion: reduceMotion)
        Group {
            if searchOpen {
                DockedSearchField("Search \(name)'s notes", text: $typed, focused: $searching) {
                    withAnimation(motion) {
                        typed = ""
                        searchOpen = false
                    }
                }
            } else {
                HStack {
                    Spacer()
                    SearchButton { withAnimation(motion) { searchOpen = true } }
                }
            }
        }
        .padding(.horizontal, NudgeChrome.keyboardInset).padding(.bottom, NudgeSpace.s)
    }
}
