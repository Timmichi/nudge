import SwiftUI

/// Everyone on a promise, on its card (Tim, 2026-12-21; board "Exploring · everyone on the promise"): a row of 46 pt
/// faces, each with the first name under it, then ＋ Add. A friend whose rhythm keeping it renews has a small blue ↻
/// badge at the face's bottom right. The row is as tall for 1 friend as for 5. On a narrow phone its gaps shrink, and
/// on the narrowest (320 pt with Display Zoom) the faces too, so 5 faces and Add always fit on one line. Add fades at 5, the most a promise holds. A face taken off shrinks away and
/// the faces after it slide over; one put back grows in its old place.
///
/// The screen says what a tap on a face does (`onTap`; nil on the short card, where a tap does nothing). Its menu is
/// `faceMenu(open:label:remove:)`, on the view the row sits in.
public struct FaceRow: View {
    public struct Face: Identifiable, Sendable {
        public let id: String
        /// The friend, or nil for you on a promise to yourself ("Just you").
        public let person: Bubble.Person?
        /// Keeping the promise renews this friend's rhythm: the ↻ badge.
        public let renews: Bool

        public init(id: String, person: Bubble.Person?, renews: Bool = false) {
            self.id = id
            self.person = person
            self.renews = renews
        }

        /// The name under the face: the friend's first name as saved, or "Just you".
        public var name: String { person?.calledBy ?? "Just you" }
    }

    let faces: [Face]
    let onTap: ((String) -> Void)?
    let add: (() -> Void)?
    /// How wide the row is, for its gaps.
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size: CGFloat = 46
    /// The most friends on a promise (the server's limit): Add fades.
    public static let most = 5
    /// The gap between faces when there's room (the board's 12), and the least it shrinks to.
    static let gap: CGFloat = 12
    static let leastGap: CGFloat = 4

    /// - Parameters:
    ///   - faces: who's on it, in the promise's order; for a promise to yourself, one face with no person.
    ///   - onTap: a tap on a face, with its id; nil and the faces don't react.
    ///   - add: ＋ Add at the end; nil and there's no Add.
    public init(faces: [Face], onTap: ((String) -> Void)? = nil, add: (() -> Void)? = nil) {
        self.faces = faces
        self.onTap = onTap
        self.add = add
    }

    /// The gap that fits 5 faces and Add in the row's width.
    private var spacing: CGFloat {
        guard width > 0 else { return Self.gap }
        let room = (width - CGFloat(Self.most + 1) * Self.size) / CGFloat(Self.most)
        return min(Self.gap, max(Self.leastGap, room.rounded(.down)))
    }

    /// The faces' size: 46 pt, smaller only when even the least gaps don't leave room for 6 of them.
    private var size: CGFloat {
        guard width > 0 else { return Self.size }
        let room = (width - CGFloat(Self.most) * spacing) / CGFloat(Self.most + 1)
        return min(Self.size, room.rounded(.down))
    }

    public var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            ForEach(faces) { face in
                column(face)
                    .transition(.friendFace(reduceMotion: reduceMotion))
            }
            if let add { addColumn(add) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .animation(reduceMotion ? nil : NudgeMotion.settle, value: faces.map(\.id))
    }

