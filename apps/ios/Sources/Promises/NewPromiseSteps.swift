import NudgeUI
import SwiftUI

/// Who a new promise is for, under its title (`specs/014-quick-promise`, points 2 to 4): your friends' faces in the
/// Friends tab's order, and one line under them. While nobody is picked the title is the name filter.
struct NewPromiseWho: View {
    let who: WhoPick
    /// What's typed in the title while choosing.
    let typed: String
    let people: [Person]
    /// Whether your friends have loaded, for the line when there are no faces at all.
    let friends: FriendsStore.State
    let photos: ContactPhotos
    /// False on a chat card's who tray, which has no title to type a name in.
    var canType = true
    /// Said under the line: who the day picked leaves late.
    var warning: MoveWarning?
    /// Every warning a pick can bring, so the rows below stay put when one comes.
    var possibleWarnings: Set<MoveWarning> = []
    let onTap: (String) -> Void

    var body: some View {
        let names = people.map { (id: $0.id, name: $0.fullName) }
        let shown = who.shown(names, typed: typed)
        let ringed = who.ringed(names, typed: typed)
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            // Picking a face leaves the keyboard up (spec 014, point 4).
            FacePicker(faces: shown.map { face($0, ringed: ringed) }, onTap: onTap).keepsKeyboard()
            // As tall as the tallest line typing can bring, so the rows below stay put when one wraps,
            // and when the pick is made.
            ZStack(alignment: .topLeading) {
                ForEach(Array(typingLines), id: \.self) { Text($0).hidden() }
                ForEach(Array(possibleWarnings), id: \.self) { underFaces(Self.onlyYou, $0).hidden() }
                underFaces(line(ringed: ringed), warning)
            }
            .font(NudgeFont.rowStatus)
        }
    }

    private func underFaces(_ line: String, _ warning: MoveWarning?) -> some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Text(line).foregroundStyle(NudgeColor.inkSoft)
            if let warning { MoveWarningLine(warning: warning) }
        }
    }

    /// Someone who can be on it: a friend from the Friends tab, or one already on it whom the list lacks.
    struct Person {
        let id: String
        /// "Sam", or "Sam K." when two friends are called Sam.
        let name: String
        let fullName: String
        let contactId: String?
    }

    private func face(_ id: String, ringed: String?) -> FacePicker.Face {
        let state: FacePicker.Face.State =
            who.friendIds.contains(id)
            ? .picked
            : id == ringed ? .ringed : who.friendIds.count >= FriendPicker.most ? .full : .plain
        let friend = people.first { $0.id == id }
        return .init(
            id: id,
            person: friend.map {
                Bubble.Person(name: $0.fullName, shortName: $0.name, photo: photos.photo(for: $0.contactId))
            }, state: state)
    }

    /// "Tap a face or type a name." while choosing, with "Return picks Noah." once a name typed matches; then who sees
    /// it.
    private func line(ringed: String?) -> String {
        guard who.choosing else { return Self.onlyYou }
        if people.isEmpty { return Self.noFaces(friends) }
        guard canType else { return "Tap a face." }
        if typed.trimmingCharacters(in: .whitespaces).isEmpty { return Self.nothingTyped }
        guard let ringed, let friend = people.first(where: { $0.id == ringed }) else { return Self.noMatch }
        return Self.match(friend.name)
    }

    private static let onlyYou = "Only you see this. Nobody on it is told."
    private static let nothingTyped = "Tap a face or type a name."
    private static let noMatch = "Nobody by that name. Tap a face."
    private static func match(_ name: String) -> String { "\(nothingTyped) Return picks \(plainName(name))." }

    /// Every line typing can bring, a match with each friend among them; none when there's nothing to type for.
    private var typingLines: Set<String> {
        guard canType, !people.isEmpty else { return [] }
        return Set([Self.nothingTyped, Self.noMatch] + people.map { Self.match($0.name) })
    }

    /// The line with no faces to tap: a promise needs a friend, so it says how to get one.
    static func noFaces(_ friends: FriendsStore.State) -> String {
        switch friends {
        case .loading: "Loading your friends…"
        case .loaded: "A promise is for a friend. Add one in the Friends tab first."
        case .failed: "Couldn't load your friends. Close this and try again."
        }
    }
}

/// The day and time picks on the keyboard's edge (`specs/014-quick-promise`, point 5).
enum NewPromisePicks {
    static let moreDays = "more"
    static let pickATime = "wheel"

    /// Today and the next 6 days, each with who's already on it, then "More days…".
    static func days(today: String, plans: [String: [PromiseItem]], people: ([PromiseItem.Friend]) -> [Bubble.Person])
        -> [QuickPicks.Pick]
    {
        DayWords.week(from: today).map { day in
            let onIt = plans[day] ?? []
            var friends: [PromiseItem.Friend] = []
            for friend in onIt.flatMap(\.openFriends) where !friends.contains(where: { $0.id == friend.id }) {
                friends.append(friend)
            }
            let shown = title(day, today: today)
            // VoiceOver: "Today, Wednesday, December 16, 2 plans".
            let full = LocalDay.words(day, .dateTime.weekday(.wide).month(.wide).day())
            let date = shown == "Today" || shown == "Tomorrow" ? "\(shown), \(full)" : full
            let count = onIt.count == 1 ? "1 plan" : "\(onIt.count) plans"
            return QuickPicks.Pick(
                id: day, title: shown, people: people(friends), spoken: onIt.isEmpty ? date : "\(date), \(count)")
        } + [QuickPicks.Pick(id: moreDays, title: "More days…")]
    }

    /// "Today", "Tomorrow", then "Thu 26".
    static func title(_ day: String, today: String) -> String {
        if day == today { return "Today" }
        if day == LocalDay.adding(1, to: today) { return "Tomorrow" }
        return LocalDay.words(day, .dateTime.weekday(.abbreviated).day())
    }

    /// The times typed words can mean, then "Pick a time…".
    static func times(_ picks: [TimeWords.Pick]) -> [QuickPicks.Pick] {
        picks.map { QuickPicks.Pick(id: id($0), title: words($0)) } + [
            QuickPicks.Pick(id: pickATime, title: "Pick a time…")
        ]
    }

    static func id(_ pick: TimeWords.Pick) -> String {
        switch pick {
        case .noTime: "none"
        case .at(let time): time
        }
    }

    /// "No time", "7 PM".
    static func words(_ pick: TimeWords.Pick) -> String {
        switch pick {
        case .noTime: "No time"
        case .at(let time): PromiseItem.clock(time)
        }
    }

    /// The phone's time now, as the server writes one ("10:30").
    static func now() -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: .now)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
