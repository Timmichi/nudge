import SwiftUI

/// The parts of a due friend's sheet, "Catch up with Leo" (spec 008; board "Tap the due bubble" and "I did it
/// earlier"): the friend at the top, the suggestion, what you did, and days in a grid.

/// A friend's face beside the sheet's heading and the line under it. "Saved · Undo" takes that line's place for its
/// moment, so nothing on the sheet moves.
public struct FriendSheetTop: View {
    let title: String
    let detail: String
    let name: String
    let photo: Image?
    let saveLine: SheetSaveLine?

    /// - Parameter name: first and last name, for the initials when there's no photo.
    public init(_ title: String, detail: String, name: String, photo: Image?, saveLine: SheetSaveLine? = nil) {
        self.saveLine = saveLine
        self.title = title
        self.detail = detail
        self.name = name
        self.photo = photo
    }

    public var body: some View {
        HStack(spacing: 14) {
            FriendFace(name: name, photo: photo, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NudgeFont.display(21, relativeTo: .title3)).foregroundStyle(NudgeColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(detail).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                    .opacity(saveLine == nil ? 1 : 0).accessibilityHidden(saveLine != nil)
                    .overlay(alignment: .leading) {
                        if let saveLine { SaveLineView(line: saveLine).transition(.opacity) }
                    }
            }
            .fixedSize(horizontal: false, vertical: true)
            .animation(NudgeMotion.settle, value: saveLine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The quiet line over a group in a sheet: "What did you do?".
public struct SheetGroup<Content: View>: View {
    let title: String
    let content: Content

    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(NudgeFont.body(14, .semibold, relativeTo: .subheadline))
                .foregroundStyle(NudgeColor.inkSoft).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Nudge's suggestion, the little alien beside it, with Try another idea under it, then Text and Call. A tap
/// on the words changes them, and nothing under them moves while you type.
public struct SuggestedWords<Words: View, Another: View, Reach: View>: View {
    let fromNudge: Bool
    /// The alien's space stays once it has stood there, so the words hold still when you type over its own.
    @State private var hasRoom: Bool
    let words: Words
    let another: Another
    let reach: Reach

    /// - Parameters:
    ///   - fromNudge: Nudge said these words, so the alien stands beside them. Not for your own, as on the bubble.
    ///   - words: the suggestion, or the field while it's being typed over.
    ///   - another: the dice's menu, drawn as `AnotherIdeaLabel`; nothing to show leaves no gap.
    ///   - reach: `TextOrCall`.
    public init(
        fromNudge: Bool = true, @ViewBuilder words: () -> Words, @ViewBuilder another: () -> Another,
        @ViewBuilder reach: () -> Reach
    ) {
        self.fromNudge = fromNudge
        _hasRoom = State(initialValue: fromNudge)
        self.words = words()
        self.another = another()
        self.reach = reach()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            HStack(spacing: NudgeSpace.s) {
                if fromNudge || hasRoom {
                    LittleNudge(height: 32).opacity(fromNudge ? 1 : 0).accessibilityHidden(true)
                        .animation(NudgeMotion.settle, value: fromNudge)
                }
                line.fixedSize(horizontal: false, vertical: true)
            }
            another
            reach
        }
        .onChange(of: fromNudge) { if fromNudge { hasRoom = true } }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NudgeSpace.l)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.card))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.card).strokeBorder(NudgeColor.line))
        .accessibilityElement(children: .contain)
    }

    private var line: some View {
        words.font(NudgeFont.body(16, .medium, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
    }
}

/// Text Leo and Call Leo, side by side, or one under the other when a long name or large text needs the room.
public struct TextOrCall: View {
    let name: String
    let text: () -> Void
    let call: () -> Void

    /// - Parameter name: the friend's first name.
    public init(name: String, text: @escaping () -> Void, call: @escaping () -> Void) {
        self.name = name
        self.text = text
        self.call = call
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            // Each half has the other button hidden behind it, so both have to fit in half the row, not only side by side.
            HStack(spacing: NudgeSheetSpace.buttonGap) {
                ZStack {
                    callButton.hidden()
                    textButton
                }
                ZStack {
                    textButton.hidden()
                    callButton
                }
            }
            .lineLimit(1)
            VStack(spacing: NudgeSheetSpace.buttonGap) {
                textButton
                callButton
            }
            .multilineTextAlignment(.center)
        }
    }

    private var textButton: some View {
        NudgeButton("Text \(name)", systemImage: "message", action: text)
    }

    private var callButton: some View {
        NudgeButton("Call \(name)", systemImage: "phone", kind: .soft, action: call)
    }
}

