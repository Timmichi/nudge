import SwiftUI

/// A person's photo circle: their contact photo, or with none their initials on white, the same circle (board
/// "Exploring · contact photo", round 2 option 2 "Circle, medium, soft shadow", picked 2026-12-07). Either way it floats
/// on a soft shadow. Used for the face on a bubble's edge, in the person chip and in the day strip.
public struct PersonPhoto: View {
    let name: String
    let photo: Image?
    let size: CGFloat

    public init(name: String, photo: Image? = nil, size: CGFloat) {
        self.name = name
        self.photo = photo
        self.size = size
    }

    public var body: some View {
        Group {
            if let photo {
                photo.resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
            } else {
                Circle().fill(NudgeColor.paper)
                    .overlay(Circle().strokeBorder(NudgeColor.chipEdge, lineWidth: 1))
                    .overlay {
                        Text(GhostFace.initials(of: name))
                            .font(NudgeFont.body(size * 0.375, .heavy, relativeTo: .caption2))
                            .foregroundStyle(NudgeColor.inkSoft).minimumScaleFactor(0.5).lineLimit(1)
                            .padding(size * 0.1)
                    }
                    .frame(width: size, height: size)
            }
        }
        // The board's shadow: 1 pt down and 3 pt soft at 20 pt, 6 and 18 at 150 pt.
        .shadow(color: NudgeColor.softShadow, radius: max(1.5, size * 0.06), y: max(1, size * 0.04))
        .accessibilityHidden(true)
    }
}

/// Who a bubble or a promise is for (the person chip, approved 2026-12-06; several friends, board "Exploring · F4
/// promises", a, picked 2026-12-07): their photos, overlapped, then their names on a white pill. One friend is "Sam";
/// two are "Sam & Priya" when it fits, otherwise "Sam +1"; three or more are "Sam +2". At most three photos. A long
/// name ends in "…"; the "+N" is never cut. A promise to yourself shows your own photo and "Just you" on its card, and
/// no chip on its bubble.
public struct PersonChip: View {
    /// How big: on a bubble, or on a promise's card.
    public enum Size: Sendable {
        case bubble
        case card
    }

    let people: [Bubble.Person]
    let justYou: Bool
    let size: Size

    /// The height of the chip on a card, so the + beside it can match.
    public static let cardHeight: CGFloat = 34

    /// - Parameter people: the friends, in the promise's order; the first leads. Empty draws nothing.
    public init(_ people: [Bubble.Person], size: Size = .bubble) {
        self.people = people
        self.justYou = false
        self.size = size
    }

    /// A promise to yourself on its card: your own photo and "Just you".
    public init(justYou you: Bubble.Person, size: Size = .card) {
        self.people = [you]
        self.justYou = true
        self.size = size
    }

    private var photoSize: CGFloat { size == .bubble ? 20 : 28 }
    private var inset: CGFloat { size == .bubble ? 2 : 3 }

    /// What VoiceOver says: every name ("Sam, Priya and Leo").
    var spokenNames: String {
        if justYou { return "Just you" }
        let names = people.map(\.calledBy)
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    public var body: some View {
        if let lead = people.first {
            HStack(spacing: size == .bubble ? 6 : 7) {
                photos
                label(lead.calledBy)
                    .font(size == .bubble ? NudgeFont.personChip : NudgeFont.personChipCard)
                    .foregroundStyle(NudgeColor.ink)
            }
            .padding(inset)
            .padding(.trailing, (size == .bubble ? 8 : 12) - inset)
            .background(NudgeColor.paper, in: Capsule())
            .overlay(Capsule().strokeBorder(NudgeColor.chipEdge, lineWidth: 1))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenNames)
        }
    }

    private var photos: some View {
        let shown = people.prefix(3)
        return HStack(spacing: -photoSize * 0.36) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, person in
                PersonPhoto(name: person.name, photo: person.photo, size: photoSize)
                    // A white ring keeps overlapped faces apart.
                    .overlay {
                        if shown.count > 1 { Circle().strokeBorder(NudgeColor.paper, lineWidth: 1.5) }
                    }
                    .zIndex(Double(shown.count - index))
            }
        }
    }

    @ViewBuilder
    private func label(_ lead: String) -> some View {
        if justYou {
            Text("Just you").lineLimit(1)
        } else if people.count == 2 {
            ViewThatFits(in: .horizontal) {
                Text("\(lead) & \(people[1].calledBy)").lineLimit(1).fixedSize()
                names(lead, more: 1)
            }
        } else {
            names(lead, more: people.count - 1)
        }
    }

    /// The lead's name, cut with "…" if it must be, then "+N", never cut.
    private func names(_ lead: String, more: Int) -> some View {
        HStack(spacing: 0) {
            Text(lead).lineLimit(1).truncationMode(.tail)
            if more > 0 { Text(" +\(more)").lineLimit(1).fixedSize().layoutPriority(1) }
        }
    }
}

