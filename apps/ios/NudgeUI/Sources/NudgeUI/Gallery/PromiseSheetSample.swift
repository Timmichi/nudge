import SwiftUI

/// A promise's sheet as the board draws it (frames `Sheet/details · promise`, `· swiped up` and `· editing`), for
/// previews and the gallery: the maroon eyebrow, the words as the title, the grouped card, then the details and who
/// below the fold. Turning the time opens the wheel's row; a change shows "Saved · Undo", and the buttons stay (edit
/// in place, Tim 2026-12-16).
public struct PromiseSheetSample: View {
    @State private var title = "Basketball with Sam"
    @State private var timeOpen = false
    /// The wheel opens on the promise's own time.
    @State private var time = Self.sixPM
    private static let sixPM = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now) ?? .now

    public init() {}

    public var body: some View {
        NudgeSheet(
            eyebrow: "Promise · Sam", eyebrowEnd: "· Today", eyebrowTint: NudgeColor.maroon, editableTitle: $title,
            titlePrompt: "What will you do?",
            saveLine: time == Self.sixPM ? nil : .saved(undo: { time = Self.sixPM })
        ) {
            Label("Renews your rhythm with Sam", systemImage: "arrow.triangle.2.circlepath")
                .font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.blueText)
            FieldGroup {
                FieldRow(systemImage: "calendar", value: "Today", trailing: .locked)
                Button {
                    timeOpen.toggle()
                } label: {
                    FieldRow(systemImage: "clock", value: "6 PM", trailing: timeOpen ? .done : .link("Change"))
                }
                .buttonStyle(.plain)
                if timeOpen {
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
                        .shownWholeInSheet()
                }
                FieldRow(systemImage: "cup.and.saucer", label: "Counts as", value: "Meet up")
            }
        } more: {
            FieldGroup {
                NudgeField("Details") { Text("Bring the good ball. Court by the library.") }
                NudgeField("Place") { Text("Optional").foregroundStyle(NudgeColor.quiet) }
            }
            HStack(spacing: NudgeSpace.s) {
                PersonChip([.sam], size: .card)
                AddFriendButton(showsLabel: true) {}
            }
            Label("Only you see this. Nobody on it is told.", systemImage: "lock").font(NudgeFont.rowStatus)
                .foregroundStyle(NudgeColor.inkSoft)
        } footer: {
            NudgeButton("Already showed up", systemImage: "checkmark") {}
            NudgeButton("I can't make it", systemImage: "xmark", kind: .setAside) {}
        }
    }
}

#Preview("Promise sheet") {
    @Previewable @State var shown = true
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown) { PromiseSheetSample() }
}
