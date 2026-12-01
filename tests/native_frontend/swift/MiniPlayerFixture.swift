import SwiftUI
import UIKit

// The production dock scene, scroll observer and playback owner with one real
// UIKit display surface. The SDK itself is the existing synthetic facade.
@MainActor struct MiniPlayerFixture: View {
    @StateObject private var presentation = PlaybackPresentation()
    @StateObject private var scroll = DockScrollController()
    @StateObject private var clearance = DockBrowsingClearance()
    @State private var navigation: ProfileNavigationController?
    @State private var parentID: ObjectIdentifier?
    @State private var observedItemID: UUID?
    @State private var profilePreviewSuspended = false
    @State private var profileWatchTransferred = false
    @State private var sameSurface = true
    @State private var retired = false
    @State private var closingBeforeRetirement = false
    @State private var surfaceAttached = false
    @State private var mediaSize = CGSize.zero
    @State private var sampledViewport: CGSize?
    @State private var viewportUnchanged = true
    @FocusState private var composerFocused: Bool
    @State private var draft = ""
    private let account = StreamsideAccount(username: "fixture", displayName: "Fixture")
    private var channel: FollowedChannel {
        var row = FollowedChannel(username: "fixture_live", displayName: "Fixture stream")
        row.isLive = true; return row
    }
    private var ownership: String {
        guard let item = presentation.item, let native = item.playback.native else { return retired ? "Stream retired" : "Idle" }
        return "Starts: \(native.startCount); same surface: \(observedItemID == item.id && sameSurface && surfaceAttached ? "yes" : "no")"
    }
    var body: some View {
        let itemID = presentation.item?.id
        GeometryReader { viewport in
            PlaybackDockScene(mode: presentation.item?.mode, aspectRatio: presentation.aspectRatio, showBar: true,
                              compact: scroll.compact, closing: presentation.dockClosing, showTabs: { if !presentation.dockClosing { scroll.expand() } },
                              expand: { _ = presentation.expand() }, stop: { _ = presentation.requestDockStop() },
                              finishStop: { if let itemID { finishStop(id: itemID) } }) { reserved in
                if let navigation {
                    DockBrowsingNavigation(controller: navigation, clearance: clearance, reserved: reserved)
                        .ignoresSafeArea()
                }
            } video: {
                if let item = presentation.item, let native = item.playback.native {
                    ZoomedPlayerSurface(surface: native.view, zoom: item.playback.zoom)
                        .id(item.id)
                        .task(id: item.id) {
                            guard presentation.item?.id == item.id else { return }
                            if observedItemID != item.id {
                                observedItemID = item.id
                                parentID = nil; sameSurface = true; surfaceAttached = false
                            }
                            // Verify the *actual* UIView remains in the same container,
                            // not just that a model identifier stays constant.
                            while !Task.isCancelled && presentation.item?.id == item.id {
                                if let parent = native.view.superview, native.view.window != nil {
                                    let id = ObjectIdentifier(parent)
                                    if let parentID, parentID != id { sameSurface = false }
                                    if parentID == nil { parentID = id }
                                    if !surfaceAttached { surfaceAttached = true }
                                    let size = native.view.bounds.size
                                    if abs(size.width - mediaSize.width) > 0.5 || abs(size.height - mediaSize.height) > 0.5 { mediaSize = size }
                                }
                                do { try await Task.sleep(nanoseconds: 30_000_000) } catch { return }
                            }
                        }
                }
            } theatre: { videoSize, width in
                VStack(spacing: 0) {
                    TheatreVideoSlot(size: videoSize) {
                        PlayerCanvas(zoom: presentation.item?.playback.zoom, toggleControls: {}) {
                            VStack {
                                HStack {
                                    Button { composerFocused = false; _ = presentation.minimize() } label: {
                                        Image(systemName: "chevron.down").font(.title3).padding(10)
                                            .foregroundStyle(.white).background(.black.opacity(0.6), in: Circle())
                                    }.padding(12).accessibilityLabel("Minimize stream").accessibilityIdentifier("dock.fixture.minimize")
                                    Spacer()
                                }
                                Spacer()
                            }
                        }
                    }
                    TheatreInfoStrip(width: width, compact: composerFocused) {
                        Text("Fixture theatre").font(.headline)
                            .accessibilityIdentifier("dock.fixture.geometry")
                            .accessibilityValue(abs(mediaSize.width - videoSize.width) < 2 && abs(mediaSize.height - videoSize.height) < 2 ? "Video matches header" : "Video does not match header")
                    } title: {
                        Text("Fixture stream title with more detail").font(.subheadline)
                            .lineLimit(composerFocused ? 1 : 2).accessibilityIdentifier("dock.fixture.title")
                    } status: {
                        Text("Fixture live status").font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("dock.fixture.status")
                    }
                    .animation(.easeInOut(duration: 0.28), value: composerFocused)
                    Text(ownership).accessibilityIdentifier("dock.fixture.ownership")
                    if profilePreviewSuspended { Text("Profile preview suspended") }
                    if profileWatchTransferred { Text("Profile Watch transferred same player") }
                    Spacer()
                    TextField("Fixture composer", text: $draft).textFieldStyle(.roundedBorder)
                        .focused($composerFocused).accessibilityIdentifier("dock.fixture.composer").padding(8)
                    Button("Dismiss fixture keyboard") { composerFocused = false }.padding(.bottom, 6)
                }
            }
            // Exercise the same short viewport even on hosted simulators with a
            // connected hardware keyboard. A real software keyboard can reduce it further.
            .frame(height: composerFocused ? min(viewport.size.height, 420) : viewport.size.height)
            .onAppear { installNavigation() }
            .onChange(of: presentation.item?.mode) { _ in
                scroll.expand(); composerFocused = false
                sampledViewport = nil; viewportUnchanged = true
            }
            .onChange(of: presentation.dockClosing) { closing in
                if closing, let player = presentation.item?.playback.native {
                    closingBeforeRetirement = player.phase == 3 && player.isMuted
                }
            }
        }
    }
    private func installNavigation() {
        guard navigation == nil else { return }
        let feed = UIHostingController(rootView: DockFixtureFeed(presentation: presentation, clearance: clearance, scroll: scroll,
            sameSurface: $sameSurface, surfaceAttached: $surfaceAttached, observedItemID: $observedItemID, retired: $retired,
            sampledViewport: $sampledViewport, viewportUnchanged: $viewportUnchanged,
            open: open, openProfile: openProfile, preview: preview, observeViewport: observeViewport))
        let browser = ProfileNavigationController(root: feed)
        presentation.changed = { [weak browser] mode in browser?.setTheatrePresented(mode == .theatre) }
        navigation = browser
    }
    private func openProfile() {
        guard let navigation else { return }
        var profileChannel = FollowedChannel(username: "fixture_profile", displayName: "Fixture profile")
        profileChannel.isLive = true
        let profile = UIHostingController(rootView: DockFixtureProfile(presentation: presentation, channel: profileChannel,
            previewSuspended: $profilePreviewSuspended, close: { [weak navigation] in navigation?.closeProfile() }, watch: { [weak navigation] player in
                guard navigation?.profileIsSettled == true else { return false }
                let old = presentation.item?.playback
                let detached = player?.native?.view.superview == nil
                let accepted = presentation.open(channel: profileChannel, account: account, shared: player,
                                                 valid: { true }, prepare: { _ in })
                if accepted, let player, old !== player {
                    profileWatchTransferred = detached && old?.phase == 0 && presentation.item?.playback === player &&
                        player.phase == 3 && player.native?.startCount == 1 && !player.muted
                }
                return accepted
            }))
        _ = navigation.openProfile(profile, identity: profileChannel.id)
    }
    private func preview(_ source: UIView) -> ContextPreviewSession? {
        guard let primary = presentation.previewPrimary, let sourceWindow = source.window else { return nil }
        let secondary = TheatrePlayback(channel: "fixture_preview", preview: true)
        secondary.native?.view.backgroundColor = .systemIndigo
        secondary.updatePreviewBudget(primary: primary)
        let width = min(330, sourceWindow.bounds.width - 32)
        let content = UIHostingController(rootView: QuickLookPanel(width: width, detailsHeight: 110) {
            if let native = secondary.native { PassivePlayerSurface(surface: native.view) }
        } details: {
            DockFixtureOverlap(primary: primary, secondary: secondary)
        })
        let controller = QuickLookController(content: content, size: CGSize(width: width, height: width * 9 / 16 + 110))
        return ContextPreviewSession(controller: controller, claim: { _ in true }, release: { _ in }, valid: { true },
            start: secondary.start, stop: secondary.stop, handoff: {
                var channel = FollowedChannel(username: "fixture_preview", displayName: "Fixture preview")
                channel.isLive = true
                return presentation.open(channel: channel, account: account, shared: secondary, valid: { true }, prepare: { _ in })
            })
    }
    private func observeViewport(_ sample: CGSize) {
        guard sample.height > 0 else { return }
        if let previous = sampledViewport {
            if abs(previous.width - sample.width) > 1 || abs(previous.height - sample.height) > 1 {
                viewportUnchanged = false
            }
        } else { sampledViewport = sample }
    }
    private func open() {
        retired = false; closingBeforeRetirement = false; parentID = nil; sameSurface = true; surfaceAttached = false
        guard presentation.open(channel: channel, account: account, valid: { true }, prepare: { _ in }),
              let native = presentation.item?.playback.native else { return }
        native.view.backgroundColor = .systemTeal
        // A known edge patch on the actual UIKit media: zoom must crop it,
        // not stretch the player controls or resize its native host.
        let stripe = UIView()
        stripe.backgroundColor = .yellow
        stripe.translatesAutoresizingMaskIntoConstraints = false
        native.view.addSubview(stripe)
        NSLayoutConstraint.activate([
            stripe.leadingAnchor.constraint(equalTo: native.view.leadingAnchor),
            stripe.topAnchor.constraint(equalTo: native.view.topAnchor),
            stripe.bottomAnchor.constraint(equalTo: native.view.bottomAnchor),
            stripe.widthAnchor.constraint(equalTo: native.view.widthAnchor, multiplier: 0.12)
        ])
        native.videoAspectRatio = 4.0 / 3.0
        presentation.item?.playback.update()
    }
    private func finishStop(id: UUID) {
        let player = presentation.item?.playback.native
        presentation.finishDockStop(id: id); retired = player?.phase == 0 && closingBeforeRetirement
    }
}

