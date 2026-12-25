#if DEBUG
    import Foundation
    import HTTPTypes
    import NudgeUI
    import OpenAPIRuntime
    import SwiftUI

    /// The Notes tab in the app's frame with made-up friends and notes and no sign-in (launch argument -notes): writing,
    /// a note's own page, search, deleting and Undo all work, on notes kept only while it's open. Add -empty for the
    /// first time, -many for fifty notes, -one-friend, or -failing for saves and deletes that don't get through.
    struct SampleNotes: View {
        @State private var chrome: ChromeState
        @State private var notes: NoteListStore
        @State private var friends: FriendsStore
        @State private var photos = ContactPhotos()
        @State private var page: NotePageStore?
        @State private var keyboard = EarlyKeyboard()
        @Namespace private var zoom
        /// Temporary, for the pictures.
        static var last: (chrome: ChromeState, notes: NoteListStore)?
        static var opens: String?

        init() {
            let chrome = ChromeState()
            chrome.select(.notes)
            let server = SampleNotesServer(CommandLine.arguments)
            let api = Client(serverURL: URL(filePath: "/sample"), transport: server)
            _chrome = State(initialValue: chrome)
            let friends = FriendsStore(api: api)
            // Words kept on the phone by the last run aren't in this one's notes.
            let defaults = UserDefaults(suiteName: "sample-notes") ?? .standard
            defaults.removePersistentDomain(forName: "sample-notes")
            _notes = State(
                initialValue: NoteListStore(
                    api: api, account: "sample", friends: { friends.all }, defaults: defaults))
            _friends = State(initialValue: friends)
            Self.last = (chrome, _notes.wrappedValue)
        }

        var body: some View {
            NavigationStack {
                NotesTab(notes: notes, friends: friends, photos: photos) {
                    write($0)
                } open: {
                    page = notes.page($0)
                } edit: {
                    let page = notes.page($0)
                    keyboard.raise(for: page, editing: true) { self.page = page }
                }
                .equatable()
                .safeAreaBar(edge: .top) {
                    ListTabsHeader(chrome: chrome, onMenu: {}, onAddFriend: {})
                }
                .background { NudgeSoftPage() }
                .notesPill(notes, chrome: chrome) { page = notes.page($0.note) }
                .appFrame(
                    chrome: chrome, speaking: nil, remindersLeft: 0,
                    tray: AnyView(
                        ReminderTray(count: 0, add: {}, onClose: { chrome.trayOpen = false }) { EmptyView() }),
                    onPromise: {}, onNote: { write() }, onSend: { _ in }, onSoon: { _ in },
                    drawer: { Drawer(name: "You", initials: nil, streak: 41, stars: 45) { chrome.drawerOpen = false } }
                )
                .navigationDestination(item: $page) { page in
                    NotePageView(
                        store: page, list: notes, friends: friends, photos: photos, speaking: nil, chrome: chrome,
                        keyboard: keyboard)
                }
                .swipeBack()
            }
            .environment(\.noteZoom, zoom)
            .environment(chrome)
            .task {
                await friends.load()
                await notes.load()
                if let id = Self.opens, let note = await notes.note(id) { page = notes.page(note) }
            }
        }

        private func write(_ words: String = "") {
            let page = notes.newPage(words)
            keyboard.raise(for: page) { self.page = page }
        }
    }

    /// Answers the notes calls from memory, as the server would, a moment later.
    private actor SampleNotesServer: ClientTransport {
        private var notes: [Note]
        private var deleted: [Note] = []
        private let friends: [(id: String, name: String)]
        private let failing: Bool

        init(_ arguments: [String]) {
            let names = ["Noah", "Priya", "Mom", "Leo", "Sam", "Ava", "Grandma Rose", "Theo", "Mia"]
            friends = names.prefix(arguments.contains("-one-friend") ? 1 : names.count)
                .map { (id: "friend-\($0.lowercased())", name: $0) }
            failing = arguments.contains("-failing")
            notes =
                arguments.contains("-empty")
                ? [] : Self.sample(count: arguments.contains("-many") ? 50 : 7, friends: friends)
        }

        func send(
            _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
        ) async throws -> (HTTPResponse, HTTPBody?) {
            try await Task.sleep(for: .milliseconds(250))
            var sent = Data()
            if let body { sent = try await Data(collecting: body, upTo: 1_000_000) }
            let parts = (request.path ?? "").split(separator: "?", maxSplits: 1)
            let id = parts[0].split(separator: "/").last.map(String.init) ?? ""
            switch operationID {
            case "listFriends": return Self.json(friendsJSON)
            case "listNotesByNote": return try Self.json(list(String(parts.dropFirst().first ?? "")))
            case "searchNotes": return try Self.json(find(String(parts.dropFirst().first ?? "")))
            case "saveOneNote":
                if failing { throw URLError(.notConnectedToInternet) }
                return try Self.json(save(id, JSONDecoder().decode(Saved.self, from: sent)), crisis: true)
            case "changeNoteLine":
                return try Self.json(change(id, JSONDecoder().decode(Change.self, from: sent)), title: true)
            case "deleteOneNote":
                if failing { throw URLError(.notConnectedToInternet) }
                deleted += notes.filter { $0.id == id }
                notes.removeAll { $0.id == id }
                return (HTTPResponse(status: .noContent), nil)
            case "restoreOneNote":
                let back = deleted.last { $0.id == parts[0].split(separator: "/").dropLast().last.map(String.init) }
                guard let back else { break }
                notes = (notes + [back]).sorted { $0.day > $1.day }
                return try Self.json(back)
            case "getOneNote":
                if let note = notes.first(where: { $0.id == id }) { return try Self.json(note) }
            default: break
            }
            return (HTTPResponse(status: .notFound), nil)
        }

        private struct List: Encodable {
            let notes: [Note]
            let more: Bool
        }

        private func list(_ query: String) throws -> List {
            let asked = URLComponents(string: "?\(query)")?.queryItems ?? []
            var found = notes
            if let before = asked.first(where: { $0.name == "before" })?.value,
                let at = found.firstIndex(where: { $0.id == before })
            {
                found = Array(found[(at + 1)...])
            }
            return List(notes: Array(found.prefix(30)), more: found.count > 30)
        }

        private struct Found: Encodable {
            struct Line: Encodable {
                let line: NotePage.Line
                let note: Note

                private enum Keys: CodingKey { case noteId, day, aboutAll }

                func encode(to encoder: any Encoder) throws {
                    try line.encode(to: encoder)
                    var more = encoder.container(keyedBy: Keys.self)
                    try more.encode(note.id, forKey: .noteId)
                    try more.encode(note.day, forKey: .day)
                    try more.encode(true, forKey: .aboutAll)
                }
            }
            let lines: [Line]
            var more = false
        }

        private func find(_ query: String) -> Found {
            let asked = URLComponents(string: "?\(query)")?.queryItems?.first { $0.name == "q" }?.value ?? ""
            let words = asked.split(separator: " ")
            return Found(
                lines: notes.flatMap { note in
                    note.lines.filter { line in words.allSatisfy { line.text.localizedStandardContains($0) } }
                        .map { .init(line: $0, note: note) }
                })
        }

        private struct Saved: Decodable {
            struct Line: Decodable {
                let id: String
                let text: String
            }
            let lines: [Line]
        }

        private func save(_ id: String, _ saved: Saved) -> Note {
            let at = notes.firstIndex { $0.id == id }
            let day = at.map { notes[$0].day } ?? NudgeDay.of(.now)
            let lines = saved.lines.map { line in
                let before = at.flatMap { at in notes[at].lines.first { $0.id == line.id && $0.text == line.text } }
                return before ?? Self.line(line.id, line.text, day, friends)
            }
            let note = Note(id: id, day: day, version: UUID().uuidString, lines: lines)
            if let at { notes[at] = note } else { notes.insert(note, at: 0) }
            return note
        }

        private struct Change: Decodable {
            struct Tags: Decodable {
                let add: [String]?
                let remove: [String]?
            }
            let tags: Tags?
        }

        private func change(_ line: String, _ change: Change) throws -> Note {
            guard let at = notes.firstIndex(where: { $0.lines.contains { $0.id == line } }),
                let place = notes[at].lines.firstIndex(where: { $0.id == line })
            else { throw URLError(.badServerResponse) }
            notes[at].lines[place].tags.removeAll { change.tags?.remove?.contains($0.friendId) == true }
            notes[at].lines[place].tags += (change.tags?.add ?? []).map { .init(friendId: $0, state: "you") }
            return notes[at]
        }

        private static func line(
            _ id: String, _ text: String, _ day: String, _ friends: [(id: String, name: String)]
        ) -> NotePage.Line {
            let named = friends.filter { text.contains($0.name) }
            return NotePage.Line(
                id: id, text: text, writtenOn: day, tags: named.map { .init(friendId: $0.id, state: "auto") },
                unsure: [], me: nil, dates: NoteDates.found(in: text, writtenOn: day))
        }

        private static func sample(count: Int, friends: [(id: String, name: String)]) -> [Note] {
            let written: [(daysAgo: Int, words: [String])] = [
                (0, ["Noah has an interview on Tuesday"]),
                (0, ["Priya can't eat peanuts, so no satay when she comes over for dinner with the others"]),
                (1, ["Mom wants to see the lights in March"]),
                (3, ["Leo and Sam are moving in together"]),
                (
                    10,
                    [
                        "Long call with Noah tonight. He's worn out from the move and the new flat still has no heating.",
                        "The interview is for the job he wanted last year, so he's nervous about it.",
                        "He found the flat through a friend at work, and the rent is less than the old place. The "
                            + "kitchen is tiny, though, and the bedroom window doesn't close all the way.",
                        "His sister drove down to help him carry the sofa up four flights, and they laughed the whole "
                            + "time.",
                        "We talked about the trip we keep putting off. He'd rather go somewhere with snow, and I'd "
                            + "rather not drive that far, so we said we'd both look at trains.",
                        "Priya is lending him her heater until it's fixed. Ask how he slept.",
                    ]
                ),
                (12, ["Ava started pottery"]),
                (380, ["Theo ran his first 10k"]),
            ]
            return (0..<count).map { at in
                let note = written[at % written.count]
                let ago = note.daysAgo + (at / written.count) * 14
                let day = NudgeDay.of(Calendar.current.date(byAdding: .day, value: -ago, to: .now) ?? .now)
                return Note(
                    id: "note-\(at)", day: day, version: "1",
                    lines: note.words.enumerated().map { line("note-\(at)-\($0)", $1, day, friends) })
            }
            .sorted { $0.day > $1.day }
        }

        private var friendsJSON: String {
            let all = friends.map { friend in
                #"{"id":"\#(friend.id)","firstName":"\#(friend.name)","shortName":"\#(friend.name)","rhythmDays":14,"#
                    + #""birthday":null,"pips":3,"status":"Every 2 weeks","nudgesADay":1,"birthdayNudges":true}"#
            }
            return #"{"groups":[{"group":"needs_you","friends":[]},{"group":"this_week","friends":[]},"#
                + #"{"group":"everyone_else","friends":[\#(all.joined(separator: ","))]},"#
                + #"{"group":"taking_a_break","friends":[]}]}"#
        }

        /// - Parameters:
        ///   - crisis: PUT also says whether to show the crisis screen: never here.
        ///   - title: PATCH still answers the title notes used to have.
        private static func json(
            _ value: some Encodable, crisis: Bool = false, title: Bool = false
        ) throws -> (HTTPResponse, HTTPBody?) {
            var text = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
            if crisis { text = #"{"crisis":false,"# + text.dropFirst() }
            if title { text = #"{"title":null,"# + text.dropFirst() }
            return json(text)
        }

        private static func json(_ text: String) -> (HTTPResponse, HTTPBody?) {
            var response = HTTPResponse(status: .ok)
            response.headerFields[.contentType] = "application/json"
            return (response, HTTPBody(text))
        }
    }
#endif
