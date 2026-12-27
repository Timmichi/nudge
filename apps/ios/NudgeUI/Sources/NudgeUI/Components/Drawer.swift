import SwiftUI

/// The drawer (spec 009): you, your streak and stars, then Invite a friend (later), Help and feedback, and Settings.
/// The menu opens it, as does a swipe in from the left edge (`nudgeDrawer`).
public struct Drawer: View {
    let name: String
    let initials: String?
    let streak: Int
    let stars: Int
    let flame: FlameState?
    let daysLate: Int
    let onHelp: (() -> Void)?
    let onSettings: () -> Void

    /// - Parameters:
    ///   - name: your name, or "You" while Nudge doesn't know it (spec 009, open B).
    ///   - initials: from your name; `nil` draws a person symbol instead.
    ///   - flame, daysLate: how the flame is doing, as in `StreakPill`: it looks the same here as on Today.
    ///   - onHelp: `nil` until Help and feedback has somewhere to go: the row says "Soon".
    public init(
        name: String, initials: String?, streak: Int, stars: Int, flame: FlameState? = nil, daysLate: Int = 1,
        onHelp: (() -> Void)? = nil, onSettings: @escaping () -> Void
    ) {
        self.name = name
        self.initials = initials
        self.streak = streak
        self.stars = stars
        self.flame = flame
        self.daysLate = daysLate
        self.onHelp = onHelp
        self.onSettings = onSettings
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if let initials {
                        Text(initials).font(NudgeFont.display(26, relativeTo: .title))
                    } else {
                        Image(systemName: "person.fill").font(.system(size: 28, weight: .semibold))
                    }
                }
                .foregroundStyle(NudgeColor.ink)
                .frame(width: 72, height: 72)
                .nudgeChromeGlass(in: Circle(), onSoftPage: true, interactive: false)
                .accessibilityHidden(true)
                Text(name).font(NudgeFont.display(22, relativeTo: .title2)).foregroundStyle(NudgeColor.ink)
                    .padding(.top, 14)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: NudgeSpace.s) {
                    FlameChip(streak: streak, flame: flame, daysLate: daysLate)
                    Chip(text: "\(stars)", label: "\(stars) stars") { GlowingStar() }
                }
                .padding(.top, NudgeSpace.l)
                VStack(spacing: 2) {
                    row("person.badge.plus", "Invite a friend", action: nil)
                    row("questionmark.bubble", "Help and feedback", action: onHelp)
                    row("gearshape", "Settings", action: onSettings)
                }
                .padding(.vertical, 22)
            }
            .padding(.horizontal, NudgeSpace.xxl)
            .padding(.top, 30)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: DrawerSwipe.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(NudgeColor.paper.ignoresSafeArea())
    }

    /// A row; with no action yet, it's quiet and says "Soon".
    private func row(_ icon: String, _ title: String, action: (() -> Void)?) -> some View {
        Button {
            action?()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 17)).frame(width: 24).foregroundStyle(NudgeColor.ink)
                    .accessibilityHidden(true)
                Text(title).font(NudgeFont.settingsTitle)
                    .foregroundStyle(action == nil ? NudgeColor.inkSoft : NudgeColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
                if action == nil {
                    Text("Soon").font(NudgeFont.body(11, .bold, relativeTo: .caption2)).foregroundStyle(
                        NudgeColor.inkSoft
                    )
                    .padding(.horizontal, NudgeSpace.s).frame(height: 20)
                    .background(NudgeColor.field, in: Capsule())
                }
                Spacer()
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .accessibilityLabel(action == nil ? "\(title), coming soon" : title)
    }
}

/// The flame in the drawer, as it looks on Today: lower and paler while someone is late, grey over a 0 once it's out.
/// With no streak and nothing gone out there's no chip (Tim, 2026-12-23).
struct FlameChip: View {
    let streak: Int
    var flame: FlameState?
    var daysLate = 1

