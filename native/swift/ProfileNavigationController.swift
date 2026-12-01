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
        guard let edge = interactivePopGestureRecognizer else { return }
        if edge.delegate !== self { edge.delegate = self }
        // A hidden navigation bar can leave UIKit's edge recognizer disabled
        // following stack changes. Reconcile its state from our actual owner.
        let enabled = profile != nil && topViewController === profile && !closing && !theatreCovered
        if edge.isEnabled != enabled { edge.isEnabled = enabled }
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

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer !== interactivePopGestureRecognizer { return true }
        return profileIsSettled && presentedViewController == nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // Competing profile pans (including the vertical SwiftUI scroll view)
        // wait for a leading-edge gesture to fail. Away from the edge this
        // fails immediately, leaving ordinary scrolls and tab swipes intact.
        guard gestureRecognizer === interactivePopGestureRecognizer,
              otherGestureRecognizer is UIPanGestureRecognizer,
              let host = profile?.viewIfLoaded, let target = otherGestureRecognizer.view else { return false }
        return target === host || target.isDescendant(of: host)
    }

    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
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
