import SwiftUI

/// What Nudge knows about a friend, on their page (spec 015, "What Nudge knows"; board "Friend/about · What Nudge
/// knows" and "removed one", approved 2026-12-20): lasting facts, each from one of your lines (the arrow opens it),
/// then patterns code counts from the last 90 days. × takes one off: a fact with Undo, a pattern for good. Under the card,
/// a way to tell Nudge more, and every line tagged to them.
public struct NudgeKnows: View {
    let name: String
    let items: [KnownItem]
    let lineCount: Int
    /// How many show before "See all"; nil for all of them.
    let first: Int?
    let act: (NudgeKnowsAction) -> Void
    @State private var showsAll = false

    /// - Parameters:
    ///   - name: the friend's plain name ("Noah"), or nil for your own page.
    ///   - items: facts first, then patterns, as the server lists them.
    ///   - lineCount: how many lines are tagged to them; 0 hides the row.
    ///   - first: how many show before "See all 8"; nil shows all of them.
    public init(
        name: String?, items: [KnownItem], lineCount: Int, first: Int? = nil, act: @escaping (NudgeKnowsAction) -> Void
    ) {
        self.name = name ?? "you"
        self.items = items
        self.lineCount = lineCount
        self.first = first
        self.act = act
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            if !items.isEmpty {
                SettingsGroup("What Nudge knows about \(name)") {
                    ForEach(shown) { item in row(item) }
                    if shown.count < items.count {
                        SettingsRow("See all \(items.count)") { withAnimation(NudgeMotion.settle) { showsAll = true } }
                    }
                }
            }
            Button {
                act(.tellMore)
            } label: {
                Label("Tell Nudge something about \(name)", systemImage: "plus")
                    .font(NudgeFont.body(15, .semibold, relativeTo: .subheadline)).foregroundStyle(NudgeColor.inkSoft)
                    .padding(.horizontal, NudgeSpace.s).frame(minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if lineCount > 0 {
                SettingsGroup {
                    Button {
                        act(.openLines)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "note.text").font(.system(size: 15, weight: .semibold))
                            Text(lineCount == 1 ? "1 line about \(name)" : "\(lineCount) lines about \(name)")
                                .font(NudgeFont.body(15, .bold, relativeTo: .body))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(NudgeColor.quiet)
                        }
                        .foregroundStyle(NudgeColor.ink).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var shown: [KnownItem] {
        guard let first, !showsAll else { return items }
        return Array(items.prefix(first))
    }

    private func row(_ item: KnownItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.kind == .fact ? "note.text" : "chart.bar")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(NudgeColor.quiet).frame(width: 18)
                .accessibilityHidden(true)
            // Only a fact has a line to open; a pattern is plain words, never a dimmed button.
            if item.kind == .fact {
                Button {
                    act(.openLine(item.id))
                } label: {
                    words(item)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens your note")
            } else {
                words(item).accessibilityElement(children: .combine)
            }
            RemoveKnown(item.text) { act(.remove(item.id)) }
        }
    }
}

extension NudgeKnows {
    /// The fact or pattern, and under it where it came from; a fact's ends in ↗, which opens its line. The room above
    /// and below is `SettingsRow`'s, so the rows match the card above them on the friend's page.
    fileprivate func words(_ item: KnownItem) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(item.text).font(NudgeFont.body(15, .semibold, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
            source(item).font(NudgeFont.body(12, .regular, relativeTo: .caption)).foregroundStyle(NudgeColor.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, NudgeSpace.m).contentShape(Rectangle())
    }

    /// The arrow wraps together with the date before it ("Dec 20 ↗"), never alone on a line.
    private func source(_ item: KnownItem) -> Text {
        guard item.kind == .fact else { return Text(item.source) }
        var words = item.source
        if let space = words.lastIndex(of: " ") { words.replaceSubrange(space...space, with: "\u{00A0}") }
        return Text("\(words)\u{00A0}\(Image(systemName: "arrow.up.right"))")
    }
}

/// One thing Nudge knows: a lasting fact from one of your lines, or a pattern counted from your history.
public struct KnownItem: Identifiable, Sendable {
    public enum Kind: Sendable { case fact, pattern }

    public let id: String
    public let kind: Kind
    /// "Noah's sister is Lena", "You mostly text Noah".
    public let text: String
    /// Where it came from: "From your note, Tue Nov 24", "Added by you, Thu Nov 19", "From your last 90 days".
    public let source: String

    public init(id: String, _ kind: Kind, _ text: String, source: String) {
        self.id = id
        self.kind = kind
        self.text = text
        self.source = source
    }
}

/// What a tap on What Nudge knows asks for. Ids are `KnownItem.id`.
public enum NudgeKnowsAction: Equatable, Sendable {
    /// The line a fact came from, on its day's page.
    case openLine(String)
    /// The AI doesn't get it any more. A fact's line stays in your note, marked "Nudge won't use this".
    case remove(String)
    /// The action bar's box, to tell Nudge something about them.
    case tellMore
    /// Every line tagged to them, newest first.
    case openLines
}

/// The board's two frames (What Nudge knows, then with one removed), for the gallery, the previews and the snapshot
/// test.
public struct NudgeKnowsStates: View {
    public init() {}

    static let all: [KnownItem] = [
        .init(id: "1", .fact, "Noah's sister is Lena", source: "From your note, Tue Nov 24"),
        .init(id: "2", .fact, "Noah is training for a half marathon", source: "From your note, Sat Dec 12"),
        .init(id: "3", .fact, "Noah doesn't drink", source: "Added by you, Thu Nov 19"),
        .init(id: "4", .pattern, "You mostly text Noah", source: "From your last 90 days"),
        .init(id: "5", .pattern, "Usually Saturdays", source: "From your last 90 days"),
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
            NudgeKnows(name: "Noah", items: Self.all, lineCount: 12) { _ in }
            NudgeKnows(name: "Noah", items: Self.all.filter { $0.id != "2" }, lineCount: 12) { _ in }
            NudgeKnows(name: "Jeun", items: [], lineCount: 0) { _ in }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Only the first 2 with "See all 5" under them, then as many as fit without it, for the preview and the snapshot test.
public struct NudgeKnowsFirstStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
            NudgeKnows(name: "Noah", items: NudgeKnowsStates.all, lineCount: 0, first: 2) { _ in }
            NudgeKnows(name: "Noah", items: Array(NudgeKnowsStates.all.prefix(2)), lineCount: 0, first: 2) { _ in }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The rows with short and long words, for the previews and the snapshot test. At the largest text sizes, the short ones.
public struct NudgeKnowsRowStates: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    public init() {}

    private static let items: [KnownItem] = [
        .init(id: "1", .fact, "Doesn't eat pork", source: "Added by you, Sun Dec 20"),
        .init(
            id: "2", .fact,
            "Noah works nights at the hospital until the end of March, so mornings are bad and Sunday afternoons are the "
                + "best time to call him", source: "Added by you, Wed Dec 23"),
        .init(id: "3", .fact, "Has a dog called Biscuit", source: "From your note, Mon Dec 21"),
        .init(id: "4", .pattern, "Usually Saturdays", source: "From your last 90 days"),
    ]

    public var body: some View {
        let short = Self.items.filter { ["1", "4"].contains($0.id) }
        NudgeKnows(name: "Noah", items: typeSize.isAccessibilitySize ? short : Self.items, lineCount: 0) { _ in }
    }
}

#Preview("What Nudge knows") {
    ScrollView { NudgeKnowsStates().padding(20) }.nudgeSoftPage()
}

#Preview("What Nudge knows, the first 2") {
    ScrollView { NudgeKnowsFirstStates().padding(20) }.nudgeSoftPage()
}

#Preview("What Nudge knows, long words") {
    ScrollView { NudgeKnowsRowStates().padding(20) }.nudgeSoftPage()
}

#Preview("What Nudge knows, largest text") {
    ScrollView { NudgeKnowsRowStates().padding(20) }.nudgeSoftPage().dynamicTypeSize(.accessibility5)
}

#Preview("What Nudge knows, dark") {
    ScrollView { NudgeKnowsStates().padding(20) }.nudgeSoftPage().preferredColorScheme(.dark)
}
