import SwiftUI

/// Everything Nudge knows, from the chat's menu (spec 010, "The menu"; board "Exploring · chat that feels like an
/// agent", frame 6): about you, each with ×, after which Nudge won't use it; then one row per friend, opening their
/// page. How you talk joins between them with spec 015's.
public struct NudgeKnowsAll: View {
    let you: [KnownItem]
    let friends: [KnownFriend]
    let act: (NudgeKnowsAllAction) -> Void

    /// - Parameters:
    ///   - you: what it knows about you, newest first; empty hides the group.
    ///   - friends: the friends it knows something about; empty hides the group.
    public init(you: [KnownItem], friends: [KnownFriend], act: @escaping (NudgeKnowsAllAction) -> Void) {
        self.you = you
        self.friends = friends
        self.act = act
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            Text(
                you.isEmpty && friends.isEmpty
                    ? "Nothing here yet. Nudge learns from your notes."
                    : "Nudge uses these to plan with you. Remove anything, any time."
            )
            .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            .fixedSize(horizontal: false, vertical: true)
            if !you.isEmpty {
                SettingsGroup("About you") {
                    ForEach(you) { item in fact(item) }
                }
            }
            if !friends.isEmpty {
                SettingsGroup("About your friends") {
                    ForEach(friends) { friend in row(friend) }
                }
            }
            Button {
                act(.tellMore)
            } label: {
                Label("Tell Nudge something about you", systemImage: "plus")
                    .font(NudgeFont.body(15, .semibold, relativeTo: .subheadline)).foregroundStyle(NudgeColor.inkSoft)
                    .padding(.horizontal, NudgeSpace.s).frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Label(
                "Nudge keeps practical things and how you write. It never keeps how you feel.",
                systemImage: "checkmark.shield"
            )
            .font(NudgeFont.body(13, .regular, relativeTo: .footnote)).foregroundStyle(NudgeColor.inkSoft)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(NudgeSpace.m)
            .background(NudgeColor.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: NudgeRadius.row))
        }
    }

    private func fact(_ item: KnownItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "note.text").font(.system(size: 14, weight: .semibold))
                .foregroundStyle(NudgeColor.quiet).frame(width: 18).accessibilityHidden(true)
            words(item.text, item.source).accessibilityElement(children: .combine)
            RemoveKnown(item.text) { act(.remove(item.id)) }
        }
        .padding(.vertical, NudgeSpace.s)
    }

    private func row(_ friend: KnownFriend) -> some View {
        Button {
            act(.openFriend(friend.id))
        } label: {
            HStack(spacing: 10) {
                PersonPhoto(name: friend.fullName, photo: friend.photo, size: 32)
                words("\(friend.name) · \(friend.count) \(friend.count == 1 ? "thing" : "things")", friend.newest)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NudgeColor.quiet)
            }
            .padding(.vertical, NudgeSpace.s).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(friend.name)'s page")
    }

    private func words(_ text: String, _ under: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(text).font(NudgeFont.body(15, .semibold, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(under).font(NudgeFont.body(12, .regular, relativeTo: .caption)).foregroundStyle(NudgeColor.inkSoft)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// × at the end of something Nudge knows: it leaves the list, and Nudge won't use it.
struct RemoveKnown: View {
    let text: String
    let remove: () -> Void

    init(_ text: String, remove: @escaping () -> Void) {
        self.text = text
        self.remove = remove
    }

    var body: some View {
        Button(action: remove) {
            Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(NudgeColor.inkSoft)
                .frame(width: 30, height: 30).background(Circle().fill(NudgeColor.ink.opacity(0.05)))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \u{201C}\(text)\u{201D}")
    }
}

/// One friend on the page: how many things Nudge knows about them, and the newest.
public struct KnownFriend: Identifiable {
    public let id: String
    let name: String
    let fullName: String
    let photo: Image?
    let count: Int
    let newest: String

    /// - Parameters:
    ///   - name: the short name the row shows ("Noah").
    ///   - fullName: for the initials when there's no photo ("Noah Kim").
    public init(id: String, name: String, fullName: String, photo: Image?, count: Int, newest: String) {
        self.id = id
        self.name = name
        self.fullName = fullName
        self.photo = photo
        self.count = count
        self.newest = newest
    }
}

/// What a tap on the page asks for.
public enum NudgeKnowsAllAction: Equatable, Sendable {
    /// Nudge won't use it; the line stays in its note.
    case remove(String)
    case openFriend(String)
    /// The chat's box, to tell Nudge something about you.
    case tellMore
}

/// The page with short and long words, then with nothing known yet, for the gallery, the previews and the snapshot test.
public struct NudgeKnowsAllStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
            NudgeKnowsAll(
                you: [
                    .init(id: "1", .fact, "Vegetarian", source: "From your notes · Dec 3"),
                    .init(
                        id: "2", .fact, "Free most Tuesday evenings, and every other Friday once the class is over",
                        source: "From your notes · Nov 30"),
                ],
                friends: [
                    .init(
                        id: "noah", name: "Noah", fullName: "Noah Kim", photo: nil, count: 6,
                        newest: "Leaving for Indonesia in March"),
                    .init(
                        id: "priya", name: "Priya", fullName: "Priya Shah", photo: nil, count: 1,
                        newest: "Allergic to nuts, and her sister Lena's kids can't have dairy or eggs either"),
                ]
            ) { _ in }
            NudgeKnowsAll(you: [], friends: []) { _ in }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Everything Nudge knows") {
    ScrollView { NudgeKnowsAllStates().padding(20) }.nudgeSoftPage()
}

#Preview("Everything Nudge knows, dark") {
    ScrollView { NudgeKnowsAllStates().padding(20) }.nudgeSoftPage().preferredColorScheme(.dark)
}
