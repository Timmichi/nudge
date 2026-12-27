import Foundation
import NudgeUI

extension DayPart {
    /// When it reminds you ("17:00"), as the server has it (rules/part-of-day.ts).
    var remindsAt: String {
        switch self {
        case .morning: "09:00"
        case .afternoon: "13:00"
        case .evening: "17:00"
        }
    }
}
