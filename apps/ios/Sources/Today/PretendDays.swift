#if NUDGE_TEST_ERROR_BUTTON
    import NudgeUI
    import OpenAPIRuntime

    /// Staging and Debug builds only, never Production (specs/006-nudges, item 8): Next day moves your Nudge a day
    /// ahead and runs that night's job, and +7 days does that seven times, one night at a time; Start over clears your
    /// test data and goes back to the real today, since there's no going back a day. Each answers with what to say
    /// under its Settings row.
    enum PretendDays {
        static func nextDay(using api: Client, days: Int = 1) async -> String {
            switch try? await api.nextDay(query: .init(days: days)) {
            case .ok(let ok):
                guard case .json(let body) = ok.body else { return "Moved ahead. Go back to Today." }
                return "It's now \(words(body.today)). Go back to Today for its nudges."
            case .conflict: return sharesBubbles
            case .notFound: return notHere
            // Each night is saved as it goes, so a lost answer (a slow week of AI nudges, a night that failed) may have
            // moved part of the way: tapping again blindly would add a whole week more.
            default: return days == 1 ? "Couldn't reach Nudge. Try again." : partWay
            }
        }

        /// +7 days that got no answer.
        static let partWay =
            "Couldn't reach Nudge, so it may have moved part of the way. Check Today's date before trying again."

        static func startOver(using api: Client) async -> String {
            switch try? await api.startOver() {
            case .ok(let ok):
                let today = if case .json(let body) = ok.body { " It's \(words(body.today)) again." } else { "" }
                return "Cleared your bubbles and catch-ups.\(today) Friends, rhythms and birthdays stayed."
            case .conflict: return sharesBubbles
            case .notFound: return notHere
            // The server may have cleared before the answer was lost, so this never says either way.
            default: return "Couldn't reach Nudge, so Start over may not have finished. Check Today, then try again."
            }
        }

        /// 409 shares_bubbles: test days would reach the other account's Nudge too.
        static let sharesBubbles =
            "You share a bubble with someone else's account, so test days would change their Nudge too. Test with an "
            + "account that shares no bubbles. Everything else still works."

        /// 404: production has no test days (and an account the server doesn't know gets the same answer).
        static let notHere = "This server has no test days. Use Nudge Staging, or the app run from your Mac."

        /// "Sun, Dec 14".
        private static func words(_ day: String) -> String {
            LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
    }
#endif
