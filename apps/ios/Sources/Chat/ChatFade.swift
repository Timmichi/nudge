import NudgeUI
import SwiftUI

/// How the chat's words dim as they near the title and the box (spec 010, "Soft glass at the edges"). iOS's soft edge
/// alone left them readable there. Eased, so it doesn't show where the dimming starts or ends.
struct ChatFade {
    /// From where a line is gone to where it's whole.
    let height: CGFloat
    /// How much of that is behind the header or the box's bar, in the gap before its words or box.
    let under: CGFloat

    static let top = ChatFade(height: 40, under: NudgeSpace.l)
    /// All of it behind the ⌄ button's row, which is empty until you scroll up: the words go on nearly to the box.
    static let bottom = ChatFade(height: 48, under: 48)

    /// The room the chat keeps at this end, so at rest its first or last line is whole.
    var room: CGFloat { height - under }

    /// How much of a line shows, by how far it is from where it's gone.
    func shows(_ distance: CGFloat) -> CGFloat {
        let part = min(max(distance / height, 0), 1)
        return part * part * (3 - 2 * part)
    }

    var stops: [Gradient.Stop] {
        stride(from: 0, through: 1, by: 0.125).map { .init(color: .black.opacity(shows($0 * height)), location: $0) }
    }
}
