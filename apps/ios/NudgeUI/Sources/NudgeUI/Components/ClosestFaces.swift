import SwiftUI

/// Your closest friends as faces, then "+37 More" for everyone else (Tim, 2026-12-23). One line that never scrolls,
/// however many friends you have, and no More when they all fit. Four on a promise's "Who else?" (board "Exploring ·
/// everyone on a promise", phone 3); five in Notes search, where several can be picked and each has a ring (board
/// "Exploring · mention a friend with @", phones 7 and 8). On the narrowest phone (320 pt) the faces are smaller.
public struct ClosestFaces: View {
    public struct Friend: Identifiable, Sendable {
        public let id: String
        public let person: Bubble.Person

        public init(id: String, person: Bubble.Person) {
            self.id = id
            self.person = person
        }
    }

    let friends: [Friend]
    let most: Int
    let picked: Set<String>
    let tap: (String) -> Void
    let more: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - friends: everyone who could show, closest first. The first `most` do, and More counts the rest.
    ///   - most: how many faces show, 4 or 5. Five are a little smaller, so they and More fit the smallest phones.
    ///   - picked: friends with a ring.
    ///   - more: opens the list of all of them.
    public init(
        friends: [Friend], most: Int = 4, picked: Set<String> = [], tap: @escaping (String) -> Void,
        more: @escaping () -> Void
    ) {
        self.friends = friends
        self.most = most
        self.picked = picked
        self.tap = tap
        self.more = more
    }

    private var shown: ArraySlice<Friend> { friends.prefix(most) }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            row(size: most > 4 ? 48 : 50, column: 52)
            row(size: 40, column: 44)
        }
        .animation(reduceMotion ? nil : NudgeMotion.settle, value: shown.map(\.id))
        .animation(reduceMotion ? nil : NudgeMotion.settle, value: picked)
        .sensoryFeedback(.selection, trigger: picked)
    }

    /// Every place keeps its spot, so fewer faces start from the left and the next one never moves the others.
    private func row(size: CGFloat, column: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(shown) { friend in
                face(friend, size: size, column: column)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.2).combined(with: .opacity))
                Spacer(minLength: 0)
            }
            ForEach(shown.count..<most, id: \.self) { _ in
                Color.clear.frame(width: column, height: 0)
                Spacer(minLength: 0)
            }
            if friends.count > most {
                moreColumn(friends.count - most, size: size, column: column)
            } else {
                Color.clear.frame(width: column, height: 0)
            }
        }
    }

    private func face(_ friend: Friend, size: CGFloat, column: CGFloat) -> some View {
        let on = picked.contains(friend.id)
        return button(friend.person.calledBy, picked: on, column: column) {
            tap(friend.id)
        } picture: {
            PersonPhoto(name: friend.person.name, photo: friend.person.photo, size: size)
                .overlay {
                    Circle().inset(by: -4).strokeBorder(NudgeColor.ink, lineWidth: 2.5).opacity(on ? 1 : 0)
                }
        }
        .accessibilityLabel(friend.person.calledBy)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func moreColumn(_ count: Int, size: CGFloat, column: CGFloat) -> some View {
        button("More", picked: false, column: column, action: more) {
            Text("+\(count)").font(NudgeFont.body(15, .bold, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
                .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 4)
                .frame(width: size, height: size)
                .background(NudgeColor.noteTag, in: Circle())
        }
        .accessibilityLabel(count == 1 ? "1 more friend" : "\(count) more friends")
    }

    private func button(
        _ name: String, picked on: Bool, column: CGFloat, action: @escaping () -> Void,
        @ViewBuilder picture: () -> some View
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                picture()
                // Both weights are laid out, so a name doesn't shift as it turns bold.
                ZStack {
                    label(name, .bold, NudgeColor.ink).opacity(on ? 1 : 0)
                    label(name, .medium, NudgeColor.inkSoft).opacity(on ? 0 : 1)
                }
            }
            .frame(width: column)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func label(_ name: String, _ weight: Font.Weight, _ colour: Color) -> some View {
        Text(name).font(NudgeFont.body(most > 4 ? 12 : 13, weight, relativeTo: .caption)).foregroundStyle(colour)
            .lineLimit(1).truncationMode(.tail)
            // A column is as wide as a face, so the names stop growing before they'd all be cut.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// Every state of the row, in two parts (each its own snapshot). `four`: 41 friends, two with a long name cut, and
/// four. `five`: 42 friends with two picked, five friends with the last picked, and the narrowest phone. Some friends
/// have no photo, which keeps each picture under the 200 KB limit.
public struct ClosestFacesStates: View {
    public enum Part: Sendable {
        case four
        case five
    }

    let part: Part

    public init(_ part: Part) { self.part = part }

    private static func friends(_ people: [Bubble.Person], others: Int = 0) -> [ClosestFaces.Friend] {
        (people + (0..<others).map { Bubble.Person(name: "Friend \($0)") }).map { .init(id: $0.name, person: $0) }
    }
    private static let closest: [Bubble.Person] = [.noah, .priya, .mom, .sam]
    private static let leo = Bubble.Person(name: "Leo Moss", photo: SampleFace.named("leo"))
    private static let noPhoto = ["Ben Hale", "Mia Cruz", "Ana Reyes", "Omar Diaz", "Eva Stone"].map {
        Bubble.Person(name: $0)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            switch part {
            case .four:
                row(Self.friends(Self.closest, others: 37))
                row(Self.friends([.noah, Bubble.Person(name: "Bartholomew Fry")]))
                row(Self.friends([.sam] + Self.noPhoto.prefix(3)))
            case .five:
                row(
                    Self.friends(Self.closest + [Self.leo], others: 37), most: 5,
                    picked: [Bubble.Person.priya.name, Bubble.Person.sam.name])
                row(Self.friends(Self.noPhoto), most: 5, picked: ["Ana Reyes"])
                row(
                    Self.friends([.priya] + Self.noPhoto.prefix(4), others: 37), most: 5,
                    picked: [Bubble.Person.priya.name]
                )
                .frame(width: 276)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ friends: [ClosestFaces.Friend], most: Int = 4, picked: Set<String> = []) -> some View {
        ClosestFaces(friends: friends, most: most, picked: picked, tap: { _ in }, more: {})
    }
}

#Preview("Closest faces") {
    @Previewable @State var picked: Set<String> = []
    let names = ["Noah", "Priya", "Mom", "Sam", "Leo", "Mia", "Bartholomew"]
    VStack(alignment: .leading, spacing: NudgeSpace.xl) {
        ClosestFaces(
            friends: names.map { .init(id: $0, person: Bubble.Person(name: $0)) }, most: 5, picked: picked,
            tap: { picked.formSymmetricDifference([$0]) }, more: {})
        ClosestFacesStates(.four)
        ClosestFacesStates(.five)
    }
    .padding(NudgeSheetSpace.side).nudgeSoftPage()
}

#Preview("Closest faces, dark") {
    VStack(spacing: NudgeSpace.xl) {
        ClosestFacesStates(.four)
        ClosestFacesStates(.five)
    }
    .padding(NudgeSheetSpace.side).nudgeSoftPage().preferredColorScheme(.dark)
}
