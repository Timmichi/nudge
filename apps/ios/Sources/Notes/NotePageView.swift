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
    /// Already up when the page is opened blank.
    let keyboard: EarlyKeyboard
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var typing = false
    /// The page has stopped growing out of the button or the row.
    @State private var grown = false
    /// The row over the keyboard shows.
    @State private var writing = false
    /// Done or back was tapped: nothing brings the keyboard back.
    @State private var leaving = false
    /// The tab a new note was opened from, once Notes is the one behind it.
    @State private var openedFrom: TabBar.Tab?
    /// What the microphone says ("Nudge didn't hear any words").
    @State private var said: String?
    /// The friend or day tray a chip's menu opened.
    @State private var tray: NoteLineTray.Pick?
    /// How far under the words the row of who it's about and its dates ends.
    @State private var below: CGFloat = 0
    /// What Edit scrolls to the foot of: the words, or the row under them.
    private enum Part { case words, row }

    var body: some View {
        ScrollViewReader { page in
            ScrollView {
                content.padding(.horizontal, NudgeChrome.headerSide).padding(.bottom, NudgeSpace.xxl)
            }
            // Edit on a long note grows with its last line and the row under it over the keyboard, where you go on. Only
            // the line when there's no room for both.
            .onScrollGeometryChange(for: [CGFloat].self) {
                [$0.contentSize.height, $0.containerSize.height]
            } action: { _, now in
                guard let field = keyboard.field(for: store) else { return }
                let line = field.font?.lineHeight ?? 0
                page.scrollTo(line + below <= now[1] ? Part.row : .words, anchor: .bottom)
            }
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
            grown = true
        } going: {
            setBehind()
        }
        .onAppear { if keyboard.field(for: store) != nil { typing = true } }
        // Words kept from last time go first, so the note read back has them.
        .task {
            await store.flush()
            await store.load()
        }
        .onChange(of: typing) { _, now in
            guard !leaving else { return }
            // Its room is there at once, only its look settles: iOS scrolls the cursor over it when the keyboard is up, and
            // room that comes later would hide the line you type on.
            writing = now || listening
        }
        // The keyboard goes once the microphone is on, and comes back after ✓ or ✕ to change the words.
        .onChange(of: listening) { _, now in if !leaving { typing = !now } }
        // The list behind it keeps up, so going back never shows older words.
        .onChange(of: store.page) { if store.hasWords { list.put(store.note) } }
        // Whatever waits for the pause is saved on the way out, and when the app goes to the background.
        .onDisappear {
            keyboard.lower(for: store)
            if let speaking { Task { await speaking.cancel(in: .notes) } }
            if !store.deleted { Task { await list.left(store) } }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            keyboard.lower(for: store)
            Task { await store.flush() }
        }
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

    /// Done and back.
    private func close() {
        leaving = true
        typing = false
        keyboard.lower(for: store)
        setBehind()
        dismiss()
    }

    /// What the page closes onto, however it's left: Done, back, or a swipe, which can still turn round. The words are in
    /// the list first, a new note's at the top of Notes, also when "＋ Note" was tapped on another tab. With its words
    /// erased, you're back where you were.
    private func setBehind() {
        guard !store.deleted else { return }
        if store.hasWords { list.put(store.note) }
        guard store.isNew else { return }
        if store.hasWords, openedFrom == nil {
            openedFrom = chrome.tab
            chrome.select(.notes)
            chrome.notesAdded += 1
        } else if !store.hasWords, let openedFrom {
            chrome.select(openedFrom)
            self.openedFrom = nil
        }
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
            NoteField(page: store, typing: $typing, keyboard: keyboard, grown: grown, below: below)
                .limited(words, to: limit)
                .id(Part.words)
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                LimitCounter(text: store.text, limit: limit)
                about
            }
            // As much as iOS leaves under a cursor.
            .padding(.bottom, 3)
            .id(Part.row)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                below = $0 + NudgeSpace.m
            }
            // The empty room under a short note: a tap goes on writing it.
            Color.clear.frame(height: 200).contentShape(Rectangle()).accessibilityHidden(true)
                .onTapGesture { typing = true }
        }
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
        .animation(NudgeMotion.settle, value: writing)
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

    private var chips: NoteChips { NoteChips(friends: friends, photos: photos) }

    /// Every line's chips in one place, under the words, as they're typed.
    private var about: some View {
        let lines = store.typedLines
        let tags = chips.tags(lines, asksWho: true)
        let dates = chips.dates(lines, most: .max)
        return VStack(alignment: .leading, spacing: 0) {
            if !lines.isEmpty {
                NoteLine(tags: tags, dates: dates, offersSplit: toSplit(lines) != nil, addSpot: .always, act: act) {
                    EmptyView()
                }
                .transition(.opacity)
            }
        }
        .animation(NudgeMotion.settle, value: tags.map(\.id) + dates.map(\.shown))
    }

    /// Split into lines shows for a line of more than one sentence with a "Who?" or more than 2 people (spec 015, item
    /// 8).
    private func toSplit(_ lines: [NotePage.Line]) -> String? {
        lines.first { line in
            let tags = chips.tags([line], asksWho: true)
            let who = tags.contains { if case .who = $0.kind { true } else { false } }
            let people = tags.filter { if case .friend = $0.kind { true } else { false } }.count
            return (who || people > 2) && NotePageStore.sentences(line.text).count > 1
        }?.id
    }

    /// A tap in a chip's menu: sent for every line it's about, or a tray to pick from first. Tags are changed on the
    /// server, so what's typed is saved before.
    private func act(_ action: NoteLineAction) {
        let lines = store.typedLines
        if action == .split {
            typing = false
            if let line = toSplit(lines) { Task { await store.splitLine(line) } }
            return
        }
        let dates = chips.dates(lines, most: .max).map(\.shown)
        let offered = chips.offered(lines).mapValues { $0.map(\.id) }
        Task {
            guard await store.saveAll() else { return }
            ask(NotePage.Line.ask(action, of: store.typedLines, dates: dates, offered: offered))
        }
    }

    private func ask(_ asked: [(line: String, ask: NotePage.Line.Ask)]) {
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
            let from =
                store.typedLines.first { $0.id == asked[0].line }?.dates.first { $0.place == place }?.on ?? store.day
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
