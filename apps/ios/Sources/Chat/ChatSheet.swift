import NudgeUI
import SwiftUI

/// The chat (specs/010-nudge-agent, task I5; frames Tell/review, Tell/sent, Tell/one-thing): what you sent on the right,
/// Nudge's lines and its cards on the left, and the box at the bottom to add or change something. It opens by itself
/// when you send from the action bar. Nothing is saved until a card's button is tapped.
struct ChatSheet: View {
    @Bindable var store: ChatStore
    /// Talking to Nudge: the listening bar takes the box's place.
    let speaking: Speaking
    /// Your friends, for the suggestions and the who tray.
    let friends: FriendsStore
    let photos: ContactPhotos
    /// What's already on each day (Coming up and Today), for the day tray.
    let loadPlans: () async -> [String: [PromiseItem]]
    /// Opened from the action bar, or sent from the box on the keyboard: the box gets the keyboard, as the bare box would.
    var startTyping = false
    /// A friend's page, from "Looked at your notes about Noah": the chat closes first.
    let openFriend: (String) -> Void
    /// A promise's card, from "Change that one": the chat closes first.
    let openPromise: (PromiseItem) -> Void
    let close: () -> Void
    /// The box has the keyboard, for your message or, while a card's words or Details are open, for them.
    @FocusState private var typing: Bool
    /// In a feedback card's own field, not the box.
    @FocusState private var typingFeedback: Bool
    /// It had it when they opened: ✓, × and Return leave it up.
    @State private var wasTyping = false
    @State private var suggestions: [String] = []
    /// What the empty box shows you could say, once the suggestions are gone.
    @State private var examples: [String] = []
    @State private var plans: [String: [PromiseItem]] = [:]
    /// The box and the row over it, and what's under them (the keyboard while it's up), as measured: a tray covers both.
    @State private var boxHeight: CGFloat = 0
    @State private var bottomInset: CGFloat = 0
    /// The home bar's part of it, the keyboard up or not.
    @State private var homeBar: CGFloat = 0
    /// The last keyboard's height, for a tray opened with the keyboard down (spec 010: 322 before one has shown).
    @State private var lastKeyboard = PickerTray<EmptyView>.keyboardHeight
    /// The keyboard's height when a tray took its place: kept as space, so the chat doesn't move as it goes down.
    @State private var heldKeyboard: CGFloat?
    /// How far the box and the chat's lower edge still have to rise with a tray opened with the keyboard down. The space
    /// is taken at once, for the chat's scroll: shown so, the box leapt up ahead of the tray.
    @State private var toRise: CGFloat = 0
    /// A card whose words were tapped with the keyboard down: shown from its top once the keyboard is up, so the
    /// words being changed aren't pushed out of sight.
    @State private var revealCard: UUID?
    /// Each card's height, to tell whether it fits over a tray.
    @State private var cardHeights: [UUID: CGFloat] = [:]
    /// The card whose Counts as shows its tiles.
    @State private var countsAsOpen: UUID?
    /// Nudge's lines that offered "Add a time?" or "Which day works?", the words, and for which card: once
    /// it's there the link goes but keeps its space, until the card moves down under a later line.
    @State private var offered: [UUID: (words: String, card: UUID)] = [:]
    @State private var latest = LatestRule()
    /// Bumped by the ⌄ over the box, which sits outside the chat's scroll reader.
    @State private var toNewest = 0
    /// The mail open in iOS's mail sheet, and the feedback card it's for (nil for a Report).
    @State private var mail: SupportMail?
    @State private var mailFor: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Clear chat's confirm is up.
    @State private var clearing = false
    /// Clear chat hides the chat while it empties.
    @State private var wiped = false
    @State private var knowsShown = false
    /// The name "Add Lily" was tapped for, while the Add a friend sheet is up.
    @State private var addingName: String?
    /// The cards from days before that were tapped open, from their one line.
    @State private var opened: Set<UUID> = []
    /// The height of the box you write in, on its own.
    @State private var writingHeight: CGFloat = 0
    /// The chat's visible height between the header and the box.
    @State private var height: CGFloat = 0
    /// The height the newest exchange fills: `height`, but smaller only once the chat has made room for the keyboard.
    @State private var viewport: CGFloat = 0
    /// The chat is scrolling itself to the newest exchange. On the way it's briefly far from its end, which is no
    /// reason for ⌄, or for counting the answer as new.
    @State private var following = false
    @State private var drag = DragRule()
    @Environment(\.nudgePageClosing) private var closing
    @Environment(\.nudgeOnGlass) private var onGlass