    var body: some View {
        if streak > 0 || flame == .out {
            let late = flame == .paused ? daysLate : 0
            Chip(
                text: "\(streak)", label: flame?.spoken(days: streak) ?? "\(streak) day streak",
                fade: flame == .out ? 0.6 : LateFlame(daysLate: Double(late)).number
            ) {
                StreakFlame(days: streak, daysLate: late, grey: flame == .out)
            }
        }
    }
}

/// The drawer's slide (spec 009): how far it is open, and whether a swipe that ends opens or closes it.
public enum DrawerSwipe {
    /// The drawer's width.
    public static let width: CGFloat = 300
    /// How far the page slides right, leaving a sliver of it showing.
    public static let travel: CGFloat = width - 20
    /// A swipe to open starts in this strip along the left edge.
    public static let edge: CGFloat = 20

    /// 0 closed, 1 open, following a finger that has dragged `drag` (right is positive).
    public static func progress(open: Bool, drag: CGFloat) -> CGFloat {
        min(max(((open ? travel : 0) + drag) / travel, 0), 1)
    }

    /// A drag starts opening the drawer only from the left edge and sideways, rightward: a scroll, or a drag on a bubble
    /// that happens to start near the edge, leaves the drawer alone.
    public static func startsOpening(from start: CGPoint, moved: CGSize) -> Bool {
        start.x <= edge && moved.width > 0 && moved.width > abs(moved.height)
    }

    /// One swipe on the page, followed from its first move to its end or its cancelling: once it counts as the edge
    /// swipe it stays one, however the finger drifts; and it is forgotten when it ends or is cancelled, so a later drag
    /// from the same spot starts fresh (both from CodeRabbit).
    public struct Swipe: Equatable, Sendable {
        /// Where the swipe that counts as the edge swipe started; nil when none does.
        public private(set) var acceptedFrom: CGPoint?

        public init() {}

        /// The finger moved: whether this swipe is the edge swipe.
        public mutating func moved(from start: CGPoint, by moved: CGSize) -> Bool {
            if acceptedFrom != start && DrawerSwipe.startsOpening(from: start, moved: moved) { acceptedFrom = start }
            return acceptedFrom == start
        }

        /// The finger lifted: whether it was the edge swipe. The next swipe starts fresh.
        public mutating func ended(from start: CGPoint, by moved: CGSize) -> Bool {
            let accepted = self.moved(from: start, by: moved)
            acceptedFrom = nil
            return accepted
        }

        /// The system took the touch away (a sheet, a call): nothing is carried over to the next swipe.
        public mutating func cancelled() { acceptedFrom = nil }
    }

    /// Opening: past 35% of the way, or flung past 70%.
    public static func opens(dragged: CGFloat, predicted: CGFloat) -> Bool {
        dragged > travel * 0.35 || predicted > travel * 0.7
    }

    /// Closing (drags are negative): it stays open unless pushed past 30% of the way or flung past 60%.
    public static func staysOpen(dragged: CGFloat, predicted: CGFloat) -> Bool {
        dragged > -travel * 0.3 && predicted > -travel * 0.6
    }
}

extension View {
    /// Puts the drawer under this page (spec 009): when open, the page slides 280 pt right with rounded corners, a
    /// shadow and a dim; tap or push the page back to close. A swipe in from the left edge opens it while
    /// `edgeSwipe` is on (off while typing). With Reduce Motion the drawer fades in over the page instead.
    public func nudgeDrawer(
        isOpen: Binding<Bool>, edgeSwipe: Bool, @ViewBuilder drawer: () -> some View
    ) -> some View {
        modifier(DrawerFrame(isOpen: isOpen, edgeSwipe: edgeSwipe, drawer: drawer()))
    }
}

