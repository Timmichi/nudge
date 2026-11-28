import SwiftUI

// MARK: The whole week in one list (tap the title)

/// Every day from today to next Friday with what's on it, like a calendar's list view. A daily promise
/// shows on each day, as a repeating event does in a calendar. Tap a day to go to it.
struct WeekSheet: View {
    let week: [Bubble]
    let reminders: [Reminder]
    let selected: Int
    let evening: Bool
    let onPick: (Int) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(Week.dates.indices, id: \.self) { d in
                    let bubbles = week.filter { $0.day == d }
                        .sorted { ($0.costsStrikeTonight ? 1 : 0, $0.stars) > ($1.costsStrikeTonight ? 1 : 0, $1.stars) }
                    let rems = Reminder.sorted(reminders.filter { $0.day == d })
                    Section {
                        ForEach(bubbles) { b in
                            Button { onPick(d) } label: { bubbleRow(b) }.buttonStyle(.plain)
                        }
                        ForEach(rems) { r in
                            Button { onPick(d) } label: { reminderRow(r) }.buttonStyle(.plain)
                        }
                        if bubbles.isEmpty && rems.isEmpty {
                            Text("Nothing planned").font(.system(size: 14)).foregroundStyle(Palette.inkSoft)
                        }
                    } header: {
                        Button { onPick(d) } label: {
                            HStack {
                                Text(d == 0 ? "Today · Fri 27" : d == 1 ? "Tomorrow · Sat 28" : "\(Week.names[d]) \(Week.dates[d])")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(d == selected ? Palette.maroon : Palette.ink)
                                Spacer()
                                Text(summary(d, bubbles.count))
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Palette.inkSoft)
                            }
                            .textCase(nil)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Next 7 days")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func summary(_ d: Int, _ n: Int) -> String {
        if d == 0 { return n == 0 ? "CLEARED" : "\(n) LEFT TODAY" }
        return n == 0 ? "" : "\(n) PLANNED"
    }

    private func bubbleRow(_ b: Bubble) -> some View {
        HStack(spacing: 12) {
            Image("head-\(b.friend)")
                .resizable().scaledToFill()
                .frame(width: 34, height: 34)
                .clipShape(Circle())
                .overlay(Circle().stroke(Palette.maroon, lineWidth: b.costsStrikeTonight ? 2 : 0).padding(-3))
            VStack(alignment: .leading, spacing: 2) {
                Text(b.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                HStack(spacing: 3) {
                    if b.costsStrikeTonight { Image(systemName: "hourglass") }
                    Text(b.label(evening: evening))
                }
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(b.kind == .promise ? Palette.maroon : Palette.label)
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                Image(systemName: "star.fill").foregroundStyle(Palette.gold)
                Text("\(b.stars)").foregroundStyle(Palette.inkSoft)
            }
            .font(.system(size: 12, weight: .bold))
        }
        .contentShape(Rectangle())
    }

    private func reminderRow(_ r: Reminder) -> some View {
        HStack(spacing: 12) {
            Image(systemName: r.icon).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.inkSoft)
                .frame(width: 34)
            Text(r.title).font(.system(size: 14)).foregroundStyle(Palette.inkSoft)
                .strikethrough(r.done)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(r.time).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.inkSoft)
        }
        .contentShape(Rectangle())
    }
}

// MARK: Show up now (F6): go do it, then come back and say how it went

enum ShowUpResult { case done, notReached, notYet }

struct ShowUpNowSheet: View {
    let bubble: Bubble
    let onResult: (ShowUpResult) -> Void
    @State private var away = false
    @State private var back = false
    @Environment(\.dismiss) private var dismiss

    private enum Way { case text, call, other }
    private var way: Way {
        let t = bubble.title.lowercased()
        return t.hasPrefix("text") || t.hasPrefix("ask") ? .text : t.hasPrefix("call") ? .call : .other
    }
    private var them: String { bubble.who }

