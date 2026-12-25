import NudgeUI
import SwiftUI

/// A note in the list. A tap opens it; a hold lifts it up to read, with Edit, Copy and Delete note under it; swiped left
/// past the line it slides out and is deleted, looking and moving as a reminder does in the tray (`TrayRow`,
/// `NudgeMotion.Swipe`). Short of the line it springs back.
struct NoteListRow: View {
    /// The day it was written, on the preview.
    let day: String
    let lines: [String]
    let tags: [NoteTag]
    let dates: [NoteDate]
    /// How far the card reaches past the row at each side, so the red reaches the card's edge.
    let cardEdge: CGFloat
    let open: () -> Void
    /// Opens it with the keyboard up, to go on after its last word.
    let edit: () -> Void
    let delete: () async -> Void
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 320
    /// Past the line: letting go deletes it.
    @State private var armed = false
    /// Sliding out: it takes no more taps or swipes.
    @State private var leaving = false

    private typealias Swipe = NudgeMotion.Swipe

    var body: some View {
        NoteRow(words: lines.joined(separator: "\n"), tags: tags, dates: dates, action: open)
            .overlay {
                HeldNote(choices: choices, cardEdge: cardEdge, open: open) {
                    NotePreview(day: day, words: page, tags: tags, dates: dates)
                }
            }
            // One piece as it slides: without this its words and faces each spring home on their own path.
            .geometryGroup()
            .offset(x: offset)
            .background(alignment: .trailing) {
                DeleteBlock(offset: offset, armed: armed).padding(.trailing, -cardEdge)
            }
            .allowsHitTesting(!leaving)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width = $0
            }
            .gesture(
                SidewaysDrag(
                    enabled: !leaving, onBegan: {}, onMoved: slide, onEnded: letGo, onCancelled: springBack)
            )
            // iOS lists the last one here first.
            .accessibilityActions {
                ForEach(choices.reversed(), id: \.title) { Button($0.title, action: $0.action) }
            }
    }

    /// What a held note offers, in this order; VoiceOver reads them as the row's actions.
    private var choices: [HeldNote<NotePreview>.Choice] {
        [
            .init(title: "Edit", systemImage: "pencil", action: edit),
            .init(title: "Copy", systemImage: "doc.on.doc", action: { copy() }),
            .init(title: "Delete note", systemImage: "trash", destructive: true) { Task { await delete() } },
        ]
    }

    /// As on the note's page: an empty line between each two.
    private var page: String { lines.joined(separator: "\n\n") }

    /// Every word, also those the row cuts off.
    func copy(to board: UIPasteboard = .general) { board.string = page }

    /// Follows the finger to the left; a drag to the right leaves the row where it is.
    private func slide(to across: CGFloat) {
        offset = min(across, 0)
        let past = -offset >= width * Swipe.deleteShare
        guard past != armed else { return }
        armed = past
        if past { ReminderFeedback.shared.crossedLine() }
    }

    private func letGo() { if armed { leave() } else { springBack() } }

    private func springBack() {
        armed = false
        withAnimation(Swipe.back) { offset = 0 }
    }

    /// Slides out of its place, then is deleted. If the delete doesn't go through, the note is back in its place.
    private func leave() {
        leaving = true
        ReminderFeedback.shared.deleted()
        withAnimation(Swipe.out) { offset = -width - Swipe.outPast }
        Task {
            try? await Task.sleep(for: Swipe.outTime)
            await delete()
            leaving = false
            offset = 0
        }
    }
}

/// What a row uncovers as it slides left: red to the card's edge, with a bin that pops once the row is past the line.
/// Animatable, so on the way home it follows where the row is.
private struct DeleteBlock: View, Animatable {
    var offset: CGFloat
    let armed: Bool

    nonisolated var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    var body: some View {
        VStack(spacing: NudgeSpace.xs) {
            Image(systemName: "trash.fill").font(.system(size: 20, weight: .semibold))
                .scaleEffect(armed ? 1.25 : 1).animation(NudgeMotion.Swipe.pop, value: armed)
            Text("Delete").font(NudgeFont.body(13, .bold, relativeTo: .footnote)).dynamicTypeSize(.large)
        }
        .foregroundStyle(NudgeColor.onFill)
        .frame(width: 112).frame(maxHeight: .infinity)
        // The spring home goes a little past its place.
        .frame(width: max(-offset, 0), alignment: .trailing)
        .background(NudgeColor.swipeDelete)
        .clipped()
        .accessibilityHidden(true)
    }
}
