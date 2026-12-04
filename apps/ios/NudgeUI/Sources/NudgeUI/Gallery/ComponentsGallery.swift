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

#Preview("Light") { ComponentsGallery() }
#Preview("Dark") { ComponentsGallery().preferredColorScheme(.dark) }
