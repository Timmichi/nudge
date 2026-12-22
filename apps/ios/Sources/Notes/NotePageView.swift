import NudgeUI
import SwiftUI

/// A day's page (frame `Notes/today`): back, the day, its title, then its lines, each with what Nudge read from it.
/// Every line is typed in place; Return starts a new line, and the page saves a moment after typing stops.
struct NotePageView: View {
    @State var store: NotePageStore
    let friends: FriendsStore
    let photos: ContactPhotos
    /// Opened from "＋ Note": the keyboard comes up on the last line, where new words go.
    var startsTyping = false
    /// Opened from a friend's lines or search: the page scrolls to this line.
    var at: String?
    /// Back to the list: what was typed is sent, the list reads again, and a page that couldn't save is kept.
    let left: (NotePageStore) async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// The line with the keyboard, by id, or the title (`titleField`).
    @FocusState private var typing: String?
    /// The friend or day tray a line's menu opened.
    @State private var tray: NoteLineTray.Pick?
    /// "＋ Note" has put the keyboard on the last line. It does so once: not again after the crisis screen closes.
    @State private var typingStarted = false
    /// The title's focus id, beside the lines' ids.
    private static let titleField = "title"

    var body: some View {
        ScrollViewReader { proxy in page(proxy) }
    }

