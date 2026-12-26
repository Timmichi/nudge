import NudgeUI
import SwiftUI

/// A note in the list. A tap opens it; a hold lifts it up to read, with Edit, Copy and Delete note under it; swiped left
/// it stops with a red Delete uncovered, as in Apple's Notes, and only a tap on that deletes it (Tim, 2026-12-24).
struct NoteListRow: View {
    /// The day it was written, on the preview.
    let day: String
    let lines: [String]
    let tags: [NoteTag]
    let dates: [NoteDate]
    /// How far the card reaches past the row at each side, so the red reaches the card's edge.
    let cardEdge: CGFloat
    /// This row's Delete is uncovered. The list keeps which one, so there's one at a time.
    @Binding var uncovered: Bool
    /// A tap on the row: opens it, or covers a Delete that's uncovered.
    let tap: () -> Void
    /// A tap on it held up, which always opens it.
    let open: () -> Void
    /// Opens it with the keyboard up, to go on after its last word.
    let edit: () -> Void
    let delete: () async -> Void
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 320
    /// Sliding out: it takes no more taps or swipes.
    @State private var leaving = false

    private typealias Swipe = NudgeMotion.Swipe

    var body: some View {
        NoteRow(words: lines.joined(separator: "\n"), tags: tags, dates: dates, action: tap)
            .overlay {
                HeldNote(choices: choices, cardEdge: cardEdge, tap: tap, open: open) {
                    NotePreview(day: day, words: page, tags: tags, dates: dates)
                }
            }
            // One piece as it slides: without this its words and faces each spring home on their own path.
            .geometryGroup()
            .offset(x: offset)
            .background(alignment: .trailing) {
                DeleteBlock(offset: offset, action: leave).padding(.trailing, -cardEdge)
                    .accessibilityHidden(true, isEnabled: !uncovered)
            }
            .allowsHitTesting(!leaving)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width = $0
            }
            .gesture(
                SidewaysDrag(
                    enabled: !leaving, onBegan: {},
                    onMoved: { offset = NoteSwipe.offset(moved: $0, uncovered: uncovered) },
                    onEnded: { settle(uncovered: NoteSwipe.uncovers(at: offset)) },
                    onCancelled: { settle(uncovered: uncovered) })
            )
            // Another row was swiped, or the list scrolled.
            .onChange(of: uncovered) { _, now in if !leaving { settle(uncovered: now) } }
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

    /// An empty line between each two, so they don't run together.
    private var page: String { lines.joined(separator: "\n\n") }

    /// Every word, also those the row cuts off.
    func copy(to board: UIPasteboard = .general) { board.string = page }

    private func settle(uncovered now: Bool) {
        uncovered = now
        withAnimation(Swipe.back) { offset = NoteSwipe.offset(moved: 0, uncovered: now) }
    }

    /// Slides out of its place, then is deleted. If the delete doesn't go through, the note is back in its place.
    private func leave() {
        leaving = true
        uncovered = false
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

/// Where a note's row sits as it's swiped, and where it stops.
enum NoteSwipe {
    /// Delete's width, uncovered.
    static let room: CGFloat = 84

    /// - Parameters:
    ///   - moved: how far across the finger is from where it went down.
    ///   - uncovered: Delete showed when it went down.
    /// - Returns: how far the row is from its place: never to the right of it, and past Delete it only gives a little.
    static func offset(moved: CGFloat, uncovered: Bool) -> CGFloat {
        let to = min(moved - (uncovered ? room : 0), 0)
        return to < -room ? -room + (to + room) * NudgeMotion.Swipe.pull : to
    }

    /// Let go here, Delete stays uncovered: past half of it.
    static func uncovers(at offset: CGFloat) -> Bool { offset < -room / 2 }
}

/// What a row uncovers as it slides left: a red Delete, to the card's edge. Animatable, so on the way home it follows where
/// the row is.
private struct DeleteBlock: View, Animatable {
    var offset: CGFloat
    let action: () -> Void

    nonisolated var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: NudgeSpace.xs) {
                Image(systemName: "trash.fill").font(.system(size: 20, weight: .semibold))
                Text("Delete").font(NudgeFont.body(13, .bold, relativeTo: .footnote)).dynamicTypeSize(.large)
            }
            .foregroundStyle(NudgeColor.onFill)
            .frame(width: NoteSwipe.room).frame(maxHeight: .infinity)
            // The spring home goes a little past its place.
            .frame(width: max(-offset, 0), alignment: .trailing)
            .background(NudgeColor.swipeDelete)
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
