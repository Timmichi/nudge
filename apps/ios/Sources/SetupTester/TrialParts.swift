#if NUDGE_TEST_ERROR_BUTTON
    import NudgeUI
    import SwiftUI

    /// One answer: a white card with a check, a picture or an arrow.
    struct TrialRow: View {
        enum End {
            case check(Bool)
            case arrow
        }

        var icon: String?
        let title: String
        var detail: String?
        let end: End
        let action: () -> Void

        private var isPicked: Bool { if case .check(true) = end { true } else { false } }

        var body: some View {
            Button(action: action) {
                HStack(spacing: NudgeSpace.m) {
                    if let icon { Image(systemName: icon).foregroundStyle(NudgeColor.inkSoft).frame(width: 26) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.ink)
                        if let detail { Text(detail).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    switch end {
                    case .check(let isOn):
                        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isOn ? NudgeColor.maroonFill : NudgeColor.quiet)
                            .contentTransition(.symbolEffect(.replace))
                    case .arrow: Image(systemName: "chevron.right").font(.footnote).foregroundStyle(NudgeColor.inkSoft)
                    }
                }
                .padding(.horizontal, NudgeSpace.l)
                .frame(minHeight: 54)
                .padding(.vertical, detail == nil ? 0 : NudgeSpace.xs)
                .background(NudgeColor.paper, in: .rect(cornerRadius: NudgeRadius.row))
                .overlay {
                    RoundedRectangle(cornerRadius: NudgeRadius.row)
                        .strokeBorder(
                            isPicked ? NudgeColor.maroonFill : NudgeColor.cardEdge, lineWidth: isPicked ? 1.5 : 1)
                }
                .shadow(color: NudgeColor.cardShadow, radius: 10, y: 4)
            }
            .buttonStyle(Pressed())
            .accessibilityAddTraits(isPicked ? .isSelected : [])
        }
    }

    private struct Pressed: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
        }
    }

    /// Comes up into place, a moment after the one before it.
    struct Arrives: ViewModifier {
        let order: Int
        @State private var isHere = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func body(content: Content) -> some View {
            content
                .opacity(isHere ? 1 : 0)
                .offset(y: isHere || reduceMotion ? 0 : 18)
                .onAppear {
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.85).delay(0.12 + Double(order) * 0.05)) {
                        isHere = true
                    }
                }
        }
    }

    extension View {
        func arrives(_ order: Int) -> some View { modifier(Arrives(order: order)) }
    }

    /// A box that grows down as you write, so you always see what you wrote.
    struct TrialBox: View {
        let prompt: String
        @Binding var text: String
        var isName = false

        var body: some View {
            TextField(prompt, text: $text, axis: isName ? .horizontal : .vertical)
                .lineLimit(isName ? 1...1 : 1...5)
                .textInputAutocapitalization(isName ? .words : .sentences)
                .autocorrectionDisabled(isName)
                .font(NudgeFont.reply)
                .foregroundStyle(NudgeColor.ink)
                .padding(NudgeSpace.l)
                .background(NudgeColor.paper, in: .rect(cornerRadius: NudgeRadius.row))
                .overlay { RoundedRectangle(cornerRadius: NudgeRadius.row).strokeBorder(NudgeColor.cardEdge) }
        }
    }
#endif