    private func page(_ proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                HStack {
                    Chip(systemImage: "chevron.left", label: "Notes") { dismiss() }
                    Spacer()
                    // A day never saved has nothing to delete.
                    if store.page?.version != nil {
                        Menu {
                            Button("Delete note", systemImage: "trash", role: .destructive) {
                                typing = nil
                                Task { if await store.delete() { dismiss() } }
                            }
                        } label: {
                            Chip(systemImage: "ellipsis", label: "More")
                        }
                        .buttonStyle(.plain)
                        // A second Delete note while the first is out would send it twice.
                        .disabled(store.deleting)
                    }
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
        .overlay(alignment: .bottom) { trayShown }
        .animation(NudgeMotion.settle, value: tray)
        .fullScreenCover(isPresented: $store.crisisShown) { CrisisScreen { store.crisisShown = false } }
        .task {
            await store.load()
            // Open from a friend's lines or search: the line in the middle of the screen, once it's laid out.
            if let at, store.lines.contains(where: { $0.id == at }) {
                await Task.yield()
                proxy.scrollTo(at, anchor: .center)
            }
            // "＋ Note": the keyboard on the last line once the push has ended and the lines are on screen (focus asked
            // for sooner may not take on a phone), unless the title or a line has it by then.
            guard startsTyping, !typingStarted else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            typingStarted = true
            if typing == nil { typing = store.lines.last?.id }
        }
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
                .focused($typing, equals: Self.titleField)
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
                let saved = savedLine(typed.id)
                let offered = offered(saved)
                let tags = tags(saved, offered: offered)
                // A line the server doesn't have yet has no menus: a change to it would find no line.
                let known = store.page?.lines.contains { $0.id == typed.id } == true
                NoteLine(
                    tags: tags, dates: dates(saved), offersSplit: offersSplit(typed, tags),
                    act: known ? acting(on: saved, offered: offered.mapValues { $0.map(\.id) }) : nil
                ) { EmptyView() }
            }
        }
        .id(typed.id)
    }

    /// The line as the server last sent it; a line not saved yet has no tags or dates.
    private func savedLine(_ id: String) -> NotePage.Line {
        store.page?.lines.first { $0.id == id }
            ?? NotePage.Line(id: id, text: "", writtenOn: store.day, tags: [], unsure: [], me: nil, dates: [])
    }

    private func acting(on line: NotePage.Line, offered: [String: [String]]) -> (NoteLineAction) -> Void {
        { act($0, on: line, offered: offered) }
    }

    /// A tap in a line's menu: sent at once, or a tray to pick from first.
    private func act(_ action: NoteLineAction, on line: NotePage.Line, offered: [String: [String]]) {
        if action == .split {
            typing = nil
            Task { await store.splitLine(line.id) }
            return
        }
        switch line.ask(action, offered: offered) {
        case .send(let change): Task { await store.change(line.id, change) }
        case .pickWho(let replacing):
            typing = nil
            tray = .who(line: line.id, replacing: replacing)
        case .pickDay(let place):
            typing = nil
            tray = .day(line: line.id, place: place, from: line.dates.first { $0.place == place }?.on ?? store.day)
        case nil: break
        }
    }

    @ViewBuilder private var trayShown: some View {
        if let tray {
            NoteLineTray(pick: tray, friends: friends, photos: photos) {
                self.tray = nil
            } keep: { picked in
                self.tray = nil
                switch tray {
                case .who(let line, let replacing):
                    guard let change = savedLine(line).picked(picked, replacing: replacing) else { return }
                    Task { await store.change(line, change) }
                case .day(let line, let place, _):
                    Task { await store.change(line, NoteLineChange(date: .init(place: place, to: .on(picked)))) }
                }
            }
            .id(tray.id)
            .ignoresSafeArea(.container, edges: .bottom)
            .transition(.move(edge: .bottom))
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

    /// Split into lines shows on a line of more than one sentence with a "Who?" or more than 2 people (spec 015, item
    /// 8).
    private func offersSplit(_ typed: NotePageStore.Typed, _ tags: [NoteTag]) -> Bool {
        let who = tags.contains { if case .who = $0.kind { true } else { false } }
        let people = tags.filter { if case .friend = $0.kind { true } else { false } }.count
        return (who || people > 2) && NotePageStore.sentences(typed.text).count > 1
    }

    /// The split's Undo, or why the page isn't saved, over the bottom of the page.
    @ViewBuilder private var problem: some View {
        let note = store.isToday ? "Today's note" : "This note"
        // A save that failed says so over Undo. Undo shows over a menu change that failed earlier, which comes back
        // once Undo goes.
        if let split = store.split, store.problem == nil || store.changeFailed {
            Toast("Split into \(split.pieces.count) lines", undo: { Task { await store.undoSplit() } }).id(split.id)
        } else {
            switch store.problem {
            case .couldntDelete:
                Button {
                    Task { if await store.delete() { dismiss() } }
                } label: {
                    Toast("Couldn't delete this note · Try again", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.plain)
            case .couldntSave, .couldntChange:
                Button {
                    Task { await store.tryAgain() }
                } label: {
                    Toast(
                        store.problem == .couldntSave
                            ? "Couldn't save · Try again" : "Couldn't save your change · Try again",
                        systemImage: "arrow.clockwise")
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
    }

    /// Each "Sam?" or "Who?"'s friends, by its words: the ones in the friends list, in the server's order.
    private func offered(_ line: NotePage.Line) -> [String: [FriendItem]] {
        Dictionary(
            line.unsure.map { unsure in
                (unsure.said, unsure.friendIds.compactMap { id in friends.all.first { $0.id == id } })
            },
            uniquingKeysWith: { first, _ in first })
    }

    /// The line's tags in NudgeUI's words: its friends, Me, then each "Sam?" or "Who?".
    private func tags(_ line: NotePage.Line, offered: [String: [FriendItem]]) -> [NoteTag] {
        var tags: [NoteTag] = line.tags.compactMap { tag in
            guard let friend = friends.all.first(where: { $0.id == tag.friendId }) else { return nil }
            return NoteTag(id: tag.friendId, .friend(person(friend), pips: friend.pips))
        }
        if line.me != nil { tags.append(NoteTag(id: "me", .me)) }
        for unsure in line.unsure {
            let choices = (offered[unsure.said] ?? []).map(person)
            let named = Self.isName(unsure.said, of: choices.map(\.name))
            tags.append(
                NoteTag(
                    id: NotePage.Line.unsureTag(unsure.said),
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
