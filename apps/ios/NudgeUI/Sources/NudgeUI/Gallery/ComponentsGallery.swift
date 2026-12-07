import SwiftUI

/// Every component in its states, for review and for the debug-build gallery (spec Q28).
public struct ComponentsGallery: View {
    @State private var sheetShown: Bool
    @State private var sampleChoice = 0
    @State private var sampleSearch = ""
    @State private var sampleRhythm = 14

    /// - Parameter showSheet: open the sample sheet straight away (for screenshots).
    public init(showSheet: Bool = false) { _sheetShown = State(initialValue: showSheet) }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                Text("Components").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                Text("Today's parts").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                todayParts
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
                NudgeButton("Delete account", systemImage: "trash", kind: .danger) {}
                Text("Settings groups").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                SettingsGroup {
                    SettingsRow("Your look", value: "3") {}
                    SettingsRow("Celebration", value: "Jump") {}
                }
                SettingsGroup("Look") {
                    SettingsChoiceRow(
                        "Appearance", subtitle: "Dark is Obsidian. Changes right away.",
                        options: [(0, "System"), (1, "Light"), (2, "Dark")], selection: $sampleChoice)
                }
                SettingsGroup {
                    SettingsRow("Sign out", style: .signOut) {}
                    SettingsRow("Delete account", subtitle: "Everything goes. Asks you first.", style: .danger) {}
                }
                Text("Friends").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                friendParts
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
    /// Header, day strip, reminders tray, action bar and tab bar.
    fileprivate var todayParts: some View {
        let face: (String) -> StripFace = { StripFace(name: $0) }
        return VStack(spacing: NudgeSpace.l) {
            TodayHeader(date: "Tue, Nov 24", streak: 41, stars: 45).padding(.horizontal, -NudgeSpace.page)
            DayStrip(
                todayFaces: [
                    StripFace(name: "Sam", count: 2), face("Noah"), face("Priya Shah"), face("Leo"),
                    StripFace(name: "Mom", photo: SampleFace.named("mom")),
                ], done: 0, total: 6,
                days: [
                    StripDay(id: "wed", name: "Wed", faces: [face("Sam")]),
                    StripDay(id: "thu", name: "Thu", faces: [face("Priya Shah"), face("Mom")]),
                    StripDay(id: "fri", name: "Fri", faces: [face("Noah"), face("Leo"), face("Sam"), face("Ben")]),
                ]
            ).padding(.horizontal, -NudgeSpace.page)
            ReminderTray(title: "2 reminders today", detail: "Pick up Sam's jersey · Gym at 6 PM")
            ActionBar()
            TabBar(selection: .constant(.today))
        }
    }

    /// The Friends list's parts and the answers in its sheets.
    fileprivate var friendParts: some View {
        VStack(spacing: NudgeSpace.s) {
            SearchField("Search friends", text: $sampleSearch)
            HStack {
                FilterChip("Who needs you", selected: true) {}
                FilterChip("A to Z", selected: false) {}
                Spacer()
            }
            VStack(spacing: 0) {
                ListHeader("Needs you", count: 1, dot: true)
                FriendRow(name: "Noah", status: "Rhythm 9 days overdue", urgent: true, pips: 2)
                ListHeader("This week", count: 1)
                FriendRow(
                    name: "Priya", fullName: "Priya Shah", photo: Image("sample-face", bundle: .module),
                    status: "Rhythm due Fri", pips: 3)
                ListHeader("Everyone else")
                FriendRow(name: "Ben", fullName: "Ben Kim", status: "No rhythm", pips: 5)
            }
            PhotoSuggestion(firstName: "Ben", name: "Ben Kim") {}
            ChoiceCard("Close friends", subtitle: "About 15", selected: sampleRhythm == 14) { sampleRhythm = 14 }
            ChoiceCard("Good friends", subtitle: "About 50", selected: sampleRhythm == 30) { sampleRhythm = 30 }
            HStack {
                ChoicePill("Every 2 weeks", selected: sampleRhythm == 14) { sampleRhythm = 14 }
                ChoicePill("Every month", selected: sampleRhythm == 30) { sampleRhythm = 30 }
            }
        }
    }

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
