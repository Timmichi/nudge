import NudgeUI
import SwiftUI

/// A nudge's details sheet (specs/006-nudges "Screens": the final `Sheet/details · nudge`, with the colours of board
/// "Exploring · F5 nudge sheet colours", DECIDED 2026-12-12): what and details, why it's here (the birthday), its day,
/// then Did it, Show up now, Promise and Skip, and a last row that opens "Nudges about Noah" on the friend's page. Its
/// words are the title, changed in place and saved by themselves (specs/013-edit-in-place). "Catch up with Leo" has a
/// sheet of its own (`DueSheet`). It reads the bubble from Today's board by its id, so it closes by itself once the
/// bubble is answered elsewhere.
struct NudgeDetailsSheet: View {
    let id: String
    let store: TodayStore
    let photos: ContactPhotos
    let friends: FriendsStore
    /// A text field has the keyboard: the words wait for it to go before they're saved.
    @State private var typing = false
    /// Why a roll didn't go through ("More rerolls at 3 AM").
    @State private var problem: String?

    var body: some View {
        if store.rollWaitingOnConsent?.id == id {
            // Before Allow, a reroll asks first with the chat's consent sheet (spec 010, decision 8), in this sheet's
            // place: a sheet over this one would open tall and hide it. The nudge comes back after.
            AgentConsentSheet(
                allowing: store.allowingRoll, allow: { Task { problem = await store.allowRoll() } },
                notNow: { Task { await store.notNowRoll() } }
            )
        } else if let today = store.sheetBoard?.days.first, let item = today.open.first(where: { $0.id == id }),
            let nudge = item.nudge
        {
            if item.kind == .rhythm {
                DueSheet(
                    item: item, nudge: nudge, today: today.date, store: store, photos: photos, friends: friends,
                    problem: $problem)
            } else {
                sheet(item, nudge: nudge, today: today.date)
                    .onKeyboard { up in
                        typing = up
                        edits?.typing = up
                    }
            }
        }
    }

    /// The nudge's changes, saved in place; nil until the first one, and again once a roll replaces them.
    private var edits: InPlaceEdits? { store.sheetEdits(id) }

