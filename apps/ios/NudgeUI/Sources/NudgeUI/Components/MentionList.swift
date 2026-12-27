import SwiftUI

/// Your friends on a glass tray, opened by typing @ (Tim, 2026-12-23; board "Exploring · mention a friend with @", phones
/// 1, 2, 5 and 10; specs/015-notes, "Picking a friend with @"). The same list in the chat, a note and search: the screen
/// puts it right above the keyboard or the chat's box, with its bottom held there, so it shrinks downward as you type.
///
/// Four friends and part of the fifth show, so you can see it scrolls. It's as tall as its friends when they all fit.
public struct MentionList: View {
    let friends: [ClosestFaces.Friend]
    let onSoftPage: Bool
    let tallest: CGFloat
    let pick: (String) -> Void
    /// Off for the snapshot tests, which draw a scroll view empty: the same rows, cut at the same height.
    var scrolls = true
    @State private var place = ScrollPosition(edge: .top)
    /// The reader's text size, on the same curve as a name's.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize

    /// - Parameters:
    ///   - friends: who to show, closest first. Each row says `person`'s short name: "Noah", or "Sam Lee" when two
    ///     friends are called Sam.
    ///   - onSoftPage: over a pale page, not Today's sky (`nudgeChromeGlass`).
    ///   - tallest: the room there is above the keyboard or the box.
    ///   - pick: a friend was tapped, with their id.
    public init(
        friends: [ClosestFaces.Friend], onSoftPage: Bool, tallest: CGFloat = .infinity,
        pick: @escaping (String) -> Void
    ) {
        self.friends = friends
        self.onSoftPage = onSoftPage
        self.tallest = tallest
        self.pick = pick
    }

    /// Above the first friend and below the last.
    private static let inside: CGFloat = 7
    private static let corner: CGFloat = 26

    /// The board's 52 points, or taller where the text is.
    private var row: CGFloat { max(52, ActionBox.lineHeight(textScale) + 2 * NudgeSpace.s) }

    /// How tall the tray is: every friend when at most four fit, or as many whole rows as fit, up to four, and part of the
    /// next one. Never less than one row and a part.
    static func height(friends: Int, row: CGFloat, tallest: CGFloat) -> CGFloat {
        let whole = CGFloat(friends) * row + 2 * inside
        guard friends > 4 || whole > tallest else { return whole }
        let part = 0.6
        let fits = ((tallest - inside) / row - part).rounded(.down)
        return min(whole, inside + (min(max(fits, 1), 4) + part) * row)
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner)
        list
            .frame(height: Self.height(friends: friends.count, row: row, tallest: tallest), alignment: .top)
            .clipShape(shape)
            .nudgeChromeGlass(in: shape, onSoftPage: onSoftPage, interactive: false)
            .contentShape(shape)
            .animation(reduceMotion ? nil : NudgeMotion.settle, value: friends.map(\.id))
            // Scrolled down, then another letter: the closest match is back in sight.
            .onChange(of: friends.map(\.id)) { place.scrollTo(edge: .top) }
            .accessibilityElement(children: .contain).accessibilityLabel("Friends")
    }

    @ViewBuilder private var list: some View {
        if scrolls {
            ScrollView { rows }
                .scrollPosition($place).scrollBounceBehavior(.basedOnSize)
                // The keyboard stays: you're in the middle of a word.
                .scrollDismissesKeyboard(.never)
        } else {
            rows
        }
    }

    private var rows: some View {
        LazyVStack(spacing: 0) {
            ForEach(friends) { friend in
                Button {
                    pick(friend.id)
                } label: {
                    HStack(spacing: 13) {
                        // The face stays 36 points, so its initials stay the size that fits in it.
                        PersonPhoto(name: friend.person.name, photo: friend.person.photo, size: 36)
                            .dynamicTypeSize(.large)
                        Text(friend.person.calledBy).font(NudgeFont.body(17, .semibold, relativeTo: .body))
                            .foregroundStyle(NudgeColor.ink).lineLimit(1).truncationMode(.tail)
                            // At the largest sizes "Samantha Lee" and "Samantha Ortiz" were both "Samanth…".
                            .minimumScaleFactor(textSize.isAccessibilitySize ? 0.6 : 1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 18).frame(height: row)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(friend.person.calledBy)
            }
        }
        .padding(.vertical, Self.inside)
    }
}

/// Every state of the list, in parts (each its own snapshot). `many`: 42 friends, then 5. `few`: one friend, two Sams
/// with their last names, and a name too long for its row. `small`: 42 friends on the narrowest phone, with little room
/// above the keyboard. The largest text is `few` and `small` again. Some have no photo, to keep the pictures small.
public struct MentionListStates: View {
    public enum Part: Sendable {
        case many
        case few
        case small
    }

    let part: Part
    let scrolls: Bool

    /// - Parameter scrolls: off for the snapshot tests, which draw a scroll view empty.
    public init(_ part: Part, scrolls: Bool = true) {
        self.part = part
        self.scrolls = scrolls
    }

    private static let samLee = Bubble.Person(name: "Sam Lee", shortName: "Sam Lee", photo: SampleFace.named("sam"))
    private static let samOrtiz = Bubble.Person(name: "Sam Ortiz", shortName: "Sam Ortiz")
    private static let leo = Bubble.Person(name: "Leo Moss", photo: SampleFace.named("leo"))
    /// The board's five, closest first.
    static let closest: [Bubble.Person] = [.noah, .priya, .mom, samLee, leo]

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            switch part {
            case .many:
                list(Self.closest + (0..<37).map { Bubble.Person(name: "Friend \($0)") })
                list(["Ben Hale", "Mia Cruz", "Ana Reyes", "Omar Diaz", "Eva Stone"].map { Bubble.Person(name: $0) })
            case .few:
                list([.noah])
                list([Self.samLee, Self.samOrtiz])
                list([Bubble.Person(name: "Bartholomew Fry", shortName: "Bartholomew Montgomery-Fitzgerald Fry"), .mom])
            case .small:
                list(Self.closest + (0..<37).map { Bubble.Person(name: "Friend \($0)") }, tallest: 200)
                    .frame(width: 288)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func list(_ people: [Bubble.Person], tallest: CGFloat = .infinity) -> some View {
        var list = MentionList(
            friends: people.map { .init(id: $0.name, person: $0) }, onSoftPage: true, tallest: tallest, pick: { _ in })
        list.scrolls = scrolls
        return list
    }
}

#Preview("Friend list on @") {
    ScrollView {
        VStack(spacing: NudgeSpace.xl) {
            MentionListStates(.many)
            MentionListStates(.few)
            MentionListStates(.small)
        }
        .padding(NudgeSpace.l)
    }
    .nudgeSoftPage()
}

#Preview("Friend list on @, dark") {
    ScrollView {
        VStack(spacing: NudgeSpace.xl) {
            MentionListStates(.many)
            MentionListStates(.few)
        }
        .padding(NudgeSpace.l)
    }
    .nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("Friend list on @, largest text") {
    ScrollView {
        VStack(spacing: NudgeSpace.xl) {
            MentionListStates(.few)
            MentionListStates(.small)
        }
        .padding(NudgeSpace.l)
    }
    .nudgeSoftPage().dynamicTypeSize(.accessibility5)
}
