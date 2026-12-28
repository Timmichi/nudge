import SwiftUI

/// The one sheet frame every sheet uses (decided 2026-11-28; glass and spacing 2026-12-15): glass, the system
/// grabber, rounded 44, and the sheet's own content above a footer of buttons. Every gap comes from
/// `NudgeSheetSpace`, so every sheet is laid out the same (Tim, 2026-12-14). Present it with
/// `.nudgeSheet(isPresented:)`, which makes it as tall as what's on it.
///
/// Its buttons never move (Tim, 2026-12-15): they stay at its bottom the whole time it's open. While the keyboard is up
/// it covers them, so they never ride on its top edge where a thumb reaching for a key taps them ("Promise it" pressed
/// by accident while typing), and never move into the fields. The fields still scroll clear of the keyboard, so the one
/// being typed in stays in view. The keyboard goes with a drag down, a tap outside a field, or the icon on the strip
/// along its top edge (Tim, 2026-12-16); once typed in, the sheet keeps its height until it closes, so it never shrinks
/// under what was just typed.
///
/// A sheet with `more` (a promise's sheet, Tim 2026-12-15) opens as tall as its content alone; `more` shows below it
/// once the sheet is swiped up (or straight away when the content already fills the screen). What opens in the content
/// with `shownWholeInSheet()` (the time wheel) scrolls the words at the top away, so the content shows from its top,
/// and grows the sheet only by what still doesn't fit (frame "G · Change the time"); closed, the sheet shrinks back.
public struct NudgeSheet<Content: View, More: View, Footer: View>: View {
    let eyebrow: String?
    let eyebrowEnd: String?
    let eyebrowTint: Color
    let title: String?
    let editableTitle: Binding<String>?
    let titlePrompt: String
    let titleLimit: SheetTitleLimit
    let titleNames: [String]
    let titleButtons: AnyView?
    let saveLine: SheetSaveLine?
    let back: SheetBack?
    let message: String?
    let content: Content
    let more: More
    let footer: Footer
    /// Where the fields end and the buttons start, on screen. The fields run under the buttons when they end lower:
    /// with the keyboard up, or a sheet longer than the screen.
    @State private var fieldsBottom: CGFloat = 0
    @State private var footerTop: CGFloat = .infinity
    /// How tall the fields and the buttons are, for a sheet that fits what's on it: the sheet's height is exactly
    /// these two, as the system puts the home indicator's strip below it.
    @State private var fieldsHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    /// How tall the words at the top and the content are, without `more`.
    @State private var contentHeight: CGFloat = 0
    /// How tall what's open with `shownWholeInSheet()` is, and the words at the top that scroll away to make room
    /// for it: the sheet grows only by the rest.
    @State private var heldHeight: CGFloat = 0
    @State private var topHeight: CGFloat = 0
    @Namespace private var contentTop
    /// How tall the sheet is on screen, and whether it's shorter than its content asked for (the screen's too short).
    @State private var shownHeight: CGFloat = 0
    @State private var cutShort = false
    /// How tall this sheet last asked to be. A fitted sheet follows what's on it: it grows when something is added (an
    /// error line, the time wheel) and shrinks back when it goes, from its bottom edge, so its buttons stay put.
    @State private var askedHeight: CGFloat = 0
    /// Where the keyboard's top edge is on screen; at the screen's bottom or below while it's away. A sheet never opens
    /// with the keyboard already up (presenting it puts the keyboard away), so its frame-change notifications are
    /// enough.
    @State private var keyboardTop: CGFloat = .infinity
    /// Where the strip on the keyboard's top edge starts, on screen: what's typed shows above it. Infinite while the
    /// keyboard is away.
    @State private var stripTop: CGFloat = .infinity
    /// The screen keeps the sheet open (`nudgeSheetStaysOpen`), as while a save is on its way.
    @Environment(\.nudgeSheetStaysOpen) private var staysOpen
    /// A drag that put the keyboard away is still under the finger: the sheet stays open until it lets go.
    @State private var draggingKeyboardAway = false
    /// How far a swipe from the left edge has pulled a page with Back to the right.
    /// How far a swipe from the left edge has pulled the page; back to 0 by itself when the swipe ends or the system
    /// cancels it (a call, Control Center), so the page never stays pushed aside. It springs back; with Reduce Motion
    /// it never moves, so there's nothing to animate.
    @GestureState(resetTransaction: Transaction(animation: NudgeMotion.page(reduceMotion: false)))
    private var backDrag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The keyboard covers some of the buttons.
    private var keyboardOverButtons: Bool { keyboardTop < footerTop + footerHeight }
    @Environment(\.nudgeSheetFit) private var fit
    @Environment(\.nudgeSheetExpanded) private var expanded
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    /// What the keyboard strip shows in place of its hide icon (`keyboardStrip(_:content:)`).
    @Environment(\.keyboardStripContent) private var stripContent
    /// `more` shows: swiped up to full height; a sheet the screen can't open as tall as its content, which no swipe
    /// would open further; with VoiceOver, below the fold where it scrolls to it, so it needs no swipe; or anywhere
    /// but a fitted sheet (a preview).
    private var moreShown: Bool { expanded?.wrappedValue ?? true || cutShort || voiceOver }

