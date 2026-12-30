import Foundation
import NudgeUI
import OpenAPIRuntime

/// A reminder as the server has it (specs/012-reminders): one title, for a friend or Just me, and any number of pings.
struct ReminderItem: Codable, Equatable, Sendable, Identifiable {
    /// One notification: a calendar day and a clock time in your time zone ("2026-12-18", "09:00").
    struct Ping: Codable, Equatable, Hashable, Sendable {
        let day: String
        let time: String
        /// Already sent: a change keeps it, and it can't be changed.
        var sent = false
        /// Nudge's day it rings on: before 3 AM, the day before.
        var nudgeDay: String? { ReminderWords.moment(self).map(NudgeDay.of) }
    }
    /// A new time of day leaves these as they are.
    struct ByHand: Codable, Equatable, Sendable {
        let times: Bool
        let switched: Bool
    }

    let id: String
    /// nil for Just me.
    var friendId: String?
    var what: String
    var details: String
    /// WHEN IT HAPPENS; nil when it isn't set.
    var happensOn: String?
    /// WHEN IT HAPPENS, or with none its last ping's day; nil for No day yet.
    var day: String?
    /// Soonest first.
    var pings: [Ping]
    /// In the tray, from the 3rd day after its day: how many days late ("Still need it?"); nil before that.
    var daysLate: Int?
    /// A promise's reminder with its Remind me row switched off keeps its pings but sends none.
    var on = true
    /// Which of a promise's own you changed yourself; nil on one made by hand, and from a server before this field.
    var byHand: ByHand?
    /// Ticked today: under Done in the tray until the day ends (spec 012, point 4).
    var done = false
    /// How often it comes back, in the server's words ("Every day"); nil when it doesn't.
    var repeats: String?
    /// The repeat this is one date of; nil when it doesn't repeat.
    var regularId: String?
    /// Only in the answer to Done: the next date of what it repeats on; nil when it doesn't repeat, or has ended.
    var next: String?
}

extension ReminderItem {
    /// As its card and the row's tray open on it. On one that repeats the pings are every date's, so they can still be
    /// changed once today's have rung, and its day is its own (specs/016-repeats, rule 7).
    var forEditing: ReminderItem {
        guard regularId != nil else { return self }
        var open = self
        open.happensOn = day
        open.pings = pings.map { Ping(day: $0.day, time: $0.time) }
        return open
    }

    /// A new one as its card has it, until the server does. Pings left to the server are today's default.
    init(making fields: ReminderDraft, id: String, now: Date = .now) {
        let usual = fields.happensOn == nil ? [ReminderCardPings.new(day: NudgeDay.of(now), now: now)] : []
        self.init(id: id, what: "", details: "", pings: usual)
        self = changed(to: fields)
    }

    /// As a change leaves it, until the server has that.
    func changed(to fields: ReminderDraft) -> ReminderItem {
        var changed = self
        changed.friendId = fields.friendId
        changed.what = fields.what.trimmingCharacters(in: .whitespacesAndNewlines)
        changed.details = fields.details.trimmingCharacters(in: .whitespacesAndNewlines)
        changed.happensOn = fields.happensOn
        changed.pings = fields.pings ?? pings
        changed.day = changed.happensOn ?? changed.pings.compactMap(\.nudgeDay).max()
        if changed.day != day { changed.daysLate = nil }
        // Moved later it's off the tray until then, though a ping has rung. A first WHEN IT HAPPENS isn't a move.
        let isFirst = day != nil && happensOn == nil && changed.pings == pings
        if changed.happensOn != happensOn, let later = changed.day, later > day ?? "", !isFirst {
            changed.pings.removeAll(where: \.sent)
        }
        return changed
    }

    /// In the tray on `today`, as the server works it out: with no day, or from its day or its first ping's.
    func inTray(on today: String) -> Bool {
        guard let day else { return true }
        return ([day] + pings.compactMap(\.nudgeDay)).contains { $0 <= today }
    }

