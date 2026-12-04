import NudgeUI
import SwiftUI

/// Today (spec F3): the header, the day strip, the bubbles scattered across the board, the reminders tray, the action
/// bar and the tabs. Bubbles are placed in order of what it costs to leave them (`TodayOrder`): the first gets the
/// biggest spot top left, the last peeks in off the right edge, and more than five shows "N more".
struct TodayView: View {
    struct Entry: Identifiable {
        let item: TodayItem
        let bubble: Bubble
        /// Whose bubble it is, so the day strip shows each friend once.
        let friend: String?
        var id: String { item.id }
    }

    let date: String
    let entries: [Entry]
    let streak: Int
    let stars: Int
    let done: Int
    let days: [StripDay]
    let reminders: (title: String, detail: String)
    @State private var tab = TabBar.Tab.today

    /// The board's spots, most prominent first: x, y and diameter on a 402 × 478 pt board (the final screens'
    /// scattered layout; the last one peeks off the right edge).
    private static let spots: [(x: CGFloat, y: CGFloat, d: CGFloat)] = [
        (24, 20, 168), (192, 186, 152), (12, 240, 136), (232, 8, 124), (312, 352, 126),
    ]
    private static let board = CGSize(width: 402, height: 478)

    var body: some View {
        let ordered = entries.sorted { TodayOrder.areInOrder($0.item, $1.item) }
        let shown = Array(ordered.prefix(Self.spots.count))
        VStack(spacing: 0) {
            TodayHeader(date: date, streak: streak, stars: stars).padding(.top, NudgeSpace.s)
            DayStrip(todayFaces: Self.faces(ordered), done: done, total: ordered.count, days: days)
            GeometryReader { geo in
                // Fits the board to the space left, so shorter phones and larger text shrink it rather than cut it.
                let scale = min(geo.size.width / Self.board.width, geo.size.height / Self.board.height)
                ZStack(alignment: .topLeading) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, entry in
                        let spot = Self.spots[index]
                        BubbleView(entry.bubble, diameter: spot.d * scale)
                            .offset(x: spot.x * scale, y: spot.y * scale)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .overlay(alignment: .bottomLeading) {
                    if ordered.count > shown.count {
                        // In the gap under the third spot, clear of the bubbles.
                        Chip(
                            systemImage: "ellipsis", text: "\(ordered.count - shown.count) more",
                            label: "\(ordered.count - shown.count) more bubbles"
                        )
                        .padding(.leading, NudgeSpace.xxl).padding(.bottom, NudgeSpace.s)
                    }
                }
            }
            .clipped()
            VStack(spacing: NudgeSpace.s) {
                ReminderTray(title: reminders.title, detail: reminders.detail)
                ActionBar()
                TabBar(selection: $tab)
            }
            .padding(.horizontal, NudgeSpace.m)
        }
        .background(NudgeColor.sky.ignoresSafeArea())
    }

    /// One face per friend, in bubble order, with how many bubbles they have today.
    private static func faces(_ ordered: [Entry]) -> [StripFace] {
        var seen: [String: Int] = [:]
        var faces: [StripFace] = []
        for entry in ordered {
            if let friend = entry.friend, let index = seen[friend] {
                faces[index] = StripFace(faces[index].image, count: faces[index].count + 1)
            } else {
                if let friend = entry.friend { seen[friend] = faces.count }
                faces.append(StripFace(entry.bubble.face))
            }
        }
        return faces
    }
}

#if DEBUG
    /// Sample bubbles for looking at Today before F3 has real data (debug builds only, launch argument -today).
    extension TodayView {
        static var sample: TodayView {
            let face = SampleFace.named
            let now = Date()
            func entry(_ id: String, _ kind: TodayItem.Kind, _ bubble: Bubble, hour: Int? = nil) -> Entry {
                let time = hour.flatMap { Calendar.current.date(bySettingHour: $0, minute: 0, second: 0, of: now) }
                let friend = ["offer": "priya", "job": "leo", "basketball": "sam", "birthday": "mom", "soup": "noah"][
                    id]
                return Entry(
                    item: TodayItem(id: id, kind: kind, time: time, waitingSince: now), bubble: bubble,
                    friend: friend ?? "sam")
            }
            return TodayView(
                date: "Tue, Nov 24",
                entries: [
                    entry(
                        "offer", .otherNudge,
                        Bubble(
                            id: "offer", kind: .justInTime, eyebrow: "Nudge · offer day",
                            title: "Ask Priya how the offer went", stars: 5, face: face("priya"))),
                    entry(
                        "job", .rhythmDue,
                        Bubble(
                            id: "job", kind: .rhythm, eyebrow: "Rhythm · due Fri", title: "Ask Leo about his new job",
                            subline: "This, or any catch-up by Fri", stars: 5, face: face("leo"))),
                    entry(
                        "basketball", .promise,
                        Bubble(
                            id: "basketball", kind: .promise, eyebrow: "Promise · 6 PM", title: "Basketball with Sam",
                            stars: 40, face: face("sam")), hour: 18),
                    entry(
                        "birthday", .fromSomeone,
                        Bubble(
                            id: "birthday", kind: .birthday, eyebrow: "Birthday · today",
                            title: "Wish Mom a happy birthday", stars: 5, face: face("mom"))),
                    entry(
                        "soup", .promise,
                        Bubble(
                            id: "soup", kind: .promise, eyebrow: "Promise", title: "Bring Noah some soup", stars: 40,
                            face: face("noah"))),
                    entry(
                        "photos", .otherNudge,
                        Bubble(
                            id: "photos", kind: .justInTime, eyebrow: "Nudge", title: "Send Sam the game photos",
                            stars: 5, face: face("sam"))),
                ],
                streak: 41, stars: 45, done: 0,
                days: [
                    StripDay(id: "wed", name: "Wed", faces: [StripFace(face("sam"))]),
                    StripDay(id: "thu", name: "Thu", faces: [StripFace(face("priya")), StripFace(face("mom"))]),
                    StripDay(
                        id: "fri", name: "Fri",
                        faces: [StripFace(face("noah")), StripFace(face("leo")), StripFace(face("sam"))]),
                ],
                reminders: ("2 reminders today", "Pick up Sam's jersey · Gym at 6 PM"))
        }
    }

    #Preview("Today, sample") { TodayView.sample }
#endif
