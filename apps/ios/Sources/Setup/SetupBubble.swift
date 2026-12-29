import NudgeUI

extension CountsAs {
    /// What you did, in a sentence: "You texted Leo".
    func inASentence(with name: String) -> String {
        switch self {
        case .text: "texted \(name)"
        case .call: "called \(name)"
        case .thinkOfThem: "thought of \(name)"
        case .play: "played with \(name)"
        case .give: "gave \(name) something"
        case .help: "helped \(name)"
        case .meetUp: "met up with \(name)"
        }
    }
}
