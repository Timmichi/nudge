import Combine
import Network
import NudgeUI
import OpenAPIRuntime
import Sentry
import SwiftUI
import os

/// After sign-in: tells our API your phone's time zone (PUT /v1/me, which also makes your account the first time),
/// then shows Today. Sent again each time the app comes to the front and when the time zone changes (spec F1,
/// flows 1 and 2; plan.md "Time zone").
struct HomeView: View {
    let api: Client
    /// A test user (Mac only) has no Apple ID, so deleting skips confirming with Apple.
    let isTestUser: Bool
    /// The first setup left iOS's notification question for Today.
    @Binding private var asksToNotify: Bool
    /// The first setup is just done: Today offers its tour until you answer.
    @Binding private var offersTour: Bool
    @Binding private var tipsDue: Set<TabBar.Tab>
    /// Back to the sign-in screen (Settings, a refused sign-in, and after deleting the account).
    let signOut: () async -> Void
    @State private var account: AccountSync.Result?
    /// When each tab was last read, for the line under its title.
    @State private var lastUpdated: LastUpdated
    @State private var settingsShown = false
    /// Replay the setup, over Settings.
    @State private var setupShown = false
    /// The tour of Today, from its offer or from Settings.
    @State private var tourShown = false
    /// The tabs, the drawer and the bottom (spec 009).
    @State private var chrome = ChromeState()
    @State private var friends: FriendsStore
    @State private var today: TodayStore
    @State private var comingUp: ComingUpStore
    @State private var notes: NoteListStore
    /// The note open on its own page, a new one or one from the list.
    @State private var notePage: NotePageStore?
    @State private var noteKeyboard = EarlyKeyboard()
    @Namespace private var noteZoom
    @State private var recentlyDeleted: RecentlyDeletedStore
    @State private var notificationSettings: NotificationSettingsStore
    @State private var aiConsent: AIConsentStore
    /// Settings › Notifications, over Settings: from its row, or from the link in iOS Settings.
    @State private var notificationsShown = false
    /// The link in iOS Settings was tapped while Settings wasn't open: Notifications opens once Settings has appeared,
    /// because two pushes in one update can lose the second (a cold launch from a notification).
    @State private var notificationsWaitForSettings = false
    /// The check-in (F7): opens by itself on the first open with days waiting.
    @State private var checkIn: CheckInStore
    /// The flame's full screens, and which have shown on this phone.
    @State private var flameScreens: FlameScreens
    /// The chat with Nudge (spec 010): kept while the app runs, and on the phone until Clear chat.
    @State private var chat: ChatStore
    @State private var chatShown = false
    /// The chat opened from the action bar, or sent from the box on the keyboard: its box gets the keyboard. Opened by
    /// itself (the consent card), it doesn't.
    @State private var chatTyping = false
    /// Talking to Nudge (spec 010, "Speaking"): one microphone, for the chat's box and Today's.
    @State private var speaking: Speaking
    @State private var photos = ContactPhotos()
    @State private var addFriendShown = false
    /// Nudge went to the background since it was last at the front; true at launch, so the first time counts.
    @State private var wentToBackground = true
    /// The name the add-a-friend sheet starts with: what was typed in search, or nothing.
    @State private var addFriendName = ""
    /// Time-zone sends, which stop for good once a delete starts.
    @State private var sends = TimeZoneSends()
    /// Bumped to send the time zone again.
    @State private var attempt = 0
    /// The latest attempt the server answered.
    @State private var answeredAttempt: Int?
    /// Bumped after a time-zone send (see the task below), so Today loads in the zone the server has.
    @State private var refresh = 0
    /// The zone the server last accepted: the one its "today" is in.
    @State private var savedZone: String?
    @Environment(\.scenePhase) private var scenePhase
    /// Notifications on this phone (specs/012-reminders): whether they're on, and what a tapped one opens.
    @Environment(PushNotifications.self) private var push
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - account: who's signed in, so the chat and the note kept on this phone are theirs alone.
    ///   - copySaved: when the copy a tab opens with was saved.
    init(
        api: Client, account: String, isTestUser: Bool, copySaved: @escaping (TabBar.Tab) -> Date?,
        asksToNotify: Binding<Bool> = .constant(false), offersTour: Binding<Bool> = .constant(false),
        tipsDue: Binding<Set<TabBar.Tab>> = .constant([]),
        signOut: @escaping () async -> Void
    ) {
        self.api = api
        self.isTestUser = isTestUser
        _asksToNotify = asksToNotify
        _offersTour = offersTour
        _tipsDue = tipsDue
        self.signOut = signOut
        let lastUpdated = LastUpdated(copySaved: copySaved)
        _lastUpdated = State(initialValue: lastUpdated)
        let friends = FriendsStore(api: api, lastUpdated: lastUpdated)
        let waiting = UnsentList<WaitingChange>(key: "changes-\(account)")
        let today = TodayStore(
            api: api, waiting: waiting, refused: UnsentList(key: "refused-\(account)"), lastUpdated: lastUpdated)
        _friends = State(initialValue: friends)
        _today = State(initialValue: today)
        let checkIn = CheckInStore(source: CheckInCalls(api: api), account: account) {
            CheckInStore.today(shown: today.board?.days.first?.date)
        }
        _checkIn = State(initialValue: checkIn)
        _flameScreens = State(initialValue: FlameScreens(account: account))
        _comingUp = State(initialValue: ComingUpStore(api: api, waiting: waiting, lastUpdated: lastUpdated))
        let notes = NoteListStore(api: api, account: account, friends: { friends.all }, lastUpdated: lastUpdated)
        _notes = State(initialValue: notes)
        lastUpdated.waiting = { [weak notes, weak checkIn] in
            waiting.all.count + (notes?.unsavedCount ?? 0) + (checkIn?.unsentCount ?? 0)
        }
        _recentlyDeleted = State(initialValue: RecentlyDeletedStore(api: api))
        _notificationSettings = State(initialValue: NotificationSettingsStore(api: api))
        _aiConsent = State(initialValue: AIConsentStore(api: api))
        _chat = State(initialValue: ChatStore(api: api, account: account))
        _speaking = State(initialValue: Speaking(api: api, listener: SpeechListener()))
    }

