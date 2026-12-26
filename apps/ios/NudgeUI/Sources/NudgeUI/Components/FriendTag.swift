import SwiftUI

/// How it's going with a friend, in a word or two (spec 008, "Tags"; board "Friends · Who needs you" and "Leo's page").
/// The server decides which one.
public struct FriendTag: View {
    public enum State: CaseIterable, Sendable {
        /// Not late, and not due today.
        case caughtUp
        /// Their day is today.
        case due
        /// 1 or 2 days late, or you let a promise go.
        case drifting
        /// 3 days late or more.
        case farAway
        case onBreak

        public var words: String {
            switch self {
            case .caughtUp: "Caught up"
            case .due: "Due"
            case .drifting: "Drifting"
            case .farAway: "Far away"
            case .onBreak: "On a break"
            }
        }
    }

    let state: State

    public init(_ state: State) { self.state = state }

    public var body: some View {
        Text(state.words).font(NudgeFont.body(13, .bold, relativeTo: .footnote)).foregroundStyle(ink)
            // Always on one line, as wide as its words.
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 10).padding(.vertical, NudgeSpace.xs)
            .background(fill, in: Capsule())
    }

    private var ink: Color {
        switch state {
        case .caughtUp: NudgeColor.doneInk
        // White on ink, and dark on white in dark.
        case .due: NudgeColor.paper
        case .drifting: NudgeColor.drifting
        case .farAway: NudgeColor.onFill
        case .onBreak: NudgeColor.inkSoft
        }
    }

    private var fill: Color {
        switch state {
        case .caughtUp: NudgeColor.sage.opacity(0.13)
        case .due: NudgeColor.ink
        case .drifting: NudgeColor.flameGlow.opacity(0.15)
        case .farAway: NudgeColor.maroonFill
        case .onBreak: NudgeColor.field
        }
    }
}

/// Every tag on a friend's row, as on the board, then a long name with the longest tag.
public struct FriendTagStates: View {
    public enum Part: Sendable {
        case all
        /// Two rows, for large text: all of them make a picture over git's 200 KB.
        case two
    }

    let part: Part

    public init(_ part: Part = .all) { self.part = part }

    public var body: some View {
        switch part {
        case .all: all
        case .two:
            card {
                mom
                long
            }
        }
    }

    private var mom: FriendRow {
        FriendRow(name: "Mom", photo: SampleFace.named("mom"), status: "Every week, due today", tag: .due)
    }

    private var long: FriendRow {
        FriendRow(name: "Christopher-James Montgomery", status: "Back Mon, Jan 11", tag: .onBreak)
    }

    private var all: some View {
        VStack(spacing: 0) {
            ListHeader("Needs you", count: 3)
            card {
                FriendRow(name: "Sam", photo: SampleFace.named("sam"), status: "4 days late", tag: .farAway)
                FriendRow(name: "Leo", photo: SampleFace.named("leo"), status: "1 day late", tag: .drifting)
                mom
            }
            ListHeader("Everyone else")
            card {
                FriendRow(name: "Priya", photo: SampleFace.named("priya"), status: "Due Tue, Jan 5", tag: .caughtUp)
                FriendRow(name: "Noah", photo: SampleFace.named("noah"), status: "Back Mon, Jan 11", tag: .onBreak)
                long
            }
        }
    }

    private func card(@ViewBuilder rows: () -> some View) -> some View {
        VStack(spacing: 0, content: rows).padding(.horizontal, NudgeSpace.l)
            .nudgeCard(radius: NudgeRadius.card)
    }
}

#Preview("Friend tags") { FriendTagStates().padding().background(NudgeColor.softPage) }
#Preview("Friend tags, dark") {
    FriendTagStates().padding().background(NudgeColor.softPage).preferredColorScheme(.dark)
}
#Preview("Friend tags, large text") {
    ScrollView { FriendTagStates().padding() }.background(NudgeColor.softPage)
        .dynamicTypeSize(.accessibility2)
}
