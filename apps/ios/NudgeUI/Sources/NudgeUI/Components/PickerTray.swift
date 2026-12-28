import SwiftUI

/// The tray that picks a chat card's day, time or who (spec 010, "Changing a card by hand"; board "Exploring · editing a
/// chat card in place", frames 7 to 9): the `EditBar` with × and ✓, over the picker, in the keyboard's place and at its
/// height, so going from typing to a picker moves nothing. A picker taller than that (the day picker's month) grows the
/// tray upward over the chat instead of pushing it. The screen puts it at the bottom edge, under the home indicator.
public struct PickerTray<Picker: View>: View {
    let title: String
    let detail: String
    let systemImage: String
    let height: CGFloat
    let cancel: () -> Void
    let keep: () -> Void
    let picker: Picker

    /// The keyboard's height on a 402-point iPhone, for before a keyboard has shown.
    public static var keyboardHeight: CGFloat { 322 }

    /// - Parameters:
    ///   - title: "Changing the day", "Changing the time", "Changing who it's for".
    ///   - detail: what's picked and what it was ("Sat, Dec 19 · was Fri, Dec 18", "Was 7:00 PM").
    ///   - height: the least the whole tray takes, bar included: the height of what it replaces (the chips, the box and
    ///     the keyboard), so its top sits where the chips were and the chat doesn't move (from /code-review).
    ///   - systemImage: the bar's mark (`EditBar`).
    ///   - cancel: ×: the part goes back as it was.
    ///   - keep: ✓: keeps what's picked.
    public init(
        title: String, detail: String, systemImage: String = "pencil", height: CGFloat, cancel: @escaping () -> Void,
        keep: @escaping () -> Void, @ViewBuilder picker: () -> Picker
    ) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.height = height
        self.cancel = cancel
        self.keep = keep
        self.picker = picker()
    }

    public var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
        VStack(spacing: 0) {
            // As the tray glides to another height, a × or ✓ just tapped moves with the bar instead of coming loose.
            EditBar(title: title, detail: detail, systemImage: systemImage, cancel: cancel, keep: keep).geometryGroup()
            picker
                .padding(.horizontal, NudgeSheetSpace.side).padding(.top, NudgeSpace.m).padding(.bottom, NudgeSpace.xxl)
        }
        .frame(maxWidth: .infinity, minHeight: height, alignment: .top)
        .clipShape(shape)
        .background(
            shape.fill(NudgeColor.softPage).shadow(color: NudgeColor.softShadow.opacity(0.6), radius: 10, y: -4)
        )
        .overlay(shape.strokeBorder(NudgeColor.maroon, lineWidth: 1.5))
    }
}

/// The trays the board draws: the day, the time and who, for previews, the gallery and the snapshot tests. The time
/// wheel is iOS's own and isn't drawn off screen.
public struct PickerTrayStates: View {
    @State private var day = "2026-12-19"
    @State private var time = Calendar.current.date(from: DateComponents(hour: 19, minute: 30)) ?? .now
    /// Four, so the row fits the snapshot's width without scrolling.
    private static let friends = ["Noah", "Sam", "Priya", "Leo"].map { Bubble.Person(name: $0) }

    let withDay: Bool

    /// - Parameter withDay: off for the snapshot test, to keep its picture under the repo's 200 KB; the day picker has
    ///   its own.
    public init(withDay: Bool = true) { self.withDay = withDay }

    public var body: some View {
        VStack(spacing: NudgeSpace.xl) {
            if withDay {
                tray("Changing the day", "Sat, Dec 19 · was Fri, Dec 18") {
                    DayPicker(selection: $day, today: "2026-12-07", plans: DayPickerStates.plans, listOpen: true)
                }
            }
            tray("Changing the time", "Was 7:00 PM") {
                VStack(spacing: NudgeSpace.s) {
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel).labelsHidden()
                        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: 216).clipped()
                    NudgeButton("Remove the time", kind: .quiet) {}
                }
            }
            tray("Changing who it's for", "Was Noah") {
                VStack(alignment: .leading, spacing: NudgeSpace.m) {
                    FacePicker(
                        faces: Self.friends.map {
                            .init(id: $0.name, person: $0, state: ["Noah", "Sam"].contains($0.name) ? .picked : .plain)
                        }
                    ) { _ in }.scrolling(false)
                    Text("Only you see this. Nobody on it is told.").font(NudgeFont.rowStatus)
                        .foregroundStyle(NudgeColor.inkSoft)
                    // The words still name a friend taken off.
                    RemoveTheName {}
                }
            }
        }
    }

    private func tray(_ title: String, _ detail: String, @ViewBuilder _ picker: () -> some View) -> some View {
        PickerTray(
            title: title, detail: detail, height: PickerTray<EmptyView>.keyboardHeight, cancel: {}, keep: {},
            picker: picker)
    }
}

/// Who is "he"? (drawing "Tray", approved 2026-12-26): nothing picked, Noah picked, then Not a friend. For the gallery
/// and the snapshot tests.
public struct WhoNoGuessStates: View {
    let scrolls: Bool
    let names: [String]

    /// - Parameters:
    ///   - scrolls: off for the snapshot test, which can't draw a scroll view.
    ///   - names: the friends after Not a friend. Three fit the snapshot's width.
    public init(scrolls: Bool = true, names: [String] = ["Leo", "Noah", "Priya"]) {
        self.scrolls = scrolls
        self.names = names
    }

    public var body: some View {
        VStack(spacing: NudgeSpace.xl) {
            tray("Pick a friend, or Not a friend", picked: nil)
            tray("Noah", picked: "Noah")
            tray("Not a friend", picked: "not_a_friend")
        }
        .environment(\.editBarFits, true)
    }

    private func tray(_ detail: String, picked: String?) -> some View {
        let friends = names.map {
            FacePicker.Face(id: $0, person: Bubble.Person(name: $0), state: picked == $0 ? .picked : .plain)
        }
        let first = FacePicker.Face.notAFriend(
            id: "not_a_friend", state: picked == "not_a_friend" ? .picked : .plain)
        return PickerTray(
            title: "Who is \"he\"?", detail: detail, height: 0, cancel: {}, keep: {},
            picker: {
                FacePicker(faces: [first] + friends) { _ in }.scrolling(scrolls)
            })
    }
}

#Preview("Picker tray: the day, the time, who") {
    ScrollView { PickerTrayStates() }.nudgeSoftPage()
}

#Preview("Picker tray, dark") {
    ScrollView { PickerTrayStates() }.nudgeSoftPage().preferredColorScheme(.dark)
}
