import NudgeUI
import SwiftUI

/// Show up now (specs/007-hold-drop, "What you can do" 2; the final frames `Show up · Text` to `Show up · Meet up`): one
/// sheet for a nudge or a promise, its part by what the bubble counts as. On top the friend, "Show up now · Noah", what
/// to do ("Call Noah") and its kind and stars; then what you wrote; then the button that finishes it, which is the
/// same done as Did it or Already showed up. It reads the bubble from Today's board by its id, so it closes by itself
/// once the bubble is answered elsewhere.
struct ShowUpSheet: View {
    let id: String
    let store: TodayStore
    let photos: ContactPhotos
    let friends: FriendsStore

    var body: some View {
        if let found = store.board?.showUp(id) {
            sheet(ShowUp(item: found.item, answering: found.answering), answering: found.answering)
        } else {
            // Answered elsewhere, opened from a card kept open after it left the board, changed to "Just you", or a
            // nudge moved to tomorrow: nothing to show, so it closes rather than stay up empty.
            Color.clear.onAppear { store.sheet = nil }
        }
    }

    private func sheet(_ showUp: ShowUp, answering: PromiseItem) -> some View {
        NudgeSheet {
            HStack(alignment: .center, spacing: NudgeSpace.m) {
                if let friend = showUp.item.friends.first {
                    FriendFace(name: fullName(friend), photo: photos.photo(for: friend.contactId), size: 48)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(showUp.eyebrow).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).lineLimit(1)
                    Text(showUp.title).font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(showUp.line).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            NudgeField("You wrote") {
                VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                    Text(showUp.item.title)
                    if !showUp.details.isEmpty {
                        Text(showUp.details).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                    }
                }
            }
        } footer: {
            NudgeButton(showUp.doneWords, systemImage: showUp.kind.systemImage) {
                store.sheet = nil
                Task { await store.keep(answering) }
            }
            Text(showUp.notYet).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
    }

    /// The friend's whole name for their initials, as Friends has it; the bubble's short name before Friends loads.
    private func fullName(_ friend: TodayBoard.Friend) -> String {
        friends.all.first { $0.id == friend.id }?.initialsName ?? friend.shortName
    }
}

/// Show up now's words for a bubble, by what it counts as. Never "he" or "she": the app doesn't know.
struct ShowUp {
    let item: TodayBoard.Item
    /// The bubble as answering it needs: a promise's own card, or a nudge as a promise on its day.
    let answering: PromiseItem

    var kind: CountsAs { answering.countsAs }
    var isPromise: Bool { item.promise != nil }
    /// "Noah", "Sam & Priya".
    var names: String { PromiseItem.joined(item.friends.map(\.shortName)) }
    var details: String { item.promise?.details ?? item.nudge?.details ?? "" }

    /// "Show up now · Noah".
    var eyebrow: String { names.isEmpty ? "Show up now" : "Show up now · \(names)" }

    /// What to do, as each frame says it: "Call Noah", "Take a moment for Noah", "Meet up with Sam & Priya".
    var title: String {
        switch kind {
        case .text: "Text \(names)"
        case .call: "Call \(names)"
        case .thinkOfThem: "Take a moment for \(names)"
        case .play: "Play with \(names)"
        case .give: "Give it to \(names)"
        case .help: "Help \(names)"
        case .meetUp: "Meet up with \(names)"
        }
    }

    /// "Call · ★ 20"; a promise adds its time and place: "Meet up · ★ 40 · 12:30 PM · Café Luna".
    var line: String {
        var parts = ["\(kind.title) · ★ \(item.stars)"]
        if let time = item.promise?.time { parts.append(PromiseItem.clock(time)) }
        if let place = item.promise?.place, !place.isEmpty { parts.append(place) }
        return parts.joined(separator: " · ")
    }

    /// The button that finishes it, in the kind's own words: "We met up", "I helped".
    var doneWords: String {
        switch kind {
        case .text: "We texted"
        case .call: "We talked"
        case .thinkOfThem: "I'm done"
        case .play: "We played"
        case .give: item.friends.count == 1 ? "\(names) has it" : "They have it"
        case .help: "I helped"
        case .meetUp: "We met up"
        }
    }

    /// The small line under the buttons.
    var notYet: String {
        if kind == .thinkOfThem { return "Nothing to open; just a moment for \(names)" }
        return isPromise ? "Not yet? Leave it and the promise stays" : "Not yet? Leave it and it stays on Today"
    }
}

extension TodayBoard {
    /// Show up now's bubble, as answering it needs: a promise on any of the 7 days (its sheet offers Show up now ahead
    /// of its day), a nudge on today only (one set aside on another phone moves to tomorrow). Nil once it's answered,
    /// and for a promise to yourself, which has no one to show up for (spec F6).
    func showUp(_ id: String) -> (item: Item, answering: PromiseItem)? {
        for (index, day) in days.enumerated() {
            guard let item = day.open.first(where: { $0.id == id }) else { continue }
            guard item.promise != nil || index == 0, let answering = item.answering(on: day.date),
                !answering.isForYourself
            else { return nil }
            return (item, answering)
        }
        return nil
    }
}
