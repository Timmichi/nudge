import NudgeUI
import SwiftUI

/// A note on its own page (spec 015, "One running list"; board "Notes, every step", 2 to 6): a blank one to write a new
/// note on, or one from the list. The day, then its words as one text, each line with who it's about and its dates under
/// it. It saves a moment after typing stops, and says so by the day; there's nothing to tap to keep it.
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
    /// What Edit scrolls to the foot of.
    private static let words = "words"

    var body: some View {
        ScrollViewReader { page in
            ScrollView {
                content.padding(.horizontal, NudgeChrome.headerSide).padding(.bottom, NudgeSpace.xxl)
            }
            // Edit on a long note grows with its last line and the chips under it over the keyboard, where you go on.
            .onScrollGeometryChange(for: [CGFloat].self) {
                [$0.contentSize.height, $0.containerSize.height]
            } action: { _, _ in
                guard keyboard.field(for: store) != nil else { return }
                page.scrollTo(Self.words, anchor: .bottom)
                // Again once the page is laid out: iOS can skip a change that comes while it scrolls.
                Task { page.scrollTo(Self.words, anchor: .bottom) }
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
        .crisisScreen(isPresented: $store.crisisShown, speaking: speaking)
        .grownNote(from: store.isNew && !store.hasWords && store.starter == nil ? NoteZoom.newNote : store.id) {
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
            NoteField(
                page: store, chips: chips.rows(store.typedLines), act: act, typing: $typing, keyboard: keyboard,
                grown: grown
            )
            .limited(words, to: limit)
            // As much as iOS leaves under a cursor.
            .padding(.bottom, 3)
            .id(Self.words)
            LimitCounter(text: store.text, limit: limit)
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

    // MARK: Who each line is about, and its dates

    private var chips: NoteChips { NoteChips(friends: friends, photos: photos) }

    /// A tap in a chip's menu under a line: sent, or a tray to pick from first. Tags are changed on the server, so what's
    /// typed is saved before.
    private func act(_ action: NoteLineAction, on id: String) {
        if action == .split {
            typing = false
            Task { await store.splitLine(id) }
            return
        }
        guard let line = store.typedLines.first(where: { $0.id == id }) else { return }
        // As its menu showed them.
        let offered = chips.offered([line]).mapValues { $0.map(\.id) }
        let shown = chips.dates([line]).map(\.shown)
        Task {
            guard await store.saveAll(), let line = store.typedLines.first(where: { $0.id == id }) else { return }
            let asks = line.asks(action, offered: offered, shown: shown)
            send(asks.compactMap { if case .send(let change) = $0 { .init(line: id, change: change) } else { nil } })
            let places: [Int] = asks.compactMap { if case .pickDay(let place) = $0 { place } else { nil } }
            if case .pickWho(let replacing)? = asks.first {
                typing = false
                tray = .who(lines: [id], replacing: replacing)
            } else if case .pickAnswer(let said)? = asks.first {
                typing = false
                tray = .answer(line: id, said: said)
            } else if let first = places.first {
                typing = false
                tray = .day(
                    places.map { .init(line: id, place: $0) },
                    from: line.dates.first { $0.place == first }?.on ?? store.day)
            }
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
                case .answer(let line, let said):
                    let tag = NotePage.Line.unsureTag(said)
                    Task {
                        // Words changed behind the tray are saved first: the "Who?" may have gone with them.
                        _ = await store.saveAll()
                        let saved = store.saved(line)
                        guard saved.ask(.answer(tag)) != nil, let change = saved.picked(picked, replacing: tag) else {
                            return
                        }
                        send([.init(line: line, change: change)])
                    }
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