    /// - Parameters:
    ///   - eyebrow: the small line at the top ("PROMISE · NOAH · SAT 28"), in ink soft like every label. Always one
    ///     line: when it's too long it ends in "…".
    ///   - eyebrowEnd: the eyebrow's last part, which always shows whole after it ("with Jeun · Today" after a long
    ///     promise's words).
    ///   - eyebrowTint: maroon on a promise's own sheet (board "Exploring · one-tap promise and the promise sheet").
    ///   - title: the question or heading ("Call off this promise?").
    ///   - editableTitle: the bubble's words as the title, changed in place ("Basketball with Sam"), in place of
    ///     `title`: the words with the round glass pencil after them, and a tap on either types in them (Tim,
    ///     2026-12-16). One line of words: Return puts the keyboard away.
    ///   - titlePrompt: what the title says while it's empty.
    ///   - titleLimit: how long the title's words can be: a promise's, or a reminder's.
    ///   - titleNames: the first names of the friends on it: typed into the title, "Remove the name" offers to take
    ///     them out (spec F4, What).
    ///   - titleButtons: after the pencil, the same height (a rhythm nudge's dice).
    ///   - saveLine: "Saved · Undo" or "Couldn't save · Try again", quietly at the right of the eyebrow's line.
    ///   - back: a page opened inside the sheet (the Day page): Back, named after the page under it, in place of the
    ///     eyebrow, and a swipe from the left edge goes back too (2026-12-16).
    ///   - message: the words under the title, in ink soft.
    ///   - content: fields and rows, under the title and words.
    ///   - more: what swiping up shows (a promise's details and who's on it); the sheet opens without it.
    ///   - footer: one main button; or two side by side; or a main button and a quiet link under it.
    public init(
        eyebrow: String? = nil, eyebrowEnd: String? = nil, eyebrowTint: Color = NudgeColor.inkSoft,
        title: String? = nil, editableTitle: Binding<String>? = nil, titlePrompt: String = "",
        titleLimit: SheetTitleLimit = .promise, titleNames: [String] = [], titleButtons: AnyView? = nil,
        saveLine: SheetSaveLine? = nil, back: SheetBack? = nil, message: String? = nil,
        @ViewBuilder content: () -> Content, @ViewBuilder more: () -> More, @ViewBuilder footer: () -> Footer
    ) {
        self.titleNames = titleNames
        self.titleButtons = titleButtons
        self.saveLine = saveLine
        self.back = back
        self.eyebrow = eyebrow
        self.eyebrowEnd = eyebrowEnd
        self.eyebrowTint = eyebrowTint
        self.title = title
        self.editableTitle = editableTitle
        self.titlePrompt = titlePrompt
        self.titleLimit = titleLimit
        self.message = message
        self.content = content()
        self.more = more()
        self.footer = footer()
    }

    /// The sheet has a part below the fold.
    private var folds: Bool { More.self != EmptyView.self }

