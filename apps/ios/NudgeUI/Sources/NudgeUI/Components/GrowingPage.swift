import SwiftUI

extension View {
    /// Presents `page` over this view grown out of `source`, the small thing it opens from (the action bar's box, pill
    /// or orb), and shrinks it back into `source` when it closes (the chat; Tim, 2026-12-18: "a smooth transition
    /// opening up from the small one to the big one"). Unlike a sheet it lives in the same window as `source`, so a field
    /// in `source` can hand the keyboard to a field in `page` without the keyboard going down.
    ///
    /// The page sits where a full-height sheet would, rounded under the status bar with a grabber; a drag down from its
    /// top closes it, as a sheet's would. It's see-through glass (`NudgeChatPage`), so it draws no page of its own, and
    /// this view is blurred and its words fade out under it (`nudgeFadesUnderGlass`). With Reduce Motion it fades in
    /// and out in place.
    /// - Parameters:
    ///   - source: where it grows from and shrinks into, in global coordinates; read as it opens and as it closes.
    ///     Empty grows it from the bottom middle.
    ///   - sourceRidesDown: the source goes down as the page grows (the box, with the keyboard). The page then reaches
    ///     down to its end from the first frame: its bottom growing down too, the box's last line and Send showed below.
    public func nudgeGrowingPage<Page: View>(
        isPresented: Binding<Bool>, from source: CGRect, sourceRidesDown: Bool = false,
        @ViewBuilder page: @escaping () -> Page
    ) -> some View {
        modifier(GrowingPage(isPresented: isPresented, source: source, sourceRidesDown: sourceRidesDown, page: page))
    }
}

extension EnvironmentValues {
    /// True once a growing page starts shrinking away: its field lets the keyboard go, so the box rides down with it.
    @Entry public var nudgePageClosing = false
}

private struct GrowingPage<Page: View>: ViewModifier {
    @Binding var isPresented: Bool
    let source: CGRect
    let sourceRidesDown: Bool
    let page: () -> Page
    /// On screen, also while it shrinks away.
    @State private var shown = false
    /// 0 is the source's size, 1 the whole page.
    @State private var grown: CGFloat = 0
    /// The source as it was read when the page last opened or started closing.
    @State private var from = CGRect.zero
    /// `sourceRidesDown` as it was then.
    @State private var coversDown = false
    /// The drag down by the page's top while the finger is on it. Let go short of closing, it springs back; let go to
    /// close, `released` takes its place without a jump.
    @GestureState(reset: { drag, transaction in
        transaction.animation = drag.closes ? nil : NudgeMotion.grow(reduceMotion: false)
    })
    private var dragged = Drag()
    /// How far down the page was when a drag closed it; the page shrinks from there (scaled by `grown`).
    @State private var released: CGFloat = 0
    /// Counts closings, so a closing's end only takes the page away if no other opening or closing came after it.
    @State private var closings = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// The page's top strip, the grabber and its header, where a drag down closes it.
    private static var dragZone: CGFloat { 72 }
    /// Dragged this far down, or flicked down, it closes on letting go; otherwise it springs back.
    private static var closesAt: CGFloat { 120 }

    func body(content: Content) -> some View {
        content
            // What the page's glass shows (spec 010, "Where it lives"): this view, soft. Its edges thin out to see-through
            // at the screen's edges, so whoever presents the page puts this view's own colour behind it.
            .blur(radius: reduceTransparency ? 0 : NudgeGlass.chatBlur * min(1, max(0, grown)))
            // Changed where `grown` is, so the words go and come back in the page's own motion.
            .environment(\.nudgeUnderGlass, grown > 0 && !reduceTransparency)
            // Under the page, VoiceOver reads only the page, as under a sheet. With no page this is switched off: `false`
            // would bring back everything hidden inside it.
            .accessibilityHidden(true, isEnabled: shown && isPresented)
            .overlay {
                // While it shrinks away, taps go through to what's under it.
                if shown { overlay.allowsHitTesting(isPresented) }
            }
            .onChange(of: isPresented, initial: true) { _, open in open ? grow() : shrink() }
    }