/// The dice and "Try another idea", on the nudge blue. It's the picture on the button; the screen gives it its menu.
public struct AnotherIdeaLabel: View {
    let rolling: Bool

    public init(rolling: Bool = false) { self.rolling = rolling }

    public var body: some View {
        HStack(spacing: 6) {
            if rolling {
                ProgressView().controlSize(.mini).tint(NudgeColor.blueText)
            } else {
                Image(systemName: "dice").foregroundStyle(NudgeColor.blueText).accessibilityHidden(true)
            }
            Text("Try another idea").foregroundStyle(NudgeColor.ink)
        }
        .font(NudgeFont.body(14, .bold, relativeTo: .subheadline))
        // Two lines at the largest text on a narrow phone, where one runs off the row.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, NudgeSpace.m)
        .frame(minHeight: 38)
        .background(NudgeColor.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: NudgeRadius.small + 2))
        // Drawn 38 pt tall; the row it sits in makes the tap area 44 and over.
        .contentShape(Rectangle().inset(by: -4))
    }
}

/// The ways to catch up, each with its stars: tap the one you did, or the one a promise counts as. The picked one
/// fills in maroon. It shows `waysToCatchUp`, and a picked one you've since turned off.
public struct WhatYouDid: View {
    let stars: [CountsAs: Int]
    let picked: CountsAs?
    let planned: Bool
    let pick: (CountsAs) -> Void
    @Environment(\.waysToCatchUp) private var ways
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.nudgeSheetIsOpen) private var sheetIsOpen

    /// - Parameters:
    ///   - stars: what each would add; one that would add none shows no star.
    ///   - planned: not done yet: "Call", where one you did says "Called".
    public init(
        stars: [CountsAs: Int] = CountsAs.worth, picked: CountsAs? = nil, planned: Bool = false,
        pick: @escaping (CountsAs) -> Void
    ) {
        self.stars = stars
        self.picked = picked
        self.planned = planned
        self.pick = pick
    }

    /// Three to a row; the last one or two share theirs.
    private var rows: [[CountsAs]] {
        let shown = CountsAs.allCases.filter { ways.contains($0) || $0 == picked }
        return stride(from: 0, to: shown.count, by: 3).map { Array(shown[$0..<min($0 + 3, shown.count)]) }
    }

    public var body: some View {
        VStack(spacing: NudgeSpace.s) {
            // Three across cuts "Helped" at the largest sizes, so there they go one above the other.
            if typeSize.isAccessibilitySize {
                ForEach(rows.flatMap { $0 }, id: \.self) { tile($0, wide: true) }
            } else {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: NudgeSpace.s) {
                        ForEach(row, id: \.self) { tile($0, wide: row.count == 1) }
                    }
                }
            }
        }
    }

    private func tile(_ kind: CountsAs, wide: Bool) -> some View {
        let isPicked = kind == picked
        let shape = RoundedRectangle(cornerRadius: NudgeRadius.field)
        let worth = stars[kind] ?? 0
        let words = planned ? kind.title : kind.did
        return Button {
            if sheetIsOpen() { pick(kind) }
        } label: {
            (wide ? AnyLayout(HStackLayout(spacing: NudgeSpace.s)) : AnyLayout(VStackLayout(spacing: 6))) {
                HStack(spacing: 6) {
                    Image(symbol: kind.systemImage).font(NudgeFont.body(14, .medium, relativeTo: .body))
                        .accessibilityHidden(true)
                    Text(words)
                }
                .font(NudgeFont.body(15, .bold, relativeTo: .body))
                .foregroundStyle(isPicked ? .white : NudgeColor.ink)
                if worth > 0 {
                    HStack(spacing: 3) {
                        RainbowStar(size: 13, relativeTo: .footnote)
                        Text("\(worth)").foregroundStyle(isPicked ? .white : NudgeColor.maroon)
                    }
                    .font(NudgeFont.pill)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, NudgeSpace.xs)
            .frame(maxWidth: .infinity, minHeight: wide ? 44 : 64)
            .background(isPicked ? NudgeColor.maroonFill : NudgeColor.paper, in: shape)
            .overlay(shape.strokeBorder(isPicked ? .clear : NudgeColor.line))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(worth > 0 ? "\(words), \(worth) stars" : words)
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
    }
}

/// Counts as on a card: its row, and under it the tiles while it's open. Picking one closes them.
public struct CountsAsField: View {
    let countsAs: CountsAs
    let pick: (CountsAs) -> Void
    @State private var isOpen: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ countsAs: CountsAs, pick: @escaping (CountsAs) -> Void) {
        self.init(countsAs, isOpen: false, pick: pick)
    }

    fileprivate init(_ countsAs: CountsAs, isOpen: Bool, pick: @escaping (CountsAs) -> Void) {
        self.countsAs = countsAs
        self.pick = pick
        _isOpen = State(initialValue: isOpen)
    }

    public var body: some View {
        VStack(spacing: 0) {
            Button {
                show(!isOpen)
            } label: {
                FieldRow(
                    systemImage: countsAs.systemImage, label: "Counts as", value: countsAs.title,
                    trailing: isOpen ? .done : .link("Change"))
            }
            .buttonStyle(.plain)
            if isOpen {
                WhatYouDid(picked: countsAs, planned: true) {
                    pick($0)
                    show(false)
                }
                .padding(NudgeSpace.m)
                .transition(.opacity)
            }
        }
    }

    private func show(_ open: Bool) {
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { isOpen = open }
    }
}