    var body: some View {
        Group {
            switch account {
            case nil:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .nudgeSky()
            case .ready:
                NavigationStack {
                    // Every tab's page stays mounted (spec 009, the motion prototype's RootView), so the frame over them
                    // never restarts and each page keeps its scroll and state. A tab change swaps the pages in one
                    // frame (`tabPage`).
                    ZStack {
                        tabPage(.today) {
                            TodayTab(
                                today: today, friends: friends, checkIn: checkIn, flameScreens: flameScreens,
                                chrome: chrome, photos: photos, refresh: refresh, reduceMotion: reduceMotion,
                                onMenu: openDrawer, addFriend: addFriend
                            )
                            .equatable()
                        }
                        // The list tabs under their one header, so going between them it stays put (spec 009).
                        // Today keeps its own.
                        ZStack {
                            tabPage(.comingUp) {
                                ComingUpTab(comingUp: comingUp, friends: friends, today: today, photos: photos)
                                    .equatable()
                            }
                            tabPage(.friends) {
                                FriendsTab(
                                    friends: friends, comingUp: comingUp, today: today, photos: photos,
                                    addFriend: addFriend
                                )
                                .equatable()
                            }
                            tabPage(.notes) {
                                NotesTab(notes: notes, friends: friends, photos: photos) {
                                    newNote($0)
                                } open: {
                                    openNote(notes.page($0))
                                } edit: {
                                    openNote(notes.page($0), editing: true)
                                }
                                .equatable()
                            }
                        }
                        .safeAreaBar(edge: .top) {
                            ListTabsHeader(chrome: chrome, onMenu: openDrawer) { addFriend("") }
                        }
                        .nudgeFadesUnderGlass()
                    }
                    // One backdrop behind every tab's page (spec: one layer behind the whole screen): Today's sky or
                    // the soft page, swapping with the page.
                    .background {
                        NudgeSoftPage().overlay {
                            let onToday = chrome.tab == .today
                            NudgeSky().animation(nil) { $0.opacity(onToday ? 1 : 0) }
                        }
                    }
                    // A pill shows only on the tab it was raised on (Tim, 2026-12-16). Today's board draws Today's
                    // under its own strip. This draws the rest: what a card opened on Coming up or Friends did
                    // (Deleted, Moved to Sat · Undo, Couldn't save · Try again), and the bottom's "coming soon" over an
                    // empty or failed Today (from CodeRabbit). It shows and hides with its tab and never slides in
                    // again.
                    .overlay(alignment: .top) {
                        let underStrip = NudgeSpace.xxl * 6
                        if !boardDrawsPill {
                            PillPlace(chrome: chrome).padding(.top, underStrip).padding(.horizontal, NudgeSpace.l)
                        }
                        if let pill = today.pill, !(pill.tab == .today && boardDrawsPill), pill.tab != .notes {
                            let here = pill.tab == chrome.tab
                            // Under Today's strip, or under a list's filters and Friends' "Met up with ...".
                            let underDone = pill.tab == .friends && friends.done != nil
                            let top =
                                pill.tab == .today
                                ? underStrip
                                : chrome.listHeaderHeight + chrome.pillTop(on: pill.tab, underDone: underDone)
                            TodayPill(pill: pill, store: today)
                                .toastFrame(in: chrome, shown: here, above: top)
                                // Another tab's message is another pill, which comes in there as its own.
                                .id(pill.tab)
                                .padding(.top, top).padding(.horizontal, NudgeSpace.l)
                                .animation(NudgeMotion.settle, value: top)
                                .animation(nil) { $0.opacity(here ? 1 : 0) }
                                .allowsHitTesting(here).accessibilityHidden(true, isEnabled: !here)
                                .nudgeFadesUnderGlass()
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(NudgeMotion.settle, value: today.pill?.id)
                    .notesPill(notes, today: today, chrome: chrome) { openNote(notes.page($0.note)) }
                    .onChange(of: chrome.tab, initial: true) { today.tab = chrome.tab }
                    .onChange(
                        of: crisisShown || chatShown || settingsShown || addFriendShown || checkIn.shown
                            || notePage != nil || tourShown || chrome.boxOpen || chrome.trayOpen || chrome.drawerOpen,
                        initial: true
                    ) { _, now in today.covered = now }
                    .appFrame(
                        chrome: chrome, speaking: speaking, remindersLeft: today.board?.reminders.count { !$0.done },
                        tray: AnyView(
                            RemindersTray(store: today, photos: photos, friends: friends.all)),
                        question: question, onTipDone: { tipsDue.remove($0) },
                        friends: friends.all, photos: photos,
                        onPromise: { today.newPromise(onToday: chrome.tab == .today) },
                        onReminder: { today.newReminder(onToday: chrome.tab == .today) },
                        onNote: { newNote() },
                        onSend: { words in
                            // A second tap on Send while the chat grows over the box sends nothing (from /code-review).
                            guard !chatShown else { return }
                            // The chat's box takes the keyboard over from the box it was sent from, so it never goes
                            // down (Tim, 2026-12-18).
                            chatTyping = true
                            chatShown = true
                            Task { await chat.send(words) }
                        },
                        onSoon: { today.show(.note($0, detail: nil)) },
                        reopenChat: {
                            guard chat.reopens() else { return false }
                            chatTyping = true
                            chatShown = true
                            return true
                        }
                    ) {
                        Drawer(
                            name: "You", initials: nil, streak: today.board?.streak ?? 0, stars: today.starTotal ?? 0,
                            flame: today.board?.flame?.state, daysLate: today.board?.flame?.daysLate ?? 0,
                            onSettings: {
                                chrome.drawerOpen = false
                                settingsShown = true
                            })
                    }
                    .endsPromiseQuestion(today, chrome: chrome)
                    // Back from Settings (samples may have been added there), or a change made on Friends: load Today
                    // again.
                    .onChange(of: settingsShown) { _, shown in if !shown { refresh += 1 } }
                    .onChange(of: friends.changes) { changedElsewhere() }
                    // Known before a card opens, so its Repeats row never grows.
                    .onChange(of: comingUp.repeats) { _, now in today.repeats = now }
                    .onChange(of: checkIn.shown) { _, shown in if !shown { leftCheckIn() } }
                    // Whenever Today loads, Friends and Coming up load too, side by side in the background, so their
                    // tabs open on what's there (specs/005-promises, decision 5). Opening a tab doesn't load it again.
                    .task(id: refresh) {
                        async let friendsRead: Void = friends.load()
                        async let comingUpRead: Void = comingUp.load()
                        async let checkInRead: Void = readCheckIn()
                        async let notesRead: Void = readNotes()
                        _ = await (friendsRead, comingUpRead, checkInRead, notesRead)
                    }
                    // A nudge's "Nudges about Noah" row opens the friend's page over whichever tab is showing.
                    .navigationDestination(
                        item: Binding {
                            today.friendPage
                        } set: {
                            today.friendPage = $0
                        }
                    ) { id in
                        FriendPage(
                            id: id, store: friends, photos: photos, repeating: comingUp.repeating,
                            flame: today.flameNow, ahead: comingUp.with(id), today: today, opens: .init(over: today))
                    }
                    .navigationDestination(item: $notePage) { page in
                        NotePageView(
                            store: page, list: notes, friends: friends, photos: photos, speaking: speaking,
                            chrome: chrome, keyboard: noteKeyboard
                        )
                        // New note tapped again as the page opens starts another one: the keyboard is up for that.
                        .id(page.id)
                    }
                    .navigationDestination(isPresented: $settingsShown) {
                        SettingsView(
                            signOut: signingOut, deleteAccount: deleteAccount, staging: staging,
                            recentlyDeleted: recentlyDeleted, notifications: notificationSettings,
                            notificationsShown: $notificationsShown, aiConsent: aiConsent, setupShown: $setupShown,
                            tourShown: Binding {
                                tourShown
                            } set: {
                                tourShown = $0
                                // "Show me around" brings the tabs' tips back too.
                                if $0 { tipsDue = TabBar.Tab.withTips }
                            }
                        )
                        .onAppear {
                            guard notificationsWaitForSettings else { return }
                            notificationsWaitForSettings = false
                            notificationsShown = true
                        }
                    }
                    // Pushed pages (a friend's, Settings, Recently deleted) hide the system bar; the edge swipe still
                    // goes back from each of them.
                    .swipeBack()
                }
                .environment(\.noteZoom, noteZoom)
                .environment(
                    \.notePages,
                    NotePages(list: notes, speaking: speaking, chrome: chrome, keyboard: noteKeyboard)
                )
                .environment(\.crisisShown, crisisShown)
                .environment(\.tipsDue, tipsNow)
                .fullScreenCover(isPresented: $tourShown) { TourView { tourShown = false } }
                .crisisScreen(
                    isPresented: Binding {
                        crisisShown
                    } set: { _ in
                        chat.crisisShown = false
                        notes.crisisShown = false
                    }, speaking: speaking
                )
                // One that comes up by itself ("Still want to…?") waits for the flame's full screen, or the tour, to close.
                .todaySheet(today, photos: photos, friends: friends, waits: flameScreens.showing != nil || tourShown)
                // A promise made or changed can change a friend's line ("Promise Thu"), so Friends reads again.
                .onChange(of: today.sheet == nil) { _, closed in if closed { Task { await friends.load() } } }
                // Every answer, move, delete or Undo that went through: Coming up reads again, once it has.
                // Friends too: a catch-up, or its Undo, changes "Last caught up" on the nudge sheet's last row.
                .task {
                    recentlyDeleted.noteRestored = { [notes] in notes.put($0) }
                    checkIn.sentLater = { changedElsewhere() }
                    today.comingUpPromises = { [comingUp] in comingUp.promises }
                    today.promisedAhead = { [comingUp] in comingUp.promisedAhead }
                    // And the check-in: a catch-up or a promise answered on Today may answer a question there.
                    today.afterSave = { [comingUp, friends, checkIn] in
                        // Side by side: a new promise opened right after a catch-up says who is late, from Friends.
                        async let checkInRead: Void = checkIn.read()
                        async let comingUpRead: Void = comingUp.load()
                        async let friendsRead: Void = friends.load()
                        _ = await (checkInRead, comingUpRead, friendsRead)
                    }
                    let askToNotify: () -> Void = { [push] in Task { await push.askAfterSave() } }
                    today.askToNotify = askToNotify
                    friends.askToNotify = askToNotify
                    chat.askToNotify = askToNotify
                }
                .task(id: asksNow) {
                    guard asksNow else { return }
                    // The flame's number rolls up first.
                    try? await Task.sleep(for: FlameMoment.beat + FlameMoment.glowFor)
                    guard !Task.isCancelled else { return }
                    asksToNotify = false
                    // Answering it isn't coming back from the background, so it mustn't pop the check-in open.
                    wentToBackground = false
                    today.askToNotify()
                }
                // Waits for any other sheet, and the chat, to close first.
                .nudgeSheet(
                    isPresented: Binding {
                        checkIn.shown && today.sheet == nil && !addFriendShown && !chatShown && !setupShown
                            && !tourShown && flameScreens.showing == nil
                    } set: {
                        if !$0 { checkIn.shown = false }
                    }, height: .fit, swipesAway: false
                ) {
                    CheckInSheet(
                        store: checkIn, flame: today.board.map { $0.flame ?? Flame(state: .going) },
                        flameDays: today.board?.streak ?? 0, photos: photos,
                        friendName: { id in friends.all.first { $0.id == id }?.name })
                }
                // The chat grows out of the box it was sent from, or the action bar's pill or orb, and shrinks back into
                // the pill or orb (spec 010, "Opening and closing").
                .chatGrowing(chrome: chrome, isPresented: $chatShown) {
                    ChatSheet(
                        store: chat, speaking: speaking, friends: friends, photos: photos,
                        loadPlans: { [api, today] in
                            // What's on each day, as the promise sheet reads it: Coming up, and Today's own.
                            var plans = await PromiseCalls.comingUp(api).days
                            for day in today.board?.days ?? [] { plans[day.date] = day.open.compactMap(\.promise) }
                            return plans
                        },
                        startTyping: chatTyping,
                        onPromise: {
                            chatShown = false
                            today.newPromise(onToday: chrome.tab == .today)
                        },
                        onReminder: {
                            chatShown = false
                            today.newReminder(onToday: chrome.tab == .today)
                        },
                        onNote: {
                            chatShown = false
                            chrome.trayOpen = false
                            newNote()
                        },
                        openFriend: { id in
                            chatShown = false
                            today.friendPage = id
                        },
                        openPromise: { promise in
                            chatShown = false
                            today.sheet = .card(.edit(promise))
                        },
                        close: { chatShown = false })
                }
                // Only the action bar's reopen gives the chat the keyboard; any other opening doesn't (from
                // /code-review: it rose over the consent card).
                .onChange(of: chatShown) { _, shown in
                    guard !shown else { return }
                    let sentFromBox = chatTyping && chrome.boxOpen
                    chatTyping = false
                    // The box it was sent from stayed open under the chat, words and all; the pill is back as the
                    // chat starts to shrink into it. Next turn: set during this update, the bottom sometimes never
                    // redrew, and the empty box stayed on Today with no tabs.
                    guard sentFromBox else { return }
                    Task {
                        var quietly = Transaction()
                        quietly.disablesAnimations = true
                        withTransaction(quietly) {
                            chrome.draft = ""
                            chrome.boxOpen = false
                        }
                    }
                }
                // The first real send asks once, in the chat (spec 010, decision 8), so it opens for it too.
                .onChange(of: chat.waitingOnConsent != nil) { _, waiting in if waiting { chatShown = true } }
                // The chat names your friends, words days by the server's today, and a saved card shows on Today,
                // Coming up and Friends.
                .task {
                    chat.name = { [friends] id in friends.all.first { $0.id == id }?.firstName ?? "a friend" }
                    // Until your friends are here, every pick counts.
                    chat.isFriend = { [friends] id in
                        guard case .loaded = friends.state else { return true }
                        return friends.all.contains { $0.id == id }
                    }
                    chat.today = { [today] in today.board?.days.first?.date ?? NudgeDay.of(.now) }
                    chat.afterSave = { changedElsewhere() }
                    chat.alreadyPromised = { [today] card in
                        card.day.flatMap { today.alreadyPromised(card.kindOfPromise, with: card.friendIds, on: $0) }
                    }
                    #if DEBUG
                        if CommandLine.arguments.contains("-sample-chat") { chat.showSample() }
                    #endif
                    // Help for words still waiting for an answer when the app closed (spec 010, decision 5), once your
                    // friends are here: the chat before a message names them.
                    if friends.all.isEmpty { await friends.load() }
                    await chat.checkForHelp()
                }
                .nudgeSheet(isPresented: $addFriendShown, height: .full) {
                    AddFriendSheet(
                        name: addFriendName, photos: photos, add: friends.add, restore: friends.restore(_:contactId:)
                    ) { addFriendShown = false }
                }
            case .unauthorized, .failed, .timeZoneRefused:
                VStack(spacing: NudgeSpace.m) {
                    Text(message).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                        .multilineTextAlignment(.center)
                    NudgeButton("Try again", kind: .outlined) {
                        account = nil
                        attempt += 1
                    }
                    if account == .unauthorized {
                        SignOutButton(signingOut) { sending, tap in
                            NudgeButton("Sign out", kind: .quiet, isLoading: sending, action: tap)
                        }
                    }
                }
                .padding(NudgeSpace.page)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .nudgeSky()
            }
        }
        .environment(lastUpdated)
        .task(id: attempt) {
            let opened = Date.now
            let zone = TimeZone.current.identifier
            guard let result = await sends.send({ [api] in await AccountSync.send(timeZone: zone, to: api) }) else {
                return
            }
            // A newer send replaced this one (the app came to the front again): its answer is the one that counts.
            guard !Task.isCancelled else { return }
            if result != .failed { answeredAttempt = attempt }
            // Once Today shows, a resend that couldn't get through (offline, say) leaves it showing; the next one
            // tries again. Any other answer, a refused sign-in included, replaces it.
            // Today loads again once the server has this zone, or when it already had it and only this send failed (the
            // board may load when the send couldn't). A failed send of a new zone doesn't: the board would be the old
            // zone's day.
            if result == .ready { savedZone = zone }
            if result == .ready || (result == .failed && zone == savedZone) { refresh += 1 }
            if result == .failed {
                lastUpdated.waited(since: opened, answered: false)
                await openSaved()
                if account == .ready { return }
            }
            account = result
        }
        // A slow server: 2 seconds after each open, Nudge shows what this phone last read (specs/020-offline, "Opening").
        .task(id: attempt) {
            let opened = Date.now
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            lastUpdated.waited(since: opened, answered: answeredAttempt == attempt)
            await openSaved()
        }
        // The connection came back while Nudge is open: everything is read again.
        .task {
            var offline = false
            for await path in NWPathMonitor() {
                if path.status == .satisfied && offline {
                    attempt += 1
                    // Words still waiting for an answer may need the crisis screen.
                    if account == .ready { Task { await chat.checkForHelp() } }
                }
                offline = path.status != .satisfied
            }
        }
        // Whether notifications are on, read on each open (they can be turned off in iOS Settings meanwhile).
        .task { await push.refresh() }
        // This phone's address, sent each time iOS gives it (each open), so pings come to the account signed in here.
        .task(id: push.registrations) {
            guard let token = push.token else { return }
            _ = await Saving.send("Device", pause: .seconds(2), clock: ContinuousClock()) { [api] in
                await DeviceCalls.save(api, token: token, environment: PushNotifications.environment)
            }
        }
        .onChange(of: push.opened, initial: true) { _, opened in
            guard let opened else { return }
            push.opened = nil
            open(opened)
        }
        .onChange(of: scenePhase) { old, new in
            if new == .background {
                today.wentAway()
                // Not under its own day picker, which would have nothing left to answer.
                if today.sheet == nil { today.endQuestion() }
                wentToBackground = true
            }
            // Only back from the background: iOS's own questions (notifications, say) only make Nudge inactive, and
            // answering one mustn't pop the check-in open (/code-review).
            guard old != .active && new == .active && wentToBackground else { return }
            wentToBackground = false
            Task { await push.refresh() }
            // Not signed in yet: it's asked once Today shows.
            if account == .ready { Task { await chat.checkForHelp() } }
            // Back from a Show up now: how did it go? (asked again once Today has read the board)
            today.cameBack()
            // Back at the front: the check-in opens by itself again if something waits. It reads now, not only when
            // the zone send loads Today, so a later read (adding a friend, say) doesn't pop it open (/code-review).
            checkIn.opensOnNextRead = true
            attempt += 1
            Task { await readCheckIn() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: DispatchQueue.main)
        ) { _ in
            // TimeZone.current is cached; drop the cache so the send reads the new zone.
            NSTimeZone.resetSystemTimeZone()
            attempt += 1
        }
    }

    /// Every tab not read yet, or still on a day that's over, shows the copy on this phone. With one to show, Nudge
    /// opens.
    private func openSaved() async {
        async let todayOpened = today.openSaved()
        async let comingUpOpened = comingUp.openSaved()
        async let friendsOpened = friends.openSaved()
        async let notesOpened = notes.openSaved()
        let opened = await [todayOpened, comingUpOpened, friendsOpened, notesOpened]
        if opened.contains(true), account == nil || account == .failed { account = .ready }
    }

    /// The crisis screen is due, from the chat or from a note you've left: what Today opened makes way for it.
    private var crisisShown: Bool { chat.crisisShown || notes.crisisShown }

    /// The first setup's notification question, then the tour's offer (specs/019-first-setup).
    private var asksNow: Bool { asksToNotify && todayIsClear }
    private var offersNow: Bool { offersTour && !asksToNotify && todayIsClear }

    /// A tab's tip waits while anything else is open, or a pill with its Undo shows.
    private var tipsNow: Set<TabBar.Tab> {
        let waits =
            today.covered || chrome.searchOpen || today.sheet != nil || today.friendPage != nil
            || today.question != nil || today.pill != nil || friends.done != nil || notes.message != nil
            || !notes.unsaved.isEmpty || flameScreens.showing != nil
        return waits ? [] : tipsDue
    }

    /// Over the action bar, in the place of the make chips.
    private var question: AnyView? {
        if let asked = today.question {
            return asked.promised ? nil : AnyView(PromiseQuestionCard(question: asked, store: today))
        }
        guard offersNow else { return nil }
        return AnyView(
            TourCard.offer {
                offersTour = false
                tourShown = true
            } notNow: {
                offersTour = false
            })
    }

    /// Today shows with nothing over it, or about to open by itself: the check-in, a promise's question, the flame's full
    /// screens.
    private var todayIsClear: Bool {
        guard let board = today.board, chrome.tab == .today, !today.covered, today.sheet == nil,
            today.friendPage == nil, today.question == nil, !checkIn.goesFirst
        else { return false }
        return flameScreens.showing == nil && board.flame?.wentUp?.milestone == nil
            && flameScreens.due(board, name: { id in friends.all.first { $0.id == id }?.name }) == nil
    }

    /// Opens a blank page, or one that starts with an example's words.
    private func newNote(_ words: String = "") { openNote(notes.newPage(words)) }

    /// Every way to a note goes through here, so one still waiting for its keyboard can't open over the next.
    private func openNote(_ page: NotePageStore, editing: Bool = false) {
        noteKeyboard.raise(for: page, editing: editing) { notePage = page }
    }

    /// What's waiting on this phone goes first, so the check-in never asks about something you did offline.
    private func readCheckIn() async {
        await today.sendWaiting()
        await checkIn.read()
    }

    /// Words that never reached the server go first, so the list read after has them.
    private func readNotes() async {
        await notes.sendUnsent()
        await notes.load()
    }

    /// Signing out saves what isn't saved yet, or asks when it can't.
    private var signingOut: SignOut {
        SignOut {
            let first = await SignOut.sending(notes: notes, today: today, checkIn: checkIn)
            if first == nil { await signOutClearing() }
            return first
        } anyway: {
            await signOutClearing()
        }
    }

    /// The notes and check-in answers not saved, and the chat, go from this phone, so the next account never sees them.
    private func signOutClearing() async {
        chat.forget()
        notes.forget()
        checkIn.forget()
        today.forgetWaiting()
        await signOut()
    }

    /// Pauses time-zone sends (their answers can't change the screen while Apple's sheet is open), confirms with Apple,
    /// then waits for any send under way and deletes. If nothing was deleted (Apple's sheet closed, Apple failed, or
    /// the server said no to the code), sends resume and the current zone goes again at once, in case it changed
    /// meanwhile. After any other answer they stay stopped for good: rows may be gone, and a send would remake them.
    private func deleteAccount() async -> AccountDeletion.Outcome? {
        sends.stop()
        var code: String?
        if !isTestUser {
            switch await AppleConfirmation.ask() {
            case .code(let confirmed): code = confirmed
            case .cancelled:
                resumeSends()
                return nil
            case .failed:
                resumeSends()
                return .appleRefused
            }
        }
        await sends.waitForSends()
        let outcome = await AccountDeletion.delete(using: api, appleCode: code)
        if outcome == .appleRefused || outcome == .notYou {
            resumeSends()
        } else {
            sends.seal()
        }
        if outcome == .deleted {
            notes.forget()
            flameScreens.forget()
            checkIn.forget()
            today.forgetWaiting()
        }
        return outcome
    }

    /// A tapped notification: a ping opens Today with the tray up; the evening review opens Today on tomorrow; who is
    /// due and the flame's open Today; a check-in warning from before, the check-in. The link in iOS Settings opens
    /// Settings › Notifications.
    private func open(_ opened: PushNotifications.Open) {
        // Whatever is open closes, so what the notification opens isn't hidden behind it.
        let onSettings = settingsShown
        settingsShown = false
        setupShown = false
        tourShown = false
        notificationsShown = false
        notificationsWaitForSettings = false
        chatShown = false
        addFriendShown = false
        flameScreens.close()
        today.sheet = nil
        today.friendPage = nil
        chrome.select(.today)
        chrome.closeSearch()
        chrome.boxOpen = false
        switch opened {
        case .tray:
            // The tray is today's: on another day, Today goes back first (a day change closes the tray), then opens it.
            let away = today.shownDay != nil
            if away { today.goToDay = 0 }
            Task {
                if away { try? await Task.sleep(for: .milliseconds(450)) }
                withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.trayOpen = true }
            }
        case .tomorrow:
            today.goToDay = 1
        case .today:
            today.goToDay = 0
        case .checkIn:
            checkIn.opensOnNextRead = true
            Task { await readCheckIn() }
        case .notificationSettings:
            chrome.drawerOpen = false
            settingsShown = true
            if onSettings {
                notificationsShown = true
            } else {
                notificationsWaitForSettings = true
            }
        }
    }

    /// A change Today didn't make itself: what it shows may be from before it, until it's read again.
    private func changedElsewhere() {
        today.outdated()
        refresh += 1
    }

    /// Once the check-in closes and its answers are in, Today reads again: they can move the flame, the stars and the
    /// bubbles.
    private func leftCheckIn() {
        today.outdated()
        Task {
            await checkIn.sendUnsent()
            // Nor a read from before the last answer was saved.
            today.outdated()
            refresh += 1
        }
    }

    private func addFriend(_ name: String) {
        addFriendName = name
        addFriendShown = true
    }

    /// One tab's page, mounted whether it shows or not. A hidden one is see-through, takes no taps, is hidden from
    /// VoiceOver, and pauses its own work (`tabShown`). It shows and hides in one frame, as in iOS's own tabs, while the
    /// tab bar changes tabs on the frame's spring (Tim, 2026-12-22: a fade felt slow and flashed the backdrop).
    private func tabPage(_ tab: TabBar.Tab, @ViewBuilder _ page: () -> some View) -> some View {
        let shown = chrome.tab == tab
        return page()
            .environment(\.tabShown, shown)
            .animation(nil) { $0.opacity(shown ? 1 : 0) }
            .allowsHitTesting(shown)
            // Switched off while it shows: `false` would bring back what's hidden inside it, like the empty Today's words
            // behind the open tray.
            .accessibilityHidden(true, isEnabled: !shown)
    }

    /// Today has its board, which draws Today's pill under its own strip.
    private var boardDrawsPill: Bool {
        guard case .loaded(let board) = today.result else { return false }
        return !board.asksForAFriend
    }

    private func openDrawer() {
        withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.drawerOpen = true }
    }

