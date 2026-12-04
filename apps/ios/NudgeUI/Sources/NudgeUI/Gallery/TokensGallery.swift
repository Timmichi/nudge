import SwiftUI

/// Every token on one page, for review and for the debug-build gallery (spec Q28).
public struct TokensGallery: View {
    public init() {}

    private let colors: [(String, Color)] = [
        ("background", NudgeColor.background), ("paper", NudgeColor.paper), ("ink", NudgeColor.ink),
        ("inkSoft", NudgeColor.inkSoft), ("quiet", NudgeColor.quiet), ("line", NudgeColor.line),
        ("maroon", NudgeColor.maroon), ("blue", NudgeColor.blue), ("blueText", NudgeColor.blueText),
        ("sage", NudgeColor.sage), ("gold", NudgeColor.gold), ("coral", NudgeColor.coral),
    ]

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
                Text("Tue, Nov 24").eyebrow(.page).foregroundStyle(NudgeColor.blueText)
                Text("Tokens").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)

                section("Glass") {
                    HStack(spacing: NudgeSpace.l) {
                        Circle().frame(width: 120, height: 120).foregroundStyle(.clear)
                            .nudgeGlass(.bubble, in: Circle())
                        VStack(spacing: NudgeSpace.m) {
                            Text("41").font(NudgeFont.chip).foregroundStyle(NudgeColor.ink)
                                .padding(.horizontal, NudgeSpace.m).frame(height: 42)
                                .nudgeGlass(.chip, in: Capsule())
                            Text("Sheet").font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
                                .frame(width: 140, height: 70)
                                .nudgeGlass(.sheet, in: RoundedRectangle(cornerRadius: 28))
                        }
                    }
                }
                section("Colours") {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 100), spacing: NudgeSpace.m)], spacing: NudgeSpace.m
                    ) {
                        ForEach(colors, id: \.0) { name, color in
                            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                                RoundedRectangle(cornerRadius: NudgeRadius.small).fill(color).frame(height: 44)
                                    .overlay(RoundedRectangle(cornerRadius: NudgeRadius.small).stroke(NudgeColor.line))
                                Text(name).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                            }
                        }
                    }
                }

                section("Type") {
                    VStack(alignment: .leading, spacing: NudgeSpace.s) {
                        Text("Today").font(NudgeFont.pageTitle)
                        Text("Basketball with Sam").font(NudgeFont.bubbleTitleStandard)
                        Text("Promise · Noah · Sat 28").eyebrow(.bubble).foregroundStyle(NudgeColor.maroon)
                        Text("by Sat 28").font(NudgeFont.textStrong)
                        Text("Saturday morning. Bring the car.").font(NudgeFont.text)
                        Text("2 reminders today").font(NudgeFont.label)
                        Text("Pick up Sam's jersey · Gym at 6 PM").font(NudgeFont.caption).foregroundStyle(
                            NudgeColor.inkSoft)
                        Text("Already showed up").font(NudgeFont.button)
                    }
                    .foregroundStyle(NudgeColor.ink)
                }

            }
            .padding(NudgeSpace.page)
        }
        .background(NudgeColor.sky.ignoresSafeArea())
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            Text(title).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
            content()
        }
    }
}

#Preview("Light") { TokensGallery() }
#Preview("Dark") { TokensGallery().preferredColorScheme(.dark) }
