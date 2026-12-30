import Foundation
import NudgeUI

/// What the story saves once you sign in, and the reminder after its last screen (specs/019-first-setup, "Rules").
extension StoryFlow {
    var picks: SetupPicks {
        var friend = friend
        friend.hopes = Hope.care.filter(care.contains)
        friend.rhythmDays = rhythmDays
        return SetupPicks(
            friend: friend, hopes: Hope.allCases.filter(hopes.contains), news: note, did: textedAt.map { _ in .text },
            didOn: textedAt.map { NudgeDay.of($0) } ?? today, missed: missed)
    }

    /// The line in your notes: "Interview on Thursday, Dec 31". A date, as "tomorrow" is wrong by the next day.
    var note: String {
        let typed = typedNews.trimmingCharacters(in: .whitespacesAndNewlines)
        let thing = news == .other ? typed : news?.inANote ?? ""
        guard !thing.isEmpty, let newsDay else { return thing }
        return "\(thing) on \(LocalDay.words(newsDay, .dateTime.weekday(.wide).month(.abbreviated).day()))"
    }

    /// Your friend and what you did are saved, while your notes or someone you miss may not be.
    var isSaved: Bool { saving?.isKept == true }

    /// Saves what isn't saved yet, then goes on to the day Nudge is back.
    func save(to api: Client) async {
        let saving = saving ?? SetupSaving(picks, api: api)
        self.saving = saving
        await saving.save()
        if saving.crisisShown {
            saving.crisisShown = false
            crisisShown = true
            // The reminder and its text would say those words again.
            forgetNews()
        }
        if case .saved = saving.state, step == .signIn { go(to: .goodbye) }
    }

    /// The first part that isn't saved, as in "Couldn't save Leo": the others wait for it.
    func words(for parts: [SetupSaving.Part]) -> String {
        switch parts.first {
        case .news: "what's coming up with \(name)"
        case .did: "that you texted \(name)"
        case .missed: missed.map { plainName($0.firstName) } ?? "someone you miss"
        case .friend, nil: name
        }
    }

    /// Signed out before it was all saved: the next sign-in saves what's picked by then, to whichever account that is.
    func signedOut() { saving = nil }

    /// The reminder for the day Nudge is back, as the last screen says it. False when it couldn't be saved.
    func save(
        _ comeback: StoryComeback, tellsMe: Bool, to api: Client, retryPause: Duration = .seconds(2)
    ) async -> Bool {
        let friendId: String? =
            switch comeback.about {
            case .friend: saving?.friend?.id
            case .missed: saving?.missed?.id
            case .nobody: nil
            }
        let draft = comeback.draft(friendId: friendId, tellsMe: tellsMe, at: now())
        let answer = await Saving.send("Setup's reminder", pause: retryPause, clock: ContinuousClock()) {
            [reminderId] in
            await ReminderCalls.make(api, actionId: reminderId.uuidString.lowercased(), draft)
        }
        if case .saved = answer { return true }
        return false
    }
}

extension StoryComeback {
    /// An ordinary reminder. One whose time has gone waits in today's tray, with no notification.
    func draft(friendId: String?, tellsMe: Bool, at now: Date) -> ReminderDraft {
        let today = StoryTime.today(now)
        let isOver = (reminder.day, reminder.hour) <= (today, StoryTime.hour(now))
        let ping = ReminderItem.Ping(day: reminder.day, time: String(format: "%02d:00", reminder.hour))
        return ReminderDraft(
            what: TypedLimit(most: 140, counterFrom: 140).fitted(what), details: details, friendId: friendId,
            happensOn: isOver ? today : reminder.day, pings: tellsMe && !isOver ? [ping] : [])
    }
}

extension StoryNews {
    /// Nil for what you typed, and for "I'm not sure", which saves no note.
    fileprivate var inANote: String? {
        switch self {
        case .trip: "Trip"
        case .interview: "Interview"
        case .exam: "Exam"
        case .job: "New job"
        case .move: "Moving"
        case .other, .unsure: nil
        }
    }
}