/// The round + beside the person chip on a promise's card, which adds a friend. With nobody on the promise yet it
/// says what it does: "Add a friend". A control, so ink soft at medium weight (2026-12-07), not maroon.
public struct AddFriendButton: View {
    let showsLabel: Bool
    let action: () -> Void

    public init(showsLabel: Bool = false, action: @escaping () -> Void) {
        self.showsLabel = showsLabel
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "person.badge.plus").accessibilityHidden(true)
                if showsLabel { Text("Add a friend") }
            }
            .font(NudgeFont.link)
            .foregroundStyle(NudgeColor.inkSoft)
            .padding(.horizontal, showsLabel ? NudgeSpace.m : 0)
            .frame(minWidth: PersonChip.cardHeight, minHeight: PersonChip.cardHeight)
            .background(NudgeColor.paper, in: Capsule())
            .overlay(Capsule().strokeBorder(NudgeColor.chipEdge, lineWidth: 1))
            // Drawn 34 pt tall; the tap area is the full 44.
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add a friend")
    }
}

/// Sample people for previews and the gallery.
extension Bubble.Person {
    static let sam = Bubble.Person(name: "Sam Lee", photo: SampleFace.named("sam"))
    static let priya = Bubble.Person(name: "Priya Shah", photo: SampleFace.named("priya"))
    static let leo = Bubble.Person(name: "Leo Moss")
    static let noah = Bubble.Person(name: "Noah", photo: SampleFace.named("noah"))
    static let mom = Bubble.Person(name: "Mom", photo: SampleFace.named("mom"))
}

/// Every state of the person chip, for previews and the gallery.
struct PersonChipStates: View {
    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            HStack(spacing: NudgeSpace.s) {
                PersonChip([.sam], size: .card)
                PersonChip([.leo], size: .card)
                AddFriendButton {}
            }
            HStack(spacing: NudgeSpace.s) {
                PersonChip([.sam, .priya], size: .card)
                AddFriendButton {}
            }
            PersonChip([.sam, .priya, .leo], size: .card)
            PersonChip([.sam, .priya, .leo, .noah, .mom], size: .card)
            PersonChip(
                [
                    Bubble.Person(name: "Sam Kim", shortName: "Sam K."),
                    Bubble.Person(name: "Sam Lee", shortName: "Sam L."),
                ],
                size: .card)
            // Not room for both names: "Bartholomew +1"; less room still, the name ends in "…".
            PersonChip([Bubble.Person(name: "Bartholomew Featherstonehaugh"), .priya], size: .card)
                .frame(maxWidth: 170, alignment: .leading)
            PersonChip([Bubble.Person(name: "Bartholomew Featherstonehaugh"), .priya], size: .card)
                .frame(maxWidth: 120, alignment: .leading)
            HStack(spacing: NudgeSpace.s) {
                PersonChip(justYou: Bubble.Person(name: "Tim Fs", photo: SampleFace.named("noah")))
                AddFriendButton(showsLabel: true) {}
            }
            // On a bubble: smaller.
            HStack(spacing: NudgeSpace.s) {
                PersonChip([.sam])
                PersonChip([.leo])
                PersonChip([.sam, .priya])
            }
            PersonChip([.sam, .priya, .leo])
            HStack(spacing: NudgeSpace.s) {
                PersonPhoto(name: "Leo Moss", size: 22)
                PersonPhoto(name: "Ben Kim", size: 26)
                PersonPhoto(name: "Leo", photo: SampleFace.named("leo"), size: 26)
                PersonPhoto(name: "Leo Moss", size: 60)
            }
        }
    }
}

#Preview("Person chips") {
    PersonChipStates().padding(NudgeSpace.page).frame(maxWidth: .infinity).background(NudgeColor.sky)
}

#Preview("Person chips, dark") {
    PersonChipStates().padding(NudgeSpace.page).frame(maxWidth: .infinity).background(NudgeColor.sky)
        .preferredColorScheme(.dark)
}