    private func sheet(_ item: TodayBoard.Item, nudge: TodayBoard.Nudge, today: String) -> some View {
        let words = NudgeWords(item: item, nudge: nudge, friend: friend(item))
        let original = Self.fields(item, nudge: nudge, today: today)
        // What you changed while it's saving, else the nudge as Today has it.
        let draft = edits?.shown ?? original
        let change = { (next: PromiseCalls.Fields) in
            // A roll on its way replaces the words: nothing changes until it answers, nor once the sheet is closing.
            guard !rolling, store.sheet != nil else { return }
            let edits = store.editing(id, promise: false, from: original)
            edits.typing = typing
            edits.change(next)
            problem = nil
        }
        let field = { (path: WritableKeyPath<PromiseCalls.Fields, String>) in
            Binding {
                draft[keyPath: path]
            } set: {
                var next = draft
                next[keyPath: path] = $0
                change(next)
            }
        }
        return NudgeSheet(
            eyebrow: words.eyebrow, eyebrowEnd: words.eyebrowEnd, editableTitle: field(\.text),
            titlePrompt: "What to do", saveLine: edits?.saveLine
        ) {
            if !words.renews.isEmpty { RenewsRhythmLine(names: words.renews) }
            NudgeField("Details") {
                TextField("Details", text: field(\.details), prompt: Text("Optional"), axis: .vertical)
            }
            .disabled(rolling)
            if let why = words.why { WhyNudge(title: why.title, text: why.text) }
            FieldRow(
                systemImage: "calendar", value: words.day(today: today),
                trailing: words.fixed ? .link("Fixed") : .none)
            Menu {
                ForEach(CountsAs.allCases, id: \.self) { kind in
                    Button(kind.choice, systemImage: kind.systemImage) {
                        var next = draft
                        next.countsAs = kind
                        change(next)
                    }
                }
            } label: {
                // The small kind line of frame Sheet/rhythm-nudge: "Counts as Call ⌃".
                HStack(spacing: NudgeSpace.xs) {
                    Image(systemName: draft.countsAs.systemImage).accessibilityHidden(true)
                    Text("Counts as")
                    Text(draft.countsAs.title).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                    Image(systemName: "chevron.up.chevron.down").accessibilityHidden(true)
                }
                .font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                .padding(.horizontal, NudgeSpace.s)
            }
            .buttonStyle(.plain)
            .disabled(rolling)
        } footer: {
            if let problem = problem ?? edits?.refusal {
                Text(problem).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
            }
            answers(item, nudge: nudge, today: today)
            // It opens the reminder card in this sheet's place, with the words as the sheet shows them (frame
            // Sheet/details · nudge).
            NudgeButton("Remind me instead", systemImage: "bell", kind: .quiet) {
                store.remindInstead(
                    of: item.id, friendId: item.friends.first?.id, what: draft.text, details: draft.details,
                    day: nudge.day)
            }
            if let friend = friend(item) {
                Button {
                    store.sheet = nil
                    store.friendPage = friend.id
                } label: {
                    NudgesAboutRow(name: plainName(friend.name), most: friend.nudgesADay)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Did it and Show up now, then Promise and Skip.
    @ViewBuilder private func answers(_ item: TodayBoard.Item, nudge: TodayBoard.Nudge, today: String) -> some View {
        let answering = item.answering(on: today)
        HStack(spacing: NudgeSheetSpace.buttonGap) {
            NudgeButton("Did it", systemImage: "checkmark") {
                guard let answering else { return }
                // The kind as the sheet shows it, saved or not.
                store.logOrAsk(item, as: edits?.shown.countsAs ?? answering.countsAs) { await store.keep(answering) }
            }
            NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {
                store.sheet = .showUp(item.id)
            }
        }
        HStack(spacing: NudgeSheetSpace.buttonGap) {
            // One tap, for its own day (specs/011-one-tap-promise).
            NudgeButton("Promise", systemImage: "calendar.badge.plus", kind: .outlined) {
                let day = nudge.day ?? today
                store.promiseOrAsk(store.alreadyPromised(item, on: day)) { [store] in
                    await store.promise(item, on: day, today: today)
                }
            }
            NudgeButton("Skip", systemImage: "xmark", kind: .setAside) {
                guard let answering else { return }
                store.sheet = nil
                Task { await store.skip(answering) }
            }
        }
    }

    /// What can be changed on a nudge, as the promise card's fields, so a save sends only what changed.
    static func fields(_ item: TodayBoard.Item, nudge: TodayBoard.Nudge, today: String) -> PromiseCalls.Fields {
        PromiseCalls.Fields(
            text: item.title, details: nudge.details, countsAs: item.editableCountsAs, day: nudge.day ?? today,
            time: nil, place: "", friendIds: item.friends.map(\.id))
    }

    /// A roll on its way (`TodayStore.rolling`), from a due friend's sheet: the words stay locked until it answers.
    private var rolling: Bool { store.rolling != nil }

    /// The friend the nudge is about, as Friends has them (their rhythm, Nudges a day).
    private func friend(_ item: TodayBoard.Item) -> FriendItem? {
        item.friends.first.flatMap { friend in friends.all.first { $0.id == friend.id } }
    }
}

/// A nudge's sheet words, from the server's own (its label and line) and the friend's rhythm. Never "he" or "she": the
/// app doesn't know.
struct NudgeWords {
    let item: TodayBoard.Item
    let nudge: TodayBoard.Nudge
    let friend: FriendItem?

    /// The friend's name: Friends' copy, or the bubble's own short name before Friends has loaded.
    var name: String? { (friend?.name ?? item.friends.first?.shortName).map(plainName) }

    /// What the label says after its kind: "Dec 19", "today only".
    var when: String? {
        guard let range = item.label.range(of: " · ") else { return nil }
        return String(item.label[range.upperBound...])
    }

    /// "Birthday nudge · Noah", then `eyebrowEnd` "· Dec 19", which always shows whole; the sheet shows it in capitals.
    var eyebrow: String {
        let kind =
            switch item.kind {
            case .birthday, .birthdayToday: "Birthday nudge"
            default: "Nudge"
            }
        return ([kind, name].compactMap(\.self)).joined(separator: " · ")
    }

    var eyebrowEnd: String? { when.map { "· \($0)" } }

    /// Who doing it renews the rhythm of ("Noah"): the friends the server says any bubble renews (`renewsRhythmFor`),
    /// as on a promise's sheet (Tim, 2026-12-16).
    var renews: [String] {
        item.friends.filter { item.renewsRhythmFor.contains($0.id) }.map { plainName($0.shortName) }
    }

    /// A birthday nudge's day comes from the birthday: only Promise picks another.
    var fixed: Bool { nudge.day != nil }

    /// "Today"; "Sat, Dec 19"; "No day yet".
    func day(today: String) -> String {
        guard let day = nudge.day else { return "No day yet" }
        return day == today ? "Today" : LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// Why it's here ("Noah's birthday is Dec 19. Noah turns 30."). nil for a nudge with nothing to say yet.
    var why: (title: String, text: String)? {
        guard let name else { return nil }
        switch item.kind {
        case .birthday, .birthdayToday:
            var text = when == "today" ? "It's \(name)'s birthday today." : "\(name)'s birthday is \(when ?? "soon")."
            if let line = item.line { text += " \(name) \(line.prefix(1).lowercased())\(line.dropFirst())." }
            return ("Why this nudge", text)
        default:
            return nil
        }
    }
}

/// Why a nudge is here, under its fields: a small title over a sentence, on the quiet field grey.
private struct WhyNudge: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            HStack(spacing: NudgeSpace.xs) {
                Image(systemName: "calendar.badge.clock").font(NudgeFont.caption).accessibilityHidden(true)
                Text(title).eyebrow(.page)
            }
            .foregroundStyle(NudgeColor.inkSoft)
            Text(text).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NudgeSpace.m)
        .background(NudgeColor.field, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .accessibilityElement(children: .combine)
    }
}

/// "Nudges about Noah · at most 1 a day ›": opens their page, where Nudges a day is set.
private struct NudgesAboutRow: View {
    let name: String
    let most: Int

    var body: some View {
        HStack(spacing: NudgeSpace.s) {
            Image(systemName: "slider.horizontal.3").accessibilityHidden(true)
            Text("Nudges about \(name) · at most \(most) a day").lineLimit(1)
            Spacer(minLength: NudgeSpace.s)
            Image(systemName: "chevron.right").font(NudgeFont.caption).accessibilityHidden(true)
        }
        .font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
        .padding(.horizontal, NudgeSpace.l)
        .frame(minHeight: 44)
        .background(NudgeColor.field, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .contentShape(RoundedRectangle(cornerRadius: NudgeRadius.field))
    }
}
