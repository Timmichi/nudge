import SwiftUI

/// The one sheet frame every sheet uses (decided 2026-11-28): frosted glass, the system grabber, rounded 44, and the
/// sheet's own content above a footer of buttons. Present it with `.nudgeSheet(isPresented:)`.
public struct NudgeSheet<Content: View, Footer: View>: View {
    let eyebrow: String?
    let content: Content
    let footer: Footer
    /// Where the fields end and the buttons start, on screen. The fields run under the buttons when they end lower:
    /// with the keyboard up, or a sheet longer than the screen.
    @State private var fieldsBottom: CGFloat = 0
    @State private var footerTop: CGFloat = .infinity

    /// - Parameters:
    ///   - eyebrow: the small line at the top ("PROMISE · NOAH · SAT 28"), in ink soft like every label.
    ///   - content: fields and rows.
    ///   - footer: one main button; or two side by side; or a main button and a quiet link under it.
    public init(eyebrow: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.eyebrow = eyebrow
        self.content = content()
        self.footer = footer()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                if let eyebrow {
                    Text(eyebrow).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, NudgeSpace.xl)
            .padding(.top, NudgeSpace.xxl)
            .onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .global).maxY
            } action: {
                fieldsBottom = $0
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        // The buttons stay at the bottom, above the keyboard when it's up, while the fields scroll above them. When
        // fields run under them, they get the sheet's own backing, so no words show through and no tap lands on a
        // field hidden behind them; scrolling brings every field up above them. With nothing under them, no backing,
        // so the sheet looks as it always has.
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: NudgeSpace.s) { footer }
                .padding(.horizontal, NudgeSpace.xl)
                .padding(.top, NudgeSpace.s)
                .padding(.bottom, NudgeSpace.xl)
                .onGeometryChange(for: CGFloat.self) {
                    $0.frame(in: .global).minY
                } action: {
                    footerTop = $0
                }
                .background { if fieldsBottom > footerTop + 1 { SheetFooterBacking() } }
        }
    }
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
    /// Presents `sheet` as Nudge's frosted, floating sheet. A sheet with a long list of answers opens at full height
    /// (`detents: [.large]`), so its buttons never sit over the answers.
    public func nudgeSheet<Sheet: View>(
        isPresented: Binding<Bool>, detents: Set<PresentationDetent> = [.medium, .large],
        @ViewBuilder sheet: @escaping () -> Sheet
    ) -> some View {
        self.sheet(isPresented: isPresented) {
            sheet()
                .presentationDetents(detents)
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

#Preview("Sheet") {
    @Previewable @State var shown = true
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown) {
            NudgeSheet(eyebrow: "Promise · Noah · Sat 28") {
                NudgeField("What") { Text("Help Noah move") }
                NudgeField("Details") { Text("Saturday morning. Bring the car and the big boxes.") }
            } footer: {
                NudgeButton("Already showed up", systemImage: "checkmark") {}
                HStack(spacing: NudgeSpace.s) {
                    NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {}
                    NudgeButton("Call it off", systemImage: "xmark", kind: .outlined) {}
                }
                NudgeButton("Make it a reminder instead", kind: .quiet) {}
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
