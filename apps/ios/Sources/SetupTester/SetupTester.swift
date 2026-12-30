#if NUDGE_TEST_ERROR_BUTTON
    import NudgeUI
    import SwiftUI

    /// The setups to try, side by side with the one in the app now. Launched with -setups (add -look modern -step 1 to
    /// open one there).
    struct SetupTester: View {
        private enum Trying: Identifiable {
            case now
            case look(TrialLook)
            var id: String { if case .look(let look) = self { look.id } else { "now" } }
        }

        @State private var trying: Trying?

        var body: some View {
            if let look = TrialLook(rawValue: UserDefaults.standard.string(forKey: "look") ?? "") {
                SetupTrial(look: look, at: Self.launchStep) {}
            } else {
                list
            }
        }

        private static var launchStep: TrialStep? {
            UserDefaults.standard.object(forKey: "step").flatMap { _ in
                TrialStep(rawValue: UserDefaults.standard.integer(forKey: "step"))
            }
        }

        private var list: some View {
            ZStack {
                NudgeSky()
                ScrollView {
                    VStack(alignment: .leading, spacing: NudgeSpace.m) {
                        Text("Try a setup").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                        Text("Nothing you do here is saved or sent.").font(NudgeFont.reply)
                            .foregroundStyle(NudgeColor.inkSoft).padding(.bottom, NudgeSpace.m)
                        ForEach(TrialLook.allCases) { look in
                            TrialRow(title: look.title, detail: look.detail, end: .arrow) { trying = .look(look) }
                        }
                        TrialRow(title: "The one in the app now", end: .arrow) { trying = .now }
                    }
                    .padding(NudgeSpace.xxl)
                }
            }
            .fullScreenCover(item: $trying) { trying in
                if case .look(let look) = trying {
                    SetupTrial(look: look) { self.trying = nil }
                } else {
                    SetupReplay { self.trying = nil }
                }
            }
        }
    }
#endif
