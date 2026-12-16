import SwiftUI

/// Rows grouped in one white card, with a hairline between them (board "Exploring · one-tap promise and the promise
/// sheet", decided 2026-12-15): a promise's day, time and Counts as in one card, its details and place in another.
/// `FieldRow`s and `NudgeField`s that are its rows drop their own box, so the card is the only edge; anything nested in
/// them, or a sheet a row presents, keeps its own. Anything else in it (the time wheel under its open row) sits on the
/// card as it is.
public struct FieldGroup<Content: View>: View {
    let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    row.overlay(alignment: .top) {
                        if index > 0 { Rectangle().fill(NudgeColor.chipEdge).frame(height: 1) }
                    }
                }
            }
        }
        // For its rows; each row's `fieldBox()` turns it off again for what's nested in it.
        .environment(\.inFieldGroup, true)
        .background(NudgeColor.paper, in: card)
        .clipShape(card)
        .overlay(card.strokeBorder(NudgeColor.chipEdge))
    }

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: NudgeRadius.row) }
}

extension EnvironmentValues {
    /// Inside a `FieldGroup`: a row or field draws no box of its own.
    @Entry var inFieldGroup = false
}

/// Every state of a group, for previews, the gallery and the snapshot tests: the promise's card on its day (the day
/// locked), before its day with the time wheel's row open, and its details and place.
public struct FieldGroupStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
            FieldGroup {
                FieldRow(systemImage: "calendar", value: "Today", trailing: .locked)
                FieldRow(systemImage: "clock", value: "6 PM")
                FieldRow(systemImage: "cup.and.saucer", label: "Counts as", value: "Meet up")
            }
            FieldGroup {
                FieldRow(systemImage: "calendar", value: "Sat, Dec 19", trailing: .link("Move"))
                FieldRow(systemImage: "clock", value: "6 PM", trailing: .done)
                // Where the time wheel goes; the wheel itself is the system's.
                Text("The time wheel").font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                    .frame(maxWidth: .infinity, minHeight: 132)
                FieldRow(systemImage: "cup.and.saucer", label: "Counts as", value: "Meet up")
            }
            FieldGroup {
                NudgeField("Details") { Text("Bring the good ball. Court by the library.") }
                NudgeField("Place") { Text("Optional").foregroundStyle(NudgeColor.quiet) }
            }
        }
    }
}

#Preview("Field group") {
    ScrollView { FieldGroupStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
}

#Preview("Field group, dark") {
    ScrollView { FieldGroupStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}
