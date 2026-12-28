import SwiftUI
import UIKit

/// How a sheet's keyboard goes away (Tim, 2026-12-16, edit in place): a drag down on the fields, a tap anywhere outside
/// a field, or the icon on `KeyboardStrip`. There's no Done word: nothing on a sheet waits for one.
public enum SheetKeyboard {
    public static func putAway() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// Scrolls the fields `field` is in so the line with its cursor shows above `visibleBottom` (on screen), with room
    /// for the "9 left" under it clear of the fade, when it has grown below it. Only down, and no further than the
    /// fields go.
    @MainActor
    static func showCaret(of field: UITextView, above visibleBottom: CGFloat) {
        guard field.isFirstResponder, let end = field.selectedTextRange?.end else { return }
        // The scroll view the field sits in (a field of several lines is a scroll view of its own).
        var view = field.superview
        while let next = view, !(next is UIScrollView) { view = next.superview }
        guard let scroller = view as? UIScrollView else { return }
        let caret = field.convert(field.caretRect(for: end), to: nil)
        let under = caret.maxY + NudgeSpace.xxl + SoftEdge.depth - visibleBottom
        guard under > 0 else { return }
        let furthest = scroller.contentSize.height + scroller.adjustedContentInset.bottom - scroller.bounds.height
        let y = min(scroller.contentOffset.y + under, max(furthest, scroller.contentOffset.y))
        scroller.setContentOffset(CGPoint(x: scroller.contentOffset.x, y: y), animated: true)
    }

    /// Runs `change` once the field has drawn what was typed. Set back in the same frame, the field never sees the
    /// words change, and keeps showing what wasn't kept (a Return the sheet ran).
    @MainActor
    static func afterAFrame(_ change: () -> Void) async {
        try? await Task.sleep(for: .milliseconds(34))
        change()
    }
}

/// A thin strip along the keyboard's top edge, with the hide-keyboard icon at its right:
/// how a field of several lines (Details), where Return only adds a line, lets the buttons under the keyboard be reached.
struct KeyboardStrip: View {
    /// What the sheet shows on the strip in place of the icon (a new promise's day picks); nil for the icon.
    let content: AnyView?
    @State private var shown = false

    var body: some View {
        Group {
            if let content { content } else { hide }
        }
        .frame(maxWidth: .infinity)
        // It's laid out where the keyboard will stop, so it fades in as the keyboard gets there. No backing to see: the
        // fields dissolve above it. The clear one keeps its taps from a field under it.
        .opacity(shown ? 1 : 0)
        .animation(.easeOut(duration: 0.2).delay(0.15), value: shown)
        .onAppear { shown = true }
        .background { Color.clear.contentShape(Rectangle()).accessibilityHidden(true) }
    }