    private var overlay: some View {
        GeometryReader { proxy in
            let page = pageRect(proxy)
            let source = local(from, in: proxy)
            ZStack(alignment: .top) {
                // Taps beside the page stop here; its dim is drawn with the glass.
                Color.clear.ignoresSafeArea()
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
                self.page()
                    .overlay(alignment: .top) { grabber }
                    .environment(\.nudgePageClosing, !isPresented)
                    .environment(\.nudgeOnGlass, !reduceTransparency)
                    .modifier(Growing(from: source, to: page, grown: grown, fadeOnly: reduceMotion))
                    // Apart from what's on it: a page that's clipped and fades has nothing behind it to blur.
                    .background(alignment: .topLeading) {
                        GrowingGlass(from: source, to: page, grown: grown, fadeOnly: reduceMotion)
                            .frame(width: page.width, height: page.height)
                    }
                    .offset(y: dragged.down + released * max(0, grown))
                    // The header's empty space between its title and buttons takes the drag too.
                    .contentShape(Rectangle())
                    .simultaneousGesture(drag)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape) { isPresented = false }
            }
        }
        // Grown only once it's on screen at the source's size; set as it's added, it would start full size.
        .onAppear { withAnimation(motion) { grown = 1 } }
    }

    /// The whole page in the reader's space: from just under the status bar down to the bottom of the screen, under the
    /// keyboard.
    private func pageRect(_ proxy: GeometryProxy) -> CGRect {
        let insets = proxy.safeAreaInsets
        return CGRect(
            x: -insets.leading, y: 0, width: proxy.size.width + insets.leading + insets.trailing,
            height: proxy.size.height + insets.bottom)
    }

    /// `rect`, in global coordinates, in the reader's space, down to the page's end with `coversDown`; an empty one is
    /// a point at the bottom middle.
    private func local(_ rect: CGRect, in proxy: GeometryProxy) -> CGRect {
        let origin = proxy.frame(in: .global).origin
        guard !rect.isEmpty else {
            return CGRect(x: proxy.size.width / 2, y: proxy.size.height, width: 0, height: 0)
        }
        var rect = rect.offsetBy(dx: -origin.x, dy: -origin.y)
        if coversDown { rect.size.height = max(rect.height, pageRect(proxy).maxY - rect.minY) }
        return rect
    }

    private var grabber: some View {
        Capsule().fill(NudgeColor.quiet.opacity(0.5)).frame(width: 36, height: 5).padding(.top, 5)
            .accessibilityHidden(true)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($dragged) { value, dragged, _ in
                guard isPresented, value.startLocation.y < Self.dragZone else { return }
                dragged = Drag(value, closesAt: Self.closesAt)
            }
            .onEnded { value in
                guard isPresented, value.startLocation.y < Self.dragZone else { return }
                let drag = Drag(value, closesAt: Self.closesAt)
                guard drag.closes else { return }
                withTransaction(Transaction(animation: nil)) { released = drag.down }
                isPresented = false
            }
    }

    private var motion: Animation { NudgeMotion.grow(reduceMotion: reduceMotion) }

    private func grow() {
        from = source
        coversDown = sourceRidesDown
        closings += 1
        if shown {
            // Opened again while shrinking: it grows back from where it is.
            withAnimation(motion) {
                grown = 1
                released = 0
            }
        } else {
            grown = 0
            released = 0
            shown = true
        }
    }

    private func shrink() {
        guard shown else { return }
        from = source
        coversDown = sourceRidesDown
        closings += 1
        let closing = closings
        withAnimation(motion) {
            grown = 0
        } completion: {
            // Opened again, or closed again, before this closing finished: that one decides.
            if closing == closings { shown = false }
        }
    }
}