    var body: some View {
        Group {
            // The header and the box sit over the chat, which scrolls under them.
            messages
                .mask { fade }
                .opacity(wiped ? 0 : 1)
                .safeAreaBar(edge: .top) { header.background { barTaps } }
                .safeAreaBar(edge: .bottom) {
                    // The chat shows in the ⌄ button's row, so what's there takes its own taps.
                    bottom.background { barTaps.padding(.top, store.edit == nil ? ChatFade.bottom.under : 0) }
                }
                .overlay(alignment: .bottom) { mentionList }
        }
        // While a tray is in the keyboard's place the chat keeps its space itself (`bottom`): with the keyboard's own
        // still there as it went down, the box leapt up by its height and came back.
        .ignoresSafeArea(heldKeyboard == nil ? [] : .keyboard, edges: .bottom)
        // The tray rises over the chat from the bottom of the screen, so the chat never reflows under it.
        .overlay(alignment: .bottom) { tray }
        .background {
            readBottom {
                bottomInset = $0
                if $0 > Self.keyboardFloor { lastKeyboard = $0 }
            }
        }
        .background { readBottom { homeBar = $0 }.ignoresSafeArea(.keyboard, edges: .bottom) }
        // Closing the chat while talking, or while the mic starts, throws the recording away. Today's is left alone.
        .onDisappear {
            Task { await speaking.cancel(in: .chat) }
            store.leave()
        }
        .onAppear {
            store.startFreshIfNewDay()
            examples = ChatWords.examples(friends: friends.all.map(\.firstName))
            suggestions = Array(examples.prefix(3))
            noteOffers()
            if startTyping { typing = true }
        }
        .task { plans = await loadPlans() }
        .nudgeSheet(
            isPresented: Binding {
                store.secondPromise != nil
            } set: {
                if !$0 { store.secondPromise = nil }
            }
        ) {
            if let second = store.secondPromise {
                AlreadyPromisedSheet(asked: second.asked, photos: photos, friends: friends) {
                    store.secondPromise = nil
                    openPromise(second.asked.promise)
                } another: {
                    store.secondPromise = nil
                    Task { await store.save(second.cardId, savedWords: second.savedWords, another: true) }
                }
            }
        }
        .nudgeSheet(
            isPresented: Binding {
                addingName != nil
            } set: {
                if !$0 { addingName = nil }
            }, height: .full
        ) {
            if let name = addingName {
                AddFriendSheet(
                    name: name, photos: photos, add: friends.add, restore: friends.restore(_:contactId:),
                    added: { store.added($0, for: name) }
                ) { addingName = nil }
            }
        }
        // Closing, the keyboard goes down as the chat shrinks into the action bar, so the box rides down with it.
        // Opened again while it shrank, it gets the keyboard back as an opening would.
        .onChange(of: closing) { _, closing in
            if closing {
                typing = false
            } else if startTyping {
                typing = true
            }
        }
        // The words stop at 40, as the card's do: the box is cut to match once each change lands.
        .onChange(of: store.editWords) { store.fitBox() }
        .onChange(of: store.edit == nil) { _, closed in
            guard closed else { return }
            // With the tray as it goes: all at once, the chat jumped under it.
            withAnimation(NudgeMotion.settle) { heldKeyboard = nil }
            revealCard = nil
        }
        .supportMail($mail) { if let id = mailFor { store.feedbackSent(id) } }
    }

    /// Anything under this is the home bar, not a keyboard.
    private static let keyboardFloor: CGFloat = 100

    /// What's under the chat, now and at each change.
    private func readBottom(_ read: @escaping (CGFloat) -> Void) -> some View {
        GeometryReader { proxy in
            Color.clear.onChange(of: proxy.safeAreaInsets.bottom, initial: true) { read($1) }
        }
    }

    /// Where the newest exchange starts: your newest message (spec 010, "After you send"). Everything before it is
    /// history, above.
    private var exchangeStart: Int {
        store.items.lastIndex(where: \.isYourLine) ?? 0
    }

