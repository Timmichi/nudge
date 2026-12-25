extension NotePage.Line {
    /// The line with the words typed since it was saved. Its tags and dates are the ones the server's own code will find
    /// in them (`NoteNames`, `NoteDates`), so they show while you type and stay when the save answers.
    func typed(_ words: String, friends: [FriendItem]) -> Self {
        guard words != text else { return self }
        let before = Found(in: text, writtenOn: writtenOn, friends: friends)
        let now = Found(in: words, writtenOn: writtenOn, friends: friends)
        var line = self
        line.text = words
        // Kept or added by hand. One found in the old words and gone from the line was taken off by hand.
        let yours = tags.filter { $0.state == "you" }
        let hasTag = { (friend: String) in tags.contains { $0.friendId == friend } }
        let named = now.names.friendIds.filter { friend in
            !yours.contains { $0.friendId == friend } && (hasTag(friend) || !before.names.friendIds.contains(friend))
        }
        line.tags = yours + named.map { .init(friendId: $0, state: "auto") }
        line.unsure = now.names.unsure.filter { maybe in
            let answered =
                !unsure.contains { $0.said == maybe.said } && before.names.unsure.contains { $0.said == maybe.said }
            return !answered && !line.tags.contains { maybe.friendIds.contains($0.friendId) }
        }
        line.me = me == "you" ? me : nil
        line.dates = dates(from: before.dates, to: now.dates)
        return line
    }

    /// The dates in the new words, but for one taken off by hand, then those picked by hand: at most two.
    private func dates(from before: [LineDate], to now: [LineDate]) -> [LineDate] {
        let said = now.compactMap { date in
            dates.first { $0.isSame(as: date) } ?? (before.contains { $0.isSame(as: date) } ? nil : date)
        }
        let picked = dates.filter { date in
            !before.contains { $0.isSame(as: date) } && !said.contains { $0.isSame(as: date) }
        }
        return (said + picked).prefix(2).enumerated().map { $1.at($0 + 1) }
    }

    /// What the phone finds in a line's words.
    private struct Found {
        /// The server cuts a longer line in pieces, so only its start is looked through at each letter.
        static let most = 2_000
        let names: NoteNames.Found
        let dates: [LineDate]

        init(in words: String, writtenOn: String, friends: [FriendItem]) {
            let words = String(words.prefix(Self.most))
            names = NoteNames.found(in: words, friends: friends)
            dates = NoteDates.found(in: words, writtenOn: writtenOn)
        }
    }
}

extension NotePage.Line.LineDate {
    /// The same days, wherever they are on the line and however sure.
    fileprivate func isSame(as other: Self) -> Bool { on == other.on && until == other.until && span == other.span }

    /// The same date in another place on the line.
    fileprivate func at(_ place: Int) -> Self { Self(place: place, on: on, until: until, span: span, sure: sure) }
}