    /// Staging and Debug builds only (specs/004-today decision G, specs/006-nudges item 8); nil in Production, so
    /// Settings has no such rows. Today loads again when each finishes, even if you've already gone back to it.
    private var staging: StagingTools? {
        #if NUDGE_TEST_ERROR_BUTTON
            let refresh = $refresh
            func reloading(_ call: @escaping @MainActor () async -> String) -> @MainActor () async -> String {
                {
                    let message = await call()
                    refresh.wrappedValue += 1
                    return message
                }
            }
            return StagingTools(
                addSamples: reloading { [api] in await TodaySamples.add(using: api) },
                nextDay: { days in
                    // A pretend new day is like opening the app on it: the check-in opens by itself if something waits.
                    checkIn.opensOnNextRead = true
                    return await reloading { [api] in await PretendDays.nextDay(using: api, days: days) }()
                },
                startOver: reloading { [api] in await PretendDays.startOver(using: api) })
        #else
            nil
        #endif
    }

    private func resumeSends() {
        if sends.resume() { attempt += 1 }
    }

    private var message: String {
        switch account {
        case .unauthorized: "Nudge doesn't accept this sign-in."
        case .timeZoneRefused: "Nudge doesn't know your phone's time zone yet. We've been told; try again later."
        default: "Couldn't reach Nudge."
        }
    }
}

