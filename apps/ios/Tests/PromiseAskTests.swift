import NudgeUI
import Testing

@testable import Nudge

/// The one question after a new reminder about a friend (Tim, 2026-12-22), and the promise it would make.
@MainActor struct PromiseAskTests {
    private static let sam = FriendItem(
        id: "sam", name: "Sam", firstName: "Sam", middleName: nil, lastName: "Kim", contactId: nil, rhythmDays: nil,
        birthday: nil, pips: 0, onBreak: nil, status: "")

    private func ask(_ what: String, details: String = "", day: String? = "2026-12-24") -> PromiseAsk? {
        PromiseAsk(
            about: ReminderItem(
                id: "r", friendId: "sam", what: what, details: details, happensOn: day, day: day, pings: []),
            friend: Self.sam)
    }

    // Break: a promise that says the errand ("Pick up Sam's jersey") and not what you do for Sam.
    @Test(arguments: [
        ("Pick up Sam's jersey", "Give Sam the jersey"),
        ("pick up Sam’s jersey tomorrow", "Give Sam the jersey"),
        ("Get Sam a birthday gift", "Give Sam the birthday gift"),
        ("Order a cake for Sam", "Give Sam the cake"),
        ("Buy flowers for Sam's birthday by Friday", "Give Sam the flowers"),
        ("Remember to buy Sam some socks.", "Give Sam the socks"),
        ("Don't forget to get my old bike for Sam", "Give Sam my old bike"),
        ("Buy Sam flowers", "Give Sam the flowers"),
        ("Buy Sam flowers tmrw", "Give Sam the flowers"),
        ("Buy flowers for Sam's 21st birthday", "Give Sam the flowers"),
        ("Order it for Sam Kim", "Give it to Sam"),
        ("Get Sam bread and milk", "Give it to Sam"),
        ("Buy Sam the long book about the history of basketball", "Give it to Sam"),
    ])
    func gettingSomethingAsksToAlsoPromiseIt(_ what: String, _ promise: String) {
        let ask = ask(what)
        #expect(ask?.kind == .also)
        #expect(ask?.text == promise)
        #expect(ask?.countsAs == .give)
        // "Give it to Sam" alone wouldn't say what.
        #expect(ask?.details == (promise == "Give it to Sam" ? what : ""))
    }

    // Break: "Promise to give Sam the Sam".
    @Test(arguments: [
        "Pick up Sam", "Pick up Sam at 5", "Get Sam from the airport", "Get Sam home", "Get milk from Sam",
        "Get back to Sam", "Get ready for Sam's party", "Get tickets to Sam's show", "Pick up the kids with Sam",
        "Pick up Sam's kids from school", "Buy Sam's mom flowers", "Pick up Sam around 5", "Pick up Sam 5pm",
        "Pick up Sam early", "Pick up Sam tmrw", "Pick up Sam outside school", "Pick up Sam (airport)",
        "Pick up Sam then get gas", "Get Sam around 5", "Get Sam 5pm", "Get Sam (airport)", "Get Sam then get gas",
        "Buy flowers for Sam's mom", "Order a cake for Sam's sister",
        "Buy a present for Sam's kids", "Buy flowers for Sam's mom's birthday", "Buy an outfit for Sam's wedding",
        "Get dressed for Sam's party", "Get a haircut before seeing Sam", "Order tires Sam recommended",
        "Get the thing Sam wanted", "Buy stamps to mail Sam a card", "Buy stamps to mail a card for Sam",
        "Get a ride to Sam", "Get Sam's number", "Buy Sam flowers 5pm",
    ])
    func gettingThatGivesSamNothingAsksNothing(_ what: String) {
        #expect(ask(what) == nil)
    }

    // Break: the words, details or kind lost on the way to the promise.
    @Test(arguments: [
        ("Call Sam", "Call Sam", CountsAs.call), ("remember to text Sam", "Text Sam", .text),
        ("Visit Sam", "Visit Sam", .meetUp), ("Meet up with Sam for lunch", "Meet up with Sam for lunch", .meetUp),
        ("Call back Sam", "Call back Sam", .call), ("Visit Sam's on Friday", "Visit Sam's on Friday", .meetUp),
        ("Call to wish Sam luck", "Call to wish Sam luck", .call),
        // The other kinds (Tim, 2026-12-26: "all seven"), as nudge-rebuild-spec.md means them: a card changes hands,
        // prayer never reaches them, photos are something you send.
        ("Send Sam the photos", "Send Sam the photos", .text), ("Check in on Sam", "Check in on Sam", .text),
        ("Reply to Sam", "Reply to Sam", .text), ("Pray for Sam", "Pray for Sam", .thinkOfThem),
        ("Think of Sam", "Think of Sam", .thinkOfThem), ("Play chess with Sam", "Play chess with Sam", .play),
        ("Give Sam the keys", "Give Sam the keys", .give), ("Bring the book to Sam", "Bring the book to Sam", .give),
        ("Send Sam a card", "Send Sam a card", .give), ("Pay Sam back", "Pay Sam back", .give),
        ("Help Sam move", "Help Sam move", .help), ("Give Sam a ride", "Give Sam a ride", .help),
        ("Give Sam a call", "Give Sam a call", .call), ("Have lunch with Sam", "Lunch with Sam", .meetUp),
        // What comes after the thing isn't the thing, and "the ring" is a ring.
        ("Give Sam the keys before I call mom", "Give Sam the keys before I call mom", .give),
        ("Give Sam the book this time", "Give Sam the book this time", .give),
        ("Give Sam the ring", "Give Sam the ring", .give), ("Give Sam a ring", "Give Sam a ring", .call),
        ("Pay Sam a visit", "Pay Sam a visit", .meetUp), ("Pay Sam", "Pay Sam", .give),
        ("Get coffee with Sam", "Coffee with Sam", .meetUp), ("Hang out with Sam", "Hang out with Sam", .meetUp),
    ])
    func doingItWithThemAsksToPromiseInstead(_ what: String, _ promise: String, _ countsAs: CountsAs) {
        let ask = ask(what, details: "About the trip")
        #expect(ask?.kind == .instead)
        #expect(ask?.text == promise)
        #expect(ask?.countsAs == countsAs)
        #expect(ask?.details == "About the trip")
    }

