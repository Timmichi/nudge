import NudgeUI
import SwiftUI

/// Today (spec F3): the header, the day strip, the bubbles scattered across the board, the reminders tray, the action
/// bar and the tabs. Bubbles come in the server's order (what it costs to leave them): the first gets the biggest spot
/// top left, the last peeks in off the right edge, and more than five shows "N more".
struct TodayView: View {
    let date: String
    /// The open bubbles, in the server's order.
    let bubbles: [Bubble]
    /// Today's card in the strip: everyone on today, done bubbles included, with their counts (the server's).
    let todayFaces: [StripFace]
    let streak: Int
    let stars: Int
    let done: Int
    let total: Int
    let days: [StripDay]
    let reminders: (title: String, detail: String)
    /// The tab bar's selection; HomeView's, so tapping Friends switches tabs (a constant in the sample).
    var tab: Binding<TabBar.Tab> = .constant(.today)
    var onSettings: () -> Void = {}

    /// The board's spots, most prominent first: x, y and diameter on a 402 × 478 pt board (the final screens'
    /// scattered layout; the last one peeks off the right edge).
    private static let spots: [(x: CGFloat, y: CGFloat, d: CGFloat)] = [
        (24, 20, 168), (192, 186, 152), (12, 240, 136), (232, 8, 124), (312, 352, 126),
    ]
    private static let board = CGSize(width: 402, height: 478)

    var body: some View {
        let ordered = bubbles
        let shown = Array(ordered.prefix(Self.spots.count))
        VStack(spacing: 0) {
            TodayHeader(date: date, streak: streak, stars: stars, onSettings: onSettings).padding(.top, NudgeSpace.s)
            DayStrip(todayFaces: todayFaces, done: done, total: total, days: days)
            GeometryReader { geo in
                // Fits the board to the space left, so shorter phones and larger text shrink it rather than cut it.
                let scale = min(geo.size.width / Self.board.width, geo.size.height / Self.board.height)
                ZStack(alignment: .topLeading) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, bubble in
                        let spot = Self.spots[index]
                        BubbleView(bubble, diameter: spot.d * scale)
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
                TabBar(selection: tab)
            }
            .padding(.horizontal, NudgeSpace.m)
        }
        .background(NudgeColor.sky.ignoresSafeArea())
    }
}

#if DEBUG
    /// Sample bubbles for looking at Today before F3 has real data (debug builds only, launch argument -today).
    extension TodayView {
        static var sample: TodayView {
            let face = SampleFace.named
            // In the server's order: promises, the birthday, the rhythm nudge that's due, then Nudge's other nudges.
            return TodayView(
                date: "Tue, Nov 24",
                bubbles: [
                    Bubble(
                        id: "basketball", kind: .promise, eyebrow: "Promise · 6 PM", title: "Basketball with Sam",
                        stars: 40, face: face("sam")),
                    Bubble(
                        id: "soup", kind: .promise, eyebrow: "Promise", title: "Bring Noah some soup", stars: 40,
                        face: face("noah")),
                    Bubble(
                        id: "birthday", kind: .birthday, eyebrow: "Birthday · today",
                        title: "Wish Mom a happy birthday", stars: 5, face: face("mom")),
                    Bubble(
                        id: "job", kind: .rhythm, eyebrow: "Rhythm · due Fri", title: "Ask Leo about his new job",
                        subline: "This, or any catch-up by Fri", stars: 5, face: face("leo")),
                    Bubble(
                        id: "offer", kind: .justInTime, eyebrow: "Nudge · offer day",
                        title: "Ask Priya how the offer went", stars: 5, face: face("priya")),
                    Bubble(
                        id: "photos", kind: .justInTime, eyebrow: "Nudge", title: "Send Sam the game photos",
                        stars: 5, face: face("sam")),
                ],
                todayFaces: [
                    StripFace(face("sam"), count: 2), StripFace(face("noah")), StripFace(face("mom")),
                    StripFace(face("leo")), StripFace(face("priya")),
                ],
                streak: 41, stars: 45, done: 0, total: 6,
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
