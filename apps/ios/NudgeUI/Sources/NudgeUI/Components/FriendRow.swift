import SwiftUI

/// A friend's five pips: how keeping up is going (spec F7). Filled pips are coral at 1 or 2, gold at 3 and sage at 4 or
/// 5, as on the Friends frames (berry instead of coral in dark).
///
/// After a change (the pip chip, frames `UpNext/check-in cleared · pip down` and `· chip drops in`): a pip lost since
/// `was` is an outline, and a pip gained since it can glow for a moment.
public struct Pips: View {
    let count: Int
    let was: Int
    let glow: Bool

    /// - Parameters:
    ///   - was: the pips before a change; pips lost since then are drawn as outlines. Left out, no change.
    ///   - glow: the pips gained since `was` glow in their colour.
    public init(_ count: Int, was: Int? = nil, glow: Bool = false) {
        self.count = min(max(count, 0), 5)
        self.was = min(max(was ?? count, 0), 5)
        self.glow = glow
    }

    public var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { index in
                pip(index).frame(width: 12, height: 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) of 5 pips")
    }

    @ViewBuilder private func pip(_ index: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 3)
        if index >= count && index < was {
            shape.strokeBorder(NudgeColor.quiet, lineWidth: 1)
        } else if index < count {
            shape.fill(filled).shadow(color: filled.opacity(glow && index >= was ? 0.9 : 0), radius: 4)
        } else {
            shape.fill(NudgeColor.pipEmpty)
        }
    }

    private var filled: Color { Self.color(for: count) }

    /// The colour of a friend at this many pips: also the ring round their face on a note's tag.
    static func color(for count: Int) -> Color {
        switch count {
        case ...2: NudgeColor.pipLow
        case 3: NudgeColor.gold
        default: NudgeColor.sage
        }
    }
}

/// A friend who isn't on Nudge: the soft ghost with their initials on it (the Friends frames, "Ghost with initials").
public struct GhostFace: View {
    let initials: String
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    public init(name: String, size: CGFloat = 48) {
        self.initials = Self.initials(of: name)
        self.size = size
    }

    public var body: some View {
        Circle().fill(NudgeColor.ghost)
            .overlay(Circle().strokeBorder(NudgeColor.pipEmpty))
            .overlay {
                Image("ghost-head", bundle: .module).resizable().scaledToFill()
                    .frame(width: size * 0.75, height: size * 0.75).clipShape(Circle())
                    // In dark the white ghost is only a hint, so the initials on it stay readable.
                    .opacity(scheme == .dark ? 0.12 : 1)
            }
            .overlay {
                Text(initials).font(NudgeFont.body(size / 3, .bold, relativeTo: .callout))
                    .foregroundStyle(NudgeColor.ghostInitials).minimumScaleFactor(0.5).lineLimit(1)
                    .padding(size * 0.15)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    /// The first letter of the first two words: "Ben Kim" is BK, "Mom" is M.
    static func initials(of name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
    }
}

/// One friend in the Friends list: their face (contact photo, or the ghost), name, one status line and pips, opening
/// their page when tapped (the Friends/list frames). `urgent` shows the status in danger red, for the Needs you group
/// (maroon is only for promise things, 2026-12-07).
///
/// With a `tag` in place of the pips (spec 008, "Tags"; board "Friends · Who needs you"), the tag has the colour and
/// the line stays quiet ("1 day late").
public struct FriendRow: View {
    let name: String
    let fullName: String
    let photo: Image?
    let status: String
    let urgent: Bool
    let pips: Int?
    let tag: FriendTag.State?
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - name: the name shown ("Sam", or "Sam K." when two friends share it).
    ///   - fullName: first and last name, for the ghost's initials; the shown name when left out.
    ///   - photo: their contact photo, or nil for the ghost.
    public init(
        name: String, fullName: String? = nil, photo: Image? = nil, status: String, urgent: Bool = false, pips: Int,
        action: @escaping () -> Void = {}
    ) {
        self.name = name
        self.fullName = fullName ?? name
        self.photo = photo
        self.status = status
        self.urgent = urgent
        // Kept to 0 to 5 like the pips drawn, so VoiceOver never says "6 of 5" (from CodeRabbit).
        self.pips = min(max(pips, 0), 5)
        self.tag = nil
        self.action = action
    }

    /// A row with their tag instead of pips; the screen gives the line ("1 day late", "Due Tue, Jan 5"). With no tag to
    /// show, only the line.
    public init(
        name: String, fullName: String? = nil, photo: Image? = nil, status: String, tag: FriendTag.State?,
        action: @escaping () -> Void = {}
    ) {
        self.name = name
        self.fullName = fullName ?? name
        self.photo = photo
        self.status = status
        self.urgent = false
        self.pips = nil
        self.tag = tag
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.m) {
                FriendFace(name: fullName, photo: photo)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.ink)
                        .lineLimit(tag == nil ? 1 : 2)
                    Text(status).font(NudgeFont.rowStatus).foregroundStyle(
                        urgent ? NudgeColor.danger : NudgeColor.inkSoft
                    )
                    .lineLimit(2)
                    // No room beside the words at the largest text sizes: the tag goes under them.
                    if let tag, typeSize.isAccessibilitySize { FriendTag(tag).padding(.top, NudgeSpace.xs) }
                }
                Spacer(minLength: NudgeSpace.s)
                if let tag {
                    if !typeSize.isAccessibilitySize { FriendTag(tag) }
                } else if let pips {
                    Pips(pips)
                }
                Image(systemName: "chevron.right").font(NudgeFont.caption)
                    .foregroundStyle(tag == nil ? NudgeColor.quiet : NudgeColor.inkSoft)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // VoiceOver: "Noah" as the name, then "Rhythm 9 days overdue, 2 of 5 pips" as the value.
        .accessibilityLabel(name)
        .accessibilityValue(
            [status, tag?.words ?? pips.map { "\($0) of 5 pips" }].compactMap { $0 }.joined(separator: ", "))
    }
}

/// The line over a group of rows ("NEEDS YOU · 3"), with a berry dot when the group needs you.
public struct ListHeader: View {
    let title: String
    let count: Int?
    let dot: Bool

    public init(_ title: String, count: Int? = nil, dot: Bool = false) {
        self.title = title
        self.count = count
        self.dot = dot
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            if dot { Circle().fill(NudgeColor.maroon).frame(width: 8, height: 8).accessibilityHidden(true) }
            Text(count.map { "\(title) · \($0)" } ?? title).eyebrow(.section).foregroundStyle(NudgeColor.inkSoft)
            Spacer(minLength: 0)
        }
        .padding(.top, NudgeSpace.l).padding(.bottom, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

#Preview("Friend rows") {
    VStack(spacing: 0) {
        ListHeader("Needs you", count: 2, dot: true)
        FriendRow(name: "Noah", status: "Rhythm 9 days overdue", urgent: true, pips: 2)
        FriendRow(
            name: "Priya", fullName: "Priya Shah", photo: Image("sample-face", bundle: .module),
            status: "Rhythm due tonight", urgent: true, pips: 3)
        ListHeader("This week", count: 1)
        FriendRow(name: "Leo", status: "Rhythm due Fri", pips: 4)
        ListHeader("Everyone else")
        FriendRow(name: "Ben Kim", status: "No due day", pips: 5)
    }
    .padding(.horizontal, NudgeSpace.page)
    .background(NudgeColor.background)
}