    private func column(_ face: Face) -> some View {
        Button {
            onTap?(face.id)
        } label: {
            VStack(spacing: 5) {
                photo(face)
                    .anchorPreference(key: FaceAnchors.self, value: .bounds) { [face.id: $0] }
                name(face.name)
            }
            .frame(width: size)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(onTap != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(face.name)
        .accessibilityValue(face.renews ? "Renews your rhythm" : "")
        .accessibilityRemoveTraits(onTap == nil ? .isButton : [])
    }

    /// The name under a face, given the face's width and half of each gap; a long name ends in "…".
    private func name(_ words: String) -> some View {
        Text(words).font(NudgeFont.body(13, .bold, relativeTo: .caption)).foregroundStyle(NudgeColor.ink)
            .lineLimit(1).truncationMode(.tail)
            .frame(width: size + spacing - 2)
    }

    private func photo(_ face: Face) -> some View {
        ZStack(alignment: .bottomTrailing) {
            if let person = face.person {
                PersonPhoto(name: person.name, photo: person.photo, size: size)
                    .overlay(Circle().strokeBorder(NudgeColor.paper, lineWidth: 1.5))
            } else {
                // You, as the face picker draws Me.
                Image(systemName: "person").font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(NudgeColor.maroon)
                    .frame(width: size, height: size)
                    .background(NudgeColor.maroon.opacity(0.12), in: Circle())
            }
            if face.renews {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(NudgeColor.paper)
                    .frame(width: 19, height: 19)
                    .background(NudgeColor.blueText, in: Circle())
                    .overlay(Circle().strokeBorder(NudgeColor.paper, lineWidth: 1.5))
                    .offset(x: 3, y: 3)
            }
        }
        .frame(width: size, height: size)
    }

    private func addColumn(_ add: @escaping () -> Void) -> some View {
        let full = faces.filter { $0.person != nil }.count >= Self.most
        return Button(action: add) {
            VStack(spacing: 5) {
                Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(NudgeColor.ink)
                    .frame(width: size, height: size)
                    .background(NudgeColor.paper.opacity(0.7), in: Circle())
                    .overlay(
                        Circle().strokeBorder(NudgeColor.inkSoft, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3])))
                name("Add")
            }
            .frame(width: size)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(full ? 0.4 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Add a friend")
        .accessibilityAddTraits(.isButton)
        // After the lines above, or VoiceOver would still offer it at five.
        .disabled(full)
    }
}

/// Where each face of a `FaceRow` is, by id, for its menu.
struct FaceAnchors: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// The small glass menu over a `FaceRow`'s face inside this view (Tim, 2026-12-21, option B with his copy): one
    /// item, "Remove", in red, above the face whose id is `open`, its point at the face. A tap anywhere else in this view
    /// closes it and still does what was tapped: another face shows its own menu, a row opens (Tim, 2026-12-25). A
    /// second tap on the same face only closes it.
    /// - Parameters:
    ///   - open: the face whose menu shows; nil for none.
    ///   - label: what VoiceOver says for Remove on a face ("Remove Priya").
    ///   - remove: Remove was chosen on this face; the menu has closed.
    public func faceMenu(
        open: Binding<String?>, label: @escaping (String) -> String, remove: @escaping (String) -> Void
    ) -> some View {
        modifier(FaceMenu(open: open, label: label, remove: remove))
    }
}

private struct FaceMenu: ViewModifier {
    @Binding var open: String?
    let label: (String) -> String
    let remove: (String) -> Void
    @State private var menuWidth: CGFloat = 0

    /// The capsule's height, the point under it, and the gap between the point and the face.
    static let height: CGFloat = 44
    static let point: CGFloat = 8
    static let gap: CGFloat = 4
    /// The least room between the menu and this view's edges.
    static let edge: CGFloat = 8

    func body(content: Content) -> some View {
        // The face whose menu showed when the tap began.
        let shown = open
        content
            // Empty space counts as a tap elsewhere too.
            .contentShape(Rectangle())
            .simultaneousGesture(
                TapGesture().onEnded {
                    // After the tapped button's own action: another face's menu, opened by this tap, stays.
                    Task { if open == shown { open = nil } }
                }, isEnabled: shown != nil
            )
            .overlayPreferenceValue(FaceAnchors.self) { anchors in
                GeometryReader { proxy in
                    if let id = open, let anchor = anchors[id] {
                        let face = proxy[anchor]
                        let half = menuWidth / 2
                        let x = min(max(face.midX, half + Self.edge), proxy.size.width - half - Self.edge)
                        ZStack(alignment: .topLeading) {
                            menu(id, pointAt: face.midX - (x - half))
                                .onGeometryChange(for: CGFloat.self) {
                                    $0.size.width
                                } action: {
                                    menuWidth = $0
                                }
                                .position(x: x, y: face.minY - Self.gap - (Self.height + Self.point) / 2)
                        }
                        .transition(.opacity)
                    }
                }
            }
    }

    private func menu(_ id: String, pointAt point: CGFloat) -> some View {
        let shape = PointedCapsule(point: point, pointHeight: Self.point)
        return Button {
            open = nil
            remove(id)
        } label: {
            Text("Remove").font(NudgeFont.body(15, .semibold, relativeTo: .body))
                .foregroundStyle(NudgeColor.danger)
                .padding(.horizontal, 22)
                .frame(height: Self.height)
                .padding(.bottom, Self.point)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .fixedSize()
        // Mostly white, as the board draws it (92%), so "Remove" reads over the title under it.
        .background(NudgeColor.paper.opacity(0.92), in: shape)
        .nudgeGlass(.chip, in: shape)
        .shadow(color: NudgeColor.pipChipShadow, radius: 12, y: 8)
        .accessibilityLabel(label(id))
        .accessibilityAction(.escape) { open = nil }
    }
}

/// A capsule with a small point under it, at `point` from its left edge: the menu's shape.
struct PointedCapsule: InsettableShape {
    var point: CGFloat
    var pointHeight: CGFloat
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: inset, dy: inset)
        let body = CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height - pointHeight)
        let radius = body.height / 2
        let tip = min(max(rect.minX + point, body.minX + radius), body.maxX - radius)
        let half = pointHeight
        var path = Path()
        path.move(to: CGPoint(x: body.minX + radius, y: body.minY))
        path.addLine(to: CGPoint(x: body.maxX - radius, y: body.minY))
        path.addArc(
            tangent1End: CGPoint(x: body.maxX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.maxY),
            radius: radius)
        path.addArc(
            tangent1End: CGPoint(x: body.maxX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.maxY),
            radius: radius)
        path.addLine(to: CGPoint(x: tip + half, y: body.maxY))
        path.addLine(to: CGPoint(x: tip, y: box.maxY))
        path.addLine(to: CGPoint(x: tip - half, y: body.maxY))
        path.addArc(
            tangent1End: CGPoint(x: body.minX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.minY),
            radius: radius)
        path.addArc(
            tangent1End: CGPoint(x: body.minX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.minY),
            radius: radius)
        path.closeSubpath()
        return path
    }

    func inset(by amount: CGFloat) -> PointedCapsule {
        var shape = self
        shape.inset += amount
        return shape
    }
}

