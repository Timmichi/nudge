import NudgeUI
import SwiftUI

/// What the "How it repeats" tray over a promise's or a reminder's card holds until ✓ (specs/016-repeats, rule 1).
struct RepeatEdit: Equatable {
    /// How it repeats now; nil when it doesn't.
    let was: RepeatPick?
    let wasWords: String
    /// The card's day, which gives Every week its day and Every month its date.
    let day: String
    /// The day the repeat counts from: its own first one, or the card's day for a new repeat.
    let startsOn: String
    /// The clock times it pings at.
    let times: [String]

    private(set) var pick: RepeatPick?
    var page = RepeatPicker.Page.howOften
    /// `pick` as the card says it ("Every Tue"), the first date it makes, and the tray's last line: the server's, once
    /// they've come. Until then the ones before stay, so nothing blinks.
    private(set) var words: String
    private(set) var first: String
    private(set) var line: String?
    /// The words for `pick` haven't come yet.
    private var waiting = false
    /// ✓ is saving, or why it couldn't.
    var saving = false
    var problem: String?

    init(_ was: RepeatPick?, words: String = "Never", day: String, startsOn: String, times: [String]) {
        self.was = was
        wasWords = words
        self.day = day
        self.startsOn = startsOn
        self.times = times
        pick = was
        self.words = words
        first = day
    }

    var changed: Bool { pick != was }

    /// How it repeats as the server takes it, once ✓ kept something else; nil for Never, or as it was.
    var sent: Components.Schemas.RepeatInput? { changed ? pick?.sent(from: startsOn) : nil }

    /// The tray opened again on what ✓ kept, before the card is saved: "was" is still what's saved.
    func opened(times: [String]) -> RepeatEdit {
        var open = RepeatEdit(was, words: wasWords, day: day, startsOn: startsOn, times: times)
        (open.pick, open.words, open.first) = (pick, words, first)
        return open
    }

    /// What the preview is asked for: when it ends changes none of its words.
    var asked: RepeatPick? {
        var asked = pick
        asked?.endsOn = nil
        return asked
    }