    public var body: some View {
        ZStack(alignment: .bottom) {
            // The fields scroll clear of the keyboard as before; with it down, they keep room for the buttons too.
            ScrollViewReader { scroller in
                ScrollView {
                    fields.onPreferenceChange(HeldHeight.self) { heldHeight = $0 }
                }
                // Scrolled, the fields dissolve before the clear strip at the top, never under the grabber (frame G), and
                // before the buttons or the keyboard's strip.
                .dissolvingEdges(restingAt: heldHeight > 0 ? topHeight + NudgeSheetSpace.between : 0)
                .padding(.top, NudgeSheetSpace.top)
                // The strip with the hide-keyboard icon, or what the sheet shows there, on the keyboard's top edge while
                // it's up.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if keyboardTop.isFinite {
                        KeyboardStrip(content: stripContent)
                            .onGeometryChange(for: CGFloat.self) {
                                $0.frame(in: .global).minY
                            } action: {
                                stripTop = $0
                            }
                            .onDisappear { stripTop = .infinity }
                    }
                }
                .task(id: heldHeight > 0) {
                    // Once it's laid out, so the scroll knows where the content starts.
                    guard heldHeight > 0, (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                    withAnimation(NudgeMotion.settle) { scroller.scrollTo(contentTop, anchor: .top) }
                }
                // While the keyboard is up the fields always drag, even when they fit above it, so dragging them down
                // takes the keyboard with the finger and uncovers the buttons, rather than moving the sheet.
                .scrollBounceBehavior(keyboardOverButtons ? .always : .basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                // Room for the part of the buttons the keyboard doesn't cover: all of them with it away, none under
                // the iPhone's keyboard, most of them under a hardware keyboard's short bar.
                .safeAreaPadding(.bottom, min(max(keyboardTop - footerTop, 0), footerHeight))
                // Never drawn behind the buttons, which have no backing: as the keyboard comes or goes, the fields' edge
                // passes over them on its way.
                .mask {
                    GeometryReader { sheet in
                        Rectangle().padding(.bottom, max(sheet.frame(in: .global).maxY - footerTop, 0))
                    }
                }
            }
            // The buttons ignore the keyboard, so it covers them where they are instead of lifting them. Fields that run
            // under them have dissolved by then, and a clear backing takes the taps, so none lands on a field nobody can
            // see; scrolling brings every field up above them. The spacer above them lets taps through to the fields.
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                buttons
                    // The fields' own bottom margin can sit under the buttons' top margin with nothing to hide.
                    .background {
                        if fieldsBottom > footerTop + NudgeSheetSpace.toButtons {
                            Color.clear.contentShape(Rectangle()).ignoresSafeArea(.container, edges: .bottom)
                                .accessibilityHidden(true)
                        }
                    }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        // A page with Back follows a swipe from the left edge, and goes back past 100 points or on a flick.
        .offset(x: backDrag)
        .overlay(alignment: .leading) {
            if let back {
                Color.clear.frame(width: NudgeSheetSpace.backSwipeEdge).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 10, coordinateSpace: .global)
                            .updating(
                                $backDrag,
                                body: { drag, pulled, _ in pulled = reduceMotion ? 0 : max(0, drag.translation.width) }
                            )
                            .onEnded { drag in
                                if drag.translation.width > 100 || drag.predictedEndTranslation.width > 200 {
                                    back.go()
                                }
                            }
                    )
                    .accessibilityHidden(true)
            }
        }
        // A drag down or a tap outside a field puts the keyboard away, wherever on the sheet it lands.
        .background { KeyboardAwayGestures(keyboardUp: keyboardTop.isFinite) { draggingKeyboardAway = $0 } }
        // The drag that puts the keyboard away never closes the sheet, nor does a swipe while the screen asks it to stay.
        .interactiveDismissDisabled(staysOpen || keyboardTop.isFinite || draggingKeyboardAway)
        // Fired as the keyboard comes, goes or changes size; gone, its frame is below the screen.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) {
            guard $0.isOurKeyboard,
                let frame = $0.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            else { return }
            keyboardTop = frame.minY
        }
        // Once typed in, the sheet keeps the height it has while typing (iOS opens it to full height for the keyboard),
        // so what was typed stays in view when the keyboard goes (Tim, 2026-12-16).
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) {
            guard $0.isOurKeyboard else { return }
            fit?.wrappedValue.held = true
            expanded?.wrappedValue = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardTop = .infinity
        }
        // A field of several lines (Details) growing under the keyboard: the fields scroll so its new line shows above
        // the strip. SwiftUI scrolls a field into view as it gets the keyboard, but not as it grows.
        .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidChangeNotification)) { changed in
            guard let field = changed.object as? UITextView, stripTop.isFinite else { return }
            Task { await SheetKeyboard.afterAFrame { SheetKeyboard.showCaret(of: field, above: stripTop) } }
        }
        // While the keyboard is up a drag on the fields scrolls them and puts it away, as on every sheet; otherwise a
        // swipe up on a sheet with `more` opens it.
        .onChange(of: keyboardOverButtons, initial: true) { _, keyboardUp in
            fit?.wrappedValue.swipeOpens = folds && !keyboardUp
        }
        // Typing opens it too, and keeps it open even if it's dragged down: iOS would lift a short sheet above the
        // keyboard, buttons and all, where a tap meant for a key presses them.
        .onChange(of: folds && keyboardOverButtons && expanded?.wrappedValue == false, initial: true) { _, lifted in
            if lifted { expanded?.wrappedValue = true }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            shownHeight = $0
        }
        // Once the sheet has settled: while it rises it's shorter than it will be. Again when it asks for less, which can
        // leave its height on screen as it was.
        .task(id: [shownHeight, askedHeight]) {
            guard folds, askedHeight > 0, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            // Not while the keyboard is up, which takes its room from the sheet.
            cutShort = !keyboardOverButtons && shownHeight + 2 < askedHeight
        }
        .onChange(of: fittedHeight, initial: true) {
            // Read now: the measurements can land after the change that called this.
            let height = fittedHeight
            // Not for less than a point, which only measuring moves.
            guard abs(height - askedHeight) >= 1, footerHeight > 0, folds ? contentHeight > 0 : fieldsHeight > 0 else {
                return
            }
            // Never shorter while the keyboard is up or once typed in, so it doesn't shrink under what's typed.
            if height < askedHeight, keyboardTop.isFinite || fit?.wrappedValue.held == true { return }
            askedHeight = height
            fit?.wrappedValue.height = height
        }
    }

    /// The fields and the buttons; with `more`, the fields only to the end of the content.
    private var fittedHeight: CGFloat {
        let fields =
            folds ? contentHeight + NudgeSheetSpace.toButtons - NudgeSpace.s : fieldsHeight
        let held = min(heldHeight, topHeight + NudgeSheetSpace.between)
        return NudgeSheetSpace.top + fields - held + footerHeight
    }

    /// The words at the top and the sheet's own content, then `more`, with the gap down to the buttons.
    private var fields: some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
            VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
                top.onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    topHeight = $0
                }
                // Over the content: a title's new line shows whole while the faces slide out of its way.
                .zIndex(1)
                VStack(alignment: .leading, spacing: NudgeSheetSpace.between) { content }.id(contentTop)
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                contentHeight = $0
            }
            // Only once swiped up, so nothing of it peeks out under the buttons (frame `Sheet/details · promise`).
            if moreShown {
                more.transition(.opacity)
            }
        }
        .animation(NudgeMotion.settle, value: moreShown)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NudgeSheetSpace.side)
        // With the footer's own top padding, the gap from the last field to the first button.
        .padding(.bottom, NudgeSheetSpace.toButtons - NudgeSpace.s)
        .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .global).maxY
        } action: {
            fieldsBottom = $0
        }
        // In the sheet's own points: a short sheet floats a little smaller than the screen, so its size on
        // screen is less than the height it asks for.
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            fieldsHeight = $0
        }
    }

    /// The eyebrow, the title and the words under it.
    @ViewBuilder private var top: some View {
        let hasTitle = title != nil || editableTitle != nil
        if eyebrow != nil || back != nil || hasTitle || message != nil {
            VStack(alignment: .leading, spacing: 0) {
                if eyebrow != nil || eyebrowEnd != nil || back != nil {
                    HStack(spacing: NudgeSpace.s) {
                        if let back {
                            SheetBackLink(back: back)
                        } else {
                            SheetEyebrow(words: eyebrow, end: eyebrowEnd, tint: eyebrowTint)
                        }
                        if let saveLine { SaveLineView(line: saveLine).transition(.opacity) }
                    }
                    .animation(NudgeMotion.settle, value: saveLine)
                }
                if let editableTitle {
                    SheetTitleField(
                        text: editableTitle, prompt: titlePrompt, limit: titleLimit, names: titleNames,
                        buttons: titleButtons
                    )
                    .padding(.top, eyebrow == nil && back == nil ? 0 : NudgeSheetSpace.eyebrowToTitle)
                } else if let title {
                    Text(title).font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, eyebrow == nil && back == nil ? 0 : NudgeSheetSpace.eyebrowToTitle)
                        .accessibilityAddTraits(.isHeader)
                }
                if let message {
                    Text(message).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, NudgeSheetSpace.titleToMessage)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The footer's buttons, with their gaps, pinned at the sheet's bottom.
    private var buttons: some View {
        VStack(spacing: NudgeSheetSpace.buttonGap) { footer }
            .padding(.horizontal, NudgeSheetSpace.side)
            .padding(.top, NudgeSpace.s)
            .padding(.bottom, NudgeSheetSpace.bottom)
            .onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .global).minY
            } action: {
                footerTop = $0
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                footerHeight = $0
            }
    }
}

