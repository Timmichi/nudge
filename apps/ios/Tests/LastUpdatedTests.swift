import Foundation
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// The line under a tab's title with no connection (specs/020-offline, "Opening").
@MainActor struct LastUpdatedTests {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let me = UUID()
    private let server = FakeServer([])

    /// The app opened: this phone's copies, and what the line goes by.
    private func opened() -> (api: Client, line: LastUpdated) {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, copy: copy,
            accessToken: { realToken })
        return (api, LastUpdated(copySaved: copy.saved))
    }

    /// Reads `tab` as its page does, with these answers one after another; with none left, there's no connection.
    private func read(
        _ tab: TabBar.Tab, _ app: (api: Client, line: LastUpdated), _ answers: FakeServer.Answer...
    ) async {
        server.answers = answers
        switch tab {
        case .today: await TodayStore(api: app.api, lastUpdated: app.line).load()
        case .comingUp: await ComingUpStore(api: app.api, lastUpdated: app.line).load()
        case .friends: await FriendsStore(api: app.api, lastUpdated: app.line).load()
        case .notes:
            await NoteListStore(api: app.api, account: "ana", friends: { [] }, lastUpdated: app.line).load()
        }
    }

    private static func good(_ tab: TabBar.Tab) -> FakeServer.Answer {
        switch tab {
        case .today:
            .json(
                .ok,
                #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"\#(NudgeDay.of(.now))","name":"Tue","#
                    + #""bubbles":[],"friends":[],"done":0,"total":0}],"reminders":[]}"#)
        case .comingUp:
            .json(
                .ok,
                #"{"days":[{"date":"\#(LocalDay.adding(1, to: NudgeDay.of(.now)))","name":"Wed","items":[]}],"#
                    + #""months":[],"noDayYet":[]}"#)
        case .friends: .json(.ok, #"{"groups":[]}"#)
        case .notes: .json(.ok, #"{"notes":[],"more":false}"#)
        }
    }

    // Break: a tab that never says it can't be read, says it on another tab, or still says it once it's read again.
    @Test(arguments: TabBar.Tab.allCases) func aFailedReadShowsTheLineUntilTheNextGoodOne(_ tab: TabBar.Tab) async {
        let app = opened()
        await read(tab, app, Self.good(tab))
        #expect(app.line.line(for: tab) == nil)
        await read(tab, app)
        #expect(app.line.line(for: tab)?.hasPrefix("Can't reach Nudge · Last updated ") == true)
        #expect(TabBar.Tab.allCases.filter { app.line.line(for: $0) != nil } == [tab])
        await read(tab, app, Self.good(tab))
        #expect(app.line.line(for: tab) == nil)
    }

    // Break: "Last updated" with the time Nudge opened rather than when the copy was read, a clock time for a day that's
    // over, or no line on a tab whose copy is looked for in the wrong place.
    @Test(arguments: TabBar.Tab.allCases) func afterARestartItSaysWhenTheCopyWasRead(_ tab: TabBar.Tab) async throws {
        await read(tab, opened(), Self.good(tab))
        let lastWeek = Date.now - 7 * 86_400
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        for case let file as URL in files.allObjects {
            try FileManager.default.setAttributes(
                [.modificationDate: lastWeek], ofItemAtPath: file.path(percentEncoded: false))
        }
        let line = opened()
        await read(tab, line)
        #expect(
            line.line.line(for: tab) == "Can't reach Nudge · Last updated \(LastUpdated.words(NudgeDay.of(lastWeek)))")
        let time = lastWeek.formatted(date: .omitted, time: .shortened)
        #expect(line.line.line(for: tab, now: lastWeek + 1) == "Can't reach Nudge · Last updated \(time)")
    }

    // Break: "Last updated" on a tab this phone never read.
    @Test func nothingOlderShowingMeansNoLine() async {
        let app = opened()
        await read(.notes, app)
        #expect(app.line.line(for: .notes) == nil)
    }

    // The promise sheet reads Coming up too, while the tab still shows what it had. Break: any good answer from the
    // server taking the line away.
    @Test func anotherPagesReadLeavesTheLine() async {
        let app = opened()
        await read(.comingUp, app, Self.good(.comingUp))
        await read(.comingUp, app)
        server.answers = [Self.good(.comingUp)]
        _ = await PromiseCalls.comingUp(app.api)
        #expect(app.line.line(for: .comingUp) != nil)
    }

    // Break: an answer this build can't read counting as a good one, so an old list says nothing.
    @Test func anAnswerThatCantBeReadIsntAGoodOne() async {
        let app = opened()
        await read(.friends, app, Self.good(.friends))
        await read(.friends, app, .json(.ok, "{}"))
        #expect(app.line.line(for: .friends) != nil)
    }

    // Opening on a slow connection: the tabs not read since say so, until they're read. Break: old pages with no line,
    // or a line on the tab that did answer.
    @Test func aSlowOpenShowsTheLineOnTheTabsStillWaiting() async {
        let app = opened()
        await read(.friends, app, Self.good(.friends))
        await read(.notes, app, Self.good(.notes))
        let reopened = Date.now
        await read(.friends, app, Self.good(.friends))
        app.line.waited(since: reopened, answered: false)
        #expect(app.line.line(for: .friends) == nil)
        #expect(app.line.line(for: .notes) != nil)
        #expect(app.line.line(for: .today) == nil)
        await read(.notes, app, Self.good(.notes))
        #expect(app.line.line(for: .notes) == nil)
    }

    // A server that takes 3 seconds is slow, and one that takes more than 10 can't be reached (Tim, 2026-12-31: the line
    // came up each time they opened Nudge). Break: the line next to the copy at 2 seconds, or never.
    @Test func aSlowServerShowsTheCopyFirstAndTheLineOnlyAfterTenSeconds() async {
        let app = opened()
        await read(.notes, app, Self.good(.notes))
        let clock = ManualClock()
        var copyShown = false
        let opening = Task {
            await app.line.opening(clock: clock, answered: { false }, showCopy: { copyShown = true })
        }
        await clock.waitForSleepers(1, dueWithin: .seconds(2))
        clock.advance(by: .seconds(2))
        await clock.waitForSleepers(1, dueWithin: .seconds(8))
        #expect(copyShown)
        #expect(app.line.line(for: .notes) == nil)
        clock.advance(by: .seconds(8))
        await opening.value
        #expect(app.line.line(for: .notes) != nil)
    }

    // The server answered the open, but Friends is still on its way; Notes isn't being read, under a page left open.
    // Break: yesterday's friends with no line, or the line on Notes with a good connection.
    @Test func onceTheServerAnsweredOnlyATabStillBeingReadIsBehind() async {
        let app = opened()
        await read(.friends, app, Self.good(.friends))
        await read(.notes, app, Self.good(.notes))
        let reopened = Date.now
        let slow = FakeServer.Held(Self.good(.friends))
        let reading = Task { await read(.friends, app, .held(slow)) }
        await slow.sent()
        app.line.waited(since: reopened, answered: true)
        #expect(app.line.line(for: .friends) != nil)
        #expect(app.line.line(for: .notes) == nil)
        slow.release()
        await reading.value
        #expect(app.line.line(for: .friends) == nil)
    }

    // Break: "Can't reach Nudge" with a good connection, because a tab moved to the new day from this phone's copy.
    @Test func showingTheCopyAloneIsntCantReachNudge() async {
        let app = opened()
        await read(.today, app, Self.good(.today))
        let today = TodayStore(api: app.api, lastUpdated: app.line)
        #expect(await today.openSaved())
        #expect(app.line.line(for: .today) == nil)
    }

    // Break: the line back on Notes, with a good connection, when an older read gives up while a newer one is out.
    @Test func anOlderReadThatFailsLateSaysNothing() async {
        let app = opened()
        let old = FakeServer.Held(.offline)
        let new = FakeServer.Held(Self.good(.notes))
        server.answers = [Self.good(.notes), .held(old), .held(new)]
        let notes = NoteListStore(api: app.api, account: "ana", friends: { [] }, lastUpdated: app.line)
        await notes.load()
        let first = Task { await notes.load() }
        await old.sent()
        let second = Task { await notes.load() }
        await new.sent()
        old.release()
        await first.value
        #expect(app.line.line(for: .notes) == nil)
        new.release()
        await second.value
    }
}
