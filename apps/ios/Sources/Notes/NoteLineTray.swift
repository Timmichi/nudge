import NudgeUI
import SwiftUI

/// The tray a chip's menu opens when it needs a pick (spec 015, "What you can do" 2 and 3): who the note is about,
/// with Me first, or another day for its date. In the keyboard's place, as a chat card's tray is: × closes it, ✓ saves
/// the pick.
struct NoteLineTray: View {
    enum Pick: Equatable, Identifiable {
        /// A friend or Me on these lines, in place of the tag (a tag id), or added when nil.
        case who(lines: [String], replacing: String?)
        /// Another day for one date, wherever the note has it, starting from its first day.
        case day([DateAt], from: String)

        var id: String {
            switch self {
            case .who(let lines, let replacing): "who \(lines.joined(separator: " ")) \(replacing ?? "")"
            case .day(let dates, _): "day \(dates.map { "\($0.line) \($0.place)" }.joined(separator: " "))"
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
    /// The friend's id or "me", or the day ("2027-01-09").
    let keep: (String) -> Void
    @State private var picked: String?

    private let today = NudgeDay.of(.now)

    var body: some View {
        PickerTray(
            title: title, detail: detail, height: PickerTray<EmptyView>.keyboardHeight, cancel: cancel,
            keep: keepPick
        ) {
            picker
        }
    }

    @ViewBuilder private var picker: some View {
        switch pick {
        case .who:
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

    private var title: String {
        switch pick {
        case .who(_, let replacing): replacing == nil ? "Adding who it's about" : "Changing who it's about"
        case .day: "Changing the date"
        }
    }

    private var detail: String {
        switch pick {
        case .who:
            guard let picked else { return "Pick a friend, or Me" }
            return picked == "me" ? "Me" : friends.all.first { $0.id == picked }.map { plainName($0.name) } ?? ""
        case .day:
            return picked.map { LocalDay.words($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? ""
        }
    }

    /// Me first, then every friend, as the spec's add spot lists them.
    private var faces: [FacePicker.Face] {
        [FacePicker.Face(id: "me", person: nil, state: picked == "me" ? .picked : .plain)]
            + friends.all.map { friend in
                FacePicker.Face(
                    id: friend.id,
                    person: Bubble.Person(
                        name: friend.name, shortName: friend.name, photo: photos.photo(for: friend.contactId)),
                    state: picked == friend.id ? .picked : .plain)
            }
    }
}