extension NudgeSheet where More == EmptyView {
    /// A sheet that opens as tall as all that's on it.
    public init(
        eyebrow: String? = nil, eyebrowEnd: String? = nil, eyebrowTint: Color = NudgeColor.inkSoft,
        title: String? = nil, editableTitle: Binding<String>? = nil, titlePrompt: String = "",
        titleLimit: SheetTitleLimit = .promise, titleNames: [String] = [], titleButtons: AnyView? = nil,
        saveLine: SheetSaveLine? = nil, back: SheetBack? = nil, message: String? = nil,
        @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer
    ) {
        self.init(
            eyebrow: eyebrow, eyebrowEnd: eyebrowEnd, eyebrowTint: eyebrowTint, title: title,
            editableTitle: editableTitle, titlePrompt: titlePrompt, titleLimit: titleLimit, titleNames: titleNames,
            titleButtons: titleButtons, saveLine: saveLine, back: back, message: message, content: content,
            more: { EmptyView() }, footer: footer)
    }
}

extension NudgeSheet where Content == EmptyView, More == EmptyView {
    /// A question with only its words and buttons ("Call off this promise?").
    public init(
        eyebrow: String? = nil, eyebrowEnd: String? = nil, title: String? = nil, message: String? = nil,
        @ViewBuilder footer: () -> Footer
    ) {
        self.init(
            eyebrow: eyebrow, eyebrowEnd: eyebrowEnd, title: title, message: message, content: { EmptyView() },
            footer: footer)
    }
}

/// How long a sheet's editable title can be.
public enum SheetTitleLimit: Sendable {
    /// A promise's words: 40 characters, with "9 left" from 30 on (`WhatField`).
    case promise
    /// A reminder's words: 140 code points, as the server counts them (`reminderWhatLimit`), with no counter.
    case reminder
}

