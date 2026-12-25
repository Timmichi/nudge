import NudgeUI
import OSLog
import SwiftUI

/// What Nudge knows, from the chat's ⋯ (spec 010, "The menu"): read each time it opens, so it's never out of date.
@MainActor @Observable final class KnowsStore {
    struct Known: Equatable {
        struct Fact: Equatable {
            let lineId, text, day: String
            /// You added it yourself.
            let byYou: Bool
        }
        struct Friend: Equatable {
            let id: String
            let count: Int
            let newest: String
        }
        let you: [Fact]
        let friends: [Friend]
    }

    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")
    private let api: Client
    /// Nil until it has loaded.
    private(set) var known: Known?
    private(set) var problem: String?
    /// × on a fact about you, and its Undo.
    let wontUse: WontUse

    init(api: Client, clock: any Clock<Duration> = ContinuousClock()) {
        self.api = api
        wontUse = WontUse(api: api, clock: clock)
    }

    /// The facts about you, without the ones marked "Nudge won't use this".
    var you: [Known.Fact] { known?.you.filter { !wontUse.lines.contains($0.lineId) } ?? [] }

    func load() async {
        problem = nil
        do {
            let body = try await api.getKnows().ok.body.json
            known = Known(
                you: body.you.map { .init(lineId: $0.lineId, text: $0.text, day: $0.day, byYou: $0.by == .you) },
                friends: body.friends.map { .init(id: $0.friendId, count: $0.count, newest: $0.newest) })
        } catch {
            Self.log.error("GET /v1/knows failed: \(String(describing: type(of: error)), privacy: .public)")
            problem = "Couldn't reach Nudge. Check your connection, then try again."
        }
    }

    func remove(_ lineId: String) async {
        guard let fact = you.first(where: { $0.lineId == lineId }) else { return }
        await wontUse.mark(.init(lineId: lineId, byYou: fact.byYou))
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
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Over the title, where it leaves Done free. With larger words that's too narrow, so it goes under the title.
        let pillUnder = !WontUse.fitsBar(typeSize)
        VStack(spacing: NudgeSpace.m) {
            HStack(spacing: NudgeSpace.s) {
                HStack(spacing: NudgeSpace.s) {
                    NudgeMark(size: 18)
                    Text("What Nudge knows").font(NudgeFont.barTitle).foregroundStyle(NudgeColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .wontUsePill(store.wontUse, inPlace: true, shown: !pillUnder)
                Button("Done") { dismiss() }.font(NudgeFont.button).foregroundStyle(NudgeColor.ink)
                    .padding(.horizontal, NudgeSpace.m).frame(minHeight: 44)
            }
            .padding(.top, NudgeSpace.l)
            // The pill reaches past the title, over the list.
            .zIndex(1)
            // Above the list, where the pill never covers it.
            if let problem = store.problem ?? store.wontUse.problem {
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    Text(problem).font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                    if store.known == nil {
                        Button("Try again") { Task { await store.load() } }.font(NudgeFont.button)
                            .foregroundStyle(NudgeColor.ink).frame(minHeight: 44)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: NudgeSpace.l) {
                    if let known = store.known {
                        NudgeKnowsAll(you: store.you.map(item), friends: known.friends.compactMap(row), act: act)
                    } else if store.problem == nil {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
                    }
                }
                .padding(.bottom, NudgeSpace.xxl)
                .animation(NudgeMotion.settle, value: store.you)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .wontUsePill(store.wontUse, inPlace: false, shown: pillUnder)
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
