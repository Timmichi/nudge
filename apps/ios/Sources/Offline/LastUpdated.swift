import Foundation
import NudgeUI

/// Which tabs show something older because Nudge couldn't be reached, and when each was last read: the line under a
/// tab's title (specs/020-offline, "Opening"). Each tab's store tells it how the tab's own read went.
@MainActor @Observable final class LastUpdated {
    /// When what each tab shows was read; none for a tab with nothing to show.
    private var read: [TabBar.Tab: Date] = [:]
    /// The tabs that couldn't be read again since.
    private var behind: Set<TabBar.Tab> = []
    /// How many reads of each tab are on their way.
    @ObservationIgnored private var reading: [TabBar.Tab: Int] = [:]
    /// When this phone's copy of a tab was saved.
    @ObservationIgnored private let copySaved: (TabBar.Tab) -> Date?
    /// How many changes are kept on this phone until the server answers.
    @ObservationIgnored var waiting: () -> Int = { 0 }

    init(copySaved: @escaping (TabBar.Tab) -> Date? = { _ in nil }) { self.copySaved = copySaved }

    /// A read of the tab starts. Each one ends, whatever came of it.
    func started(_ tab: TabBar.Tab) { reading[tab, default: 0] += 1 }
    func ended(_ tab: TabBar.Tab) { reading[tab, default: 0] -= 1 }

    /// The server answered, and the tab shows it.
    func answered(_ tab: TabBar.Tab) {
        read[tab] = .now
        behind.remove(tab)
    }

    /// The tab shows this phone's copy. That alone doesn't mean Nudge can't be reached: under a page left open overnight,
    /// a tab moves to the new day this way and is read when you go back.
    func opened(_ tab: TabBar.Tab) { read[tab] = copySaved(tab) ?? read[tab] }

    /// The tab's read failed, or a change made on it got no answer: what it shows, if anything, stays.
    func missed(_ tab: TabBar.Tab) { behind.insert(tab) }

    /// Each time Nudge opens: after 2 seconds with no answer it shows this phone's copy, and after 10 the line says Nudge
    /// can't be reached.
    func opening(
        clock: any Clock<Duration> = ContinuousClock(), answered: () -> Bool, showCopy: () async -> Void
    ) async {
        let opened = Date.now
        guard (try? await clock.sleep(for: .seconds(2))) != nil else { return }
        await showCopy()
        guard (try? await clock.sleep(for: .seconds(8))) != nil else { return }
        waited(since: opened, answered: answered())
    }

    /// Nudge opened at `opened` and has waited long enough for the tabs not read since.
    /// - Parameter answered: the server answered this open, so only tabs whose read is still on its way are behind.
    func waited(since opened: Date, answered: Bool) {
        behind.formUnion(
            TabBar.Tab.allCases.filter {
                read[$0, default: .distantPast] < opened && (!answered || reading[$0, default: 0] > 0)
            })
    }

    /// "Can't reach Nudge · Last updated 9:10 PM", or the date ("Tue Dec 22") from before today's 3 AM. With changes
    /// waiting it counts those instead.
    func line(for tab: TabBar.Tab, now: Date = .now) -> String? {
        guard behind.contains(tab), let last = read[tab] else { return nil }
        let count = waiting()
        if count > 0 { return "Can't reach Nudge · \(count == 1 ? "1 change" : "\(count) changes") will save later" }
        let when =
            NudgeDay.of(last) == NudgeDay.of(now)
            ? last.formatted(date: .omitted, time: .shortened) : Self.words(NudgeDay.of(last))
        return "Can't reach Nudge · Last updated \(when)"
    }

    /// "2026-12-22" as "Tue Dec 22".
    nonisolated static func words(_ day: String) -> String {
        LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day()).replacing(",", with: "")
    }
}
