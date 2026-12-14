import SwiftUI

// MARK: A rhythm nudge's sheet (tap the bubble): What in full, with "More ideas" on its label line (no dice, no count)
// and the "Ask Nudge" pill under it (F9), which opens the chat.

struct NudgeSheet: View {
    let bubble: Bubble
    @Binding var farAway: Set<String>
    @Binding var asks: NudgeAsks
    let onSave: (String, CatchUpKind) -> Void
    @Environment(Tuning.self) private var t
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var kind = CatchUpKind.call
    @State private var showIdeas = false
    @State private var showChat = false
    /// The picker's "Ask Nudge" row: the chat opens once the picker has closed.
    @State private var chatNext = false
    /// Picked in the picker, or used in the chat: it lands on What once that has closed, so you see the words change.
    @State private var picked: Suggestion?
    @State private var picks = 0

    private var due: String { Week.short3[bubble.rhythmDue ?? bubble.day] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("RHYTHM NUDGE · \(bubble.who.uppercased()) · DUE \(due.uppercased())")
                    .font(.system(size: 12, weight: .bold)).kerning(1.2)
                    .foregroundStyle(Palette.label)
                    .padding(.top, 26)
                what
                VStack(alignment: .leading, spacing: 4) {
                    smallLabel("DETAILS")
                    Text("He started at Figma on Monday. Ask what his team is like.")
                        .font(.system(size: 16)).foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .pageCard()
                rhythm
                row("calendar", "Due \(due), from your rhythm", "Fixed")
                row("mappin.and.ellipse", "Add a place", "Optional")
                countsAs
                Button { dismiss(); onSave(title, kind) } label: {
                    Label("Save", systemImage: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .foregroundStyle(.white)
                        .background(Capsule().fill(Palette.maroon))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                Button("Cancel, keep it as it was") { dismiss() }
                    .font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.inkSoft)
                    .frame(maxWidth: .infinity).frame(height: 40)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .sheet(isPresented: $showChat, onDismiss: land) {
                NudgeIdeasChat(bubble: bubble, title: title, kind: kind, farAway: farAway.contains(bubble.friend),
                               asks: $asks) { s in picked = s }
                    .sheetLook(t.sheetLook)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear {
            title = bubble.title
            kind = bubble.counts ?? .call
        }
        .sensoryFeedback(.selection, trigger: picks)
        .sheet(isPresented: $showIdeas, onDismiss: land) {
            SuggestionPicker(who: bubble.who, friend: bubble.friend, farAway: $farAway, onPick: { s in
                picked = s
                picks += 1
            }, onAsk: {
                chatNext = true
                showIdeas = false
            })
            .sheetLook(t.sheetLook)
        }
        .presentationDetents([.height(720), .large])
        .presentationDragIndicator(.visible)
    }

    /// What, always in full (it wraps as far as it needs); the label line carries "More ideas".
    private var what: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                smallLabel("WHAT")
                Spacer()
                Button { showIdeas = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "die.face.5").font(.system(size: 13, weight: .semibold))
                        Text("More ideas").font(.system(size: 14, weight: .semibold))
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .heavy))
                    }
                    .foregroundStyle(Palette.nudgeBlue)
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            // The old words and the new overlap while they swap, so the card only grows or shrinks once.
            ZStack(alignment: .topLeading) {
                Text(title)
                    .font(.system(size: 17, weight: .medium)).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(title)
                    .transition(reduceMotion ? .opacity : .push(from: .bottom))
            }
            .clipped()
            askNudge.padding(.top, 8)
        }
        .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 12)
        .pageCard()
    }

    /// F9's pill: every card has one. Here it asks Nudge for other ideas, in a chat.
    private var askNudge: some View {
        Button { showChat = true } label: {
            HStack(spacing: 6) {
                NudgeMark(size: 13)
                Text("Ask Nudge").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, 12).frame(height: 32)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .chromeGlass(Capsule(), onWhite: true)
    }

    private var rhythm: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("YOUR RHYTHM", systemImage: "arrow.trianglehead.2.clockwise")
                .font(.system(size: 12, weight: .bold)).kerning(1)
                .foregroundStyle(Palette.label)
            Text("Every 2 weeks with \(bubble.who). Last caught up Nov 13, so he's due \(due). Any catch-up with \(bubble.who) by \(due) keeps it.")
                .font(.system(size: 14)).foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(Palette.softBlue))
    }

    private func row(_ icon: String, _ title: String, _ note: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
            Spacer()
            Text(note).font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.maroon)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .heavy)).foregroundStyle(Palette.inkSoft)
        }
        .padding(.horizontal, 14).frame(height: 50)
        .pageCard()
    }

    /// Follows the picked idea's kind; can be changed by hand too.
    private var countsAs: some View {
        HStack(spacing: 6) {
            Image(systemName: "link").font(.system(size: 12, weight: .semibold))
            Text("Counts as").font(.system(size: 14))
            Menu {
                Picker("Counts as", selection: Binding(get: { kind }, set: { k in
                    withAnimation(chromeAnimation(reduceMotion)) { kind = k }
                })) {
                    ForEach(CatchUpKind.allCases) { k in Label(k.title, systemImage: k.icon).tag(k) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(kind.title).font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.ink)
                        .contentTransition(.interpolate)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold))
                }
            }
            Text("· \(kind.stars)").font(.system(size: 14, weight: .semibold)).contentTransition(.numericText())
            Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Palette.gold)
        }
        .foregroundStyle(Palette.inkSoft)
        .padding(.leading, 4)
    }

    private func smallLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5, weight: .bold)).kerning(1).foregroundStyle(Palette.label)
    }

    /// The picker has closed: the new words slide into What and Counts as follows.
    private func land() {
        if chatNext {
            chatNext = false
            showChat = true
        }
        guard let s = picked else { return }
        picked = nil
        withAnimation(chromeAnimation(reduceMotion)) {
            title = s.text
            kind = s.kind
        }
    }
}