    private var messages: some View {
        // Worked out once per change, not once per row.
        let earlier = store.earlier
        return ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: NudgeSpace.m) {
                    ForEach(store.items[..<exchangeStart]) { item in
                        if !waits(item) { row(item, earlier: earlier, comes: .opacity).id(item.id) }
                    }
                    // What came before ends above the fade under the header, so at rest none of it shows. A row of its
                    // own: as the exchange's padding, it came along when the chat scrolled to the exchange.
                    if hasEarlier { Color.clear.frame(height: NudgeSpace.xxl) }
                    exchange(scroll, earlier: earlier)
                }
                .padding(.horizontal, NudgeSheetSpace.side)
                .id(Self.top)
            }
            // Opens at the newest; after that nothing moves by itself. Held to the bottom as sizes change, the keyboard
            // coming up slid the newest exchange out of sight.
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.top, for: .sizeChanges)
            // iOS's own soft edges: messages blur gently as they go under the header and the box (spec 010, "Soft glass
            // at the edges"). The room at the top, and the ⌄ button's row at the bottom, keep the words clear of the blur
            // where the chat comes to rest.
            .scrollEdgeEffectStyle(.soft, for: .all)
            .contentMargins(.top, ChatFade.top.room, for: .scrollContent)
            .contentMargins(.bottom, ChatFade.bottom.room, for: .scrollContent)
            // Read as the chat first shows, too: the scroll view reports only changes, so with the keyboard already down
            // the first exchange sat at the bottom and moved up as the answer came.
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                height = $0
                viewport = max(viewport, height)
            }
            // The chat puts the keyboard away itself, below. iOS's own drag dropped it in one frame as you let go, the
            // box came down alone, and at each step under the finger the whole chat was built again.
            .scrollDismissesKeyboard(.never)
            .onScrollGeometryChange(for: [CGFloat].self) { geometry in
                [
                    geometry.contentSize.height + geometry.contentInsets.bottom - geometry.visibleRect.maxY,
                    // Only to hear when the keyboard's room is there.
                    geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom,
                    geometry.contentOffset.y,
                ]
            } action: { _, sizes in
                // With a Bluetooth keyboard there's nothing to put away, and the box keeps taking your typing.
                if drag.moved(to: sizes[2], fromBottom: sizes[0]), bottomInset > Self.keyboardFloor {
                    // Just after the scroll's own step. Within it the box went down at once, without the keyboard's
                    // motion, and the keyboard covered it as it left (7 of 8 slow drags on film; 0 of 8 this way).
                    Task {
                        typing = false
                        typingFeedback = false
                    }
                }
                // Any sooner, the exchange gets short before the keyboard's room is there, and the chat slides back.
                // Until it's short, its empty end is no reason for ⌄.
                if viewport > height {
                    viewport = height
                } else if !following {
                    latest.scrolled(fromBottom: sizes[0], screen: height)
                }
            }
            .onScrollPhaseChange { before, phase, context in
                if phase == .idle || phase == .interacting { following = false }
                drag.held(phase == .interacting, at: context.geometry.contentOffset.y)
                // "Earlier" asks for a line a short history can't bring down to the box. iOS stops at the top, and
                // asked again the next time anything changed, which moved the chat: the top is where it stays.
                let top = context.geometry.contentOffset.y + context.geometry.contentInsets.top
                if before == .animating, phase == .idle, hasEarlier, top < 1 {
                    scroll.scrollTo(Self.top, anchor: .top)
                }
            }
            // What came in, by id: a changed card moving down under a new line leaves the count as it was, or adds
            // only the line before the card (from /code-review).
            .onChange(of: store.items.map(\.id)) { before, _ in
                let old = Set(before)
                let new = store.items.filter { !old.contains($0.id) }
                if !new.isEmpty, latest.arrived(new) {
                    // The app's own line lands at the end, which a long exchange's top would leave out of sight.
                    if new.last?.isAppLine == true { scrollToEnd(scroll) } else { scrollToExchange(scroll) }
                }
                noteOffers()
            }
            // Emptied (Clear chat), the chat kept the old one's place, past its own end, and showed nothing. A turn later:
            // iOS drops a scroll asked for as the chat changes size.
            .onChange(of: store.items.isEmpty) { _, emptied in
                if emptied { Task { scroll.scrollTo(Self.top, anchor: .top) } }
            }
            .onChange(of: store.busy) { openCountsAs(nil) }
            // The tiles make the card taller: the chat scrolls only as far as they need, or to Counts as itself when the
            // card is too tall to show whole. A turn later, as above.
            .onChange(of: countsAsOpen) { _, card in
                guard let card else { return }
                Task {
                    withAnimation(NudgeMotion.settle) {
                        if fits(card) {
                            scroll.scrollTo(Self.foot(card))
                        } else {
                            scroll.scrollTo(ChatPromisePart.countsAs, anchor: .top)
                        }
                    }
                }
            }
            // "Cooking" only starts after you send, so it's followed; the answer follows the rule above.
            .onChange(of: store.cooking) {
                if store.cooking || latest.followsAnswer(last: store.items.last) { scrollToExchange(scroll) }
            }
            // The one-time OK needs a tap, not typing: the keyboard goes, so your words and the card both show
            // (from /code-review: it rose over the consent card).
            .onChange(of: store.waitingOnConsent == nil) { _, answered in
                if !answered { typing = false }
                scrollToEnd(scroll)
            }
            .onChange(of: toNewest) { scrollToEnd(scroll) }
            .onChange(of: bottomInset) { _, now in
                if let card = revealCard, now > Self.keyboardFloor {
                    revealCard = nil
                    withAnimation(NudgeMotion.settle) { scroll.scrollTo(card, anchor: .top) }
                }
            }
            // A tray opened with the keyboard down takes the keyboard's space: the chat scrolls only as far as the card's
            // foot, its button included, needs to stay in sight (spec 010, "No jumping"). At most the card's title and
            // What go under the header for it, never the row being changed: a card too tall for that shows from its top,
            // or with its middle in sight for how often it repeats, the row there.
            // A turn later: iOS drops a scroll asked for as the chat changes size.
            .onChange(of: viewport) { before, _ in
                // Opens at the newest, again: only now has the newest exchange its height. Before, a short history fit
                // the screen, and the chat stayed at its oldest message.
                // On a card still asking "Who is Lily?" it opens from the question, as after you sent: from the bottom,
                // the keyboard left the question and "Add Lily" above the screen.
                if before == 0, hasEarlier || asksWho {
                    Task { scroll.scrollTo(Self.exchange, anchor: asksWho ? .top : .bottom) }
                }
                guard let card = revealCard, heldKeyboard != nil else { return }
                revealCard = nil
                let fits = fits(card)
                Task {
                    withAnimation(NudgeMotion.settle) {
                        if fits {
                            scroll.scrollTo(Self.foot(card))
                        } else if store.edit?.part == .repeats {
                            scroll.scrollTo(card, anchor: .center)
                        } else {
                            scroll.scrollTo(Self.head(card), anchor: .top)
                        }
                    }
                }
            }
            // While a part is open, a tap or drag on the chat leaves it: the words are kept, a tray's pick goes
            // back (spec 010, "Keep or put back").
            .overlay {
                if store.edit != nil {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { leaveEdit(toBox: false, store.leave) }
                        .gesture(
                            DragGesture(minimumDistance: 8).onChanged { _ in leaveEdit(toBox: false, store.leave) }
                        )
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// Your newest message and what answered it, at least a screen tall, so after you send it shows alone with
    /// "Earlier" over it; scrolling up shows the history.
    private func exchange(_ scroll: ScrollViewProxy, earlier: Set<UUID>) -> some View {
        // Your message given back ("Nudge needs your OK"): the answer before it is the newest again, and doesn't come in.
        let comes = store.items.last?.isAppLine == true ? AnyTransition.opacity : Self.comesIn
        return VStack(alignment: .leading, spacing: NudgeSpace.m) {
            // Inside the screen it fills: above it, an empty chat was taller than the screen, and ⌄ stayed on it.
            if store.items.isEmpty { SuggestionChips(suggestions, pick: fill) }
            if hasEarlier {
                let before = store.items[exchangeStart - 1].id
                EarlierPill {
                    following = false
                    withAnimation(NudgeMotion.settle) { scroll.scrollTo(before, anchor: .bottom) }
                }
            }
            ForEach(store.items[exchangeStart...]) { item in
                if !waits(item) { row(item, earlier: earlier, comes: comes).id(item.id) }
            }
            if store.cooking { NudgeCooking().id("cooking") }
            if store.waitingOnConsent != nil {
                consent.id("consent").transition(Self.comesIn)
            }
        }
        .frame(minHeight: max(0, viewport - ChatFade.top.room - ChatFade.bottom.room), alignment: .top)
        .id(Self.exchange)
    }

    /// Something shows before the newest exchange. A lone day's divider hides, so it's nothing to go back to.
    private var hasEarlier: Bool {
        store.items[..<exchangeStart].contains { !$0.isDay }
    }

    /// The newest exchange has a card still asking who a name is.
    private var asksWho: Bool {
        store.items[exchangeStart...].contains {
            if case .card(let card, nil) = $0.body { !card.unknownNames.isEmpty } else { false }
        }
    }

    /// The words are gone before they reach the title or the box.
    private var fade: some View {
        VStack(spacing: 0) {
            LinearGradient(stops: ChatFade.top.stops, startPoint: .top, endPoint: .bottom)
                .frame(height: ChatFade.top.height)
            Color.black
            LinearGradient(stops: ChatFade.bottom.stops, startPoint: .bottom, endPoint: .top)
                .frame(height: ChatFade.bottom.height)
        }
        .padding(.top, -ChatFade.top.under).padding(.bottom, -ChatFade.bottom.under - toRise)
    }

    /// The gaps in the header and the box's bar take the tap, so nothing scrolled under them is pressed by accident;
    /// with a part of a card open, the tap leaves it, as on the chat.
    private var barTaps: some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture { if store.edit != nil { leaveEdit(toBox: false, store.leave) } }
            .accessibilityHidden(true)
    }

    /// The newest answer's cards and ideas, and the Allow card, fade in: whole at once, they flashed. They fade out only
    /// as the rest does (Clear chat): fading, they'd stay over what takes their place, your new message or Nudge's dots.
    private static let comesIn = AnyTransition.asymmetric(
        insertion: .opacity.animation(NudgeMotion.settle), removal: .opacity)

    private static func head(_ card: UUID) -> String { "head-\(card)" }
    private static func foot(_ card: UUID) -> String { "foot-\(card)" }
    private static let top = "top"
    private static let exchange = "exchange"

    /// Back to the newest, and the box. While the words or Details are open, the box is their editor, growing over the chat;
    /// while a tray is open they keep their place under it, so nothing above moves.
    private var bottom: some View {
        let typed = store.edit?.typed == true
        let covered = typed || listed != nil
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: NudgeChrome.keyboardInset) {
                // Keeps its row while hidden, so showing it moves nothing (spec 010); hidden while the box is an editor.
                LatestPill(shown: latest.shown, newCount: latest.newCount) { toNewest += 1 }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .opacity(covered ? 0 : 1)
                    .allowsHitTesting(!covered)
                    // Under a tray their glass lit up as a finger took its ×.
                    .environment(\.nudgeGlassReacts, store.edit == nil)
                    .accessibilityHidden(covered)
                    // Gone before the editor is over them: fading as it came, they showed through it.
                    .animation(covered ? .easeOut(duration: 0.1) : NudgeMotion.settle, value: covered)
                if speaking.listeningIn == .chat {
                    ListeningBar(
                        levels: speaking.levels, elapsed: speaking.elapsed, onSoftPage: true,
                        cancel: { Task { await speaking.cancel() } }, finish: { Task { await speaking.finish() } })
                } else {
                    ActionBox(
                        text: boxWords, listening: false, onSoftPage: true, typing: $typing, onSpeak: speak,
                        onSend: send, tallest: 160, editing: editor, onStop: store.cooking ? { store.stop() } : nil,
                        names: store.words.marks.map(\.range), cursor: editor == nil ? $store.cursor : nil,
                        examples: store.items.isEmpty ? [] : examples
                    )
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        writingHeight = $0
                    }
                }
            }
            .padding(NudgeChrome.keyboardInset)
            .fixedSize(horizontal: false, vertical: true)
            .offset(y: toRise)
            // Gone at once as the chat closes: Today's own pill comes up here, and both showed.
            .animation(.easeOut(duration: 0.1)) { $0.opacity(closing ? 0 : 1) }
            .accessibilityHidden(true, isEnabled: store.edit?.typed == false)
            // Read again as a part closes: a spoken message's tidied words can change the box under a tray.
            .onGeometryChange(for: CGFloat?.self) { [open = store.edit != nil] in
                open ? nil : $0.size.height
            } action: {
                if let height = $0 { boxHeight = height }
            }
            // The editor grows upward past the row over it as its words wrap (spec 010, "Changing a card by hand"). The room
            // kept for the box stays as it was, so the chat doesn't move.
            .frame(height: store.edit == nil ? nil : boxHeight, alignment: .bottom)
            // The keyboard's space, kept while a tray is in its place.
            Color.clear.frame(height: max(0, (heldKeyboard ?? 0) - homeBar))
        }
    }

    /// Who's listed over the box as you type @ (specs/015-notes, "Picking a friend with @").
    private var listed: MentionedText.Listed? {
        guard typing, store.edit == nil else { return nil }
        return store.words.listed(at: store.cursor, among: friends.all, atMost: ChatCalls.friendsPicked)
    }

    /// The list on @, right over the box. Laid over the whole chat, as the tray is: what reaches out of the bar the box is
    /// in gets no taps.
    @ViewBuilder private var mentionList: some View {
        if let listed {
            MentionPicker(
                words: $store.words, cursor: $store.cursor, listed: listed, friends: friends.all, photos: photos,
                onSoftPage: true, tallest: height
            )
            .padding(.horizontal, NudgeChrome.keyboardInset)
            .padding(.bottom, writingHeight + 2 * NudgeChrome.keyboardInset)
            .offset(y: toRise)
        }
    }

    /// What the box types: your message, or the open words or Details of a card.
    private var boxWords: Binding<String> {
        guard store.edit?.typed == true else { return $store.words.typed(cursor: $store.cursor) }
        return Binding {
            store.editWords
        } set: {
            store.type($0)
        }
    }

    /// The box as the card's editor, while its words or Details are open.
    private var editor: ActionBox.Editing? {
        guard let edit = store.edit, edit.typed else { return nil }
        let details = edit.part == .details
        return .init(
            title: details
                ? (edit.before.details.isEmpty ? "Adding details" : "Changing the details")
                : "Changing the words",
            placeholder: details ? "Anything to remember for it" : "What will you do?",
            returnKeeps: !details,
            canKeep: details
                ? store.editWords != edit.before.details
                : !store.editWords.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            cancel: { leaveEdit(toBox: true, store.putBack) }, keep: { leaveEdit(toBox: true, store.keepEdit) })
    }

    /// The day, time, repeat or who tray, in the keyboard's place: the box's, its row's and the keyboard's height
    /// together.
    @ViewBuilder private var tray: some View {
        if let edit = store.edit, !edit.typed, let card = store.editedCard {
            ChatCardTray(
                store: store, edit: edit, card: card, plans: plans, friends: friends, photos: photos,
                height: boxHeight + (heldKeyboard ?? lastKeyboard),
                cancel: { leaveEdit(toBox: false, store.putBack) }, keep: { leaveEdit(toBox: false, store.keepEdit) }
            )
            .ignoresSafeArea(.all, edges: .bottom)
            // Past the home bar too: moved by its own height, its top stopped there and then vanished.
            .transition(.move(edge: .bottom).combined(with: .offset(y: Self.keyboardFloor)))
        }
    }

    /// The height of ⋯'s and Done's glass; a tap takes 44 pt.
    private static let headerGlass: CGFloat = 36

    private var header: some View {
        HStack(spacing: NudgeSpace.s) {
            NudgeMark(size: 18)
            Text("Nudge").font(NudgeFont.barTitle).foregroundStyle(NudgeColor.ink)
                .lineLimit(1).minimumScaleFactor(0.3)
            Spacer(minLength: 0)
            // Hidden while the consent card waits: clearing would drop your waiting message (from /code-review).
            // Unseen rather than gone, so what it opened stays put.
            let waiting = store.waitingOnConsent != nil
            HStack(spacing: NudgeSpace.xs) {
                menu(shown: !waiting).opacity(waiting ? 0 : 1).allowsHitTesting(!waiting).accessibilityHidden(waiting)
                Button(action: close) {
                    // The title shrinks first.
                    Text("Done").font(NudgeFont.button).foregroundStyle(NudgeColor.ink).fixedSize()
                        .padding(.horizontal, NudgeSpace.m).frame(minHeight: Self.headerGlass)
                        .nudgeChromeGlass(in: Capsule(), onSoftPage: true, shown: onGlass)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, NudgeSheetSpace.side).padding(.top, NudgeSpace.l)
    }

    /// ⋯ beside Done (spec 010, "The menu"): What Nudge knows, and Clear chat after iOS's confirm. No New chat: each
    /// day starts fresh.
    private func menu(shown: Bool) -> some View {
        Menu {
            Button("What Nudge knows", systemImage: "person.text.rectangle") {
                typing = false
                knowsShown = true
            }
            if !store.items.isEmpty {
                Button("Clear chat", systemImage: "trash", role: .destructive) { clearing = true }
            }
        } label: {
            Image(systemName: "ellipsis").font(NudgeFont.barTitle).foregroundStyle(NudgeColor.ink)
                // Larger, it wouldn't fit its circle.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: Self.headerGlass, height: Self.headerGlass)
                .nudgeChromeGlass(in: Circle(), onSoftPage: true, shown: onGlass && shown)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("More")
        .nudgeSheet(isPresented: $knowsShown, height: .full) {
            KnowsSheet(
                store: KnowsStore(api: store.api), friends: friends, photos: photos, openFriend: openFriend,
                tellMore: {
                    // To Nudge, not onto a card left open.
                    store.leave()
                    typing = true
                })
        }
        .confirmationDialog("Clear chat?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear chat", role: .destructive) { clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deletes every message on this phone. What you saved stays.")
        }
    }

    /// The chat fades out where it is, empties out of sight, and the ideas fade in at their place. Emptied in sight, the
    /// old words slid down over the ideas.
    private func clear() {
        leaveEdit(toBox: true, store.leave)
        // The rest waits until the words are really gone: after a set time, a slow frame showed the ideas over them.
        withAnimation(.easeOut(duration: 0.15)) {
            wiped = true
        } completion: {
            Task {
                // Before the chat: emptied together, a tall box dropped to its two lines in one frame.
                withAnimation(NudgeMotion.settle) { store.draft = "" }
                try? await Task.sleep(for: .milliseconds(50))
                store.clear()
                opened = []
                suggestions = ChatWords.suggestions(friends: friends.all.map(\.firstName))
                // The empty chat takes its place first.
                try? await Task.sleep(for: .milliseconds(50))
                withAnimation(NudgeMotion.settle) { wiped = false }
            }
        }
    }

    /// A day's divider; under today's, once there are days before it, the line that Nudge starts fresh. With only one
    /// day in the chat there's nothing to divide, and it hides.
    @ViewBuilder private func divider(_ day: String) -> some View {
        let days = store.items.lazy.filter(\.isDay).count
        if days > 1 {
            ChatDayDivider(
                ChatWords.dayTitle(day, today: store.day), fresh: day == store.day)
        }
    }

    /// One item of the chat; `earlier` are the items from days before today, and `comes` is how its cards come and go.
    @ViewBuilder private func row(_ item: ChatItem, earlier: Set<UUID>, comes: AnyTransition) -> some View {
        switch item.body {
        case .day(let day):
            divider(day)
        case .you(let text, _, let change):
            YouSaid(
                text,
                change: change.map { change in ChangeLine(change.words, undone: change.undone) { store.undo(item.id) }
                },
                copy: { UIPasteboard.general.string = text }
            )
        case .nudge(let line, let fromAI, _):
            if line == ChatWords.unreachable, store.canTryAgain {
                Button {
                    Task { await store.tryAgain() }
                } label: {
                    NudgeSaid(line, fromAI: false)
                }.buttonStyle(.plain)
            } else {
                NudgeSaid(
                    // With nothing left to try again, it says only what happened.
                    line == ChatWords.unreachable ? ChatWords.notReached : line,
                    fromAI: fromAI, offer: offer(after: item.id), notes: ChatWords.noteDays(item),
                    looked: looked(item),
                    shown: reduceMotion ? nil : store.typing.flatMap { $0.id == item.id ? $0.shown : nil },
                    actions: item.talk == true ? actions(line, id: item.id) : nil
                )
                .reportable(line, id: fromAI ? item.actionId : nil, report: report)
            }
        case .card(let card, let saved) where earlier.contains(item.id) && !opened.contains(item.id):
            // From a day before: one line (spec 010, "History"). Saved, it opens the card in place; not saved, its words
            // go back in the box, to ask again.
            let line = ChatWords.historyLine(card, saved: saved, today: store.today())
            ChatCardLine(saved: saved != nil, status: line.status, words: line.words, when: line.when) {
                if saved != nil { opened.insert(item.id) } else { fill(card.what) }
            }
        case .card(let card, let saved):
            // Saved, the card keeps its height: only its button's row becomes the saved line (spec 010, item 1).
            // One from a day before has its day worded for today.
            let past = earlier.contains(item.id) ? pastSaved(card, saved: saved) : saved
            addButtons(item.id)
            cardView(card, id: item.id, saved: past).reportable(
                ChatWords.turn(card, name: store.name), id: item.actionId, report: report
            )
            // Where a tray scrolls to. Both sit inside the card's edges: at rest the chat keeps room for its fades, which
            // here would push rows out of sight.
            .overlay(alignment: .top) {
                Color.clear.frame(height: 1).id(Self.head(item.id)).padding(.top, NudgeSpace.xxl)
            }
            .overlay(alignment: .bottom) {
                Color.clear.frame(height: 1).id(Self.foot(item.id)).padding(.bottom, NudgeSpace.xxl - NudgeSpace.s)
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                cardHeights[item.id] = $0
            }
            .transition(comes)
        case .suggestions(let list):
            SuggestionChips(list, pick: fill)
        case .ideas(let heading, let ideas, let picked, let turn):
            let looked = self.looked(item)
            ForEach(looked.indices, id: \.self) { looked[$0] }
            ChatIdeas(
                heading: heading,
                ideas: ideas.enumerated().map { index, idea in
                    .init(
                        id: index, text: idea.what,
                        systemImage: idea.kindOfPromise.systemImage,
                        picked: picked.contains(index))
                }, pick: { store.pickIdea($0, in: item.id) },
                // Nudge no longer reads a past day's ideas, so "More like the first" would mean nothing to it.
                reply: earlier.contains(item.id) ? nil : { say($0) }
            )
            // While Nudge answers (its dots show), a tap would be lost or land in the box: they wait (from /code-review).
            .disabled(store.busy)
            .reportable(turn, id: item.actionId, report: report)
            .transition(comes)
        case .who(let friendIds):
            if !earlier.contains(item.id) { ChatWhoChips(friendIds.map(person), pick: say).disabled(store.busy) }
        case .feedback(_, true):
            ChatCardSaved("Feedback sent")
        case .feedback(let words, false):
            feedbackCard(words, id: item.id)
        }
    }

    /// A saved card's line from a day before, its day worded for today.
    private func pastSaved(_ card: ProposedCard, saved: String?) -> String? {
        guard saved != nil else { return nil }
        let line = ChatWords.historyLine(card, saved: saved, today: store.today())
        return [line.status, line.words, line.when].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "Add Lily" over the card Nudge asked "Who is Lily?" about, once your friends are here to check the name against.
    @ViewBuilder private func addButtons(_ id: UUID) -> some View {
        if case .loaded = friends.state {
            let taken = friends.all.flatMap { [$0.firstName, $0.name, $0.initialsName, $0.fullName] }
            ForEach(store.namesToAdd(on: id, friends: taken), id: \.self) { name in
                let name = name.prefix(1).uppercased() + name.dropFirst()
                NudgeButton("Add \(name)", systemImage: "person.badge.plus", kind: .outlined) {
                    typing = false
                    addingName = name
                }
                // While the mic listens, its bar is the only control, as in `startEdit`.
                .disabled(store.busy || store.edit != nil || speaking.listeningIn == .chat)
            }
        }
    }

    private func cardView(_ card: ProposedCard, id: UUID, saved: String?) -> some View {
        let words = ChatCardWords(card, name: store.name, today: store.today())
        let open = store.edit?.cardId == id ? store.edit?.part : nil
        return ChatCard(eyebrow: words.eyebrow, saved: saved) {
            switch card.kind {
            case .promise:
                ChatPromiseFields(
                    what: card.what.isEmpty ? nil : card.what, details: card.details, who: words.who,
                    whoNeeded: card.needsFriend, day: words.day,
                    time: card.partOfDay.map { .part($0) } ?? card.time.map { .time(PromiseItem.clock($0)) },
                    passed: card.day.map { TimeOfDay.passed(on: $0, today: store.today(), now: .now) } ?? [],
                    repeats: card.repeatsRow, repeatsNeeded: card.needsRepeat,
                    countsAs: card.kindOfPromise, reminder: reminderLine(card), changed: store.lit[id] ?? [],
                    editing: open,
                    guessed: card.guessedParts,
                    pickPart: {
                        openCountsAs(nil)
                        store.pick(part: $0, on: id)
                    },
                    countsAsOpen: countsAsOpen == id,
                    pickCountsAs: {
                        openCountsAs(nil)
                        store.pick(countsAs: $0, on: id)
                    }, saved: saved != nil
                ) { part in startEdit(id, part) }
                .task(id: "\(card.day ?? "") \(card.when ?? "") \(card.pings.count)") {
                    if saved == nil { await store.readUsualPings(card) }
                }
            case .reminder:
                // Design A, as on the reminder card: the day, then each ping as a sentence from it, or No ping.
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    NudgeField("What") { Text(card.what) }
                    FieldGroup {
                        FieldRow(
                            systemImage: "calendar", value: words.reminderDay ?? "No day yet",
                            empty: words.reminderDay == nil)
                        if let row = card.repeatsRow {
                            ChatRepeatsRow(
                                row, needed: card.needsRepeat, changed: store.lit[id]?.contains(.repeats) == true,
                                editing: open == .repeats, saved: saved != nil
                            ) { startEdit(id, .repeats) }
                        }
                        if let question = words.pingQuestion {
                            // Remind me waits for this, so the row says so; you answer in the box.
                            Button {
                                typing = true
                            } label: {
                                FieldRow(systemImage: "bell", value: question, trailing: .link("Needed"))
                            }
                            .buttonStyle(.plain)
                        } else if words.reminderDay != nil {
                            if words.pings.isEmpty {
                                FieldRow(systemImage: "bell.slash", value: "No ping", empty: true)
                            }
                            ForEach(words.pings, id: \.self) { FieldRow(systemImage: "bell", value: $0) }
                        }
                    }
                }
            case .note:
                ChatNoteFields(line: card.what, friend: card.friendIds.first.map(store.name))
            }
        } footer: {
            let save = {
                openCountsAs(nil)
                _ = Task { await store.save(id, savedWords: words.saved) }
            }
            let notNow = { store.leaveOffer(id) }
            ChatSaveRow(
                problem: store.problems[id], save: words.button, canSave: card.ready, onSave: save,
                onNotNow: card.offered == true && card.notNow != true ? notNow : nil
            ) {
                if card.offered == true {
                    // Talk first: Nudge offered it. Not now leaves it as "Not saved", with the save as a link.
                    ChatOfferButtons(
                        words.button, notNow: card.notNow == true, canSave: card.ready,
                        saving: store.saving.contains(id), onSave: save, onNotNow: notNow
                    )
                } else {
                    NudgeButton(
                        words.button, systemImage: "checkmark", isLoading: store.saving.contains(id), action: save
                    )
                    .disabled(!card.ready)
                }
            }
            // Waits while a part is open, until it's kept or put back.
            .disabled(store.edit != nil)
        }
    }

    /// When a promise will remind you once saved; a tap can't change it yet. The phone's own rule fills in until the
    /// server's times are read, and while the card has no day it's worded as for a day this week.
    private func reminderLine(_ card: ProposedCard) -> ReminderLine {
        let today = store.today()
        let day = card.day ?? LocalDay.adding(2, to: today)
        let usual = { (part: DayPart?, now: Date) in
            TimeOfDay.expected(
                .init(
                    text: "", details: "", countsAs: .meetUp, day: day, time: part == nil ? card.time : nil,
                    partOfDay: part, place: "", friendIds: []), today: today, now: now)
        }
        let known = card.day == nil && card.pings.isEmpty ? nil : store.remindMe(card)
        let pings =
            known.map { $0.map { ReminderItem.Ping(day: $0.day, time: $0.time) } }
            ?? (card.when == nil ? [] : usual(card.partOfDay, .now))
        return ReminderLine(
            TimeOfDay.reminds(pings, day: day, today: today), isOn: !pings.isEmpty, canChange: false,
            longest: TimeOfDay.reminds(usual(.evening, .distantPast), day: day, today: today))
    }

    /// Feedback about the app (spec 010, item 10): your words, yours to change, and Send feedback opens iOS's mail sheet
    /// filled in. Nothing goes until you tap Send there.
    private func feedbackCard(_ words: String, id: UUID) -> some View {
        ChatCard(eyebrow: "Feedback for Nudge") {
            NudgeField("Your words") {
                TextField(
                    "Your words",
                    text: Binding {
                        words
                    } set: {
                        store.editFeedback(id, words: $0)
                    }, axis: .vertical
                )
                .focused($typingFeedback)
            }
        } footer: {
            NudgeButton("Send feedback", systemImage: "paperplane") {
                mailFor = id
                mail = .feedback(words)
            }
            .disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func report(_ mail: SupportMail) {
        mailFor = nil
        self.mail = mail
    }

    /// Opens a part of a card to change by hand: the words and Details in the box (the keyboard stays up), the day,
    /// time and who on a tray in the keyboard's place.
    private func startEdit(_ id: UUID, _ part: ChatPromisePart) {
        // While the mic listens, its bar is the only control: the card waits.
        guard speaking.listeningIn != .chat else { return }
        guard part != .countsAs else {
            // As for the other parts: Nudge's answer could change the card under your hands.
            guard !store.busy else { return }
            leaveEdit(toBox: false, store.leave)
            typing = false
            return openCountsAs(countsAsOpen == id ? nil : id)
        }
        openCountsAs(nil)
        let keyboardUp = bottomInset > Self.keyboardFloor
        // From one part to the next, the box you were typing in is still the chat's.
        if store.edit == nil { wasTyping = typing }
        withAnimation(NudgeMotion.settle) { store.startEditing(id, part) }
        guard let edit = store.edit else { return }
        if edit.typed {
            if part == .what && !keyboardUp { revealCard = id }
            heldKeyboard = nil
            typing = true
        } else {
            heldKeyboard = keyboardUp ? bottomInset : lastKeyboard
            if !keyboardUp {
                revealCard = id
                toRise = lastKeyboard - homeBar
                withAnimation(NudgeMotion.settle) { toRise = 0 }
            }
            typing = false
            // A promise saved since the chat opened shows on its day.
            if part == .day { Task { plans = await loadPlans() } }
        }
    }

    private func fits(_ card: UUID) -> Bool {
        cardHeights[card, default: 0] <= viewport + 4 * NudgeSpace.xxl - ChatFade.bottom.room
    }

    private func openCountsAs(_ card: UUID?) {
        withAnimation(NudgeMotion.settle) { countsAsOpen = card }
    }

    /// Every way out of an open part (✓, ×, Return, a tap or drag on the chat, Clear chat): the box or the tray goes the
    /// way it came. `toBox`: the keyboard stays for your message, if that's what you were typing.
    private func leaveEdit(toBox: Bool, _ how: () -> Void) {
        guard store.edit != nil else { return }
        withAnimation(NudgeMotion.settle, how)
        if !toBox || !wasTyping { typing = false }
    }

    /// What Nudge looked at, above its reply: a notes line opens the friend's page, while they're still a friend; a day
    /// line opens in place.
    private func looked(_ item: ChatItem) -> [LookedLine] {
        (item.looked ?? []).map { looked in
            let friend = friends.all.first { $0.id == looked.friendId }
            return LookedLine(
                looked.text, details: looked.details, open: friend.map { friend in { openFriend(friend.id) } })
        }
    }

    /// Copy under every talk reply; Retry only under the newest, while nothing of it is saved.
    private func actions(_ line: String, id: UUID) -> NudgeSaid.Actions {
        NudgeSaid.Actions(
            copy: { UIPasteboard.general.string = ReplyFormat.plain(line) },
            retry: store.retryable == id && !store.busy ? { Task { await store.retry() } } : nil)
    }

    /// Not drawn for now: an answer being asked for again.
    private func waits(_ item: ChatItem) -> Bool { store.retrying.map { item.actionId == $0 } ?? false }

    /// "Add a time?" after Nudge's line while its card has no time, and "Which day works?" after "Here's a plan." while
    /// an idea's card has no day; once it's there, the link goes but keeps its space.
    private func offer(after line: UUID) -> NudgeSaid.Offer? {
        if let card = store.dayOffer(after: line) {
            return .init(ChatWords.whichDay) { startEdit(card, .day) }
        }
        if let card = store.timeOffer(after: line) {
            return .init(ChatWords.addATime) { startEdit(card, .time) }
        }
        guard let was = offered[line], store.isUnder(line, card: was.card) else { return nil }
        return .init(was.words, done: true) {}
    }

    private func noteOffers() {
        for item in store.todays {
            if let card = store.dayOffer(after: item.id) {
                offered[item.id] = (ChatWords.whichDay, card)
            } else if let card = store.timeOffer(after: item.id) {
                offered[item.id] = (ChatWords.addATime, card)
            }
        }
    }

    /// A friend's chip under "Who's it for?", or their name alone when they're no longer a friend.
    private func person(_ id: String) -> Bubble.Person {
        guard let friend = friends.all.first(where: { $0.id == id }) else {
            return Bubble.Person(name: store.name(id), shortName: store.name(id))
        }
        return Bubble.Person(name: friend.fullName, shortName: friend.name, photo: photos.photo(for: friend.contactId))
    }

    /// A chip's words sent as if typed: a quick reply under ideas, or who they're for.
    private func say(_ words: String) {
        Task { await store.send(words) }
    }

    /// The mic (spec 010, "Speaking"): the keyboard goes and the listening bar takes the box's place; after ✓ the words
    /// go in the box, to change or send.
    private func speak() {
        openCountsAs(nil)
        typing = false
        Task {
            await speaking.start(
                in: .chat, into: Speaking.Box(get: { store.draft }, set: { store.draft = $0 }, say: { store.say($0) }))
        }
    }

    /// A suggestion fills the box (spec 010, item 11), after any words of yours already there; nothing is sent until
    /// Send.
    private func fill(_ words: String) {
        // One kept in the box since the app was last open goes too.
        if suggestions.contains(store.draft) { store.draft = "" }
        store.fill(words)
        typing = true
    }

    /// While Nudge answers, the words wait in the box.
    private func send() {
        let text = store.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // The words stay in the box; the chat says what it's waiting for (from /code-review).
        if store.waitingOnConsent != nil { return store.askToAnswerFirst() }
        guard !store.busy else { return }
        guard ChatCalls.length(text) <= ChatCalls.longest else {
            store.say(ChatWords.tooLong(ChatCalls.length(text)))
            return
        }
        let words = store.words
        store.draft = ""
        Task { await store.send(words) }
    }

    /// Before Allow, the consent sheet's words and buttons as a card at the end of the chat, under your message: the
    /// chat stays open (Tim, 2026-12-16: "something that the user could confirm, instead of just closing the tab out").
    private var consent: some View {
        ChatCard(eyebrow: "Let Nudge use AI?", fromAI: false) {
            Text(AgentConsentSheet.message).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        } footer: {
            NudgeButton("Allow", systemImage: "checkmark", isLoading: store.allowing) {
                Task { await store.allow() }
            }
            NudgeButton("Not now", kind: .quiet) { Task { await store.notNow() } }.disabled(store.allowing)
        }
    }

    private func scrollToEnd(_ scroll: ScrollViewProxy) {
        latest.reset()
        withAnimation(NudgeMotion.settle) { scroll.scrollTo(Self.exchange, anchor: .bottom) }
    }

    /// The newest exchange from its top: your message, then Nudge's answer under it, however long (spec 010, "After you
    /// send").
    private func scrollToExchange(_ scroll: ScrollViewProxy) {
        latest.reset()
        following = true
        withAnimation(NudgeMotion.settle) { scroll.scrollTo(Self.exchange, anchor: .top) }
    }
}

/// How a card is worded on screen: "New promise · Noah", "Fri, Dec 18", "Fri 6 PM", and the line it becomes once
/// saved.
struct ChatCardWords {
    let eyebrow: String
    let who: String
    let day: String?
    /// A reminder's day as on its card: "For today, Tue Dec 22", "For Thu, Dec 24"; with none, its last ping's day,
    /// as once it's saved; nil for No day yet.
    let reminderDay: String?
    /// A reminder's pings as on its card: "Pings you that day at 6 PM", "Pings you the day before · Sat, Mar 27 at 6
    /// PM".
    let pings: [String]
    /// Remind me is off until Nudge knows when to ping: the ping's row asks.
    let pingQuestion: String?
    let button: String
    let saved: String

    init(_ card: ProposedCard, name: (String) -> String, today: String) {
        let people = card.friendIds.map(name) + card.unknownNames
        let with = people.isEmpty ? "" : " · \(PromiseItem.joined(people))"
        // Nobody on it: the row asks, as the New promise sheet does (spec 010, "Who").
        who = people.isEmpty ? "Who's it for?" : PromiseItem.joined(people)
        day = card.day.map { LocalDay.words($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
        let reminderDay = card.day ?? card.pings.map(\.day).max()
        self.reminderDay = reminderDay.map { ReminderCardPings.dayRow($0, today: today, done: false) }
        pings = card.pings.map { ping in
            let line = ReminderCardPings.line(
                .init(day: ping.day, time: ping.time), day: reminderDay ?? ping.day, today: today)
            return [line.sentence, line.when].compactMap { $0 }.joined(separator: " · ")
        }
        pingQuestion = card.needed.contains("pings") ? "When should it ping?" : nil
        let when = Self.when(card, today: today)
        switch card.kind {
        case .promise:
            eyebrow = "New promise" + with
            button = "Promise it"
            saved = ["Promised", card.what, when].filter { !$0.isEmpty }.joined(separator: " · ")
        case .reminder:
            eyebrow = "New reminder" + with
            button = "Remind me"
            saved = "Reminder set · \(card.what)"
        case .note:
            eyebrow = "New note line" + with
            button = "Add to notes"
            saved = "Added to your notes · \(card.what)"
        }
    }

    /// Its day and time: "Sat 28, 7 PM".
    static func when(_ card: ProposedCard, today: String) -> String {
        [card.day.map { ChatWords.dayWords($0, today: today) }, card.when]
            .compactMap { $0 }.joined(separator: ", ")
    }
}
