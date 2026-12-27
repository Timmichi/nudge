import NudgeUI
import SwiftUI

/// The check-in (specs/008-stars-streak, "The check-in"; boards b3 and b4): one card per promise nobody ticked off and
/// per friend whose due day passed. A tap picks an answer and Save sends what's picked. Finish later closes it and the
/// "2 to answer" pill brings it back; once every question is answered the footer is Back to Today.
struct CheckInSheet: View {
    let store: CheckInStore
    /// Today's Nudge day ("2026-12-31").
    let today: String
    /// The flame's days while it burns or is paused, which letting go would put out; else 0.
    let flameDays: Int
    let photos: ContactPhotos
    let close: () -> Void

    var body: some View {
        NudgeSheet(
            title: CheckInStore.greeting(hour: Calendar.current.component(.hour, from: .now)),
            message: store.intro(today: today)
        ) {
            ForEach(store.questions) { question in
                CheckInQuestionCard(
                    question: question, store: store, today: today, flameDays: flameDays, photos: photos)
            }
        } footer: {
            if store.done {
                NudgeButton("Back to Today", action: close)
                // Finish later's room stays, so the sheet doesn't shrink and move the cards as it saves.
                NudgeButton("Finish later", kind: .quiet, action: close).hidden()
            } else {
                NudgeButton("Save", isLoading: store.isSaving, action: store.save)
                    .disabled(!store.canSave && !store.isSaving)
                NudgeButton("Finish later", kind: .quiet, action: close).disabled(store.isSaving)
            }
        }
        .nudgeSheetStaysOpen(store.isSaving)
    }
}

private struct CheckInQuestionCard: View {
    let question: CheckInQuestion
    let store: CheckInStore
    let today: String
    let flameDays: Int
    let photos: ContactPhotos
    /// The kinds behind More show.
    @State private var more = false

    private static let first: [CountsAs] = [.text, .call, .meetUp]
    private static let rest: [[CountsAs]] = [[.play, .give, .help], [.thinkOfThem]]

    private var picked: CheckInPick? { store.shownPick(question) }
    private var quiet: String? { store.quiet(question) }

    var body: some View {
        CheckInCard(
            question.words(today: today), detail: detail, name: question.rows[0].name,
            photo: photos.photo(for: question.rows[0].contactId), answers: answers, warning: warning,
            tryAgain: tryAgain
        )
        .disabled(quiet != nil)
        .opacity(quiet == nil ? 1 : 0.55)
    }

    /// Once it's saved it has happened, so there's nothing left to warn about.
    private var warning: String? {
        store.picks[question.id]?.answer == .letGo ? question.letGoWarning(flame: flameDays) : nil
    }

    private var tryAgain: (() -> Void)? {
        store.couldntSave.contains(question.id) ? { store.save() } : nil
    }

    private var detail: String {
        if let quiet { return quiet }
        if store.pickAgain.contains(question.id) { return "Couldn’t save. Pick again." }
        return question.detail(picked)
    }

    private var answers: [[CheckInCard.Answer]] {
        guard question.kind == .promise else {
            return [[answer(.yes), answer(.notYet)]] + (picked?.answer == .yes ? whatYouDid : [])
        }
        return [[answer(.yes), answer(.notYet)]] + (picked?.answer == .yes ? dates : [])
            + [[answer(.cancelled), answer(.letGo)]]
    }

    private func answer(_ answer: CheckInAnswer) -> CheckInCard.Answer {
        .init(question.words(answer), picked: picked?.answer == answer) { store.pick(answer, for: question) }
    }

    private var whatYouDid: [[CheckInCard.Answer]] {
        let open = more || picked?.countsAs.map { !Self.first.contains($0) } == true
        // More stays where it is, so the three beside it don't move when it opens.
        let more = CheckInCard.Answer("More", picked: false) { self.more.toggle() }
        return [Self.first.map(kind) + [more]] + (open ? Self.rest.map { $0.map(kind) } : [])
    }

    private func kind(_ kind: CountsAs) -> CheckInCard.Answer {
        .init(kind.did, picked: picked?.countsAs == kind) { store.pick(kind, for: question) }
    }

    /// The missed dates to tick, three across.
    private var dates: [[CheckInCard.Answer]] {
        let all = question.dates.map { date in
            CheckInCard.Answer(
                LocalDay.words(date, .dateTime.weekday(.abbreviated).day()),
                picked: picked?.dates.contains(date) == true
            ) { store.tick(date, for: question) }
        }
        return stride(from: 0, to: all.count, by: 3).map { Array(all[$0..<min($0 + 3, all.count)]) }
    }
}