extension View {
    /// The chat, growing out of the box it was sent from or the action bar's pill or orb (`nudgeGrowingPage`).
    func chatGrowing<Page: View>(
        chrome: ChromeState, isPresented: Binding<Bool>, @ViewBuilder page: @escaping () -> Page
    ) -> some View {
        modifier(ChatGrowing(chrome: chrome, isPresented: isPresented, page: page))
    }
}

/// Reads where the box and the action bar are on screen here, not in `HomeView.body`: they change on every frame while
/// the bar moves (a back swipe slides it in with the page), and each change read there rebuilt every tab's page.
private struct ChatGrowing<Page: View>: ViewModifier {
    let chrome: ChromeState
    @Binding var isPresented: Bool
    let page: () -> Page

    func body(content: Content) -> some View {
        let fromBox = isPresented && chrome.boxOpen
        content.nudgeGrowingPage(
            isPresented: $isPresented, from: fromBox ? chrome.boxFrame : chrome.barFrame, sourceRidesDown: fromBox,
            page: page)
    }
}

/// Keeps the time-zone sends and a delete apart. PUT /v1/me makes the account if it's missing, so once a delete starts
/// no new send goes out, and one already under way finishes before DELETE /v1/me does (from CodeRabbit on #87).
@MainActor final class TimeZoneSends {
    /// Every send that hasn't finished: they go out one at a time, in order, so the zone the server keeps is the one
    /// sent last; and a delete waits for all of them (from CodeRabbit on #85 and #87).
    private var inFlight: [Task<AccountSync.Result, Never>] = []
    private var stopped = false
    private var sealed = false

