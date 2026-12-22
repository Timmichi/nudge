import SwiftUI

/// The reminder card made by hand, as the board "Exploring · quick reminders" draws it, for previews and the
/// simulator's screenshots (`-today -reminder`): the eyebrow, the fields, then the footer. "+ Details" opens Details,
/// so the card's one height can be tried.
public struct ReminderSheetSample: View {
    @State private var what = "See Noah before he leaves"
    @State private var details = ""
    @State private var showsDetails = false
    @FocusState private var whatTyping: Bool
    @FocusState private var detailsTyping: Bool

    public init() {}

    public var body: some View {
        NudgeSheet(eyebrow: ReminderFor.friend(.noah).eyebrow) {
            ReminderFields(
                what: $what, details: $details, time: "Sat, Mar 21 · 9 AM", happens: nil, who: .friend(.noah),
                showsDetails: showsDetails, whatTyping: $whatTyping, detailsTyping: $detailsTyping, onReturn: {},
                changeTime: {}, changeHappens: {}, changeWho: {},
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
