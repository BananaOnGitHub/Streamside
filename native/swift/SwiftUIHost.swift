import SwiftUI
import UIKit

// Twitch retains its UIApplication/scene delegates, native bootstrap and window.
@objc(SSNSwiftUIHost)
@MainActor
public final class SSNSwiftUIHost: NSObject {
    private static var window: UIWindow?
    private static var services: NativeServices?
    private static var nativeController: NativeWindowController?
    private static var browsingNavigation: ProfileNavigationController?
    private static var browsingClearance: DockBrowsingClearance?
    private static var dockScroll: DockScrollController?
    private static var authenticationRoot: UIViewController?
    private static var authenticationController: UINavigationController?
    private static var diagnosticsController: UIViewController?
    private static var gestureTarget: SSNSwiftUIHost?
    private static var baseline = false
    private static var playbackPresentation: PlaybackPresentation?
    private static var previewID: UUID?
    private static var profileController: UIViewController? { browsingNavigation?.profile }
    private static var browsingUnobstructed: Bool {
        nativeController?.presentedViewController == nil && browsingNavigation?.presentedViewController == nil &&
            browsingNavigation?.topViewController?.presentedViewController == nil
    }

    @objc public static func rootOwner() -> Int {
        guard let window else { return 0 }
        guard let root = window.rootViewController else { return 3 }
        return root === nativeController ? 1 : 2
    }

