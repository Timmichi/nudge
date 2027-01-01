import SwiftUI

/// Every component in its states, for review and for the debug-build gallery (spec Q28).
public struct ComponentsGallery: View {
    @State private var sheetShown: Bool
    @State private var questionShown = false
    @State private var promiseShown = false
    @State private var consentShown = false
    @State private var sampleChoice = 0
    @State private var sampleSearch = ""
    @FocusState private var sampleSearchFocused: Bool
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
                TodayBubbleStates()
                TodayBubbleStates(.long)
                TodayBubbleStates(.longOptional)
                Text("Person chip").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                PersonChipStates()
                Text("What field").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                WhatFieldStates()
                Text("Toast").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ToastStates()
                Text("Tab tips").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                TabTipStates()
                Text("Finishing the check-in").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .padding(.top, NudgeSpace.l)
                FinishChipsStates()
                Text("Streak milestone").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                StreakMilestoneStates()
                Text("All clear").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                AllClearFilmStates()
                Text("Nudge, moving").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                NudgeFilmStates()
                Text("Setup story").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                StorySceneStates()
                StoryWordsStates()
                StorySpeechStates()
                StoryFormStates()
                Text("Flame going out, saved and out").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .padding(.top, NudgeSpace.l)
                FlameScreenStates()
                Text("Settle pill").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                SettlePill("3 to settle · closes 8:40 PM") {}
                Text("Morning check-in").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                CheckInAskStates(.opens)
                CheckInAskStates(.answered)
                CheckInAskStates(.away)
                CheckInAskStates(.long)
                Text("Catch up with a friend").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .padding(.top, NudgeSpace.l)
                CatchUpStates(.due)
                CatchUpStates(.earlier)
                CatchUpStates(.long)
                FlameNoteStates()
                Text("Text draft").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                TextDraftStates()
                Text("Streak and stars").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                StreakSheetStates()
                StreakSheetStates(.noStreak)
                StreakSheetStates(.threeReasons)
                StarsSheetStates()
                StarsPageStates()
                FlameStates(.pills)
                FlameStates(.menu)
                FlameStates(.paused)
                FlameStates(.lastDay)
                FlameStates(.out)
                FlameStates(.outForTwo)
                FlameStates(.outLongName)
                FlameStates(.outNobodyLate)
                Text("Welcome back").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                WelcomeBackStates()
                Text("Promise card").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                PromiseCardStates()
                Text("Title with buttons").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .padding(.top, NudgeSpace.l)
                TitleWithButtonsStates()
                Text("Make chips").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                MakeChipsStates()
                PromiseAskStates()
                AskingBubbleStates()
                Text("What Nudge knows").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                NudgeKnowsStates()
                NudgeKnowsFirstStates()
                FriendActionsStates()
                ForEach(FriendSkyStates.Which.allCases, id: \.self) { FriendSkyStates($0) }
                NudgeKnowsAllStates()
                Text("Notes list").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                NoteDayRowStates()
                Text("Notes as one list").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .padding(.top, NudgeSpace.l)
                NoteRowStates()
                NotePreviewStates()
                NoteExamplesStates()
                NewNoteButtonStates()
                WritingBarStates()
                Text("Note line").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                NoteLineStates { _ in }
                NoteLineWhoStates { _ in }
                WontUseMarkStates()
                Text("Can't reach Nudge").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                OfflineLineStates()
                Text("Nudge's mark").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                NudgeMarkStates()
                Text("Remind me").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                RemindMeStates()
                Text("Time of day").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                TimeOfDayStates()
                Text("Reminders tray").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ReminderTrayStates()
                Text("Reminder card").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ReminderCardStates()
                Text("Repeats row").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                RepeatsRowStates()
                Text("How it repeats").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                RepeatPickerStates()
                Text("When it ends").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                EndsCalendarStates()
                Text("Face picker").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                FacePickerStates()
                Text("Faces on a promise").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(
                    .top, NudgeSpace.l)
                FaceRowStates(.rows)
                FaceRowStates(.full)
                Text("Closest faces").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ClosestFacesStates(.four)
                ClosestFacesStates(.five)
                Text("Friend list on @").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                MentionListStates(.many)
                MentionListStates(.few)
                MentionListStates(.small)
                Text("Who else?").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                WhoElseCardStates()
                Text("Quick picks").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                QuickPicksStates()
                Text("Typed field row").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                TypedFieldRowStates()
                Text("Field group").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                FieldGroupStates()
                Text("Back on a page in a sheet").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .padding(.top, NudgeSpace.l)
                SheetBackStates()
                Text("Day picker").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                DayPickerStates()
                Text("Counts as").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                CountsAsChipsStates()
                WaysToCatchUpStates()
                Text("Coming up").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ComingUpRowsStates()
                ComingUpRemindersStates()
                RepeatingStates(.card)
                RepeatingStates(.long)
                RepeatingStates(.days)
                Text("Chat lines").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ChatLinesStates()
                Text("Reply text").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ReplyTextStates()
                Text("Chat replies").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ChatReplyStates()
                Text("Chat history").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ChatHistoryStates()
                Text("Chat ideas").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ChatIdeasStates()
                Text("Chat cards").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ChatCardsStates()
                Text("Talking with Nudge").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(
                    .top, NudgeSpace.l)
                ChatTalkStates()
                Text("Listening bar").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                ListeningBarStates()
                Text("Latest pill").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                LatestPillStates()
                Text("Editing a chat card").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .padding(.top, NudgeSpace.l)
                EditBarStates()
                Text("Picker tray").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                PickerTrayStates()
                WhoNoGuessStates()
                Text("Day and pings").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .padding(.top, NudgeSpace.l)
                ReminderDueFieldsStates()
                Text("Crisis screen").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                CrisisScreen {}.frame(height: 560)
                Text("Button").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                NudgeButton("Did it", systemImage: "checkmark") {}
                HStack(spacing: NudgeSpace.s) {
                    NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {}
                    NudgeButton("Call it off", systemImage: "xmark", kind: .setAside) {}
                }
                NudgeButton("Keep it as it was", kind: .soft) {}
                NudgeButton("Make it a reminder instead", kind: .quiet) {}
                NudgeButton("Jane cancelled", detail: "Costs nothing", person: .init(name: "Jane"), kind: .setAside) {}
                NudgeButton("Call it off", detail: "Puts out your flame", systemImage: "xmark", kind: .setAside) {}
                Text("A nudge's sheet").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                NudgeSheetActions()
                NudgeButton("Saving", isLoading: true) {}
                NudgeButton("Not available", kind: .main) {}.disabled(true)
                NudgeButton("Delete account", systemImage: "trash", kind: .danger) {}
                RepeatQuestionStates()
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
                SettingsSwitchStates()
                SettingsGroup {
                    SettingsRow("Sign out", style: .signOut) {}
                    SettingsRow("Delete account", subtitle: "Everything goes. Asks you first.", style: .danger) {}
                }
                Text("Friends").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                friendParts
                FriendTagStates()
                FriendNumbersStates()
                Text("Sheet").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.l)
                NudgeButton("Open the sample sheet", kind: .outlined) { sheetShown = true }
                NudgeButton("Open the sample question", kind: .outlined) { questionShown = true }
                RepeatQuestionOpeners()
                NudgeButton("Open the sample promise", kind: .outlined) { promiseShown = true }
                NudgeButton("Open the consent sheet", kind: .outlined) { consentShown = true }
            }
            .padding(NudgeSpace.page)
        }
        .nudgeSky()
        .nudgeSheet(isPresented: $sheetShown) {
            NudgeSheet(eyebrow: "Promise · Noah · Sat 28") {
                NudgeField("What") { Text("Help Noah move") }
                NudgeField("Details") { Text("Saturday morning. Bring the car and the big boxes.") }
            } footer: {
                NudgeButton("Did it", systemImage: "checkmark") {}
                HStack(spacing: NudgeSheetSpace.buttonGap) {
                    NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {}
                    NudgeButton("Call it off", systemImage: "xmark", kind: .setAside) {}
                }
                NudgeButton("Make it a reminder instead", kind: .quiet) {}
            }
        }
        .nudgeSheet(isPresented: $promiseShown) { PromiseSheetSample() }
        .nudgeSheet(isPresented: $consentShown) {
            AgentConsentSheet(allow: { consentShown = false }, notNow: { consentShown = false })
        }
        .nudgeSheet(isPresented: $questionShown) {
            NudgeSheet(
                eyebrow: "Plan a surprise picnic for two", eyebrowEnd: "with Jane · Today",
                title: "Call off this promise?",
                message: "It's today, so calling it off puts out your flame. If Jane cancelled, it doesn't."
            ) {
                NudgeButton("Keep the promise") {}
                NudgeButton("Jane cancelled", detail: "Costs nothing", person: .init(name: "Jane"), kind: .setAside) {}
                NudgeButton("Call it off", detail: "Puts out your flame", systemImage: "xmark", kind: .setAside) {}
            }
        }
    }
}