/// The bubble's words as a sheet's title, changed in place: the words with the pencil after them until tapped, then
/// the field in their place. They're one line of words, so Return puts the keyboard away rather than adding a line, or
/// does what the sheet asks with `sheetTitleReturn`; the words still wrap when they're long.
private struct SheetTitleField: View {
    @Binding var text: String
    let prompt: String
    let limit: SheetTitleLimit
    let names: [String]
    let buttons: AnyView?
    @FocusState private var typing: Bool
    @Environment(\.sheetTitleReturn) private var onReturn
    @Environment(\.nudgeSheetIsOpen) private var sheetIsOpen
    @Environment(\.slidesUnderSheetTitle) private var slides
    @Environment(\.dynamicTypeSize) private var textSize
    /// What the field shows: what was typed, set back to `text` a moment later whenever the two differ (a Return, a
    /// 41st character). Without it a Return the sheet ran stayed on screen as a blank line.
    @State private var shown = ""
    /// The words as the sheet has them now, for a reset that runs a frame later: `text` inside it would be the binding
    /// as it was, and a Return that picks a face swaps the binding (/code-review on #529).
    @State private var words = ""
    /// How tall the words are, without a Return.
    @State private var wordsHeight: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            // The field stays in place under the words, hidden, so a tap on them can give it the keyboard. While it
            // has it the buttons wait, as the pencil does: a tap on the dice would first put the keyboard away,
            // which moves them and closes their menu before it opens.
            ZStack(alignment: .topLeading) {
                field
                    .overlay(alignment: .leading) { if asks && !textSize.isAccessibilitySize { question } }
                    .opacity(typing ? 1 : 0)
                    .accessibilityHidden(!typing)
                if asks && textSize.isAccessibilitySize { question.fixedSize(horizontal: false, vertical: true) }
                if !typing {
                    TitleWithButtons(text, prompt: prompt, edit: { typing = true }) {
                        PencilButton { typing = true }
                        if let buttons { buttons }
                    }
                }
            }
            // A Return stays in the field for a moment, as a line of its own: nothing moves for it, "9 left" included.
            .fixedSize(horizontal: false, vertical: slides)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                if !returning { wordsHeight = $0 }
            }
            .frame(height: returning ? wordsHeight : nil, alignment: .top)
            // A promise's "9 left" from 30 characters on, as on What; not while the title finds a friend by name, which
            // isn't What.
            if limit == .promise, onReturn?.findsNames != true, let counter = WhatField.counter(for: text) {
                Text(counter).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                    .accessibilityLabel("\(max(0, WhatField.limit - text.count)) characters left")
            }
            if WhatField.namesFound(in: text, names: names) {
                RemoveTheName { text = WhatField.removingNames(names, from: text) }
            }
        }
        .animation(NudgeMotion.settle, value: WhatField.namesFound(in: text, names: names))
        .modifier(SlidesUnder(on: slides))
        // Kept in step with the sheet's own, when it walks the keyboard: it gives the title the keyboard, and knows when
        // the title has it.
        .onChange(of: onReturn?.typing.wrappedValue, initial: true) { _, wanted in
            guard let wanted, wanted != typing else { return }
            typing = wanted
            // Asked while the sheet is still sliding up, the keyboard may not come: the sheet's Bool then says so, so
            // asking again works (from /code-review on #506).
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                if let onReturn, onReturn.typing.wrappedValue != typing { onReturn.typing.wrappedValue = typing }
            }
        }
        .onChange(of: typing) { _, now in
            if let onReturn, onReturn.typing.wrappedValue != now { onReturn.typing.wrappedValue = now }
        }
    }

    private var returning: Bool { slides && shown.contains(where: \.isNewline) }

    /// Whether the field's prompt is drawn here: the field itself cuts a long one short.
    private var asks: Bool { slides && typing && shown.isEmpty }

    /// "What will you do for Noah & Priya?" on one line, a little smaller when the names need it, so the faces stay put
    /// while more are picked. At the accessibility text sizes it wraps instead.
    private var question: some View {
        Text(prompt).font(NudgeFont.heading).foregroundStyle(NudgeColor.quiet)
            .lineLimit(textSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.75)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    /// The field's words changed: at most What's 40 characters, as the server checks them. Return, or words pasted
    /// on several lines (their first is kept), which only a sheet that walks the keyboard tells apart (from /code-review
    /// on #506).
    private func typed(_ new: String) {
        if limit == .reminder { return typedReminder(new) }
        if !new.contains("\n") {
            text = WhatField.fitted(new)
        } else if let onReturn, ReturnKey.pressed(old: text, new: new) {
            if sheetIsOpen() { onReturn.action() }
        } else if onReturn != nil {
            text = WhatField.fitted(ReturnKey.firstLine(new))
        } else {
            text = WhatField.fitted(new.replacingOccurrences(of: "\n", with: ""))
            SheetKeyboard.putAway()
        }
    }

    /// A reminder's words, as its What field had them (#746): Return wherever the cursor is, or as autocorrect swaps the
    /// last word, runs the sheet's Return; any other line break becomes a space; at most 140 code points.
    private func typedReminder(_ new: String) {
        let returned = ReminderTextField.returned(old: text, typed: new)
        text = ReminderTextField.fitted(returned ? new.filter { !$0.isNewline } : new, limit: reminderWhatLimit)
        guard returned, sheetIsOpen() else { return }
        if let onReturn { onReturn.action() } else { SheetKeyboard.putAway() }
    }

    private var field: some View {
        TextField(
            "Title",
            text: Binding {
                shown
            } set: { new in
                shown = new
                typed(new)
                // The field shows what was typed, then the words a moment later, so a Return the sheet ran or a
                // 41st character doesn't stay in it.
                if new != text { Task { await SheetKeyboard.afterAFrame { shown = words } } }
            },
            prompt: Text(prompt).foregroundStyle(slides ? .clear : NudgeColor.quiet), axis: .vertical
        )
        // One line while a new promise's title finds a friend by name: the faces under it stay where they are.
        .lineLimit(slides && onReturn?.findsNames == true ? 1...1 : 1...100)
        .font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
        .submitLabel(onReturn?.label ?? .done)
        // A name typed to find someone isn't corrected: autocorrect would change "Jeun" to "Jean", and the word it
        // holds came back into What after the pick ("jeu" then "Dinner" made "jeuDinner", Tim 2026-12-16).
        .autocorrectionDisabled(onReturn?.findsNames == true)
        .focused($typing)
        .accessibilityIdentifier("sheet-title-field")
        // Words changed from outside: the field shows them. A frame later when the change comes from a Return the
        // field is still running (a face picked, so the title holds What): set at once, iOS drops it and the field
        // keeps the name typed to search (Tim, 2026-12-16, "Jeun").
        .onChange(of: text, initial: true) { _, now in
            words = now
            guard now != shown else { return }
            if shown.contains("\n") {
                Task { await SheetKeyboard.afterAFrame { shown = words } }
            } else {
                shown = now
            }
        }
    }
}

/// What's under these words slides to its new place as they grow or shrink a line. The words themselves are never
/// animated: they're laid out at their own height at once, and only the room they take follows.
private struct SlidesUnder: ViewModifier {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The room they take: their height, a slide behind. nil until they're first laid out.
    @State private var room: CGFloat?

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: on)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: { now in
                guard on else { return }
                withAnimation(room == nil || reduceMotion ? nil : NudgeMotion.settle) { room = now }
            }
            .frame(height: on ? room : nil, alignment: .top)
    }
}

/// "Saved · Undo" after a save in place, or "Couldn't save · Try again" when one didn't get through (Tim, 2026-12-16).
public enum SheetSaveLine: Equatable {
    case saved(undo: () -> Void)
    case failed(tryAgain: () -> Void)

    public static func == (a: SheetSaveLine, b: SheetSaveLine) -> Bool {
        switch (a, b) {
        case (.saved, .saved), (.failed, .failed): true
        default: false
        }
    }
}

/// The save line, quiet, in the link font: it takes no height of its own, so the eyebrow's line and the title under it
/// never move when it comes or goes.
struct SaveLineView: View {
    let line: SheetSaveLine

    var body: some View {
        Group {
            switch line {
            case .saved(let undo):
                HStack(spacing: NudgeSpace.xs) {
                    Text("Saved ·").foregroundStyle(NudgeColor.inkSoft)
                    Button("Undo", action: undo).foregroundStyle(NudgeColor.ink).accessibilityIdentifier("saved-undo")
                }
            case .failed(let tryAgain):
                Button("Couldn't save · Try again", action: tryAgain).foregroundStyle(NudgeColor.inkSoft)
                    .accessibilityIdentifier("save-try-again")
            }
        }
        .font(NudgeFont.link)
        .buttonStyle(.plain)
        // A full 44 to tap, drawn as a line of words.
        .frame(minHeight: 44).contentShape(Rectangle())
        .fixedSize()
        .frame(height: 0)
    }
}

