import NudgeUI
import SwiftUI

/// "Catch up with Leo", from a tap on the due friend's bubble or a drop on Did it (specs/008-stars-streak, "Bubbles";
/// board "Tap the due bubble"): Nudge's suggestion, what you did, a day to promise, and a break. A tap on what you did
/// saves it, whatever the suggestion was. Once late it has I did it earlier. It has no Skip. It reads the bubble from Today's board by its id, so it closes
/// by itself once you've caught up elsewhere.
struct DueSheet: View {
    let item: TodayBoard.Item
    let nudge: TodayBoard.Nudge
    let today: String
    let store: TodayStore
    let photos: ContactPhotos
    let friends: FriendsStore
    /// Take a break's own sheet, in this one's place.
    @State private var takingABreak = false
    /// I did it earlier's own sheet, in this one's place.
    @State private var pickingADay = false
    /// The suggestion has the keyboard.
    @State private var typing = false
    /// Why a roll didn't go through ("More rerolls at 3 AM"): kept outside, as the consent question takes this place.
    @Binding var problem: String?
    @FocusState private var focused: Bool

    /// The friend, as Friends has them; nil until it has loaded.
    private var friend: FriendItem? {
        item.friends.first.flatMap { friend in friends.all.first { $0.id == friend.id } }
    }

    /// The suggestion's changes, saved in place; nil until the first one, and again once a roll replaces them.
    private var edits: InPlaceEdits? { store.sheetEdits(item.id) }
    /// A roll on its way: the words stay locked until it answers.
    private var rolling: Bool { store.rolling != nil }

    var body: some View {
        if takingABreak, let friend {
            BreakSheet(
                friend: friend, store: friends, flame: store.flameNow, taken: { store.sheet = nil },
                // Not once the break is taken: the sheet slides away as it is.
                close: { if store.sheet != nil { takingABreak = false } })
        } else if pickingADay {
            EarlierDaySheet(item: item, today: today, store: store, photos: photos, friend: friend)
        } else {
            sheet
        }
    }

    private var sheet: some View {
        NudgeSheet {
            FriendSheetTop(
                item.sheetTitle, detail: item.dueDetail(on: today, pastMidnight: NudgeDay.isPastMidnight(.now)),
                name: friend?.initialsName ?? item.friends.first?.shortName ?? "",
                photo: photos.photo(for: item.friends.first?.contactId), saveLine: edits?.saveLine)
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                suggestion
                if let problem = problem ?? edits?.refusal {
                    Text(problem).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                }
            }
            SheetGroup("What did you do?") {
                WhatYouDid(stars: CountsAs.worth) { kind in
                    store.logOrAsk(item, as: kind) { await store.caughtUp(item, by: kind) }
                }
            }
            PromiseDayRow(item: item, today: today, store: store, disabled: rolling)
        } footer: {
            if item.daysLate != nil {
                NudgeButton("I did it earlier", kind: .outlined) { pickingADay = true }
            }
            if let friend {
                NudgeButton("Take a break from \(plainName(friend.name))", kind: .quiet) { takingABreak = true }
            }
        }
        .onKeyboard { edits?.typing = $0 }
    }

    /// The suggestion with Try another idea; a tap on its words types over them.
    private var suggestion: some View {
        let shown = words.wrappedValue
        return SuggestedWords(fromNudge: item.nudgeSays && !shown.isEmpty && shown == item.title) {
            if typing {
                TextField("Suggestion", text: words, prompt: Text("Your own words"), axis: .vertical)
                    .submitLabel(.done)
                    .focused($focused)
                    .onAppear { focused = true }
                    .onChange(of: focused) { _, now in if !now { typing = false } }
            } else {
                Button {
                    typing = true
                } label: {
                    Text(words.wrappedValue.isEmpty ? "Your own words" : words.wrappedValue)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Type your own words")
            }
        } another: {
            if let left = nudge.rerollsLeft {
                NudgeDice(
                    name: item.friends.first.map { plainName($0.shortName) } ?? "them", left: left,
                    paused: store.board?.rerollsPaused == true, rolling: rolling,
                    resend: store.pendingRoll.flatMap { lost in lost.id == item.id ? { roll(lost.how) } : nil }
                ) {
                    roll($0)
                } refused: {
                    problem = $0
                } stillPaused: {
                    await store.stillPaused()
                }
            }
        } reach: {
            TextOrCall(name: item.friends.first.map { plainName($0.shortName) } ?? "them") {
                store.sheet = .showUp(item.id, as: .text)
            } call: {
                store.sheet = .showUp(item.id, as: .call)
            }
        }
        .disabled(rolling)
    }

    /// What you typed while it's saving, else the suggestion as Today has it. Return puts the keyboard away.
    private var words: Binding<String> {
        let original = NudgeDetailsSheet.fields(item, nudge: nudge, today: today)
        let draft = edits?.shown ?? original
        return Binding {
            draft.text
        } set: { typed in
            guard !rolling, store.sheet != nil else { return }
            if typed.contains("\n") { focused = false }
            var next = draft
            next.text = WhatField.fitted(typed.replacingOccurrences(of: "\n", with: ""))
            guard next.text != draft.text else { return }
            let edits = store.editing(item.id, promise: false, from: original)
            edits.typing = focused
            edits.change(next)
            problem = nil
        }
    }

    /// A roll replaces the words, yours included.
    private func roll(_ how: NudgeCalls.Reroll) {
        guard !rolling else { return }
        problem = nil
        Task { problem = await store.reroll(item.id, how) }
    }
}
