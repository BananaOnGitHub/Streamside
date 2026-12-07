import SwiftUI
import UIKit

// One directional recognizer per transcript. Row markers are passive and the
// scroll view keeps its own gesture, keyboard dismissal and live-edge behavior.
@MainActor
final class ChatReplySwipeCoordinator: NSObject, UIGestureRecognizerDelegate {
    private let rows = NSHashTable<ChatReplySwipeRegion.Marker>.weakObjects()
    private weak var scrollView: UIScrollView?
    private weak var currentRow: ChatReplySwipeRegion.Marker?
    private var currentID: String?
    private static let commitDistance: CGFloat = 56
    private lazy var pan: UIPanGestureRecognizer = {
        let recognizer = UIPanGestureRecognizer(target: self, action: #selector(track(_:)))
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = self
        return recognizer
    }()

    func register(_ row: ChatReplySwipeRegion.Marker) {
        guard row.window != nil else { return }
        var ancestor = row.superview
        while let candidate = ancestor {
            if let scroll = candidate as? UIScrollView {
                if scroll !== scrollView {
                    scrollView?.removeGestureRecognizer(pan)
                    scroll.addGestureRecognizer(pan)
                    scrollView = scroll
                }
                rows.add(row)
                return
            }
            ancestor = candidate.superview
        }
    }

    func unregister(_ row: ChatReplySwipeRegion.Marker) {
        rows.remove(row)
        if currentRow === row { currentRow = nil; currentID = nil }
        if rows.allObjects.isEmpty {
            scrollView?.removeGestureRecognizer(pan)
            scrollView = nil
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let scrollView else { return false }
        let point = touch.location(in: scrollView)
        guard scrollView.bounds.contains(point), point.x - scrollView.bounds.minX > 16 else { return false }
        currentRow = rows.allObjects.first { row in
            row.window === scrollView.window && row.isDescendant(of: scrollView) &&
                row.bounds.contains(touch.location(in: row))
        }
        currentID = currentRow?.messageID
        return currentRow != nil
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let scrollView, currentRow != nil else { return false }
        let velocity = pan.velocity(in: scrollView)
        return velocity.x > 1.35 * abs(velocity.y)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // The scroll pan waits for our directional decision. A vertical drag
        // fails the reply recognizer, then scrolls through the usual UIKit path.
        otherGestureRecognizer === scrollView?.panGestureRecognizer
    }

    @objc private func track(_ gesture: UIPanGestureRecognizer) {
        guard let scrollView, let row = currentRow, row.messageID == currentID,
              row.window === scrollView.window else { return }
        let distance = gesture.translation(in: scrollView).x
        switch gesture.state {
        case .began, .changed:
            row.onProgress?(min(max(0, distance), 72))
        case .ended, .cancelled, .failed:
            currentRow = nil; currentID = nil
            row.onProgress?(0)
            if gesture.state == .ended, distance >= Self.commitDistance { row.onReply?() }
        default: break
        }
    }
}

struct ChatReplySwipeRegion: UIViewRepresentable {
    let coordinator: ChatReplySwipeCoordinator
    let messageID: String
    let onProgress: @MainActor (CGFloat) -> Void
    let onReply: @MainActor () -> Void

    func makeUIView(context: Context) -> Marker {
        let view = Marker()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Marker, context: Context) {
        if view.owner !== coordinator {
            view.owner?.unregister(view)
            view.owner = coordinator
        }
        view.messageID = messageID
        view.onProgress = onProgress
        view.onReply = onReply
        coordinator.register(view)
    }

    static func dismantleUIView(_ view: Marker, coordinator: ()) { view.owner?.unregister(view) }

    final class Marker: UIView {
        weak var owner: ChatReplySwipeCoordinator?
        var messageID: String?
        var onProgress: (@MainActor (CGFloat) -> Void)?
        var onReply: (@MainActor () -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { owner?.unregister(self) }
            else { owner?.register(self) }
        }
    }
}

struct ChatReplySwipe: ViewModifier {
    let coordinator: ChatReplySwipeCoordinator
    let messageID: String
    let reply: @MainActor () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var distance: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: reduceMotion ? 0 : distance)
            .background(alignment: .leading) {
                if !reduceMotion, distance > 0 {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 32, height: 32)
                        .opacity(min(1, distance / 48))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background {
                ChatReplySwipeRegion(coordinator: coordinator, messageID: messageID, onProgress: { amount in
                    if amount == 0 && !reduceMotion { withAnimation(.easeOut(duration: 0.18)) { distance = 0 } }
                    else { distance = amount }
                }, onReply: reply)
                .accessibilityHidden(true)
            }
    }
}

// Put the VoiceOver action on the message's existing semantic element.
// Attaching it to the gesture wrapper folds the avatar and padding into
// the text element's accessibility frame.
struct ChatReplyAccessibility: ViewModifier {
    let message: TwitchChatMessage
    let onReply: (@MainActor (TwitchChatMessage) -> Void)?

    @ViewBuilder func body(content: Content) -> some View {
        if let onReply {
            content.accessibilityAction(named: Text("Reply")) { onReply(message) }
        } else {
            content
        }
    }
}
