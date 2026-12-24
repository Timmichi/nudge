import NudgeUI
import SwiftUI

/// A note on its own page (spec 015, "One running list"; board "Notes, every step", 2 to 6): a blank one to write a new
/// note on, or one from the list. The day, its words as one text, then who it's about and its dates. It saves a moment
/// after typing stops, and says so by the day; there's nothing to tap to keep it.
struct NotePageView: View {
    @State var store: NotePageStore
    /// Where it was opened from, and what sends its last words once it's left.
    let list: NoteListStore
    let friends: FriendsStore
    let photos: ContactPhotos
    /// The mic's listening; nil in the sample, where the mic does nothing.
    let speaking: Speaking?
    let chrome: ChromeState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var typing: Bool
    /// The row over the keyboard shows. Follows `typing` in an animation of its own: the keyboard's focus changes
    /// without one.
    @State private var writing = false
    /// Done or back was tapped: nothing brings the keyboard back.
    @State private var leaving = false
    /// What the microphone says ("Nudge didn't hear any words").
    @State private var said: String?
    /// The friend or day tray a chip's menu opened.
    @State private var tray: NoteLineTray.Pick?

    var body: some View {
        ScrollView {
            content.padding(.horizontal, NudgeChrome.headerSide).padding(.bottom, NudgeSpace.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .pageBar(side: NudgeSpace.page, top: NudgeSpace.s, bottom: NudgeSpace.l) {
            Chip(systemImage: "chevron.left", label: "Notes") { close() }
            Spacer()
            // A new note has nothing to delete until it's in the list: left empty, it's gone.
            if !store.isNew { more }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }
        .nudgeSoftPage()
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottom) { trayShown }
        .animation(NudgeMotion.settle, value: tray)
        .fullScreenCover(isPresented: $store.crisisShown) { CrisisScreen { store.crisisShown = false } }
        .grownNote(from: store.isNew && !store.hasWords ? NoteZoom.newNote : store.id) {
            if store.isNew, !leaving { typing = true }
        }
        // Words kept from last time go first, so the note read back has them.
        .task {
            await store.flush()
            await store.load()
        }
        // The row is there from the start, and rides up on the keyboard.
        .onAppear { if store.isNew { writing = true } }
        .onChange(of: typing) { _, now in
            guard !leaving else { return }
            withAnimation(NudgeMotion.settle) { writing = now || listening }
        }
        // The keyboard goes once the microphone is on, and comes back after ✓ or ✕ to change the words.
        .onChange(of: listening) { _, now in if !leaving { typing = !now } }
        // The list behind it keeps up, so going back never shows older words.
        .onChange(of: store.page) { if store.hasWords { list.put(store.note) } }
        // Whatever waits for the pause is saved on the way out, and when the app goes to the background.
        .onDisappear {
            if let speaking { Task { await speaking.cancel(in: .notes) } }
            if !store.deleted { Task { await list.left(store) } }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { Task { await store.flush() } } }
    }

    private var more: some View {
        Menu {
            Button("Delete note", systemImage: "trash", role: .destructive) {
                typing = false
                Task { await delete() }
            }
        } label: {
            Chip(systemImage: "ellipsis", label: "More")
        }
        .buttonStyle(.plain)
        // A second Delete note while the first is out would send it twice.
        .disabled(store.deleting)
    }

    /// Done and back. The words are in the list before the page closes onto it: a new note's at the top of Notes, also
    /// when "＋ Note" was tapped on another tab.
    private func close() {
        leaving = true
        typing = false
        if store.hasWords {
            list.put(store.note)
            if store.isNew {
                chrome.select(.notes)
                chrome.notesAdded += 1
            }
        }
        dismiss()
    }

    /// The list drops the note before it's back on screen, so nothing moves under the reader.
    private func delete() async {
        guard await store.delete() else { return }
        leaving = true
        Task { await list.left(store) }
        dismiss()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            NoteDayLabel(NoteDays.label(store.day, today: NudgeDay.of(.now)), saved: store.isSaved)
                .animation(NudgeMotion.settle, value: store.isSaved)
            TextField("What's new with your friends?", text: words, axis: .vertical)
                .font(NoteLineFont.page).lineSpacing(NoteLineFont.pageSpacing).foregroundStyle(NudgeColor.ink)
                .focused($typing)
                .limited(words, to: limit)
            LimitCounter(text: store.text, limit: limit)
            whole
            // The empty room under a short note: a tap goes on writing it.
            Color.clear.frame(height: 200).contentShape(Rectangle()).accessibilityHidden(true)
                .onTapGesture { typing = true }
        }
        .animation(NudgeMotion.settle, value: store.page.lines)
    }

    private var words: Binding<String> {
        Binding {
            store.text
        } set: {
            store.type($0)
        }
    }

    /// A whole note's room, as the server counts it: without the breaks between its lines.
    private var limit: TypedLimit {
        let breaks = store.lines.count - 1
        return TypedLimit(most: 20_000 + breaks, counterFrom: 19_500 + breaks)
    }

    // MARK: The row over the keyboard

    private var listening: Bool { speaking?.listeningIn == .notes }

