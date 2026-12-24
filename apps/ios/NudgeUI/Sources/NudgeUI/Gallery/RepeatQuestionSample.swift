import SwiftUI

/// The three questions about something that repeats (spec 016, rules 7 and 8; board "Exploring · repeats and new day, no
/// date strips", frames 8, 10 and 11), and two of them with the longest words. Each is a `NudgeSheet` with its buttons
/// and nothing else, for the gallery, previews and the simulator's screenshots.
struct RepeatQuestionSample: View {
    enum Question: String, CaseIterable, Identifiable {
        case delete = "Delete a repeating reminder"
        case move = "Move a repeating promise"
        case stop = "Stop repeating"
        case longMove = "Move, long words"
        case longStop = "Stop repeating, long words"

        var id: Self { self }

        fileprivate var words: (title: String, message: String) {
            switch self {
            case .delete: ("Delete “Take vitamins”?", "It repeats every day.")
            case .move: ("Move Gym to 7 PM?", "Gym with Priya is every Tuesday at 6 PM.")
            case .stop:
                (
                    "Stop repeating Gym with Priya?",
                    "Today's promise stays. The Tuesdays after it go, and nothing counts against you."
                )
            case .longMove:
                (
                    "Move Read the bible together to 10:30 AM?",
                    "Read the bible together with Priya, Noah and Sam is every 2 weeks on Mon, Wed, Fri at 9 AM."
                )
            case .longStop:
                (
                    "Stop repeating Read the bible together with Priya, Noah and Sam?",
                    "Today's promise stays. The ones after it go, and nothing counts against you."
                )
            }
        }
    }

    let question: Question

    var body: some View {
        NudgeSheet(title: question.words.title, message: question.words.message) {
            RepeatQuestionButtons(question: question)
        }
    }
}

/// A question's buttons. On their own for the snapshot tests, which can't draw a sheet.
struct RepeatQuestionButtons: View {
    let question: RepeatQuestionSample.Question

    var body: some View {
        VStack(spacing: NudgeSheetSpace.buttonGap) {
            switch question {
            case .delete:
                NudgeButton("Just today's", detail: "Tomorrow's still comes", kind: .choice) {}
                NudgeButton("Stop repeating", detail: "Today's and every later one go", kind: .choice) {}
                NudgeButton("Cancel", kind: .quiet) {}
            case .move:
                NudgeButton("Just Tue Nov 24", detail: "Dec 1 and later stay at 6 PM", kind: .choice) {}
                NudgeButton("Every Tuesday from now", detail: "Today's moves to 7 PM too", kind: .choice) {}
                NudgeButton("Cancel", kind: .quiet) {}
            case .longMove:
                NudgeButton("Just Wed Dec 30", detail: "Jan 1 and later stay at 9 AM", kind: .choice) {}
                NudgeButton(
                    "Every 2 weeks on Mon, Wed, Fri from now", detail: "Today's moves to 10:30 AM too", kind: .choice
                ) {}
                NudgeButton("Cancel", kind: .quiet) {}
            case .stop, .longStop:
                NudgeButton("Stop repeating", kind: .stop) {}
                NudgeButton("Keep it", kind: .choice) {}
            }
        }
    }
}

/// The new buttons, for the snapshot tests: a choice between two, one with long words, and Stop repeating.
struct RepeatQuestionStates: View {
    var body: some View {
        VStack(spacing: NudgeSpace.xxl) {
            RepeatQuestionButtons(question: .move)
            RepeatQuestionButtons(question: .longMove)
            RepeatQuestionButtons(question: .stop)
        }
    }
}

/// A button for each question, opening its sheet.
struct RepeatQuestionOpeners: View {
    var body: some View {
        VStack(spacing: NudgeSpace.m) {
            ForEach(RepeatQuestionSample.Question.allCases) { Opener(question: $0) }
        }
    }

    private struct Opener: View {
        let question: RepeatQuestionSample.Question
        @State private var shown = false

        var body: some View {
            NudgeButton(question.rawValue, kind: .outlined) { shown = true }
                .nudgeSheet(isPresented: $shown) { RepeatQuestionSample(question: question) }
        }
    }
}

#Preview("A repeat's questions") {
    RepeatQuestionPreview()
}

#Preview("A repeat's questions, dark") {
    RepeatQuestionPreview().preferredColorScheme(.dark)
}

#Preview("A repeat's questions, largest text") {
    RepeatQuestionPreview().dynamicTypeSize(.accessibility5)
}

/// The buttons, then one for each question that opens its sheet.
private struct RepeatQuestionPreview: View {
    var body: some View {
        ScrollView {
            VStack(spacing: NudgeSpace.xxl) {
                RepeatQuestionStates()
                RepeatQuestionOpeners()
            }
            .padding(NudgeSpace.page)
        }
        .nudgeSky()
    }
}
