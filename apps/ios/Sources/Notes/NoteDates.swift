import Foundation

/// The dates in a note, spotted on the phone as it's typed, so the day shows at once: the server's own rule (`datesIn`
/// in apps/api/src/rules/line-dates.ts, with its reasons), which decides once the note is saved. Days are read against
/// the day the note is written.
enum NoteDates {
    typealias Found = NotePage.Line.LineDate

    /// A line shows up to 2 dates; a third is left off.
    static let most = 2
    private static let mostWords = 9
    private static let furthest = 3660
    private static let fullWeekdays = [
        "sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday",
    ]
    private static let fullMonths = [
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
        "december",
    ]
    private static let weekdays: [String: Int] = {
        var all = ["tues": 2, "thur": 4, "thurs": 4]
        for (at, name) in fullWeekdays.enumerated() {
            all[name] = at
            all[String(name.prefix(3))] = at
        }
        return all
    }()
    private static let months: [String: Int] = {
        var all = ["sept": 9]
        for (at, name) in fullMonths.enumerated() {
            all[name] = at + 1
            all[String(name.prefix(3))] = at + 1
        }
        return all
    }()
    private static let counts = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
    ]
    /// Words before a date that don't change it.
    private static let leads: Set = [
        "on", "at", "by", "until", "till", "from", "sometime", "around", "for", "over",
    ]
    /// The ones that make a short weekday or a day of the month a date ("on sat", "by the 7th").
    private static let dateLeads: Set = ["on", "by", "until", "till", "from"]
    /// Words after "the 3rd" that make it a count: "the 3rd time".
    private static let counted: Set = [
        "time", "times", "floor", "try", "attempt", "place", "grade", "round", "row", "day", "week", "month", "year",
        "go", "level", "step", "one", "kid", "child",
    ]
    private static let short = [
        "tmrw": "tomorrow", "tmr": "tomorrow", "nxt": "next", "wknd": "weekend", "wkend": "weekend",
        "xmas": "christmas",
    ]
    private static let fixedDays: [(String, Int, Int)] = [
        ("christmas eve", 12, 24), ("christmas(?: day)?", 12, 25), ("(?:new year eve|nye)", 12, 31),
        ("new years?(?: day)?", 1, 1), ("halloween", 10, 31), ("valentines?(?: day)?", 2, 14),
    ]
    /// Every word a date can hold: the search stops at any other, so a long note is quick to read at each keystroke.
    private static let known: Set<String> = leads.union(weekdays.keys).union(months.keys).union(counts.keys)
        .union(short.keys).union([
            "to", "through", "thru", "the", "of", "this", "next", "last", "in", "after", "day", "days", "week", "weeks",
            "month", "months", "weekend", "night", "morning", "afternoon", "evening", "tomorrow", "yesterday",
            "christmas", "eve", "new", "year", "years", "nye", "halloween", "valentine", "valentines", "-", "–",
        ])

    /// The dates in one line as typed: at each word, the longest words from there that are a date.
    static func found(in line: String, writtenOn: String) -> [Found] {
        guard let on = CalendarDay(writtenOn) else { return [] }
        let words = matches("[A-Za-z0-9]+(?:['‘’][A-Za-z]+)?|[-–]", in: line)
        let datey = words.map { range in
            let word = plain(String(line[range]))
            return word.isEmpty || word.first?.isNumber == true || known.contains(word)
        }
        var found: [Found] = []
        var at = 0
        while at < words.count, found.count < most {
            let reach = datey[at...].prefix(mostWords).prefix { $0 }.count
            var taken = 1
            for count in stride(from: reach, to: 0, by: -1) {
                let typed = plain(String(line[words[at].lowerBound..<words[at + count - 1].upperBound]))
                let next = at + count < words.count ? String(line[words[at + count]]) : nil
                guard standsAlone(typed, next: next) else { continue }
                let core = withoutLeads(typed)
                guard let read = read(core, on) else { continue }
                found.append(
                    Found(
                        place: found.count + 1, on: read.from.text, until: read.to?.text, span: read.span.rawValue,
                        sure: !guessed(core)))
                taken = count
                break
            }
            at += taken
        }
        return found
    }

    // MARK: Reading

    private enum Span: String { case day, days, week, month }
    private struct Read {
        let from: CalendarDay
        var to: CalendarDay?
        var span = Span.day
    }

    /// Lowercase words with single spaces: "'s" and punctuation out, "3-10" and "Mon - Fri" as "to", short forms
    /// written out.
    private static func plain(_ said: String) -> String {
        var words = said.lowercased().replacingOccurrences(of: "[‘’]", with: "'", options: .regularExpression)
        for (pattern, with) in [
            ("'s\\b", ""), ("(\\d)\\s*[-–]\\s*(\\d)", "$1 to $2"), ("\\s[-–]\\s", " to "), ("[^a-z0-9'/ ]+", " "),
        ] {
            words = words.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        return words.split(separator: " ").map { short[String($0)] ?? String($0) }.joined(separator: " ")
    }

    private static func withoutLeads(_ words: String) -> String {
        var parts = words.split(separator: " ").map(String.init)
        while parts.count > 1, leads.contains(parts[0]) { parts.removeFirst() }
        return parts.joined(separator: " ")
    }

    /// Vague words, where the date is a guess and the chip shows "?".
    private static func guessed(_ words: String) -> Bool {
        if let month = groups("(?:in |this |next )?([a-z]+)(?: \\d{4})?", words)?[1], months[month] != nil {
            return true
        }
        return groups(
            "(?:(?:this |the |next |last )?weekend|in (?:\\d+|[a-z]+) (?:week|month)s?"
                + "|(?:this|next|last) (?:week|month)|the week after next)", words) != nil
    }

    /// Whether words found in a typed line are a date there, and not an everyday word or a name: "June said hi", "I
    /// sat down", "the 3rd time" aren't.
    private static func standsAlone(_ words: String, next: String?) -> Bool {
        let core = withoutLeads(words)
        let led = core != words && words.split(separator: " ").first.map { dateLeads.contains(String($0)) } == true
        if groups("(?:the )?\\d{1,2}(?:st|nd|rd|th)", core) != nil {
            return led && next.map { counted.contains($0.lowercased()) } != true
        }
        if let found = groups("(this |next |last )?([a-z]+)(?: (?:night|morning|afternoon|evening))?", core),
            let day = found[2], weekdays[day] != nil, !fullWeekdays.contains(day)
        {
            return led || found[1] == "next "
        }
        if let found = groups("(in |this |next )?([a-z]+)( \\d{4})?", core), let month = found[2], months[month] != nil
        {
            guard fullMonths.contains(month) else { return false }
            return found[3] != nil || found[1] == "in " || (found[1] != nil && month != "may")
        }
        if !core.contains(" ") {
            return fullWeekdays.contains(core)
                || ["tomorrow", "yesterday", "christmas", "halloween"].contains(core)
        }
        return true
    }

    private static func read(_ words: String, _ on: CalendarDay) -> Read? {
        for (pattern, month, date) in fixedDays where groups(pattern, words) != nil {
            return next(month, date, on).map { Read(from: $0) }
        }
        let part = "(?: (?:night|morning|afternoon|evening))?"
        if groups("tomorrow\(part)", words) != nil { return Read(from: on + 1) }
        if groups("yesterday\(part)", words) != nil { return Read(from: on + -1) }
        let ahead = ["this": 0, "the": 0, "next": 1, "last": -1]
        if let found = groups("(this |next |last )?([a-z]+)( (?:of )?next week)?\(part)", words),
            let weekday = found[2].flatMap({ weekdays[$0] })
        {
            if found[3] != nil || found[1] == "next " { return Read(from: on.monday + 7 + (weekday + 6) % 7) }
            if found[1] == "last " {
                let back = (on.weekday - weekday + 7) % 7
                return Read(from: on + -(back == 0 ? 7 : back))
            }
            return Read(from: on + (weekday - on.weekday + 7) % 7)
        }
        if let found = groups("(?:(this|the|next|last) )?weekend", words) {
            let monday = on.monday + 7 * (ahead[found[1] ?? "this"] ?? 0)
            return Read(from: monday + 5, to: monday + 6, span: .days)
        }
        if let found = groups("(this|next|last) (week|month)", words), let by = found[1].flatMap({ ahead[$0] }) {
            return found[2] == "week" ? week(on + 7 * by) : month(on.first.adding(months: by))
        }
        if words == "the week after next" { return week(on + 14) }
        if let found = groups("in (\\d+|[a-z]+) (day|week|month)s?", words), let said = found[1],
            let count = counts[said] ?? (said.count <= 4 ? Int(said) : nil), count * 31 <= furthest
        {
            if found[2] == "day" { return Read(from: on + count) }
            return found[2] == "week" ? week(on + 7 * count) : month(on.adding(months: count))
        }
        if let found = groups("(in |this |next )?([a-z]+)(?: (\\d{4}))?", words),
            let said = found[2].flatMap({ months[$0] })
        {
            let coming = said > on.month || (said == on.month && found[1] != "next ")
            let year = found[3].flatMap { Int($0) } ?? (coming ? on.year : on.year + 1)
            guard let first = CalendarDay(year, said, 1), first >= on.first, first.number - on.number <= furthest else {
                return nil
            }
            return month(first)
        }
        if let span = span(words, on) { return span }
        // A date as written, maybe after its weekday ("Friday Dec 18"): a weekday that isn't the date's is no date.
        if let found = groups("([a-z]+) (.+)", words), let rest = found[2],
            let weekday = found[1].flatMap({ weekdays[$0] })
        {
            return written(rest, on).flatMap { $0.weekday == weekday ? Read(from: $0) : nil }
        }
        return written(words, on).map { Read(from: $0) }
    }

    private static func week(_ day: CalendarDay) -> Read { Read(from: day.monday, to: day.monday + 6, span: .week) }
    private static func month(_ day: CalendarDay) -> Read {
        Read(from: day.first, to: day.first.adding(months: 1) + -1, span: .month)
    }

    /// "Jan 3 to 10", "Dec 28 to Jan 3", "28 to 3 Jan", "Friday to Sunday": the end after the start.
    private static func span(_ words: String, _ on: CalendarDay) -> Read? {
        guard let ends = groups("(.+?) (?:to|through|thru|until|till) (.+)", words), let start = ends[1],
            let end = ends[2]
        else { return nil }
        func bare(_ part: String) -> Int? {
            groups("(?:the )?(\\d{1,2})(?:st|nd|rd|th)?", part)?[1].flatMap { Int($0) }
        }
        func one(_ part: String, _ on: CalendarDay) -> CalendarDay? {
            read(part, on).flatMap { $0.span == .day ? $0.from : nil }
        }
        let from: CalendarDay?
        let to: CalendarDay?
        if let date = bare(start) {
            to = one(end, on)
            // The end's month, or the month before when the start's day is later.
            let same = to.flatMap { CalendarDay($0.year, $0.month, date) }
            if let to, let same, same < to {
                from = same
            } else {
                from = to.map { $0.first.adding(months: -1) }.flatMap { CalendarDay($0.year, $0.month, date) }
            }
        } else {
            from = one(start, on)
            to = from.flatMap { from in bare(end).map { written("the \($0)th", from + 1) } ?? one(end, from + 1) }
        }
        guard let from, let to, (1...366).contains(to.number - from.number) else { return nil }
        return Read(from: from, to: to, span: .days)
    }

    /// The next time a month's day comes, `on` included.
    private static func next(_ month: Int, _ date: Int, _ on: CalendarDay) -> CalendarDay? {
        [on.year, on.year + 1].lazy.compactMap { CalendarDay($0, month, date) }.first { $0 >= on }
    }

    /// "the 3rd", "Jan 3", "January 3rd 2027", "3 Jan", "the 3rd of January", "1/3", "1/3/27": without a year, the next
    /// one to come.
    private static func written(_ words: String, _ on: CalendarDay) -> CalendarDay? {
        if let date = groups("(?:the )?(\\d{1,2})(?:st|nd|rd|th)", words)?[1].flatMap({ Int($0) }) {
            return (0..<13).lazy.map { on.first.adding(months: $0) }.compactMap { CalendarDay($0.year, $0.month, date) }
                .first { $0 >= on }
        }
        let year = "(?: (\\d{4}|\\d{2}))?"
        let parts: (month: Int?, date: String?, year: String?)
        if let found = groups("(?:the )?(\\d{1,2})(?:st|nd|rd|th)?(?: of)? ([a-z]+)\(year)", words),
            let month = found[2].flatMap({ months[$0] })
        {
            parts = (month, found[1], found[3])
        } else if let found = groups("([a-z]+)(?: the)? (\\d{1,2})(?:st|nd|rd|th)?\(year)", words),
            let month = found[1].flatMap({ months[$0] })
        {
            parts = (month, found[2], found[3])
        } else if let found = groups("(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?", words) {
            parts = (found[1].flatMap { Int($0) }, found[2], found[3])
        } else {
            return nil
        }
        guard let month = parts.month, let date = parts.date.flatMap({ Int($0) }) else { return nil }
        guard let said = parts.year.flatMap({ Int($0) }) else { return next(month, date, on) }
        guard let day = CalendarDay(said < 100 ? 2000 + said : said, month, date) else { return nil }
        return day >= on && day.number - on.number <= furthest ? day : nil
    }

    // MARK: Words

    /// Safe to share: NSCache does its own locking.
    nonisolated(unsafe) private static let made = NSCache<NSString, NSRegularExpression>()

    private static func expression(_ pattern: String) -> NSRegularExpression? {
        if let ready = made.object(forKey: pattern as NSString) { return ready }
        guard let new = try? NSRegularExpression(pattern: pattern) else { return nil }
        made.setObject(new, forKey: pattern as NSString)
        return new
    }

    private static func matches(_ pattern: String, in text: String) -> [Range<String.Index>] {
        expression(pattern)?.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) } ?? []
    }

    /// What each part in brackets matched when `pattern` is the whole text; nil when it isn't.
    private static func groups(_ pattern: String, _ text: String) -> [String?]? {
        expression("^(?:\(pattern))$")?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)).map {
            match in
            (0..<match.numberOfRanges).map { at in Range(match.range(at: at), in: text).map { String(text[$0]) } }
        }
    }
}
