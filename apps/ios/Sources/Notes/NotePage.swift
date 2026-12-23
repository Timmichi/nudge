import Foundation

/// One day's page as the server sends it (GET, PUT /v1/notes/:day and PATCH /v1/notes/lines/:id answer the same shape).
struct NotePage: Codable, Equatable {
    struct Line: Codable, Equatable, Identifiable {
        struct Tag: Codable, Equatable {
            let friendId: String
            /// "you" (added or kept by hand) or "auto" (code or Nudge's reading call).
            let state: String
        }

        /// A "Sam?" (two friends called Sam) or a "Who?" ("she"), with the friends it could be.
        struct Unsure: Codable, Equatable {
            let said: String
            let friendIds: [String]
        }

        struct LineDate: Codable, Equatable {
            /// 1 or 2: its order on the line.
            let place: Int
            /// YYYY-MM-DD, the first day.
            let on: String
            /// The last day of a span, or nil.
            let until: String?
            /// day, days, week or month.
            let span: String
            /// false while it's Nudge's guess from vague words: the chip shows "?".
            let sure: Bool
        }

        let id: String
        var text: String
        /// YYYY-MM-DD.
        let writtenOn: String
        var tags: [Tag]
        var unsure: [Unsure]
        /// "you" or "auto" when the line is about you; nil otherwise.
        var me: String?
        var dates: [LineDate]
    }

    let day: String
    /// The note's last save; nil before the first.
    var version: String?
    var lines: [Line]

    /// Any of the generated answers for a page, read into this one shape. The three routes answer the same JSON, but
    /// the generated client gives each its own type.
    init(_ answer: some Encodable) throws {
        self = try JSONDecoder().decode(Self.self, from: JSONEncoder().encode(answer))
    }

    init(_ note: Note) {
        day = note.day
        version = note.version
        lines = note.lines
    }

    /// What a note goes by in Recently deleted: its day, "Tuesday, Dec 22".
    static func heading(_ day: String) -> String { Line.LineDate.format(day, "EEEE, MMM d") }
}

extension NotePage.Line.LineDate {
    /// On the chip (spec 015, "See and fix a date"): "Mon, Jan 4", "Jan 3 to 10", "Week of Dec 28", "January".
    var shown: String {
        switch span {
        case "week": return "Week of \(Self.format(on, "MMM d"))"
        case "month": return Self.format(on, "MMMM")
        case "days":
            guard let until else { return Self.format(on, "EEE, MMM d") }
            let sameMonth = until.prefix(7) == on.prefix(7)
            return "\(Self.format(on, "MMM d")) to \(Self.format(until, sameMonth ? "d" : "MMM d"))"
        default: return Self.format(on, "EEE, MMM d")
        }
    }

    /// Over the date's menu: the day the line was written, which the date was read against.
    func reading(writtenOn: String) -> String {
        "From a line written \(Self.format(writtenOn, "EEE, MMM d")). Reads as \(shown)."
    }

    /// A calendar day ("2026-12-28") in the given pattern, read and written in UTC so no time zone moves it.
    static func format(_ day: String, _ pattern: String) -> String {
        let parse = DateFormatter()
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.timeZone = .gmt
        parse.dateFormat = "yyyy-MM-dd"
        guard let date = parse.date(from: day) else { return day }
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_US")
        out.timeZone = .gmt
        out.dateFormat = pattern
        return out.string(from: date)
    }
}