extension ComponentsGallery {
    /// Header, day strip, reminders tray, action bar and tab bar.
    fileprivate var todayParts: some View {
        let face: (String) -> StripFace = { StripFace(name: $0) }
        return VStack(spacing: NudgeSpace.l) {
            TodayHeader(streak: 41, stars: 45).padding(.horizontal, -NudgeSpace.page)
            StreakPillStates()
            // Another day, and within 100 of the week's limit, when the pill shows the week.
            TodayHeader(title: "Nov 25", streak: 41, stars: 1210, week: (770, 800))
                .padding(.horizontal, -NudgeSpace.page)
            DayStrip(
                date: "Tue, Nov 24",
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
            // On another day, with all of today answered: today's pill keeps "✓ 4 / 4" on one line.
            DayStrip(
                date: "Tue, Nov 24",
                todayFaces: [StripFace(name: "Jane", count: 2)], done: 4, total: 4,
                days: [
                    StripDay(id: "wed", name: "Wed", faces: []),
                    StripDay(id: "thu", name: "Thu", faces: [face("Jane")]),
                    StripDay(id: "fri", name: "Fri", faces: []),
                ], selected: 1
            ).padding(.horizontal, -NudgeSpace.page)
            ReminderTray(count: 2, add: {}, onClose: {}) {
                ReminderRow(
                    what: "Pick up Sam's jersey", due: "For today", ping: "Pings 6 PM", who: "Sam", person: .sam,
                    tick: {})
                ReminderRow(what: "Gym", due: "For today", ping: "Pings 7 PM", who: "Just me", person: nil, tick: {})
            }
            HStack(spacing: NudgeChrome.gap) {
                ActionBar()
                RemindersButton(left: 2) {}
            }
            ActionOrb {}
            TabBar(selection: .constant(.today))
            TabCircle(tab: .friends, onSoftPage: false) {}
        }
    }

    /// The Friends list's parts and the answers in its sheets.
    fileprivate var friendParts: some View {
        VStack(spacing: NudgeSpace.s) {
            SearchField("Search friends", text: $sampleSearch)
            HStack(spacing: NudgeChrome.gap) {
                Spacer()
                ActionOrb {}
                SearchButton {}
            }
            DockedSearchField("Search friends", text: $sampleSearch, focused: $sampleSearchFocused) {}
            HStack {
                FilterChip("Who needs you", selected: true) {}
                FilterChip("A to Z", selected: false) {}
                Spacer()
            }
            VStack(spacing: 0) {
                ListHeader("Needs you", count: 1, dot: true)
                FriendRow(name: "Noah", status: "Catch up, 9 days late", urgent: true, pips: 2)
                ListHeader("This week", count: 1)
                FriendRow(
                    name: "Priya", fullName: "Priya Shah", photo: Image("sample-face", bundle: .module),
                    status: "Catch up by Nov 27", pips: 3)
                ListHeader("Everyone else")
                FriendRow(name: "Ben", fullName: "Ben Kim", status: "No due day", pips: 5)
            }
            PhotoSuggestion(firstName: "Ben", name: "Ben Kim") {}
            ChoiceCard("Close friends", subtitle: "About 15", selected: sampleRhythm == 14) { sampleRhythm = 14 }
            ChoiceCard("Good friends", subtitle: "About 50", selected: sampleRhythm == 30) { sampleRhythm = 30 }
            HStack {
                ChoicePill("Every 2 weeks", selected: sampleRhythm == 14) { sampleRhythm = 14 }
                ChoicePill("Every month", selected: sampleRhythm == 30) { sampleRhythm = 30 }
            }
            HStack {
                ChoicePill("Yes", selected: false, check: true) {}
                ChoicePill("No", selected: true, check: true) {}
            }
            HStack(spacing: 6) {
                ChoicePill("Pick a new day", selected: false, size: .compact) {}
                ChoicePill("Skip", selected: true, size: .compact) {}
            }
            ResultLine("Next due Sat Dec 19")
            ResultLine("Monthly after your next catch-up", detail: "Still due Mon Dec 21")
            ResultLine("No due days for Noah", systemImage: "calendar.badge.minus")
            ResultLine("Due Mon Dec 21 · no change")
        }
    }

    /// Each kind of bubble, sized by its words: with a chip (initials, and a photo).
    fileprivate var bubbles: some View {
        let sample: [Bubble] = [
            Bubble(
                id: "p", kind: .promise, eyebrow: "Promise · 6 PM", title: "Basketball", stars: 40,
                person: .init(name: "Sam Lee")),
            Bubble(
                id: "p2", kind: .promise, eyebrow: "Promise", title: "Dinner", stars: 80,
                people: [.init(name: "Sam Lee"), .init(name: "Priya", photo: SampleFace.named("priya"))]),
            Bubble(
                id: "b", kind: .birthday, eyebrow: "Birthday · Dec 19", title: "Plan something special",
                subline: "Turns 30", stars: 20, person: .init(name: "Mom")),
            Bubble(
                id: "bt", kind: .birthdayToday, eyebrow: "Birthday · today", title: "Text happy birthday", stars: 10,
                person: .init(name: "Mom", photo: SampleFace.named("mom"))),
        ]
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: NudgeSpace.l)], spacing: NudgeSpace.l) {
            ForEach(sample) { bubble in BubbleView(bubble) }
        }
    }
}

#Preview("Light") { ComponentsGallery() }
#Preview("Dark") { ComponentsGallery().preferredColorScheme(.dark) }
