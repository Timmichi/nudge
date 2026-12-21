import Foundation
import Observation
import os

/// Your choices for Nudge's own three notifications, as GET /v1/me gives them: the evening review and Still open, each
/// with a switch and a time ("20:00"), and the check-in warning's switch.
typealias NotificationSettings = Operations.getMe.Output.Ok.Body.jsonPayload.notificationsPayload

/// Settings › Notifications (specs/012-reminders, spec 10): reads your choices from GET /v1/me and saves each change on
/// its own with PATCH /v1/me, so a change made on another phone meanwhile isn't undone.
@MainActor @Observable final class NotificationSettingsStore {
    enum State: Equatable {
        case loading
        case loaded(NotificationSettings)
        case failed
    }

    /// One change: a switch, or a time as HH:MM on your clock.
    enum Change {
        case reviewOn(Bool)
        case reviewAt(String)
        case stillOpenOn(Bool)
        case stillOpenAt(String)
        case checkInWarningOn(Bool)
    }

    private(set) var state = State.loading
    /// The last change didn't save; the page then shows what is saved, read again.
    private(set) var saveFailed = false
    private let api: Client
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client) { self.api = api }

    func load() async {
        do {
            state = .loaded(try await api.getMe().ok.body.json.notifications)
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("GET /v1/me failed: \(String(describing: type(of: error)), privacy: .public)")
            // A failed read again after a refused save keeps what's shown, rather than hiding the whole page.
            if case .loaded = state { return }
            state = .failed
        }
    }

    /// Shows the change at once, so the switch or time doesn't wait on the network, then saves it. The answer isn't
    /// shown: two quick changes could come back in the other order and undo the newer one on screen.
    @discardableResult func change(_ change: Change) -> Task<Void, Never> {
        guard case .loaded(var chosen) = state else { return Task {} }
        var sent = Operations.patchMe.Input.Body.jsonPayload.notificationsPayload()
        switch change {
        case .reviewOn(let on): (chosen.reviewOn, sent.reviewOn) = (on, on)
        case .reviewAt(let at): (chosen.reviewAt, sent.reviewAt) = (at, at)
        case .stillOpenOn(let on): (chosen.stillOpenOn, sent.stillOpenOn) = (on, on)
        case .stillOpenAt(let at): (chosen.stillOpenAt, sent.stillOpenAt) = (at, at)
        case .checkInWarningOn(let on): (chosen.checkInWarningOn, sent.checkInWarningOn) = (on, on)
        }
        state = .loaded(chosen)
        saveFailed = false
        return Task { await save(sent) }
    }

    private func save(_ sent: Operations.patchMe.Input.Body.jsonPayload.notificationsPayload) async {
        do {
            if case .ok = try await api.patchMe(body: .json(.init(notifications: sent))) { return }
            Self.log.error("PATCH /v1/me was refused")
        } catch {
            Self.log.error("PATCH /v1/me failed: \(String(describing: type(of: error)), privacy: .public)")
        }
        saveFailed = true
        await load()
    }

    /// "18:05" → 6:05 PM on `day`, for the time picker; nil for anything that isn't HH:MM.
    static func date(_ clock: String, on day: Date) -> Date? {
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }

    /// 6:05 PM → "18:05", on the 24-hour clock the server reads.
    static func clock(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
