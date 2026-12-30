import Foundation
import NudgeUI

/// Something you did for a friend, logged from Today: POST /v1/friends/:id/caught-up.
enum CatchUpCalls {
    struct Made: Sendable {
        /// The done bubble it made, which Undo takes back.
        let bubbleId: String
        let kept: PromiseCalls.Kept
        /// Made by an earlier try whose answer was lost.
        var earlier = false
        /// As the server saved it, which that earlier try may have sent as something else.
        let countsAs: CountsAs
    }

    /// `id` is the new bubble's, made once per tap, so a resend never logs it twice. `day` is an earlier one; nil is
    /// the day of `madeAt`, when you tapped (nil: now).
    static func caughtUp(
        _ api: Client, friendId: String, id: String, countsAs: CountsAs, day: String? = nil, details: String? = nil,
        madeAt: Date? = nil
    ) async -> Saving.Answer<Made> {
        guard let kind = Operations.caughtUp.Input.Body.jsonPayload.countsAsPayload(rawValue: countsAs.rawValue) else {
            return .refused("bad_request")
        }
        do {
            switch try await api.caughtUp(
                path: .init(id: friendId),
                body: .json(.init(id: id.lowercased(), countsAs: kind, details: details, day: day, madeAt: madeAt)))
            {
            case .created(let created):
                let body = try created.body.json
                return .saved(
                    Made(
                        bubbleId: body.bubble.id,
                        kept: PromiseCalls.Kept(
                            stars: body.stars.kind, keptYourWord: body.stars.keptYourWord,
                            noneBecause: body.stars.noneBecause?.rawValue, weekFull: body.stars.weekFull == true,
                            starTotal: body.starTotal, changeId: body.changeId,
                            renewed: body.rhythmRenewed.map {
                                .init(friendId: $0.friendId, name: $0.shortName, nextDueOn: $0.nextDueOn)
                            }, flame: body.streak?.wentUp?.to),
                        countsAs: CountsAs(rawValue: body.bubble.countsAs.rawValue) ?? countsAs))
            // Made by an earlier try of this same tap. The generated client gives its answer a type of its own.
            case .ok(let ok):
                let body = try ok.body.json
                return .saved(
                    Made(
                        bubbleId: body.bubble.id,
                        kept: PromiseCalls.Kept(
                            stars: body.stars.kind, keptYourWord: body.stars.keptYourWord,
                            noneBecause: body.stars.noneBecause?.rawValue, weekFull: body.stars.weekFull == true,
                            starTotal: body.starTotal, changeId: body.changeId,
                            renewed: body.rhythmRenewed.map {
                                .init(friendId: $0.friendId, name: $0.shortName, nextDueOn: $0.nextDueOn)
                            }, flame: body.streak?.wentUp?.to), earlier: true,
                        countsAs: CountsAs(rawValue: body.bubble.countsAs.rawValue) ?? countsAs))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }
}

extension TodayStore {
    /// What you did for a friend who's due, from their sheet: "Catch up with Leo" leaves Today, the stars are for what
    /// you did, and Undo puts both back (specs/008-stars-streak, "Bubbles"). Nothing asks "Still want to…?": this
    /// was the answer to that very suggestion. `day` is an earlier one ("I did it earlier"); nil is today.
    func caughtUp(_ item: TodayBoard.Item, by countsAs: CountsAs, on day: String? = nil) async {
        guard let friend = item.friends.first else { return }
        let done = startDone(item.id, countsAs, with: plainName(friend.shortName), shown: countsAs.stars)
        let change = WaitingChange(
            id: UUID().uuidString.lowercased(), bubbleId: item.id,
            what: .caughtUp(friendId: friend.id, countsAs: countsAs, day: day), madeAt: .now, stars: countsAs.stars,
            name: item.sheetTitle)
        await save(
            "Caught up", hiding: item.id, stars: done.moved,
            waiting: (change, .done(countsAs, done.names, stars: countsAs.stars, keptYourWord: 0))
        ) { [api] in
            await CatchUpCalls.caughtUp(
                api, friendId: friend.id, id: change.id, countsAs: countsAs, day: day, madeAt: change.madeAt)
        } then: { [weak self] made in
            self?.dropDrafts(of: item.id)
            self?.finish(done, made.kept, undoing: made.bubbleId)
        }
    }

    /// "We caught up" from Friends. With no answer it waits on this phone and shows its own pill, with Undo; "Catch up
    /// with Leo" leaves Today meanwhile. `id` is made once per sheet, so a resend never logs it twice.
    func caughtUp(
        with friendId: String, name: String, id: UUID, by countsAs: CountsAs, details: String?, on day: String?
    ) async -> Saving.Answer<CatchUpCalls.Made> {
        let id = id.uuidString.lowercased()
        let change = WaitingChange(
            id: id, bubbleId: nudgeToCatchUp(with: friendId) ?? id,
            what: .caughtUp(friendId: friendId, countsAs: countsAs, day: day, details: details), madeAt: .now,
            stars: countsAs.stars, name: "Catch up with \(name)")
        var answer = Saving.Answer<CatchUpCalls.Made>.failed(neverLeft: true)
        if await !startWaiting(change) {
            answer = await CatchUpCalls.caughtUp(
                api, friendId: friendId, id: id, countsAs: countsAs, day: day, details: details,
                madeAt: change.madeAt
            ).waitingForSignIn
        }
        if stillWaits(change, after: answer) {
            show(
                .done(countsAs, name, stars: countsAs.stars, keptYourWord: 0),
                undo: Undo(bubbleId: change.bubbleId, changeId: id, stars: change.stars, waiting: true))
        }
        return answer
    }

    /// "Catch up with Leo" on Today, which any catch-up with them answers.
    func nudgeToCatchUp(with friendId: String) -> String? {
        board?.days.first?.open.first { $0.kind == .rhythm && $0.friends.contains { $0.id == friendId } }?.id
    }

    /// Done from Show up now or welcome back: "Catch up with Leo" catches you up by what you opened, a text or a call;
    /// anything else is that bubble done, for `friendIds` (nil: everyone on it).
    func finish(_ showUp: ShowUp, friendIds: [String]?) async {
        if showUp.item.kind == .rhythm {
            await caughtUp(showUp.item, by: showUp.kind)
        } else {
            await keep(showUp.answering, friendIds: friendIds)
        }
    }
}
