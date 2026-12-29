import Foundation

/// The server's crisis word list (apps/api/src/rules/crisis.ts: change both), for words typed before there's an account
/// to send them to. It leans towards matching, as there. Both read their tests from Tests/CrisisWords.json.
enum CrisisWords {
    /// Whether it mentions suicide or self-harm. Case, odd apostrophes and dashes, and characters you can't see don't
    /// matter.
    static func match(_ text: String) -> Bool {
        // Such a character can stand inside a word or between two, so the text is read both ways.
        ["", " "].contains { hidden in
            let plain = text.lowercased()
                .swapping(#"\p{DI}"#, for: hidden)
                .swapping("[‘’‛ʼʹʻ′＇`´]", for: "'")
                .swapping(#"\p{Pd}"#, for: "-")
                .swapping(#"\s+"#, for: " ")
            return phrases.contains { plain.range(of: $0, options: .regularExpression) != nil }
        }
    }

    // Myself, yourself, himself, herself, themselves, ourselves; also in two words ("him self"), but not "her
    // self-belief" or "her self confidence".
    private static let notSelf = "(?:esteem|confidence|worth|respect|image|care|doubt|control|belief|discipline)"
    private static let oneself =
        #"(?:my|your|him|her|them|our)sel(?:f|ves)\b"#
        + #"|(?:my|your|him|his|her|them|their|our)[- ]sel(?:f|ves)\b(?!-\w| \#(notSelf))"#
    private static let looks = "(?:new|old|big|little|small|long|nice|framed|family)"
    private static let hungUp =
        "(?:pictures?|paintings?|posters?|photos?|prints?|mirrors?|shelf|shelves|curtains?|lights?|hammocks?|"
        + "swings?|coats?)"

    private static let phrases = [
        #"\bsui[- ]?cid(?!er)"#,
        #"\b(?:kill|kills|killed|killing|hang|hangs|hanged|hanging) (?:\#(oneself))"#,
        // "He hung himself", but not "he hung himself a new picture".
        #"\bhung (?:\#(oneself))(?! (?:up )?(?:an?|some|the|my|your|his|her|their|two|new) (?:\#(looks) ){0,2}\#(hungUp)\b)"#,
        #"\b(?:end|ends|ended|ending|take|takes|took|taking) (?:it all|(?:my|his|her|their|your) (?:own )?li(?:fe|ves))\b"#,
        #"\btaken (?:my|his|her|their|your) (?:own )?li(?:fe|ves)\b"#,
        #"\bend (?:it|things) (?:tonight|today|now|for good)\b"#,
        #"\b(?:(?:want|wants|wanted|going) to|wanna|gonna) (?:die|be dead)\b"#,
        #"\bwish(?:es|ed|ing)? (?:that )?(?:i|you|he|she|they|we) (?:was|were) dead\b"#,
        #"\bbetter off dead\b"#,
        #"\bno reason to live\b"#,
        #"\b(?:don'?t|doesn'?t|do not|does not|didn'?t|did not) (?:want to|wanna) (?:live|be alive|be here anymore|wake up)\b"#,
        #"\bself[- ]?harm"#,
        #"\b(?:cut|cuts|cutting|hurt|hurts|hurting|harm|harms|harming) (?:\#(oneself))"#,
        #"\b(?:cuts|cutting|slit|slits|slitting) (?:my|your|his|her|their) (?:own )?(?:arm|wrist|thigh|leg)s?\b"#,
        // Not "cut his arm" or "cut his leg", which are nearly always an accident.
        #"\bcut (?:my|your|his|her|their) (?:own )?(?:arms|wrists?|thighs?|legs)\b"#,
        #"\boverdos"#,
        // Not "ODd" or "ODed": they read as "odd" and the name Oded.
        #"\bod'(?:d|ed|ing)\b"#,
    ]
}

extension String {
    fileprivate func swapping(_ pattern: String, for new: String) -> String {
        replacingOccurrences(of: pattern, with: new, options: .regularExpression)
    }
}
