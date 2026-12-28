import NudgeUI
import SwiftUI

/// The app's frame around the tabs (spec 009): which tab shows, the drawer, the box and search docked on the keyboard,
/// and whether a list has condensed the bottom. One for the app, kept by `HomeView`, so the tabs, the drawer and the
/// bottom never restart on a tab change.
@MainActor @Observable final class ChromeState {
    private(set) var tab = TabBar.Tab.today
    /// The list tab showing, or the last one shown while Today shows (Friends at first).
    private(set) var listTab = TabBar.Tab.friends
    /// How far each list has scrolled (0 at the top): the header over the lists frosts over with the one showing.
    var listScroll: [TabBar.Tab: CGFloat] = [:]
    /// The header over the lists, and each list's filters, as tall as they're drawn, so a pill clears them at any text
    /// size.
    var listHeaderHeight: CGFloat = 0
    var filtersHeight: [TabBar.Tab: CGFloat] = [:]
    /// Friends' "Met up with ..." pill, as tall as it's drawn, with the gold one under it.
    var donePillHeight: CGFloat = 0
    var drawerOpen = false
    /// The box docked on the keyboard (typing to Nudge) is open.
    var boxOpen = false
    /// The open box waits for its keyboard while a friend's page slides away: a keyboard that comes up before the page
    /// has gone doesn't lift the box, which stays behind it.
    var boxWaits = false
    /// Where the chat grows from and shrinks back into (spec 010, "Opening and closing"), in global coordinates: the
    /// action bar's pill or orb, and the open box with its chips.
    var barFrame = CGRect.zero
    var boxFrame = CGRect.zero
    /// What's typed in the box; kept while it's closed.
    var words = MentionedText()
    /// The words alone. Set, it keeps the friends whose names are still in it.
    var draft: String {
        get { words.text }
        set {
            words.rewrite(newValue)
            cursor = words.end
        }
    }
    /// Where the cursor is in them.
    var cursor = NSRange()
    /// New notes written here so far: with each, Notes goes back to its top, where the new one is.
    var notesAdded = 0
    var searchOpen = false
    /// What's typed in search. It filters the tab that's showing and clears when you leave it.
    var searchText = ""
    /// Search's field has the keyboard. With words typed, a tap outside puts the keyboard away and keeps the field.
    var searchTyping = false
    /// Scrolled down a list: the tabs shrink to one circle beside the orb and search.
    var condensed = false
    /// Today's reminders tray is open, risen from the reminders button.
    var trayOpen = false
    /// Where the pills are on screen (global), by message, a gold one under it on its own: a tap on one reaches it, so
    /// its Undo works with the tray open and the tray stays (Tim, 2026-12-21).
    var toasts: [String: [CGRect]] = [:]
    /// A reminder's words are being changed in the tray: it rides on the keyboard, with the row and tabs under it gone.
    var trayTyping = false
    /// Where a pill under Today's strip ends on screen, whether or not one shows (`PillPlace`); nil until it's measured.
    var pillFoot: CGFloat?
    /// The tray, in its place on Today's row, still covers the pill's place: with the largest text a row and a half
    /// doesn't fit under it.
    var trayCoversPill = false
    /// Today's pill shows in front of the reminders tray (spec 009, "A tap outside").
    var pillInFront: Bool { trayOpen && tab == .today && trayCoversPill }
    /// A bubble is held on Today: the row (the make chips, the action bar and the reminders button) steps aside for the
    /// hold stage.
    var staged = false
    /// Today's bottom as drawn, measured so larger text sizes keep bubbles clear of it: Today's row with its chips
    /// (measured on Today only), and the tabs (the same bar on every tab).
    var rowHeight = NudgeChrome.rowHeight
    var tabsHeight = NudgeChrome.tabsHeight
    /// Today's whole bottom: the row, the gap and the tabs.
    var bottomHeight: CGFloat { rowHeight + NudgeChrome.gap + tabsHeight }

    /// The tab shown, as a binding for `TabBar`.
    var tabBinding: Binding<TabBar.Tab> {
        Binding {
            self.tab
        } set: {
            self.select($0)
        }
    }