/// Back on a page inside a sheet: where it goes, by the name of the page under it ("‹ Basketball with Sam").
public struct SheetBack {
    /// The page it goes back to, as its words say it.
    public let title: String
    public let go: () -> Void

    public init(_ title: String, go: @escaping () -> Void) {
        self.title = title
        self.go = go
    }
}

/// "‹ Basketball with Sam" in the eyebrow's place: a control, in ink soft at medium weight, one line. It takes the
/// eyebrow's height, so the title under it sits where it does on every sheet.
struct SheetBackLink: View {
    let back: SheetBack

    var body: some View {
        Button(action: back.go) {
            HStack(spacing: NudgeSpace.xs) {
                Image(systemName: "chevron.left").font(NudgeFont.link.weight(.semibold))
                Text(back.title).lineLimit(1).truncationMode(.tail)
            }
            .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("Back to \(back.title)")
        .accessibilityIdentifier("sheet-back")
    }
}

/// Back as a page inside a sheet shows it, with a short and a long name, for previews and the snapshot test.
public struct SheetBackStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xl) {
            ForEach(["Basketball with Sam", "Help Noah move the big boxes before the truck comes"], id: \.self) {
                name in
                VStack(alignment: .leading, spacing: NudgeSheetSpace.eyebrowToTitle) {
                    SheetBackLink(back: SheetBack(name) {})
                    Text("Which day?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                }
            }
        }
    }
}

#Preview("Sheet back") { SheetBackStates().padding(NudgeSheetSpace.side).background(NudgeColor.background) }

extension AnyTransition {
    /// A page opening inside a sheet (the Day page, 2026-12-16): in from the right edge, and back out to it. With
    /// Reduce Motion, a fade.
    public static func sheetPage(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: .trailing)
    }

    /// The page under it: a short way left as it fades, and back, as iOS's own pages do.
    public static func sheetPageUnder(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .offset(x: -120).combined(with: .opacity)
    }
}

/// A sheet's eyebrow on one line: its words end in "…" before the end part gives way.
private struct SheetEyebrow: View {
    let words: String?
    let end: String?
    let tint: Color

    var body: some View {
        HStack(spacing: 0) {
            if let words {
                Text(end == nil ? words : words + " ").eyebrow(.page).lineLimit(1).truncationMode(.tail)
            }
            if let end {
                Text(end).eyebrow(.page).lineLimit(1).layoutPriority(1)
            }
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// How tall a sheet opens. Either way it can be swiped up to full height.
public enum NudgeSheetHeight: Sendable {
    /// As tall as what's on it, with no empty band above or below the buttons (Tim, 2026-12-14). A sheet taller than
    /// the screen opens at full height and scrolls.
    case fit
    /// Full height: the promise card (with its Pick a day and Who is it with?), adding a friend.
    case full
}

extension View {
    /// When this opens inside a sheet, the words at the top scroll away and the sheet grows by what's left, so the
    /// content shows whole from its top, this included: the time wheel opening in a promise's card (frame "G · Change
    /// the time").
    public func shownWholeInSheet() -> some View { modifier(ShownWholeInSheet()) }
}

private struct ShownWholeInSheet: ViewModifier {
    func body(content: Content) -> some View {
        // A preference, so it comes and goes in the same layout pass as the content's own height: the sheet never grows
        // more than it needs, nor drops too short for a moment as it closes.
        content.background {
            GeometryReader { Color.clear.preference(key: HeldHeight.self, value: $0.size.height) }
        }
    }
}

/// How tall what's open with `shownWholeInSheet()` is.
private struct HeldHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value += nextValue() }
}

/// How tall a fitted sheet's content is, and whether a swipe up on it opens it to full height (more is below its fold
/// and the keyboard is away).
struct SheetFit: Equatable {
    var height: CGFloat = 0
    var swipeOpens = false
    /// Typed in since it opened: it stays at the height it has now until it closes.
    var held = false

    /// The height it opens at: the one it asked for, stopping half a point short of all the room a sheet can take (the
    /// screen between its safe areas). Any taller, its own height and full height are the same place, and a swipe down
    /// moves it from one to the other and never closes it.
    @MainActor var opensAt: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.compactMap(\.keyWindow).first else { return height }
        let room = window.bounds.height - window.safeAreaInsets.top - window.safeAreaInsets.bottom
        return min(height, room - 0.5)
    }
}

extension EnvironmentValues {
    /// Where a sheet presented with `.nudgeSheet(height: .fit)` writes how tall its content is.
    @Entry var nudgeSheetFit: Binding<SheetFit>?
    /// Set to true to open a fitted sheet to full height, for something that needs the room and would otherwise
    /// make the sheet grow under the finger (Pick a new day's month calendar). Nil in a sheet that's already full.
    @Entry public var nudgeSheetExpanded: Binding<Bool>?
}

extension View {
    /// For a page that opens at full height over a short sheet and can be longer than the screen (a friend list): the
    /// sheet keeps its own height under the page, so it grows to full height and comes back down in one move.
    public func keepsSheetHeight() -> some View { modifier(KeepsSheetHeight()) }
}

private struct KeepsSheetHeight: ViewModifier {
    @Environment(\.nudgeSheetFit) private var fit

    func body(content: Content) -> some View {
        // The page still says whether a swipe opens the sheet, but not how tall it is or that it was typed in.
        content.environment(
            \.nudgeSheetFit,
            fit.map { fit in
                Binding {
                    fit.wrappedValue
                } set: {
                    fit.wrappedValue.swipeOpens = $0.swipeOpens
                }
            })
    }
}

