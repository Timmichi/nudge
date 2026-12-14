import SwiftUI

// MARK: Typing as a chat: the "Tell Nudge…" pill grows into a near-full-height sheet (the same piece of glass), with
// the input card docked on the keyboard. Swipe the sheet down and it folds back into the pill.

struct NudgeChat: View {
    let glass: Namespace.ID
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var drag: CGFloat = 0
    @State private var showMake = false
    @State private var fullBottom: CGFloat = 0
    @State private var safeBottom: CGFloat = 0
    /// The keyboard's height (or the home indicator's), under the sheet.
    private var bottomInset: CGFloat { max(fullBottom - safeBottom, 0) }

    private var sheetShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 34, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 34)
    }

    var body: some View {
        VStack(spacing: 0) {
            top
            Spacer(minLength: 0)
            if chrome.draft.isEmpty {
                Text("Tell Nudge about a plan, a friend or a reminder")
                    .font(.system(size: 16)).foregroundStyle(Palette.inkSoft)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
            if showMake {
                HStack(spacing: 8) {
                    chip("Promise") { fold(); chrome.newPromiseSoon() }
                    chip("Reminder") { fold(); chrome.newReminderSoon() }
                    Spacer()
                }
                .padding(.bottom, 8)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            card
        }
        .padding(.horizontal, 14)
        // The sheet runs down under the keyboard to the screen's edge; its content stays above the keyboard.
        .padding(.bottom, 8 + bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The sheet itself is the pill's glass, grown. (Its content has to be on this glass: glass on a separate
        // view in the same container is drawn over it.)
        .chromeGlass(sheetShape, onWhite: false, frost: chrome.frost, interactive: false)
        .glassEffectID("entry", in: glass)
        // How far the sheet runs below the safe area (the keyboard, or the home indicator): the content pads by that.
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { fullBottom = $0 }
        .ignoresSafeArea(.all, edges: .bottom)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { safeBottom = $0 }
        .padding(.top, 6)
        .offset(y: max(drag, 0))
        .animation(chromeAnimation(reduceMotion), value: showMake)
        .animation(.easeOut(duration: 0.2), value: chrome.draft.isEmpty)
        .onAppear { focused = chrome.input == .typing }
        .onChange(of: chrome.input) { _, mode in focused = mode == .typing }
    }

    // A grabber, then history on the left, Nudge in the middle, a new chat on the right. Drag down here to fold.
    private var top: some View {
        VStack(spacing: 8) {
            Capsule().fill(Palette.inkSoft.opacity(0.35)).frame(width: 36, height: 5)
                .padding(.top, 8)
            HStack {
                circle("clock", label: "History") {}
                Spacer()
                HStack(spacing: 8) {
                    NudgeMark(size: 16)
                    Text("Nudge").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
                }
                .padding(.horizontal, 18).frame(height: 44)
                .solidControl(Capsule())
                Spacer()
                circle("square.and.pencil", label: "New chat") { chrome.draft = "" }
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 6)
            .onChanged { drag = $0.translation.height }
            .onEnded { v in
                if v.translation.height > 90 || v.predictedEndTranslation.height > 220 {
                    fold()
                } else {
                    withAnimation(chromeAnimation(reduceMotion)) { drag = 0 }
                }
            })
    }

    /// The field on top, growing; under it + (make a promise or a reminder by hand) and the mic or send.
    private var card: some View {
        @Bindable var chrome = chrome
        return VStack(alignment: .leading, spacing: 6) {
            if chrome.input == .voice {
                HStack(spacing: 8) {
                    ListeningBars(still: reduceMotion)
                    Text("Listening…").font(.system(size: 17)).foregroundStyle(Palette.inkSoft)
                }
                .frame(minHeight: 30)
            } else {
                TextField("Tell Nudge…", text: $chrome.draft, axis: .vertical)
                    .font(.system(size: 17))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1...6)
                    .focused($focused)
                    .frame(minHeight: 30)
            }
            HStack {
                Button { showMake.toggle() } label: {
                    Image(systemName: "plus").font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .rotationEffect(.degrees(showMake ? 45 : 0))
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showMake ? "Close" : "Make a promise or a reminder")
                Spacer()
                SendButton(mode: chrome.input ?? .typing, onClose: fold)
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
        .solidControl(RoundedRectangle(cornerRadius: 24))
    }

    private func circle(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .solidControl(Circle())
        .accessibilityLabel(label)
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                Text(title).font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14).frame(height: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .solidControl(Capsule())
        .accessibilityLabel("New \(title.lowercased())")
    }

    private func fold() {
        focused = false
        withAnimation(chromeAnimation(reduceMotion)) {
            chrome.input = nil
            chrome.draft = ""
            drag = 0
            showMake = false
        }
    }
}

extension View {
    /// Controls inside the chat sheet: white with a grey rim and a soft shadow (glass on glass would melt together).
    func solidControl<S: Shape>(_ shape: S) -> some View {
        background(shape.fill(.white.opacity(0.92)))
            .overlay(shape.stroke(Color.black.opacity(0.08), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
    }
}