    /// Where a pill comes to rest on Coming up and Friends, from the bottom of the header: under the filters, where they
    /// are at the top of the list. Scrolling the list doesn't move it.
    /// With words typed in Friends' search the filters are away, so it rests right under the header.
    /// `underDone`: Friends' "Met up with ..." is there already, so this one rests under it and both can be tapped.
    func pillTop(on tab: TabBar.Tab, underDone: Bool = false) -> CGFloat {
        let filters = showsFilters(on: tab) ? filtersHeight[tab] ?? 0 : 0
        let top = filters + NudgeChrome.underFilters
        return underDone ? top + donePillHeight + NudgeSpace.s : top
    }

    /// Friends puts its filters away while search has words in it; Coming up keeps its own.
    func showsFilters(on list: TabBar.Tab) -> Bool { list != .friends || tab != .friends || searchText.isEmpty }

    func select(_ next: TabBar.Tab) {
        guard next != tab else { return }
        closeSearch()
        boxOpen = false
        condensed = false
        trayOpen = false
        staged = false
        tab = next
        if next != .today { listTab = next }
    }

    func closeSearch() {
        searchOpen = false
        searchTyping = false
        searchText = ""
    }

    /// What's open closes on a tap outside it, and that tap goes no further, as with an iOS popover (spec 009, "A tap
    /// outside"): Today's reminders tray, or search with nothing typed. Search with words typed lets a tap through, so
    /// a result still opens. A tap on a pill (`toasts`) isn't outside.
    var closesOnTapOutside: Bool { (trayOpen && tab == .today) || (searchOpen && searchText.isEmpty) }

    /// A tap outside (spec 009): the tray closes, and search puts its keyboard away; with nothing typed, search folds
    /// back into its button. While a reminder is typed in the tray, only the keyboard goes: the tray saves what was
    /// typed and stays (Tim, 2026-12-22).
    func tappedOutside() {
        if trayTyping {
            trayTyping = false
        } else {
            trayOpen = false
        }
        searchTyping = false
        if searchText.isEmpty { closeSearch() }
    }
}

/// Where a tap counts as outside what's open (spec 009, "A tap outside"): the whole page but Today's pills.
/// `toasts` are on screen (global); `origin` is where the area's own top left is on screen.
struct TapOutsideArea: Shape {
    let toasts: [CGRect]
    let origin: CGPoint

    /// The pills are cut out as one shape, so where two overlap (one fading out as the next comes in) is still a pill.
    func path(in rect: CGRect) -> Path {
        Path(rect).subtracting(Path { $0.addRects(toasts.map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }) })
    }

    /// The part of the screen a pill at `frame` (on screen, where it comes to rest) takes taps on. A pill slides down
    /// as it arrives, from just above the top of what it's drawn in (`above`: the room between that top and the pill),
    /// so until it settles its part reaches up that far too (Tim, 2026-12-22: a quick Undo closed the tray).
    static func pill(_ frame: CGRect, above: CGFloat, arriving: Bool) -> CGRect {
        guard arriving else { return frame }
        let slide = frame.height + above
        return CGRect(x: frame.minX, y: frame.minY - slide, width: frame.width, height: frame.height + slide)
    }
}

extension View {
    /// A pill on the page: kept in `chrome.toasts` while it shows, so a tap on it reaches it with the reminders tray or
    /// empty search open. `shown`: false while it takes no taps (hidden on another tab, or under a held bubble).
    /// `above`: the room above it in what it's drawn in, which it slides down through as it arrives.
    /// `overTray`: false for one that is glass, which shows at any opacity, so it can't wait unseen over the tray.
    func toastFrame(in chrome: ChromeState?, shown: Bool = true, above: CGFloat, overTray: Bool = true) -> some View {
        modifier(ToastFrame(chrome: chrome, shown: shown, above: above, again: overTray ? AnyView(self) : nil))
    }
}

/// Where Today's pill goes: a delete's, as tall as a pill with a line under its title, laid out there but never seen. The
/// reminders tray stops under it, so its height comes from the phone and the text size and never from a pill showing
/// (specs/012-reminders, the four rows).
struct PillPlace: View {
    let chrome: ChromeState?