    /// Queues one send behind any still under way, or nothing (`nil`) once stopped.
    func start(_ work: @escaping @Sendable () async -> AccountSync.Result) -> Task<AccountSync.Result, Never>? {
        guard !stopped else { return nil }
        let earlier = inFlight
        let task = Task {
            for send in earlier { _ = await send.value }
            return await work()
        }
        inFlight.append(task)
        return task
    }

    /// A send's answer. Cancelling the caller cancels the send. A send that finishes after a delete started answers
    /// `nil`: its answer no longer counts, and mustn't replace the screen the delete is on.
    func answer(of task: Task<AccountSync.Result, Never>) async -> AccountSync.Result? {
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        inFlight.removeAll { $0 == task }
        return stopped ? nil : result
    }

    /// Starts one send and waits for its answer.
    func send(_ work: @escaping @Sendable () async -> AccountSync.Result) async -> AccountSync.Result? {
        guard let task = start(work) else { return nil }
        return await answer(of: task)
    }

    /// Stops new sends, then waits for every one under way.
    func stopAndWait() async {
        stop()
        await waitForSends()
    }

    /// No new sends from now on, and answers still to come count for nothing.
    func stop() { stopped = true }

    /// Sends again after a pause where nothing was deleted (Apple's sheet closed, or the server said no first). False,
    /// and still stopped, once a delete may have removed your data: a send then would make the account again.
    func resume() -> Bool {
        guard !sealed else { return false }
        stopped = false
        return true
    }

