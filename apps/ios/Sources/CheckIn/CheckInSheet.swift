import NudgeUI
import SwiftUI

/// "Did these happen yesterday?", or "Welcome back" after more than one day (frames `Sheet/check-in · open`,
/// `· picking`, `· ready`, `· after a No`, `· welcome back, several days`): one card per thing left open, each with two
/// answers. Submit stays faded until every row has one; Later closes it and the pill under the strip brings it back.
struct CheckInSheet: View {
    let store: CheckInStore
    /// Today's Nudge day ("2026-12-15"), for the words and the day tiles.
    let today: String
    /// A friend's name, contact and rhythm by id, from Friends.
    let friend: (String) -> FriendItem?
    let photos: ContactPhotos
    let onLater: () -> Void
    let onSubmit: () -> Void
    /// "Anything else happen? Tell Nudge…": the action bar's box.
    let onTellNudge: () -> Void

    private var severalDays: Bool { store.days.count > 1 }

    var body: some View {
        NudgeSheet(eyebrow: eyebrow, title: title) {
            ForEach(store.rows) { row in
                CheckInCard(row: row, store: store, today: today, friend: row.friendId.flatMap(friend), photos: photos)
            }
            if severalDays {
                NudgeButton("Anything else happen? Tell Nudge…", systemImage: "mic", kind: .quiet, action: onTellNudge)
            }
            Text(rule).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            if store.failed {
                Text("Couldn't reach Nudge, so nothing was settled. Try again.").font(NudgeFont.pillDetail)
                    .foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton(
                store.left == 0 ? "Submit" : "Submit · \(store.left) left", isLoading: store.submitting,
                action: onSubmit
            )
            .disabled(!store.canSubmit)
            NudgeButton("Later", kind: .quiet, action: onLater)
        }
    }

    /// "MONDAY · 3 LEFT"; after days away "MON, NOV 30 · AWAY SINCE WED".
    private var eyebrow: String {
        guard severalDays, let first = store.days.first?.day else {
            let day = store.days.first.map { LocalDay.words($0.day, .dateTime.weekday(.wide)) } ?? ""
            return "\(day) · \(store.left) left"
        }
        let now = LocalDay.words(today, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return "\(now) · away since \(LocalDay.words(first, .dateTime.weekday(.abbreviated)))"
    }

    private var title: String {
        if severalDays { return "Welcome back. Did these happen?" }
        guard let day = store.days.first?.day, day != LocalDay.adding(-1, to: today) else {
            return "Did these happen yesterday?"
        }
        return "Did these happen on \(LocalDay.words(day, .dateTime.weekday(.wide)))?"
    }

    private var rule: String { store.noteWords(severalDays: severalDays, now: .now) }
}

/// One thing left open: the friend's face, what it was and what kind, its two answers, and after a No on a promise
/// "Still want to call Priya?".
private struct CheckInCard: View {
    let row: CheckInRow
    let store: CheckInStore
    let today: String
    let friend: FriendItem?
    let photos: ContactPhotos

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack(spacing: NudgeSpace.m) {
                if let friend {
                    FriendFace(name: friend.name, photo: photos.photo(for: friend.contactId), size: 38)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                    Text(line).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: NudgeSpace.s) {
                ForEach(row.answers, id: \.self) { answer in
                    ChoicePill(answer.words, selected: store.answers[row.id] == answer, check: true) {
                        store.pick(answer, for: row)
                    }
                }
            }
            if store.answers[row.id] == .no, let picked = store.stillWant[row.id] {
                StillWantPicks(row: row, picked: picked, store: store, today: today, friendName: friend?.name)
            }
        }
        .padding(14)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.row).strokeBorder(NudgeColor.line))
    }

    /// "Promise · No counts as broken", "Rhythm · every 2 weeks", "Just in time", "Birthday"; after days away, with the
    /// day.
    private var line: String {
        let day = LocalDay.words(row.day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let several = store.days.count > 1
        switch row.kind {
        case .promise:
            if friend == nil { return several ? "Promise to yourself · \(day)" : "Promise to yourself · no cost" }
            return several ? "Promise · \(day)" : "Promise · No counts as broken"
        case .rhythm:
            if several { return "Rhythm · \(day)" }
            return "Rhythm · \(Rhythm.words(friend?.rhythmDays).lowercased())"
        case .justInTime:
            return several ? "Just in time · \(day)" : "Just in time"
        case .birthday:
            return several ? "Birthday · \(day)" : "Birthday"
        }
    }
}

extension CheckInStore {
    /// The sheet's note under its title: by when, about the soonest day that can be missed (main spec F7): "Answer by
    /// 8:40 PM, or Monday counts as missed." ("tomorrow 3:05 AM" when it closes after today, as the pill says). Each
    /// day closes on its own even without Submit (from CodeRabbit). With only rows you can leave (a promise to
    /// yourself) nothing can be missed: "It closes at 8:40 PM." One day waiting starts "Nothing counts until you
    /// submit."; after days away it's only the deadline (Tim, 2026-12-15: fewer words).
    func noteWords(severalDays: Bool, now: Date) -> String {
        let deadline: String
        if let missable = soonestMissable {
            let by = [Self.dayWord(missable.closesAt, now: now), Self.time(missable.closesAt)].compactMap { $0 }
            let day = LocalDay.words(missable.day, .dateTime.weekday(.wide))
            deadline = "Answer by \(by.joined(separator: " ")), or \(day) counts as missed."
        } else if let closes = closesAt {
            let at = [Self.dayWord(closes, now: now), "at \(Self.time(closes))"].compactMap { $0 }
            deadline = "It closes \(at.joined(separator: " "))."
        } else {
            deadline = ""
        }
        return severalDays ? deadline : "Nothing counts until you submit. \(deadline)"
    }
}
