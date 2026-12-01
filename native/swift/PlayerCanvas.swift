import SwiftUI
import UIKit

// The media view is display-only. It must never participate in input routing,
// including when its internal video/ad renderer changes size or adds subviews.
@MainActor struct PassivePlayerSurface: UIViewRepresentable {
    let surface: UIView
    var topCornerRadius: CGFloat = 0

    @MainActor final class Coordinator {
        private weak var installed: UIView?

        func attach(_ surface: UIView, to container: UIView) {
            // Update when SwiftUI reuses the host for another playback item.
            // If the same view was deliberately detached for transfer, the
            // retiring profile host must not reclaim it on a late update.
            guard installed !== surface else { return }
            if let installed, installed.superview === container { installed.removeFromSuperview() }
            installed = surface
            surface.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(surface)
            NSLayoutConstraint.activate([
                surface.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                surface.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                surface.topAnchor.constraint(equalTo: container.topAnchor),
                surface.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        container.clipsToBounds = true
        container.layer.cornerCurve = .continuous
        container.layer.cornerRadius = topCornerRadius
        container.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        container.isUserInteractionEnabled = false
        context.coordinator.attach(surface, to: container)
        return container
    }
    func updateUIView(_ view: UIView, context: Context) {
        view.layer.cornerRadius = topCornerRadius
        context.coordinator.attach(surface, to: view)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }
}

// Transform only the existing passive video. Its layout bounds, clipping
// host and player identity remain unchanged, as do the overlaid hit targets.
struct ZoomedPlayerSurface: View {
    let surface: UIView
    @ObservedObject var zoom: PlayerZoomState
    var body: some View {
        GeometryReader { viewport in
            let transform = zoom.transform
            PassivePlayerSurface(surface: surface)
                .frame(width: viewport.size.width, height: viewport.size.height)
                .scaleEffect(transform.scale)
                .offset(x: viewport.size.width * transform.offset.x, y: viewport.size.height * transform.offset.y)
        }
        .clipped()
        .allowsHitTesting(false)
    }
}

// The gesture surface is a sibling of the controls, not their ancestor.
// UIKit handles pinch centroids on every supported iOS version, and one
// finger can explore a zoomed video without triggering a player-controls tap.
@MainActor private struct PlayerZoomInput: UIViewRepresentable {
    @ObservedObject var zoom: PlayerZoomState
    let toggleControls: () -> Void

    final class TouchView: UIView {
        var activate: () -> Void = {}
        override func accessibilityActivate() -> Bool { activate(); return true }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var zoom: PlayerZoomState
        var toggleControls: () -> Void
        private var start = PlayerZoomTransform()
        private var centroid = CGPoint.zero

        init(zoom: PlayerZoomState, toggleControls: @escaping () -> Void) {
            self.zoom = zoom; self.toggleControls = toggleControls
        }

        func install(on view: TouchView) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            tap.require(toFail: pinch)
            tap.require(toFail: pan)
            view.addGestureRecognizer(tap); view.addGestureRecognizer(pinch); view.addGestureRecognizer(pan)
        }

        @objc private func tapped() { toggleControls() }
        @objc func resetZoom(_ action: UIAccessibilityCustomAction) -> Bool { zoom.reset(); return true }

        private func normalized(_ location: CGPoint, in view: UIView) -> CGPoint {
            CGPoint(x: location.x / max(1, view.bounds.width) - 0.5,
                    y: location.y / max(1, view.bounds.height) - 0.5)
        }

        @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
            guard let view = recognizer.view else { return }
            switch recognizer.state {
            case .began:
                start = zoom.transform
                centroid = normalized(recognizer.location(in: view), in: view)
                recognizer.scale = 1
            case .changed, .ended:
                // UIPinch may end with one or zero fingers. The last changed
                // centroid is valid; don't jump toward the remaining finger.
                if recognizer.numberOfTouches >= 2 {
                    zoom.update(start.pinched(by: recognizer.scale, from: centroid,
                                              to: normalized(recognizer.location(in: view), in: view)))
                }
            default: break
            }
        }

        @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            switch recognizer.state {
            case .began: start = zoom.transform
            case .changed, .ended:
                let delta = recognizer.translation(in: view)
                zoom.update(start.panned(by: CGPoint(x: delta.x / max(1, view.bounds.width),
                                                    y: delta.y / max(1, view.bounds.height))))
            default: break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            !(gestureRecognizer is UIPanGestureRecognizer) || zoom.transform.scale > 1
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(zoom: zoom, toggleControls: toggleControls) }
    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = true
        view.accessibilityTraits = .button
        view.accessibilityIdentifier = "player.video"
        view.accessibilityLabel = "Show or hide player controls"
        view.accessibilityHint = "Pinch to zoom video, up to four times"
        context.coordinator.install(on: view)
        return view
    }
    func updateUIView(_ view: TouchView, context: Context) {
        context.coordinator.zoom = zoom
        context.coordinator.toggleControls = toggleControls
        view.activate = toggleControls
        let value = String(format: "%.2fx", Double(zoom.transform.scale))
        if view.accessibilityValue != value { view.accessibilityValue = value }
        if zoom.transform.scale > 1 {
            if view.accessibilityCustomActions?.isEmpty != false {
                view.accessibilityCustomActions = [
                    UIAccessibilityCustomAction(name: "Reset video zoom", target: context.coordinator,
                                                selector: #selector(Coordinator.resetZoom(_:)))
                ]
            }
        } else if view.accessibilityCustomActions?.isEmpty == false {
            view.accessibilityCustomActions = nil
        }
    }
}

struct PlayerCanvas<Controls: View>: View {
    let surface: UIView?
    let zoom: PlayerZoomState?
    let toggleControls: () -> Void
    let controls: () -> Controls
    init(surface: UIView? = nil, zoom: PlayerZoomState? = nil, toggleControls: @escaping () -> Void, @ViewBuilder controls: @escaping () -> Controls) {
        self.surface = surface; self.zoom = zoom; self.toggleControls = toggleControls; self.controls = controls
    }
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if let surface {
                    if let zoom { ZoomedPlayerSurface(surface: surface, zoom: zoom) }
                    else { PassivePlayerSurface(surface: surface).allowsHitTesting(false) }
                }
                // Only unoccupied video space receives these gestures.
                if let zoom {
                    PlayerZoomInput(zoom: zoom, toggleControls: toggleControls)
                } else {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture(perform: toggleControls)
                        .accessibilityLabel("Show or hide player controls")
                        .accessibilityIdentifier("player.video")
                        .accessibilityAddTraits(.isButton)
                }
                // Keep the overlay's layout owner alive so each region can
                // animate persistent control opacity/position through both directions.
                controls()
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
    }
}
