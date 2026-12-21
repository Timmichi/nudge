import NudgeUI
import SwiftUI

/// "Did these happen yesterday?", or "Welcome back" after more than one day (frames `Sheet/check-in · open`,
/// `· picking`, `· ready`, `· after a No`, `· did it another day`, `· can't count`, `· reopened`, `· welcome back,
/// several days`): one card per thing left open, each with two answers, each saved on its tap (specs/008-stars-streak,
/// "Each tap counts"). Finish later closes it and the pill under the strip brings it back; once every row is answered
/// the footer is Back to Today. It never closes by itself.
struct CheckInSheet: View {
    let store: CheckInStore
    /// Today's Nudge day ("2026-12-15"), for the words and the day tiles.
    let today: String
    /// A friend's name, contact and rhythm by id, from Friends.
    let friend: (String) -> FriendItem?
    let photos: ContactPhotos
    let onLater: () -> Void
    let onBackToToday: () -> Void
    /// "Anything else happen? Tell Nudge…": the action bar's box.
    let onTellNudge: () -> Void

    private var severalDays: Bool { store.days.count > 1 }

    var body: some View {
        NudgeSheet(
            eyebrow: store.eyebrow(today: today), eyebrowTint: store.clears ? NudgeColor.maroon : NudgeColor.inkSoft,
            title: title
        ) {
            ForEach(store.rows) { row in
                CheckInCard(row: row, store: store, today: today, friend: row.friendId.flatMap(friend), photos: photos)
            }
            if severalDays {
                NudgeButton("Anything else happen? Tell Nudge…", systemImage: "mic", kind: .quiet, action: onTellNudge)
            }
            ForEach(store.days.filter { store.closedDays.contains($0.day) }) { day in
                Text(Self.closedWords(day)).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.ink)
            }
            Text(rule).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        } footer: {
            if store.done {
                NudgeButton("Back to Today", action: onBackToToday)
            } else {
                // Full width, so the footer's backing runs across the sheet over rows scrolled under it, as it does
                // behind a main button; alone, the quiet link's backing was a box over the note.
                NudgeButton(store.anySaved ? "Saved · Finish later" : "Finish later", kind: .quiet, action: onLater)
                    .frame(maxWidth: .infinity)
            }
        }
        // The header turning maroon comes with one soft tap (frame `Sheet/check-in · cleared`).
        .sensoryFeedback(.impact(flexibility: .soft), trigger: store.clears) { was, now in !was && now }
    }

    /// "Monday's check-in closed at 8:40 PM."
    static func closedWords(_ day: CheckInDay) -> String {
        "\(LocalDay.words(day.day, .dateTime.weekday(.wide)))'s check-in closed at \(CheckInStore.time(day.closesAt))."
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

/// One thing left open: the friend's face, what it was and what kind (or, once answered, what happened), its two
/// answers, and after a No on a promise "Still want to call Priya?". It never changes height on an answer, apart from
/// the question under a No.
private struct CheckInCard: View {
    let row: CheckInRow
    let store: CheckInStore
    let today: String
    let friend: FriendItem?
    let photos: ContactPhotos

    private var closed: Bool { store.closedDays.contains(row.day) }

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack(spacing: NudgeSpace.m) {
                if let friend {
                    FriendFace(name: friend.name, photo: photos.photo(for: friend.contactId), size: 38)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                    status
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: NudgeSpace.s) {
                ForEach(row.answers, id: \.self) { answer in
                    ChoicePill(answer.words, selected: store.shownAnswer(row) == answer, check: true) {
                        store.pick(answer, for: row)
                    }
                }
            }
            if let picked = store.shownThen(row) {
                StillWantPicks(
                    row: row, picked: picked, store: store, today: today, friendName: friend.map { plainName($0.name) })
            }
        }
        .disabled(closed)
        .padding(14)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.row).strokeBorder(NudgeColor.line))
    }

    /// The line under the title: what kind of thing it is; once answered, what happened ("Kept · ★ +80"); after a tap
    /// that didn't save, "Couldn't save · Try again".
    @ViewBuilder private var status: some View {
        if store.couldntSave[row.id] != nil {
            Button {
                store.retry(row)
            } label: {
                HStack(spacing: 0) {
                    Text("Couldn't save").foregroundStyle(NudgeColor.ink)
                    Text(" · Try again").foregroundStyle(NudgeColor.inkSoft)
                }
                .font(NudgeFont.pillDetail)
            }
            .buttonStyle(.plain)
        } else if let given = store.given[row.id], store.saving[row.id] == nil {
            Text(given.words(row: row, friendName: friend?.name)).font(NudgeFont.pillDetail)
                .foregroundStyle(NudgeColor.ink)
        } else {
            Text(line).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft)
        }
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
    /// The one day waiting has every row's answer saved and, as the server says, will clear with something done for a
    /// friend: the header turns maroon, "MONDAY ✓ CLEARED" (specs/008-stars-streak, "Finishing the check-in"). A change
    /// still saving keeps it as it was (so its haptic plays once, /code-review); a tap that didn't save takes it back.
    var clears: Bool {
        days.count == 1 && days[0].standing == .showedUp && couldntSave.isEmpty
            && rows.allSatisfy { given[$0.id] != nil }
    }

    /// The sheet's eyebrow: "MONDAY · 3 LEFT", "MONDAY · ALL ANSWERED", "MONDAY ✓ CLEARED"; after days away "MON, NOV
    /// 30 · AWAY SINCE WED".
    func eyebrow(today: String) -> String {
        guard days.count > 1, let first = days.first?.day else {
            let day = days.first.map { LocalDay.words($0.day, .dateTime.weekday(.wide)) } ?? ""
            if clears { return "\(day) ✓ cleared" }
            if allAnswered { return "\(day) · all answered" }
            return done ? "\(day) · closed" : "\(day) · \(left) left"
        }
        let now = LocalDay.words(today, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return "\(now) · away since \(LocalDay.words(first, .dateTime.weekday(.abbreviated)))"
    }

    /// The note once every row is answered: what the day comes to. One day waiting: cleared, missed (with what that
    /// does to the streak) or quiet; after days away, the quiet words.
    private var answeredWords: String {
        let quiet = "All answered and saved. Friends' pips update when you go back to Today."
        guard days.count == 1, let day = days.first else { return quiet }
        let name = LocalDay.words(day.day, .dateTime.weekday(.wide))
        switch day.standing {
        case .showedUp: return "\(name) is cleared. Your streak goes up when you go back to Today."
        case .missed:
            guard day.streak > 0 else { return "\(name) counts as missed." }
            return day.streakAtRisk
                ? "\(name) counts as missed, so your \(day.streak)-day streak ends. Clear today to start a new one."
                : "\(name) counts as missed. Your \(day.streak)-day streak is safe: clear today to keep it."
        case .quiet, .open: return quiet
        }
    }

    /// The sheet's note under its title: by when, about the soonest day that can be missed (main spec F7): "Answer by
    /// 8:40 PM, or Monday counts as missed." ("tomorrow 3:05 AM" when it closes after today, as the pill says). With
    /// only rows you can leave (a promise to yourself) nothing can be missed: "It closes at 8:40 PM." One day waiting
    /// starts "Your answers save as you tap."; after days away it's only the deadline (Tim, 2026-12-15: fewer words).
    /// With every row answered, what the day comes to (`answeredWords`).
    func noteWords(severalDays: Bool, now: Date) -> String {
        if allAnswered { return answeredWords }
        // Only days that closed meanwhile are left: their own line says so.
        if done { return "" }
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
        return severalDays ? deadline : "Your answers save as you tap. \(deadline)"
    }
}

extension CheckInGiven {
    /// What a saved answer did, in the row's line (specs/008-stars-streak, "Each tap counts"): "Kept · ★ +80",
    /// "Broken", "On today's board", "Done · ★ +40", "Kept on Sunday · ★ +40".
    func words(row: CheckInRow, friendName: String?) -> String {
        let what: String
        switch (answer, then) {
        case (.yes, _): what = row.kind == .promise ? "Kept" : "Done"
        case (.moveToToday, _): what = "On today's board"
        case (.skip, _): what = "Skipped"
        case (.no, .didItAnotherDay(let day?)):
            let weekday = LocalDay.words(day, .dateTime.weekday(.wide))
            what = day <= row.day ? "Kept on \(weekday)" : "Made up on \(weekday)"
        case (.no, .pickNewDay(let day?)): what = "Broken · again on \(LocalDay.words(day, .dateTime.weekday(.wide)))"
        case (.no, .remindMe): what = "Broken · reminder today"
        case (.no, .friendCancelled): what = "\(friendName.map(plainName) ?? "They") cancelled · No penalty"
        case (.no, _): what = "Broken"
        }
        return stars > 0 ? "\(what) · ★ +\(stars)" : what
    }
}
