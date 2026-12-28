import NudgeUI
import OSLog
import SwiftUI

/// × on a fact Nudge knows (spec 015, "A line Nudge won't use"): its line is marked, and the fact leaves the list at
/// once. The pill with Undo waits for the server's yes. A change the server didn't get is put back, with a line.
@MainActor @Observable final class WontUse {
    struct Fact: Equatable {
        let lineId: String
        /// You added it yourself, so Undo puts it back as yours. Otherwise it's Nudge's own.
        let byYou: Bool
    }

    struct Pill: Equatable {
        let id = UUID()
        let fact: Fact
    }

    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")
    private let api: Client
    private let clock: any Clock<Duration>
    /// The lines off the list: marked, or on their way to it.
    private(set) var lines: Set<String> = []
    /// The lines the server has said yes to.
    private var marked: Set<String> = []
    private(set) var pill: Pill?
    var problem: String?
    /// The lines whose Undo is on its way: a list read meanwhile may still leave them out.
    private(set) var undoing: Set<String> = []
    /// The last change sent. The next waits for it, so two quick taps reach the server in the order they were made.
    private var last: Task<Answer, Never>?

    init(api: Client, clock: any Clock<Duration> = ContinuousClock()) {
        self.api = api
        self.clock = clock
    }

    func mark(_ fact: Fact) async {
        guard lines.insert(fact.lineId).inserted else { return }
        problem = nil
        switch await send(.removed, fact) {
        case .yes:
            marked.insert(fact.lineId)
            problem = nil
            // Undo may have been tapped again while this waited its turn.
            if lines.contains(fact.lineId) { show(fact) }
        case .noLine: break
        case .failed where !marked.contains(fact.lineId):
            lines.remove(fact.lineId)
            problem = "Couldn't remove that. Check your connection, then try again."
        case .failed: break
        }
    }

    /// Undo on the pill: the fact comes back in the same words. If that didn't get through it's still marked, so the pill
    /// comes back with it, unless a newer one shows by then.
    func undo() async {
        guard let fact = pill?.fact else { return }
        pill = nil
        problem = nil
        lines.remove(fact.lineId)
        undoing.insert(fact.lineId)
        defer { undoing.remove(fact.lineId) }
        switch await send(fact.byYou ? .you : .allowed, fact) {
        case .yes:
            marked.remove(fact.lineId)
            problem = nil
        case .noLine: lines.insert(fact.lineId)
        case .failed:
            lines.insert(fact.lineId)
            if pill == nil { show(fact) }
            problem = "Couldn't reach Nudge. Check your connection, then try again."
        }
    }

    private enum Answer {
        case yes, failed
        /// Its note was deleted meanwhile, so the fact is gone, with nothing to undo.
        case noLine
    }

    private func send(_ known: Operations.changeNoteLine.Input.Body.jsonPayload.knownPayload, _ fact: Fact) async
        -> Answer
    {
        let change = Task<Answer, Never> { [api, last] in
            _ = await last?.value
            do {
                let answer = try await api.changeNoteLine(
                    path: .init(id: fact.lineId), body: .json(.init(known: known)))
                if case .notFound = answer { return .noLine }
                _ = try answer.ok
                return .yes
            } catch {
                Self.log.error(
                    "PATCH /v1/notes/lines/:id failed: \(String(describing: type(of: error)), privacy: .public)")
                return .failed
            }
        }
        last = change
        return await change.value
    }

    /// For as long as other Undos show. The next one changes the pill in place.
    private func show(_ fact: Fact) {
        let shown = Pill(fact: fact)
        pill = shown
        AccessibilityNotification.Announcement("\(Self.title). \(Self.detail).").post()
        Task { [clock] in
            try? await clock.sleep(for: NudgeMotion.undoWindow)
            if self.pill == shown { self.pill = nil }
        }
    }

    static let title = "Nudge won't use this"
    static let detail = "It's still in your note"

    /// Whether the pill keeps to two lines on a bar. With larger words it grew to four, and its top was cut off.
    static func fitsBar(_ size: DynamicTypeSize) -> Bool { size <= .xLarge }
}

/// The pill for a fact just marked, with Undo.
struct WontUsePill: View {
    let store: WontUse

    var body: some View {
        if let pill = store.pill {
            ToastStack(
                Toast(WontUse.title, detail: WontUse.detail, undo: { Task { await store.undo() } }),
                message: pill.id.uuidString
            )
            // Its own height, also over a lower title, which would press its two lines together.
            .fixedSize(horizontal: false, vertical: true)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

extension View {
    /// The pill for a fact just marked, over this view.
    /// - Parameters:
    ///   - inPlace: on a bar, whose words fade out while it shows, so none stick out beside it. Otherwise it lies over
    ///     the top of the view.
    ///   - shown: false where another spot on the page shows it.
    func wontUsePill(_ store: WontUse, inPlace: Bool, shown: Bool) -> some View {
        animation(NudgeMotion.settle) { $0.opacity(inPlace && shown && store.pill != nil ? 0 : 1) }
            .overlay(alignment: inPlace ? .center : .top) {
                ZStack {
                    if shown { WontUsePill(store: store) }
                }
                .animation(NudgeMotion.settle, value: store.pill)
            }
    }
}
