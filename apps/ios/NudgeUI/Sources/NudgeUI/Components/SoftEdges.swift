import SwiftUI

/// How what scrolls meets what stays put, everywhere in the app (Tim, 2026-12-22): it dissolves over a short stretch,
/// with no line and no slab. An edge softens only as far as something is hidden past it, so nothing changes on what
/// isn't scrolled or is short enough to fit.
public enum SoftEdge {
    /// How far the words take to dissolve.
    public static let depth: CGFloat = 20

    /// How soft an edge is, 0 to 1, with `hidden` points of the content past it.
    static func strength(hidden: CGFloat) -> CGFloat { min(max(hidden / depth, 0), 1) }
}

extension View {
    /// On a scroll view over glass (a sheet, the reminders tray), where a frosted strip would show as a second slab:
    /// its content dissolves at the top and bottom of its own frame, and nothing shows past them. Put it before
    /// anything that insets the scroll view, so the edges sit where the fixed parts start.
    ///
    /// - Parameter restingAt: how far the view scrolls itself to show something from its top (a sheet's time wheel).
    ///   Stopped there, its top edge is sharp, as it is unscrolled.
    public func dissolvingEdges(restingAt: CGFloat = 0) -> some View { modifier(DissolvingEdges(restingAt: restingAt)) }

    /// On a pushed page's scroll view: its bar (Back, and ⋯) stays at the top, and the page's words go under the same
    /// frost as the list tabs' header, so they never run into the clock.
    ///
    /// - Parameters:
    ///   - side: the page's own side margin.
    ///   - top: the gap over the bar, and `bottom` the one under it, as the page had them.
    public func pageBar(
        side: CGFloat, top: CGFloat = 0, bottom: CGFloat, @ViewBuilder _ bar: () -> some View
    ) -> some View {
        modifier(PageBar(bar: HStack { bar() }.padding(.horizontal, side).padding(.top, top), bottom: bottom))
    }

    /// On a list tab's scroll view, which runs to the bottom of the screen behind the floating tabs: its rows fade out
    /// behind them, so the tabs' words and theirs don't mix.
    public func fadesUnderBottomBar() -> some View {
        mask {
            GeometryReader { page in
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0), .init(color: .black.opacity(0.35), location: 0.5),
                            .init(color: .black.opacity(0.05), location: 1),
                        ], startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: NudgeChrome.bottomHeight + page.safeAreaInsets.bottom)
                }
                .ignoresSafeArea()
            }
        }
    }
}

/// The frost behind a bar at the top of a page: it comes in as the page scrolls under the bar and fades out below it
/// rather than stopping on a line. In dark it's Obsidian's black, where the bare material is a grey slab.
struct EdgeFrost: View {
    /// 0 at rest, 1 once the page has scrolled under the bar.
    let strength: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle().fill(NudgeColor.softPage.opacity(scheme == .dark ? 0.8 : 0)).background(.regularMaterial)
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22)
                }
            }
            .padding(.bottom, -14)
            .opacity(strength)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
    }
}

private struct PageBar<Bar: View>: ViewModifier {
    let bar: Bar
    let bottom: CGFloat
    @State private var strength: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) {
                SoftEdge.strength(hidden: $0.contentOffset.y + $0.contentInsets.top)
            } action: { _, now in
                strength = now
            }
            .safeAreaBar(edge: .top, spacing: 0) {
                bar.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, NudgeSpace.s).background { EdgeFrost(strength: strength) }
                    .padding(.bottom, bottom - NudgeSpace.s)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

private struct DissolvingEdges: ViewModifier {
    let restingAt: CGFloat
    @State private var hidden = Hidden()

    private struct Hidden: Equatable {
        var above: CGFloat = 0
        var below: CGFloat = 0
    }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Hidden.self) { scroll in
                let above = scroll.contentOffset.y + scroll.contentInsets.top
                let end = scroll.contentSize.height + scroll.contentInsets.bottom - scroll.containerSize.height
                return Hidden(
                    above: SoftEdge.strength(hidden: min(above, abs(above - restingAt))),
                    below: SoftEdge.strength(hidden: end - scroll.contentOffset.y))
            } action: { _, now in
                hidden = now
            }
            .mask {
                VStack(spacing: 0) {
                    fade(hidden.above, from: .top)
                    Rectangle()
                    fade(hidden.below, from: .bottom)
                }
            }
    }

    private func fade(_ strength: CGFloat, from edge: UnitPoint) -> some View {
        LinearGradient(
            colors: [.black.opacity(1 - strength), .black], startPoint: edge, endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: SoftEdge.depth)
    }
}

#Preview("Dissolving edges: top, partway, end") {
    HStack(spacing: NudgeSpace.m) {
        ForEach([UnitPoint.top, .center, .bottom], id: \.self) { start in
            ScrollView {
                VStack(spacing: NudgeSpace.s) {
                    ForEach(1..<13) { row in
                        Text("Row \(row)").font(NudgeFont.text).frame(maxWidth: .infinity, minHeight: 44)
                            .background(NudgeColor.paper, in: Capsule())
                    }
                }
            }
            .defaultScrollAnchor(start).dissolvingEdges()
        }
    }
    .foregroundStyle(NudgeColor.ink).frame(height: 300).padding(NudgeSpace.page).background(NudgeColor.background)
}

#Preview("Page bar") {
    ScrollView {
        Text(String(repeating: "Ran into Sam by the flower stand. ", count: 60)).font(NudgeFont.text)
            .foregroundStyle(NudgeColor.ink).padding(.horizontal, NudgeSpace.page)
    }
    .defaultScrollAnchor(.center)
    .pageBar(side: NudgeSpace.page, top: NudgeSpace.s, bottom: NudgeSpace.l) {
        Chip(systemImage: "chevron.left", label: "Notes") {}
    }
    .nudgeSoftPage()
}
