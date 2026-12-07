#if NUDGE_TEST_ERROR_BUTTON
    import OpenAPIRuntime

    /// Staging and Debug builds only, never Production (specs/004-today, question G): fills Today with sample bubbles
    /// for your first friends, so Today can be seen before F4 and F5 make real ones.
    enum TodaySamples {
        /// What to say under the Settings row afterwards.
        static func add(using api: Client) async -> String {
            switch try? await api.addSampleBubbles() {
            case .created(let created):
                if case .json(let body) = created.body { return "Added \(body.added). Go back to Today." }
                return "Added. Go back to Today."
            case .conflict: return "Add a friend first."
            default: return "Couldn't reach Nudge. Try again."
            }
        }
    }
#endif
