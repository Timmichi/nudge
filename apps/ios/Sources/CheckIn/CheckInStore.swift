import Foundation
import NudgeUI
import Observation

/// The morning check-in (specs/008-stars-streak, "The morning check-in"): what waits for an answer, what's picked for
/// each, and sending it all with Open Today.
@MainActor @Observable final class CheckInStore {
    /// Open Today opens it by then; what isn't saved goes on in the background.
    private static let longestWait = Duration.seconds(4)

    private(set) var questions: [CheckInQuestion] = []
    private(set) var picks: [String: CheckInPick] = [:]
    private(set) var isSending = false
    var shown = false
    /// Opens by itself on the next read that finds something: the first of a launch, and of each return to the app.
    var opensOnNextRead = true
    /// The last read didn't get through.
    private var couldntRead = false
    /// It may still open by itself. A read that failed ends its turn, so it doesn't hold back what waits for it.
    var mayOpen: Bool { opensOnNextRead && !couldntRead }
    /// The flame's full screens wait: it may still open, or answers kept on the phone are going out and can change them.
    var goesFirst: Bool { mayOpen || sending != nil }
    /// Answers kept on the phone went out on a read: Today, loading at the same time, may have missed them.
    var sentLater: (() -> Void)?

    private let source: any CheckInSource
    private let clock: any Clock<Duration>
    private let dayNow: () -> String
    private let unsent: UnsentList<CheckInSend>
    private var reads = 0
    private var sending: Task<Bool, Never>?

    /// - Parameters:
    ///   - account: who's signed in: the answers kept on this phone are theirs alone.
    ///   - today: today's Nudge day, "2026-12-31".
    init(
        source: any CheckInSource, account: String, defaults: UserDefaults = .standard,
        clock: any Clock<Duration> = ContinuousClock(), today: @escaping () -> String
    ) {
        self.source = source
        self.clock = clock
        dayNow = today
        unsent = UnsentList(key: "check-in-\(account)", defaults: defaults)
    }

    var today: String { dayNow() }

    /// Today's Nudge day. Today's page may still show yesterday after a night in the background, and staging's "Next
    /// day" puts it ahead of the clock, so the later of the two.
    static func today(shown: String?, now: Date = .now) -> String { max(shown ?? "", NudgeDay.of(now)) }

    /// Every question has all that Open Today sends.
    var isAnswered: Bool {
        !questions.isEmpty && questions.allSatisfy { picks[$0.id]?.isReady(for: $0, today: today) == true }
    }

    // MARK: Reading

    /// What waits for an answer, less what's answered and still on its way. One that couldn't be read changes nothing.
    func read() async {
        reads += 1
        let mine = reads
        couldntRead = false
        if await sendUnsent() { sentLater?() }
        let read = await source.waiting()
        guard mine == reads else { return }
        couldntRead = read == nil
        guard let waiting = read else { return }
        let onTheirWay = Set(unsent.all.map(\.rowId))
        take(CheckInQuestion.of(waiting.filter { !onTheirWay.contains($0.id) }))
        guard opensOnNextRead else { return }
        opensOnNextRead = false
        if !questions.isEmpty { shown = true }
    }

    /// Answered elsewhere while it's open: nothing is left to ask, so it closes. Its rows stay while it slides away.
    private func take(_ now: [CheckInQuestion]) {
        if shown && now.isEmpty {
            shown = false
            return
        }
        picks = shown ? picks.filter { id, _ in now.contains { $0.id == id && questions.contains($0) } } : [:]
        questions = now
    }

    // MARK: Picking

    func pick(_ answer: CheckInAnswer, for question: CheckInQuestion) {
        set(CheckInPick(answer: answer), for: question)
    }

    /// What you did for a friend who was due.
    func pick(_ kind: CountsAs, for question: CheckInQuestion) {
        var pick = CheckInPick(answer: .yes)
        pick.countsAs = kind
        set(pick, for: question)
    }

    /// The day you did it.
    func pick(day: String, for question: CheckInQuestion) {
        guard var pick = picks[question.id] else { return }
        pick.doneOn = day
        set(pick, for: question)
    }

    /// One date of a repeating promise, ticked or unticked. With none ticked it's unanswered again.
    func tick(_ date: String, for question: CheckInQuestion) {
        var pick = picks[question.id].flatMap { $0.answer == .yes ? $0 : nil } ?? CheckInPick(answer: .yes)
        pick.dates.formSymmetricDifference([date])
        set(pick.dates.isEmpty ? nil : pick, for: question)
    }

    /// Change: back to the first question.
    func clear(_ question: CheckInQuestion) { set(nil, for: question) }

    /// "I didn't do the rest": Didn't for each with no answer yet.
    func didNotDoTheRest() {
        for question in questions where picks[question.id] == nil { pick(.notYet, for: question) }
    }

    func clearAll() {
        guard !isSending else { return }
        picks = [:]
    }

    private func set(_ pick: CheckInPick?, for question: CheckInQuestion) {
        guard !isSending else { return }
        picks[question.id] = pick
    }

    // MARK: Sending

    /// Sends every answer and opens Today. With no connection Today still opens, and the answers go out later.
    func openToday() async {
        guard isAnswered, !isSending else { return }
        // A read already on its way would bring back what's answered here.
        reads += 1
        // Due days first: a promise you kept also answers that friend's due day, and takes the question away.
        let ordered = questions.filter { $0.kind == .dueDay } + questions.filter { $0.kind == .promise }
        unsent.add(
            ordered.flatMap { question in
                question.rows.compactMap { row in
                    picks[question.id].map {
                        CheckInSend(
                            actionId: UUID().uuidString, day: row.day, bubbleId: row.bubbleId, friendId: row.friendId,
                            given: $0.given(for: row, in: question))
                    }
                }
            })
        isSending = true
        let waiting = Task { [clock] in
            guard (try? await clock.sleep(for: Self.longestWait)) != nil else { return }
            leave()
        }
        await sendUnsent()
        waiting.cancel()
        leave()
    }

    private func leave() {
        guard isSending else { return }
        isSending = false
        shown = false
    }

    /// Sends what's kept on the phone, in order, one at a time, and says whether any was saved. It stops at the first
    /// that doesn't get through.
    @discardableResult func sendUnsent() async -> Bool {
        if let sending { return await sending.value }
        guard !unsent.all.isEmpty else { return false }
        let task = Task {
            defer { sending = nil }
            // Answered on another phone since, or too long ago to ask: the server would let this one replace it.
            guard let waiting = await source.waiting() else { return false }
            let rows = Set(waiting.map(\.id))
            unsent.keep { rows.contains($0.rowId) }
            var saved = false
            var tried: Set<String> = []
            while let next = unsent.all.first(where: { !tried.contains($0.actionId) }) {
                tried.insert(next.actionId)
                switch await source.answer(next) {
                case .saved(let stars):
                    unsent.remove(next.id)
                    saved = true
                    NotificationCenter.default.post(name: StarsNow.moved, object: stars)
                case .refused: unsent.remove(next.id)
                case .serverError: continue
                case .failed: return saved
                }
            }
            return saved
        }
        sending = task
        return await task.value
    }

    /// Answers kept on this phone.
    var unsentCount: Int { unsent.all.count }

    /// Signing out: the answers kept on this phone go.
    func forget() { unsent.forget() }
}
