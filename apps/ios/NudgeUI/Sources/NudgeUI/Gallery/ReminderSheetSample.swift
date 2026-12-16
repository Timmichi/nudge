import SwiftUI

/// The reminder card made by hand, as frame `Sheet/new-reminder · for a friend` draws it, for previews and the
/// simulator's screenshots (`-today -reminder`): the eyebrow, the fields, then the footer. "+ Add another time" adds a
/// ping, so the two-ping look can be tried.
public struct ReminderSheetSample: View {
    @State private var what = "See Noah before he leaves"
    @State private var details = "He leaves for Indonesia around Mar 28. Ask what he wants to do before he goes."
    @State private var pings = ["Sat, Mar 21 · 9 AM"]

    public init() {}

    public var body: some View {
        NudgeSheet(eyebrow: ReminderFor.friend(.noah).eyebrow) {
            ReminderFields(
                what: $what, details: $details, pings: pings, happens: "Sat, Mar 28", who: .friend(.noah),
                changePing: { _ in }, addPing: { pings.append("Fri, Mar 27 · 6 PM") }, changeHappens: {},
                changeWho: {})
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
