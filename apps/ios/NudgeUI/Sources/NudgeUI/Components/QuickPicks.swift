import SwiftUI

/// A new promise's day or time, picked without leaving the keyboard (`specs/014-quick-promise`; board "Exploring · a
/// faster new promise", frame 6): chips in a row on the keyboard's top edge, the lit one maroon, scrolled into view.
/// A day's chip shows who's already on it, as Today's strip does: two faces, then "+2"; a dot for a promise to
/// yourself. Return takes the lit one; a tap takes any.
public struct QuickPicks: View {
    public struct Pick: Identifiable, Sendable {
        public let id: String
        /// "Today", "Thu 26", "7 PM", "More days…".
        public let title: String
        /// Who's already on that day, in order.
        public let people: [Bubble.Person]
        /// Something on that day with nobody on it (a promise to yourself): a dot.
        public let justYou: Bool
        /// What VoiceOver says ("Friday, November 27, 2 plans").
        public let spoken: String

        public init(
            id: String, title: String, people: [Bubble.Person] = [], justYou: Bool = false, spoken: String? = nil
        ) {
            self.id = id
            self.title = title
            self.people = people
            self.justYou = justYou
            self.spoken = spoken ?? title
        }
    }

    let picks: [Pick]
    let lit: String?
    let onPick: (String) -> Void
    /// Off only for the snapshot test, which can't draw a scroll view.
    var scrolls = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(picks: [Pick], lit: String?, onPick: @escaping (String) -> Void) {
        self.picks = picks
        self.lit = lit
        self.onPick = onPick
    }

    public var body: some View {
        Group {
            if scrolls {
                ScrollViewReader { scroller in
                    ScrollView(.horizontal) { row }
                        .scrollIndicators(.hidden)
                        // The chips fade out at the strip's ends instead of being cut, so a row that runs on reads as
                        // one to scroll (Tim, 2026-12-16: "M…" cut at the screen's edge).
                        .mask(fadedEnds)
                        .onChange(of: lit, initial: true) { _, lit in
                            guard let lit else { return }
                            withAnimation(reduceMotion ? nil : NudgeMotion.settle) {
                                scroller.scrollTo(lit, anchor: .center)
                            }
                        }
                }
            } else {
                row
            }
        }
        // Room above and below the chips, as Reminders' strip has, so they never touch its edges (Tim, 2026-12-16).
        .padding(.vertical, NudgeSpace.s)
        // The strip sits on the keyboard's edge: one line, so past this size the words stop growing.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var row: some View {
        HStack(spacing: NudgeSpace.s) {
            ForEach(picks) { pick in chip(pick).id(pick.id) }
        }
        // The first and last chips start clear of the faded ends.
        .padding(.horizontal, NudgeSpace.l)
    }

    private var fadedEnds: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: NudgeSpace.l)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: NudgeSpace.l)
        }
    }

    fileprivate func scrolling(_ scrolls: Bool) -> QuickPicks {
        var picks = self
        picks.scrolls = scrolls
        return picks
    }

    private func chip(_ pick: Pick) -> some View {
        let on = pick.id == lit
        return Button {
            onPick(pick.id)
        } label: {
            HStack(spacing: 6) {
                Text(pick.title).font(NudgeFont.body(15, on ? .heavy : .semibold, relativeTo: .subheadline))
                    .foregroundStyle(on ? .white : NudgeColor.ink)
                    .lineLimit(1)
                onDay(pick, on: on)
            }
            .padding(.leading, 14).padding(.trailing, pick.people.isEmpty ? 14 : 10)
            .frame(height: 36)
            .background(on ? NudgeColor.maroonFill : NudgeColor.paper, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? .clear : NudgeColor.chipEdge, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pick.spoken)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder
    private func onDay(_ pick: Pick, on: Bool) -> some View {
        if !pick.people.isEmpty {
            HStack(spacing: -6) {
                ForEach(Array(pick.people.prefix(2).enumerated()), id: \.offset) { index, person in
                    PersonPhoto(name: person.name, photo: person.photo, size: 20)
                        .overlay(Circle().strokeBorder(NudgeColor.paper, lineWidth: 1.5))
                        .zIndex(Double(2 - index))
                }
                if pick.people.count > 2 {
                    Text("+\(pick.people.count - 2)").font(NudgeFont.body(11, .heavy, relativeTo: .caption2))
                        .foregroundStyle(on ? .white : NudgeColor.inkSoft).padding(.leading, 9)
                }
            }
        } else if pick.justYou {
            Circle().fill(on ? .white : NudgeColor.inkSoft).frame(width: 5, height: 5)
        }
    }
}

/// The picks as the board shows them (frame 6): days with who's already on them, Fri 27 lit, a dot for a promise to
/// yourself; then times, 7 PM lit. A few to a row, the width of the snapshot.
public struct QuickPicksStates: View {
    let scrolls: Bool

    /// - Parameter scrolls: off for the snapshot test, which can't draw a scroll view.
    public init(scrolls: Bool = true) { self.scrolls = scrolls }

    private static func people(_ names: String...) -> [Bubble.Person] { names.map { Bubble.Person(name: $0) } }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            QuickPicks(
                picks: [
                    .init(id: "today", title: "Today", people: Self.people("Sam", "Mom")),
                    .init(id: "tomorrow", title: "Tomorrow", people: Self.people("Sam")),
                ], lit: nil
            ) { _ in }.scrolling(scrolls)
            QuickPicks(
                picks: [
                    .init(id: "fri", title: "Fri 27", people: Self.people("Noah", "Leo", "Sam", "Priya")),
                    .init(id: "sun", title: "Sun 29", justYou: true),
                ], lit: "fri"
            ) { _ in }.scrolling(scrolls)
            QuickPicks(picks: [.init(id: "more", title: "More days…")], lit: nil) { _ in }.scrolling(scrolls)
            QuickPicks(
                picks: ["No time", "6 PM", "7 PM"].map { .init(id: $0, title: $0) }, lit: "7 PM"
            ) { _ in }.scrolling(scrolls)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Quick picks: days with who's on them, times") {
    QuickPicksStates().padding(.vertical).nudgeSoftPage()
}

#Preview("Quick picks, dark") {
    QuickPicksStates().padding(.vertical).nudgeSoftPage().preferredColorScheme(.dark)
}
