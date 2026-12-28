import SwiftUI

/// The two numbers at the top of a friend's page, each over what it counts (spec 008; board "Leo's page"): "13 of 16"
/// on time, and the stars with them. Side by side, and one above the other when the words don't fit.
public struct FriendNumbers: View {
    let name: String
    let onTime: (good: Int, of: Int)?
    let stars: Int?
    let showsHistory: (() -> Void)?

    /// - Parameters:
    ///   - name: the friend's, as the page's sentences say it.
    ///   - onTime: out of everything that came due in the last 90 days; nil shows no tile.
    ///   - stars: earned with them; nil shows no tile.
    ///   - showsHistory: goes to everything the first number counts; nil when there's nothing to go to.
    public init(name: String, onTime: (good: Int, of: Int)?, stars: Int?, showsHistory: (() -> Void)? = nil) {
        self.name = name
        self.onTime = onTime
        self.stars = stars
        self.showsHistory = showsHistory
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: NudgeSpace.s) { tiles.lineLimit(1) }
            VStack(spacing: NudgeSpace.s) { tiles }
        }
        // Both as tall as the taller one.
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var tiles: some View {
        if let onTime {
            if let showsHistory {
                Button(action: showsHistory) { onTimeTile(onTime) }.buttonStyle(.plain)
                    .accessibilityHint("Shows everything with \(name)")
            } else {
                onTimeTile(onTime)
            }
        }
        if let stars {
            tile("stars with \(name)") {
                HStack(spacing: 6) {
                    RainbowStar(size: 19, relativeTo: .title3)
                    Text(StarCount.shown(stars))
                }
            }
            .accessibilityLabel("\(StarCount.shown(stars)) stars with \(name)")
        }
    }

    private func onTimeTile(_ onTime: (good: Int, of: Int)) -> some View {
        tile("on time, last 90 days") { Text("\(onTime.good) of \(onTime.of)") }
            .accessibilityLabel("On time, last 90 days: \(onTime.good) of \(onTime.of)")
    }

    private func tile(_ words: String, @ViewBuilder number: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            number().font(NudgeFont.display(21, relativeTo: .title3)).foregroundStyle(NudgeColor.ink)
            Text(words).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
        }
        .padding(.horizontal, 14).padding(.vertical, NudgeSpace.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .nudgeCard()
        .accessibilityElement(children: .ignore)
    }
}

/// Both numbers as on the board, a long name with a big count, and a friend with nothing due yet.
public struct FriendNumbersStates: View {
    public init() {}

    public var body: some View {
        VStack(spacing: NudgeSpace.l) {
            FriendNumbers(name: "Leo", onTime: (13, 16), stars: 840)
            FriendNumbers(name: "Maximiliana-Alexandrina", onTime: (88, 90), stars: 12_480)
            FriendNumbers(name: "Priya", onTime: nil, stars: 0)
        }
    }
}

#Preview("A friend's numbers") { FriendNumbersStates().padding().nudgeSoftPage() }
#Preview("A friend's numbers, dark") { FriendNumbersStates().padding().nudgeSoftPage().preferredColorScheme(.dark) }
#Preview("A friend's numbers, large text") {
    FriendNumbersStates().padding().nudgeSoftPage().dynamicTypeSize(.accessibility2)
}
