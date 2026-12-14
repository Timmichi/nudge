import NudgeUI
import SwiftUI

/// The dice on a rhythm nudge's What (frames `Sheet/rhythm-nudge`, its reroll menu and "Make it a…"; board 4's blue,
/// decided 2026-12-12): the rolls left, and a menu of the six ways to roll. At the day's limit or with none left it
/// doesn't open; it says why instead.
struct NudgeDice: View {
    /// The friend's name, for the menu's words.
    let name: String
    let left: Int
    /// At the daily limit (Today's `rerollsPaused`): "More rerolls at 3 AM".
    let paused: Bool
    let rolling: Bool
    /// Sends again a roll whose answer was lost (`TodayStore.pendingRoll`); nil when there's none.
    let resend: (() -> Void)?
    let roll: (NudgeCalls.Reroll) -> Void
    let refused: (String) -> Void
    /// At the day's limit: whether it still holds, read again (it lifts at 3 AM).
    let stillPaused: () async -> Bool

    @State private var telling = false
    @State private var told = ""

    var body: some View {
        Group {
            if paused || left == 0 {
                Button {
                    // A roll whose answer was lost may have used the last one, or today's last: the server answers
                    // its action id before counting, so it's sent again rather than refused here.
                    if let resend { return resend() }
                    guard left > 0 else { return refused(TodayStore.rerollWhy("no_rerolls_left")) }
                    // Past 3 AM the board reads unpaused and the menu opens on the next tap.
                    Task { if await stillPaused() { refused(TodayStore.rerollWhy("daily_limit")) } }
                } label: {
                    chip
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    way("Something like this", "Same kind, something new", "arrow.triangle.2.circlepath", .likeThis)
                    way("From what I know", "Uses your catch-ups with \(name)", "brain", .whatNudgeKnows)
                    way("Surprise me", "Anything at all", "sparkles", .surprise)
                    way("A challenge", "A bit outside the usual", "flag", .challenge)
                    Menu {
                        ForEach(CountsAs.allCases, id: \.self) { kind in
                            Button(kind.title, systemImage: kind.systemImage) { roll(.makeIt(kind)) }
                        }
                    } label: {
                        Text("Make it a…")
                        Text("Pick how: text, call, meet up…")
                        Image(systemName: "square.on.circle")
                    }
                    Button {
                        told = ""
                        telling = true
                    } label: {
                        Text("Tell Nudge what you want…")
                        Text("Type or say it")
                        Image(systemName: "mic")
                    }
                } label: {
                    chip
                }
            }
        }
        // Both the menu and the resend: a second roll while one is on its way could unlock the words too soon.
        .disabled(rolling)
        .alert("Tell Nudge what you want", isPresented: $telling) {
            TextField("A walk this weekend", text: $told)
            Button("Reroll") { roll(.tell(told)) }
                .disabled(told.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A new idea for \(name), from your words.")
        }
    }

    private func way(_ title: String, _ line: String, _ icon: String, _ how: NudgeCalls.Reroll) -> some View {
        Button {
            roll(how)
        } label: {
            // A title, a line under it, and an icon: how a menu shows a subtitle.
            Text(title)
            Text(line)
            Image(systemName: icon)
        }
    }

    /// "⚄ New idea · 3" on the nudge blue, the count in a lighter weight than the words: tap to roll. The words say what the dice
    /// do, so they're noticed (Tim, 2026-12-14).
    private var chip: some View {
        HStack(spacing: NudgeSpace.xs) {
            if rolling {
                ProgressView().controlSize(.mini).tint(NudgeColor.blueText)
            } else {
                Image(systemName: "dice")
            }
            Text("New idea")
            // Quieter by weight, not by colour, so it stays as readable as the words.
            Text(paused ? "· 3 AM" : "· \(left)").font(NudgeFont.link)
        }
        .lineLimit(1).fixedSize()
        .font(NudgeFont.label).foregroundStyle(NudgeColor.blueText)
        .padding(.horizontal, NudgeSpace.m)
        .frame(minHeight: 32)
        .background(NudgeColor.blue.opacity(0.12), in: Capsule())
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(paused ? "New idea, more at 3 AM" : "New idea, \(left) left")
    }
}
