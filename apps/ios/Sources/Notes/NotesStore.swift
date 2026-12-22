import Foundation
import NudgeUI
import Observation
import os

/// One day's note in the Notes list (GET /v1/notes).
struct NoteDay: Identifiable, Equatable {
    /// YYYY-MM-DD.
    let day: String
    /// "Monday, Dec 21", or the name you gave it.
    let title: String
    /// The start of its first line.
    let firstWords: String
    /// The friends its lines are tagged to.
    let faces: [String]
    var id: String { day }
}

/// The Notes list (spec 015, "What you can do" 1): your days with a note, newest first, 30 days a page. Read with
/// Today when the app opens and again each time the tab shows; a failed read keeps what's showing.
@MainActor @Observable final class NotesStore {
    enum State: Equatable {
        case loading
        case loaded([NoteDay], more: Bool)
        case failed
    }

    private(set) var state = State.loading
    /// The last read of older days failed: the end of the list shows Try again in place of the spinner.
    private(set) var moreFailed = false
    /// The day of a note just deleted, while "Deleted" and its Undo show over the list.
    private(set) var deleted: Deleted?

    struct Deleted: Equatable {
        let id = UUID()
        let day: String
        /// Undo didn't get through: the toast says so, with Try again.
        var undoFailed = false
    }
    /// Pages left with words still being sent, or that couldn't save, by day. Opening that day again gives back
    /// this page with its words, so a day never has two pages at once.
    private var open: [String: NotePageStore] = [:]
    private let api: Client
    /// Reads started, and the latest one showing, so an older read that finishes late never replaces a newer one.
    private var readsStarted = 0
    private var readShown = 0
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    private let clock: any Clock<Duration>
    /// Search on Notes (spec 015, "What you can do" 5): every line with the words typed, tagged or not.
    let found: NoteLinesStore

    init(api: Client, clock: any Clock<Duration> = ContinuousClock()) {
        self.api = api
        self.clock = clock
        found = NoteLinesStore("GET /v1/notes/search", read: NoteLinesStore.search(api, words: ""))
    }

    /// What Nudge knows about a friend, for their page.
    func knows(_ friendId: String) -> FriendKnowsStore { FriendKnowsStore(api: api, friendId: friendId) }

    /// The lines tagged to a friend, newest day first.
    func lines(of friendId: String) -> NoteLinesStore {
        NoteLinesStore("GET /v1/friends/:id/notes", read: NoteLinesStore.friend(api, id: friendId))
    }

    /// Search within a friend's lines.
    func search(_ words: String, of friendId: String) -> NoteLinesStore.Read {
        NoteLinesStore.search(api, words: words, friendId: friendId)
    }

    /// Searches all notes for the words typed.
    func search(_ words: String) async { await found.show(NoteLinesStore.search(api, words: words)) }

    /// The header's small line: whether today has a note yet.
    var countLine: String {
        guard case .loaded(let days, _) = state else { return "Your notes" }
        return days.first?.day == Self.today() ? "Written today" : "Nothing written today"
    }

    /// The pages left whose words didn't save, newest day first. The list says so, and opening one gives back its
    /// words, where Try again or Restore can save them.
    var unsaved: [NotePageStore] { open.values.filter { $0.problem != nil }.sorted { $0.day > $1.day } }

    /// Back from a page: its last words are sent, then the list is read again for them. Until they're sent, and
    /// after that if they couldn't be, opening its day again gives back this page.
    func left(_ page: NotePageStore) async {
        if page.deleted {
            if open[page.day] === page { open[page.day] = nil }
            showDeleted(page.day)
            await load()
            await found.reloadShown()
            return
        }
        open[page.day] = page
        await page.finish()
        if page.problem == nil, open[page.day] === page { open[page.day] = nil }
        await load()
        // Search stays open behind the page: its lines may have changed there.
        await found.reloadShown()
    }

    /// Undo on "Deleted": the note comes back from Recently deleted with all its lines.
    func undoDelete() async {
        guard let shown = deleted else { return }
        do {
            _ = try await api.restoreNote(path: .init(day: shown.day)).ok
            if deleted?.id == shown.id { deleted = nil }
            await load()
        } catch {
            Self.log.error(
                "POST /v1/notes/:day/restore failed: \(String(describing: type(of: error)), privacy: .public)")
            guard deleted?.id == shown.id, var failed = deleted else { return }
            failed.undoFailed = true
            show(failed)
        }
    }

    /// "Deleted" with Undo, for as long as other Undos show.
    private func showDeleted(_ day: String) { show(Deleted(day: day)) }

    /// Shows the toast for the undo window. "Couldn't restore your note" gets a window of its own and then goes too:
    /// the note still waits in Settings → Recently deleted, and the toast shouldn't hide "Couldn't save" for good.
    private func show(_ shown: Deleted) {
        deleted = shown
        Task { [clock] in
            try? await clock.sleep(for: NudgeMotion.undoWindow)
            if self.deleted == shown { self.deleted = nil }
        }
    }

    /// The page to open for a day: the one left with words not saved yet, or a new one.
    func page(_ day: String) -> NotePageStore { open[day] ?? NotePageStore(api: api, day: day) }

    func load() async {
        readsStarted += 1
        let read = readsStarted
        do {
            let body = try await api.listNotes().ok.body.json
            guard read > readShown else { return }
            readShown = read
            moreFailed = false
            state = .loaded(body.days.map(Self.day), more: body.more)
        } catch {
            guard !Task.isCancelled, read == readsStarted else { return }
            Self.log.error("GET /v1/notes failed: \(String(describing: type(of: error)), privacy: .public)")
            if case .loaded = state { return }
            state = .failed
        }
    }

    /// The next 30 days back, after the last one showing. A failed read leaves the list as it is, with Try again at its
    /// end.
    func loadMore() async {
        guard case .loaded(let days, more: true) = state, let last = days.last else { return }
        moreFailed = false
        do {
            let body = try await api.listNotes(query: .init(before: last.day)).ok.body.json
            // A full read that landed meanwhile and ends on another day shows its own end, which reads again from
            // there.
            guard case .loaded(let now, _) = state, now.last == last else { return }
            state = .loaded(now + body.days.map(Self.day), more: body.more)
        } catch {
            // Cancelled: the spinner left the screen, or the list now ends on another day and that read is out.
            guard !Task.isCancelled else { return }
            Self.log.error("GET /v1/notes?before failed: \(String(describing: type(of: error)), privacy: .public)")
            moreFailed = true
        }
    }

    private static func day(_ day: Operations.listNotes.Output.Ok.Body.jsonPayload.daysPayloadPayload) -> NoteDay {
        NoteDay(day: day.day, title: day.title, firstWords: day.firstWords, faces: day.faces)
    }

    /// Today on this phone as Nudge counts it, YYYY-MM-DD: the day starts at 3 AM, so at 1 AM it's still yesterday.
    static func today(_ now: Date = .now) -> String { NudgeDay.of(now) }
}
