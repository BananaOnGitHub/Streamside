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

struct PlayerCanvas<Controls: View>: View {
    let surface: UIView?
    let toggleControls: () -> Void
    let controls: () -> Controls
    init(surface: UIView? = nil, toggleControls: @escaping () -> Void, @ViewBuilder controls: @escaping () -> Controls) {
        self.surface = surface; self.toggleControls = toggleControls; self.controls = controls
    }
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if let surface { PassivePlayerSurface(surface: surface).allowsHitTesting(false) }
                // Sibling of the controls, not an ancestor gesture attached to
                // the representable/overlay. Only unoccupied video space taps it.
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(perform: toggleControls)
                    .accessibilityLabel("Show or hide player controls")
                    .accessibilityIdentifier("player.video")
                    .accessibilityAddTraits(.isButton)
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
