import NudgeUI
import SwiftUI

/// A note on its own screen (spec 015, "One running list"; board "Notes as one list", 4): back, the day as a small
/// label, its words, then who it's about and its dates. Every line is typed in place; Return starts a new line, and the
/// note saves a moment after typing stops.
struct NotePageView: View {
    @State var store: NotePageStore
    let friends: FriendsStore
    let photos: ContactPhotos
    /// Back to the list: what was typed is sent, and a note that couldn't save is kept.
    let left: (NotePageStore) async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// The line with the keyboard, by id.
    @FocusState private var typing: String?
    /// The note is being written. Follows `typing` in an animation of its own: the keyboard's focus changes without one.
    @State private var writing = false
    /// The friend or day tray a chip's menu opened.
    @State private var tray: NoteLineTray.Pick?

    var body: some View {
        ScrollView {
            content.padding(.horizontal, NudgeSpace.page).padding(.bottom, NudgeSpace.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .pageBar(side: NudgeSpace.page, top: NudgeSpace.s, bottom: NudgeSpace.l) {
            Chip(systemImage: "chevron.left", label: "Notes") { dismiss() }
            Spacer()
            Menu {
                Button("Delete note", systemImage: "trash", role: .destructive) {
                    typing = nil
                    Task { await delete() }
                }
            } label: {
                Chip(systemImage: "ellipsis", label: "More")
            }
            .buttonStyle(.plain)
            // A second Delete note while the first is out would send it twice.
            .disabled(store.deleting)
        }
        .nudgeSoftPage()
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottom) { problem.padding(.bottom, NudgeSpace.l).padding(.horizontal, NudgeSpace.l) }
        .overlay(alignment: .bottom) { trayShown }
        .animation(NudgeMotion.settle, value: tray)
        .fullScreenCover(isPresented: $store.crisisShown) { CrisisScreen { store.crisisShown = false } }
        .task { await store.load() }
        .onChange(of: typing) { left, now in
            if let left { store.leave(left) }
            withAnimation(NudgeMotion.settle) { writing = now != nil }
        }
        .onChange(of: store.moved) { _, moved in if let moved, typing == moved.from { typing = moved.to } }
        // Whatever waits for the pause is saved on the way out, and when the app goes to the background.
        .onDisappear { if !store.deleted { Task { await left(store) } } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { Task { await store.flush() } } }
    }

    /// The list drops the note before it's back on screen, so nothing moves under the reader.
    private func delete() async {
        guard await store.delete() else { return }
        Task { await left(store) }
        dismiss()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            NoteDayLabel(NoteDays.label(store.day, today: NudgeDay.of(.now)))
            VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
                ForEach(store.lines) { line in
                    if shows(line) {
                        TextField(placeholder(line), text: words(line.id), axis: .vertical)
                            .font(NoteLineFont.page).lineSpacing(NoteLineFont.pageSpacing)
                            .foregroundStyle(NudgeColor.ink)
                            .focused($typing, equals: line.id)
                            .transition(typing == line.id ? .identity : Self.lastLine)
                    }
                }
            }
            whole
            // The empty room under a short note: a tap goes on writing it.
            Color.clear.frame(height: 200).contentShape(Rectangle()).accessibilityHidden(true)
                .onTapGesture { typing = store.lines.last { !$0.isBlank }?.id ?? store.lines.last?.id }
        }
        .animation(NudgeMotion.settle, value: store.page.lines)
    }

    /// The empty last line, where new words go, shows only while the note is being written, or when it has no others.
    private func shows(_ line: NotePageStore.Typed) -> Bool {
        writing || !line.text.isEmpty || store.lines.count == 1
    }

    /// "Add a line" shows once the chips under it have moved down, and goes before they move up.
    private static let lastLine = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.16)),
        removal: .opacity.animation(.easeOut(duration: 0.08)))

    private func placeholder(_ typed: NotePageStore.Typed) -> String {
        guard store.lines.count > 1 else { return "What's new?" }
        return typed.id == store.lines.last?.id ? "Add a line" : ""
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
            typing = nil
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
            typing = nil
            tray = .who(lines: asked.map(\.line), replacing: replacing)
        case .pickDay(let place):
            typing = nil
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

    private func words(_ id: String) -> Binding<String> {
        Binding {
            store.lines.first { $0.id == id }?.text ?? ""
        } set: { typed in
            if let next = store.type(typed, into: id) { typing = next }
        }
    }

    /// The split's Undo, or why the note isn't saved, over the bottom of the page.
    @ViewBuilder private var problem: some View {
        // A save that failed says so over Undo. Undo shows over a menu change that failed earlier, which comes back
        // once Undo goes.
        if let split = store.split, store.problem == nil || store.changeFailed {
            Toast("Split into \(split.pieces.count) lines", undo: { Task { await store.undoSplit() } }).id(split.id)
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