    /// Stops sends for good: a DELETE went out and may have removed your data, even if it then failed.
    func seal() {
        stopped = true
        sealed = true
    }

    /// Waits for every send under way.
    func waitForSends() async {
        for task in inFlight { _ = await task.value }
    }
}

/// Sends the time zone with PUT /v1/me and says how it went.
enum AccountSync {
    enum Result: Equatable {
        case ready
        case unauthorized
        /// The server doesn't know the phone's time zone name: our bug, reported to Sentry.
        case timeZoneRefused
        case failed
    }

    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    /// `hopes` nil keeps the ones already saved.
    static func send(timeZone: String, hopes: [Hope]? = nil, to api: Client) async -> Result {
        do {
            let hopes = hopes?.compactMap {
                Operations.putMe.Input.Body.jsonPayload.hopesPayloadPayload(rawValue: $0.rawValue)
            }
            switch try await api.putMe(body: .json(.init(timeZone: timeZone, hopes: hopes))) {
            case .ok:
                return .ready
            case .unauthorized:
                log.error("PUT /v1/me answered 401")
                return .unauthorized
            case .badRequest(let response):
                // The zone itself stays on the phone (a private log field): it hints at where you are.
                log.error("PUT /v1/me answered 400 for the time zone \(timeZone, privacy: .private)")
                guard (try? response.body.json.error) == .bad_time_zone else { return .failed }
                // A name the server doesn't know: our bug, so it goes to Sentry, without the name.
                SentrySDK.capture(message: "PUT /v1/me refused the phone's time zone")
                return .timeZoneRefused
            case .undocumented(let statusCode, _):
                log.error("PUT /v1/me answered \(statusCode, privacy: .public)")
                return .failed
            }
        } catch let error where isCancellation(error) {
            // The page went away (signed out, say) while the call ran: nothing failed, nothing to log.
            return .failed
        } catch {
            // Only the error's type: its full description includes the request, and so the time zone.
            log.error("PUT /v1/me failed: \(String(describing: type(of: error)), privacy: .public)")
            return .failed
        }
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        let cause = (error as? ClientError)?.underlyingError ?? error
        return cause is CancellationError || (cause as? URLError)?.code == .cancelled
    }
}
