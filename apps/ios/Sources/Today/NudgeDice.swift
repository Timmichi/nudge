import NudgeUI
import SwiftUI

/// "Try another idea" beside a due friend's suggestion (specs/008-stars-streak; board "Tap the due bubble"): a menu of the
/// six ways to roll. At the day's limit or with none left it doesn't open; it says why instead.
struct NudgeDice: View {
    /// The friend's name, for the menu's words.
    let name: String
    let left: Int
    /// At the daily limit (Today's `rerollsPaused`): "More ideas at 3 AM".
    let paused: Bool
    let rolling: Bool
    /// Sends again a roll whose answer was lost (`TodayStore.pendingRoll`); nil when there's none.
    let resend: (() -> Void)?
    let roll: (NudgeCalls.Reroll) -> Void
    let refused: (String) -> Void
    /// At the day's limit: whether it still holds, read again (it lifts at 3 AM).
    let stillPaused: () async -> Bool

    @Environment(\.waysToCatchUp) private var ways
    @State private var telling = false
    @State private var told = ""

    var body: some View {
        Group {
            if paused || left == 0 {
                Button {
                    // A roll whose answer was lost may have used the last one, or today's last: the server answers
                    // its action id before counting, so it's sent again rather than refused here.
                    if let resend { return resend() }
                    guard left > 0 else { return refused(TodayStore.rerollWhy("no_rerolls_left", for: name)) }
                    // Past 3 AM the board reads unpaused and the menu opens on the next tap.
                    Task { if await stillPaused() { refused(TodayStore.rerollWhy("daily_limit", for: name)) } }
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
                        ForEach(ways, id: \.self) { kind in
                            Button {
                                roll(.makeIt(kind))
                            } label: {
                                Label {
                                    Text(kind.title)
                                } icon: {
                                    Image(symbol: kind.systemImage)
                                }
                            }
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
            Button("Try another idea") { roll(.tell(told)) }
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

    /// "Try another idea" with the dice: tap to roll. VoiceOver also says how many are left.
    private var chip: some View {
        AnotherIdeaLabel(rolling: rolling)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(paused ? "Try another idea, more at 3 AM" : "Try another idea, \(left) left")
    }
}