// Exercise the same nested UIKit navigation and shared clearance as the app.
@MainActor private struct DockFixtureFeed: View {
    @ObservedObject var presentation: PlaybackPresentation
    @ObservedObject var clearance: DockBrowsingClearance
    let scroll: DockScrollController
    @Binding var sameSurface: Bool
    @Binding var surfaceAttached: Bool
    @Binding var observedItemID: UUID?
    @Binding var retired: Bool
    @Binding var sampledViewport: CGSize?
    @Binding var viewportUnchanged: Bool
    let open: () -> Void
    let openProfile: () -> Void
    let preview: (UIView) -> ContextPreviewSession?
    let observeViewport: (CGSize) -> Void
    private var ownership: String {
        guard let item = presentation.item, let native = item.playback.native else { return retired ? "Stream retired" : "Idle" }
        return "Starts: \(native.startCount); same surface: \(observedItemID == item.id && sameSurface && surfaceAttached ? "yes" : "no")"
    }
    var body: some View {
        NavigationStack {
            List {
                Button("Open fixture stream", action: open).accessibilityIdentifier("dock.fixture.open")
                Button("Open dock fixture profile", action: openProfile)
                ThumbnailActions(image: nil, label: "Preview dock fixture stream", open: {}, preview: preview)
                    .frame(width: 150, height: 84)
                ForEach(1...42, id: \.self) { index in Text("Fixture followed channel \(index)").frame(height: 44) }
                if clearance.height > 0 { DockFeedClearance(height: clearance.height) }
            }
            .listStyle(.plain)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 2) {
                    Text(ownership).accessibilityIdentifier("dock.fixture.ownership")
                    Text(sampledViewport == nil ? "Viewport not sampled" : viewportUnchanged ? "Viewport unchanged" : "Viewport changed")
                        .accessibilityIdentifier("dock.fixture.feed-viewport")
                }.font(.caption).padding(6).frame(maxWidth: .infinity)
                    .background(Color(uiColor: .systemBackground))
            }
            .modifier(DockScrollObserver(enabled: presentation.item?.mode == .docked && !presentation.dockClosing, state: scroll,
                                         sampleViewport: observeViewport))
            .navigationTitle("Followed Streams").navigationBarTitleDisplayMode(.inline)
        }
    }
}