extension EnvironmentValues {
    /// The ways to catch up you've kept on, in Settings.
    @Entry public var waysToCatchUp: [CountsAs] = CountsAs.onAtFirst
}

extension CountsAs {
    /// What each earns.
    public static let worth = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.stars) })

    /// What you did, without a name, as the tiles say it: "Met up".
    public var did: String {
        switch self {
        case .text: "Texted"
        case .call: "Called"
        case .thinkOfThem: "Thought of them"
        case .prayForThem: "Prayed for them"
        case .play: "Played"
        case .give: "Gave"
        case .help: "Helped"
        case .meetUp: "Met up"
        }
    }
}

/// Days in rows, the weekday over the date: four across to promise, three across to say when it happened. The picked
/// one is in ink.
public struct DayGrid: View {
    let days: [String]
    let across: Int
    let picked: String?
    let pick: (String) -> Void

    /// - Parameter days: in the order they show ("2026-12-31").
    public init(_ days: [String], across: Int, picked: String? = nil, pick: @escaping (String) -> Void) {
        self.days = days
        self.across = across
        self.picked = picked
        self.pick = pick
    }

    public var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: NudgeSpace.s), count: across),
            spacing: NudgeSpace.s
        ) {
            ForEach(days, id: \.self, content: tile)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func tile(_ day: String) -> some View {
        let isPicked = day == picked
        let shape = RoundedRectangle(cornerRadius: NudgeRadius.field)
        return Button {
            pick(day)
        } label: {
            VStack(spacing: 1) {
                Text(LocalDay.words(day, .dateTime.weekday(.abbreviated)))
                    .font(NudgeFont.body(15, .bold, relativeTo: .body))
                    .foregroundStyle(isPicked ? NudgeColor.paper : NudgeColor.ink)
                Text(LocalDay.words(day, .dateTime.month(.abbreviated).day()))
                    .font(NudgeFont.pillDetail)
                    .foregroundStyle(isPicked ? NudgeColor.paper.opacity(0.8) : NudgeColor.inkSoft)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(isPicked ? NudgeColor.ink : NudgeColor.paper, in: shape)
            .overlay(shape.strokeBorder(isPicked ? .clear : NudgeColor.line))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(LocalDay.words(day, .dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// Both sheets' insides, for the gallery and the pictures: the due friend, an earlier day, and a long name with a long
/// suggestion. Taps change nothing here.
public struct CatchUpStates: View {
    public enum Part: Sendable { case due, earlier, long }
    let part: Part

    public init(_ part: Part) { self.part = part }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
            switch part {
            case .due:
                FriendSheetTop(
                    "Catch up with Leo", detail: "Due today. Anything you do counts.", name: "Leo",
                    photo: SampleFace.named("leo"))
                SuggestedWords {
                    Text("Ask about the new job")
                } another: {
                    AnotherIdeaLabel()
                } reach: {
                    TextOrCall(name: "Leo", text: {}, call: {})
                }
                SheetGroup("What did you do?") { WhatYouDid { _ in } }
            case .earlier:
                FriendSheetTop(
                    "When did you catch up?", detail: "It counts on the day it happened.", name: "Leo",
                    photo: SampleFace.named("leo"))
                DayGrid(
                    ["2026-12-30", "2026-12-29", "2026-12-28", "2026-12-27", "2026-12-26", "2026-12-25"], across: 3,
                    picked: "2026-12-30"
                ) { _ in }
                SheetGroup("What did you do?") { WhatYouDid(picked: .call) { _ in } }
                FlameNote("That’s on time. Your flame goes to 23.", days: 23)
            case .long:
                FriendSheetTop(
                    "Catch up with Christopher-James", detail: "2 days late. Anything you do counts.",
                    name: "Christopher-James Montgomery", photo: nil)
                SuggestedWords {
                    Text("Ask how the move to the new flat by the river is going")
                } another: {
                    AnotherIdeaLabel()
                } reach: {
                    TextOrCall(name: "Christopher-James", text: {}, call: {})
                }
                SheetGroup("What did you do?") { WhatYouDid { _ in } }
            }
        }
    }
}

#Preview("Due today") { CatchUpStates(.due).padding(24).nudgeSoftPage() }
#Preview("Due today, dark") { CatchUpStates(.due).padding(24).nudgeSoftPage().preferredColorScheme(.dark) }
#Preview("An earlier day") { CatchUpStates(.earlier).padding(24).nudgeSoftPage() }
#Preview("A long name") { CatchUpStates(.long).padding(24).nudgeSoftPage() }
#Preview("Due today, large text") {
    ScrollView { CatchUpStates(.due).padding(24) }.nudgeSoftPage().dynamicTypeSize(.accessibility2)
}

/// The ways to catch up with Pray for them on: one you did, Counts as open on a card, and a promise that counts as one
/// you've turned off.
public struct WaysToCatchUpStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
            SheetGroup("What did you do?") { WhatYouDid(picked: .prayForThem) { _ in } }
                .environment(\.waysToCatchUp, CountsAs.allCases)
            FieldGroup {
                FieldRow(systemImage: "calendar", value: "Fri, Jan 8")
                CountsAsField(.meetUp, isOpen: true) { _ in }
                FieldRow(systemImage: "text.alignleft", value: "Ask about the new job")
            }
            .environment(\.waysToCatchUp, CountsAs.allCases)
            FieldGroup { CountsAsField(.prayForThem) { _ in } }
            FieldGroup { CountsAsField(.play, isOpen: true) { _ in } }
                .environment(\.waysToCatchUp, [.text, .call, .meetUp])
        }
    }
}

#Preview("Ways to catch up") { ScrollView { WaysToCatchUpStates().padding() }.nudgeSoftPage() }
#Preview("Ways to catch up, dark") {
    ScrollView { WaysToCatchUpStates().padding() }.nudgeSoftPage().preferredColorScheme(.dark)
}