    private var hide: some View {
        HStack {
            Spacer()
            Button(action: SheetKeyboard.putAway) {
                Image(systemName: "keyboard.chevron.compact.down")
                    .font(NudgeFont.body(17, .regular, relativeTo: .body))
                    .foregroundStyle(NudgeColor.ink)
                    // A full 44 to tap, drawn no taller than the strip.
                    .frame(width: 44, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide keyboard")
            .accessibilityIdentifier("keyboard-strip-hide")
        }
        // The icon's right edge near the sheet's content edge, clear of the screen's rounded corner.
        .padding(.horizontal, NudgeSpace.m)
    }
}

extension EnvironmentValues {
    /// What a sheet's keyboard strip shows in place of its hide icon; nil for the icon.
    @Entry var keyboardStripContent: AnyView?
}

extension View {
    /// Shows `content` on the sheet's keyboard strip, in place of the hide icon, while `shown`: a new promise's day and
    /// time picks (`specs/014-quick-promise`). The strip grows to fit it, and the fields scroll clear of it. The
    /// keyboard still goes by a drag or a tap outside.
    public func keyboardStrip(_ shown: Bool, @ViewBuilder content: () -> some View) -> some View {
        environment(\.keyboardStripContent, shown ? AnyView(content()) : nil)
    }
}

/// Puts the keyboard away on a drag down or a tap outside a text field anywhere in the sheet's window, without taking
/// either from what's under the finger: the tap still presses the row it lands on, and the drag still scrolls.
struct KeyboardAwayGestures: UIViewRepresentable {
    /// A drag that put the keyboard away is still under the finger (true), or has let go (false): until then the sheet
    /// stays open, so the rest of that drag can't close it.
    let keyboardUp: Bool
    let dragging: (Bool) -> Void

    func makeUIView(context: Context) -> Catcher { Catcher() }
    func updateUIView(_ view: Catcher, context: Context) {
        view.keyboardUp = keyboardUp
        view.dragging = dragging
    }

    final class Catcher: UIView, UIGestureRecognizerDelegate {
        var keyboardUp = false
        var dragging: (Bool) -> Void = { _ in }
        /// This drag put the keyboard away.
        private var putItAway = false
        private lazy var tap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.cancelsTouchesInView = false
            tap.delaysTouchesEnded = false
            tap.delegate = self
            return tap
        }()
        lazy var drag: UIPanGestureRecognizer = {
            let drag = UIPanGestureRecognizer(target: self, action: #selector(dragged))
            drag.cancelsTouchesInView = false
            drag.delaysTouchesEnded = false
            drag.delegate = self
            return drag
        }()

        // On the window, so a tap on the sheet's glass, its words or its buttons counts, not only on this view.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            for recognizer in [tap, drag] {
                recognizer.view?.removeGestureRecognizer(recognizer)
                window?.addGestureRecognizer(recognizer)
            }
        }

        @objc private func tapped() { SheetKeyboard.putAway() }

        /// Only a drag that sets off more down than sideways: one that starts sideways (along the faces) never puts the keyboard
        /// away, however far it drifts down (Tim, 2026-12-23).
        override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard recognizer === drag else { return super.gestureRecognizerShouldBegin(recognizer) }
            return Self.setsOffDown(drag.velocity(in: drag.view))
        }

        static func setsOffDown(_ velocity: CGPoint) -> Bool { velocity.y > 1.2 * abs(velocity.x) }

        /// Down by a thumb's width, more down than sideways.
        @objc private func dragged(_ drag: UIPanGestureRecognizer) {
            switch drag.state {
            case .changed:
                let moved = drag.translation(in: drag.view)
                guard keyboardUp, !putItAway, moved.y > 44, moved.y > abs(moved.x) else { return }
                putItAway = true
                dragging(true)
                SheetKeyboard.putAway()
            case .ended, .cancelled, .failed:
                guard putItAway else { return }
                putItAway = false
                dragging(false)
            default:
                break
            }
        }

        /// A tap in a text field types there instead; a tap on a `keepsKeyboard()` view leaves the keyboard up, and so
        /// does a drag from one that keeps it through drags too.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            let point = touch.location(in: nil)
            let kept = KeyboardKeepers.kept.values.filter { $0.frame.contains(point) }
            guard recognizer === tap else { return !kept.contains { $0.throughDrags } }
            if !kept.isEmpty { return false }
            var view = touch.view
            while let shown = view {
                if shown is UITextField || shown is UITextView { return false }
                view = shown.superview
            }
            return true
        }

        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}

/// Where a tap leaves the keyboard up, in the window's coordinates: the faces and day picks of a new promise, which
/// pick something while you type (spec 014). Every other tap outside a field puts the keyboard away.
@MainActor
enum KeyboardKeepers {
    static var kept: [UUID: (frame: CGRect, throughDrags: Bool)] = [:]
}

private struct KeepsKeyboard: ViewModifier {
    let throughDrags: Bool
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            // A row that scrolls sideways takes the sheet's own rule otherwise: a finger drifting onto the keys drags
            // the keyboard away with it.
            .scrollDismissesKeyboard(throughDrags ? .never : .interactively)
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                KeyboardKeepers.kept[id] = ($0, throughDrags)
            }
            .onDisappear { KeyboardKeepers.kept[id] = nil }
    }
}