/// A drag down by the page's top: how far, and whether letting go now closes the page.
private struct Drag {
    var down: CGFloat = 0
    var closes = false
}

extension Drag {
    /// Closes when dragged past `closesAt`, or flicked down hard enough to get twice as far.
    init(_ value: DragGesture.Value, closesAt: CGFloat) {
        down = max(0, value.translation.height)
        closes = value.translation.height > closesAt || value.predictedEndTranslation.height > closesAt * 2
    }
}

/// The page as it grows: clipped to the source's rounded shape at 0 and the page's at 1, and seen in full from a
/// quarter of the way, so it covers what it grows from almost at once. With Reduce Motion only the fade.
private struct Growing: ViewModifier, @MainActor Animatable {
    let from: CGRect
    let to: CGRect
    var grown: CGFloat
    let fadeOnly: Bool

    var animatableData: CGFloat {
        get { grown }
        set { grown = newValue }
    }

    func body(content: Content) -> some View {
        content
            // Drawn past the page's frame, under the status bar's gap and the keyboard.
            .clipShape(GrowShape(from: from, to: to, grown: fadeOnly ? 1 : grown))
            .opacity(Self.seen(grown, fadeOnly: fadeOnly))
    }

    static func seen(_ grown: CGFloat, fadeOnly: Bool) -> Double {
        fadeOnly ? grown : min(1, max(0, grown) * 4)
    }
}

/// The page's glass, growing and fading in as the page on it does, and the dim over what's around it. The dim stops at
/// the page's edge: under the glass it would be blurred in and turn it grey.
private struct GrowingGlass: View, @MainActor Animatable {
    let from: CGRect
    let to: CGRect
    var grown: CGFloat
    let fadeOnly: Bool

    var animatableData: CGFloat {
        get { grown }
        set { grown = newValue }
    }

