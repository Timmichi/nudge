import NudgeUI
import OSLog
import SwiftUI

/// What Nudge knows, from the chat's ⋯ (spec 010, "The menu"): read each time it opens, so it's never out of date.
@MainActor @Observable final class KnowsStore {
    struct Known: Equatable {
        struct Fact: Equatable { let lineId, text, day: String }
        struct Friend: Equatable {
            let id: String
            let count: Int
            let newest: String
        }
        var you: [Fact]
        var friends: [Friend]
    }

    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")
    private let api: Client
    /// Nil until it has loaded.
    private(set) var known: Known?
    private(set) var problem: String?

    init(api: Client) { self.api = api }

    func load() async {
        problem = nil
        do {
            let body = try await api.getKnows().ok.body.json
            known = Known(
                you: body.you.map { .init(lineId: $0.lineId, text: $0.text, day: $0.day) },
                friends: body.friends.map { .init(id: $0.friendId, count: $0.count, newest: $0.newest) })
        } catch {
            Self.log.error("GET /v1/knows failed: \(String(describing: type(of: error)), privacy: .public)")
            problem = "Couldn't reach Nudge. Check your connection, then try again."
        }
    }

    /// × : gone at once, and back with a line if the server didn't get it.
    func remove(_ lineId: String) async {
        guard let place = known?.you.firstIndex(where: { $0.lineId == lineId }), let fact = known?.you.remove(at: place)
        else { return }
        problem = nil
        do {
            _ = try await api.changeNoteLine(path: .init(id: lineId), body: .json(.init(known: .removed))).ok
        } catch {
            Self.log.error(
                "PATCH /v1/notes/lines/:id failed: \(String(describing: type(of: error)), privacy: .public)")
            // Counted first: reading `known` inside its own insert is two accesses at once, which stops the app.
            let end = known?.you.count ?? 0
            known?.you.insert(fact, at: min(place, end))
            problem = "Couldn't remove that. Check your connection, then try again."
        }
    }

    /// "From your notes · Dec 3".
    static func source(_ day: String) -> String {
        guard let date = try? Date(day, strategy: Date.ISO8601FormatStyle().year().month().day()) else {
            return "From your notes"
        }
        return "From your notes · \(date.formatted(Date.FormatStyle(timeZone: .gmt).month(.abbreviated).day()))"
    }
}

struct KnowsSheet: View {
    @State var store: KnowsStore
    let friends: FriendsStore
    let photos: ContactPhotos
    let openFriend: (String) -> Void
    /// The chat's box, with the keyboard.
    let tellMore: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: NudgeSpace.m) {
            HStack(spacing: NudgeSpace.s) {
                NudgeMark(size: 18)
                Text("What Nudge knows").font(NudgeFont.barTitle).foregroundStyle(NudgeColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button("Done") { dismiss() }.font(NudgeFont.button).foregroundStyle(NudgeColor.ink)
                    .padding(.horizontal, NudgeSpace.m).frame(minHeight: 44)
            }
            .padding(.top, NudgeSpace.l)
            ScrollView {
                VStack(alignment: .leading, spacing: NudgeSpace.l) {
                    if let problem = store.problem {
                        Text(problem).font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                        if store.known == nil {
                            Button("Try again") { Task { await store.load() } }.font(NudgeFont.button)
                                .foregroundStyle(NudgeColor.ink).frame(minHeight: 44)
                        }
                    }
                    if let known = store.known {
                        NudgeKnowsAll(you: known.you.map(item), friends: known.friends.compactMap(row), act: act)
                    } else if store.problem == nil {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
                    }
                }
                .padding(.bottom, NudgeSpace.xxl)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
        }
        .padding(.horizontal, NudgeSheetSpace.side)
        .task { await store.load() }
    }

    private func item(_ fact: KnowsStore.Known.Fact) -> KnownItem {
        KnownItem(id: fact.lineId, .fact, fact.text, source: KnowsStore.source(fact.day))
    }

    /// A friend this phone hasn't loaded has no name to show, and no row.
    private func row(_ known: KnowsStore.Known.Friend) -> KnownFriend? {
        guard let friend = friends.all.first(where: { $0.id == known.id }) else { return nil }
        return KnownFriend(
            id: known.id, name: friend.name, fullName: friend.fullName, photo: photos.photo(for: friend.contactId),
            count: known.count, newest: known.newest)
    }

    private func act(_ action: NudgeKnowsAllAction) {
        switch action {
        case .remove(let id): Task { await store.remove(id) }
        case .openFriend(let id):
            dismiss()
            openFriend(id)
        case .tellMore:
            dismiss()
            tellMore()
        }
    }
}
