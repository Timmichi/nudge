import SwiftUI

// MARK: Reminders tray: folded by default so the bubbles float free; still says what's inside

/// Folded, it's a slim peek over the "Tell Nudge…" pill. Opened, it lists the day's reminders in time order (the
/// ones with no time after, in the order added), with "Add reminder" at the end. Swipe right to complete (it fills green as you go, like Clear), swipe left
/// to delete (all the way and let go), tap to open the details. Completed ones wait folded under "Done".
struct ReminderTray: View {
    /// This day's reminders, already sorted; done and not done.
    let reminders: [Reminder]
    let isToday: Bool
    @Binding var open: Bool
    /// Folded, the slim peek shows (the Strip row); otherwise the tray opens from the reminders button.
    let showsPeek: Bool
    let peekWidth: CGFloat
    let peekHeight: CGFloat
    let onWhite: Bool
    let frost: Frost
    let onComplete: (Reminder, Bool) -> Void
    let onDelete: (Reminder) -> Void
    let onOpen: (Reminder) -> Void
    let onAdd: () -> Void
    let onThreshold: () -> Void

    @State private var showDone = false
    @State private var swipedOnce = false

    private var todo: [Reminder] { reminders.filter { !$0.done } }
    private var done: [Reminder] { reminders.filter(\.done) }

    var body: some View {
        VStack(spacing: 8) {
            if open {
                panel.transition(.move(edge: .bottom).combined(with: .opacity))
            } else if showsPeek {
                folded.transition(.opacity)
            }
        }
    }

    private var panel: some View {
        VStack(spacing: 8) {
            // A grabber: drag the top of the tray down to fold it.
            Capsule().fill(Palette.inkSoft.opacity(0.35)).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity).frame(height: 8)
                .contentShape(Rectangle())
                .gesture(foldDrag)
            HStack(spacing: 10) {
                Image(systemName: "bell").font(.system(size: 15, weight: .semibold))
                Text(todo.isEmpty ? (done.isEmpty ? "No reminders" : "All done") : "Reminders · \(todo.count)")
                    .font(.system(size: 15, weight: .bold))
                    .contentTransition(.numericText())
                Spacer()
                Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { open = false } } label: {
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.inkSoft)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(Palette.ink)
            .padding(.leading, 6)
            .contentShape(Rectangle())
            .gesture(foldDrag)

            if !swipedOnce && !todo.isEmpty {
                Text("Swipe right to complete · left to delete · tap for details")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 6)
                    .transition(.opacity)
            }

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(todo) { r in rowView(r) }
                    if todo.isEmpty && done.isEmpty {
                        Text("Nothing to remember this day.")
                            .font(.system(size: 13)).foregroundStyle(Palette.inkSoft)
                            .frame(height: 44)
                    }
                    if !done.isEmpty {
                        Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showDone.toggle() } } label: {
                            HStack(spacing: 6) {
                                Text("Done · \(done.count)").font(.system(size: 13, weight: .bold))
                                Image(systemName: showDone ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold))
                                Spacer()
                            }
                            .foregroundStyle(Palette.inkSoft)
                            .padding(.horizontal, 8).frame(height: 30)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if showDone { ForEach(done) { r in rowView(r) } }
                    }
                    Button(action: onAdd) {
                        HStack(spacing: 10) {
                            Image(systemName: "plus.circle.fill").font(.system(size: 22))
                                .foregroundStyle(Palette.maroon)
                            Text("Add reminder").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.ink)
                            Spacer()
                        }
                        .padding(.horizontal, 12).frame(height: 48)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: listHeight)
        }
        .padding(14)
        .chromeGlass(RoundedRectangle(cornerRadius: 26), onWhite: onWhite, frost: frost, interactive: false)
    }

    /// Fits the rows up to five, then scrolls.
    private var listHeight: CGFloat {
        let rows = todo.count + (showDone ? done.count : 0)
        let base = CGFloat(rows) * 62 + (done.isEmpty ? 0 : 38) + (todo.isEmpty && done.isEmpty ? 48 : 0) + 52
        return min(max(base, 40), 5 * 62 + 38 + 52)
    }

    private func rowView(_ r: Reminder) -> some View {
        ReminderRow(r: r,
                    onComplete: { onComplete(r, $0); withAnimation { swipedOnce = true } },
                    onDelete: { onDelete(r); withAnimation { swipedOnce = true } },
                    onOpen: { onOpen(r) },
                    onThreshold: onThreshold)
            .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)),
                                    removal: .opacity.combined(with: .scale(scale: 0.9))))
    }

    /// The slim peek: how many, and the next one's title. Tap or swipe up to open.
    private var folded: some View {
        Button { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { open = true } } label: {
            HStack(spacing: 7) {
                Image(systemName: todo.isEmpty && !done.isEmpty ? "checkmark.circle" : "checklist")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.inkSoft)
                (Text(foldedTitle).font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.ink)
                 + Text(todo.first.map { " · \($0.title)" } ?? "").font(.system(size: 13)).foregroundStyle(Palette.inkSoft))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.inkSoft)
            }
            .padding(.horizontal, 14)
            .frame(width: peekWidth, height: peekHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .chromeGlass(Capsule(), onWhite: onWhite, frost: frost)
        // Swipe up on the peek to open the tray.
        .simultaneousGesture(DragGesture(minimumDistance: 10).onEnded { v in
            if v.translation.height < -20 { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { open = true } }
        })
        .accessibilityHint("Opens today's reminders")
    }

    /// Dragging the top of the open tray down folds it.
    private var foldDrag: some Gesture {
        DragGesture(minimumDistance: 10).onEnded { v in
            if v.translation.height > 20 { withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { open = false } }
        }
    }

    private var foldedTitle: String {
        let n = todo.count
        if n == 0 { return done.isEmpty ? "No reminders" : "Reminders all done" }
        return "\(n) reminder\(n == 1 ? "" : "s")"
    }
}

