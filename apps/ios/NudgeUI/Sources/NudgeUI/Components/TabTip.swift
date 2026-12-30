import SwiftUI

/// One tip on a tab: the screen dims, one real thing on it stays lit, and Nudge says what it's for
/// (specs/019-first-setup, "After the tour"). Dark, so it never looks like one of the app's own cards.
public struct TabTip: View {
    let title: String
    let line: String
    let lit: CGRect
    let corner: CGFloat
    let onLit: () -> Void
    let onDone: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - lit: where the lit thing is, in this view, which fills the screen.
    ///   - corner: the lit thing's own corners.
    ///   - onLit: a tap on the lit thing.
    public init(
        _ title: String, line: String, lit: CGRect, corner: CGFloat = NudgeRadius.row, onLit: @escaping () -> Void,
        onDone: @escaping () -> Void
    ) {
        self.title = title
        self.line = line
        self.lit = lit
        self.corner = corner
        self.onLit = onLit
        self.onDone = onDone
    }

    private static let ring: CGFloat = 8
    private static let pointer = CGSize(width: 26, height: 13)
    /// From the lit thing to the panel: the ring, the pointer and a little air.
    private static let gap = ring + pointer.height + NudgeSpace.xs

    private var hole: CGRect { lit.insetBy(dx: -Self.ring, dy: -Self.ring) }
    private var holeShape: RoundedRectangle { RoundedRectangle(cornerRadius: corner + Self.ring, style: .continuous) }

    public var body: some View {
        GeometryReader { page in
            let above = lit.midY > page.size.height / 2
            ZStack(alignment: .topLeading) {
                dimmed(page.size)
                panel(above: above, page: page.size)
                    .frame(
                        width: page.size.width,
                        height: max(0, above ? lit.minY - Self.gap : page.size.height - lit.maxY - Self.gap),
                        alignment: above ? .bottom : .top
                    )
                    .offset(y: above ? 0 : lit.maxY + Self.gap)
            }
        }
        // VoiceOver stays on the tip: what's under it can't be tapped.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onDone)
    }

    private func dimmed(_ page: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(CGRect(origin: .zero, size: page))
                path.addPath(holeShape.path(in: hole))
            }
            .fill(NudgeColor.tipDim, style: FillStyle(eoFill: true))
            holeShape.strokeBorder(NudgeColor.onFill, lineWidth: 3)
                .frame(width: hole.width, height: hole.height)
                .offset(x: hole.minX, y: hole.minY)
        }
        // The whole screen, the lit part too: nothing under the tip is tapped, swiped or scrolled by itself.
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { if hole.contains($0) { onLit() } }
        .accessibilityHidden(true)
    }

    private func panel(above: Bool, page: CGSize) -> some View {
        HStack(alignment: .top, spacing: NudgeSpace.m) {
            // The largest text needs the room.
            if !typeSize.isAccessibilitySize {
                NudgeFilm(.idle, height: 58).allowsHitTesting(false).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                Text(title).font(NudgeFont.body(20, .bold, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
                Text(line).font(NudgeFont.body(17, .regular, relativeTo: .body)).opacity(0.85)
                Button(action: onDone) {
                    Text("Got it").font(NudgeFont.rowTitle)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(NudgeColor.onFill)
        .padding(.top, NudgeSpace.l).padding(.horizontal, NudgeSpace.l).padding(.bottom, NudgeSpace.xs)
        .background {
            let shape = RoundedRectangle(cornerRadius: NudgeRadius.card, style: .continuous)
            shape.fill(NudgeColor.toast).strokeBorder(NudgeColor.toastEdge)
                .shadow(color: NudgeColor.softShadow, radius: 13, y: 10)
        }
        .overlay(alignment: above ? .bottomLeading : .topLeading) { pointer(up: !above, page: page.width) }
        .padding(.horizontal, NudgeSpace.xxl)
        // It stops growing before it runs off the smallest iPhone.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// The panel's point, at the middle of the lit thing but never on the panel's round corner.
    private func pointer(up: Bool, page: CGFloat) -> some View {
        let half = Self.pointer.width / 2
        let end = page - 2 * NudgeSpace.xxl - NudgeRadius.card - half
        let middle = min(max(lit.midX - NudgeSpace.xxl, NudgeRadius.card + half), end)
        return Path { path in
            path.move(to: CGPoint(x: 0, y: Self.pointer.height))
            path.addLine(to: CGPoint(x: half, y: 0))
            path.addLine(to: CGPoint(x: Self.pointer.width, y: Self.pointer.height))
            path.closeSubpath()
        }
        .fill(NudgeColor.toast)
        .frame(width: Self.pointer.width, height: Self.pointer.height)
        .rotationEffect(.degrees(up ? 0 : 180))
        .offset(x: middle - half, y: up ? -Self.pointer.height + 1 : Self.pointer.height - 1)
    }
}

/// A tip under what it lights up and one over it; or `longName`, the tallest panel there is.
public struct TabTipStates: View {
    let longName: Bool

    public init(longName: Bool = false) { self.longName = longName }

    private static let below = CGRect(x: 12, y: 20, width: 330, height: 72)
    private static let button = CGRect(x: 292, y: 180, width: NudgeChrome.rowHeight, height: NudgeChrome.rowHeight)

    public var body: some View {
        VStack(spacing: NudgeSpace.xl) {
            if longName {
                friend("Alexandria-Josephine", status: "Rhythm due Jan 5", pips: 5, page: 390)
            } else {
                friend("Leo", status: "Rhythm due today", pips: 2)
                state(
                    "Keep what you learn", "A new job, a trip, a favorite cake.", lit: Self.button,
                    corner: NudgeChrome.rowHeight / 2
                ) {
                    NewNoteButton {}
                }
            }
        }
    }

    private func friend(_ name: String, status: String, pips: Int, page: CGFloat = 290) -> some View {
        state(
            "Tap \(name) to see more", "Your plans, notes and how often you catch up.", lit: Self.below, page: page
        ) {
            FriendRow(name: name, status: status, urgent: pips == 2, pips: pips)
        }
    }

    private func state(
        _ title: String, _ line: String, lit: CGRect, corner: CGFloat = NudgeRadius.row, page: CGFloat = 290,
        @ViewBuilder thing: () -> some View
    ) -> some View {
        ZStack(alignment: .topLeading) {
            // On a page the row grows with the text and the hole with it; here its place is fixed.
            thing().dynamicTypeSize(.large)
                .frame(width: lit.width, height: lit.height).offset(x: lit.minX, y: lit.minY)
            TabTip(title, line: line, lit: lit, corner: corner, onLit: {}, onDone: {})
        }
        .frame(width: 354, height: page, alignment: .topLeading)
        .background(NudgeColor.softPage)
        .clipShape(RoundedRectangle(cornerRadius: NudgeRadius.card))
    }
}

#Preview("Tab tips") {
    ScrollView { TabTipStates().padding() }
}

#Preview("Tab tips, dark") {
    ScrollView { TabTipStates().padding() }.preferredColorScheme(.dark)
}

#Preview("Tab tip, long name") {
    TabTipStates(longName: true)
}