@MainActor private struct DockFixtureProfile: View {
    @ObservedObject var presentation: PlaybackPresentation
    let channel: FollowedChannel
    @Binding var previewSuspended: Bool
    let close: () -> Void
    let watch: (TheatrePlayback?) -> Bool
    @StateObject private var media = ProfilePreviewLifetime()
    @State private var remembered = false
    @State private var allocations = 0
    private var disposition: ProfilePlaybackDisposition { presentation.profileDisposition(for: channel) }

    var body: some View {
        VStack(spacing: 14) {
            Button("Close dock fixture profile", action: close)
            Button(remembered ? "Profile state retained" : "Remember profile state") { remembered = true }
            Text("Profile preview starts: \(allocations)")
            if disposition == .alreadyPlaying {
                ProfilePlayingNotice { _ = watch(nil) }
            } else if disposition == .preview, let secondary = media.playback {
                if let primary = presentation.previewPrimary { DockFixtureOverlap(primary: primary, secondary: secondary) }
                if let native = secondary.native {
                    Button {
                        if !media.watch(detach: { $0.native?.view.removeFromSuperview() }, action: { watch($0) }) { reconcile() }
                    } label: {
                        PassivePlayerSurface(surface: native.view).frame(width: 170, height: 96).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Watch profile fixture video")
                }
            }
            Spacer()
        }
        .padding()
        .onAppear { reconcile() }
        .onDisappear { media.suspend() }
        .onChange(of: disposition) { _ in reconcile() }
    }

    private func reconcile() {
        if disposition == .preview {
            media.start(allowed: true) {
                allocations += 1
                let secondary = TheatrePlayback(channel: channel.username, preview: true)
                secondary.native?.view.backgroundColor = .systemPurple
                secondary.native?.videoAspectRatio = 4.0 / 3.0
                secondary.updatePreviewBudget(primary: presentation.previewPrimary)
                return secondary
            }
            media.playback?.update()
        } else {
            let old = media.playback
            media.suspend()
            if disposition == .covered, let old { previewSuspended = old.phase == 0 && media.playback == nil }
        }
    }
}

@MainActor private struct DockFixtureOverlap: View {
    @ObservedObject var primary: TheatrePlayback
    @ObservedObject var secondary: TheatrePlayback
    var body: some View {
        Text(primary.phase == 3 && !primary.muted && primary.native?.startCount == 1 &&
             primary.native?.view.window != nil && secondary.phase == 3 && secondary.muted &&
             secondary.native?.previewQualityLimit == 360 ? "Primary playing; secondary muted" : "Concurrent playback unavailable")
    }
}
