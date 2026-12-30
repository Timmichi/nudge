import Foundation
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// Opening Nudge from what this phone last read (specs/020-offline, "Opening").
@MainActor struct OpenSavedTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let copy: SavedCopy = {
        let copy = SavedCopy.temporary()
        copy.open(for: UUID())
        return copy
    }()

    private func api(_ answers: [FakeServer.Answer]) -> Client { api(FakeServer(answers)) }

    private func api(_ server: FakeServer) -> Client {
        APIClient.make(config: config, transport: server, copy: copy, accessToken: { realToken })
    }

    private static func day(_ ahead: Int) -> String { LocalDay.adding(ahead, to: NudgeDay.of(.now)) }

    private static func bubble(_ id: String, _ day: String) -> String {
        #"{"id":"\#(id)","kind":"promise","nudgeType":null,"text":"Basketball","details":"","countsAs":"meet_up","#
            + #""stars":80,"day":"\#(day)","time":null,"state":"open","label":"Promise","line":null,"place":null,"#
            + #""firstDay":"\#(day)","keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"friends":[]}"#
    }

    private static func reminder(_ id: String, _ day: String?) -> String {
        let dayJSON = day.map { "\"\($0)\"" } ?? "null"
        return #"{"id":"\#(id)","friendId":null,"what":"\#(id)","details":"","happensOn":null,"#
            + #""day":\#(dayJSON),"pings":[],"promiseId":null,"on":true,"done":false}"#
    }

    /// Today as the server answered it `ago` days ago: 7 days, each with one promise named after its day.
    private static func today(readDaysAgo ago: Int = 0, reminders: [String] = []) -> FakeServer.Answer {
        let days = (0..<7).map { ahead in
            let date = day(ahead - ago)
            let promise = bubble("on-" + date, date)
            // Later days carry their own reminders; the day it was read has its tray.
            let ahead = ahead == 0 ? "" : #","reminders":[\#(reminder("daily", date))]"#
            return #"{"date":"\#(date)","name":"Tue","bubbles":[\#(promise)],"friends":[],"done":0,"total":1\#(ahead)}"#
        }
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[\#(days.joined(separator: ","))],"#
                + #""stars":{"total":340,"week":240,"weekLimit":400},"reminders":[\#(reminders.joined(separator: ","))]}"#
        )
    }

    /// Coming up with one reminder on each of these days.
    private static func comingUp(_ days: [String]) -> FakeServer.Answer {
        let days = days.map { date in
            #"{"date":"\#(date)","name":"Tue","items":[{"type":"reminder","reminder":\#(reminder("on-" + date, date))}]}"#
        }
        return .json(.ok, #"{"days":[\#(days.joined(separator: ","))],"months":[],"noDayYet":[]}"#)
    }

    // Break: Today saying "Couldn't reach Nudge" offline though this phone has read it, or without your stars.
    @Test func withNoConnectionTodayOpensOnTheCopy() async throws {
        _ = try await api([Self.today()]).getToday().ok
        let store = TodayStore(api: api([]))
        await store.load()
        #expect(store.board?.days.map(\.date) == (0..<7).map(Self.day))
        #expect(store.board?.days.first?.open.map(\.id) == ["on-\(Self.day(0))"])
        #expect(store.starTotal == 340)
    }

    // Break: the copy staying up once the server answers, or a late copy covering the server's answer.
    @Test func theServersAnswerReplacesTheCopy() async throws {
        _ = try await api([Self.today(readDaysAgo: 1)]).getToday().ok
        let held = FakeServer.Held(Self.today(reminders: [Self.reminder("new", Self.day(0))]))
        let store = TodayStore(api: api([.held(held)]))
        let loading = Task { await store.load() }
        await held.sent()
        #expect(await store.openSaved())
        #expect(store.board?.days.count == 6)
        held.release()
        await loading.value
        #expect(store.board?.days.count == 7)
        #expect(await store.openSaved())
        #expect(store.board?.reminders.map(\.what) == ["new"])
    }

    // Spec: after 3 AM Today moves to the new day from the days in the copy, and what's left from yesterday waits for
    // the connection. Break: yesterday shown as today, or a daily reminder gone from the second day on (Coming up only
    // has its next date).
    @Test func afterThreeAMTheCopyMovesToTheNewDay() async throws {
        let reading = api([
            Self.today(readDaysAgo: 2, reminders: [Self.reminder("old", Self.day(-2)), Self.reminder("anytime", nil)]),
            Self.comingUp([Self.day(0), Self.day(1)]),
        ])
        _ = try await reading.getToday().ok
        _ = try await reading.getComingUp().ok

        let today = TodayStore(api: api([]))
        await today.load()
        #expect(today.board?.days.first?.date == Self.day(0))
        #expect(today.board?.reminders.map(\.what) == ["daily", "anytime"])

        let comingUp = ComingUpStore(api: api([]))
        await comingUp.load()
        guard case .loaded(let days, _) = comingUp.state else {
            Issue.record("expected Coming up, got \(comingUp.state)")
            return
        }
        #expect(days.map(\.date) == [Self.day(1)])
    }

    /// Something that repeats, by its next dates on the days from when it was read.
    private static func regular(_ id: String, countsAs: String?, next dates: [Int]) -> String {
        let dates = dates.map { "\"\(day($0))\"" }
        return
            #"{"id":"\#(id)","friendIds":[],"text":"\#(id)","details":"","countsAs":\#(countsAs.map { "\"\($0)\"" } ?? "null"),"#
            + #""place":null,"time":null,"repeat":{"every":"day","startsOn":"2026-12-01"},"words":"","next":\#(dates[0]),"#
            + #""nextDates":[\#(dates.joined(separator: ","))],"remind":{"on":false,"pings":null},"endedAt":null,"recent":null}"#
    }

    // Read 2 days ago, when Gym's next date was today's and Vitamins' was yesterday's. Break: either one gone from Coming
    // up now its day is here, on today's list instead of its next day, or Rent there twice.
    @Test func whatRepeatsIsOnItsNextDateInTheCopy() async throws {
        let gym = Self.regular("Gym", countsAs: "meet_up", next: [0, 7])
        let vitamins = Self.regular("Vitamins", countsAs: nil, next: Array(-2...5))
        let rent = Self.regular("Rent", countsAs: nil, next: [20])
        let on = { (ahead: Int, item: String) in
            #"{"date":"\#(Self.day(ahead))","name":"Tue","items":[{"type":"repeat","repeat":\#(item)}]}"#
        }
        let month = String(Self.day(20).prefix(7))
        let read = FakeServer.Answer.json(
            .ok,
            #"{"days":[\#(on(-1, vitamins)),\#(on(0, gym))],"months":[{"month":"\#(month)","name":"Later","count":0,"#
                + #""days":[\#(on(20, rent))]}],"noDayYet":[],"repeating":[\#(gym),\#(vitamins),\#(rent)]}"#)
        _ = try await api([read]).getComingUp().ok

        let store = ComingUpStore(api: api([]))
        await store.load()
        guard case .loaded(let days, let months) = store.state else {
            Issue.record("expected Coming up, got \(store.state)")
            return
        }
        #expect(
            days.map { "\($0.date) \($0.rows.map(\.id))" } == [
                "\(Self.day(1)) [\"Vitamins\"]", "\(Self.day(7)) [\"Gym\"]",
            ])
        #expect(months.map(\.name) == ["Later"])
        #expect(months.first?.days.flatMap(\.rows).map(\.id) == ["Rent"])
        #expect(store.repeating.map(\.next) == [Self.day(0), Self.day(0), Self.day(20)])
    }

    // Read yesterday, Gym's day: its next is 2 days ahead, moved to 7 PM that once, and Walk's is tomorrow. Break: that
    // Gym at its usual 6 PM in Coming up while Today says 7 PM, or Gym still above Walk in Repeating.
    @Test func aDateChangedByItselfIsAsYouChangedItInTheCopy() async throws {
        let gym = Self.regular("Gym", countsAs: "meet_up", next: [-1, 2])
        let walk = Self.regular("Walk", countsAs: "meet_up", next: [1])
        let made = Self.bubble("gym-once", Self.day(2)).replacingOccurrences(
            of: #""time":null,"state":"open","label":"Promise""#,
            with: #""time":"19:00","state":"open","label":"Promise · 7 PM","repeat":{"words":"Mon","regularId":"Gym"}"#)
        let days = (-1..<6).map { ahead in
            #"{"date":"\#(Self.day(ahead))","name":"Tue","bubbles":[\#(ahead == 2 ? made : "")],"friends":[],"#
                + #""done":0,"total":0,"reminders":[]}"#
        }
        let reading = api([
            .json(.ok, #"{"hasFriends":true,"rerollsPaused":false,"days":[\#(days.joined(separator: ","))]}"#),
            .json(.ok, #"{"days":[],"months":[],"noDayYet":[],"repeating":[\#(gym),\#(walk)]}"#),
        ])
        _ = try await reading.getToday().ok
        _ = try await reading.getComingUp().ok

        let store = ComingUpStore(api: api([]))
        await store.load()
        guard case .loaded(let ahead, _) = store.state else {
            Issue.record("expected Coming up, got \(store.state)")
            return
        }
        #expect(ahead.map { $0.rows.map(\.id) } == [["Walk"], ["gym-once"]])
        #expect(ahead.last?.items.first?.detail == "Meet up · 7 PM")
        #expect(store.repeating.map(\.id) == ["Walk", "Gym"])
    }

    // Spec: a copy more than 6 days old has no Today left, and says when it was read. Break: day 6 already refused, or
    // day 7 showing an empty or old board.
    @Test(arguments: [(6, true), (7, false)]) func aCopyLastsSixDays(daysAgo: Int, opens: Bool) async throws {
        _ = try await api([Self.today(readDaysAgo: daysAgo)]).getToday().ok
        let store = TodayStore(api: api([]))
        await store.load()
        #expect((store.board != nil) == opens)
        #expect(store.lastReadOn == (opens ? nil : Self.day(-daysAgo)))
        #expect((store.result == .failed) == !opens)
    }

    // Break: this week's stars still showing last week's 240 on Monday, or gone to 0 before it.
    @Test func aNewWeekStartsAtNoStars() async throws {
        let reading = api([Self.today()])
        _ = try await reading.getToday().ok
        let monday = try #require(CalendarDay(Self.day(0))).monday + 7
        let sunday = try #require(await TodayBoard.saved(reading, from: (monday + -1).text))
        #expect(sunday.board.stars?.week == 240)
        let next = try #require(await TodayBoard.saved(reading, from: monday.text))
        #expect(next.board.stars?.week == 0)
        #expect(next.board.stars?.total == 340)
    }

    // Break: a sheet left open overnight on yesterday's bubble staying up with nothing in it.
    @Test func aSheetForYesterdaysBubbleCloses() async throws {
        _ = try await api([Self.today(readDaysAgo: 1)]).getToday().ok
        let store = TodayStore(api: api([Self.today(readDaysAgo: 1)]))
        await store.load()
        store.sheet = .nudge("on-\(Self.day(-1))")
        #expect(await store.openSaved())
        #expect(store.sheet == nil)
    }

    // Break: a note deleted on another phone staying below the server's list, because the copy had it.
    @Test func theServersNotesReplaceTheCopys() async throws {
        let store = try await notesOnTheCopy(FakeServer([Self.notes(["n4", "n3", "n2"])]))
        await store.load()
        #expect(ids(store) == ["n4", "n3", "n2"])
    }

    /// A page of notes with these ids, and older ones after it.
    private static func notes(_ ids: [String]) -> FakeServer.Answer {
        let notes = ids.map { #"{"id":"\#($0)","day":"2026-12-28","version":"1","lines":[]}"# }
        return .json(.ok, #"{"notes":[\#(notes.joined(separator: ","))],"more":true}"#)
    }

    /// Notes opened on a copy with n3, n2 and n1.
    private func notesOnTheCopy(_ server: FakeServer) async throws -> NoteListStore {
        _ = try await api([Self.notes(["n3", "n2", "n1"])]).listNotesByNote().ok
        let store = NoteListStore(api: api(server), account: UUID().uuidString, friends: { [] })
        #expect(await store.openSaved())
        return store
    }

    private func ids(_ store: NoteListStore) -> [String] {
        guard case .loaded(let list) = store.state else { return [] }
        return list.notes.map(\.id)
    }

    // Break: a note deleted while the first answer is on its way leaving the list on the copy until Nudge opens again,
    // and nothing saved to open on the next time.
    @Test func deletingANoteOnTheCopyReadsTheListAgain() async throws {
        let first = FakeServer.Held(Self.notes(["n4", "n3", "n2"]))
        let server = FakeServer([.held(first)])
        let store = try await notesOnTheCopy(server)
        let reading = Task { await store.load() }
        await first.sent()
        server.answers = [.json(.noContent, ""), Self.notes(["n4", "n2"])]
        guard case .loaded(let list) = store.state else { return #expect(Bool(false)) }
        await store.delete(list.notes[0])
        first.release()
        await reading.value
        #expect(ids(store) == ["n4", "n2"])
        #expect(await NoteListStore(api: api([]), account: UUID().uuidString, friends: { [] }).openSaved())
    }

    // Break: scrolling to the end of the copy adding older notes to it, which the slow first answer then takes away.
    @Test func theEndOfTheCopyWaitsForTheServersList() async throws {
        let server = FakeServer([.offline, Self.notes(["n4", "n3"]), Self.notes(["n2"])])
        let store = try await notesOnTheCopy(server)
        await store.loadMore()
        #expect(ids(store) == ["n3", "n2", "n1"])
        #expect(store.moreFailed)
        await store.loadMore()
        #expect(ids(store) == ["n4", "n3"])
        #expect(!store.moreFailed)
        await store.loadMore()
        #expect(ids(store) == ["n4", "n3", "n2"])
    }

    // Break: Friends empty offline though this phone has read them.
    @Test func friendsOpenOnTheCopy() async throws {
        _ = try await api([.json(.ok, #"{"groups":[]}"#)]).listFriends().ok
        let friends = FriendsStore(api: api([]))
        await friends.load()
        #expect(friends.state == .loaded([]))
    }

    // Spec: a friend's page you've opened before opens offline. Break: its notes, facts or "With Leo" empty or saying
    // "Couldn't reach Nudge", or a tap on a fact not finding its note.
    @Test func aFriendsPageOpensOnTheCopy() async throws {
        let line =
            #"{"id":"l1","text":"Lena","writtenOn":"2026-11-24","tags":[],"unsure":[],"me":null,"#
            + #""known":"nudge","dates":[]}"#
        let fact = #"{"lineId":"l1","day":"2026-11-24","text":"Noah's sister is Lena","by":"nudge"}"#
        let reading = api([
            .json(.ok, #"{"lines":[],"more":false,"knows":{"facts":[\#(fact)],"patterns":[],"replaced":[]}}"#),
            .json(
                .ok, #"{"notes":[{"id":"n1","day":"2026-11-24","version":"1","lines":[\#(line)]}],"more":false}"#),
            FriendHistoryTests.page(#"{"id":"b1","kind":"did","day":"2026-12-16","countsAs":"call","stars":20}"#),
        ])
        _ = try await reading.getFriendNotes(path: .init(id: "noah")).ok
        _ = try await reading.listNotesByNote(query: .init(friendId: "noah")).ok
        _ = try await reading.getFriendHistory(path: .init(id: "noah")).ok

        let knows = FriendKnowsStore(api: api([]), friendId: "noah")
        await knows.load()
        #expect(knows.items.map(\.text) == ["Noah's sister is Lena"])
        #expect(knows.problem == nil)
        #expect(await knows.note(of: "l1")?.id == "n1")
        let notes = FriendNotesStore(api: api([]), friendId: "noah")
        await notes.load()
        #expect(notes.notes.map(\.id) == ["n1"])
        let history = FriendHistoryStore(api: api([]), friendId: "noah")
        await history.load()
        #expect(history.items.count == 1)
    }

    // Spec: a friend's page never opened says "Couldn't reach Nudge". Break: another friend's copy shown on it.
    @Test func aFriendsPageNeverOpenedSaysSo() async throws {
        let nothing = #"{"lines":[],"more":false,"knows":{"facts":[],"patterns":[],"replaced":[]}}"#
        _ = try await api([.json(.ok, nothing)]).getFriendNotes(path: .init(id: "noah")).ok
        let knows = FriendKnowsStore(api: api([]), friendId: "leo")
        await knows.load()
        #expect(knows.problem == "Couldn't reach Nudge.")
    }

    // Break: a note opened before not opening from what search found once the signal goes.
    @Test func aNoteOpenedBeforeOpensOnTheCopy() async throws {
        _ = try await api([.json(.ok, #"{"id":"n1","day":"2026-12-28","version":"1","lines":[]}"#)])
            .getOneNote(path: .init(id: "n1")).ok
        let notes = NoteListStore(api: api([]), account: UUID().uuidString, friends: { [] })
        #expect(await notes.note("n1")?.id == "n1")
        #expect(notes.message == nil)
        #expect(await notes.note("n2") == nil)
        #expect(notes.message?.kind == .couldntOpen)
    }
}