    var body: some View {
        VStack(spacing: 18) {
            Image("head-\(bubble.friend)")
                .resizable().scaledToFill()
                .frame(width: 76, height: 76)
                .clipShape(Circle())
                .background(Circle().fill(.white).padding(-3))
                .padding(.top, 28)
            if !back {
                VStack(spacing: 6) {
                    Text("Show up now").font(.system(size: 13, weight: .bold)).kerning(1).foregroundStyle(Palette.maroon)
                    Text(bubble.title).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.center)
                }
                if away {
                    ProgressView()
                    Text(way == .text ? "You're in Messages…" : way == .call ? "On the call…" : "Off doing it…")
                        .font(.system(size: 14)).foregroundStyle(Palette.inkSoft)
                } else {
                    if way == .text {
                        Text("“Hey \(them)! Thinking of you today.”")
                            .font(.system(size: 15)).foregroundStyle(Palette.ink)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 16).fill(Palette.ink.opacity(0.06)))
                    }
                    Button(action: leave) {
                        Label(way == .text ? "Open Messages" : way == .call ? "Call \(them)" : "Go do it",
                              systemImage: way == .text ? "message.fill" : way == .call ? "phone.fill" : "figure.walk")
                            .font(.system(size: 17, weight: .bold))
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .foregroundStyle(.white)
                            .background(Capsule().fill(Palette.maroon))
                    }
                    .buttonStyle(.plain)
                    Text("In the app this opens \(way == .text ? "Messages with the draft" : way == .call ? "the call" : "nothing; you just go"). Here it pretends you left and came back.")
                        .font(.system(size: 12)).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
                }
            } else {
                VStack(spacing: 6) {
                    Text("Welcome back").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(Palette.ink)
                    Text("How did it go with \(them)?").font(.system(size: 15)).foregroundStyle(Palette.inkSoft)
                }
                VStack(spacing: 10) {
                    answer(way == .text ? "I sent it" : way == .call ? "We talked" : "Did it", primary: true) { finish(.done) }
                    if way != .other { answer("Didn't reach \(them)", primary: false) { finish(.notReached) } }
                    answer("Not yet", primary: false) { finish(.notYet) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func answer(_ title: String, primary: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 16, weight: .bold))
                .frame(maxWidth: .infinity).frame(height: 48)
                .foregroundStyle(primary ? .white : Palette.ink)
                .background(Capsule().fill(primary ? Palette.maroon : Palette.ink.opacity(0.07)))
        }
        .buttonStyle(.plain)
    }

    private func leave() {
        withAnimation { away = true }
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { back = true }
        }
    }

    private func finish(_ r: ShowUpResult) {
        dismiss()
        onResult(r)
    }
}

// MARK: Promise sheet (dropping a nudge on Promise): pick the day, or show up now instead

struct PromiseSheet: View {
    let bubble: Bubble
    let onPromise: (Int) -> Void
    let onShowUpNow: () -> Void
    @State private var day = 0
    @Environment(\.dismiss) private var dismiss

