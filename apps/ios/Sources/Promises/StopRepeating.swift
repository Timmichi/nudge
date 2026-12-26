import NudgeUI
import SwiftUI

/// "Stop repeating Gym with Priya?" (specs/016-repeats, rule 8; board "Exploring · repeats and new day", frame 11): from
/// its card, or after the second date in a row called off.
struct StopRepeatingSheet: View {
    let promise: PromiseItem
    let store: TodayStore

    var body: some View {
        NudgeSheet(
            title: "Stop repeating \(promise.sentence ?? promise.line)?",
            message: Self.message(promise.repeats?.words ?? "", todayStays: store.todayStays(promise))
        ) {
            VStack(spacing: NudgeSheetSpace.buttonGap) {
                NudgeButton("Stop repeating", kind: .stop) {
                    store.sheet = nil
                    Task { await store.stopRepeating(promise) }
                }
                NudgeButton("Keep it", kind: .choice) { store.sheet = nil }
            }
        }
    }

    /// What stays and what goes: "The Tuesdays" for "Every Tue", "The ones" for any other repeat. Today's is named only
    /// when there is one.
    nonisolated static func message(_ words: String, todayStays: Bool) -> String {
        let dates = weekday(words).map { "The \($0)s" } ?? "The ones"
        let what = todayStays ? "Today's promise stays. \(dates) after it go" : "\(dates) after today go"
        return what + ", and nothing counts against you."
    }

    /// "Tuesday" for "Every Tue", the server's words for one day a week; nil for any other repeat.
    nonisolated static func weekday(_ words: String) -> String? {
        ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
            .first { words == "Every \($0.prefix(3))" }
    }
}

extension TodayStore {
    /// The repeat has an open promise today, which Stop repeating leaves as it is. One just called off isn't.
    func todayStays(_ promise: PromiseItem) -> Bool {
        guard let today = board?.days.first, let repeats = promise.repeats else { return false }
        return today.open.contains { $0.promise?.repeats?.regularId == repeats.regularId }
    }

    /// What a stop is known by, so one waiting for Try again isn't dropped by an answer to the promise. Its Undo goes by
    /// `undoing` of this.
    static func repeating(_ promiseId: String) -> String { "\(promiseId)/repeat" }

    /// "Stop repeating…?" for the second date in a row called off, once the pill's Undo is gone: the sheet would cover
    /// it, and the server takes an Undo for only 10 s. Not after Undo, nor once another pill, sheet, tab or anything over
    /// this one has come: the next date called off asks again.
    func askToStop(_ promise: PromiseItem) {
        let (undone, shown, tab) = (undos, pillsShown, pill?.tab)
        Task {
            guard (try? await clock.sleep(for: NudgeMotion.undoWindow)) != nil else { return }
            guard undos == undone, pillsShown == shown, self.tab == tab, !covered, friendPage == nil, sheet == nil
            else { return }
            sheet = .stopRepeating(promise)
        }
    }

    /// Stop repeating: the dates after today go, this one too when it's one of them.
    func stopRepeating(_ promise: PromiseItem) async {
        guard let regularId = promise.repeats?.regularId else { return }
        let stays = todayStays(promise)
        let goes = board?.days.first.map { promise.day > $0.date } ?? false
        let started = ContinuousClock.now
        await save("Stop repeating", hiding: goes ? promise.id : nil, bubble: Self.repeating(promise.id)) { [api] in
            await RegularCalls.end(api, id: regularId)
        } then: { [weak self] _ in
            var undo = Self.undo(promise.id, UUID().uuidString, since: started)
            undo?.regularId = regularId
            self?.show(
                .note("Stopped repeating", detail: stays ? "Today's promise stays" : promise.line), undo: undo)
        }
    }
}
