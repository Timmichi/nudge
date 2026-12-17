import SwiftUI

/// Who a new promise is for (`specs/014-quick-promise`; board "Exploring · a faster new promise", frames 2 to 4): a row
/// of faces with names under them, Me first. The screen decides which faces show and in what order; this draws them.
/// The face Return would pick has a maroon ring; picked faces have the ring and a check. Once 5 are picked the rest
/// fade and can't be tapped (the server's limit).
public struct FacePicker: View {
    public struct Face: Identifiable, Sendable {
        public enum State: Sendable {
            case plain
            /// Return picks this one.
            case ringed
            case picked
            /// No more room: 5 are picked.
            case full
        }

        public let id: String
        /// nil is you ("Me").
        public let person: Bubble.Person?
        public let state: State

        /// - Parameter person: the friend, or nil for you.
        public init(id: String, person: Bubble.Person?, state: State) {
            self.id = id
            self.person = person
            self.state = state
        }

        var name: String { person?.calledBy ?? "Me" }
    }

    let faces: [Face]
    let onTap: (String) -> Void
    /// Off only for the snapshot test, which can't draw a scroll view.
    var scrolls = true

    static let size: CGFloat = 56

    public init(faces: [Face], onTap: @escaping (String) -> Void) {
        self.faces = faces
        self.onTap = onTap
    }

    public var body: some View {
        if scrolls {
            ScrollView(.horizontal) { row }.scrollIndicators(.hidden).scrollClipDisabled()
        } else {
            row
        }
    }

    private var row: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(faces) { face in
                Button {
                    onTap(face.id)
                } label: {
                    VStack(spacing: 5) {
                        photo(face)
                        Text(face.name).font(NudgeFont.body(13, .bold, relativeTo: .caption))
                            .foregroundStyle(
                                face.state == .picked || face.state == .ringed ? NudgeColor.maroon : NudgeColor.ink
                            )
                            .lineLimit(1)
                    }
                    .frame(width: Self.size)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(face.state == .full ? 0.4 : 1)
                .disabled(face.state == .full)
                .accessibilityLabel(face.name)
                .accessibilityAddTraits(face.state == .picked ? .isSelected : [])
                .accessibilityHint(face.state == .ringed ? "Return picks this one" : "")
            }
        }
        .padding(.vertical, 2)
    }

    fileprivate func scrolling(_ scrolls: Bool) -> FacePicker {
        var picker = self
        picker.scrolls = scrolls
        return picker
    }

    private func photo(_ face: Face) -> some View {
        let ringed = face.state == .picked || face.state == .ringed
        return ZStack(alignment: .bottomTrailing) {
            Group {
                if let person = face.person {
                    PersonPhoto(name: person.name, photo: person.photo, size: Self.size)
                } else {
                    Image(systemName: "person").font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(NudgeColor.maroon)
                        .frame(width: Self.size, height: Self.size)
                        .background(NudgeColor.maroon.opacity(0.12), in: Circle())
                }
            }
            .overlay(
                Circle().strokeBorder(ringed ? NudgeColor.maroon : NudgeColor.chipEdge, lineWidth: ringed ? 2.5 : 1))
            if face.state == .picked {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(NudgeColor.maroonFill, in: Circle())
                    .overlay(Circle().strokeBorder(NudgeColor.paper, lineWidth: 2))
                    .offset(x: 2, y: 2)
            }
        }
    }
}

/// Who it's for, as the board shows it: nothing picked (Me ringed), Me picked, two friends picked; then five picked
/// (Noah, and four more), so June fades. Five faces a row, the width of the snapshot.
public struct FacePickerStates: View {
    let scrolls: Bool

    /// - Parameter scrolls: off for the snapshot test, which can't draw a scroll view.
    public init(scrolls: Bool = true) { self.scrolls = scrolls }

    private static let friends = ["Noah", "Sam", "Priya", "Leo", "Mom", "June"].map { Bubble.Person(name: $0) }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            FacePicker(
                faces: [.init(id: "me", person: nil, state: .ringed)]
                    + Self.friends.prefix(4).map { .init(id: $0.name, person: $0, state: .plain) }
            ) { _ in }.scrolling(scrolls)
            FacePicker(faces: [.init(id: "me", person: nil, state: .picked)]) { _ in }.scrolling(scrolls)
            FacePicker(
                faces: Self.friends.prefix(5).map {
                    .init(id: $0.name, person: $0, state: ["Noah", "Priya"].contains($0.name) ? .picked : .plain)
                }
            ) { _ in }.scrolling(scrolls)
            FacePicker(
                faces: Self.friends.suffix(5).map {
                    .init(id: $0.name, person: $0, state: $0.name == "June" ? .full : .picked)
                }
            ) { _ in }.scrolling(scrolls)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Face picker: Me ringed, Me picked, two picked, five picked") {
    FacePickerStates().padding().nudgeSoftPage()
}

#Preview("Face picker, dark") {
    FacePickerStates().padding().nudgeSoftPage().preferredColorScheme(.dark)
}