    // Break: a question after every reminder.
    @Test(arguments: [
        "Sam's birthday", "Water the plants", "Don't call Sam", "Calling Sam", "Remember Sam",
        "Call Sam's mom", "Call mom before Sam lands", "Call the plumber while Sam is at work", "Text mom, then Sam",
        "Call the plumber about Sam", "Call off lunch with Sam", "Callback",
        "Call mom/Sam", "Call the plumber Sam likes", "Pick a gift for Sam", "🏀", "",
        "Call the bank with Sam", "Call to book Sam a haircut",
        "Give Sam", "Give Sam space", "Bring Sam home", "Bring Sam to the airport", "Give mom the keys", "Lunch",
        "Lunch before Sam lands", "Help mom with Sam", "Think about Sam's gift", "Think about what Sam said",
        "Check Sam's flight", "Send flowers to Sam's mom", "See if Sam is free", "Play Sam's song", "Walk Sam's dog",
        "Pay the bill Sam sent", "Write a speech about Sam",
        "Pay attention to Sam",
    ])
    func anythingElseAsksNothing(_ what: String) {
        #expect(ask(what) == nil)
    }

    // A card opened from Sam's menu is about Sam, whatever is typed (Tim: ask only when a friend is named). Break: "Call
    // Noah" promised with Sam, or "Give Sam the Noah flowers".
    @Test(arguments: ["Call Noah", "Buy Noah flowers", "Pick up the jersey", "Call the dentist", "Visit"])
    func wordsThatDontNameThemAskNothing(_ what: String) {
        #expect(ask(what) == nil)
    }

    // A promise is made for a day; with none, "instead" would have to make one up.
    @Test func insteadNeedsADay() {
        #expect(ask("Call Sam", day: nil) == nil)
        #expect(ask("Get Sam a gift", day: nil)?.kind == .also)
    }

    // A reminder's words can be longer than a promise's title. Break: words cut off for good, or cut inside one.
    @Test func longWordsKeepTheirEndInTheDetails() {
        let what = "Call Sam about the tickets for the basketball game on Saturday"
        let long = ask(what, details: "Row 5")
        #expect(long?.text == "Call Sam about the tickets for the")
        #expect(long?.details == "\(what)\n\nRow 5")
        #expect(ask(what, details: String(repeating: "a", count: 1990)) == nil)
        let oneWord = ask("Call Sam " + String(repeating: "a", count: 90))
        #expect(oneWord?.text == "Call Sam")
    }

    // The promise replaces the reminder, so its details keep the whole line as you typed it. Break: "dinner on Saturday
    // night" gone, or the reminder's own details dropped or put first.
    @Test(arguments: [
        "Call Sam about the birthday dinner on Saturday night",
        "Remember to call Sam about the birthday dinner on Saturday night",
    ])
    func aShortenedPromiseKeepsTheWholeLine(_ what: String) {
        #expect(ask(what)?.text == "Call Sam about the birthday dinner on")
        #expect(ask(what)?.details == what)
        #expect(ask(what, details: "Bring cake")?.details == "\(what)\n\nBring cake")
    }

    @Test func aLongNameKeepsTheWholeLineToo() {
        let what = "Call Maximiliana about the birthday dinner on Saturday night"
        let friend = FriendItem(
            id: "m", name: "Maximiliana", firstName: "Maximiliana", middleName: nil, lastName: nil, contactId: nil,
            rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
        let reminder = ReminderItem(
            id: "r", friendId: "m", what: what, details: "", happensOn: "2026-12-24", day: "2026-12-24", pings: [])
        let ask = PromiseAsk(about: reminder, friend: friend)
        #expect(ask?.text == "Call Maximiliana about the birthday")
        #expect(ask?.details == what)
    }
}
