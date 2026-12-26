import SwiftUI

/// The colours, type and glass on one page, for review and for the debug-build gallery (spec Q28). Spacing, radii and
/// motion are numbers in code (Tokens/Layout.swift); the components show them in use.
public struct TokensGallery: View {
    public init() {}

    private let colors: [(String, Color)] = [
        ("background", NudgeColor.background), ("backgroundDeep", NudgeColor.backgroundDeep),
        ("softPage", NudgeColor.softPage), ("skyWash", NudgeColor.skyWash),
        ("cardEdge", NudgeColor.cardEdge),
        ("paper", NudgeColor.paper), ("ink", NudgeColor.ink),
        ("inkSoft", NudgeColor.inkSoft), ("quiet", NudgeColor.quiet), ("line", NudgeColor.line),
        ("maroon", NudgeColor.maroon), ("maroonFill", NudgeColor.maroonFill), ("blue", NudgeColor.blue),
        ("blueText", NudgeColor.blueText),
        ("drifting", NudgeColor.drifting),
        ("sage", NudgeColor.sage), ("gold", NudgeColor.gold), ("coral", NudgeColor.coral), ("night", NudgeColor.night),
        ("nightDeep", NudgeColor.nightDeep), ("nightRim", NudgeColor.nightRim), ("nightCount", NudgeColor.nightCount),
        ("settingsCard", NudgeColor.settingsCard),
        ("settingsCardEdge", NudgeColor.settingsCardEdge), ("settingsDivider", NudgeColor.settingsDivider),
        ("answer", NudgeColor.answer), ("choiceTrack", NudgeColor.choiceTrack), ("choiceThumb", NudgeColor.choiceThumb),
        ("danger", NudgeColor.danger), ("dangerFill", NudgeColor.dangerFill),
        ("toast", NudgeColor.toast), ("goldLight", NudgeColor.goldLight), ("goldInk", NudgeColor.goldInk),
    ]

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
                Text("Tue, Nov 24").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                Text("Tokens").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)

                section("Glass") {
                    HStack(spacing: NudgeSpace.l) {
                        Circle().frame(width: 120, height: 120).foregroundStyle(.clear)
                            .nudgeGlass(.bubble, in: Circle())
                        VStack(spacing: NudgeSpace.m) {
                            Text("41").font(NudgeFont.chip).foregroundStyle(NudgeColor.ink)
                                .padding(.horizontal, NudgeSpace.m).frame(minHeight: 42)
                                .nudgeGlass(.chip, in: Capsule())
                            Text("Sheet").font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
                                .frame(minWidth: 140, minHeight: 70)
                                .nudgeGlass(.sheet, in: RoundedRectangle(cornerRadius: NudgeRadius.sheet))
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
                        Text("Who do you want to keep up with?").font(NudgeFont.heading)
                        Text("Basketball at the park").font(NudgeFont.bubbleTitleStandard)
                        Text("Promise · Noah · Sat 28").eyebrow(.bubble).foregroundStyle(NudgeColor.maroon)
                        Text("by Sat 28").font(NudgeFont.textStrong)
                        Text("Saturday morning. Bring the car.").font(NudgeFont.text)
                        Text("2 reminders today").font(NudgeFont.label)
                        Text("Change").font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                        Text("Delete account").font(NudgeFont.settingsTitle)
                        Text("Everything goes. Asks you first.").font(NudgeFont.settingsSubtitle)
                        Text("8 PM · 6 PM").font(NudgeFont.settingsValue)
                        Text("Pick up Sam's jersey · Gym at 6 PM").font(NudgeFont.caption).foregroundStyle(
                            NudgeColor.inkSoft)
                        Text("Already showed up").font(NudgeFont.button)
                        Text("Friends").font(NudgeFont.tab)
                    }
                    .foregroundStyle(NudgeColor.ink)
                }

            }
            .padding(NudgeSpace.page)
        }
        .nudgeSky()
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
