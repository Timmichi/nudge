#if NUDGE_TEST_ERROR_BUTTON
    import Foundation
    import NudgeUI

    /// Staging and Debug builds only: a pretend check-in for your first three friends, for screenshots until the
    /// server's GET and POST /check-in land (F7 task 5). Launch with `-checkInSample` and one of `yesterday`,
    /// `picking`, `afterNo` or `several`. Submit goes through and saves nothing.
    @MainActor final class CheckInSamples: CheckInSource {
        enum Shot: String {
            case yesterday, picking, afterNo, several
        }

        let shot: Shot
        let friends: FriendsStore
        /// Today's Nudge day.
        let today: () -> String?

        /// The sample asked for at launch, or nil.
        static func launched(friends: FriendsStore, today: @escaping () -> String?) -> CheckInSamples? {
            let arguments = ProcessInfo.processInfo.arguments
            guard let at = arguments.firstIndex(of: "-checkInSample"), at + 1 < arguments.count,
                let shot = Shot(rawValue: arguments[at + 1])
            else { return nil }
            return CheckInSamples(shot: shot, friends: friends, today: today)
        }

        init(shot: Shot, friends: FriendsStore, today: @escaping () -> String?) {
            self.shot = shot
            self.friends = friends
            self.today = today
        }

        func waiting() async -> [CheckInDay]? {
            await friends.load()
            let today = today() ?? Date.now.formatted(.iso8601.year().month().day())
            let ids = friends.all.prefix(3).map(\.id)
            func id(_ at: Int) -> String? { at < ids.count ? ids[at] : nil }
            let closes = Calendar.current.date(bySettingHour: 20, minute: 40, second: 0, of: .now) ?? .now
            let yesterday = LocalDay.adding(-1, to: today)
            let several = shot == .several
            let promise = CheckInRow(
                day: several ? LocalDay.adding(-5, to: today) : yesterday, bubbleId: "sample-1", friendId: id(0),
                title: "Call \(name(id(0)))", kind: .promise,
                answers: [.yes, .no], needsAnswer: true)
            let rhythm = CheckInRow(
                day: several ? LocalDay.adding(-2, to: today) : yesterday, bubbleId: "sample-2", friendId: id(1),
                title: "Text \(name(id(1)))", kind: .rhythm,
                answers: [.yes, .moveToToday], needsAnswer: true)
            let justInTime = CheckInRow(
                day: yesterday, bubbleId: "sample-3", friendId: id(2), title: "Wish \(name(id(2))) luck",
                kind: .justInTime,
                answers: [.yes, .skip], needsAnswer: true)
            guard shot == .several else {
                return [
                    .init(day: LocalDay.adding(-1, to: today), closesAt: closes, rows: [promise, rhythm, justInTime])
                ]
            }
            return [
                .init(day: LocalDay.adding(-5, to: today), closesAt: closes, rows: [promise]),
                .init(day: LocalDay.adding(-2, to: today), closesAt: closes, rows: [rhythm]),
                .init(day: LocalDay.adding(-1, to: today), closesAt: closes, rows: [justInTime]),
            ]
        }

        func submit(actionId: String, answers: [CheckInStore.Sent]) async -> Bool { true }

        /// The answers each shot shows already picked.
        func preset(_ store: CheckInStore) {
            let rows = store.rows
            guard rows.count == 3, shot == .picking || shot == .afterNo else { return }
            store.pick(shot == .afterNo ? .no : .yes, for: rows[0])
            store.pick(.moveToToday, for: rows[1])
            if shot == .afterNo { store.pick(.yes, for: rows[2]) }
        }

        private func name(_ id: String?) -> String { friends.all.first { $0.id == id }?.name ?? "Priya" }
    }
#endif
