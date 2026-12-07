import SwiftUI

/// A person's photo circle: their contact photo, or until contact photos exist (specs/003-friends, question F) their
/// initials on a grey gradient. Used in a bubble's person chip and in the day strip (approved 2026-12-06).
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
                photo.resizable().scaledToFill()
            } else {
                LinearGradient(
                    colors: [NudgeColor.photoTop, NudgeColor.photoBottom], startPoint: .top, endPoint: .bottom
                )
                .overlay {
                    Text(GhostFace.initials(of: name)).font(NudgeFont.body(size * 0.4, .bold, relativeTo: .caption2))
                        .foregroundStyle(.white).minimumScaleFactor(0.5).lineLimit(1).padding(size * 0.1)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// Who a bubble is for, first on the bubble (the person chip, approved 2026-12-06): a 20 pt photo circle and the first
/// name on a white pill. A promise to yourself has none.
public struct PersonChip: View {
    let name: String
    let photo: Image?

    public init(name: String, photo: Image? = nil) {
        self.name = name
        self.photo = photo
    }

    /// "Sam Lee" is Sam.
    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }

    public var body: some View {
        HStack(spacing: 6) {
            PersonPhoto(name: name, photo: photo, size: 20)
            Text(firstName).font(NudgeFont.personChip).foregroundStyle(NudgeColor.ink).lineLimit(1)
        }
        .padding(EdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 8))
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(NudgeColor.chipEdge, lineWidth: 1))
    }
}

#Preview("Person chip and photo circles") {
    VStack(spacing: 16) {
        PersonChip(name: "Sam Lee")
        PersonChip(name: "Priya", photo: SampleFace.named("priya"))
        HStack {
            PersonPhoto(name: "Mom", size: 22)
            PersonPhoto(name: "Ben Kim", size: 26)
            PersonPhoto(name: "Leo", photo: SampleFace.named("leo"), size: 26)
        }
    }
    .padding(40)
    .background(NudgeColor.sky)
}
