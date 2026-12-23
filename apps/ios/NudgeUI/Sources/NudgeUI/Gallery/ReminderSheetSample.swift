import SwiftUI

/// The reminder card made by hand, as the board "Exploring · quick reminders" draws it, for previews and the
/// simulator's screenshots (`-today -reminder`): the eyebrow, the words as the title, the fields, then the footer.
/// "+ Details" opens Details, so the card's one height can be tried.
public struct ReminderSheetSample: View {
    @State private var what = "See Noah before he leaves"
    @State private var details = ""
    @State private var showsNoah = true
    @State private var showsDetails = false
    @FocusState private var detailsTyping: Bool

    public init() {}

    public var body: some View {
        NudgeSheet(
            eyebrow: "New reminder", editableTitle: $what, titlePrompt: reminderWhatPrompt,
            titleLimit: .reminder
        ) {
            ReminderFields(
                details: $details, day: "Sun, Mar 28",
                pings: [ReminderPingLine(sentence: "Pings you a week before", when: "Sun, Mar 21 at 9 AM")], lit: nil,
                who: showsNoah ? .noah : nil, showsDetails: showsDetails, detailsTyping: $detailsTyping, changeDay: {},
                changePing: { _ in }, addPing: {}, removeWho: { showsNoah = false },
                addDetails: {
                    showsDetails = true
                    detailsTyping = true
                })
        } footer: {
            ReminderCardButtons(place: .sheet, canSave: !what.isEmpty, save: {}, other: {})
        }
    }
}

#Preview("Reminder sheet") {
    @Previewable @State var shown = true
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown) { ReminderSheetSample() }
}
