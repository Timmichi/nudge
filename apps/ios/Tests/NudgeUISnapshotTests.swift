import Foundation
import SwiftUI
import Testing
import UIKit

@testable import NudgeUI

/// Snapshot tests lock each approved component's look (CLAUDE.md, "UI components"): a picture of its states, rendered
/// off screen at a fixed width and scale, compared with the approved one in `Tests/Snapshots`. A failing snapshot is a
/// design change: it needs Tim's OK, never a re-record to get green. To record one, delete its picture and run the
/// test once; it writes the picture and fails, so a recording never passes unseen.
///
/// What a snapshot can't see: SwiftUI draws only its own views off screen, so text fields, the time wheel, menus and
/// the sheet's Liquid Glass aren't in it. Those are in the PR's simulator screenshots.
@MainActor
struct NudgeUISnapshotTests {
    /// The promise card's grouped rows and fields (board "Exploring · one-tap promise and the promise sheet").
    /// Break: a row drawing its own box inside the group again, the lines between rows going, the open row losing its
    /// wash or "Done ⌃", or the locked day turning back to ink.
    @Test(arguments: [ColorScheme.light, .dark])
    func fieldGroup(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(FieldGroupStates(), named: "field-group-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A sheet's title with the round glass pencil and a rhythm nudge's dice after its last word (Tim, 2026-12-16).
    /// Break: the buttons dropping to a line of their own, hanging past the line's end, sitting on the first line of a
    /// wrapped title, or leaving the last line's middle. The glass itself isn't drawn off screen (see above).
    @Test(arguments: [ColorScheme.light, .dark])
    func titleWithButtons(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            TitleWithButtonsStates(), named: "title-with-buttons-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// "＋ Promise", "＋ Reminder" and "＋ Note" (`specs/014-quick-promise`), on the sky and on the soft page. Break: a
    /// chip losing its plus or its word, the three changing order, or wrapping to a second line. The glass itself isn't
    /// drawn off screen (see above).
    @Test(arguments: [ColorScheme.light, .dark])
    func makeChips(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(MakeChipsStates(), named: "make-chips-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The question after a new reminder (frames `Today · also promise` and `Today · promise instead`, 2026-12-22), with
    /// a long name, and at a large text size. Break: a pill's words cut off, the pills staying in a row with no room, or
    /// × missing from "Also promise".
    @Test(arguments: [ColorScheme.light, .dark])
    func promiseAsk(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(PromiseAskStates(), named: "promise-ask-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A promise Nudge is asking about (`Today · also promise`). Break: it losing its white
    /// outline or its "?", or showing the stamp or stars it hasn't got yet.
    @Test(arguments: [ColorScheme.light, .dark])
    func askingBubble(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            AskingBubbleStates(onlyAsking: true), named: "bubble-asking-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// What Nudge knows about a friend (spec 015; board "Friend/about · What Nudge knows" and "removed one",
    /// 2026-12-20): facts with their source and arrow, patterns with none, × on each, then "Tell Nudge something about
    /// Noah" and "12 lines about Noah"; and a friend Nudge knows nothing about. Break: the arrow on a pattern, × lost,
    /// a fact's source line gone, or the card showing with nothing in it.
    @Test(arguments: [ColorScheme.light, .dark])
    func nudgeKnows(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(NudgeKnowsStates(), named: "nudge-knows-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A friend's page shows 2 of the things Nudge knows, then "See all 5". Break: everything showing at once, or "See
    /// all" when there's nothing more to see.
    @Test(arguments: [ColorScheme.light, .dark])
    func nudgeKnowsFirst(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            NudgeKnowsFirstStates(), named: "nudge-knows-first-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// What to do for a friend: four side by side, two by two at the largest text. Break: a word cut or its icon gone.
    @Test func friendActions() async throws {
        try await assertSnapshot(FriendActionsStates(), named: "friend-actions-light", .light)
        try await assertSnapshot(FriendActionsStates(), named: "friend-actions-dark", .dark)
        try await assertSnapshot(
            FriendActionsStates(), named: "friend-actions-large-text", .light, typeSize: .accessibility2)
    }

    /// The rows of that card with a one-line and a five-line fact and a pattern, then at the largest text. Break: words
    /// touching a line between rows or the card's edge, or ↗ alone on a line.
    @Test(arguments: [ColorScheme.light, .dark])
    func nudgeKnowsRows(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            NudgeKnowsRowStates(), named: "nudge-knows-rows-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    @Test func nudgeKnowsRowsLargestText() async throws {
        try await assertSnapshot(
            NudgeKnowsRowStates(), named: "nudge-knows-rows-largest-text", .light, typeSize: .accessibility5)
    }

    /// Everything Nudge knows, from the chat's menu (spec 010, "The menu"; board frame 6): short and long facts about you
    /// with ×, one row per friend with how many things and the newest; then nothing known yet. Break: a long fact cut
    /// short or pushed under its ×, "1 things", or an empty group's title showing.
    @Test(arguments: [ColorScheme.light, .dark])
    func nudgeKnowsAll(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            NudgeKnowsAllStates(), named: "nudge-knows-all-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A day's note in the Notes list (spec 015; frame `Notes/list`): its day, first words, and up to 3 faces; a day
    /// about nobody with no faces. Break: the first words wrapping to a second line, a fourth face showing, or the lines
    /// between rows gone.
    @Test(arguments: [ColorScheme.light, .dark])
    func noteDayRow(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            NoteDayRowStates(), named: "note-day-row-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The same at the largest text size. Break: a day cut short instead of wrapping, or the faces squeezed out.
    @Test func noteDayRowLargeText() async throws {
        try await assertSnapshot(
            NoteDayRowStates(), named: "note-day-row-large-text", .light, typeSize: .accessibility2)
    }

    /// A note line with its tags and date chip (spec 015; board "Notes/today · tags appear", 2026-12-20): a friend's
    /// face ringed in their pips' colour, Me, a dotted "Sam?", the empty spot on a line about nobody, and the date chip,
    /// with a "?" only for vague words (Tim, 2026-12-21: "Week of Dec 28?", but plain "Jan 3 to 10" and "Fri Dec 25"),
    /// and 2 dates on one line. Break: a tag losing its face or ring, "Sam?" looking settled, the add spot showing on a
    /// tagged line, a "?" on an exact date, the second date dropped, or chips running off the edge instead of wrapping.
    @Test(arguments: [ColorScheme.light, .dark])
    func noteLine(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(NoteLineStates(), named: "note-line-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The same at a large text size. Break: a long date, two dates or two tags cut short instead of wrapping.
    @Test func noteLineLargeText() async throws {
        try await assertSnapshot(
            NoteLineStates(longestOnly: true), named: "note-line-large-text", .light, typeSize: .accessibility2)
    }

    /// "Who?" (board "note dates without a ?, and one long block", 2026-12-21): a dotted chip beside the line's other tags
    /// and its 2 dates when Nudge can't tell who "she" means. Break: "Who?" drawn like a settled tag, or pushing the
    /// dates off the line instead of wrapping.
    @Test(arguments: [ColorScheme.light, .dark])
    func noteLineWho(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            NoteLineWhoStates(), named: "note-line-who-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Split into lines (board "Split into lines", Tim's OK 2026-12-21): a quiet button under the paragraph's chips.
    /// Break: the button drawn loud like a main action, or placed among the chips. The toast after the split is the
    /// existing ink `Toast` with Undo, left out: its Undo ring runs down from when it appears, so a picture of it would
    /// depend on timing.
    @Test func noteLineSplit() async throws {
        try await assertSnapshot(NoteLineWhoStates(offersSplit: true), named: "note-line-split", .light)
    }

    /// A line Nudge won't use (picture "Your notes are the truth", approved 2026-12-23), on a note's page and in the
    /// list: lighter words, and under them a crossed-out eye with "Nudge won't use this". Break: the words as dark as
    /// the lines beside them, a line through them, the mark off their left edge, or no eye.
    @Test(arguments: [ColorScheme.light, .dark])
    func wontUseMark(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            WontUseMarkStates(), named: "wont-use-mark-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The marked line at the largest text size. Break: the mark's words cut short, or the eye left tiny beside them.
    @Test func wontUseMarkLargestText() async throws {
        try await assertSnapshot(
            WontUseMarkStates(markedOnly: true), named: "wont-use-mark-largest-text", .light, typeSize: .accessibility5)
    }

    /// The line under a tab's title with no connection (specs/020-offline; picture approved 2026-12-29), on Today's sky
    /// and on the other tabs. Break: the line off the menu's left edge, beside the title instead of under it, or as
    /// dark on the soft page as on the sky.
    @Test(arguments: [ColorScheme.light, .dark])
    func offlineLine(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            OfflineLineStates(), named: "offline-line-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The same at the largest text size. Break: the words cut short instead of going on to a second line.
    @Test func offlineLineLargestText() async throws {
        try await assertSnapshot(
            PageHeaderBar(
                title: "Notes", collapse: 0, offline: "Can't reach Nudge · 2 changes will save later", onMenu: {}),
            named: "offline-line-largest-text", .light, typeSize: .accessibility5)
    }

    /// Who a new promise is for (`specs/014-quick-promise`, board frames 2 to 4): Me ringed, Me picked, two friends
    /// picked. Break: the ring or the check lost, Me not first, or the names under the faces gone.
    @Test(arguments: [ColorScheme.light, .dark])
    func facePicker(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FacePickerStates(scrolls: false), named: "face-picker-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Everyone on a promise (Tim, 2026-12-21; board "Exploring · everyone on the promise"): one friend with the ↻
    /// badge, three, Just you, and Remove's menu over Priya. Break: the badge or a name lost, the row growing taller
    /// with more faces, or the menu leaving its face or losing its red. The menu's glass isn't drawn off screen.
    @Test(arguments: [ColorScheme.light, .dark])
    func faceRow(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(FaceRowStates(.rows), named: "face-row-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Five friends, the most: Add faded and a long name cut. Break: Add not fading at 5, or a long name running into
    /// the next.
    @Test(arguments: [ColorScheme.light, .dark])
    func faceRowFull(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FaceRowStates(.full), named: "face-row-full-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Your closest four, then More (Tim, 2026-12-23; board "Exploring · everyone on a promise", phone 3): 41 friends,
    /// two with a long name, and four. Break: a fifth face, a wrong count, More showing with four friends, two faces
    /// spreading over the whole row, or a long name running into the next.
    @Test(arguments: [ColorScheme.light, .dark])
    func closestFaces(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ClosestFacesStates(.four), named: "closest-faces-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The same row with five faces, as Notes search shows it (board "Exploring · mention a friend with @", phones 7 and
    /// 8): two picked, five friends in all, and the narrowest phone. Break: only one ring at a time, a picked name not
    /// bold, More showing with five friends, or the row wider than a 320 pt phone.
    @Test(arguments: [ColorScheme.light, .dark])
    func closestFacesPicked(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ClosestFacesStates(.five), named: "closest-faces-picked-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The friend list on @ (Tim, 2026-12-23; board "Exploring · mention a friend with @", phones 1, 2, 5 and 10): 42
    /// friends and 5, then one, two Sams and a long name, then the narrowest phone with little room. Break: no cut row to
    /// show it scrolls, a tray taller than its friends or than its room, a Sam without his last name, or a long name
    /// wrapping or running off the row.
    @Test(arguments: [ColorScheme.light, .dark])
    func mentionList(_ scheme: ColorScheme) async throws {
        let mode = scheme == .dark ? "dark" : "light"
        try await assertSnapshot(MentionListStates(.many, scrolls: false), named: "mention-list-many-\(mode)", scheme)
        try await assertSnapshot(MentionListStates(.few, scrolls: false), named: "mention-list-few-\(mode)", scheme)
        try await assertSnapshot(MentionListStates(.small, scrolls: false), named: "mention-list-small-\(mode)", scheme)
    }

    /// The same list at the largest text size. Break: a name cut off at its top or bottom, two Sams that look the same, or
    /// no cut row.
    @Test func mentionListLargestText() async throws {
        try await assertSnapshot(
            MentionListStates(.few, scrolls: false), named: "mention-list-few-largest", .light,
            typeSize: .accessibility5)
        try await assertSnapshot(
            MentionListStates(.small, scrolls: false), named: "mention-list-small-largest", .light,
            typeSize: .accessibility5)
    }

    /// "Who else?" over a promise's rows (Tim, 2026-12-23; board "Exploring · everyone on a promise", phone 3), at their
    /// height: many friends, two, five on it already, and nobody left. Break: the card taller than the rows it covers,
    /// Done lost, or the faces not faded at five.
    @Test(arguments: [ColorScheme.light, .dark])
    func whoElseCard(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            WhoElseCardStates(), named: "who-else-card-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The friend list's rows (Tim, 2026-12-23; board "Exploring · everyone on a promise", phone 4): ticked, not ticked
    /// with a long name, and two that can't change. Break: a row drawing its own box again, the tick lost, or a long
    /// name pushing it off the row.
    @Test(arguments: [ColorScheme.light, .dark])
    func friendPickRow(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FriendPickRowStates(), named: "friend-pick-row-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A new promise's day and time picks on the keyboard's edge (`specs/014-quick-promise`, board frame 6): who's on
    /// each day, the lit one maroon. Break: the faces or the "+2" lost, or the lit chip not maroon.
    @Test(arguments: [ColorScheme.light, .dark])
    func quickPicks(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            QuickPicksStates(scrolls: false), named: "quick-picks-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A new promise's Day and Time while the keyboard walks them (`specs/014-quick-promise`, board frame 6). Break:
    /// the maroon edge lost, or what Return takes missing from the right.
    @Test(arguments: [ColorScheme.light, .dark])
    func typedFieldRow(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            TypedFieldRowStates(fields: false), named: "typed-field-row-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Welcome back and Anything to remember (frames `Show up · C · welcome back` and `Sheet/welcome-back · anything to
    /// remember`). Break: "We talked" losing its maroon or its place as the one main button, the two answers that save
    /// nothing turning maroon or stacking, the face leaving the question, or the green "You talked with Noah" going.
    @Test(arguments: [ColorScheme.light, .dark])
    func welcomeBack(_ scheme: ColorScheme) async throws {
        let mode = scheme == .dark ? "dark" : "light"
        try await assertSnapshot(WelcomeBackStates(only: .question), named: "welcome-back-\(mode)", scheme)
        try await assertSnapshot(WelcomeBackStates(only: .remember), named: "remember-\(mode)", scheme)
    }

    /// The chat's lines (frames `Tell/review` and `Tell/sent`; spec 010, items 5 and 11): your words in navy on the
    /// right, Nudge's on the left beside its mark with the AI tag, the change line with Undo, the suggestion chips and
    /// the cooking dots, and Nudge's line with the app's "Add a time?" after it (spec 010, "Changing a card by hand").
    /// Break: your words moving left or losing the navy, Nudge's line losing its white bubble or its mark, the chips
    /// stopping wrapping, or the offer leaving the line. (Small changes, like Undo's colour, are under the 0.1% the
    /// check allows.)
    @Test(arguments: [ColorScheme.light, .dark])
    func chatLines(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(ChatLinesStates(), named: "chat-lines-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A reply's light formatting (spec 010, "How replies look"): paragraphs, a list whose bold leads sit on their own
    /// lines, a mark it doesn't use shown as written, and the reply halfway typed out with the rest keeping its place.
    /// Break: "**" or "- " showing, a bold lead joining the words under it, or the unseen words taking no room.
    @Test(arguments: [ColorScheme.light, .dark])
    func replyText(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(ReplyTextStates(), named: "reply-text-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Nudge's replies (spec 010, "The chat feels like an agent"; board frames 2 and 3): plain text across the sheet with
    /// a short list whose bold leads sit on their own lines, "Looked at your notes about Noah" above, the AI tag, Copy
    /// and Retry under it; your long message in its soft bubble; a reply being typed out with "Checked your Saturday"
    /// open. Break: the reply back in a bubble or beside a mark, the list marks showing as "**" or "-", the unseen
    /// words of a typed-out reply showing or taking no room, or Copy and Retry showing before the words are done.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatReplies(_ scheme: ColorScheme) async throws {
        let mode = scheme == .dark ? "dark" : "light"
        try await assertSnapshot(ChatReplyStates([.reply]), named: "chat-replies-\(mode)", scheme)
        try await assertSnapshot(ChatReplyStates([.typing]), named: "chat-replies-typing-\(mode)", scheme)
    }

    /// The chat's history and its light open (spec 010, "History", "The light open"; board frames 1 and 4): Earlier, a
    /// day divider, older cards shrunk to one line (promised in maroon, not saved quiet, a long one's words cut, its day and time whole),
    /// today's divider with the line that Nudge starts fresh, and the suggestions in one row. Break: a one-line card
    /// growing to two lines or losing its day and time, "Not saved" in maroon, the fresh line under every divider, or the suggestions wrapping.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatHistory(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatHistoryStates(), named: "chat-history-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The chat's page (Tim, 2026-12-23: "nudge chat should be a hazy glass"): what's under it (maroon here) showing
    /// through a thin white in light and a thin near-black in dark, with a bright edge, and Nudge's words in ink and a
    /// change line in ink soft on it. The blur isn't in the picture: only a phone draws it. Break: the chat back on a
    /// solid page, or the white or the black gone, so words are hard to read.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatPage(_ scheme: ColorScheme) async throws {
        let lines = VStack(alignment: .leading, spacing: NudgeSpace.m) {
            Text("Here's a plan for Noah.").foregroundStyle(NudgeColor.ink)
            Text("Moved to Sunday · Undo").foregroundStyle(NudgeColor.inkSoft)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(NudgeSpace.l)
        let shape = UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34)
        try await assertSnapshot(
            lines.frame(height: 200).background { NudgeChatPage(shape: shape) }
                .background(NudgeColor.maroon),
            named: scheme == .dark ? "chat-page-dark" : "chat-page", scheme)
    }

    /// The chat's promise cards (frames `Tell/review`, `Tell/one-thing`; spec 010, items 1 and 5, and "Changing a card by
    /// hand"): one with everything filled and its day lit after a change; one with no time or details, its words being
    /// changed. Break: the AI tag leaving a card, a needed part losing
    /// "Needed", an empty time or details row leaving the card (it would change size), "Add a time" in strong ink, long
    /// words or pings wrapping to a second line, a Change link on Remind me (the chat can't change it), or the part
    /// being changed losing its pink.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatCards(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatCardsStates([.promises]), named: "chat-cards-\(scheme == .dark ? "dark" : "light")", scheme)
        try await assertSnapshot(
            ChatCardsStates([.long]), named: "chat-cards-long-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A promise card waiting on its day while the day is picked (spec 010, item 6, and "Changing a card by hand"), and
    /// the chat's note card (frame `Tell/news · note and reminder`): a note line with who it's tagged. Break: the
    /// waiting day losing "Needed" or its pink, a card with nothing picked losing its quiet "No reminder" line (the card would
    /// change size when one is), or the note losing "Goes in today's note".
    @Test(arguments: [ColorScheme.light, .dark])
    func chatNoteCards(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatCardsStates([.notes]), named: "chat-note-cards-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A promise card at a large accessibility text size, where no words are cut (spec 010, "Changing a card by hand"): the
    /// heading and the words wrap, and a link that doesn't fit beside its row's words goes under them. Break: any "…", a
    /// word broken in two, or an icon over its row's words.
    @Test func chatCardLargestText() async throws {
        let card = ChatCard(eyebrow: "New promise · Noah") {
            ChatPromiseFields(
                what: "Dinner with Noah at Lucia's", details: "Bring the Lisbon photos", who: "Noah", day: nil,
                time: .time("7 PM"), countsAs: .meetUp,
                reminder: ReminderLine("Reminds you at 6 PM", isOn: true, canChange: false), guessed: [.time]
            ) { _ in }
        } footer: {
            NudgeButton("Promise it", systemImage: "checkmark") {}
        }
        try await assertSnapshot(card, named: "chat-card-largest-text", .light, typeSize: .accessibility3)
    }

    /// A promise card that repeats (`specs/016-repeats/spec.md`, rule 10): every Tuesday, then a repeat too long for its
    /// row while it's being changed. Break: "Repeats" cut short, the long one wrapping (the card would change size), the
    /// row leaving its place between the time and Counts as, or losing its pink.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatRepeatCards(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatCardsStates([.repeats]), named: "chat-repeat-cards-\(scheme == .dark ? "dark" : "light")", scheme)
        try await assertSnapshot(
            ChatCardsStates([.repeatsLong]), named: "chat-repeat-cards-long-\(scheme == .dark ? "dark" : "light")",
            scheme)
    }

    /// The same card while Nudge can't tell how often, then saved. Break: "Repeats?" without "Needed", or Change left on
    /// the saved row.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatRepeatCardsAfter(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatCardsStates([.repeatsAfter]), named: "chat-repeat-cards-after-\(scheme == .dark ? "dark" : "light")",
            scheme)
    }

    /// The row at the largest text. Break: any "…", or the link beside words it leaves no room for.
    @Test func chatRepeatsLargestText() async throws {
        let row = FieldGroup { ChatRepeatsRow("Every 2 weeks on Mon, Wed, Fri", editing: true) {} }
        try await assertSnapshot(row, named: "chat-repeats-largest-text", .light, typeSize: .accessibility5)
    }

    /// Talking with Nudge (talk first; board row "talk first, save when you're ready"): a reply with the days of the two
    /// notes it used beside the AI tag, then the offered card with Promise it and a quiet Not now. Break: Not now turning
    /// maroon, or the note days leaving the reply.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatTalk(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatTalkStates([.offer]), named: "chat-talk-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The offered card promised, and after Not now: a quiet "Not saved" with Promise it as a link, at the buttons'
    /// height. Break: the card changing height when its buttons change, or Promise it gone after Not now.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatTalkAfter(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatTalkStates([.after]), named: "chat-talk-after-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A guessed day and time (spec 010, "A guessed day or time"; board "Guessed day marker"): each in a white chip with
    /// a hairline and a "?", and the day's chip maroon while its tray is open; the card the same height as with a plain
    /// day. Break: the "?" lost, the chip changing the row's height, or the open chip not turning maroon.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatTalkGuess(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatTalkStates([.guess]), named: "chat-talk-guess-\(scheme == .dark ? "dark" : "light")", scheme)
        try await assertSnapshot(
            ChatTalkStates([.guessOpen]), named: "chat-talk-guess-open-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A card whose save didn't go through: why in the buttons' place, with Not now and Promise it as links beside it,
    /// for long words and short ones. Break: the words cut short, or either link gone.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatTalkProblem(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatTalkStates([.problem]), named: "chat-talk-problem-\(scheme == .dark ? "dark" : "light")", scheme)
        try await assertSnapshot(
            ChatTalkStates([.problemShort]), named: "chat-talk-problem-short-\(scheme == .dark ? "dark" : "light")",
            scheme)
    }

    /// A saved chat card (spec 010, item 1; board frame 11): it keeps its height, the button's row becomes "✓ Promised ·
    /// …", the Change links go and an empty part says "No time", "No reminder" or "No details"; and sent feedback as one
    /// line. Break:
    /// the saved card shrinking to one line again (everything under it would jump), the button still showing, or a
    /// Change link left on a saved card.
    @Test(arguments: [ColorScheme.light, .dark])
    func chatSavedCards(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatCardsStates([.saved]), named: "chat-saved-cards-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The listening bar (spec 010, "Speaking"): ✕, the waveform, the time and ✓; before any sound, at 0:42, and in the
    /// last 10 seconds. Break: words showing while you talk, ✓ losing its maroon, ✕ turning maroon, the time losing its
    /// "sec left", or the waveform's newest bar leaving the right. The glass isn't drawn off screen.
    @Test(arguments: [ColorScheme.light, .dark])
    func listeningBar(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ListeningBarStates(), named: "listening-bar-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The day picker folded to a week, as a chat card's day tray opens (spec 010, "Changing a card by hand"; board
    /// "Exploring · editing a chat card in place", the day tray): taller days with who's on each, three lines then
    /// "Show all 5", and a day with nothing on it. Break: the list going back to two lines, a quiet day hiding its line
    /// (the tray would jump), "Show month" leaving the week, or the days shrinking back to the month's height.
    @Test(arguments: [ColorScheme.light, .dark])
    func dayPickerWeek(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            DayPickerStates(onlyWeeks: true), named: "day-picker-week-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Ideas in the chat as a conversation (spec 010, item 7; board "Exploring · asking Nudge for ideas, as a
    /// conversation", approved by Tim 2026-12-20): "Who's it for?" with the friends' chips and Just me, three ideas as
    /// lines with their kinds' icons and the quick replies, and ideas for you with one ticked. Break: an idea drawn as a
    /// card, the icons or the tick turning blue, the tick going, the AI tag leaving the heading, or the quick replies
    /// wrapping (every set must end the same height).
    @Test(arguments: [ColorScheme.light, .dark])
    func chatIdeas(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ChatIdeasStates(scrolls: false), named: "chat-ideas-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Back to the newest in the chat (spec 010, "Back to the newest"; moved into the ＋ chips row 2026-12-20): hidden,
    /// shown, and with a count of 2, at the row's right end. Break: the hidden button still drawing or giving up its
    /// place (the chips would shift as it shows), the count going, the button leaving the row's end, or the chevron
    /// turning maroon or blue (it's a control: ink). The glass isn't drawn off screen.
    @Test(arguments: [ColorScheme.light, .dark])
    func latestPill(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            LatestPillStates(), named: "latest-pill-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The page growing out of the action bar's pill (spec 010, "Opening and closing"; Tim approved it 2026-12-20):
    /// starting, halfway, open, and halfway with Reduce Motion. Break: the page no longer starting from the pill's
    /// rounded shape, not reaching the whole page when open, the dim under it gone, or Reduce Motion growing it instead
    /// of fading the whole page.
    @Test(arguments: [ColorScheme.light, .dark])
    func growingPage(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            GrowingPageStates(), named: "growing-page-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The box as a chat card's editor, and the bar on a picker tray (spec 010, "Changing a card by hand"; board frames
    /// 1 to 3 and 7): the pink bar with the pencil, what's changing and ×, the maroon edge, and ✓ (faded with nothing
    /// typed). Break: the bar losing its pink or its line, the edge losing its maroon, ✓ turning back into the mic or
    /// send, or ✓ staying bright with nothing to keep. The words themselves are a text field, which isn't drawn off
    /// screen: they're in the PR's simulator screenshot.
    @Test(arguments: [ColorScheme.light, .dark])
    func editBar(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(EditBarStates(), named: "edit-bar-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The trays that pick a chat card's day, time and who (spec 010, "Changing a card by hand"; board frames 7 to 9):
    /// the bar with × and ✓ over the picker, the maroon edge with rounded top corners, at least the keyboard's height.
    /// Break: ✓ leaving the bar, the edge losing its maroon, the tray shrinking below the keyboard's height (the chat
    /// would move), or "Remove the time", the faces' line or "Remove the name" going. The time wheel is iOS's own,
    /// which isn't drawn off screen: it's in the PR's simulator screenshot.
    @Test(arguments: [ColorScheme.light, .dark])
    func pickerTray(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            PickerTrayStates(withDay: false), named: "picker-tray-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Who is "he"? (spec 015, "Who?" with no guess; drawing "Tray", approved 2026-12-26): nothing picked, Noah picked,
    /// Not a friend picked. Break: Not a friend not first, on one line or cut short, its x lost, or the ring and check
    /// missing from the pick.
    @Test(arguments: [ColorScheme.light, .dark])
    func whoNoGuess(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            WhoNoGuessStates(scrolls: false), named: "who-no-guess-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: "Not a friend" cut short or broken inside a word at the largest text size, or the title losing its "he".
    @Test func whoNoGuessLargestText() async throws {
        try await assertSnapshot(
            WhoNoGuessStates(scrolls: false, names: ["Noah"]), named: "who-no-guess-largest-text", .light,
            typeSize: .accessibility5)
    }

    /// Nudge's crisis screen (spec 010, decision 5): the spec's words with 988 and 911 in bold, and one quiet Close.
    /// Break: a word of the spec's lines changing, the numbers losing their bold, or Close turning maroon or gaining a
    /// second button. The consent sheet is Nudge's glass sheet, which isn't drawn off screen: it's in the PR's screenshot.
    @Test(arguments: [ColorScheme.light, .dark])
    func crisisScreen(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            CrisisScreen {}.frame(height: 600), named: "crisis-screen-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The reminder card (spec F11a, frame `Sheet/new-reminder · for a friend`): a friend with WHEN IT HAPPENS, two
    /// pings, Just me, No day yet, and the sheet's and the chat's footers; and at the largest text size, where its rows
    /// must wrap rather than cut. Break: "Change" or "+ Add another time" turning maroon, No day yet offering another
    /// time, a friend's face or its × missing, the chat's footer showing Cancel, or
    /// "Change" on a day that can't be.
    /// In parts, so each picture stays under the 200 KB image limit.
    @Test(
        arguments: [ColorScheme.light, .dark],
        [ReminderCardStates.Part.friend, .twoPings, .howEarly, .nobody, .dayStays])
    func reminderCard(_ scheme: ColorScheme, _ part: ReminderCardStates.Part) async throws {
        try await assertSnapshot(
            ReminderCardStates(part), named: "reminder-card-\(part)-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Picking who it's about (spec 012, "Who a reminder is about"): "About Sam", a long name, "Sam?", and the empty
    /// tag spot with Details closed and open. Break: "About" lost or cut by a long name, "Sam?" looking settled, or no
    /// empty spot beside a reminder about nobody.
    @Test(arguments: [ColorScheme.light, .dark])
    func reminderCardAbout(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ReminderCardStates(.about), named: "reminder-card-about-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    @Test(arguments: [ReminderCardStates.Part.twoPings, .howEarly])
    func reminderCardLargestText(_ part: ReminderCardStates.Part) async throws {
        try await assertSnapshot(
            ReminderCardStates(part), named: "reminder-card-largest-text-\(part)", .light, typeSize: .accessibility3)
    }

    /// Repeats on a reminder's card and a promise's (`specs/016-repeats/spec.md`, rule 1; the board's frames 1, 2, 7 and
    /// 9), then at the largest text. Break: a long value pushing "Repeats" or the history onto another line, the open
    /// row losing its wash, or the row leaving its place, last on a reminder and above Counts as on a promise.
    @Test(arguments: [ColorScheme.light, .dark], RepeatsRowStates.Part.allCases)
    func repeatsRow(_ scheme: ColorScheme, _ part: RepeatsRowStates.Part) async throws {
        try await assertSnapshot(
            RepeatsRowStates([part]), named: "repeats-row-\(part)-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    // The rows by themselves: with the rest of the card the picture is over 200 KB.
    @Test func repeatsRowLargestText() async throws {
        let long = "Every 2 weeks on Mon, Wed, Fri"
        try await assertSnapshot(
            FieldGroup {
                RepeatsRow(RepeatsLine(value: "Every Tue"))
                RepeatsRow(RepeatsLine(value: long, lit: true))
                RepeatsRow(RepeatsLine(value: long, history: "Kept 9 of the last 12"))
            }, named: "repeats-row-largest-text", .light, typeSize: .accessibility3)
    }

    /// The "How it repeats" tray (`specs/016-repeats/spec.md`, rule 1; the board's frames 2 to 4): Never, every day,
    /// Custom's days, and when it ends; then at the largest text. Break: a picked choice or day losing its maroon, Never
    /// showing an Ends row, the week starting on Sunday, or a page cut short at large text.
    @Test(arguments: [ColorScheme.light, .dark], RepeatPickerStates.Part.allCases)
    func repeatPicker(_ scheme: ColorScheme, _ part: RepeatPickerStates.Part) async throws {
        try await assertSnapshot(
            RepeatPickerStates([part]), named: "repeat-picker-\(part)-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    @Test(arguments: [RepeatPickerStates.Part.everyDay, .custom])
    func repeatPickerLargestText(_ part: RepeatPickerStates.Part) async throws {
        try await assertSnapshot(
            RepeatPickerStates([part]), named: "repeat-picker-largest-text-\(part)", .light, typeSize: .accessibility3)
    }

    /// When a repeat ends (`specs/016-repeats/spec.md`, rule 1; the board's frame 4), then at the largest text. Break:
    /// the picked day or Never losing its maroon, days before the first one looking open to a tap, or a month of six
    /// weeks taller than one of five, so the tray jumps.
    @Test(arguments: [ColorScheme.light, .dark])
    func endsCalendar(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            EndsCalendarStates(), named: "ends-calendar-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    @Test func endsCalendarLargestText() async throws {
        try await assertSnapshot(
            EndsCalendarStates(), named: "ends-calendar-largest-text", .light, typeSize: .accessibility3)
    }

    /// The tray's "Day and pings" (spec 012, "The due day tray"; board "Day and pings"): its days as tiles with
    /// More…, No day yet beside DUE, and the card's ping rows. Break: today's tile losing "Today", the picked day or No
    /// day yet losing its fill, "Add a ping" going with no ping, or No day yet keeping its pings. On one date of a
    /// repeat (specs/016-repeats), a day another of its dates is on is faded, and there is no No day yet.
    @Test(arguments: [ColorScheme.light, .dark], [ReminderDueFieldsStates.Part.pings, .none, .repeating])
    func reminderDueFields(_ scheme: ColorScheme, _ part: ReminderDueFieldsStates.Part) async throws {
        try await assertSnapshot(
            ReminderDueFieldsStates(part), named: "reminder-due-fields-\(part)-\(scheme == .dark ? "dark" : "light")",
            scheme)
    }

    /// Today's reminders tray and its rows (spec F11a; frame "ReminderTray · open"): a friend's face, Just me with none,
    /// "Sun" for another day, a ticked row, both "Still need it?" steps, and the empty tray with notifications off.
    /// Break: Just me getting a face, a late row losing New day, Done or Delete, New day losing a choice, or the +
    /// losing its maroon. In parts, so each picture stays under the 200 KB image limit.
    @Test(arguments: [ColorScheme.light, .dark], [ReminderTrayStates.Part.rows, .others])
    func reminderTray(_ scheme: ColorScheme, _ part: ReminderTrayStates.Part) async throws {
        try await assertSnapshot(
            ReminderTrayStates(part), named: "reminder-tray-\(part)-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Rows that repeat (specs/016-repeats, rule 1; the board's picture 5): how often, after the repeat icon, last on
    /// the quiet line. Break: how often lost, or pushing out the pencil or the note mark on a long line, a name cut
    /// before it, or the ping staying light while its tray is open.
    @Test(arguments: [ColorScheme.light, .dark])
    func reminderRowsThatRepeat(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ReminderTrayStates(.repeating), named: "reminder-rows-repeating-\(scheme == .dark ? "dark" : "light")",
            scheme)
    }

    /// Each part on a line of its own when they don't fit beside each other. Break: how often cut to nothing.
    @Test func reminderRowsThatRepeatLargestText() async throws {
        let row = ReminderRow(
            what: "Water the plants on the balcony", due: nil, ping: "Pings 6:30 PM", who: "Mom",
            repeats: "Every 2 weeks on Mon, Wed, Fri", person: .mom, tick: {}, open: { _ in })
        try await assertSnapshot(
            row, named: "reminder-rows-repeating-largest-text", .light, typeSize: .accessibility3)
    }

    /// The late row alone, small enough that one word's colour shows (CLAUDE.md: setting aside is quiet, links ink
    /// soft). Break: Delete turning red or maroon, or New day and Done losing their ink soft.
    @Test func reminderRowStillNeedIt() async throws {
        try await assertSnapshot(ReminderTrayStates(.lateRow), named: "reminder-row-still-need-it", .light)
    }

    /// A late row at large text, as wide as on an iPhone 18 Pro: its ping wraps under the due day. Break: the ping losing
    /// its time ("Pinged Nov 13…"), or a gap over "Still need it?".
    @Test func reminderRowLateLargeText() async throws {
        let row = ReminderRow(
            what: "Send Sam the photos", due: "Was for Nov 13", ping: "Pinged Nov 13 5 PM", who: "Sam", person: .sam,
            late: ReminderRow.Late(days: 41, newDay: { _ in }, delete: {}), tick: {}, open: { _ in })
        try await assertSnapshot(
            row.frame(width: 338), named: "reminder-row-late-large-text", .light, typeSize: .accessibility2)
    }

    /// Reminders in Coming up (spec 012, point 6 and decision 5; frame `ComingUp/reminders · month open`, redrawn):
    /// No day yet shut and open, rows with a face or Just me's bell, the next ping or none, beside a promise. Break: a
    /// reminder row drawn as heavy as a promise's white card, the next ping or its bell lost, Just me getting a face,
    /// or No day yet losing its count or its titles.
    /// In parts, so each picture stays under the 200 KB image limit.
    @Test(arguments: [ColorScheme.light, .dark], [ComingUpRemindersStates.Part.noDayYet, .days])
    func comingUpReminders(_ scheme: ColorScheme, _ part: ComingUpRemindersStates.Part) async throws {
        try await assertSnapshot(
            ComingUpRemindersStates(part),
            named: "coming-up-reminders-\(part)-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// What repeats in Coming up (spec 016, rule 9; board "Exploring · repeats and new day, no date strips",
    /// frame 12): the Repeating card shut and open, long words with several friends and no time, and days with the
    /// repeat icon. Break: "For Mom · Every Sun" cut though it fits, when it's next cut or on another line, how often
    /// cut from "With Priya +2 · Every month on the 22nd", or the icon lost or moved from the left of the stamp or bell.
    @Test(arguments: [ColorScheme.light, .dark], [RepeatingStates.Part.card, .long, .days])
    func repeating(_ scheme: ColorScheme, _ part: RepeatingStates.Part) async throws {
        try await assertSnapshot(
            RepeatingStates(part), named: "repeating-\(part)-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// With larger text, when it's next goes under the words, and how often is never cut. Break: it stays beside them
    /// and squeezes them, or the line under what ends in "…".
    @Test func repeatingLargerText() async throws {
        try await assertSnapshot(
            RepeatingStates(.card), named: "repeating-larger-text", .light, typeSize: .xxxLarge)
    }

    /// The same at the largest text, and a day's rows, where the repeat icon goes over the bell and the stamp. Break:
    /// the icon beside them, squeezing the words to a few letters.
    @Test func repeatingLargestText() async throws {
        let card = RepeatingCard(count: 2, isOpen: true) {
        } rows: {
            RepeatRow(
                what: "Take vitamins", detail: "Just me · Every day", next: "Next: tomorrow", time: "9 AM", people: [])
            RepeatRow(
                what: "Gym", detail: "With Priya · Every Tue", next: "Next: Tue, Dec 29", time: "6 PM",
                people: [.priya])
        }
        try await assertSnapshot(card, named: "repeating-largest-text", .light, typeSize: .accessibility5)
        let days = VStack(spacing: NudgeSpace.s) {
            ReminderAheadRow(
                what: "Take vitamins", detail: "Just me", nextPing: "9 AM", person: nil, repeats: "Every day")
            PromiseRow(title: "Gym with Priya", detail: "Meet up · 6 PM", people: [.priya], repeats: "Every Tue")
        }
        try await assertSnapshot(days, named: "repeating-days-largest-text", .light, typeSize: .accessibility5)
    }

    /// A promise's bell (spec F11, Q33; no frame): the bubble's small line with it and without. Break: the bell
    /// going from a promise with Remind me on, showing with it off, or taking the line's place.
    @Test func promiseBell() async throws {
        try await assertSnapshot(RemindMeStates(.bell), named: "remind-me-bell", .light)
    }

    /// A promise card's Remind me row (spec F4, Q33; frame `Sheet/regular · remind me`), with the switch drawn (the
    /// renderer can't draw iOS's). Break: the pings showing while it's off; the pills losing their maroon; "+ Add
    /// another time" turning maroon; "Notifications are off" going.
    /// Settings › Notifications' rows (board "Settings/notifications", Tim 2026-12-20): a switch with a time; off, the
    /// row keeps its size; dimmed while iOS blocks notifications. Break: the row growing or shrinking when switched off,
    /// the switch losing its maroon, or the dimmed rows looking like the others. The time picker is UIKit, not drawn.
    @Test(arguments: [ColorScheme.light, .dark])
    func settingsSwitchRow(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            SettingsSwitchStates().toggleStyle(DrawnSwitch()),
            named: "settings-switch-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func remindMeRow(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            RemindMeStates(.rows).toggleStyle(DrawnSwitch()), named: "remind-me-\(scheme == .dark ? "dark" : "light")",
            scheme)
    }

    /// A promise's Time of day (specs/012-reminders, point 7; Tim's drawing, 2026-12-26), then at the largest text.
    /// Break: the picked choice losing its maroon edge, Change showing with nothing picked, a passed part looking like
    /// the others, "Notifications are off" going, or a choice's words cut at large text.
    @Test(arguments: [ColorScheme.light, .dark], TimeOfDayStates.Part.allCases)
    func timeOfDay(_ scheme: ColorScheme, _ part: TimeOfDayStates.Part) async throws {
        try await assertSnapshot(
            TimeOfDayStates([part]), named: "time-of-day-\(part)-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    @Test func timeOfDayLargestText() async throws {
        try await assertSnapshot(
            TimeOfDayRow(
                picked: .part(.evening), passed: [.morning],
                reminder: ReminderLine("Reminds you Wed, Dec 30 at 9 AM, and at 5 PM on the day", isOn: true),
                pick: { _ in }, pickTime: {}, change: {}), named: "time-of-day-largest-text", .light,
            typeSize: .accessibility3)
    }

    /// Nudge's mark (spec 010, "How it looks and sounds"), stopped at set moments: at rest at 18, 28 and 64; cooking as a
    /// bubble rises, wobbles and pops; a tap's pop; Reduce Motion's fade. Break: the small bubble leaving its place on
    /// the big one's top right, cooking showing nothing rising, a pop with no rainbow droplets, or Reduce Motion
    /// still moving a bubble.
    @Test func nudgeMark() async throws {
        try await assertSnapshot(NudgeMarkStills(), named: "nudge-mark", .light)
    }

    /// The buttons of the questions about something that repeats (spec 016, rules 7 and 8; board "Exploring · repeats and
    /// new day, no date strips", frames 8, 10 and 11): a choice between two, one with long words, and Stop repeating
    /// over Keep it. Break: a choice losing its second line or its centring, long words cut or reaching the edge, or
    /// Stop repeating turning maroon or red. The sheets themselves are in the PR's simulator screenshots.
    @Test(arguments: [ColorScheme.light, .dark])
    func repeatQuestions(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            RepeatQuestionStates(), named: "repeat-questions-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    @Test func repeatQuestionsLargestText() async throws {
        try await assertSnapshot(
            RepeatQuestionButtons(question: .longMove), named: "repeat-questions-largest-text", .light,
            typeSize: .accessibility5)
    }

    /// Back on a page inside a sheet (the Day page, 2026-12-16): "‹ Basketball with Sam" where the eyebrow goes.
    /// Break: Back taking more than the eyebrow's height (the title moving down), wrapping to two lines, or turning
    /// maroon or blue instead of ink soft.
    @Test(arguments: [ColorScheme.light, .dark])
    func sheetBack(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(SheetBackStates(), named: "sheet-back-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The streak and stars page (board "Star page"; Tim, 2026-12-23) with each tile picked and with no streak, and the
    /// month with a missed day open (frame `Sheet/streak · missed day`), the flame held still (it moves). Break: the
    /// two tiles not the same size, the picked one not navy (plum in dark), the list of stars ending above or below the
    /// streak's last row, a flame in colour at 0; or the missed day's card hanging over the days or past the month's
    /// edge again, a reason dropped or run into the one before, or the open day losing its ink.
    @Test(
        arguments: [ColorScheme.light, .dark],
        [StreakSheetStates.Part.streak, .stars, .noStreak, .threeReasons])
    func streakSheet(_ scheme: ColorScheme, _ part: StreakSheetStates.Part) async throws {
        try await assertSnapshot(
            StreakSheetStates(part).environment(\.tabShown, false),
            named: "streak-sheet-\(part)-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The month and the tiles at the largest text size: the days stop growing at xxLarge so seven fit across, the
    /// card wraps, and the tiles stack. Break: anything cut off or drawn over something else. (The rule only wraps; the
    /// whole sheet at this size is over the 200 KB picture limit.)
    @Test func streakSheetLargestText() async throws {
        try await assertSnapshot(
            StreakSheetStates(.monthAndTiles), named: "streak-sheet-largest-text", .light, typeSize: .accessibility5)
    }

    /// After the check-in (specs/008-stars-streak, "Finishing the check-in"; frames `UpNext/check-in cleared · still`,
    /// `· pip down`, `· pips up and down`, `UpNext/missed day`, `· flame`): the dark chip with the flame and 42, the
    /// missed chip, the pip chip up, down, both and two down, and the streak glowing in its pill. Break: the arrow or
    /// count losing green or red, the pips taking that colour, the rows' columns drifting apart, a lost pip filled
    /// instead of an outline, down coming before up, or the glow lost.
    @Test(arguments: [ColorScheme.light, .dark])
    func finishChips(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FinishChipsStates(sky: false).environment(\.tabShown, false),
            named: "finish-chips-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The streak and the stars in one pill (specs/008-stars-streak, item 7; Tim, 2026-12-23): no streak, 1, 41, 100
    /// with the week near its limit ("770 / 800"), 365 with "12.4k", and 42 glowing as the streak goes up. Break: a
    /// flame or a "0" with no streak, a flame in the wrong colour, the limit as dark as the week's stars, a number
    /// squeezed or wrapped, or the glow lost. The glass isn't drawn off screen, only its hairline.
    @Test(arguments: [ColorScheme.light, .dark])
    func streakPill(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            StreakPillStates().environment(\.tabShown, false),
            named: "streak-pill-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    // Break: a picture with the flame or the star in it passing or failing by the moment it was drawn (seen on CI,
    // 2026-12-23).
    @Test(arguments: ["star", "flame"])
    func theArtLooksTheSameWheneverItIsDrawn(_ art: String) async throws {
        let view = art == "star" ? AnyView(GlowingStar()) : AnyView(StreakFlame(days: 41))
        let first = try #require(try await Self.draw(view))
        try await Task.sleep(for: .seconds(1))
        let second = try #require(try await Self.draw(view))
        #expect(Self.difference(first, second) == 0)
    }

    // The milestone screen (frames `Moment/streak milestone · 1` to `· 3 · gold`, and the explore board's 7, 100 and
    // 365): gold's three steps, then orange, blue and violet filling the screen, each drawn small to keep its picture
    // under 200 KB. One look, the same in dark mode. Break: a colour's fill, words or flame changed, the old number
    // missing while it rolls, or the waving Nudge gone.
    @Test(arguments: [
        (30, StreakMilestone.Step.before), (30, .rolling), (30, .after), (7, .after), (100, .after), (365, .after),
    ])
    func streakMilestone(_ days: Int, _ step: StreakMilestone.Step) async throws {
        let small = 0.2
        try await assertSnapshot(
            StreakMilestone(days: days, dayName: "Monday", step: step).frame(width: 402, height: 874)
                .scaleEffect(small).frame(width: 402 * small, height: 874 * small).environment(\.tabShown, false),
            named: "streak-milestone-\(days)-\(step)", .light)
    }

    /// The all-clear moment's last picture, small (spec F3), as Reduce Motion shows it. Break: Nudge or the words
    /// missing or running into each other, or the light picture in dark mode.
    @Test(arguments: [ColorScheme.light, .dark])
    func allClearFilm(_ scheme: ColorScheme) async throws {
        let small = 0.2
        try await assertSnapshot(
            AllClearFilm(still: true).frame(width: 402, height: 874)
                .scaleEffect(small).frame(width: 402 * small, height: 874 * small).environment(\.tabShown, false),
            named: "all-clear-film-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// A pill over someone's own long words, and over a line of the app's own (Tim, 2026-12-24). Break: their words
    /// wrapping again, which makes the pill taller and moves its Undo down, or the app's own line cut, so it no longer
    /// says what to do.
    @Test(arguments: [ColorScheme.light, .dark])
    func toastOwnWords(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            ToastOwnWordsStates(), named: "toast-own-words-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    @Test func toastOwnWordsLargestText() async throws {
        try await assertSnapshot(
            ToastOwnWordsStates(), named: "toast-own-words-largest-text", .light, typeSize: .accessibility5)
    }

    /// The tips on Friends and Notes (specs/019-first-setup, "After the tour"). Break: the panel over the thing it
    /// lights up, or its point aimed beside it.
    @Test(arguments: [ColorScheme.light, .dark])
    func tabTip(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            TabTipStates(), named: "tab-tip-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: a long name cut, or "Got it" pushed off the panel, once the text is as large as it goes.
    @Test func tabTipLargestText() async throws {
        try await assertSnapshot(
            TabTipStates(longName: true), named: "tab-tip-largest-text", .light, typeSize: .accessibility5)
    }

    /// Pills too narrow for one line, as in a page title's place: a done, Kept your word and Full week. Break: a line
    /// ending on the star with its "+80" alone on the next, or "Full week" losing its star to a line of its own.
    @Test(arguments: [ColorScheme.light, .dark])
    func toastStarKeepsItsNumber(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            VStack(spacing: NudgeSpace.m) {
                Toast("Met up with Sam", systemImage: CountsAs.meetUp.systemImage, stars: 80).frame(width: 190)
                Toast("Kept your word", stars: 40, style: .gold).frame(width: 160)
                Toast("Full week", star: true, style: .gold).frame(width: 100)
            }
            .frame(maxWidth: .infinity),
            named: "toast-star-keeps-its-number-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Seconds a picture may take to render. A normal one takes under 2.
    private static let renderLimit = 60

    /// Tim, 2026-12-22: a swiped row is "cut off cleanly", one piece. The green and the white on it are the same in light
    /// and dark, so the whole row is. Break: a mark on it keeping its own grey (the pencil and the note mark did, too
    /// small for the tray's own picture to notice), which is a different grey in each.
    @Test func everythingOnASwipedRowTurnsWhite() async throws {
        let row = ReminderRow(
            what: "Gym", due: "For today", ping: "Pings 7 PM", who: "Sam", person: nil, tick: {}, peek: {},
            open: { _ in }, swiping: .init(fill: NudgeMotion.Swipe.fill, flips: true)
        )
        .frame(width: 354).environment(\.dynamicTypeSize, .large)
        let light = try #require(try await Self.draw(row.environment(\.colorScheme, .light)))
        let dark = try #require(try await Self.draw(row.environment(\.colorScheme, .dark)))
        #expect(Self.difference(light, dark) == 0)
    }

    /// Renders `view` 354 points wide (the sheet's content on a 402-point iPhone) at 2x, on the sheet's background, at
    /// the default text size (or `typeSize`) whatever the simulator's is set to, once its layout has settled.
    /// Also used by the app's own snapshot tests (`MoveCostSnapshotTests`), which keep their pictures beside these.
    func assertSnapshot(
        _ view: some View, named name: String, _ scheme: ColorScheme, typeSize: DynamicTypeSize = .large,
        filePath: String = #filePath
    ) async throws {
        // `ImageRenderer.render` runs on the main thread and can't be cancelled, so a render that never finished would
        // freeze the whole test run. This stops the run after a minute and says which picture was stuck. (The freezes
        // seen on CI so far, `welcomeBack` and `reminderCard`, were the runner shutting the simulator down, not a
        // render: see "Remove the simulators the tests don't use" in .github/workflows/ci.yml.)
        // `@Sendable`, so it doesn't belong to the main actor: inside this `@MainActor` suite it otherwise did, and
        // running it here tripped Swift's "not on the main thread" check before it could say which picture it was.
        let limit = Self.renderLimit
        let stuck = DispatchWorkItem { @Sendable in
            fatalError("Snapshot \(name) didn't finish rendering within \(limit) seconds")
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(limit), execute: stuck)
        defer { stuck.cancel() }
        let drawn = try await Self.draw(
            view.frame(width: 354).padding(NudgeSheetSpace.side).background(NudgeColor.background)
                .environment(\.colorScheme, scheme).environment(\.dynamicTypeSize, typeSize))
        let image = try #require(drawn, "\(name) didn't render (the off-screen renderer gave no picture)")
        let url = URL(fileURLWithPath: filePath).deletingLastPathComponent()
            .appendingPathComponent("Snapshots/\(name).png")
        guard let approved = try? Data(contentsOf: url) else {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try image.write(to: url)
            Issue.record("Recorded \(name).png: look at it, then run again")
            return
        }
        let difference = Self.difference(image, approved)
        if difference.map({ $0 > 0.001 }) ?? true {
            let failed = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).png")
            try? image.write(to: failed)
            // In the test results too, so GitHub's run hands it over.
            Attachment.record(image, named: "\(name).png")
            let how = difference.map { "looks different (\($0 * 100)% of its pixels)" } ?? "changed size"
            Issue.record("\(name) \(how); the new picture: \(failed.path)")
        }
    }

    /// A view as a PNG at 2x, once its layout has settled; nil when the renderer gave no picture.
    private static func draw(_ view: some View) async throws -> Data? {
        // The flame and the star move with the clock: held at one moment, they look the same whenever they're drawn.
        let renderer = ImageRenderer(content: view.environment(\.artMoment, 0))
        // Drawn straight into a bitmap on the CPU. `uiImage` hands back a picture drawn later on the GPU, and on CI's
        // simulator that drawing can time out ("image provider timed out while waiting for phase 6"), leaving
        // `pngData()` nil: a CI hiccup, not the component.
        // Laid out at 2x too, so text and lines land on the same pixels as on the phone.
        renderer.scale = 2
        // A view that measures itself (the title keeps room for its buttons once it knows their width) settles a moment
        // after its first layout: drawn before that, it was sized for one and drawn as the other, so the picture
        // flickered between two heights.
        var size = CGSize.zero
        for _ in 0..<20 {
            var laidOut = CGSize.zero
            renderer.render { measured, _ in laidOut = measured }
            if laidOut == size { break }
            size = laidOut
            try await Task.sleep(for: .milliseconds(20))
        }
        var drawn: Data?
        renderer.render(rasterizationScale: 2) { size, draw in
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            // Whole points, as `uiImage` gave; and SwiftUI draws with y going up, a bitmap with y going down.
            let whole = CGSize(width: size.width.rounded(.down), height: size.height.rounded(.down))
            drawn = UIGraphicsImageRenderer(size: whole, format: format).pngData { bitmap in
                bitmap.cgContext.translateBy(x: 0, y: size.height)
                bitmap.cgContext.scaleBy(x: 1, y: -1)
                draw(bitmap.cgContext)
            }
        }
        return drawn
    }

    /// The share of pixels that differ by more than a hair (edge smoothing), or nil when the sizes differ.
    /// Rows and pixels with the same bytes are skipped: tests are built without optimisation, and working out the
    /// difference for every pixel took most of these tests' time.
    private static func difference(_ one: Data, _ other: Data) -> Double? {
        guard let a = pixels(one), let b = pixels(other), a.width == b.width, a.height == b.height else { return nil }
        let row = a.width * 4
        var differing = 0
        a.bytes.withUnsafeBytes { one in
            b.bytes.withUnsafeBytes { other in
                func same(_ start: Int, _ count: Int) -> Bool {
                    memcmp(one.baseAddress! + start, other.baseAddress! + start, count) == 0
                }
                for start in stride(from: 0, to: one.count, by: row) where !same(start, row) {
                    for pixel in stride(from: start, to: start + row, by: 4)
                    where !same(pixel, 4)
                        && (0..<4).contains(where: { abs(Int(one[pixel + $0]) - Int(other[pixel + $0])) > 8 })
                    {
                        differing += 1
                    }
                }
            }
        }
        return Double(differing) / Double(a.width * a.height)
    }

    /// A PNG's size and its pixels as RGBA bytes.
    private static func pixels(_ png: Data) -> (width: Int, height: Int, bytes: [UInt8])? {
        guard let image = UIImage(data: png)?.cgImage else { return nil }
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (width, height, bytes) : nil
    }
}

/// iOS's switch, drawn: the renderer leaves a blank box for the real one. Only the snapshots use it.
private struct DrawnSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            Capsule().fill(configuration.isOn ? NudgeColor.maroonFill : NudgeColor.line)
                .frame(width: 51, height: 31)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 27, height: 27).padding(2)
                }
        }
    }
}
