import Foundation
import NudgeUI
import OpenAPIRuntime

/// Today and the next 6 days from GET /v1/today (specs/004-today), all in one answer so moving between days needs no
/// request: each day's open bubbles in the server's order, what was done today, and the strip's faces and counts. The
/// phone never sorts or words a bubble: the server does both (spec section 5, "The backend owns every rule").
struct TodayBoard: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        let id: String
        let kind: Bubble.Kind
        /// The small line on top, as the server wrote it ("Promise · 6 PM").
        let label: String
        let title: String
        /// The line under the title ("This, or any catch-up by Fri").
        let line: String?
        let stars: Int
        /// Who it's for, shown in its chip; nil for a promise to yourself, which has no chip.
        let friendName: String?
    }

    struct Day: Equatable, Sendable {
        /// A friend on that day, with how many bubbles they have.
        struct Face: Equatable, Sendable {
            let friendID: String
            /// For the initials in the strip's photo circle, until contact photos.
            let name: String
            let count: Int
        }

        /// YYYY-MM-DD, your local date.
        let date: String
        /// "Wed".
        let name: String
        /// The day's open bubbles, in order.
        let open: [Item]
        /// Everyone on that day once, first on the board first.
        let faces: [Face]
        let done: Int
        let total: Int
    }

    /// With no friends Today asks who you want to keep up with; with some and nothing on the board, it's a quiet day.
    let hasFriends: Bool

    /// The empty Today ("Add a friend"): no friends and nothing on any day, so a promise to yourself still shows.
    var asksForAFriend: Bool { !hasFriends && days.allSatisfy { $0.open.isEmpty } }
    /// Today first, then the next 6 days.
    let days: [Day]

    enum Result: Equatable, Sendable {
        case loaded(TodayBoard)
        /// Offline, the server down, or an answer we can't use: Today says "Couldn't reach Nudge".
        case failed
    }

    static func load(from api: Client) async -> Result {
        guard let output = try? await api.getToday(), case .ok(let ok) = output, case .json(let body) = ok.body,
            !body.days.isEmpty
        else { return .failed }
        return .loaded(
            TodayBoard(
                hasFriends: body.hasFriends,
                days: body.days.map { day in
                    Day(
                        date: day.date, name: day.name,
                        open: day.bubbles.filter { $0.state == .open }.map { bubble in
                            Item(
                                id: bubble.id, kind: kind(bubble.kind, bubble.nudgeType), label: bubble.label,
                                title: bubble.text, line: bubble.line, stars: bubble.stars,
                                friendName: bubble.friend?.name)
                        },
                        faces: day.friends.map { Day.Face(friendID: $0.id, name: $0.name, count: $0.count) },
                        done: day.done,
                        total: day.total)
                }))
    }

    private typealias Payload = Operations.getToday.Output.Ok.Body.jsonPayload.daysPayloadPayload.bubblesPayloadPayload

    /// The stamp on the rim: a promise, or which kind of nudge.
    private static func kind(_ kind: Payload.kindPayload, _ nudgeType: Payload.nudgeTypePayload?) -> Bubble.Kind {
        switch (kind, nudgeType) {
        case (.promise, _): .promise
        case (.nudge, .birthday): .birthday
        case (.nudge, .rhythm): .rhythm
        case (.nudge, .just_in_time), (.nudge, nil): .justInTime
        }
    }
}
