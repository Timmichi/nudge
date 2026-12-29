import NudgeUI
import SwiftUI

/// Step 9: planning something with them, on the app's own new-promise sheet. "Not now" goes on.
struct SetupPlan: View {
    let flow: SetupFlow
    let friend: FriendItem
    @State private var today: TodayStore
    @State private var friends: FriendsStore
    @State private var photos = ContactPhotos()

    init(flow: SetupFlow, friend: FriendItem, api: Client) {
        self.flow = flow
        self.friend = friend
        _today = State(initialValue: TodayStore(api: api))
        _friends = State(initialValue: FriendsStore(api: api))
    }

    var body: some View {
        SetupPage(
            title: planned ? "You have a plan with \(name)" : "Want to plan something with \(name)?",
            line: planned
                ? "It’s in Coming up, and on Today when the day comes."
                : "Pick a day and it’s a promise. I’ll bring it up when the day comes.",
            main: planned ? SetupChoice(title: "Next") { flow.next() } : SetupChoice(title: "Pick a day", action: plan),
            quiet: planned ? nil : SetupChoice(title: "Not now") { flow.next() }
        ) {
            HStack(alignment: .bottom, spacing: NudgeSpace.l) {
                SetupAlien()
                FriendFace(
                    name: friend.initialsName, photo: photos.photo(for: friend.contactId) ?? flow.photo, size: 96
                )
                .modifier(Floating())
            }
        }
        .todaySheet(today, photos: photos, friends: friends, waits: false)
        .task {
            // Runs once a promise is made and Today has been read again.
            today.afterSave = { [flow] in flow.planned = true }
            // The sheet's today, and what's already promised.
            await today.load()
            await friends.load()
        }
    }

    private var planned: Bool { flow.planned }
    private var name: String { plainName(friend.name) }

    private func plan() {
        today.sheet = .card(
            .new([.init(id: friend.id, shortName: friend.name, contactId: friend.contactId, state: "open")]))
    }
}

/// Step 9 in practice: where to make a plan. The promise sheet would save a real one.
struct SetupPlanPractice: View {
    let flow: SetupFlow

    var body: some View {
        SetupPage(
            title: "Plan something with \(flow.name)",
            line: "Tap + Promise on Today and pick a day. I’ll bring it up when the day comes.",
            main: SetupChoice(title: "Next") { flow.next() }
        ) { SetupAlien() }
    }
}

/// Step 10: what Tell Nudge is for, then Today.
struct SetupTell: View {
    let flow: SetupFlow
    /// On to Today.
    let onEnd: () -> Void

    var body: some View {
        SetupPage(
            title: "Tell me things", line: "I’ll remember them and bring them up on the right day.",
            main: SetupChoice(title: flow.practice ? "Done" : "Go to Today", action: onEnd)
        ) {
            VStack(spacing: NudgeSpace.xl) {
                YouSaid("\(flow.name) has an exam on Friday")
                SetupAlien()
                // A picture of the bar on Today, so it's easy to find there.
                ActionBar().allowsHitTesting(false).accessibilityHidden(true)
            }
            .padding(.horizontal, NudgeSpace.xxl)
        }
    }
}