    private var bar: some View {
        VStack(spacing: NudgeSpace.m) {
            toast
            if let speaking, listening {
                ListeningBar(
                    levels: speaking.levels, elapsed: speaking.elapsed, onSoftPage: true,
                    cancel: { Task { await speaking.cancel(in: .notes) } }, finish: { Task { await speaking.finish() } }
                )
            } else if writing {
                WritingBar(onSpeak: speak, onDone: close).nudgeChromeShadow(onSoftPage: true)
            }
        }
        .padding(.horizontal, NudgeSpace.page).padding(.bottom, NudgeSpace.m)
        .animation(NudgeMotion.settle, value: said)
        .task(id: said) {
            guard said != nil else { return }
            try? await Task.sleep(for: NudgeMotion.undoWindow)
            if !Task.isCancelled { said = nil }
        }
    }

    private func speak() {
        guard let speaking else { return }
        said = nil
        let into = Speaking.Box(get: { store.text }, set: { store.type($0) }, say: { said = $0 })
        Task { await speaking.start(in: .notes, into: into) }
    }

    // MARK: Who it's about, and its dates

    /// The lines still here, as the server last sent them. One not saved yet has no chips.
    private var lines: [NotePage.Line] {
        store.page.lines.filter { saved in store.lines.contains { $0.id == saved.id && !$0.isBlank } }
    }

    /// Every line's chips in one place, under the words.
    @ViewBuilder private var whole: some View {
        let lines = lines
        if !lines.isEmpty {
            NoteLine(
                tags: chips.tags(lines, asksWho: true), dates: chips.dates(lines, most: .max),
                offersSplit: toSplit != nil, addSpot: .always, act: act
            ) { EmptyView() }
        }
    }

    private var chips: NoteChips { NoteChips(friends: friends, photos: photos) }

    /// Split into lines shows for a line of more than one sentence with a "Who?" or more than 2 people (spec 015, item
    /// 8).
    private var toSplit: String? {
        store.lines.first { typed in
            let tags = chips.tags([store.saved(typed.id)], asksWho: true)
            let who = tags.contains { if case .who = $0.kind { true } else { false } }
            let people = tags.filter { if case .friend = $0.kind { true } else { false } }.count
            return (who || people > 2) && NotePageStore.sentences(typed.text).count > 1
        }?.id
    }

    /// A tap in a chip's menu: sent at once for every line it's about, or a tray to pick from first.
    private func act(_ action: NoteLineAction) {
        if action == .split {
            typing = false
            if let line = toSplit { Task { await store.splitLine(line) } }
            return
        }
        let lines = lines
        let asked = NotePage.Line.ask(
            action, of: lines, dates: chips.dates(lines, most: .max).map(\.shown),
            offered: chips.offered(lines).mapValues { $0.map(\.id) })
        switch asked.first?.ask {
        case .send:
            send(
                asked.compactMap { line, ask in
                    if case .send(let change) = ask { .init(line: line, change: change) } else { nil }
                })
        case .pickWho(let replacing):
            typing = false
            tray = .who(lines: asked.map(\.line), replacing: replacing)
        case .pickDay(let place):
            typing = false
            let from = lines.first { $0.id == asked[0].line }?.dates.first { $0.place == place }?.on ?? store.day
            tray = .day(
                asked.compactMap { line, ask in
                    if case .pickDay(let place) = ask { .init(line: line, place: place) } else { nil }
                }, from: from)
        case nil: break
        }
    }

    private func send(_ changes: [NotePageStore.LineChange]) {
        guard !changes.isEmpty else { return }
        Task { await store.change(changes) }
    }

    @ViewBuilder private var trayShown: some View {
        if let tray {
            NoteLineTray(pick: tray, friends: friends, photos: photos) {
                self.tray = nil
            } keep: { picked in
                self.tray = nil
                switch tray {
                case .who(let lines, let replacing):
                    send(
                        lines.compactMap { line in
                            store.saved(line).picked(picked, replacing: replacing).map { .init(line: line, change: $0) }
                        })
                case .day(let dates, _):
                    send(
                        dates.map {
                            .init(
                                line: $0.line, change: NoteLineChange(date: .init(place: $0.place, to: .on(picked))))
                        })
                }
            }
            .id(tray.id)
            .ignoresSafeArea(.container, edges: .bottom)
            .transition(.move(edge: .bottom))
        }
    }

    /// The split's Undo, what the microphone says, or why the note isn't saved.
    @ViewBuilder private var toast: some View {
        // A save that failed says so over Undo. Undo shows over a menu change that failed earlier, which comes back
        // once Undo goes.
        if let split = store.split, store.problem == nil || store.changeFailed {
            Toast("Split into \(split.count) lines", undo: { Task { await store.undoSplit() } }).id(split.id)
        } else if let said {
            Toast(said).id(said)
        } else {
            switch store.problem {
            case .couldntDelete:
                Button {
                    Task { await delete() }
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
                Toast("This note is full", detail: "Delete some lines to add more.")
            case .inRecentlyDeleted:
                Toast(
                    "This note is in Recently deleted", detail: "Restore it to add to it.",
                    next: .init("Restore") { Task { await store.restore() } })
            case nil:
                EmptyView()
            }
        }
    }
}
