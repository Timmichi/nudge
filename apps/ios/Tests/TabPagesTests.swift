import SwiftUI
import Testing

@testable import Nudge

/// HomeView's body runs again on every tab change, sheet and pill. Each tab's page is equal to the last one unless
/// something it shows changed, so SwiftUI skips rebuilding it; its actions (closures) don't count.
@MainActor
struct TabPagesTests {
    private let api = APIClient.make(
        config: appConfig(apiBaseURL: "https://api.example.com"), transport: FailingTransport(),
        accessToken: { realToken })

    // Break: the pages compared with their closures again (or a closure added to `==`), so every tab change rebuilt all
    // four pages: 22 to 55 ms a switch in a Debug build (#779).
    @Test func newActionsDontMakeANewPage() {
        let stores = Stores(api: api)
        #expect(stores.todayPage(refresh: 1, addFriend: { _ in }) == stores.todayPage(refresh: 1, addFriend: { _ in }))
        #expect(stores.comingUpPage() == stores.comingUpPage())
        #expect(stores.friendsPage(addFriend: { _ in }) == stores.friendsPage(addFriend: { _ in }))
        #expect(stores.notesPage(open: { _ in }) == stores.notesPage(open: { _ in }))
    }

    // Break: `refresh` left out of Today's `==`, so after a time-zone send, Settings or a change on Friends, Today never
    // loads again.
    @Test func todayLoadsAgainWhenRefreshed() {
        let stores = Stores(api: api)
        #expect(stores.todayPage(refresh: 1, addFriend: { _ in }) != stores.todayPage(refresh: 2, addFriend: { _ in }))
    }

    /// One set of HomeView's stores, and each tab's page on them.
    @MainActor
    private struct Stores {
        let today: TodayStore
        let friends: FriendsStore
        let checkIn: CheckInStore
        let comingUp: ComingUpStore
        let notes: NoteListStore
        let flameScreens = FlameScreens(account: "ana")
        let chrome = ChromeState()
        let photos = ContactPhotos()

        init(api: Client) {
            today = TodayStore(api: api)
            friends = FriendsStore(api: api)
            checkIn = CheckInStore(source: CheckInCalls(api: api), account: "ana", today: { "2026-12-31" })
            comingUp = ComingUpStore(api: api)
            notes = NoteListStore(api: api, account: "ana", friends: { [] })
        }

        func todayPage(refresh: Int, addFriend: @escaping (String) -> Void) -> TodayTab {
            TodayTab(
                today: today, friends: friends, checkIn: checkIn, flameScreens: flameScreens, chrome: chrome,
                photos: photos, refresh: refresh, reduceMotion: false, onMenu: {}, addFriend: addFriend)
        }

        func comingUpPage() -> ComingUpTab {
            ComingUpTab(comingUp: comingUp, friends: friends, today: today, photos: photos)
        }

        func friendsPage(addFriend: @escaping (String) -> Void) -> FriendsTab {
            FriendsTab(
                friends: friends, comingUp: comingUp, today: today, photos: photos, addFriend: addFriend)
        }

        func notesPage(open: @escaping (Note) -> Void) -> NotesTab {
            NotesTab(notes: notes, friends: friends, photos: photos, write: { _ in }, open: open, edit: { _ in })
        }
    }
}
