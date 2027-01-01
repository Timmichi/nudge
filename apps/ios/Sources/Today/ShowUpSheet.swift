import NudgeUI
import SwiftUI

/// Show up now (specs/007-hold-drop, "What you can do" 2; the final frames `Show up · Text` to `Show up · Meet up`): one
/// sheet for a nudge or a promise, its part by what the bubble counts as. On top the friend, "Show up now · Noah", what
/// to do ("Call Noah") and its kind and stars; then what you wrote; then its buttons. Call starts the call to the
/// friend's number from Contacts; Help and Meet up add Directions when a place is set; every other kind has one button
/// that finishes it, the same done as Did it; Text and Call finish in welcome back once you're
/// back from Messages or the call (`WelcomeBackHost`). With several friends, Text and Call start with who. It
/// reads the bubble from Today's board by its id, so it closes by itself once the bubble is answered elsewhere.
struct ShowUpSheet: View {
    let id: String
    /// Text or Call, tapped on a due friend's sheet; nil, the bubble's own kind.
    var opened: CountsAs?
    let store: TodayStore
    let photos: ContactPhotos
    let friends: FriendsStore
    /// Who to call, by id, picked when the bubble has several friends.
    @State private var picked: String?
    /// A contact linked from here ("Pick Noah's contact"), for that friend, until Today is read again with it.
    @State private var linked: (friend: String, contact: String)?
    /// What Contacts said, for the contact it was read for; read again for any other.
    @State private var lookup: (contact: String, found: ContactNumbers.Lookup)?
    /// Why linking their contact didn't go through.
    @State private var problem: String?
    /// Picking which number to call or FaceTime, when they have several.
    @State private var choosing: ContactNumbers.Way?
    /// Picking and saving their contact, so a second pick can't land before the first is saved.
    @State private var linking = false
    /// The consent sheet was shown in this opening: no first draft is asked again by itself until Show up opens anew,
    /// so Not now or a failed Allow leaves the bubble to type in (a change you tap asks again).
    @State private var consentAsked = false
    /// The star in the line under the title: as tall as its capitals, growing with the text size.
    @ScaledMetric(relativeTo: .subheadline) private var starSize: CGFloat = 14
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if store.sheetBoard?.showUp(id) != nil, let desk = waitingOnConsent {
            // Before Allow, a Text draft asks first with the chat's consent sheet (spec 010, decision 8), in this
            // sheet's place: a sheet over this one would open tall and hide it. Show up comes back after.
            AgentConsentSheet(
                allowing: desk.allowing, allow: { Task { await desk.allow() } },
                notNow: { Task { await desk.notNow() } }
            )
            .onAppear { consentAsked = true }
        } else if let showUp = store.sheetBoard?.showUp(id, as: opened) {
            sheet(showUp)
                // Back from Settings or Contacts, where access or a number may have changed: read them again.
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    if case .numbers(let numbers)? = lookup?.found, !numbers.isEmpty { return }
                    lookup = nil
                }
                // Once Today shows the contact linked here, Today's link counts again, so a later change made
                // elsewhere (another contact, or none) is followed.
                .onChange(of: showUp.item.friends) { _, friends in
                    guard let linked, friends.first(where: { $0.id == linked.friend })?.contactId == linked.contact
                    else { return }
                    self.linked = nil
                }
        } else {
            // Answered elsewhere, opened from a card kept open after it left the board, or a nudge
            // moved to tomorrow: nothing to show, so it closes rather than stay up empty.
            Color.clear.onAppear { store.sheet = nil }
        }
    }

    /// This bubble's Text draft waiting on the consent sheet, for whichever friend.
    private var waitingOnConsent: TextDraftDesk? {
        store.drafts.first { $0.key.hasPrefix("\(id) ") && $0.value.waitingOnConsent != nil }?.value
    }

    private func sheet(_ showUp: ShowUp) -> some View {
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
                    showUp.line(star: RainbowStar.words(size: starSize))
                        .font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                        .accessibilityLabel(showUp.spokenLine)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !showUp.item.title.isEmpty {
                NudgeField(showUp.item.nudgeSays ? "From Nudge" : "You wrote") {
                    VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                        Text(showUp.item.title)
                        if !showUp.details.isEmpty {
                            Text(showUp.details).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                        }
                    }
                }
            }
            if [.call, .text].contains(showUp.kind), who(showUp) == nil {
                // Several friends: Text and Call start with who (spec F6).
                Text(showUp.kind == .call ? "Who do you want to call?" : "Who do you want to text?")
                    .font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                ForEach(showUp.item.friends, id: \.id) { friend in
                    ChoiceCard(friend.shortName, selected: false) { picked = friend.id }
                }
            }
            if showUp.kind == .text, let friend = who(showUp) {
                // The friend's own draft, made once (a VStack, not a Group: a Group hands .task to its children, and
                // there are none until the desk is made).
                let key = "\(id) \(friend.id)"
                VStack(alignment: .leading, spacing: NudgeSpace.m) {
                    if let draft = store.drafts[key] { TextDraftPart(desk: draft, name: plainName(friend.shortName)) }
                }
                .task(id: key) {
                    // Words typed on the sheet before this one save first: Nudge writes from the server's copy, and new
                    // words end a draft made for the old ones.
                    await store.inPlace[id]?.settle()
                    let desk =
                        store.drafts[key]
                        ?? TextDraftDesk(
                            api: store.api, bubble: id, friend: friend.id, clock: store.clock,
                            retryPause: store.retryPause)
                    store.drafts[key] = desk
                    // The saved draft, or a first draft, once per desk; asked again while nothing came (the sheet
                    // closed too soon, or Nudge was down) and the bubble is empty, never over words you typed.
                    if desk.leftWords == nil, !desk.isWriting, desk.text.isEmpty, !consentAsked { await desk.open() }
                }
            }
        } footer: {
            switch showUp.kind {
            case .call: call(showUp)
            case .text:
                if let friend = who(showUp), let draft = store.drafts["\(id) \(friend.id)"] {
                    TextDraftButtons(desk: draft, friend: friend) { link in
                        leave(to: link, for: showUp.doneFor(friend))
                    }
                }
            default:
                NudgeButton(showUp.doneWords, systemImage: showUp.kind.systemImage) {
                    // "We met up" asks anything to remember; the other kinds just close.
                    store.logOrAsk(showUp.item, as: showUp.kind, then: RememberAsk.after(showUp, friendIds: nil)) {
                        await store.finish(showUp, friendIds: nil)
                    }
                }
                if let place = showUp.place, let link = ContactNumbers.directionsLink(to: place) {
                    NudgeButton("Directions", systemImage: "mappin", kind: .soft) {
                        leave(to: link, for: nil)
                    }
                }
            }
            Text(showUp.notYet).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
    }

    /// Who Call is for: the one picked while they're still on it, or the only friend when none was picked. Someone
    /// picked who has since left the bubble is gone from the board, so who is asked again, even of one left.
    private func who(_ showUp: ShowUp) -> TodayBoard.Friend? {
        let friends = showUp.item.friends
        if let picked { return friends.first { $0.id == picked } }
        return friends.count == 1 ? friends.first : nil
    }

    /// Whether the sheet finishes a call itself: when no call can start from it (not linked to a contact, no number,
    /// Contacts not allowed or not read), you call some other way, and welcome back never asks. Still reading their
    /// contact: not yet.
    static func finishesCallHere(contact: String?, found: ContactNumbers.Lookup?) -> Bool {
        guard contact != nil else { return true }
        switch found {
        case nil: return false
        case .numbers(let numbers)?: return numbers.isEmpty
        case .notAllowed?, .gone?, .failed?: return true
        }
    }

    /// Call's button, by what Contacts has for them: their number (several: pick one), or the way to get one.
    @ViewBuilder private func call(_ showUp: ShowUp) -> some View {
        if let friend = who(showUp) {
            let name = plainName(friend.shortName)
            let contact = linked?.friend == friend.id ? linked?.contact : friend.contactId
            let found = contact.flatMap { contact in lookup?.contact == contact ? lookup?.found : nil }
            if contact == nil || found == .gone || found == .failed {
                // Not linked yet, the linked contact was deleted from Contacts, or it couldn't be read.
                NudgeButton("Pick \(name)'s contact", systemImage: "person.crop.circle.badge.plus", isLoading: linking)
                {
                    Task { await link(friend) }
                }
            }
            switch found {
            case .gone?: EmptyView()
            case nil where contact != nil:
                NudgeButton("Call \(name)", systemImage: "phone", isLoading: true) {}
                    .task(id: contact) {
                        guard let contact else { return }
                        // Linked on another phone or before a reinstall: iOS asks first, so Nudge is in Settings after.
                        await ContactAccess.askIfNeeded()
                        let found = await Self.read(contact)
                        // Picking their contact meanwhile already answered for it (with the picker's numbers).
                        if lookup?.contact != contact { lookup = (contact, found) }
                    }
            case .failed?:
                // Contacts couldn't be read (not deleted): reading again may work; picking it again is above.
                Text("Couldn't read \(name)'s contact just now.").font(NudgeFont.textStrong)
                    .foregroundStyle(NudgeColor.danger)
                NudgeButton("Try again", systemImage: "arrow.clockwise") { lookup = nil }
            case .notAllowed?:
                // Contacts not allowed, or this one not shared with Nudge: Settings is where that changes.
                NudgeButton("Allow Contacts to call \(name)", systemImage: "person.crop.circle.badge.questionmark") {
                    ContactAccess.openSettings()
                }
            case .numbers(let numbers)? where numbers.isEmpty:
                NudgeButton("Add \(name)'s number in Contacts", systemImage: "phone.badge.plus") {
                    guard let contact else { return }
                    Task {
                        await ContactCard.open(contact)
                        lookup = (contact, await Self.read(contact))
                    }
                }
            case .numbers(let numbers)?:
                NudgeButton("Call \(name)", systemImage: "phone") {
                    start(.phone, numbers, for: showUp.doneFor(friend))
                }
                .confirmationDialog(
                    choosing == .faceTime ? "FaceTime \(name)" : "Call \(name)",
                    isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } })
                ) {
                    // Read while the dialog shows: closing it clears `choosing`.
                    let way = choosing ?? .phone
                    ForEach(numbers) { number in
                        Button("\(number.label) · \(number.digits)") {
                            dial(number, way, for: showUp.doneFor(friend))
                        }
                    }
                }
                // FaceTime counts the same as Call (Tim, 2026-12-15); hidden on a phone that can't open it.
                if canFaceTime {
                    NudgeButton("FaceTime", systemImage: "video", kind: .soft) {
                        start(.faceTime, numbers, for: showUp.doneFor(friend))
                    }
                }
            case nil: EmptyView()
            }
            if let problem { Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger) }
            if Self.finishesCallHere(contact: contact, found: found) {
                // Called some other way: the friend called only, when there are several (spec F6).
                NudgeButton(showUp.doneWords, systemImage: "checkmark", kind: .soft) {
                    let only = showUp.doneFor(friend)
                    store.logOrAsk(showUp.item, as: showUp.kind, friendIds: only) {
                        await store.finish(showUp, friendIds: only)
                    }
                }
            }
        }
    }

    /// Links them to a contact (F2's link, the same as on their page), then calls if there's one number to call.
    private func link(_ friend: TodayBoard.Friend) async {
        guard !linking else { return }
        linking = true
        defer { linking = false }
        await ContactAccess.askIfNeeded()
        guard let contact = await ContactPicker.pick() else { return }
        problem = nil
        guard await friends.change(friend.id, .init(contactId: .some(contact.id))) else {
            problem = "Couldn't save that. Try again."
            return
        }
        var found = await Self.read(contact.id)
        // With "only these contacts", one picked but not shared can't be read again: the picker's own copy has its
        // numbers for this call.
        found = ContactNumbers.afterPicking(found, pickerNumbers: contact.numbers)
        // Its numbers first, so the sheet never reads this contact a second time over them.
        lookup = (contact.id, found)
        // Kept until Today shows it; none when Today already read it while this was saving (and no earlier pick held).
        let shown = store.board?.showUp(id)?.item.friends.first(where: { $0.id == friend.id })?.contactId == contact.id
        linked = shown ? nil : (friend.id, contact.id)
        // Calls only while this sheet is still up: closed during the save, it never opens the Phone app by itself.
        if case .numbers(let numbers) = found, case .showUp(let open, _)? = store.sheet, open == id,
            let showUp = store.board?.showUp(id, as: opened)
        {
            if !numbers.isEmpty { start(.phone, numbers, for: showUp.doneFor(friend)) }
        }
        await friends.load()
        await photos.load([contact.id])
    }

    /// Whether this phone has FaceTime to open (it can be removed, or switched off in Screen Time).
    private var canFaceTime: Bool {
        URL(string: "facetime:").map { UIApplication.shared.canOpenURL($0) } ?? false
    }

    /// Calls their one number, or asks which when there are several. `friendIds`: whose part the call is for, as
    /// welcome back finishes it.
    private func start(_ way: ContactNumbers.Way, _ numbers: [ContactNumbers.Number], for friendIds: [String]?) {
        if numbers.count == 1 { dial(numbers[0], way, for: friendIds) } else { choosing = way }
    }

    /// Starts the call or FaceTime. The phone refuses some numbers from an app (one with * or #, like *86): then it
    /// says so.
    /// Started, welcome back asks how it went once you're back.
    private func dial(_ number: ContactNumbers.Number, _ way: ContactNumbers.Way, for friendIds: [String]?) {
        problem = nil
        guard let link = ContactNumbers.callLink(number.digits, way) else {
            problem = ContactNumbers.noLink(number.digits, way)
            return
        }
        leave(to: link, for: friendIds) { problem = ContactNumbers.refused(number.digits, way) }
    }

    /// Opens Messages, the call or Maps, and remembers what welcome back will ask about. Remembered first: iOS can put
    /// Nudge in the background before it says the link opened, and welcome back only asks after that.
    private func leave(to link: URL, for friendIds: [String]?, refused: @escaping () -> Void = {}) {
        store.leftForShowUp(id, as: opened, friendIds: friendIds)
        openURL(link) { opened in
            guard !opened else { return }
            store.stayedForShowUp()
            refused()
        }
    }

    private static func read(_ contact: String) async -> ContactNumbers.Lookup {
        await Task.detached { ContactNumbers.lookUp(contact) }.value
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
    /// Text or Call, tapped on a due friend's sheet, whatever kind the suggestion is.
    var opened: CountsAs?

    var kind: CountsAs { opened ?? answering.countsAs }
    var stars: Int { opened?.stars ?? item.starsShown }
    var isPromise: Bool { item.promise != nil }
    /// "Noah", "Sam & Priya".
    var names: String { PromiseItem.joined(item.friends.map { plainName($0.shortName) }) }
    var details: String { item.promise?.details ?? item.nudge?.details ?? "" }
    /// Where Directions goes: a Help or Meet up promise's place; nil for anything else, or none set.
    var place: String? {
        guard [.help, .meetUp].contains(kind), let place = item.promise?.place, !place.isEmpty else { return nil }
        return place
    }

    /// "Show up now · Noah".
    var eyebrow: String { names.isEmpty ? "Show up now" : "Show up now · \(names)" }

    /// What to do, as each frame says it: "Call Noah", "Take a moment for Noah", "Meet up with Sam & Priya".
    var title: String {
        switch kind {
        case .text: "Text \(names)"
        case .call: "Call \(names)"
        case .thinkOfThem: "Take a moment for \(names)"
        case .prayForThem: "Pray for \(names)"
        case .play: "Play with \(names)"
        case .give: "Give it to \(names)"
        case .help: "Help \(names)"
        case .meetUp: "Meet up with \(names)"
        }
    }

    /// "Call · ★ 20", with the drawn `star`; a promise adds its time and place: "Meet up · ★ 40 · 12:30 PM · Café Luna".
    /// With nothing left to add, no number at all, never "★ 0" (Tim, 2026-12-15).
    func line(star: Text) -> Text {
        guard stars > 0 else { return Text(spokenLine) }
        // A no-break space, so a line never ends between the star and its number.
        return Text("\(kind.title) · \(star)\u{A0}\(stars)\(whenAndWhere)")
    }

    /// The same line as VoiceOver says it: "Meet up · 40 stars · 12:30 PM · Café Luna".
    var spokenLine: String {
        (stars > 0 ? "\(kind.title) · \(stars) stars" : kind.title) + whenAndWhere
    }

    /// " · 12:30 PM · Café Luna", or nothing.
    private var whenAndWhere: String {
        [item.promise?.when, item.promise?.place].compactMap(\.self).filter { !$0.isEmpty }.map { " · \($0)" }.joined()
    }

    /// Whose part a call to `friend` finishes: only theirs when it's for several (spec F6, "done covers only those
    /// friends"); nil, everyone on it, when they're the only one.
    func doneFor(_ friend: TodayBoard.Friend) -> [String]? {
        item.friends.count > 1 ? [friend.id] : nil
    }

    /// The button that finishes it, in the kind's own words: "We met up", "I helped".
    var doneWords: String {
        switch kind {
        case .text: "We texted"
        case .call: "We talked"
        case .thinkOfThem: "I'm done"
        case .prayForThem: "I prayed"
        case .play: "We played"
        case .give: item.friends.count == 1 ? "\(names) has it" : "They have it"
        case .help: "I helped"
        case .meetUp: "We met up"
        }
    }

    /// The small line under the buttons.
    var notYet: String {
        if [.thinkOfThem, .prayForThem].contains(kind) { return "Nothing to open; just a moment for \(names)" }
        if kind == .call { return "A missed call doesn't count" }
        if kind == .text { return "Nudge doesn't send it for you. It asks when you're back" }
        return isPromise ? "Not yet? Leave it and the promise stays" : "Not yet? Leave it and it stays on Today"
    }
}

extension TodayBoard {
    /// Show up now's bubble, as answering it needs: a promise on any of the 7 days (its sheet offers Show up now ahead
    /// of its day), a nudge on today only (one set aside on another phone moves to tomorrow). Nil once it's answered.
    func showUp(_ id: String, as opened: CountsAs? = nil) -> ShowUp? {
        for (index, day) in days.enumerated() {
            guard let item = day.open.first(where: { $0.id == id }) else { continue }
            guard item.promise != nil || index == 0, let answering = item.answering(on: day.date)
            else { return nil }
            return ShowUp(item: item, answering: answering, opened: opened)
        }
        return nil
    }
}
