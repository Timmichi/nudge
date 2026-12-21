import SwiftUI

/// What Nudge knows about a friend, on their page (spec 015, "What Nudge knows"; board "Friend/about · What Nudge
/// knows" and "removed one", approved 2026-12-20): lasting facts, each from one of your lines (the arrow opens it),
/// then patterns code counts from the last 90 days. × removes one for good. Under the card, a way to tell Nudge more,
/// and every line tagged to them.
public struct NudgeKnows: View {
    let name: String
    let items: [KnownItem]
    let lineCount: Int
    let act: (NudgeKnowsAction) -> Void

    /// - Parameters:
    ///   - name: the friend's plain name ("Noah"), or nil for your own page.
    ///   - items: facts first, then patterns, as the server lists them.
    ///   - lineCount: how many lines are tagged to them; 0 hides the row.
    public init(name: String?, items: [KnownItem], lineCount: Int, act: @escaping (NudgeKnowsAction) -> Void) {
        self.name = name ?? "you"
        self.items = items
        self.lineCount = lineCount
        self.act = act
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            if !items.isEmpty {
                SettingsGroup("What Nudge knows about \(name)") {
                    ForEach(items) { item in row(item) }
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
            Button {
                act(.remove(item.id))
            } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(NudgeColor.inkSoft)
                    .frame(width: 30, height: 30).background(Circle().fill(NudgeColor.ink.opacity(0.05)))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \u{201C}\(item.text)\u{201D}")
        }
        .padding(.vertical, 1)
    }
}

extension NudgeKnows {
    /// The fact or pattern, and under it where it came from; a fact's ends in ↗, which opens its line.
    fileprivate func words(_ item: KnownItem) -> some View {
        let source =
            item.kind == .fact ? Text("\(item.source) \(Image(systemName: "arrow.up.right"))") : Text(item.source)
        return VStack(alignment: .leading, spacing: 1) {
            Text(item.text).font(NudgeFont.body(15, .semibold, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
            source.font(NudgeFont.body(12, .regular, relativeTo: .caption)).foregroundStyle(NudgeColor.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}

/// One thing Nudge knows: a lasting fact from one of your lines, or a pattern counted from your history.
public struct KnownItem: Identifiable, Sendable {
    public enum Kind: Sendable { case fact, pattern }

    public let id: String
    public let kind: Kind
    /// "Noah's sister is Lena", "You mostly text Noah".
    public let text: String
    /// Where it came from: "From your note, Tue Nov 24", "Added by you · from your note, Thu Nov 19", "From your last
    /// 90 days".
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
    /// Gone for good: the AI never gets it again; the line stays on its page.
    case remove(String)
    /// The action bar's box, to tell Nudge something about them.
    case tellMore
    /// Every line tagged to them, newest first.
    case openLines
}

/// The board's two frames (What Nudge knows, then with one removed), for the gallery, the previews and the snapshot
/// test.
public struct NudgeKnowsStates: View {
    let firstOnly: Bool

    /// - Parameter firstOnly: only the full card, for the large text snapshot (all three at that size are a picture
    ///   over the 200 KB limit for images in git).
    public init(firstOnly: Bool = false) {
        self.firstOnly = firstOnly
    }

    private static let all: [KnownItem] = [
        .init(id: "1", .fact, "Noah's sister is Lena", source: "From your note, Tue Nov 24"),
        .init(id: "2", .fact, "Noah is training for a half marathon", source: "From your note, Sat Dec 12"),
        .init(id: "3", .fact, "Noah doesn't drink", source: "Added by you · from your note, Thu Nov 19"),
        .init(id: "4", .pattern, "You mostly text Noah", source: "From your last 90 days"),
        .init(id: "5", .pattern, "Usually Saturdays", source: "From your last 90 days"),
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
            NudgeKnows(name: "Noah", items: Self.all, lineCount: 12) { _ in }
            if !firstOnly {
                NudgeKnows(name: "Noah", items: Self.all.filter { $0.id != "2" }, lineCount: 12) { _ in }
                NudgeKnows(name: "Jeun", items: [], lineCount: 0) { _ in }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("What Nudge knows") {
    ScrollView { NudgeKnowsStates().padding(20) }.nudgeSoftPage()
}

#Preview("What Nudge knows, dark") {
    ScrollView { NudgeKnowsStates().padding(20) }.nudgeSoftPage().preferredColorScheme(.dark)
}
