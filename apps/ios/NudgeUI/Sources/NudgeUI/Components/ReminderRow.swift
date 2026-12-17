import SwiftUI

/// One reminder in Today's tray (the approved `ReminderRow` design, 2026-11-28; tray frame "ReminderTray · open",
/// 2026-12-14): a box to tick, the friend's face (none for Just me), what, a quiet line under it, and on the right its
/// time, or its day when that isn't today ("Sun"). Drawn only: the tray's screen adds the swipes, the tap that opens
/// the card and the menu (`ReminderRowMenu`). Ticking acts at once; the screen shows the Undo toast.
public struct ReminderRow: View {
    let what: String
    let detail: String?
    let when: String
    let person: Bubble.Person?
    let done: Bool
    let tick: () -> Void

    /// - Parameters:
    ///   - detail: the quiet line under it ("For Noah", "Basketball with Sam"); nil for none.
    ///   - when: "6 PM", or its day when that isn't today ("Sun").
    ///   - person: the friend whose face shows; nil for Just me.
    ///   - done: ticked, for the moment before it leaves the tray.
    public init(
        what: String, detail: String? = nil, when: String, person: Bubble.Person?, done: Bool = false,
        tick: @escaping () -> Void
    ) {
        self.what = what
        self.detail = detail
        self.when = when
        self.person = person
        self.done = done
        self.tick = tick
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack(spacing: 10) {
                tickBox
                if let person { PersonPhoto(name: person.name, photo: person.photo, size: 26) }
                VStack(alignment: .leading, spacing: 1) {
                    title
                    if let detail {
                        Text(detail).font(NudgeFont.body(12, .regular, relativeTo: .caption))
                            .foregroundStyle(NudgeColor.inkSoft).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(when).font(NudgeFont.body(12, .bold, relativeTo: .caption)).foregroundStyle(NudgeColor.ink)
                    .fixedSize()
            }
        }
        .padding(.vertical, NudgeSpace.s).padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NudgeColor.trayRow, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .contentShape(RoundedRectangle(cornerRadius: NudgeRadius.field))
    }

    /// What it is; struck through once ticked.
    private var title: some View {
        Text(what).foregroundStyle(done ? NudgeColor.inkSoft : NudgeColor.ink)
            .font(NudgeFont.body(14, .bold, relativeTo: .subheadline)).strikethrough(done, color: NudgeColor.inkSoft)
    }

    /// The round box: empty, or ticked in sage.
    private var tickBox: some View {
        Button {
            // Ticked, it waits to leave; a second tap mustn't tick it again (Undo is on the toast). Not `.disabled`,
            // which would fade the sage tick.
            if !done { tick() }
        } label: {
            Group {
                if done {
                    Image(systemName: "checkmark").font(NudgeFont.body(11, .heavy, relativeTo: .caption2))
                        .foregroundStyle(NudgeColor.onFill)
                        .frame(width: 22, height: 22).background(NudgeColor.sage, in: Circle())
                } else {
                    Circle().strokeBorder(NudgeColor.quiet, lineWidth: 1.5).frame(width: 22, height: 22)
                }
            }
            // Drawn 22 pt; the tap area is the full 44.
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-11)
        .accessibilityLabel(done ? "Done" : "Mark done")
        .accessibilityValue(what)
    }
}

/// A reminder's menu in the tray (frame `UpNext/reminder-menu · make it a promise`): Make it a promise, Done, Edit,
/// Delete. Put it in the row's `.contextMenu`.
public struct ReminderRowMenu: View {
    let makePromise: () -> Void
    let done: () -> Void
    let edit: () -> Void
    let delete: () -> Void

    public init(
        makePromise: @escaping () -> Void, done: @escaping () -> Void, edit: @escaping () -> Void,
        delete: @escaping () -> Void
    ) {
        self.makePromise = makePromise
        self.done = done
        self.edit = edit
        self.delete = delete
    }

    public var body: some View {
        Button("Make it a promise", systemImage: "hand.raised", action: makePromise)
        Button("Done", systemImage: "checkmark.circle", action: done)
        Button("Edit", systemImage: "pencil", action: edit)
        Button("Delete", systemImage: "trash", role: .destructive, action: delete)
    }
}

/// Every state of the tray and its rows, for previews, the gallery and the snapshot tests: today's tray with a friend's
/// reminder at its time, one on another day ("Sun"), Just me, and one just ticked; then the empty tray with
/// notifications off.
public struct ReminderTrayStates: View {
    public init() {}

    public var body: some View {
        VStack(spacing: NudgeSpace.xl) {
            ReminderTray(count: 4, add: {}, onClose: {}) {
                ReminderRow(what: "Pick up Sam's jersey", detail: "For Sam", when: "6 PM", person: .sam, tick: {})
                ReminderRow(what: "Buy a card for Mom", detail: "For Mom", when: "Sun", person: .mom, tick: {})
                ReminderRow(what: "Gym", detail: "Just me", when: "7 PM", person: nil, tick: {})
                ReminderRow(what: "Call the dentist", when: "9 AM", person: nil, done: true, tick: {})
            }
            ReminderTray(count: 0, notificationsOff: true, add: {}, onClose: {}) { EmptyView() }
        }
    }
}

#Preview("Reminders tray") {
    ScrollView { ReminderTrayStates().padding(NudgeChrome.side) }.nudgeSky()
}

#Preview("Reminders tray, dark") {
    ScrollView { ReminderTrayStates().padding(NudgeChrome.side) }.nudgeSky().preferredColorScheme(.dark)
}

#Preview("Reminders tray, largest text") {
    ScrollView { ReminderTrayStates().padding(NudgeChrome.side) }.nudgeSky().dynamicTypeSize(.accessibility3)
}

#Preview("A row's menu") {
    ReminderRow(what: "See Noah before he leaves", detail: "For Noah", when: "9 AM", person: .noah, tick: {})
        .contextMenu { ReminderRowMenu(makePromise: {}, done: {}, edit: {}, delete: {}) }
        .padding(NudgeChrome.side).nudgeSky()
}
