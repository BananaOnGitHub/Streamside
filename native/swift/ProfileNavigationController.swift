import UIKit

// Browsing navigation remains mounted beneath the root-owned player and bar.
// UIKit still owns profile pushes and interactive pops.
@MainActor final class ProfileNavigationController: UINavigationController, UINavigationControllerDelegate, UIGestureRecognizerDelegate {
    private(set) var profile: UIViewController?
    private(set) var profileIdentity: String?
    private var theatreCovered = false
    var profileIsSettled: Bool {
        guard let profile else { return false }
        return topViewController === profile && !closing && transitionCoordinator == nil && !theatreCovered
    }
    func setTheatrePresented(_ covered: Bool) {
        theatreCovered = covered
        viewIfLoaded?.isUserInteractionEnabled = !covered
        viewIfLoaded?.accessibilityElementsHidden = covered
        synchronizeBackGesture()
    }
    private var closing = false
    private var afterPop: (() -> Void)?
    // The hidden navigation bar and nested SwiftUI scroll hosts repeatedly
    // failed to deliver UIKit's built-in edge callbacks even with its delegate
    // and enabled state reconciled. Own the 24pt edge admission and drive a
    // public UIKit interactive pop; ordinary pushes/button pops stay stock.
    private lazy var edgePan: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panBack(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        pan.isEnabled = false
        return pan
    }()
    var profileBackGesture: UIGestureRecognizer { edgePan }
    private var edgeInteraction: UIPercentDrivenInteractiveTransition?
    private var edgeDirection: CGFloat = 1

    init(root: UIViewController) {
        super.init(rootViewController: root)
        delegate = self
        setNavigationBarHidden(true, animated: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.isUserInteractionEnabled = !theatreCovered
        view.accessibilityElementsHidden = theatreCovered
        view.addGestureRecognizer(edgePan)
        synchronizeBackGesture()
    }

    private func synchronizeBackGesture() {
        guard isViewLoaded else { return }
        // On iOS 26 UIKit also installs a content-wide back pan. The
        // profile already owns interior horizontal gestures for Home/About
        // and social links; preserve only the standard edge-driven pop.
        if #available(iOS 26.0, *) {
            interactiveContentPopGestureRecognizer?.isEnabled = false
        }
        interactivePopGestureRecognizer?.isEnabled = false
        // Do not change a recognizer's enabled flag while it drives an
        // in-flight interaction. didShow reconciles the resulting owner.
        guard edgeInteraction == nil else { return }
        let enabled = profile != nil && topViewController === profile && !closing && !theatreCovered
        if edgePan.isEnabled != enabled { edgePan.isEnabled = enabled }
    }

    func openProfile(_ controller: UIViewController, identity: String? = nil) -> Bool {
        guard !theatreCovered, profile == nil, transitionCoordinator == nil, presentedViewController == nil else { return false }
        profile = controller
        profileIdentity = identity
        pushViewController(controller, animated: true)
        return true
    }

    @discardableResult func closeProfile(completion: (() -> Void)? = nil) -> Bool {
        guard let profile, !closing else { return false }
        closing = true
        afterPop = completion
        // Do not begin another back gesture during a requested close. If an
        // interaction is already in flight, let didShow reconcile its result.
        if transitionCoordinator == nil { synchronizeBackGesture() }
        if transitionCoordinator == nil, topViewController === profile {
            popViewController(animated: true)
        }
        return true
    }

    private var leadingDirection: CGFloat {
        view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === edgePan else { return true }
        guard profileIsSettled, presentedViewController == nil else { return false }
        let point = touch.location(in: view)
        let distance = leadingDirection > 0 ? point.x : view.bounds.width - point.x
        return distance >= 0 && distance <= 24
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === edgePan else { return true }
        let velocity = edgePan.velocity(in: view)
        return profileIsSettled && presentedViewController == nil &&
            velocity.x * leadingDirection > abs(velocity.y) * 1.25
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // Interior touches are immediately declined by shouldReceive. Edge
        // touches give back priority over the profile's nested scroll pans.
        guard gestureRecognizer === edgePan, otherGestureRecognizer is UIPanGestureRecognizer,
              let host = profile?.viewIfLoaded, let target = otherGestureRecognizer.view else { return false }
        return target === host || target.isDescendant(of: host)
    }

