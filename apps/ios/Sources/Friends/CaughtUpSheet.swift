import Combine
import NudgeUI
import SwiftUI

/// "We caught up" from a friend's menu (specs/008-stars-streak, "Logging an earlier day"; board b2): today or one of the
/// six days before, what you did, and anything to remember.
struct CaughtUpSheet: View {
    let friend: FriendItem
    let store: FriendsStore
    /// Today's: the promises it may have been, and keeping one.
    let board: TodayStore
    let photos: ContactPhotos
    /// What was saved, before the sheet closes: the Friends list shows its done pill.
    let saved: (FriendsStore.CaughtUp) -> Void
    let close: () -> Void
    /// Made once per sheet, so Save after a failed try sends the same id and never makes a second catch-up.
    @State private var id = UUID()
    /// These two aren't private, so a test can start with them filled in.
    @State var kind: CountsAs?
    @State var remember = ""
    @FocusState private var rememberTyping: Bool
    /// The day it happened ("2026-12-28"); nil is today.
    @State private var day: String?
    @State private var today = Self.today()
    @State private var isSaving = false
    /// A try was refused, or its answer couldn't be read. It may have been saved, so what was sent stays as it was and
    /// Save sends the same again.
    @State private var problem: String?
    /// "Was this that call?", after Save: a short sheet over this one, which stays as you left it.
    @State private var asked: WasThatIt?
    /// The note lines' ids, made once like `id`, so a resend never saves one twice. More than the field's limit fills.
    @State private var lineIds = (0..<20).map { _ in UUID() }
    /// What you said, kept so Save after a failed try does the same and doesn't ask again.
    @State private var answer: Answer?
    /// The promise has been kept: Save after that sends only what to remember.
    @State private var kept = false

    private enum Answer {
        case promise(WasThatIt)
        case itsOwn
    }

    var body: some View {
        NudgeSheet {
            Group {
                CaughtUpPicks(
                    name: friend.initialsName, photo: photos.photo(for: friend.contactId),
                    days: [today] + EarlierDay.before(today), across: 4, day: day ?? today, kind: $kind
                ) {
                    day = $0 == today ? nil : $0
                }
                // A few lines as it wraps, then it scrolls, as Welcome back's note does (`RememberField`).
                NudgeField("Anything to remember about \(plainName(friend.name))?") {
                    VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                        TextField("Optional", text: $remember, axis: .vertical).lineLimit(1...4)
                            .submitLabel(.done).focused($rememberTyping)
                            .accessibilityIdentifier("caught-up-remember")
                            .limited($remember, to: .details)
                            // Its ✓ key puts the keyboard away, as when it was one line; pasted lines stay.
                            .onChange(of: remember) { old, typed in
                                guard let kept = TypedChange.withoutReturn(from: old, to: typed) else { return }
                                remember = TypedLimit.details.fitted(kept, from: old)
                                rememberTyping = false
                            }
                        LimitCounter(text: remember, limit: .details)
                    }
                }
            }
            // Locked while saving, so what's saved is what's shown.
            .disabled(isSaving || problem != nil)
            if let problem {
                Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton(
                kind == nil ? "Pick what you did" : "Save", systemImage: kind == nil ? nil : "checkmark",
                isLoading: isSaving, action: save
            )
            .disabled(kind == nil)
            NudgeButton("Cancel", kind: .quiet, action: close).disabled(isSaving)
        }
        .nudgeSheetStaysOpen(isSaving)
        .nudgeSheet(
            isPresented: Binding {
                asked != nil
            } set: {
                if !$0 { asked = nil }
            }
        ) {
            if let asked {
                WasThatItSheet(asked: asked, photos: photos, friends: store) {
                    send(.promise(asked))
                } no: {
                    send(.itsOwn)
                }
            }
        }
        // After midnight today is another day: a choice no longer among the seven goes back to today.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in
            guard problem == nil else { return }
            today = Self.today()
            if let picked = day, !EarlierDay.before(today).contains(picked) { day = nil }
        }
    }

    private func save() {
        guard let kind, !isSaving else { return }
        if answer == nil, let fits = board.wasThatIt(kind, with: [friend.id], on: day) {
            rememberTyping = false
            asked = fits
        } else {
            send(answer ?? .itsOwn)
        }
    }

    private func send(_ said: Answer) {
        guard let kind, !isSaving else { return }
        answer = said
        asked = nil
        isSaving = true
        problem = nil
        Task {
            problem =
                switch said {
                case .promise(let promised): await keep(promised, kind)
                case .itsOwn: await log(kind)
                }
            if problem == nil { close() }
            isSaving = false
        }
    }

    /// Why it couldn't be saved; nil once it is, or once it waits for a connection.
    private func log(_ kind: CountsAs) async -> String? {
        let answer = await store.caughtUp(
            friend.id, name: plainName(friend.name), id: id, countsAs: kind, remember: remember, day: day, keptBy: board
        )
        switch answer {
        case .saved(let made): saved(made)
        // It waits on this phone, with a pill of its own.
        case .failed: break
        case .refused: return "Couldn’t save that. Try again."
        }
        return nil
    }

    /// What to remember has no catch-up to go on, so it's saved as Remember's line is; then the promise is kept, with
    /// Today's own pill and Undo, even when the line can't be saved. Answers why it couldn't.
    private func keep(_ asked: WasThatIt, _ kind: CountsAs) async -> String? {
        let about = RememberAsk(
            bubbleId: asked.promise.id, kind: kind,
            friends: [.init(id: friend.id, shortName: friend.name, contactId: friend.contactId)])
        var refused: String?
        for (line, id) in zip(RememberAsk.lines(remember), lineIds) {
            if case .problem(let words) = await board.remember(about, line: line, actionId: id) {
                refused = words
                break
            }
        }
        if !kept {
            kept = true
            Task { await board.thatWasIt(asked) }
        }
        return refused
    }

    /// Nudge's today, which starts at 3 AM; saved as today, it's sent without a day and the server fills in its own.
    static func today(from now: Date = .now) -> String { NudgeDay.of(now) }
}
