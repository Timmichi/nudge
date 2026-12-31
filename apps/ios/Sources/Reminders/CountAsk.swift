import Foundation
import NudgeUI
import SwiftUI

/// "Count this as catching up with Mom?", asked after a reminder about a friend is ticked (specs/012-reminders, "Does it
/// count?"; Tim, 2026-12-26). The tick is already saved, so closing it is a No. A repeating one asks each time.
struct CountAsk: Identifiable {
    /// The catch-up's bubble, made here, so sending it twice makes one.
    let id = UUID().uuidString.lowercased()
    let reminder: ReminderItem

    /// "Every Sunday"; nil when it doesn't repeat.
    var often: String? {
        reminder.repeats.map { words in
            let every = RepeatQuestion.every(words)
            return every.prefix(1).uppercased() + every.dropFirst()
        }
    }
}

extension TodayStore {
    /// Yes, count it: today's catch-up, with its stars and the friend's next due day, never Kept your word.
    func countCatchUp(_ asked: CountAsk, with friend: FriendItem, as kind: CountsAs) async {
        let started = ContinuousClock.now
        let name = plainName(friend.name)
        let change = WaitingChange(
            id: asked.id, bubbleId: nudgeToCatchUp(with: friend.id) ?? asked.id,
            what: .caughtUp(friendId: friend.id, countsAs: kind, day: nil), madeAt: .now, stars: kind.stars,
            name: "Catch up with \(name)")
        await save(
            "Count a reminder", hiding: nil, bubble: asked.id, stars: change.stars,
            waiting: (change, .done(kind, name, stars: change.stars, keptYourWord: 0))
        ) { [api] in
            await PromiseCalls.caughtUp(
                api, friendId: friend.id, id: asked.id, countsAs: kind, madeAt: change.madeAt)
        } then: { [weak self] counted in
            guard let self else { return }
            self.show(
                .done(
                    kind, name, stars: counted.stars, keptYourWord: 0,
                    noStars: Self.noStars(counted.noneBecause, names: name), weekFull: counted.weekFull),
                undo: Self.undo(asked.id, counted.changeId, stars: counted.stars, since: started))
            self.showRenewed(counted.renewed, stillWant: counted.stillWant)
        }
    }
}

extension PromiseCalls {
    /// POST /friends/:id/caught-up, done the day you tapped. A resend with the same `id` answers the catch-up already
    /// made.
    static func caughtUp(
        _ api: Client, friendId: String, id: String, countsAs: CountsAs, madeAt: Date
    ) async -> Saving.Answer<Kept> {
        guard let kind = Operations.caughtUp.Input.Body.jsonPayload.countsAsPayload(rawValue: countsAs.rawValue) else {
            return .refused("bad_request")
        }
        do {
            switch try await api.caughtUp(
                path: .init(id: friendId), body: .json(.init(id: id, countsAs: kind, madeAt: madeAt)))
            {
            case .created(let created):
                let body = try created.body.json
                return .saved(
                    Kept(
                        stars: body.stars.kind, keptYourWord: 0, noneBecause: body.stars.noneBecause?.rawValue,
                        weekFull: body.stars.weekFull == true, starTotal: body.starTotal, changeId: body.changeId,
                        renewed: body.rhythmRenewed.map {
                            Renewed(friendId: $0.friendId, name: $0.shortName, nextDueOn: $0.nextDueOn)
                        },
                        stillWant: body.stillWant.map {
                            StillWant(bubbleId: $0.bubbleId, friendId: $0.friendId, text: $0.text)
                        }))
            case .ok(let ok):
                // An earlier try made it and its answer was lost.
                let body = try ok.body.json
                return .saved(
                    Kept(
                        stars: body.stars.kind, keptYourWord: 0, noneBecause: body.stars.noneBecause?.rawValue,
                        weekFull: body.stars.weekFull == true, starTotal: body.starTotal, changeId: body.changeId))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }
}

/// The question itself (board "Tick off a reminder").
struct CountAskSheet: View {
    let asked: CountAsk
    let store: TodayStore
    let photos: ContactPhotos
    let friends: FriendsStore
    /// What you did, when the reminder's words don't say.
    @State private var picked: CountsAs?

    var body: some View {
        if let friend = friends.all.first(where: { $0.id == asked.reminder.friendId }) {
            question(friend)
        } else {
            Color.clear.onAppear { store.sheet = nil }
        }
    }

    private func question(_ friend: FriendItem) -> some View {
        let said = PromiseAsk.kind(of: asked.reminder, friend: friend)
        let kind = said ?? picked
        return NudgeSheet {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                SavedLine(asked.reminder.what, detail: asked.often)
                FriendSheetTop(
                    "Did you catch up?", detail: "Count this as catching up with \(plainName(friend.name))?",
                    name: friend.initialsName, photo: photos.photo(for: friend.contactId))
                if let said {
                    row(said)
                } else {
                    SheetGroup("What did you do?") {
                        WhatYouDid(
                            stars: Dictionary(uniqueKeysWithValues: CountsAs.allCases.map { ($0, $0.stars) }),
                            picked: picked
                        ) { picked = $0 }
                    }
                }
            }
        } footer: {
            NudgeButton("Yes, count it") {
                guard let kind else { return }
                store.logOrAsk(kind, with: [friend.id]) { await store.countCatchUp(asked, with: friend, as: kind) }
            }
            .disabled(kind == nil)
            NudgeButton("No, just the reminder", kind: .choice) { store.sheet = nil }
        }
    }

    /// "Called ★ 20".
    private func row(_ kind: CountsAs) -> some View {
        HStack(spacing: NudgeSpace.xs) {
            Text(kind.did).foregroundStyle(NudgeColor.ink)
            Spacer(minLength: NudgeSpace.s)
            RainbowStar(size: 16, relativeTo: .body)
            Text("\(kind.stars)").foregroundStyle(NudgeColor.maroon)
        }
        .font(NudgeFont.textStrong)
        .padding(.horizontal, 14).frame(minHeight: 44)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(NudgeColor.line))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.did), \(kind.stars) stars")
    }
}