    /// A rhythm nudge can be promised for any day up to its due day (F5).
    private var days: [Int] {
        if bubble.kind == .rhythm, let due = bubble.rhythmDue { return Array(bubble.day...max(due, bubble.day)) }
        return Array(bubble.day..<Week.dates.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image("head-\(bubble.friend)")
                    .resizable().scaledToFill()
                    .frame(width: 48, height: 48)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("PROMISE").font(.system(size: 12, weight: .bold)).kerning(1).foregroundStyle(Palette.maroon)
                    Text(bubble.title).font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(Palette.ink)
                }
            }
            .padding(.top, 26)
            Text("When").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.inkSoft)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(days, id: \.self) { d in
                        let on = d == day
                        Button { withAnimation(.snappy) { day = d } } label: {
                            VStack(spacing: 1) {
                                Text(Week.letters[d]).font(.system(size: 10, weight: .bold))
                                Text("\(Week.dates[d])").font(.system(size: 16, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(on ? .white : Palette.ink)
                            .frame(width: 44, height: 52)
                            .background(Capsule().fill(on ? Palette.ink : Palette.ink.opacity(0.07)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                if bubble.kind == .rhythm, let due = bubble.rhythmDue {
                    Label("Keeps your rhythm with \(bubble.who) if kept (due \(Week.names[due]))", systemImage: "arrow.trianglehead.2.clockwise")
                        .foregroundStyle(Palette.label)
                }
                Text(day == 0 ? "Due tonight. Left at midnight, it counts as broken."
                              : "Until \(Week.names[day]) you can move it or call it off without it counting against you. Promising a day ahead earns 50% more stars when you keep it.")
                    .foregroundStyle(Palette.inkSoft)
            }
            .font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 0)
            Button { dismiss(); onPromise(day) } label: {
                Text("Promise for \(day == 0 ? "today" : Week.names[day])")
                    .font(.system(size: 17, weight: .bold))
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .foregroundStyle(.white)
                    .background(Capsule().fill(Palette.maroon))
            }
            .buttonStyle(.plain)
            Button { dismiss(); onShowUpNow() } label: {
                Text("Show up now instead")
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .foregroundStyle(Palette.ink)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .onAppear { day = bubble.day }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: Calling off a promise on its day: are you sure?

/// Calling off on its day breaks the promise, so it asks first and shows what happens: the friend loses a
/// pip, and the day can't be cleared (a pass covers it, or with none left the streak starts over).
struct CallOffSheet: View {
    let bubble: Bubble
    let streak: Int
    let passesLeft: Int
    let onCallOff: () -> Void
    let onShowUpNow: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let pips = Friend.pips[bubble.friend] ?? 3
        VStack(spacing: 16) {
            Image("head-\(bubble.friend)")
                .resizable().scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(Circle())
                .padding(.top, 26)
            VStack(spacing: 4) {
                Text("Call off this promise?")
                    .font(.system(size: 21, weight: .bold, design: .rounded)).foregroundStyle(Palette.ink)
                Text(bubble.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.maroon)
                Text("It's today, so calling it off counts as a broken promise.")
                    .font(.system(size: 14)).foregroundStyle(Palette.inkSoft)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    HStack(spacing: 3) {
                        ForEach(0..<5, id: \.self) { i in
                            Capsule()
                                .fill(i < pips - 1 ? Friend.pipColor(bubble.friend)
                                      : i == pips - 1 ? Palette.maroon.opacity(0.35) : Palette.ink.opacity(0.12))
                                .frame(width: 12, height: 5)
                        }
                    }
                    Text("\(bubble.who) loses a pip (\(pips) → \(max(pips - 1, 1)))")
                }
                HStack(alignment: .top, spacing: 10) {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill").foregroundStyle(Palette.flame)
                        Text("\(streak)").font(.system(size: 15, weight: .bold))
                    }
                    .frame(width: 72)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(passesLeft > 0 ? "Your \(streak)-day streak: a pass keeps it" : "Your \(streak)-day streak ends tonight")
                        Text(passesLeft > 0
                             ? "Today won't count as cleared, so it uses a pass. \(passesLeft == 1 ? "That's your last one this month." : "You'll have 1 left this month.")"
                             : "Today won't count as cleared and you have no passes left, so the streak starts over at 0.")
                            .font(.system(size: 13)).foregroundStyle(Palette.inkSoft)
                    }
                }
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(Palette.ink.opacity(0.05)))
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Text("Keep the promise")
                    .font(.system(size: 17, weight: .bold))
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .foregroundStyle(.white)
                    .background(Capsule().fill(Palette.maroon))
            }
            .buttonStyle(.plain)
            HStack(spacing: 24) {
                Button("Show up now instead") { dismiss(); onShowUpNow() }
                    .foregroundStyle(Palette.ink)
                Button("Call it off") { dismiss(); onCallOff() }
                    .foregroundStyle(Color(red: 0.8, green: 0.2, blue: 0.2))
            }
            .font(.system(size: 15, weight: .bold))
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 24)
        .presentationDetents([.height(500), .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: The morning check-in (Q23 e): yesterday's leftovers, all on one sheet

enum CheckInAnswer { case yes, no, didIt, moveToday, letGo }

/// Opens first on the morning after a day that ended with something open. Every leftover is one row with
/// two answers: a promise "Yes" (counts for yesterday) or "No" (breaks it); a rhythm nudge "Yes" or "Move to
/// today"; a just-in-time nudge, whose moment was yesterday, "Yes" or "Let it go". Answers can be changed and
/// nothing counts until Submit, which turns on only when every row has an answer. "Later" keeps the picks and
/// tucks the leftovers back into the line at the top; Settle reopens the sheet with the picks still there
/// (founder, 2026-11-27).
struct CheckInSheet: View {
    let day: String
    let items: [Bubble]
    @Binding var picks: [UUID: CheckInAnswer]
    let onSubmit: () -> Void
    let onLater: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var left: Int { items.filter { picks[$0.id] == nil }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(day.uppercased()) · \(items.count) LEFT")
                .font(.system(size: 12, weight: .bold)).kerning(1.2)
                .foregroundStyle(Palette.label)
                .padding(.top, 26)
            Text("Did these happen yesterday?")
                .font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(Palette.ink)
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(items) { b in row(b) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            Text("Nothing counts until you submit. Answer by midnight tonight, or \(day) counts as not cleared.")
                .font(.system(size: 12.5)).foregroundStyle(Palette.inkSoft)
            Button { dismiss(); onSubmit() } label: {
                Text(left == 0 ? "Submit" : "Submit · \(left) left")
                    .font(.system(size: 17, weight: .bold))
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .foregroundStyle(left == 0 ? .white : Palette.inkSoft)
                    .background(Capsule().fill(left == 0 ? Palette.maroon : Palette.ink.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .disabled(left > 0)
            Button("Later") { dismiss(); onLater() }
                .font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.maroon)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
        }
        .padding(.horizontal, 20)
        .sensoryFeedback(.selection, trigger: picks)
        .presentationDetents([.height(CGFloat(250 + 122 * min(items.count, 3))), .large])
        .presentationDragIndicator(.visible)
    }

    private func row(_ b: Bubble) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image("head-\(b.friend)").resizable().scaledToFill()
                    .frame(width: 38, height: 38).clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.title).font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.ink).lineLimit(1)
                    Text(subtitle(b)).font(.system(size: 12)).foregroundStyle(Palette.inkSoft)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                pick(b, "Yes", .yes)
                switch b.kind {
                case .promise: pick(b, "No", .no)
                case .rhythm: pick(b, "Move to today", .moveToday)
                case .justInTime: pick(b, "Let it go", .letGo)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 20).fill(.white.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Palette.ink.opacity(0.1), lineWidth: 1))
    }

    private func subtitle(_ b: Bubble) -> String {
        switch b.kind {
        case .promise: "Promise\(b.regular ? " · every day" : "") · No counts as broken"
        case .rhythm: "Rhythm · was due \(day)"
        case .justInTime: "Just in time · was \(day)"
        }
    }

    private func pick(_ b: Bubble, _ title: String, _ a: CheckInAnswer) -> some View {
        let on = picks[b.id] == a
        return Button {
            withAnimation(.snappy(duration: 0.2)) { picks[b.id] = a }
        } label: {
            HStack(spacing: 5) {
                if on { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
                Text(title).font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).frame(height: 40)
            .foregroundStyle(on ? .white : Palette.ink)
            .background(Capsule().fill(on ? Palette.ink : .white))
            .overlay(Capsule().stroke(Palette.ink.opacity(on ? 1 : 0.18), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}

// MARK: What every sheet is made of (white, glass or soft blue), switchable in Tuning to try on the phone

extension View {
    /// 0 white, 1 the system's frosted glass (iOS 26 default), 2 the Today backdrop's soft blue.
    @ViewBuilder func sheetLook(_ look: Int) -> some View {
        switch look {
        case 0: presentationBackground(.white)
        case 2: presentationBackground(Palette.softBlue)
        default: self
        }
    }
}
