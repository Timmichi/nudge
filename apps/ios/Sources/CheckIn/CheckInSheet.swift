import NudgeUI
import SwiftUI

/// The morning check-in (specs/008-stars-streak, "The morning check-in"; board "How did yesterday go?"): what you
/// promised and who was due, each answered in one row, and what the answers do to the flame. It opens before Today, and
/// only Open Today closes it.
struct CheckInSheet: View {
    let store: CheckInStore
    /// The flame and its days; nil until Today has loaded.
    let flame: Flame?
    let flameDays: Int
    let photos: ContactPhotos
    /// A friend's name, for those who are late and not asked about here.
    let friendName: (String) -> String?

    private var words: CheckInWords {
        CheckInWords(questions: store.questions, picks: store.picks, today: store.today)
    }

    var body: some View {
        NudgeSheet {
            VStack(spacing: 10) {
                CheckInTop(words.title, line: words.line)
                    // In the place of a sheet's own title, which this sheet doesn't have.
                    .padding(.top, -NudgeSheetSpace.between)
                ForEach(store.questions) { CheckInRowView(question: $0, store: store, photos: photos) }
            }
        } footer: {
            VStack(spacing: 10) {
                flameLine
                VStack(spacing: 0) {
                    NudgeButton("Open Today", isLoading: store.isSending) { Task { await store.openToday() } }
                        .disabled(!store.isAnswered)
                    NudgeButton(words.link, kind: .quiet) {
                        if store.questions.allSatisfy({ store.picks[$0.id] != nil }) {
                            store.clearAll()
                        } else {
                            store.didNotDoTheRest()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var flameLine: some View {
        if let flame {
            let line = words.flame(flame, days: flameDays, name: friendName)
            CheckInFlame(
                line.words, days: flameDays, isOut: flame.state == .out, warns: line.warns,
                room: words.flameRoom(flame, days: flameDays, name: friendName))
        } else {
            CheckInFlame("", days: 0).hidden()
        }
    }
}

/// One question's row. A second question ("Which day?", what you did, what now) takes the first one's place.
private struct CheckInRowView: View {
    /// What people do most comes first; the rest scrolls into view.
    private static let kinds: [CountsAs] = {
        let first: [CountsAs] = [.text, .call, .meetUp, .play]
        return first + CountsAs.onAtFirst.filter { !first.contains($0) }
    }()

    let question: CheckInQuestion
    let store: CheckInStore
    let photos: ContactPhotos

    private var pick: CheckInPick? { store.picks[question.id] }
    private var days: [String] { question.daysToPick(today: store.today) }

    var body: some View {
        let friend = question.friends[0]
        CheckInAsk(
            question.title, line: question.line(pick, today: store.today),
            change: asksMore ? { store.clear(question) } : nil,
            name: friend.name, photo: photos.photo(for: friend.contactId), answers: answers)
    }

    /// Whether a second question took the first one's place, so Change goes back.
    private var asksMore: Bool {
        guard let pick, question.dates.isEmpty else { return false }
        if question.kind == .dueDay { return pick.answer == .yes }
        return pick.answer != .yes || !days.isEmpty
    }

    private var answers: CheckInAsk.Answers {
        if !question.dates.isEmpty { return .even(dates) }
        guard asksMore, let pick else {
            return .even([answer("Did it", .yes), answer("Didn’t", .notYet)])
        }
        guard pick.answer == .yes else {
            return .scrolling([
                answer("Do it today", .notYet), answer(question.cancelled, .cancelled), answer("Let it go", .letGo),
            ])
        }
        guard question.kind == .promise || (pick.countsAs != nil && !days.isEmpty) else { return .scrolling(kinds) }
        return .even(
            days.map { day in
                .init(CheckInQuestion.short(day), picked: pick.doneOn == day) { store.pick(day: day, for: question) }
            })
    }

    private func answer(_ title: String, _ answer: CheckInAnswer) -> CheckInAsk.Answer {
        .init(title, picked: pick?.answer == answer) { store.pick(answer, for: question) }
    }

    private var kinds: [CheckInAsk.Answer] {
        Self.kinds.map { kind in
            .init(kind.did, systemImage: kind.systemImage, stars: kind.stars, picked: pick?.countsAs == kind) {
                store.pick(kind, for: question)
            }
        }
    }

    /// A repeating promise's missed dates, each ticked on its own, or None.
    private var dates: [CheckInAsk.Answer] {
        question.dates.map { date in
            .init(CheckInQuestion.short(date), picked: pick?.dates.contains(date) == true) {
                store.tick(date, for: question)
            }
        } + [answer("None", .notYet)]
    }
}
