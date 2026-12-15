import SwiftUI

/// The one sheet frame every sheet uses (decided 2026-11-28): frosted glass, the system grabber, rounded 44, and the
/// sheet's own content above a footer of buttons. Every gap comes from `NudgeSheetSpace`, so every sheet is laid out
/// the same (Tim, 2026-12-14). Present it with `.nudgeSheet(isPresented:)`, which makes it as tall as what's on it.
///
/// The buttons sit at the sheet's bottom. While the keyboard is up they move to the end of the fields instead, reached
/// by scrolling, so they never sit on the keyboard's top edge where a thumb reaching for a key taps them (Tim,
/// 2026-12-15: "Promise it" pressed by accident while typing).
public struct NudgeSheet<Content: View, Footer: View>: View {
    let eyebrow: String?
    let eyebrowEnd: String?
    let title: String?
    let message: String?
    let content: Content
    let footer: Footer
    /// Where the fields end and the buttons start, on screen. The fields run under the buttons when they end lower:
    /// with the keyboard up, or a sheet longer than the screen.
    @State private var fieldsBottom: CGFloat = 0
    @State private var footerTop: CGFloat = .infinity
    /// How tall the fields and the buttons are, for a sheet that fits what's on it: the sheet's height is exactly
    /// these two, as the system puts the home indicator's strip below it.
    @State private var fieldsHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    /// The tallest this sheet has been. A fitted sheet grows when something is added (an error line, "Earlier?"'s
    /// days) but never shrinks while it's open, so it doesn't move under the finger while you type (Save taking the
    /// place of a nudge's four answers).
    @State private var tallest: CGFloat = 0
    /// How tall the sheet is, and how tall it would be without the keyboard: they differ while the keyboard covers
    /// part of it. Read from the layout, not the keyboard's notifications, so a sheet that opens with the keyboard
    /// already up knows it from the start.
    @State private var aboveKeyboard: CGFloat = 0
    @State private var withoutKeyboard: CGFloat = 0
    @Environment(\.nudgeSheetFit) private var fit

    /// - Parameters:
    ///   - eyebrow: the small line at the top ("PROMISE · NOAH · SAT 28"), in ink soft like every label. Always one
    ///     line: when it's too long it ends in "…".
    ///   - eyebrowEnd: the eyebrow's last part, which always shows whole after it ("with Jeun · Today" after a long
    ///     promise's words).
    ///   - title: the question or heading ("Call off this promise?").
    ///   - message: the words under the title, in ink soft.
    ///   - content: fields and rows, under the title and words.
    ///   - footer: one main button; or two side by side; or a main button and a quiet link under it.
    public init(
        eyebrow: String? = nil, eyebrowEnd: String? = nil, title: String? = nil, message: String? = nil,
        @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer
    ) {
        self.eyebrow = eyebrow
        self.eyebrowEnd = eyebrowEnd
        self.title = title
        self.message = message
        self.content = content()
        self.footer = footer()
    }

    /// The keyboard is up over this sheet: the buttons are the last thing in the scroll, not pinned above it.
    private var keyboardUp: Bool { withoutKeyboard - aboveKeyboard > 1 }