    /// Search in Coming up (spec 012, point 6): its friend's name, its words and details.
    func matches(_ typed: String, friendName: String?) -> Bool {
        ([what, details] + [friendName].compactMap(\.self)).contains { $0.localizedStandardContains(typed) }
    }
}

/// What the reminder card sends to make a reminder (POST /v1/reminders).
struct ReminderDraft: Equatable, Sendable {
    var what = ""
    var details = ""
    /// nil for Just me.
    var friendId: String?
    var happensOn: String?
    /// The pings; nil leaves them to the server's default (one-tap Remind me: today at 9 AM or an hour from now); []
    /// with no `happensOn` is No day yet, and with one, that day with no ping.
    var pings: [ReminderItem.Ping]?
    /// Remind me instead: the just-in-time or birthday nudge it answers, Skipped as it's made.
    var fromBubbleId: String?
    /// How it repeats, once that's set or changed on the card; nil leaves it as it was.
    var repeats: Components.Schemas.RepeatInput?

    /// Save reminder is on once What has words (the server refuses one without).
    var canSave: Bool { !what.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Refused because the nudge it answers was answered meanwhile (409): the card stays as a plain reminder, so the
    /// next Save makes it. nil for any other refusal, which leaves the card as it is.
    func withoutItsNudge(after reason: String) -> ReminderDraft? {
        guard fromBubbleId != nil, ["not_open", "not_skippable"].contains(reason) else { return nil }
        var plain = self
        plain.fromBubbleId = nil
        return plain
    }
}

extension ReminderDraft {
    /// As it is, to change some of it.
    init(_ reminder: ReminderItem) {
        self.init(
            what: reminder.what, details: reminder.details, friendId: reminder.friendId, happensOn: reminder.happensOn,
            pings: reminder.pings)
    }
}

/// The reminder calls (specs/012-reminders, plan.md "Routes"), each read into `Saving.Answer`. The ids sent make each
/// one safe to repeat.
enum ReminderCalls {
    /// GET /v1/reminders/default-pings for a new promise's Remind me row: an hour before its time, its part of
    /// the day's own time, 9 AM on its day with neither, and 7 days before too for one more than a week ahead. nil when it
    /// can't be read.
    static func promiseDefaults(_ api: Client, day: String, time: String?, partOfDay: DayPart? = nil) async
        -> [ReminderItem.Ping]?
    {
        let query = Operations.defaultPings.Input.Query(
            _for: .promise, day: day, time: time, partOfDay: partOfDay.flatMap { .init(rawValue: $0.rawValue) })
        guard let output = try? await api.defaultPings(query: query),
            case .ok(let ok) = output, case .json(let body) = ok.body
        else { return nil }
        return body.pings.map { ReminderItem.Ping(day: $0.day, time: $0.time) }
    }

