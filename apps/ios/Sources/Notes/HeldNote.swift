import NudgeUI
import SwiftUI
import UIKit

/// iOS's menu on a held note, the UIKit one: SwiftUI's `contextMenu` closes on a tap on the lifted note and says nothing,
/// and that tap opens the note (Tim's board "Hold a note for a quick look", 2026-12-23). Goes over the row, so it takes
/// the row's taps too; a drag still reaches the list and the row's swipe. VoiceOver never finds it: the row has the same
/// choices as actions.
struct HeldNote<Preview: View>: UIViewRepresentable {
    struct Choice {
        let title: String
        let systemImage: String
        var destructive = false
        let action: () -> Void
    }

    let choices: [Choice]
    /// How far the card reaches past the row at each side: the note lifts as wide as its card.
    let cardEdge: CGFloat
    /// A tap on the row in its place.
    let tap: () -> Void
    /// A tap on the lifted note.
    let open: () -> Void
    @ViewBuilder let preview: () -> Preview

    func makeUIView(context: Context) -> Cover { Cover() }

    func updateUIView(_ cover: Cover, context: Context) {
        cover.tap = tap
        cover.open = open
        cover.cardEdge = cardEdge
        cover.menu = { [choices] in
            UIMenu(
                children: choices.map { choice in
                    UIAction(
                        title: choice.title, image: UIImage(systemName: choice.systemImage),
                        attributes: choice.destructive ? .destructive : []
                    ) { _ in choice.action() }
                })
        }
        cover.lifted = { [preview, environment = context.environment] width in
            let lifted = UIHostingController(rootView: preview().frame(width: width).environment(\.self, environment))
            lifted.view.backgroundColor = UIColor(NudgeColor.paper)
            lifted.preferredContentSize = lifted.sizeThatFits(in: CGSize(width: width, height: .infinity))
            return lifted
        }
    }

    final class Cover: UIView, UIContextMenuInteractionDelegate {
        var tap: () -> Void = {}
        var open: () -> Void = {}
        var cardEdge: CGFloat = 0
        var menu: () -> UIMenu = { UIMenu() }
        var lifted: (_ width: CGFloat) -> UIViewController? = { _ in nil }

        init() {
            super.init(frame: .zero)
            accessibilityElementsHidden = true
            addInteraction(UIContextMenuInteraction(delegate: self))
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        }

        required init?(coder: NSCoder) { fatalError("Only made in code") }

        @objc private func tapped() { tap() }

        /// The row with its card's edges.
        private var card: CGRect { bounds.insetBy(dx: -cardEdge, dy: 0) }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
        ) -> UIContextMenuConfiguration? {
            UIContextMenuConfiguration(
                previewProvider: { [lifted, width = card.width] in lifted(width) },
                actionProvider: { [menu] _ in menu() })
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
            highlightPreviewForItemWithIdentifier identifier: any NSCopying
        ) -> UITargetedPreview? { row }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
            dismissalPreviewForItemWithIdentifier identifier: any NSCopying
        ) -> UITargetedPreview? { row }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
            animator: any UIContextMenuInteractionCommitAnimating
        ) {
            animator.preferredCommitStyle = .dismiss
            open()
        }

        /// What lifts and settles: the row as it's drawn in the list, with the card's corners. None once it's deleted.
        private var row: UITargetedPreview? {
            var list = superview
            while let view = list, !(view is UIScrollView) { list = view.superview }
            guard window != nil, let list,
                let words = list.resizableSnapshotView(
                    from: convert(card, to: list), afterScreenUpdates: false, withCapInsets: .zero)
            else { return nil }
            // On the page's colour: a card is see-through in dark, and the row underneath would show too.
            let drawn = UIView(frame: words.bounds)
            drawn.backgroundColor = UIColor(NudgeColor.softPage).resolvedColor(with: traitCollection)
            drawn.addSubview(words)
            let look = UIPreviewParameters()
            look.backgroundColor = .clear
            look.visiblePath = UIBezierPath(roundedRect: drawn.bounds, cornerRadius: NudgeRadius.row)
            return UITargetedPreview(
                view: drawn, parameters: look,
                target: UIPreviewTarget(container: self, center: CGPoint(x: bounds.midX, y: bounds.midY)))
        }
    }
}
