import SwiftUI

/// Every component in its states, for review and for the debug-build gallery (spec Q28).
public struct ComponentsGallery: View {
    @State private var sheetShown: Bool

    /// - Parameter showSheet: open the sample sheet straight away (for screenshots).
    public init(showSheet: Bool = false) { _sheetShown = State(initialValue: showSheet) }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                Text("Components").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                Text("Bubble").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                bubbles
                Text("Button").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                NudgeButton("Already showed up", systemImage: "checkmark") {}
                HStack(spacing: NudgeSpace.s) {
                    NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {}
                    NudgeButton("Call it off", systemImage: "xmark", kind: .outlined) {}
                }
                NudgeButton("Keep it as it was", kind: .soft) {}
                NudgeButton("Make it a reminder instead", kind: .quiet) {}
                NudgeButton("Saving", isLoading: true) {}
                NudgeButton("Not available", kind: .main) {}.disabled(true)
                Text("Sheet").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                NudgeButton("Open the sample sheet", kind: .outlined) { sheetShown = true }
            }
            .padding(NudgeSpace.page)
        }
        .background(NudgeColor.sky.ignoresSafeArea())
        .nudgeSheet(isPresented: $sheetShown) {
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
}

extension ComponentsGallery {
    /// Each kind of bubble at the sizes Today uses, and one with no face.
    fileprivate var bubbles: some View {
        let sample: [(Bubble, CGFloat)] = [
            (
                Bubble(
                    id: "p", kind: .promise, eyebrow: "Promise", title: "Basketball with Sam", stars: 40,
                    face: SampleFace.named("sam")), 168
            ),
            (
                Bubble(
                    id: "j", kind: .justInTime, eyebrow: "Nudge · offer day", title: "Ask Priya how the offer went",
                    stars: 5, face: SampleFace.named("priya")), 124
            ),
            (
                Bubble(
                    id: "r", kind: .rhythm, eyebrow: "Rhythm · due Fri", title: "Ask about his new job",
                    subline: "This, or any catch-up by Fri", stars: 5, face: SampleFace.named("leo")), 136
            ),
            (
                Bubble(
                    id: "b", kind: .birthday, eyebrow: "Birthday · today", title: "Wish Mom a happy birthday",
                    stars: 5, face: SampleFace.named("mom")), 136
            ),
            (Bubble(id: "g", kind: .justInTime, eyebrow: "Nudge", title: "Text Ben", stars: 5, face: nil), 124),
        ]
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: NudgeSpace.l)], spacing: 40) {
            ForEach(sample, id: \.0.id) { bubble, diameter in
                BubbleView(bubble, diameter: diameter).frame(width: 180, height: 190)
            }
        }
    }
}

#Preview("Light") { ComponentsGallery() }
#Preview("Dark") { ComponentsGallery().preferredColorScheme(.dark) }