    /// POST /v1/reminders. A resend with the same `actionId` answers the reminder already made. Refused with
    /// `past_ping` (a ping not in the future), `bad_request` (a day before today) or `not_found` (the friend is gone).
    /// - Parameters:
    ///   - id: the reminder's own, made on this phone.
    ///   - madeAt: when you saved it: its day and pings are judged as of then.
    static func make(
        _ api: Client, id: String? = nil, actionId: String, _ fields: ReminderDraft, madeAt: Date? = nil
    ) async -> Saving.Answer<ReminderItem> {
        let details = fields.details.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch try await api.makeReminder(
                body: .json(
                    .init(
                        id: id, actionId: actionId, friendId: fields.friendId,
                        what: fields.what.trimmingCharacters(in: .whitespacesAndNewlines),
                        details: details.isEmpty ? nil : details, happensOn: fields.happensOn,
                        pings: fields.pings?.map { .init(day: $0.day, time: $0.time) },
                        fromBubbleId: fields.fromBubbleId, madeAt: madeAt)))
            {
            case .created(let made): return .saved(item(try made.body.json))
            case .ok(let resent): return .saved(item(try resent.body.json))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .notFound: return .refused("not_found")
            // Remind me instead: the nudge couldn't be Skipped (answered already, or not on today's board).
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "not_open")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /v1/bubbles/:id/make-reminder, Make it a reminder instead (spec 8): before its day the promise is called off
    /// at no cost and becomes a reminder for the same day, keeping its pings still to come. A resend with the same
    /// `actionId` answers what the first made.
    static func instead(_ api: Client, promiseId: String, actionId: String) async -> Saving.Answer<ReminderItem> {
        do {
            switch try await api.makeReminderInstead(path: .init(id: promiseId), body: .json(.init(actionId: actionId)))
            {
            case .ok(let ok): return .saved(item(try ok.body.json.reminder))
            case .badRequest: return .refused("bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "not_open")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// PATCH /v1/reminders/:id with `on`: a promise's Remind me switch. Refused with `no_ping` when switched on with no
    /// ping still to come.
    static func switchOn(_ api: Client, id: String, on: Bool) async -> Saving.Answer<ReminderItem> {
        do {
            switch try await api.changeReminder(path: .init(id: id), body: .json(.init(on: on))) {
            case .ok(let ok): return .saved(item(try ok.body.json))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// PATCH /v1/reminders/:id: sends only what the card changed from `was`. Pings replace the ones still to come; a
    /// sent one stays as it is, and so does one whose time came since Today was read (the server sends it, or has).
    /// Clearing who it's for or WHEN IT HAPPENS removes them. Refused as when making one. Sent with an `actionId`, it
    /// has an Undo (`undo`); any change ends the last one's. One date of a repeat goes to `RegularCalls.changeReminder`,
    /// and one that starts to repeat to `RegularCalls.makeReminder`.
    /// `madeAt`: when you made the change; its day and pings are judged as of then.
    static func change(
        _ api: Client, _ was: ReminderItem, to fields: ReminderDraft, actionId: String? = nil, now: Date = .now,
        madeAt: Date? = nil
    ) async -> Saving.Answer<ReminderItem> {
        if let regularId = was.regularId {
            return await RegularCalls.changeReminder(api, was, of: regularId, to: fields, actionId: actionId)
        }
        let what = fields.what.trimmingCharacters(in: .whitespacesAndNewlines)
        let details = fields.details.trimmingCharacters(in: .whitespacesAndNewlines)
        let pings = fields.pings ?? was.pings
        var remove: Operations.changeReminder.Input.Body.jsonPayload.removePayload = []
        if was.friendId != nil, fields.friendId == nil { remove.append(.friend) }
        if was.happensOn != nil, fields.happensOn == nil { remove.append(.happensOn) }
        let body = Operations.changeReminder.Input.Body.jsonPayload(
            actionId: actionId, what: what == was.what ? nil : what, details: details == was.details ? nil : details,
            friendId: fields.friendId == was.friendId ? nil : fields.friendId,
            happensOn: fields.happensOn == was.happensOn ? nil : fields.happensOn,
            pings: pings == was.pings
                ? nil
                : pings.filter { !$0.sent && (ReminderWords.moment($0).map { $0 > now } ?? true) }
                    .map { .init(day: $0.day, time: $0.time) },
            remove: remove.isEmpty ? nil : remove, madeAt: madeAt)
        do {
            switch try await api.changeReminder(path: .init(id: was.id), body: .json(body)) {
            case .ok(let ok): return .saved(item(try ok.body.json))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /v1/reminders/:id/done: ticked, no more pings. Undo with the same `actionId`.
    static func done(_ api: Client, id: String, actionId: String) async -> Saving.Answer<ReminderItem> {
        do {
            let body = Operations.reminderDone.Input.Body.jsonPayload(actionId: actionId)
            switch try await api.reminderDone(path: .init(id: id), body: .json(body)) {
            case .ok(let ok): return .saved(item(try ok.body.json))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /v1/reminders/:id/not-done: a done one, swiped right in the tray's Done section, is back to do, with its
    /// pings still to come. Undo with the same `actionId` ticks it again.
    static func notDone(_ api: Client, id: String, actionId: String) async -> Saving.Answer<ReminderItem> {
        do {
            switch try await api.reminderNotDone(path: .init(id: id), body: .json(.init(actionId: actionId))) {
            case .ok(let ok): return .saved(item(try ok.body.json))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /v1/reminders/:id/new-day: its pings move with it to `day`, or No day yet (nil) and none. Undo with the same
    /// `actionId`. `madeAt`: when you tapped (nil: now).
    static func newDay(
        _ api: Client, id: String, actionId: String, day: String?, madeAt: Date? = nil
    ) async -> Saving.Answer<ReminderItem> {
        do {
            switch try await api.reminderNewDay(
                path: .init(id: id), body: .json(.init(actionId: actionId, day: day, madeAt: madeAt)))
            {
            case .ok(let ok): return .saved(item(try ok.body.json))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /v1/reminders/:id/undo: takes back the done, New day or change sent with `actionId`, within 10 s.
    static func undo(_ api: Client, id: String, actionId: String) async -> Saving.Answer<ReminderItem> {
        do {
            switch try await api.undoReminderAnswer(path: .init(id: id), body: .json(.init(actionId: actionId))) {
            case .ok(let ok): return .saved(item(try ok.body.json))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// DELETE /v1/reminders/:id: into Recently deleted for 30 days.
    static func delete(_ api: Client, id: String) async -> Saving.Answer<Saving.Saved> {
        do {
            switch try await api.deleteReminder(path: .init(id: id)) {
            case .noContent: return .saved(.init())
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// Undo of a reminder just made: DELETE /v1/reminders/:id, then DELETE /v1/recently-deleted/reminders/:id, so it's
    /// gone as if never made rather than waiting in Recently deleted. Gone already (404, a retry after it went through)
    /// is what Undo wants, so it counts as done.
    static func forget(_ api: Client, id: String) async -> Saving.Answer<Saving.Saved> {
        switch await delete(api, id: id) {
        case .saved, .refused("not_found"): break
        case let other: return other
        }
        do {
            switch try await api.deleteReminderNow(path: .init(id: id)) {
            case .noContent, .notFound: return .saved(.init())
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /v1/reminders/:id/restore: back from Recently deleted.
    static func restore(_ api: Client, id: String) async -> Saving.Answer<ReminderItem> {
        do {
            switch try await api.restoreReminder(path: .init(id: id)) {
            case .ok(let ok): return .saved(item(try ok.body.json))
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    static func item(_ reminder: Components.Schemas.Reminder) -> ReminderItem {
        ReminderItem(
            id: reminder.id, friendId: reminder.friendId, what: reminder.what, details: reminder.details,
            happensOn: reminder.happensOn, day: reminder.day,
            pings: reminder.pings.map { ReminderItem.Ping(day: $0.day, time: $0.time, sent: $0.sent) },
            on: reminder.on, byHand: reminder.byHand.map { .init(times: $0.times, switched: $0._switch) },
            done: reminder.done, repeats: reminder._repeat?.value1.words,
            regularId: reminder._repeat?.value1.regularId, next: reminder.next)
    }

    /// Why a reminder couldn't be saved, in words for the card.
    static func why(_ reason: String) -> String {
        switch reason {
        case "past_ping": "That time has passed. Pick a later one."
        case "no_ping": "Pick when to remind you."
        case "not_found": "That friend isn't on your list anymore. Tap × by their name, then save."
        case "not_open", "not_skippable": "This idea isn't on Today anymore. Save again to keep it as a reminder."
        case "past_day", "same_rule_day", "pings_out_of_reach": InPlaceEdits.why(reason)
        default: "Couldn't save · Try again"
        }
    }
}