    public var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    fields
                    if keyboardUp { buttons.id(ButtonsID()) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            // With the keyboard down, the buttons stay at the bottom while the fields scroll above them. When fields
            // run under them, they get the sheet's own backing, so no words show through and no tap lands on a field
            // hidden behind them; scrolling brings every field up above them. With nothing under them, no backing, so
            // the sheet looks as it always has.
            .safeAreaInset(edge: .bottom) {
                if !keyboardUp {
                    buttons
                        // The fields' own bottom margin can sit under the buttons' top margin with nothing to hide.
                        .background { if fieldsBottom > footerTop + NudgeSheetSpace.toButtons { SheetFooterBacking() } }
                }
            }
            // While typing, buttons that change (Save taking the place of a nudge's four answers, a problem line)
            // scroll into view, so what the typing brought up is seen.
            .onChange(of: footerHeight) {
                guard keyboardUp else { return }
                withAnimation { scroll.scrollTo(ButtonsID(), anchor: .bottom) }
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            aboveKeyboard = $0
        }
        .background {
            Color.clear.ignoresSafeArea(.keyboard)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    withoutKeyboard = $0
                }
        }
        // The buttons are measured the same in either place, so the fitted height doesn't change when they move.
        .onChange(of: fieldsHeight + footerHeight, initial: true) { _, height in
            guard fieldsHeight > 0 && footerHeight > 0 && height > tallest else { return }
            tallest = height
            fit?.wrappedValue = height
        }
    }

    /// The words at the top and the sheet's own content, with the gap down to the buttons.
    private var fields: some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
            if eyebrow != nil || title != nil || message != nil {
                VStack(alignment: .leading, spacing: 0) {
                    if eyebrow != nil || eyebrowEnd != nil {
                        SheetEyebrow(words: eyebrow, end: eyebrowEnd)
                    }
                    if let title {
                        Text(title).font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, eyebrow == nil ? 0 : NudgeSheetSpace.eyebrowToTitle)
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
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NudgeSheetSpace.side)
        .padding(.top, NudgeSheetSpace.top)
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

    /// The footer's buttons, with their gaps; pinned at the bottom, or after the fields while the keyboard is up.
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

extension NudgeSheet where Content == EmptyView {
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

/// Where a sheet's buttons are in its scroll, while the keyboard is up.
private struct ButtonsID: Hashable {}

/// A sheet's eyebrow on one line: its words end in "…" before the end part gives way.
private struct SheetEyebrow: View {
    let words: String?
    let end: String?

    var body: some View {
        HStack(spacing: 0) {
            if let words {
                Text(end == nil ? words : words + " ").eyebrow(.page).lineLimit(1).truncationMode(.tail)
            }
            if let end {
                Text(end).eyebrow(.page).lineLimit(1).layoutPriority(1)
            }
        }
        .foregroundStyle(NudgeColor.inkSoft)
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

extension EnvironmentValues {
    /// Where a sheet presented with `.nudgeSheet(height: .fit)` writes how tall its content is.
    @Entry var nudgeSheetFit: Binding<CGFloat>?
    /// Set to true to open a fitted sheet to full height, for something that needs the room and would otherwise
    /// make the sheet grow under the finger (Pick a new day's month calendar). Nil in a sheet that's already full.
    @Entry public var nudgeSheetExpanded: Binding<Bool>?
}

/// Behind a sheet's buttons when fields run under them: the sheet's frosting and tint, so it reads as the sheet itself,
/// with a hairline on top where the fields go under. Down to the sheet's bottom edge, never into the keyboard.
private struct SheetFooterBacking: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle()
            .fill(NudgeGlass.sheetTint(dark: scheme == .dark).bottom)
            .background(.regularMaterial)
            .overlay(alignment: .top) { Rectangle().fill(NudgeColor.line).frame(height: 1) }
            .ignoresSafeArea(.container, edges: .bottom)
            .accessibilityHidden(true)
    }
}

/// A field inside a sheet: a small label over its value, on white ("WHAT · Help Noah move"). Part of the Sheet card on
/// the board (the fields drawn in every sheet).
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
        .padding(NudgeSpace.m)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(NudgeColor.line))
    }
}

extension View {
    /// Presents `sheet` as Nudge's frosted, floating sheet: as tall as what's on it (`.fit`), or at full height for a
    /// sheet that lists or picks (`.full`), so its buttons never sit over the answers.
    public func nudgeSheet<Sheet: View>(
        isPresented: Binding<Bool>, height: NudgeSheetHeight = .fit, @ViewBuilder sheet: @escaping () -> Sheet
    ) -> some View {
        self.sheet(isPresented: isPresented) {
            SheetHeight(height: height, sheet: sheet())
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(NudgeRadius.sheet)
                .presentationContentInteraction(.scrolls)
                .presentationBackground {
                    let shape = RoundedRectangle(cornerRadius: NudgeRadius.sheet)
                    shape.foregroundStyle(.clear).nudgeGlass(.sheet, in: shape)
                }
        }
    }
}

/// The sheet's detents: its content's own height and full height, or full height only. Until the content has been
/// measured, half height.
private struct SheetHeight<Sheet: View>: View {
    let height: NudgeSheetHeight
    let sheet: Sheet
    @State private var content: CGFloat = 0
    /// Swiped up to full height: it stays there, whatever its content does.
    @State private var expanded = false

    var body: some View {
        sheet
            .environment(\.nudgeSheetFit, height == .fit ? $content : nil)
            .environment(\.nudgeSheetExpanded, height == .fit ? $expanded : nil)
            // The choice follows the offered heights in the same update, so it's never one the sheet doesn't offer.
            .presentationDetents(
                [fitted, .large],
                selection: Binding {
                    expanded ? .large : fitted
                } set: {
                    expanded = $0 == .large && fitted != .large
                })
    }

    private var fitted: PresentationDetent {
        switch height {
        case .full: .large
        case .fit: content > 0 ? .height(content) : .medium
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
                NudgeButton("Done · Just you", systemImage: "checkmark") {}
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