extension View {
    /// A tap here leaves the sheet's keyboard up, so its buttons can pick something while you type.
    /// - Parameter throughDrags: a drag that starts here leaves it up too, whichever way it goes: the day and time picks,
    ///   which sit right on the keys and are swiped along (Tim, 2026-12-23).
    public func keepsKeyboard(throughDrags: Bool = false) -> some View {
        modifier(KeepsKeyboard(throughDrags: throughDrags))
    }
}

/// Return in a field of one line, which arrives as a new line.
public enum ReturnKey {
    /// Return was pressed: the words are the old ones and one new line. A paste with a line break in it isn't a Return.
    public static func pressed(old: String, new: String) -> Bool { new == old + "\n" }

    /// The words as one line: a paste on several lines keeps its first.
    public static func firstLine(_ words: String) -> String { String(words.prefix { $0 != "\n" }) }
}

/// What Return does in a sheet's title, when the sheet walks the keyboard through its fields (a new promise, spec 014:
/// Who, What, Day, Time). Without it Return puts the keyboard away. The title stays the same field while Return runs
/// `action`, so the keyboard never drops and comes back up.
public struct SheetTitleReturn {
    /// What the Return key says ("next").
    let label: SubmitLabel
    /// Whether the title has the keyboard, both ways: the sheet sets it to give the title the keyboard (on opening),
    /// and reads it. Its own Bool, never made from another field's focus: the title sets it false whenever it loses the
    /// keyboard.
    let typing: Binding<Bool>
    /// The title is a name filter for now (a new promise's Who): no autocorrect.
    let findsNames: Bool
    let action: () -> Void
}

extension EnvironmentValues {
    @Entry var sheetTitleReturn: SheetTitleReturn?
    @Entry var slidesUnderSheetTitle = false
}

extension View {
    /// What's under the sheet's title slides down as its words wrap or "9 left" shows, and back up as they go, instead
    /// of jumping: a new promise's title, typed in as it opens (Tim, 2026-12-27: no empty line kept under a short name).
    /// Put it on the `NudgeSheet` itself.
    public func slidesUnderSheetTitle(_ on: Bool) -> some View { environment(\.slidesUnderSheetTitle, on) }

    /// Return in this sheet's title says `label` and runs `action`, with the keyboard kept up; `typing` gives the title
    /// the keyboard and says when it has it; `findsNames` while the title finds a person by name, so it isn't
    /// autocorrected. Put it on the `NudgeSheet` itself: every sheet title under it takes it.
    public func sheetTitleReturn(
        _ label: SubmitLabel, typing: Binding<Bool>, findsNames: Bool = false, action: @escaping () -> Void
    ) -> some View {
        environment(
            \.sheetTitleReturn,
            SheetTitleReturn(label: label, typing: typing, findsNames: findsNames, action: action))
    }
}

extension View {
    /// A new card that opens ready to type (a new promise, spec 014; a new reminder, Tim 2026-12-22): the sheet rises
    /// straight to full height in one motion, and the title gets the keyboard once the sheet is up. Asked for while the
    /// sheet still rises, the keyboard may not come, and when it does it opens a fitted sheet to full height in a second
    /// motion. Put it on the sheet's own view, which appears once, and pass the title's `sheetTitleReturn` Bool.
    /// - Parameter stillWanted: asked when the keyboard is due: false when the person has moved on meanwhile (a picker
    ///   opened, another field took the keyboard), so the title doesn't take it back.
    public func opensReadyToType(
        _ on: Bool, typing: Binding<Bool>, stillWanted: @escaping () -> Bool = { true }
    ) -> some View {
        modifier(OpensReadyToType(on: on, typing: typing, stillWanted: stillWanted))
    }
}

private struct OpensReadyToType: ViewModifier {
    let on: Bool
    let typing: Binding<Bool>
    let stillWanted: () -> Bool
    @Environment(\.nudgeSheetExpanded) private var expanded
    @Environment(\.nudgeSheetIsOpen) private var sheetIsOpen

    func body(content: Content) -> some View {
        content.task {
            guard on else { return }
            expanded?.wrappedValue = true
            try? await Task.sleep(for: .milliseconds(450))
            if sheetIsOpen(), stillWanted() { typing.wrappedValue = true }
        }
    }
}
