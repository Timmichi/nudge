import NudgeUI
import SwiftUI

/// A nudge's details sheet (specs/006-nudges "Screens": the final `Sheet/details · rhythm nudge` and
/// `Sheet/details · nudge`, with the colours of board "Exploring · F5 nudge sheet colours", DECIDED 2026-12-12): what
/// and details, why it's here (your rhythm, or the birthday), its day, then Did it, Show up now, Promise and Not today
/// (a rhythm nudge) or Skip (any other), and a last row that opens "Nudges about Noah" on the friend's page. Its words
/// are the title, changed in place and saved by themselves (specs/013-edit-in-place); a rhythm nudge's dice, after the
/// pencil, roll a new idea. It reads the bubble from Today's board by its id, so it closes by itself once the bubble is
/// answered elsewhere.
struct NudgeDetailsSheet: View {
    let id: String
    let store: TodayStore
    let friends: FriendsStore
    /// On the due day: "Noah's due today, so it can't wait…", shown after tapping the locked Not today.
    @State private var tipShown = false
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
        } else if let today = store.board?.days.first, let item = today.open.first(where: { $0.id == id }),
            let nudge = item.nudge
        {
            sheet(item, nudge: nudge, today: today.date)
                .onKeyboard { up in
                    typing = up
                    edits?.typing = up
                }
        }
    }

    /// The nudge's changes, saved in place; nil until the first one, and again once a roll replaces them.
    private var edits: InPlaceEdits? { store.inPlace[id] }

    private func sheet(_ item: TodayBoard.Item, nudge: TodayBoard.Nudge, today: String) -> some View {
        let words = NudgeWords(item: item, nudge: nudge, friend: friend(item))
        let original = Self.fields(item, nudge: nudge, today: today)
        // What you changed while it's saving, else the nudge as Today has it.
        let draft = edits?.shown ?? original
        let change = { (next: PromiseCalls.Fields) in
            // A roll on its way replaces the words: nothing changes until it answers.
            guard !rolling else { return }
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
        // A rhythm nudge's dice follow the pencil after the title's last word (Tim, 2026-12-16). Nothing changes while
        // a roll is out, so the words it replaces are what you see.
        let dice = nudge.rerollsLeft.map { left in
            AnyView(
                NudgeDice(
                    name: words.name ?? "them", left: left, paused: store.board?.rerollsPaused == true,
                    rolling: rolling,
                    resend: store.pendingRoll.flatMap { lost in
                        lost.id == item.id ? { roll(item.id, lost.how) } : nil
                    }
                ) {
                    roll(item.id, $0)
                } refused: {
                    problem = $0
                } stillPaused: {
                    await store.stillPaused()
                })
        }
        return NudgeSheet(
            eyebrow: words.eyebrow, eyebrowEnd: words.eyebrowEnd, editableTitle: field(\.text),
            titlePrompt: "What to do", titleButtons: dice, saveLine: saveLine
        ) {
            if !words.renews.isEmpty { RenewsRhythmLine(names: words.renews) }
            NudgeField("Details") {
                TextField("Details", text: field(\.details), prompt: Text("Optional"), axis: .vertical)
            }
            .disabled(rolling)
            if let why = words.why { WhyNudge(title: why.title, text: why.text) }
            // A rhythm nudge's day is picked in its PROMISE FOR row, its due day marked there (2026-12-15).
            if item.kind != .rhythm {
                FieldRow(
                    systemImage: "calendar", value: words.day(today: today),
                    trailing: words.fixed ? .link("Fixed") : .none)
            }
            Menu {
                ForEach(CountsAs.allCases, id: \.self) { kind in
                    Button(kind.title, systemImage: kind.systemImage) {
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
            // The tip from frame UpNext/hold-rhythm-due · tip, in the spec's words.
            if tipShown, nudge.notToday == .lockedDueToday, let name = words.name {
                NudgeField("\(name)'s due today") {
                    Text(
                        "It can't wait for tomorrow. Any catch-up counts: a text, a call, a promise for today, or We "
                            + "caught up.")
                }
            }
            answers(item, nudge: nudge, today: today)
            // A quiet line, never on a rhythm nudge: a reminder can't renew the rhythm (spec F6). It opens the reminder
            // card in this sheet's place, with the words as the sheet shows them (frame Sheet/details · nudge).
            if item.kind != .rhythm {
                NudgeButton("Remind me instead", systemImage: "bell", kind: .quiet) {
                    store.remindInstead(
                        of: item.id, friendId: item.friends.first?.id, what: draft.text, details: draft.details,
                        day: nudge.day)
                }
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

    /// Did it and Show up now, then a rhythm nudge's PROMISE FOR row and Not today, or Promise and Skip.
    @ViewBuilder private func answers(_ item: TodayBoard.Item, nudge: TodayBoard.Nudge, today: String) -> some View {
        let answering = item.answering(on: today)
        HStack(spacing: NudgeSheetSpace.buttonGap) {
            NudgeButton("Did it", systemImage: "checkmark") {
                guard let answering else { return }
                store.sheet = nil
                Task { await store.keep(answering) }
            }
            NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {
                store.sheet = .showUp(item.id)
            }
        }
        if item.kind == .rhythm {
            // PROMISE FOR with its days, then Not today as a quiet line (frame Sheet/details · rhythm nudge).
            PromiseDayRow(
                item: item, today: today, due: friend(item)?.rhythmDueOn, store: store, disabled: rolling)
            switch nudge.notToday {
            case .lockedDueToday:
                // Due today it can't wait: a lock, and a tap says why (frame UpNext/hold-rhythm-due · tip). Not faded:
                // a faded button here stopped taking taps.
                NudgeButton("Not today", systemImage: "lock", kind: .quiet) { tipShown = true }
                    .accessibilityHint("Due today, so it can't wait for tomorrow")
            default:
                NudgeButton("Not today", systemImage: "moon", kind: .quiet) {
                    guard let answering else { return }
                    store.sheet = nil
                    // Once the sheet is down, so the bubble is seen floating into tomorrow's pill; not if it was
                    // answered meanwhile (opened again and tapped).
                    Task {
                        try? await Task.sleep(for: NudgeMotion.Hold.sheetAfterDrop)
                        guard store.isOnToday(answering.id) else { return }
                        await store.notToday(answering)
                    }
                }
            }
        } else {
            HStack(spacing: NudgeSheetSpace.buttonGap) {
                // One tap, for its own day (specs/011-one-tap-promise).
                NudgeButton("Promise", systemImage: "calendar.badge.plus", kind: .outlined) {
                    store.sheet = nil
                    Task { await store.promise(item, on: nudge.day ?? today, today: today) }
                }
                NudgeButton("Skip", systemImage: "xmark", kind: .setAside) {
                    guard let answering else { return }
                    store.sheet = nil
                    Task { await store.skip(answering) }
                }
            }
        }
    }

    /// What can be changed on a nudge, as the promise card's fields, so a save sends only what changed.
    private static func fields(_ item: TodayBoard.Item, nudge: TodayBoard.Nudge, today: String) -> PromiseCalls.Fields {
        PromiseCalls.Fields(
            text: item.title, details: nudge.details, countsAs: item.editableCountsAs, day: nudge.day ?? today,
            time: nil, place: "", friendIds: item.friends.map(\.id))
    }

    /// "Saved · Undo" or "Couldn't save · Try again" on the top line.
    private var saveLine: SheetSaveLine? {
        switch edits?.line {
        case .saved: .saved { edits?.undo() }
        case .failed: .failed { edits?.tryAgain() }
        case nil: nil
        }
    }

    /// A roll replaces the words, yours included.
    private func roll(_ id: String, _ how: NudgeCalls.Reroll) {
        guard !rolling else { return }
        problem = nil
        Task { problem = await store.reroll(id, how) }
    }

    /// A roll on its way (`TodayStore.rolling`), from this sheet or a resend: the words stay locked until it answers.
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

    /// What the label says after its kind: "due Fri", "9 days overdue", "Dec 19", "today only".
    var when: String? {
        guard let range = item.label.range(of: " · ") else { return nil }
        return String(item.label[range.upperBound...])
    }

    /// "Rhythm nudge · Noah", then `eyebrowEnd` "· due Fri", which always shows whole; the sheet shows it in capitals.
    var eyebrow: String {
        let kind =
            switch item.kind {
            case .rhythm: "Rhythm nudge"
            case .birthday, .birthdayToday: "Birthday nudge"
            default: "Nudge"
            }
        return ([kind, name].compactMap(\.self)).joined(separator: " · ")
    }

    var eyebrowEnd: String? { when.map { "· \($0)" } }

    /// Who doing it renews the rhythm of ("Noah"): the friends the server says any bubble renews (`renewsRhythmFor`,
    /// as on a promise's sheet), and a rhythm nudge's own friend, as it is their rhythm (Tim, 2026-12-16).
    var renews: [String] {
        let ids = item.kind == .rhythm ? item.friends.map(\.id) : item.renewsRhythmFor
        return item.friends.filter { ids.contains($0.id) }.map { plainName($0.shortName) }
    }

    /// A rhythm nudge's day comes from the rhythm, and a birthday's from the birthday: only Promise picks another.
    var fixed: Bool { nudge.day != nil }

    /// "Due Fri, from your rhythm"; "Today"; "No day yet".
    func day(today: String) -> String {
        if item.kind == .rhythm, let when {
            return "\(when.prefix(1).uppercased())\(when.dropFirst()), from your rhythm"
        }
        guard let day = nudge.day else { return "No day yet" }
        return day == today ? "Today" : LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// Why it's here: the rhythm ("Every 2 weeks with Noah. Last caught up Nov 13. Any catch-up with Noah by Fri renews
    /// it.") or the birthday ("Noah's birthday is Dec 19. Noah turns 30."). nil for a nudge with nothing to say yet.
    var why: (title: String, text: String)? {
        guard let name else { return nil }
        switch item.kind {
        case .rhythm:
            var text = friend.map { "\(Rhythm.words($0.rhythmDays)) with \(name)." } ?? ""
            if let last = friend?.lastCaughtUpOn {
                text += " Last caught up \(LocalDay.words(last, .dateTime.month(.abbreviated).day()))."
            }
            // The server's line: "This, or any catch-up by Fri" (today, or none once overdue).
            if let line = item.line, let range = line.range(of: "any catch-up") {
                text += " Any catch-up with \(name)\(line[range.upperBound...]) renews it."
            }
            return ("Your rhythm", text.trimmingCharacters(in: .whitespaces))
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