    var body: some View {
        Toast("Deleted", detail: TodayStore.Pill.deletedTo, undo: {}).hidden()
            .onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .global).maxY
            } action: {
                chrome?.pillFoot = $0
            }
    }
}

/// Today's pill once more, for the frame to draw over the tray at the same place while the tray covers it.
struct PillInFront {
    let id: String
    let view: AnyView
    let place: Anchor<CGRect>
    /// This one shows, and the page's doesn't.
    let shows: Bool

    struct Key: PreferenceKey {
        static var defaultValue: PillInFront? { nil }

        static func reduce(value: inout PillInFront?, nextValue: () -> PillInFront?) {
            value = value ?? nextValue()
        }
    }
}

private struct ToastFrame: ViewModifier {
    let chrome: ChromeState?
    let shown: Bool
    let above: CGFloat
    /// The same pill, to draw over the tray.
    let again: AnyView?
    /// This pill's own place in `toasts`: one still fading out never clears the next one's.
    @State private var id = UUID().uuidString
    @State private var frames: [CGRect] = []
    /// Where it has been since its words began to change, while its width eases from there: `frames` has the new width at
    /// once.
    @State private var easing: [CGRect] = []
    /// Still sliding in.
    @State private var arriving = true

    func body(content: Content) -> some View {
        let inFront = again != nil && shown && chrome?.pillInFront == true
        content
            .animation(nil) { $0.opacity(inFront ? 0 : 1) }
            // Hiding it isn't enough: the page around it says it isn't hidden, which brings back all that is hidden
            // inside it, and VoiceOver would read the pill twice.
            .accessibilityElement(children: inFront ? .ignore : .contain)
            .accessibilityHidden(inFront)
            .anchorPreference(key: PillInFront.Key.self, value: .bounds) { place in
                again.map { PillInFront(id: id, view: $0, place: place, shows: inFront) }
            }
            // Each pill as it's drawn: beside it is the page.
            .backgroundPreferenceValue(ToastAnchor.self) { pills in
                Color.clear.onGeometryChange(for: [CGRect].self) { page in
                    let origin = page.frame(in: .global).origin
                    return pills.map { page[$0].offsetBy(dx: origin.x, dy: origin.y) }
                } action: { was, now in
                    easing += was
                    frames = now
                }
            }
            .task(id: frames) {
                guard (try? await Task.sleep(for: .seconds(NudgeMotion.settleTime))) != nil else { return }
                easing = []
            }
            .onChange(
                of: shown ? (easing + frames).map { TapOutsideArea.pill($0, above: above, arriving: arriving) } : nil,
                initial: true
            ) {
                _, now in chrome?.toasts[id] = now
            }
            .task {
                try? await Task.sleep(for: .seconds(NudgeMotion.pillInTime))
                arriving = false
            }
            .onDisappear { chrome?.toasts[id] = nil }
    }
}

/// When a list condenses the bottom (spec 009, the prototype's rule): scrolling down 30 pt past where the scroll last
/// turned condenses it; scrolling up 30 pt, or coming within 24 pt of the top, brings it back.
struct CondenseRule {
    /// Where the scroll last turned.
    private var anchor: CGFloat = 0
    private(set) var condensed = false

    /// Feeds the list's new scroll offset (0 at the top); returns whether the bottom is condensed now.
    mutating func scrolled(to offset: CGFloat) -> Bool {
        if offset < 24 {
            condensed = false
            anchor = offset
        } else if condensed ? offset > anchor : offset < anchor {
            // Still going the way that set it: the turn moves along.
            anchor = offset
        } else if abs(offset - anchor) > 30 {
            condensed = offset > anchor
            anchor = offset
        }
        return condensed
    }

    /// The tabs brought back by hand (tapping the circle) at `offset`: the turn starts there, so a small scroll up
    /// doesn't condense them again (from CodeRabbit).
    mutating func expanded(at offset: CGFloat) {
        condensed = false
        anchor = offset
    }
}
