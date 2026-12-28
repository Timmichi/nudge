import Foundation
import Observation
import os

/// Your choices for Nudge's own three notifications, as GET /v1/me gives them: the evening review and Due today
/// (stillOpen*), each with a switch and a time ("20:00"), and the switch for Last day for your flame
/// (checkInWarningOn).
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
    /// The last change didn't save; it went back to what is saved.
    private(set) var saveFailed = false
    /// What the server has, as far as this phone knows: a change that doesn't save goes back to it.
    private var saved: NotificationSettings?
    /// The latest save. Each waits for the one before, so the server gets your changes in the order you made them.
    private var lastSave: Task<Void, Never>?
    /// How many changes you have made; a read that started before the latest one doesn't overwrite it.
    private var changesMade = 0
    private let api: Client
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    private typealias Sent = Operations.patchMe.Input.Body.jsonPayload.notificationsPayload

    init(api: Client) { self.api = api }

    func load() async {
        // A save still on its way would make the read show what was there before it.
        await lastSave?.value
        let changesAtStart = changesMade
        do {
            let read = try await api.getMe().ok.body.json.notifications
            // You flipped something while this read was on its way; it would put that back.
            guard changesMade == changesAtStart else { return }
            saved = read
            state = .loaded(read)
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("GET /v1/me failed: \(String(describing: type(of: error)), privacy: .public)")
            if case .loaded = state { return }
            state = .failed
        }
    }

    /// Shows the change at once, so the switch or time doesn't wait on the network, then saves it after any save
    /// still on its way. Answers the save, for tests.
    @discardableResult func change(_ change: Change) -> Task<Void, Never> {
        switch change {
        case .reviewOn(let on): set(\.reviewOn, on) { $0.reviewOn = on }
        case .reviewAt(let at): set(\.reviewAt, at) { $0.reviewAt = at }
        case .stillOpenOn(let on): set(\.stillOpenOn, on) { $0.stillOpenOn = on }
        case .stillOpenAt(let at): set(\.stillOpenAt, at) { $0.stillOpenAt = at }
        case .checkInWarningOn(let on): set(\.checkInWarningOn, on) { $0.checkInWarningOn = on }
        }
    }

    private func set<Value: Equatable & Sendable>(
        _ field: WritableKeyPath<NotificationSettings, Value>, _ value: Value, _ fill: (inout Sent) -> Void
    ) -> Task<Void, Never> {
        guard case .loaded(var chosen) = state else { return Task {} }
        chosen[keyPath: field] = value
        state = .loaded(chosen)
        changesMade += 1
        saveFailed = false
        var sent = Sent()
        fill(&sent)
        let before = lastSave
        let save = Task {
            await before?.value
            if await send(sent) {
                saved?[keyPath: field] = value
                return
            }
            saveFailed = true
            // Back to what's saved, unless a newer change to the same setting is on screen (it saves next).
            guard case .loaded(var shown) = state, shown[keyPath: field] == value, let saved else { return }
            shown[keyPath: field] = saved[keyPath: field]
            state = .loaded(shown)
        }
        lastSave = save
        return save
    }

    /// Sends one change; answers whether the server saved it.
    private func send(_ sent: Sent) async -> Bool {
        do {
            if case .ok = try await api.patchMe(body: .json(.init(notifications: sent))) { return true }
            Self.log.error("PATCH /v1/me was refused")
        } catch {
            Self.log.error("PATCH /v1/me failed: \(String(describing: type(of: error)), privacy: .public)")
        }
        return false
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