/// A field inside a sheet: a small label over its value, on white ("WHAT · Help Noah move"). Part of the Sheet card on
/// the board (the fields drawn in every sheet). In a `FieldGroup` the group's card is its box.
public struct NudgeField<Value: View>: View {
    let label: String
    let value: Value

    public init(_ label: String, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            Text(label).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
            value.font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NudgeSheetSpace.insideField)
        .fieldBox()
    }
}

extension View {
    /// Presents `sheet` as Nudge's glass, floating sheet: as tall as what's on it (`.fit`), or at full height for a
    /// sheet that lists or picks (`.full`), so its buttons never sit over the answers. A new `id` is a new sheet in
    /// the same place (Today's one presentation for all its sheets): it opens at its own height again. One that has to
    /// be answered (`swipesAway: false`, the morning check-in) has no handle and stays open when swiped down.
    public func nudgeSheet<Sheet: View>(
        isPresented: Binding<Bool>, height: NudgeSheetHeight = .fit, id: AnyHashable? = nil, swipesAway: Bool = true,
        @ViewBuilder sheet: @escaping () -> Sheet
    ) -> some View {
        self.sheet(isPresented: isPresented) {
            SheetHeight(height: height, id: id, sheet: sheet())
                // A sheet opened from a row of a FieldGroup draws its own fields' boxes.
                .environment(\.inFieldGroup, false)
                .environment(\.nudgeSheetStaysOpen, !swipesAway)
                .presentationDragIndicator(swipesAway ? .visible : .hidden)
                .presentationCornerRadius(NudgeRadius.sheet)
                .modifier(SheetBackground(cloudy: !swipesAway))
        }
    }
}

/// The sheet's glass. In light, iOS 26's own Liquid Glass sheet: clear glass while it floats, solid once swiped to
/// full height (board "Exploring · sheet glass and spacing", decided 2026-12-15: the frosting under a 62–75% white
/// tint read as solid white). In dark, Obsidian's near-black sheet with its hairline, as before.
private struct SheetBackground: ViewModifier {
    /// The morning check-in stands in front of Today until it's answered: its glass is cloudy, so the day strip's dark
    /// card doesn't show through behind its title (board "The morning check-in").
    let cloudy: Bool
    @Environment(\.colorScheme) private var scheme

    /// The choice sits behind the sheet, never around it: around it, each change between light and dark made a new sheet
    /// and lost what you'd typed. iOS makes that change every time you leave the app, for its app switcher pictures.
    func body(content: Content) -> some View {
        content.background {
            if scheme == .dark {
                Color.clear.presentationBackground {
                    let shape = RoundedRectangle(cornerRadius: NudgeRadius.sheet)
                    shape.foregroundStyle(.clear).nudgeGlass(.sheet, in: shape)
                }
            } else if cloudy {
                Color.clear.presentationBackground {
                    Rectangle().fill(.regularMaterial).overlay(NudgeColor.background.opacity(0.75))
                }
            }
        }
    }
}

/// The sheet's detents: its content's own height and full height, or full height only. Until the content has been
/// measured, half height.
private struct SheetHeight<Sheet: View>: View {
    let height: NudgeSheetHeight
    let id: AnyHashable?
    let sheet: Sheet
    @State private var content = SheetFit()
    /// Swiped up to full height: it stays there, whatever its content does.
    @State private var expanded = false

    var body: some View {
        sheet
            // Opened from the chat, it isn't on the chat's glass; opened before the chat, it isn't under it.
            .environment(\.nudgeOnGlass, false)
            .environment(\.nudgeUnderGlass, false)
            .environment(\.nudgeSheetFit, height == .fit ? $content : nil)
            .environment(\.nudgeSheetExpanded, height == .fit ? $expanded : nil)
            // The choice follows the offered heights in the same update, so it's never one the sheet doesn't offer.
            // Once typed in, only the height it has.
            .presentationDetents(
                content.held ? [expanded ? .large : fitted] : [fitted, .large],
                selection: Binding {
                    expanded ? .large : fitted
                } set: {
                    expanded = $0 == .large && fitted != .large
                }
            )
            // A swipe up on a sheet with more below its fold opens it to full height; on any other, the fields scroll.
            .presentationContentInteraction(content.swipeOpens && !content.held ? .resizes : .scrolls)
            .onChange(of: id) {
                expanded = false
                content.held = false
            }
    }

    private var fitted: PresentationDetent {
        switch height {
        case .full: .large
        case .fit: content.height > 0 ? .height(content.opensAt) : .medium
        }
    }
}

#Preview("Sheet · fields") {
    @Previewable @State var shown = true
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown) {
            NudgeSheet(eyebrow: "Promise · Noah · Sat 28") {
                NudgeField("What") { Text("Help Noah move") }
                NudgeField("Details") { Text("Saturday morning. Bring the car and the big boxes.") }
            } footer: {
                NudgeButton("Already showed up", systemImage: "checkmark") {}
                HStack(spacing: NudgeSheetSpace.buttonGap) {
                    NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {}
                    NudgeButton("Call it off", systemImage: "xmark", kind: .setAside) {}
                }
                NudgeButton("Make it a reminder instead", kind: .quiet) {}
            }
        }
}

#Preview("Sheet · edit in place, saved") {
    @Previewable @State var shown = true
    @Previewable @State var words = "Basketball with Sam"
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown) {
            NudgeSheet(
                eyebrow: "Promise · Sam", eyebrowEnd: "· Today", eyebrowTint: NudgeColor.maroon,
                editableTitle: $words, titlePrompt: "What will you do?", titleNames: ["Sam"],
                saveLine: .saved(undo: {})
            ) {
                NudgeField("Details") { Text("Bring the ball") }
            } footer: {
                NudgeButton("Already showed up", systemImage: "checkmark") {}
            }
        }
}