private struct DrawerFrame<Menu: View>: ViewModifier {
    @Binding var isOpen: Bool
    let edgeSwipe: Bool
    let drawer: Menu
    /// How far a finger has pulled the drawer open (positive) or pushed it back (negative). Gesture state, so it goes
    /// back to 0 when a swipe ends or the system cancels it, and the page never stays part-way (from CodeRabbit).
    @GestureState(resetTransaction: Transaction(animation: NudgeMotion.chrome(reduceMotion: false)))
    private var drag: CGFloat = 0
    /// The swipe under way, and whether it counts as the edge swipe.
    @State private var swipe = DrawerSwipe.Swipe()
    /// True while a finger is on the page; gesture state, so it goes false when a swipe ends or is cancelled, which
    /// forgets a cancelled swipe.
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let progress = DrawerSwipe.progress(open: isOpen, drag: drag)
        ZStack(alignment: .leading) {
            NudgeColor.paper.ignoresSafeArea()
            if progress > 0 && !reduceMotion { drawer }
            content
                // Not a strip over the page, which took every tap in the left 20 pt: a drag the page shares with
                // what's under the finger, which only counts when it starts at the edge and runs sideways, so a tap
                // there still reaches a row or a bubble.
                .simultaneousGesture(edgeDrag, isEnabled: edgeSwipe && !isOpen)
                // After `onEnded`, which has already used and forgotten a swipe that ended: only a cancelled one is
                // left to forget.
                .onChange(of: touching) { _, now in if !now { swipe.cancelled() } }
                .overlay { dim(progress) }
                // Covers the whole screen, so Today's sky still runs under the status bar.
                .mask { RoundedRectangle(cornerRadius: progress > 0 && !reduceMotion ? 44 : 0).ignoresSafeArea() }
                .shadow(color: .black.opacity(0.18 * progress), radius: 24, x: -6)
                .offset(x: reduceMotion ? 0 : progress * DrawerSwipe.travel)
            if progress > 0 && reduceMotion { drawer.opacity(progress) }
        }
    }

    private var edgeDrag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($touching) { _, touching, _ in touching = true }
            .updating($drag) { value, drag, _ in
                var next = swipe
                guard next.moved(from: value.startLocation, by: value.translation) else { return }
                drag = max(value.translation.width, 0)
            }
            .onChanged { value in _ = swipe.moved(from: value.startLocation, by: value.translation) }
            .onEnded { value in
                guard swipe.ended(from: value.startLocation, by: value.translation) else { return }
                finish(
                    open: DrawerSwipe.opens(
                        dragged: value.translation.width, predicted: value.predictedEndTranslation.width))
            }
    }

    /// Always there, so it slides and fades with the page on the page's own spring. Put in and taken out with the
    /// drawer, it appeared at the page's open spot and was left there, fading, while the page came back: a dark band
    /// that lingered after a quick close (Tim, 2026-12-14). It takes touches while the drawer is open, even when a
    /// finger has pushed the page all the way back, so the push still ends.
    private func dim(_ progress: CGFloat) -> some View {
        let active = isOpen || progress > 0
        return Color.black.opacity(0.22).opacity(progress).ignoresSafeArea()
            .onTapGesture { finish(open: false) }
            .gesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .updating($drag) { swipe, drag, _ in drag = min(swipe.translation.width, 0) }
                    .onEnded {
                        finish(
                            open: DrawerSwipe.staysOpen(
                                dragged: $0.translation.width, predicted: $0.predictedEndTranslation.width))
                    }
            )
            .accessibilityLabel("Close the menu")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { finish(open: false) }
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
    }

    private func finish(open: Bool) {
        withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { isOpen = open }
    }
}

#Preview("Drawer: open and closed over a page") {
    @Previewable @State var open = true
    VStack {
        Button("Menu") { withAnimation { open = true } }
        Spacer()
    }
    .frame(maxWidth: .infinity)
    .nudgeSoftPage()
    .nudgeDrawer(isOpen: $open, edgeSwipe: true) {
        Drawer(name: "Jordan Rivera", initials: "JR", streak: 41, stars: 45, onSettings: {})
    }
}

#Preview("Drawer: no name yet, help ready") {
    Drawer(name: "You", initials: nil, streak: 0, stars: 0, onHelp: {}, onSettings: {})
        .frame(maxWidth: .infinity, alignment: .leading)
}

#Preview("Drawer, dark") {
    Drawer(name: "Jordan Rivera", initials: "JR", streak: 12, stars: 130, onSettings: {})
        .frame(maxWidth: .infinity, alignment: .leading)
        .preferredColorScheme(.dark)
}