    /// "Every day · was Never", or when it ends; only what it is while that hasn't changed.
    var detail: String {
        let ends = { (pick: RepeatPick?) in
            pick?.endsOn.map { LocalDay.words($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
                ?? "Never"
        }
        let (now, before) = page == .ends ? (ends(pick), ends(was)) : (words, wasWords)
        return now == before ? now : "\(now) · was \(before)"
    }

    /// A repeat not saved yet, once its card's day changes. It can't end before it starts.
    func moved(to day: String) -> RepeatEdit {
        var moved = RepeatEdit(nil, day: day, startsOn: day, times: times)
        moved.pick = RepeatPicker.pick(pick, day: self.day, movedTo: day)
        moved.words = moved.pick == pick ? words : RepeatPicker.words(moved.pick, day: day)
        if let ends = moved.pick?.endsOn, ends < day { moved.pick?.endsOn = nil }
        return moved
    }

    mutating func choose(_ pick: RepeatPick?) {
        self.pick = pick
        problem = nil
        waiting = true
        // Never needs no answer from the server.
        if pick == nil { answered(nil) }
    }

    /// ✓ before the server's words came: the pill's own until they do, so the row never says Never by mistake.
    mutating func settle() { if waiting { answered(nil) } }

    /// The server's words for what was asked; nil when they couldn't be read, and the pill's own do.
    mutating func answered(_ preview: RegularCalls.Preview?) {
        waiting = false
        words = preview?.words ?? (changed ? RepeatPicker.words(pick, day: day) : wasWords)
        first = preview?.firstDay ?? day
        // On its last date the next one is past its end, which the picker would take off: not before you change it.
        if !changed, let ends = pick?.endsOn { first = min(first, ends) }
        line = preview?.line
        // It can't end before it starts: then Ends is Never again, as in the picker.
        if let ends = pick?.endsOn, ends < first { pick?.endsOn = nil }
    }

    /// The server's words for what's picked; nil when they can't be read.
    func read(_ api: Client) async -> RegularCalls.Preview? {
        guard let asked else { return nil }
        return await RegularCalls.preview(api, asked, startsOn: startsOn, times: times)
    }
}

/// The tray itself: `RepeatPicker` in the keyboard's place, over the card, which doesn't move.
struct RepeatTray: View {
    @Binding var edit: RepeatEdit
    let api: Client
    var height = PickerTray<EmptyView>.keyboardHeight
    let cancel: () -> Void
    let keep: () -> Void

    var body: some View {
        PickerTray(
            title: edit.page.title, detail: edit.detail, systemImage: "repeat",
            height: height, cancel: cancel, keep: keep
        ) {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                RepeatPicker(
                    page: edit.page, pick: edit.pick, day: edit.day, first: edit.first, sentence: edit.line,
                    change: { edit.choose($0) }, show: { edit.page = $0 })
                if let problem = edit.problem {
                    Text(problem).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.danger)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .disabled(edit.saving)
        // At the largest text its title stops growing, so it isn't cut beside × and ✓.
        .environment(\.editBarFits, true)
        // One piece as it slides: without this a last line that arrives on the way up is drawn where it'll end up.
        .geometryGroup()
        .task(id: edit.asked) {
            guard edit.pick != nil else { return }
            let preview = await edit.read(api)
            if !Task.isCancelled { edit.answered(preview) }
        }
    }
}

extension TodayStore {
    /// The tray for `promise` as its card shows it, on `day`. nil when it repeats and how can't be read.
    func repeatEdit(_ promise: PromiseItem, day: String, reminder: ReminderItem?) async -> RepeatEdit? {
        let times = reminder.map { $0.on ? Set($0.pings.map(\.time)).sorted() : [] } ?? []
        guard let now = promise.repeats else { return RepeatEdit(nil, day: day, startsOn: day, times: times) }
        // One moved by itself is still the date its repeat named.
        return await repeatEdit(of: now.regularId, words: now.words, day: promise.firstDay ?? day, times: times)
    }

    /// The tray for a saved repeat, on its date `day`. nil when how it repeats can't be read.
    func repeatEdit(of id: String, words: String, day: String, times: [String]) async -> RepeatEdit? {
        // Read as the card opens; here only when that failed.
        if repeats[id] == nil { await readRepeats() }
        return repeats[id].map {
            RepeatEdit($0.pick, words: words, day: day, startsOn: $0.startsOn, times: times)
        }
    }

    /// ✓ on the tray: `promise` starts to repeat, or its repeat changes, for every date with nothing asked (rule 7).
    /// - Parameter actionId: the same for each try from one card, so it's never made twice.
    /// - Returns: what went wrong; nil once it's saved.
    func saveRepeat(_ pick: RepeatPick, startsOn: String, of promise: PromiseItem, actionId: String) async -> String? {
        let held = inPlace[promise.id]
        // The repeat takes the promise's words and time, so what's on its way goes first. A repeating date's changes
        // wait for their own question.
        if let held, !held.shown.sameAsSent(held.saved) {
            await held.settle()
            if held.refusal != nil || held.line == .failed { return held.refusal ?? Self.tryAgain }
        }
        let sent = pick.sent(from: startsOn)
        let change = { [api, retryPause, clock] (id: String) in
            await Saving.send("Change a repeat", pause: retryPause, clock: clock) {
                await RegularCalls.send(api, id: id, .init(_repeat: .init(value1: sent)))
            }
        }
        var answer: Saving.Answer<Components.Schemas.Regular>
        if let repeats = promise.repeats {
            answer = await change(repeats.regularId)
        } else {
            let fields = held?.saved ?? .init(promise)
            let reminder = PromiseRemindMe.shown(
                onToday: promises.first { $0.id == promise.id }, saved: promiseReminders[promise.id], opened: promise)
            // One already sent goes with them, unless a repeat can't hold it, as after a move: the row doesn't show it.
            let pings = reminder.flatMap {
                RemindChange(pings: $0.pings).forEveryDate(fields.day)
                    ?? RemindChange(pings: PromiseRemindMe.toCome($0)).forEveryDate(fields.day)
            }
            if reminder?.on == true, pings == nil { return InPlaceEdits.why("pings_out_of_reach") }
            // With none left (its only one was before now), its dates get the usual ones.
            let kept = pings?.isEmpty == true ? nil : pings
            let remind = reminder.map { reminder in
                RegularCalls.New.remindPayload(
                    on: reminder.on, pings: kept?.map { .init(daysBefore: $0.daysBefore, time: $0.time) })
            }
            answer = await Saving.send("Repeat a promise", pause: retryPause, clock: clock) { [api] in
                await RegularCalls.make(
                    api, actionId: actionId, fields, repeats: sent, remind: remind, fromBubbleId: promise.id)
            }
            // An earlier try with no answer had made it, as picked then.
            if case .saved(let made) = answer, RepeatPick(made._repeat) != pick { answer = await change(made.id) }
        }
        switch answer {
        case .saved(let regular):
            await nowRepeats(promise, as: regular)
            return nil
        case .refused(Saving.unreadable), .failed: return Self.tryAgain
        case .refused(let reason): return InPlaceEdits.why(reason)
        }
    }

    private static let tryAgain = "Couldn't save · Try again"

    /// Reads what the repeat made, and gives the card its date as it now is. The new repeat may not name that date:
    /// then it's gone, and the card closes.
    private func nowRepeats(_ promise: PromiseItem, as regular: Components.Schemas.Regular) async {
        let id = promise.id
        promiseReminders[id] = nil
        await readAgain(after: .saved(regular))
        let plans = await PromiseCalls.comingUp(api)
        if !plans.repeats.isEmpty { repeats = plans.repeats }
        // Another sheet took its place meanwhile.
        guard sheet?.editing == id else { return }
        let held = inPlace.removeValue(forKey: id)
        let made = promises.first { $0.id == id } ?? plans.days.values.joined().first { $0.id == id }
        let fields = made.map { .init($0) } ?? held?.saved ?? PromiseCalls.Fields(promise)
        var now = made ?? promise
        now.repeats = .init(words: regular.words, regularId: regular.id)
        // Not listed because Coming up couldn't be read, or because it isn't made yet: it's still there.
        let stays = made != nil || plans.repeats[regular.id] == nil || (now.isNotMade && regular.next == now.day)
        // What the card held can then only be for every date.
        if !stays { now.id = regular.id }
        if stays || held?.asks == true {
            let edits = editing(now.id, promise: true, from: fields, repeating: now)
            if let held { edits.change(fields.taking(held.shown) { !held.shown.same($0, as: held.saved) }) }
            if !stays { edits.answer(everyDate: true) }
        }
        guard !stays else { return }
        sheet = nil
        show(.note("Repeat changed", detail: regular.words))
    }
}

extension NewReminder {
    /// Remind me as a repeat takes it, its times counted from the date on `day`; nil when a repeat can't hold one.
    func forEveryDate(_ day: String) -> RegularCalls.New.remindPayload? {
        switch self {
        case .on: .init(on: true)
        case .off: .init(on: false)
        case .pings(let pings):
            RemindChange(pings: pings).forEveryDate(day).map { every in
                .init(on: true, pings: every.map { .init(daysBefore: $0.daysBefore, time: $0.time) })
            }
        }
    }
}