/// Every state of the row, as the board draws them, in two parts (each its own snapshot, under the 200 KB picture
/// limit). `rows`: one friend whose rhythm it renews; three, one with no photo; a promise to yourself; and Remove's
/// menu open over Priya. `full`: five, the most, with Add faded and a long name cut. (The narrowest phone's smaller
/// faces come from the row's measured width, which an off-screen picture doesn't settle, so they aren't drawn here.)
public struct FaceRowStates: View {
    public enum Part: Sendable {
        case rows
        case full
    }

    let part: Part

    public init(_ part: Part) { self.part = part }

    private static let sam = Bubble.Person(name: "Sam Lee", photo: SampleFace.named("sam"))
    private static let priya = Bubble.Person(name: "Priya Shah", photo: SampleFace.named("priya"))
    private static let three: [FaceRow.Face] = [
        .init(id: "sam", person: sam, renews: true), .init(id: "priya", person: priya, renews: true),
        .init(id: "leo", person: Bubble.Person(name: "Leo Moss")),
    ]
    private static let five: [FaceRow.Face] = [
        .init(id: "sam", person: sam), .init(id: "priya", person: priya, renews: true),
        .init(id: "leo", person: Bubble.Person(name: "Leo Moss")),
        .init(id: "bart", person: Bubble.Person(name: "Bartholomew Fry")),
        .init(id: "mia", person: Bubble.Person(name: "Mia Chen")),
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            switch part {
            case .rows:
                FaceRow(faces: [.init(id: "sam", person: Self.sam, renews: true)], onTap: { _ in }, add: {})
                FaceRow(faces: Self.three, onTap: { _ in }, add: {})
                FaceRow(faces: [.init(id: "you", person: nil)], add: {})
                FaceRow(faces: Self.three, onTap: { _ in }, add: {})
                    .padding(.top, 60)
                    .faceMenu(open: .constant("priya"), label: { _ in "Remove Priya" }, remove: { _ in })
            case .full:
                FaceRow(faces: Self.five, onTap: { _ in }, add: {})
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Faces on a promise") {
    VStack(spacing: NudgeSpace.l) {
        FaceRowStates(.rows)
        FaceRowStates(.full)
    }
    .padding(NudgeSheetSpace.side).nudgeSoftPage()
}

#Preview("Faces on a promise, dark") {
    VStack(spacing: NudgeSpace.l) {
        FaceRowStates(.rows)
        FaceRowStates(.full)
    }
    .padding(NudgeSheetSpace.side).nudgeSoftPage().preferredColorScheme(.dark)
}

/// Tap a face for its menu, Remove to take it off, and the button below to put it back.
#Preview("Remove and put back") {
    @Previewable @State var faces: [FaceRow.Face] = [
        .init(id: "sam", person: Bubble.Person(name: "Sam Lee"), renews: true),
        .init(id: "priya", person: Bubble.Person(name: "Priya Shah")),
        .init(id: "leo", person: Bubble.Person(name: "Leo Moss")),
    ]
    @Previewable @State var open: String?
    @Previewable @State var removed: (Int, FaceRow.Face)?
    VStack(alignment: .leading, spacing: NudgeSpace.xl) {
        Text("Taco night").font(NudgeFont.heading)
        FaceRow(faces: faces, onTap: { open = $0 }, add: {})
        Button("Undo") {
            if let (index, face) = removed { faces.insert(face, at: index) }
            removed = nil
        }
        Spacer()
    }
    .padding(NudgeSheetSpace.side)
    .faceMenu(open: $open, label: { "Remove \($0)" }) { id in
        guard let index = faces.firstIndex(where: { $0.id == id }) else { return }
        removed = (index, faces[index])
        faces.remove(at: index)
    }
    .nudgeSoftPage()
}

extension AnyTransition {
    /// A friend joining or leaving a row of faces: the face grows in, or shrinks away. With Reduce Motion it only
    /// fades, on its own animation, since the row then has none and the other faces change places at once.
    static func friendFace(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity.animation(NudgeMotion.settle) : .scale(scale: 0.2).combined(with: .opacity)
    }
}
