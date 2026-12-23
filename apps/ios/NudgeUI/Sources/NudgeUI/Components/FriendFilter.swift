import SwiftUI

/// The faces over the Notes list (spec 015, "One running list"; board "Notes as one list", approved 2026-12-22):
/// Everyone, then every friend. A tap shows only the notes about them; Everyone brings the rest back. The row scrolls
/// sideways and runs off the screen's edges.
public struct FriendFilter: View {
    public struct Friend: Identifiable {
        public let id: String
        public let person: Bubble.Person

        public init(id: String, person: Bubble.Person) {
            self.id = id
            self.person = person
        }
    }

    let friends: [Friend]
    @Binding var picked: String?
    let side: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size: CGFloat = 50
    /// The ring round the picked face, and the gap between them.
    static let ring: CGFloat = 2.5
    static let gap: CGFloat = 2.5
    /// A face with its ring, and the room its name has.
    static let column: CGFloat = 60

    /// - Parameters:
    ///   - picked: the friend whose notes show; nil for Everyone.
    ///   - side: the page's side padding, which the row runs over to reach the screen's edges.
    public init(friends: [Friend], picked: Binding<String?>, side: CGFloat = NudgeChrome.headerSide) {
        self.friends = friends
        _picked = picked
        self.side = side
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            FriendFilterFaces(friends: friends, picked: picked) { id in
                withAnimation(reduceMotion ? nil : NudgeMotion.settle) { picked = id }
            }
            // "Everyone" is a little narrower than its column: its first letter lines up with the box over it.
            .padding(.horizontal, side - 2)
        }
        .padding(.horizontal, -side)
        .sensoryFeedback(.selection, trigger: picked)
    }
}

/// The faces themselves, in a line: the snapshots draw them without the scroll view, which isn't drawn off screen.
struct FriendFilterFaces: View {
    let friends: [FriendFilter.Friend]
    let picked: String?
    let pick: (String?) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            face(nil, name: "Everyone") {
                Image(systemName: "person.2").font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(picked == nil ? NudgeColor.paper : NudgeColor.ink)
                    .frame(width: FriendFilter.size, height: FriendFilter.size)
                    .background(picked == nil ? NudgeColor.ink : NudgeColor.noteTag, in: Circle())
            }
            ForEach(friends) { friend in
                face(friend.id, name: friend.person.calledBy) {
                    PersonPhoto(name: friend.person.name, photo: friend.person.photo, size: FriendFilter.size)
                        .overlay {
                            Circle().inset(by: -(FriendFilter.gap + FriendFilter.ring / 2))
                                .stroke(NudgeColor.ink, lineWidth: FriendFilter.ring)
                                .opacity(picked == friend.id ? 1 : 0)
                                .scaleEffect(picked == friend.id ? 1 : 0.9)
                        }
                }
            }
        }
    }

    private func face(_ id: String?, name: String, @ViewBuilder picture: () -> some View) -> some View {
        let on = picked == id
        return Button {
            pick(id)
        } label: {
            VStack(spacing: 7) {
                picture()
                // Both weights are laid out, so a name doesn't shift as it turns bold.
                ZStack {
                    label(name, .bold, NudgeColor.ink).opacity(on ? 1 : 0)
                    label(name, .medium, NudgeColor.inkSoft).opacity(on ? 0 : 1)
                }
            }
            .padding(.top, FriendFilter.gap + FriendFilter.ring)
            .frame(width: FriendFilter.column)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(id == nil ? "Notes about everyone" : "Notes about \(name)")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func label(_ name: String, _ weight: Font.Weight, _ colour: Color) -> some View {
        Text(name).font(NudgeFont.body(13, weight, relativeTo: .caption)).foregroundStyle(colour)
            .lineLimit(1).truncationMode(.tail)
            // "Everyone" is never cut: at the larger sizes it shrinks a little to fit.
            .minimumScaleFactor(name == "Everyone" ? 0.8 : 1)
            // The column is as wide as a face: at larger sizes the names under the faces stop growing first.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// Everyone picked, then Noah, then a long name cut. For the gallery, the previews and the snapshot test.
public struct FriendFilterStates: View {
    public init() {}

    private static let friends: [FriendFilter.Friend] = [
        .init(id: "noah", person: .noah), .init(id: "priya", person: .priya), .init(id: "mom", person: .mom),
        .init(id: "bart", person: Bubble.Person(name: "Bartholomew Fry")),
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            FriendFilterFaces(friends: Self.friends, picked: nil) { _ in }
            FriendFilterFaces(friends: Self.friends, picked: "noah") { _ in }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Faces over Notes") {
    @Previewable @State var picked: String?
    let names = ["Noah", "Priya", "Mom", "Sam", "Leo", "Mia", "Bartholomew"]
    VStack(alignment: .leading) {
        FriendFilter(friends: names.map { .init(id: $0, person: Bubble.Person(name: $0)) }, picked: $picked)
        Spacer()
    }
    .padding(.horizontal, NudgeChrome.headerSide).nudgeSoftPage()
}

#Preview("Faces over Notes, dark") {
    FriendFilterStates().padding(NudgeChrome.headerSide).nudgeSoftPage().preferredColorScheme(.dark)
}
