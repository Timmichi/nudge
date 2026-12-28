import NudgeUI
import SwiftUI

/// The tray a chip opens when it needs a pick (spec 015, "What you can do" 2 and 3): who the note is about, with Me
/// first, who a "Who?" with no guess means, or another day for its date. In the keyboard's place, as a chat card's tray
/// is: × closes it, ✓ saves the pick.
struct NoteLineTray: View {
    enum Pick: Equatable, Identifiable {
        /// A friend or Me on these lines, in place of the tag (a tag id), or added when nil.
        case who(lines: [String], replacing: String?)
        /// Who the words of a "Who?" with no friend to guess mean: a friend, or Not a friend.
        case answer(line: String, said: String)
        /// Another day for one date, wherever the note has it, starting from its first day.
        case day([DateAt], from: String)

        var id: String {
            switch self {
            case .who(let lines, let replacing): "who \(lines.joined(separator: " ")) \(replacing ?? "")"
            case .answer(let line, let said): "answer \(line) \(said)"
            case .day(let dates, _): "day \(dates.map { "\($0.line) \($0.place)" }.joined(separator: " "))"
            }
        }

        var title: String {
            switch self {
            case .who(_, let replacing): replacing == nil ? "Adding who it's about" : "Changing who it's about"
            case .answer(_, let said): "Who is \"\(NoteChips.midSentence(said))\"?"
            case .day: "Changing the date"
            }
        }
    }

    /// A date by its line and its place there (1 or 2).
    struct DateAt: Equatable {
        let line: String
        let place: Int
    }

    let pick: Pick
    let friends: FriendsStore
    let photos: ContactPhotos
    let cancel: () -> Void
    /// The friend's id, "me" or "not_a_friend", or the day ("2027-01-09").
    let keep: (String) -> Void
    @State private var picked: String?

    private let today = NudgeDay.of(.now)

    var body: some View {
        PickerTray(
            title: pick.title, detail: detail, height: PickerTray<EmptyView>.keyboardHeight, cancel: cancel,
            keep: keepPick
        ) {
            picker
        }
        // At the largest text the question stops growing, so the word it asks about isn't cut beside × and ✓.
        .environment(\.editBarFits, asksWho)
    }

    private var asksWho: Bool { if case .answer = pick { true } else { false } }

    @ViewBuilder private var picker: some View {
        switch pick {
        case .who, .answer:
            FacePicker(faces: faces) { picked = $0 }
        case .day(_, let from):
            DayPicker(
                selection: Binding {
                    picked ?? max(from, today)
                } set: {
                    picked = $0
                }, today: today, plans: [:],
                startsOnWeek: true
            )
        }
    }

    /// ✓ with nothing picked changes nothing: a date before today stays where it is.
    private func keepPick() {
        if let picked { keep(picked) } else { cancel() }
    }

    private var detail: String {
        switch pick {
        case .who:
            guard let picked else { return "Pick a friend, or Me" }
            return picked == "me" ? "Me" : name(picked)
        case .answer:
            guard let picked else { return "Pick a friend, or Not a friend" }
            return picked == Self.notAFriend ? "Not a friend" : name(picked)
        case .day:
            return picked.map { LocalDay.words($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? ""
        }
    }

    private func name(_ friend: String) -> String {
        friends.all.first { $0.id == friend }.map { plainName($0.name) } ?? ""
    }

    /// As the server takes it (`NoteLineChange.Who`).
    private static let notAFriend = "not_a_friend"

    /// Me first, then every friend, as the spec's add spot lists them. For a "Who?" with no guess, Not a friend is first.
    private var faces: [FacePicker.Face] {
        let first: FacePicker.Face =
            if case .answer = pick {
                .notAFriend(id: Self.notAFriend, state: picked == Self.notAFriend ? .picked : .plain)
            } else {
                .init(id: "me", person: nil, state: picked == "me" ? .picked : .plain)
            }
        return [first]
            + friends.all.map { friend in
                FacePicker.Face(
                    id: friend.id,
                    person: Bubble.Person(
                        name: friend.name, shortName: friend.name, photo: photos.photo(for: friend.contactId)),
                    state: picked == friend.id ? .picked : .plain)
            }
    }
}