/// One reminder. Dragging right fills it green from the left (Clear's satisfying complete); past the line
/// it clicks, the words strike through, and letting go completes it with a rising chime. Dragging left
/// shows red; all the way and let go deletes it. On a done one, swiping right brings it back.
struct ReminderRow: View {
    let r: Reminder
    let onComplete: (Bool) -> Void
    let onDelete: () -> Void
    let onOpen: () -> Void
    let onThreshold: () -> Void

    @State private var dx: CGFloat = 0
    @State private var tracking: Bool?
    @State private var armed = false
    @State private var flashing = false
    @State private var width: CGFloat = 320

    private let completeAt: CGFloat = 90
    private var deleteAt: CGFloat { width * 0.42 }
    private let green = Color(red: 0.24, green: 0.68, blue: 0.42)
    private let red = Color(red: 0.88, green: 0.27, blue: 0.27)

    private var progress: CGFloat { dx > 0 ? min(dx / completeAt, 1) : 0 }
    /// What the row reads as right now: done, or about to flip.
    private var looksDone: Bool { flashing ? !r.done : (armed && dx > 0 ? !r.done : r.done) }

    var body: some View {
        ZStack {
            // What's behind the row as it slides.
            HStack {
                Image(systemName: r.done ? "arrow.uturn.backward" : "checkmark")
                    .font(.system(size: 17, weight: .heavy))
                    .scaleEffect(dx > 0 && armed ? 1.25 : 0.9)
                    .opacity(dx > 0 ? 1 : 0)
                Spacer()
                Image(systemName: "trash.fill")
                    .font(.system(size: 16, weight: .bold))
                    .scaleEffect(dx < 0 && armed ? 1.25 : 0.9)
                    .opacity(dx < 0 ? 1 : 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Capsule().fill(dx >= 0 ? green : red).opacity(dx == 0 ? 0 : min(abs(dx) / 40, 1)))
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: armed)

            content
                .offset(x: dx)
        }
        .frame(height: 54)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Capsule())
        .onTapGesture(perform: onOpen)
        .simultaneousGesture(swipe)
    }

    private var content: some View {
        let tint = flashing ? 1 : progress * (r.done ? 0.35 : 0.9)
        return HStack(spacing: 10) {
            Button { complete() } label: {
                Image(systemName: looksDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(flashing || (armed && dx > 0) ? .white : (r.done ? green : Palette.inkSoft))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            Image(systemName: r.icon).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint > 0.6 ? .white : Palette.inkSoft)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.title).font(.system(size: 14, weight: .bold))
                    .foregroundStyle(tint > 0.6 ? .white : Palette.ink)
                    .strikethrough(looksDone, color: tint > 0.6 ? .white : Palette.inkSoft)
                    .lineLimit(1)
                Text(r.subtitle).font(.system(size: 11.5))
                    .foregroundStyle(tint > 0.6 ? .white.opacity(0.85) : Palette.inkSoft)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(r.time).font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint > 0.6 ? .white : Palette.inkSoft)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                Capsule().fill(.white.opacity(r.done ? 0.5 : 0.88))
                Capsule().fill(green.opacity(tint))
            }
        )
        .opacity(r.done && !flashing && dx == 0 ? 0.62 : 1)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in
                if tracking == nil { tracking = abs(v.translation.width) > abs(v.translation.height) * 1.2 }
                guard tracking == true, !flashing else { return }
                let w = v.translation.width
                // A little resistance past the complete line, none towards delete.
                dx = w > completeAt ? completeAt + (w - completeAt) * 0.35 : w
                let past = w > 0 ? w >= completeAt : -w >= deleteAt
                if past != armed {
                    armed = past
                    if past { onThreshold() }
                }
            }
            .onEnded { _ in
                defer { tracking = nil }
                guard tracking == true, !flashing else { return }
                if armed && dx > 0 {
                    armed = false
                    complete()
                } else if armed && dx < 0 {
                    armed = false
                    withAnimation(.easeIn(duration: 0.18)) { dx = -width - 40 }
                    Task {
                        try? await Task.sleep(for: .seconds(0.18))
                        onDelete()
                    }
                } else {
                    armed = false
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { dx = 0 }
                }
            }
    }

    /// Flashes green and struck through for a beat, then tells the tray, which moves it under Done.
    private func complete() {
        guard !flashing else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.65)) {
            flashing = true
            dx = 0
        }
        onComplete(!r.done)
    }
}

