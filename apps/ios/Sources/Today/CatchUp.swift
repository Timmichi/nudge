import Foundation
import NudgeUI

/// Something you did for a friend, logged from Today: POST /v1/friends/:id/caught-up.
enum CatchUpCalls {
    struct Made: Sendable {
        /// The done bubble it made, which Undo takes back.
        let bubbleId: String
        let kept: PromiseCalls.Kept
    }

    /// `id` is the new bubble's, made once per tap, so a resend never logs it twice. `day` is an earlier one; nil is
    /// today.
    static func caughtUp(
        _ api: Client, friendId: String, id: UUID, countsAs: CountsAs, day: String? = nil
    ) async -> Saving.Answer<Made> {
        guard let kind = Operations.caughtUp.Input.Body.jsonPayload.countsAsPayload(rawValue: countsAs.rawValue) else {
            return .refused("bad_request")
        }
        do {
            switch try await api.caughtUp(
                path: .init(id: friendId), body: .json(.init(id: id.uuidString.lowercased(), countsAs: kind, day: day)))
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
                            }, flame: body.streak?.wentUp?.to)))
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
                            }, flame: body.streak?.wentUp?.to)))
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
        let id = UUID()
        let done = startDone(item.id, countsAs, with: plainName(friend.shortName), shown: countsAs.stars)
        await save("Caught up", hiding: item.id, stars: done.moved) { [api] in
            await CatchUpCalls.caughtUp(api, friendId: friend.id, id: id, countsAs: countsAs, day: day)
        } then: { [weak self] made in
            self?.dropDrafts(of: item.id)
            self?.finish(done, made.kept, undoing: made.bubbleId)
        }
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
