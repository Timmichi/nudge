import Foundation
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
    private let api: Client
    /// Reads started, and the latest one showing, so an older read that finishes late never replaces a newer one.
    private var readsStarted = 0
    private var readShown = 0
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client) { self.api = api }

    /// The header's small line: whether today has a note yet.
    var countLine: String {
        guard case .loaded(let days, _) = state else { return "Your notes" }
        return days.first?.day == Self.today() ? "Written today" : "Nothing written today"
    }

    func load() async {
        readsStarted += 1
        let read = readsStarted
        do {
            let body = try await api.listNotes().ok.body.json
            guard read > readShown else { return }
            readShown = read
            state = .loaded(body.days.map(Self.day), more: body.more)
        } catch {
            guard !Task.isCancelled, read == readsStarted else { return }
            Self.log.error("GET /v1/notes failed: \(String(describing: type(of: error)), privacy: .public)")
            if case .loaded = state { return }
            state = .failed
        }
    }

    /// The next 30 days back, after the last one showing. A failed read leaves the list as it is; scrolling to its end
    /// again tries again.
    func loadMore() async {
        guard case .loaded(let days, more: true) = state, let last = days.last else { return }
        let read = readsStarted
        do {
            let body = try await api.listNotes(query: .init(before: last.day)).ok.body.json
            // A full read started meanwhile has the newest list; this older page would be stale beside it.
            guard read == readsStarted, case .loaded(let now, _) = state, now.last == last else { return }
            state = .loaded(now + body.days.map(Self.day), more: body.more)
        } catch {
            Self.log.error("GET /v1/notes?before failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    private static func day(_ day: Operations.listNotes.Output.Ok.Body.jsonPayload.daysPayloadPayload) -> NoteDay {
        NoteDay(day: day.day, title: day.title, firstWords: day.firstWords, faces: day.faces)
    }

    /// Today on this phone, YYYY-MM-DD.
    static func today(_ now: Date = .now) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
