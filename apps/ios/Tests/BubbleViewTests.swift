import SwiftUI
import Testing
import UIKit

@testable import Nudge
@testable import NudgeUI

/// A bubble's note under the title shows at most 2 lines (`Bubble.subline`), so a long note never makes the bubble
/// bigger. Break: taking `.lineLimit(2)` off the note lets a third line grow the circle; `.lineLimit(1)` hides the
/// second line.
@MainActor
struct BubbleViewTests {
    private func size(note: String? = "Go", stars: Int = 20) -> CGSize {
        let bubble = Bubble(
            id: "b", kind: .promise, eyebrow: "Promise · 6 PM", title: "Basketball", subline: note, stars: stars,
            person: .init(name: "Sam"))
        return UIHostingController(rootView: BubbleView(bubble))
            .sizeThatFits(in: CGSize(width: 1000, height: 1000))
    }

    /// How big a title comes out when it's offered less room than one long word needs.
    private func title(_ text: String) -> CGSize {
        let words = WholeWords(text).font(NudgeFont.bubbleTitleStandard).dynamicTypeSize(.xLarge)
        return UIHostingController(rootView: words).sizeThatFits(in: CGSize(width: 90, height: 1000))
    }

    /// Spec F3: a word of up to 16 letters is never split. Break: a limit on how wide such a word may be.
    @Test func aWideWordStaysOnOneLine() {
        #expect(title("MISUNDERSTANDING").height == title("Go").height)
    }

    /// Spec F3: a longer word splits with a hyphen. Break: none for a word the phone finds no syllables in.
    @Test func aWordWithNoSyllablesStillSplitsWithAHyphen() {
        #expect(WholeWords.hyphenated("Yaaaaaaaaaaaaaaaaaaay Leo") == "Yaaaaaaa\u{AD}aaaaaaaa\u{AD}aaaay Leo")
        #expect(title("Yaaaaaaaaaaaaaaaaaaay").height > title("Go").height)
    }

    @Test func aNoteShowsAtMostTwoLines() {
        // Short lines, so a "…" never widens the bubble: only the number of lines shown changes its size.
        let oneLine = size(note: "Go")
        let twoLines = size(note: "Go\nNow")
        let threeLines = size(note: "Go\nNow\nLater")
        let fourLines = size(note: "Go\nNow\nLater\nAgain")
        #expect(twoLines.height > oneLine.height)
        #expect(threeLines == fourLines)
    }

    /// Text stops growing at xLarge, and so does the room for a name. Break: reading the name's room outside that cap
    /// lets a long name widen the circle at the accessibility sizes.
    @Test func aLongNameWidensNothingAtTheLargestText() {
        let bubble = Bubble(
            id: "b", kind: .promise, eyebrow: "Promise · 6 PM", title: "Basketball", stars: 20,
            person: .init(name: "Bartholomew-James Featherstonehaugh"))
        func size(_ text: DynamicTypeSize) -> CGSize {
            UIHostingController(rootView: BubbleView(bubble).environment(\.dynamicTypeSize, text))
                .sizeThatFits(in: CGSize(width: 1000, height: 1000))
        }
        #expect(size(.accessibility5) == size(.xLarge))
    }

    /// A bubble that would add nothing shows no number at all, never "★ 0" (Tim, 2026-12-15). Break: showing the star
    /// row whatever the number makes the zero bubble as tall as one with stars.
    @Test func noStarsShowsNoNumber() {
        #expect(size(stars: 0).height < size(stars: 20).height)
        #expect(size(stars: 10).height == size(stars: 20).height)
    }

    /// VoiceOver reads no number for it either. Break: "0 stars" read at the end.
    @Test func noStarsReadsNoNumber() async throws {
        let bubble = Bubble(
            id: "b", kind: .justInTime, eyebrow: "Nudge", title: "Ask how the offer went", stars: 0,
            person: .init(name: "Noah"))
        try await VoiceOver.onScreen(BubbleView(bubble)) { view in
            _ = try await VoiceOver.find("Noah, From Nudge, optional, Ask how the offer went", in: view)
        }
    }

    /// A promise Nudge is asking about fills in where it is: the same size before and after, whatever its words. Break:
    /// leaving out its hidden star row, or giving the "?" room in the line.
    @Test(arguments: ["Give it", "Give Sam the gift", "Give Sam the birthday jersey we both like"])
    func askingIsTheSizeItFillsInAt(title: String) {
        var bubble = Bubble(
            id: "b", kind: .promise, eyebrow: "Promise", title: title, stars: 80, person: .init(name: "Sam"))
        let fit = { (bubble: Bubble) in
            UIHostingController(rootView: BubbleView(bubble)).sizeThatFits(in: CGSize(width: 1000, height: 1000))
        }
        let promised = fit(bubble)
        bubble.asking = true
        #expect(fit(bubble) == promised)
    }

    /// The promise being asked about comes last, so the others keep their spots, and stays off a board with no spot
    /// free (a fifth bubble would move them all to the strip). Break: adding it first, or to a board of four.
    @Test(arguments: [0, 1, 3, 4]) func theAskedPromiseTakesOnlyAFreeSpot(open: Int) {
        let item = { (id: String) in
            TodayBoard.Item(
                id: id, kind: .promise, label: "Promise", title: "Give Sam the gift", line: nil, stars: 80,
                countsAs: .give, friends: [], promise: nil)
        }
        let ids = (0..<open).map { "open-\($0)" }
        let day = TodayBoard.Day(date: "2026-12-22", name: "Tue", open: ids.map(item), faces: [], done: 0, total: open)
        let board = { (promised: Bool) in
            TodayView(
                board: TodayBoard(hasFriends: true, days: [day]), photos: ContactPhotos(), stars: 0, onMenu: {},
                pill: nil, asking: (item("asked"), promised)
            ).bubbles
        }
        #expect(board(false).map(\.id) == ids + (open < 4 ? ["asked"] : []))
        #expect(board(false).map(\.asking) == ids.map { _ in false } + (open < 4 ? [true] : []))
        #expect(board(true).allSatisfy { !$0.asking })
    }
}
