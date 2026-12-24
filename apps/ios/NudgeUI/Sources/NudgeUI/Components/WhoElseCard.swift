import SwiftUI

/// "Who else?" on a promise's card, once ＋ Add is tapped (Tim, 2026-12-23; board "Exploring · everyone on a promise",
/// phone 3): your closest four who aren't on it, then "+37 More". The screen lays it over the card with the day, time
/// and counts as, and it fills their height, so nothing on the sheet moves. Done brings them back. At five friends, the
/// most a promise holds, the faces fade.
public struct WhoElseCard: View {
    let friends: [ClosestFaces.Friend]
    let full: Bool
    let none: String
    let tap: (String) -> Void
    let more: () -> Void
    let done: () -> Void

    /// - Parameters:
    ///   - friends: everyone who can be put on it, closest first.
    ///   - full: it has five friends.
    ///   - none: what it says in place of the faces when there's nobody to put on.
    ///   - tap: puts a friend on, with their id.
    ///   - more: opens the list of everyone.
    public init(
        friends: [ClosestFaces.Friend], full: Bool, none: String, tap: @escaping (String) -> Void,
        more: @escaping () -> Void, done: @escaping () -> Void
    ) {
        self.friends = friends
        self.full = full
        self.none = none
        self.tap = tap
        self.more = more
        self.done = done
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Who else?").accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: done) {
                    Text("Done").frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // A finger's height, without pushing the faces down.
                .padding(.vertical, -12)
            }
            .font(NudgeFont.body(15, .bold, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
            if friends.isEmpty {
                Text(none).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
            } else {
                ClosestFaces(friends: friends, tap: tap, more: more).opacity(full ? 0.4 : 1).disabled(full)
            }
        }
        // From the top, so the title stays where it is once nobody is left.
        .padding(.horizontal, 16).padding(.top, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(NudgeColor.paper, in: card)
        .overlay(card.strokeBorder(NudgeColor.chipEdge))
    }

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: NudgeRadius.row) }
}

/// Every state of the card, at the height of the three rows it covers: 41 friends to pick from, two, five on it
/// already, and nobody left to add.
public struct WhoElseCardStates: View {
    public init() {}

    private static func friends(_ people: [Bubble.Person], others: Int = 0) -> [ClosestFaces.Friend] {
        (people + (0..<others).map { Bubble.Person(name: "Friend \($0)") }).map { .init(id: $0.name, person: $0) }
    }

    public var body: some View {
        VStack(spacing: NudgeSpace.l) {
            card(Self.friends([.noah, .priya, .mom, .sam], others: 37))
            card(Self.friends(["Leo Moss", "Ana Reyes"].map { Bubble.Person(name: $0) }))
            card(
                Self.friends(
                    ["Ben Hale", "Mia Cruz", "Ana Reyes"].map { Bubble.Person(name: $0) } + [.mom], others: 33),
                full: true)
            card([])
        }
    }

    private func card(_ friends: [ClosestFaces.Friend], full: Bool = false) -> some View {
        WhoElseCard(
            friends: friends, full: full, none: "All your friends are on it.", tap: { _ in }, more: {}, done: {}
        )
        .frame(height: 151)
    }
}

#Preview("Who else?") {
    ScrollView { WhoElseCardStates().padding(NudgeSheetSpace.side) }.nudgeSoftPage()
}

#Preview("Who else?, dark") {
    ScrollView { WhoElseCardStates().padding(NudgeSheetSpace.side) }.nudgeSoftPage().preferredColorScheme(.dark)
}