// MARK: A reminder's details: like an event, with no stakes

struct ReminderDetail: View {
    let isNew: Bool
    /// The promises it can belong to.
    let plans: [String]
    let onSave: (Reminder) -> Void
    let onDelete: () -> Void
    @State private var r: Reminder
    @FocusState private var titleFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(reminder: Reminder, isNew: Bool, plans: [String], onSave: @escaping (Reminder) -> Void, onDelete: @escaping () -> Void) {
        _r = State(initialValue: reminder)
        self.isNew = isNew
        self.plans = plans
        self.onSave = onSave
        self.onDelete = onDelete
    }

    private var hasTime: Binding<Bool> {
        Binding(get: { r.minutes != nil }, set: { r.minutes = $0 ? (r.minutes ?? 9 * 60) : nil })
    }

    private var time: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: (r.minutes ?? 540) / 60, minute: (r.minutes ?? 540) % 60, second: 0, of: .now) ?? .now
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            r.minutes = (c.hour ?? 9) * 60 + (c.minute ?? 0)
        })
    }

    private var repeatOptions: [String] { ["Every day", "Every \(Week.names[r.day])", "Every month"] }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What to remember", text: $r.title)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .focused($titleFocused)
                        .submitLabel(.done)
                        .onSubmit(save)
                    TextField("Notes", text: $r.note, axis: .vertical)
                        .lineLimit(2...6)
                }
                Section {
                    Picker("Day", selection: $r.day) {
                        ForEach(Week.dates.indices, id: \.self) { d in
                            Text(d == 0 ? "Today" : d == 1 ? "Tomorrow" : "\(Week.names[d]) \(Week.dates[d])").tag(d)
                        }
                    }
                    Toggle("Time", isOn: hasTime.animation())
                    if r.minutes != nil {
                        DatePicker("Remind me at", selection: time, displayedComponents: .hourAndMinute)
                    }
                    Picker("Repeats", selection: $r.repeats) {
                        Text("Never").tag(String?.none)
                        ForEach(repeatOptions, id: \.self) { Text($0).tag(Optional($0)) }
                        if let current = r.repeats, !repeatOptions.contains(current) { Text(current).tag(Optional(current)) }
                    }
                } footer: {
                    Text(r.minutes == nil ? "With no time, it's in the morning summary for that day." : "You'll get a notification at \(r.time).")
                }
                Section {
                    Picker("For", selection: $r.plan) {
                        Text("Just me").tag(String?.none)
                        ForEach(plans, id: \.self) { Text($0).tag(Optional($0)) }
                    }
                } footer: {
                    Text("Reminders never count toward clearing your day or your streak.")
                }
                if !isNew {
                    Section {
                        Button(r.done ? "Mark not done" : "Mark done") { r.done.toggle(); save() }
                        Button("Delete reminder", role: .destructive) { dismiss(); onDelete() }
                    }
                }
            }
            .navigationTitle(isNew ? "New reminder" : "Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Done", action: save)
                        .disabled(r.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { if isNew { titleFocused = true } }
        }
        .presentationDetents(isNew ? [.medium, .large] : [.large])
    }

    private func save() {
        guard !r.title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        onSave(r)
        dismiss()
    }
}