    @objc(attachToWindow:)
    public static func attach(to window: UIWindow) {
        guard self.window == nil else { return }
        self.window = window
        let native = SSNNativeBridge.shared().isNativeLaunch()
        // Original startup gets only a later diagnostics gesture. Native account,
        // feed, image cache, haptic engine and clock are not constructed here.
        let services = native ? NativeServices() : nil
        self.services = services
        let target = SSNSwiftUIHost()
        gestureTarget = target
        baseline = !native
        if native, let services {
            retainAuthenticationRoot(window.rootViewController)
            let presentation = PlaybackPresentation()
            playbackPresentation = presentation
            let clearance = DockBrowsingClearance()
            let scroll = DockScrollController()
            let feed = UIHostingController(rootView: FollowedStreamsScreen(services: services, presentation: presentation, clearance: clearance, dockScroll: scroll))
            let navigation = ProfileNavigationController(root: feed)
            browsingNavigation = navigation; browsingClearance = clearance; dockScroll = scroll
            let controller = NativeWindowController(rootView: StreamsideShell(services: services, presentation: presentation,
                dockScroll: scroll, clearance: clearance, navigation: navigation))
            presentation.changed = { [weak controller, weak navigation] mode in
                controller?.setTheatrePresented(mode == .theatre)
                navigation?.setTheatrePresented(mode == .theatre)
            }
            nativeController = controller
            if !SSNInstallWindowOwnership(window, controller) {
                // Keep diagnostics accessible; never claim guarded ownership.
                SSNNavigationEvent(3)
                services.actionUnavailable()
            }
        }
        let gesture = UILongPressGestureRecognizer(target: target, action: #selector(openDiagnostics(_:)))
        gesture.numberOfTouchesRequired = 2
        gesture.minimumPressDuration = 1
        gesture.cancelsTouchesInView = false
        gesture.delaysTouchesBegan = false
        gesture.delaysTouchesEnded = false
        window.addGestureRecognizer(gesture)
        SSNSwiftUIReady()
    }

    // UIKit containment only: no private getter, Swift layout, or controller
    // constructor is called. Do not load donor views to classify a proposed root.
    @objc(retainAuthenticationRoot:)
    public static func retainAuthenticationRoot(_ proposed: UIViewController?) {
        guard let proposed,
              let loginClass = NSClassFromString("_TtC6Twitch23LoggedOutViewController") else { return }
        var pending = [proposed]
        var visited = Set<ObjectIdentifier>()
        while let controller = pending.popLast(), visited.count < 64 {
            guard visited.insert(ObjectIdentifier(controller)).inserted else { continue }
            if controller.isKind(of: loginClass) {
                // Never replace/reparent an active authentication hierarchy.
                if authenticationController == nil { authenticationRoot = proposed }
                services?.canSignIn = authenticationRoot != nil
                return
            }
            pending.append(contentsOf: controller.children)
        }
    }

    static func preparePreview(_ channel: FollowedChannel, source: UIView) -> ContextPreviewSession? {
        guard channel.localTest == nil || Self.services?.localTestsAvailable == true,
              SSNNavigationPermitted(), rootOwner() == 1, channel.isLive, channel.playbackAllowed,
              let services, services.state.session == .authenticated,
              playbackPresentation?.canBrowse == true, profileController == nil, previewID == nil,
              browsingUnobstructed else { return nil }
        return NativeQuickLook.session(channel: channel, services: services, source: source, primary: { playbackPresentation?.previewPrimary }, claim: { id in
            guard SSNNavigationPermitted(), rootOwner() == 1, previewID == nil,
                  playbackPresentation?.canBrowse == true, profileController == nil, services.state.session == .authenticated else { return false }
            // The dock remains the primary; the secondary stays muted until
            // Watch completes and explicitly replaces the primary.
            previewID = id; return true
        }, release: { id in if previewID == id { previewID = nil } }, handoff: { playback in
            beginPlayback(channel, sharedPlayback: playback)
        }, profile: { beginProfile(channel) })
    }

    static func beginPlayback(_ channel: FollowedChannel, sharedPlayback: TheatrePlayback? = nil, fromProfile: Bool = false) -> Bool {
        guard channel.localTest == nil || Self.services?.localTestsAvailable == true,
              SSNNavigationPermitted(), rootOwner() == 1,
              channel.isLive, channel.playbackAllowed,
              let services, services.state.session == .authenticated,
              browsingUnobstructed,
              playbackPresentation?.canBrowse == true, previewID == nil,
              (fromProfile ? browsingNavigation?.profileIsSettled == true && browsingNavigation?.profileIdentity == channel.id
                           : profileController == nil) else { return false }
        guard let presentation = playbackPresentation else { return false }
        let account = services.state.account
        return presentation.open(channel: channel, account: account, shared: sharedPlayback, valid: {
            UIApplication.shared.applicationState == .active && SSNNavigationPermitted() && rootOwner() == 1 &&
            services.state.session == .authenticated && services.state.account == account
        }, prepare: { services.prepareContentGate(channel, playback: $0) })
    }

    static func beginProfile(_ channel: FollowedChannel) -> Bool {
        guard SSNNavigationPermitted(), rootOwner() == 1, let services,
              services.state.session == .authenticated, !channel.channelID.isEmpty,
              browsingUnobstructed, let root = browsingNavigation, let clearance = browsingClearance,
              let scroll = dockScroll, let presentation = playbackPresentation,
              presentation.canBrowse, profileController == nil, previewID == nil else { return false }
        let account = services.state.account
        let controller = NativeProfile.controller(channel: channel, services: services,
            presentation: presentation, clearance: clearance, dockScroll: scroll, close: { [weak root] in
            root?.closeProfile()
        }, watch: { [weak root] playback in
            guard let root, root.profileIsSettled, SSNNavigationPermitted(), rootOwner() == 1,
                  services.state.session == .authenticated, services.state.account == account else { return false }
            return beginPlayback(channel, sharedPlayback: playback, fromProfile: true)
        })
        guard root.transitionCoordinator == nil else { return false }
        return root.openProfile(controller, identity: channel.id)
    }
    static func profileFromTheatre(_ channel: FollowedChannel) {
        guard playbackPresentation?.minimize() == true else { return }
        if let navigation = browsingNavigation, navigation.profile != nil {
            // Return to the same mounted profile. Only an explicit request to
            // view a different channel replaces that profile.
            if navigation.profileIdentity != channel.id {
                _ = navigation.closeProfile { _ = beginProfile(channel) }
            }
        } else { _ = beginProfile(channel) }
    }

    static func expandDock() {
        guard browsingUnobstructed, previewID == nil, let presentation = playbackPresentation,
              let item = presentation.item, item.mode == .docked, !presentation.dockClosing else { return }
        if let navigation = browsingNavigation, navigation.profile != nil, !navigation.profileIsSettled { return }
        // The stage expands over the still-mounted profile. Profile media
        // observes the covered disposition and suspends its muted secondary.
        _ = presentation.expand()
    }

    static func showFollowed() {
        guard browsingUnobstructed, previewID == nil, let scroll = dockScroll,
              playbackPresentation?.dockClosing != true else { return }
        if scroll.compact { scroll.expand() }
        else if let navigation = browsingNavigation, navigation.profile != nil { _ = navigation.closeProfile() }
    }

    public static func beginSignIn() -> Bool {
        guard SSNNavigationPermitted(), rootOwner() == 1,
              services?.state.session == .signedOut,
              authenticationController == nil,
              let root = nativeController, root.presentedViewController == nil,
              let donor = authenticationRoot, donor.parent == nil,
              donor.presentingViewController == nil,
              let target = gestureTarget else { return false }
        // This is Twitch's already-constructed welcome/login coordinator tree.
        // The owned navigation bar provides a way back without claiming to cancel
        // provider work, renew a token, or alter donor authentication state.
        let container = UINavigationController(rootViewController: donor)
        container.modalPresentationStyle = .fullScreen
        donor.navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Close sign-in", style: .plain, target: target, action: #selector(closeSignIn))
        authenticationController = container
        authenticationRoot = nil
        services?.canSignIn = false
        SSNNavigationEvent(1)
        root.present(container, animated: true) { accountStateChanged() }
        return true
    }

    @objc public static func accountStateChanged() {
        services?.reloadSnapshot()
        if let state = services?.state { playbackPresentation?.validateAccount(state) }
        guard let state = services?.state, authenticationController != nil,
              AuthenticationReturn.shouldReturn(session: state.session) else { return }
        finishAuthentication(verified: true)
    }

    private static func finishAuthentication(verified: Bool) {
        guard let controller = authenticationController,
              !controller.isBeingPresented, !controller.isBeingDismissed else { return }
        controller.dismiss(animated: true) {
            // Detach using UIKit's public containment API. Preserve the donor
            // login tree for another attempt while the account is signed out.
            let donor = controller.viewControllers.first
            controller.setViewControllers([], animated: false)
            authenticationController = nil
            authenticationRoot = donor
            services?.canSignIn = donor != nil
            SSNNavigationEvent(verified ? 2 : 4)
            services?.reloadSnapshot()
        }
    }

    @objc private func closeSignIn() { Self.finishAuthentication(verified: false) }

    @objc private func openDiagnostics(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began,
              var presenter = Self.window?.rootViewController else { return }
        if Self.services == nil { Self.services = NativeServices() }
        guard let services = Self.services else { return }
        if Self.diagnosticsController == nil {
            Self.diagnosticsController = UIHostingController(rootView: DiagnosticsView(services: services, baseline: Self.baseline))
        }
        guard let controller = Self.diagnosticsController,
              controller.presentingViewController == nil else { return }
        while let next = presenter.presentedViewController { presenter = next }
        guard !presenter.isBeingPresented, !presenter.isBeingDismissed else { return }
        Self.services?.reloadSnapshot()
        presenter.present(controller, animated: true)
    }
}

// The UIKit window owner contains the persistent stage. Profile transitions
// run on its child navigation controller, below the media and bottom bar.
@MainActor private final class NativeWindowController: UIHostingController<StreamsideShell> {
    private var theatrePresented = false
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        theatrePresented ? .portrait : super.supportedInterfaceOrientations
    }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation {
        theatrePresented ? .portrait : super.preferredInterfaceOrientationForPresentation
    }
    func setTheatrePresented(_ value: Bool) {
        guard theatrePresented != value else { return }
        theatrePresented = value
        setNeedsUpdateOfSupportedInterfaceOrientations()
        if value { viewIfLoaded?.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
    }
}