    var body: some View {
        let shape = GrowShape(from: from, to: to, grown: fadeOnly ? 1 : grown)
        ZStack {
            Path { around in
                // A page taller above and below, so it still covers the screen when the page is dragged down.
                around.addRect(to.insetBy(dx: 0, dy: -to.height))
                around.addPath(shape.path(in: to))
            }
            .fill(NudgeColor.underPage.opacity(grown), style: FillStyle(eoFill: true))
            NudgeChatPage(shape: shape, seen: Growing.seen(grown, fadeOnly: fadeOnly))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The page's outline: the source's rounded shape at 0, the page's at 1, in between as it grows.
private struct GrowShape: Shape {
    let from: CGRect
    let to: CGRect
    let grown: CGFloat

    func path(in _: CGRect) -> Path {
        // A spring's undershoot on the way back never turns the shape inside out.
        let grown = max(0, grown)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * grown }
        let rect = CGRect(
            x: mix(from.minX, to.minX), y: mix(from.minY, to.minY), width: mix(from.width, to.width),
            height: mix(from.height, to.height))
        let radius = mix(min(from.height / 2, NudgeRadius.sheet), NudgeRadius.sheet)
        return Path(roundedRect: rect, cornerRadius: max(0, radius), style: .continuous)
    }
}

/// The page growing out of the pill on four small screens: just starting, halfway, open, and halfway with Reduce Motion
/// (the whole page, faded), for previews and the snapshot tests. The motion itself is in the PR's recordings.
public struct GrowingPageStates: View {
    public init() {}

    public var body: some View {
        HStack(alignment: .top, spacing: NudgeSpace.m) {
            screen("Starting", grown: 0.1)
            screen("Halfway", grown: 0.5)
            screen("Open", grown: 1)
            screen("Reduce Motion", grown: 0.5, fadeOnly: true)
        }
    }

    /// An iPhone 18 Pro's screen in points, drawn at a fifth of its size.
    private static let phone = CGSize(width: 402, height: 874)
    private static let scale: CGFloat = 0.195

    private func screen(_ name: String, grown: CGFloat, fadeOnly: Bool = false) -> some View {
        let phone = Self.phone
        // Today's pill and the page, where they sit on the phone: the pill above the tab bar, the page from under the
        // status bar down to the bottom of the screen.
        let pill = CGRect(
            x: NudgeChrome.side, y: phone.height - 150, width: phone.width - NudgeChrome.side * 2, height: 52)
        let page = CGRect(x: 0, y: 62, width: phone.width, height: phone.height - 62)
        return VStack(spacing: NudgeSpace.s) {
            ZStack(alignment: .topLeading) {
                NudgeColor.background
                Capsule().fill(NudgeColor.paper).frame(width: pill.width, height: pill.height)
                    .offset(x: pill.minX, y: pill.minY)
                NudgeColor.underPage.opacity(grown)
                standInPage(in: page)
                    .modifier(Growing(from: pill, to: page, grown: grown, fadeOnly: fadeOnly))
            }
            .frame(width: phone.width, height: phone.height)
            .clipShape(RoundedRectangle(cornerRadius: 60, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 60, style: .continuous).stroke(NudgeColor.cardEdge, lineWidth: 5)
            }
            .scaleEffect(Self.scale, anchor: .topLeading)
            .frame(width: phone.width * Self.scale, height: phone.height * Self.scale, alignment: .topLeading)
            Text(name).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft).multilineTextAlignment(.center)
        }
    }

    /// A stand-in for the chat: its header and its box at the bottom.
    private func standInPage(in page: CGRect) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Nudge").font(NudgeFont.barTitle).foregroundStyle(NudgeColor.ink)
                Spacer()
                Text("Done").font(NudgeFont.button).foregroundStyle(NudgeColor.ink)
            }
            .padding(.horizontal, NudgeSheetSpace.side).padding(.top, NudgeSpace.l)
            Spacer()
            Capsule().stroke(NudgeColor.line, lineWidth: 2).frame(height: 52)
                .padding(.horizontal, NudgeChrome.side).padding(.bottom, 98)
        }
        .frame(width: page.width, height: page.height)
        .background(NudgeColor.paper)
        .offset(x: page.minX, y: page.minY)
    }
}

#Preview("Growing page · states") {
    GrowingPageStates().padding()
}

#Preview("Growing page · states, dark") {
    GrowingPageStates().padding().preferredColorScheme(.dark)
}

#Preview("Growing page · from the pill") {
    @Previewable @State var open = false
    @Previewable @State var pill = CGRect.zero
    NudgeColor.sky.ignoresSafeArea()
        .overlay(alignment: .bottom) {
            ActionBar(onType: { open = true }).padding(NudgeChrome.side)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .global)
                } action: {
                    pill = $0
                }
        }
        .nudgeGrowingPage(isPresented: $open, from: pill) {
            VStack {
                HStack {
                    Text("Nudge").font(NudgeFont.barTitle)
                    Spacer()
                    Button("Done") { open = false }.font(NudgeFont.button)
                }
                .padding(.horizontal, NudgeSheetSpace.side).padding(.top, NudgeSpace.l)
                Spacer()
            }
        }
}

#Preview("Growing page · from the orb") {
    @Previewable @State var open = false
    @Previewable @State var orb = CGRect.zero
    NudgeColor.softPage.ignoresSafeArea()
        .overlay(alignment: .bottomTrailing) {
            ActionOrb { open = true }.padding(NudgeChrome.side)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .global)
                } action: {
                    orb = $0
                }
        }
        .nudgeGrowingPage(isPresented: $open, from: orb) {
            VStack {
                HStack {
                    Text("Nudge").font(NudgeFont.barTitle)
                    Spacer()
                    Button("Done") { open = false }.font(NudgeFont.button)
                }
                .padding(.horizontal, NudgeSheetSpace.side).padding(.top, NudgeSpace.l)
                Spacer()
            }
        }
}