    @objc private func panBack(_ pan: UIPanGestureRecognizer) {
        let width = max(1, view.bounds.width)
        switch pan.state {
        case .began:
            guard profileIsSettled, presentedViewController == nil else { return }
            edgeDirection = leadingDirection
            let interaction = UIPercentDrivenInteractiveTransition()
            interaction.completionCurve = .easeOut
            edgeInteraction = interaction
            if popViewController(animated: true) == nil { edgeInteraction = nil }
            else { interaction.update(min(1, max(0, pan.translation(in: view).x * edgeDirection / width))) }
        case .changed:
            edgeInteraction?.update(min(1, max(0, pan.translation(in: view).x * edgeDirection / width)))
        case .ended:
            let progress = min(1, max(0, pan.translation(in: view).x * edgeDirection / width))
            let speed = pan.velocity(in: view).x * edgeDirection
            if progress >= 0.48 || (progress >= 0.18 && speed > 650) { edgeInteraction?.finish() }
            else { edgeInteraction?.cancel() }
        case .cancelled, .failed:
            edgeInteraction?.cancel()
        default: break
        }
    }

    func navigationController(_ navigationController: UINavigationController,
                              animationControllerFor operation: UINavigationController.Operation,
                              from fromVC: UIViewController, to toVC: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        guard operation == .pop, edgeInteraction != nil else { return nil }
        return ProfileBackAnimator(direction: edgeDirection)
    }

    func navigationController(_ navigationController: UINavigationController,
                              interactionControllerFor animationController: UIViewControllerAnimatedTransitioning) -> UIViewControllerInteractiveTransitioning? {
        animationController is ProfileBackAnimator ? edgeInteraction : nil
    }

    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        edgeInteraction = nil
        defer {
            synchronizeBackGesture()
            // Reconcile again after UIKit completes its own didShow processing.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.transitionCoordinator == nil else { return }
                self.synchronizeBackGesture()
            }
        }
        guard let profile else { return }
        if viewController === profile {
            // A close can arrive during a push or a cancelled edge swipe.
            if closing {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.topViewController === self.profile else { return }
                    self.popViewController(animated: true)
                }
            }
        } else if !viewControllers.contains(where: { $0 === profile }) {
            self.profile = nil
            profileIdentity = nil
            closing = false
            let completion = afterPop
            afterPop = nil
            completion?()
        }
    }
}

// UIKit's transition context retains the actual navigation controllers;
// there is no snapshot, fake page, duplicate player, or mid-gesture pop.
// Only the edge-driven pop requests this animator.
@MainActor private final class ProfileBackAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    let direction: CGFloat
    init(direction: CGFloat) { self.direction = direction }
    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval {
        UIAccessibility.isReduceMotionEnabled ? 0.20 : 0.34
    }
    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let from = context.view(forKey: .from), let to = context.view(forKey: .to),
              let toController = context.viewController(forKey: .to) else {
            context.completeTransition(false); return
        }
        let container = context.containerView
        let distance = max(1, container.bounds.width) * direction
        let reduced = UIAccessibility.isReduceMotionEnabled
        let fromTransform = from.transform, toTransform = to.transform
        let fromAlpha = from.alpha
        to.frame = context.finalFrame(for: toController)
        container.insertSubview(to, belowSubview: from)
        if !reduced { to.transform = toTransform.translatedBy(x: -distance * 0.24, y: 0) }
        UIView.animate(withDuration: transitionDuration(using: context), delay: 0, options: .curveLinear) {
            if reduced { from.alpha = 0 }
            else { from.transform = fromTransform.translatedBy(x: distance, y: 0) }
            to.transform = toTransform
        } completion: { _ in
            let cancelled = context.transitionWasCancelled
            if cancelled {
                from.transform = fromTransform
                from.alpha = fromAlpha
                to.transform = toTransform
                to.removeFromSuperview()
            }
            context.completeTransition(!cancelled)
            from.transform = fromTransform
            from.alpha = fromAlpha
            to.transform = toTransform
        }
    }
}