#Preview("Sheet · edit in place, couldn't save") {
    @Previewable @State var shown = true
    @Previewable @State var words = "Ask how the week went"
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown) {
            NudgeSheet(
                eyebrow: "Rhythm nudge · Noah", eyebrowEnd: "· due Fri", editableTitle: $words,
                titleButtons: AnyView(Chip(systemImage: "dice", text: "3", label: "3 rerolls left")),
                saveLine: .failed(tryAgain: {})
            ) {
                NudgeField("Details") { Text("Optional") }
            } footer: {
                NudgeButton("Did it", systemImage: "checkmark") {}
            }
        }
}

#Preview("Sheet · a page inside it") {
    @Previewable @State var shown = true
    @Previewable @State var onPage = false
    let reduceMotion = false
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown) {
            ZStack {
                if onPage {
                    NudgeSheet(
                        title: "Which day?",
                        back: SheetBack("Basketball with Sam") {
                            withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { onPage = false }
                        }
                    ) {
                        NudgeField("Day") { Text("Sun 29") }
                    } footer: {
                        NudgeButton("Move to Sun", systemImage: "calendar") {}
                    }
                    .transition(.sheetPage(reduceMotion: reduceMotion))
                } else {
                    NudgeSheet(eyebrow: "Promise · Sam", eyebrowEnd: "· Fri 27", eyebrowTint: NudgeColor.maroon) {
                        Button("Fri 27 · Move") {
                            withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { onPage = true }
                        }
                    } footer: {
                        NudgeButton("Already showed up", systemImage: "checkmark") {}
                    }
                    .transition(.sheetPageUnder(reduceMotion: reduceMotion))
                }
            }
        }
}

#Preview("Sheet · question, long eyebrow") {
    @Previewable @State var shown = true
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown) {
            NudgeSheet(
                eyebrow: "Plan a surprise picnic for two", eyebrowEnd: "with Jeun · Today",
                title: "Call off this promise?",
                message: "It's today, so calling it off counts as broken. If Jeun cancelled, it doesn't."
            ) {
                NudgeButton("Keep the promise") {}
                NudgeButton("Jeun cancelled", detail: "No penalty", person: .init(name: "Jeun"), kind: .setAside) {}
                NudgeButton("Call it off", detail: "Counts as broken", systemImage: "xmark", kind: .setAside) {}
            }
        }
}

#Preview("Sheet · question, quiet links") {
    @Previewable @State var shown = true
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown) {
            NudgeSheet(
                eyebrow: "Basketball with Sam", eyebrowEnd: "· Called off", title: "Still want to?",
                message: "Not today, but maybe another day this week?"
            ) {
                NudgeButton("Pick a new day") {}
                HStack(spacing: NudgeSpace.xl) {
                    NudgeButton("Remind me", kind: .quiet) {}
                    NudgeButton("Skip", kind: .quiet) {}
                }
            }
        }
}

#Preview("Sheet · full height") {
    @Previewable @State var shown = true
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown, height: .full) {
            NudgeSheet(eyebrow: "Who is it with?") {
                ForEach(["Jeun", "Noah", "Priya", "Sam"], id: \.self) { name in
                    NudgeField("Friend") { Text(name) }
                }
            } footer: {
                NudgeButton("Done · Noah", systemImage: "checkmark") {}
                NudgeButton("Cancel", kind: .quiet) {}
            }
        }
}

#Preview("Field") {
    VStack(spacing: NudgeSpace.m) {
        NudgeField("What") { Text("Help Noah move") }
        NudgeField("Details") {
            Text("Saturday morning. Bring the car and the big boxes, and the tape from the garage.")
        }
    }
    .padding()
    .background(NudgeColor.background)
}

extension Notification {
    /// iOS also tells Nudge about a keyboard in the app that's opening over it (Messages, from Text): no field here is
    /// being typed in, so a sheet keeps its height.
    fileprivate var isOurKeyboard: Bool { userInfo?[UIResponder.keyboardIsLocalUserInfoKey] as? Bool ?? true }
}

extension EnvironmentValues {
    /// The screen keeps its sheet open: a swipe down doesn't close it.
    @Entry var nudgeSheetStaysOpen = false
    /// Whether the sheet a button is on is still open; true on a page. Asked by its buttons and its title's Return.
    @Entry public var nudgeSheetIsOpen = SheetIsOpen("") { true }
}

/// Asked at each press: false once the sheet a button is on was answered and is sliding away, still showing what was on
/// it. A quick second tap is under way before anything drawn can stop it.
public struct SheetIsOpen: Equatable, Sendable {
    let sheet: String
    let isOpen: @MainActor @Sendable () -> Bool

    public init(_ sheet: String, isOpen: @escaping @MainActor @Sendable () -> Bool) {
        self.sheet = sheet
        self.isOpen = isOpen
    }

    @MainActor func callAsFunction() -> Bool { isOpen() }

    public static func == (a: SheetIsOpen, b: SheetIsOpen) -> Bool { a.sheet == b.sheet }
}

extension View {
    /// Keeps a `NudgeSheet` open against a swipe down while `open` (a save on its way). Use it in place of
    /// `interactiveDismissDisabled`, which, set on the sheet from outside, overrides the sheet's own: it stays open while
    /// the keyboard is up, so the drag that puts the keyboard away never closes it.
    public func nudgeSheetStaysOpen(_ open: Bool) -> some View { environment(\.nudgeSheetStaysOpen, open) }
}
