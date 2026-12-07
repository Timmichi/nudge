import SwiftUI

/// A friend's face: their contact photo when there is one, otherwise the ghost with their initials (spec F10;
/// specs/003-friends, "Names and contact photo"). The photo is read from Contacts on the phone and handed in here.
public struct FriendFace: View {
    let name: String
    let photo: Image?
    let size: CGFloat

    /// - Parameters:
    ///   - name: first and last name ("Sam Kim"); the initials come from them when there's no photo.
    ///   - photo: the contact photo, or nil for the ghost.
    public init(name: String, photo: Image?, size: CGFloat = 48) {
        self.name = name
        self.photo = photo
        self.size = size
    }

    public var body: some View {
        if let photo {
            photo.resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(NudgeColor.pipEmpty))
                .accessibilityHidden(true)
        } else {
            GhostFace(name: name, size: size)
        }
    }
}

/// The gentle suggestion for a friend with no contact photo (board "Exploring · adding a friend: names and contact
/// photo", frame 3): a small loop of their bubble's chip turning from letters to a face, why a photo helps, and a
/// button that opens their contact card to add one.
public struct PhotoSuggestion: View {
    let firstName: String
    let initials: String
    let addPhoto: () -> Void

    /// - Parameters:
    ///   - firstName: the name the chip shows ("Sam").
    ///   - initials: what the chip shows before the face ("SK").
    public init(firstName: String, initials: String, addPhoto: @escaping () -> Void) {
        self.firstName = firstName
        self.initials = initials
        self.addPhoto = addPhoto
    }

    public var body: some View {
        HStack(alignment: .center, spacing: NudgeSpace.m) {
            FaceTurnLoop(firstName: firstName, initials: initials)
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                Text("Faces are easier to spot than letters. Add a photo of \(firstName) and it shows up here.")
                    .font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: addPhoto) {
                    Label("Add a photo", systemImage: "camera")
                        .font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
                        .padding(.horizontal, NudgeSpace.m).frame(minHeight: 34)
                        .background(Capsule().fill(NudgeColor.ink.opacity(0.07)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(NudgeSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: NudgeRadius.card).fill(NudgeColor.paper))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.card).strokeBorder(NudgeColor.line))
    }
}

/// The loop in the suggestion's tile (board frame 5, 3.4 s, repeating): the chip shows the letters, turns over like a
/// card at 1.2 s, lands on a face with a small pop at 1.65 s, holds, then fades back to the letters. With Reduce Motion
/// on, the letters cross-fade to the face instead of turning. The face is a sample, never the friend's.
struct FaceTurnLoop: View {
    let firstName: String
    let initials: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Where the loop is: `turn` goes 0 (letters) to 1 (face), `pop` is the face's scale, `back` fades the face back
    /// to the letters at the end, so the loop starts again where it began.
    struct Step {
        var turn = 0.0
        var pop = 1.0
        var back = 0.0
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: NudgeRadius.field).fill(NudgeColor.sky)
            Circle().fill(NudgeColor.paper.opacity(0.7))
                .overlay(Circle().strokeBorder(NudgeColor.paper, lineWidth: 1.5))
                .frame(width: 78, height: 78)
            chip
        }
        .frame(width: 96, height: 96)
        .accessibilityHidden(true)
    }

    private var chip: some View {
        let reduceMotion = reduceMotion
        let initials = initials
        return HStack(spacing: 4) {
            Color.clear.frame(width: 20, height: 20)
                .keyframeAnimator(initialValue: Step(), repeating: true) { _, step in
                    TurningCircle(step: step, reduceMotion: reduceMotion, initials: initials)
                } keyframes: { _ in
                    KeyframeTrack(\.turn) {
                        LinearKeyframe(0, duration: 1.2)
                        LinearKeyframe(1, duration: 0.45)
                        LinearKeyframe(1, duration: 1.75)
                    }
                    KeyframeTrack(\.pop) {
                        LinearKeyframe(1, duration: 1.65)
                        SpringKeyframe(1.15, duration: 0.08)
                        SpringKeyframe(1, duration: 0.2)
                        LinearKeyframe(1, duration: 1.47)
                    }
                    KeyframeTrack(\.back) {
                        LinearKeyframe(0, duration: 3.1)
                        LinearKeyframe(1, duration: 0.3)
                    }
                }
            Text(firstName).font(NudgeFont.body(11, .bold, relativeTo: .caption)).foregroundStyle(NudgeColor.ink)
                .lineLimit(1)
        }
        .padding(.leading, 2).padding(.trailing, 7).padding(.vertical, 2)
        .background(Capsule().fill(NudgeColor.paper.opacity(0.9)))
        .overlay(Capsule().strokeBorder(NudgeColor.pipEmpty))
        .frame(maxWidth: 74)
    }
}

/// The chip's circle at one step of the loop: the letters on the front, the sample face on the back.
private struct TurningCircle: View {
    let step: FaceTurnLoop.Step
    let reduceMotion: Bool
    let initials: String

    var body: some View {
        let angle = reduceMotion ? 0 : step.turn * 180
        let faceShown = reduceMotion ? step.turn * (1 - step.back) : (angle >= 90 ? 1 - step.back : 0)
        ZStack {
            letters.opacity(1 - faceShown)
                .rotation3DEffect(.degrees(angle >= 90 ? 0 : angle), axis: (x: 0, y: 1, z: 0))
            Image("sample-face", bundle: .module).resizable().scaledToFill()
                .frame(width: 20, height: 20).clipShape(Circle())
                .opacity(faceShown)
                .scaleEffect(reduceMotion ? 1 : step.pop)
                .rotation3DEffect(.degrees(angle >= 90 ? angle - 180 : 0), axis: (x: 0, y: 1, z: 0))
        }
    }

    private var letters: some View {
        Circle().fill(NudgeColor.ghost).frame(width: 20, height: 20)
            .overlay {
                Text(initials).font(NudgeFont.body(8, .heavy, relativeTo: .caption2))
                    .foregroundStyle(NudgeColor.ghostInitials).minimumScaleFactor(0.5).lineLimit(1)
            }
    }
}

#Preview("Faces and the photo suggestion") {
    VStack(alignment: .leading, spacing: NudgeSpace.l) {
        HStack(spacing: NudgeSpace.m) {
            FriendFace(name: "Sam Kim", photo: Image("sample-face", bundle: .module))
            FriendFace(name: "Sam Kim", photo: nil)
            FriendFace(name: "Mom", photo: nil)
        }
        PhotoSuggestion(firstName: "Sam", initials: "SK") {}
    }
    .padding(NudgeSpace.page)
    .background(NudgeColor.background)
}
