import SwiftUI
import UIKit

@MainActor private struct NativeProfileBackend: ChannelProfileBackend {
    let valid: () -> Bool
    func request(channelID: String, operation: ProfileOperation, setting: String) async throws -> [String: Any] {
        let request = SSNProfileRequest(channelID: channelID, operation: operation.rawValue, setting: setting)
        defer { request.cancel() }
        while !Task.isCancelled {
            guard valid() else { throw CancellationError() }
            request.poll()
            if request.phase == 1 { return request.result }
            if request.phase != 0 { throw CocoaError(.coderReadCorrupt) }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw CancellationError()
    }
}

private struct ProfileLivePreview: View {
    @ObservedObject var playback: TheatrePlayback
    let watch: () -> Void
    let primary: () -> TheatrePlayback?
    var body: some View {
        VStack(spacing: 10) {
            Color.black.aspectRatio(16.0 / 9.0, contentMode: .fit).overlay {
                if let gate = playback.contentGate { MarkedContentWarning(gate: gate) }
                else if playback.localTest != nil { LocalTestMedia() }
                else if let native = playback.native {
                    PassivePlayerSurface(surface: native.view, topCornerRadius: 16)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "speaker.slash.fill").font(.caption2).padding(6)
                                .background(.black.opacity(0.5), in: Capsule()).padding(8)
                                .foregroundStyle(.white).allowsHitTesting(false)
                        }
                        .contentShape(Rectangle()).onTapGesture(perform: watch)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            if playback.contentGate == nil {
                PreviewPlaybackStatus(phase: playback.phase, message: playback.message)
                Button(action: watch) { Label("Watch stream", systemImage: "play.fill") }
                    .buttonStyle(.bordered).accessibilityIdentifier("profile.watch")
            }
        }.task {
            while !Task.isCancelled {
                playback.updatePreviewBudget(primary: primary())
                playback.update()
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            }
        }
    }
}

private struct ProfileContent: View {
    @ObservedObject var services: NativeServices
    @StateObject var model: ChannelProfileModel
    @ObservedObject var presentation: PlaybackPresentation
    @ObservedObject var clearance: DockBrowsingClearance
    let dockScroll: DockScrollController
    @StateObject private var media = ProfilePreviewLifetime()
    let account: StreamsideAccount?
    let close: () -> Void
    let watch: (TheatrePlayback?) -> Bool
    private var disposition: ProfilePlaybackDisposition { presentation.profileDisposition(for: model.channel) }
    var body: some View {
        ChannelProfileView(model: model, images: services.images, clock: services.clock, close: close,
                           onTabSettled: { if $0 == 0 { reconcileMedia() } else { media.suspend() } },
                           bottomClearance: clearance.height, dockScroll: dockScroll,
                           dockScrollEnabled: presentation.item?.mode == .docked && !presentation.dockClosing) {
            Group {
                if disposition == .alreadyPlaying {
                    ProfilePlayingNotice { _ = watch(nil) }
                } else if let playback = media.playback, disposition == .preview {
                    ProfileLivePreview(playback: playback, watch: {
                        if !media.watch(detach: { $0.native?.view.removeFromSuperview() }, action: { watch($0) }) { reconcileMedia() }
                    }, primary: { presentation.previewPrimary })
                } else { Color.black.aspectRatio(16.0 / 9.0, contentMode: .fit) }
            }
        }
        .onAppear { reconcileMedia() }
        .onDisappear { media.suspend() }
        .onChange(of: disposition) { _ in reconcileMedia() }
        .onChange(of: services.state.session) { if $0 != .authenticated { media.suspend(); close() } }
        .onChange(of: services.state.account) { if $0 != account { media.suspend(); close() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in media.suspend() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in reconcileMedia() }
    }

    private func reconcileMedia() {
        let channel = model.channel
        guard disposition == .preview, model.tab == 0, channel.isLive, channel.playbackAllowed,
              services.state.session == .authenticated, services.state.account == account,
              UIApplication.shared.applicationState == .active else { media.suspend(); return }
        media.start(allowed: true) {
            let player = TheatrePlayback(channel: channel.username, preview: true, localTest: channel.localTest)
            player.setMuted(true)
            player.updatePreviewBudget(primary: presentation.previewPrimary)
            player.bindContentOwner(valid: {
                SSNNavigationPermitted() && UIApplication.shared.applicationState == .active &&
                services.state.session == .authenticated && services.state.account == account && presentation.canBrowse
            }, close: close)
            services.prepareContentGate(channel, playback: player)
            return player
        }
    }
}

@MainActor enum NativeProfile {
    static func controller(channel: FollowedChannel, services: NativeServices,
                           presentation: PlaybackPresentation, clearance: DockBrowsingClearance, dockScroll: DockScrollController,
                           close: @escaping () -> Void,
                           watch: @escaping (TheatrePlayback?) -> Bool) -> UIViewController {
        let account = services.state.account
        let valid = {
            SSNNavigationPermitted() && UIApplication.shared.applicationState == .active &&
            services.state.session == .authenticated && services.state.account == account
        }
        let model = ChannelProfileModel(channel: channel, backend: NativeProfileBackend(valid: valid), valid: valid,
            changed: { services.refreshPlayerInfo() }, rejected: { SSNProfileResponseRejected($0.rawValue) })
        return UIHostingController(rootView: ProfileContent(services: services, model: model, presentation: presentation, clearance: clearance,
            dockScroll: dockScroll, account: account, close: close, watch: watch))
    }
}
