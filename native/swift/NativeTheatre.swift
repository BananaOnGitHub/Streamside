import SwiftUI
import UIKit

struct TheatreContent: View {
    let channel: FollowedChannel
    @ObservedObject var services: NativeServices
    let minimize: () -> Void
    let stop: () -> Void
    let account: StreamsideAccount?
    let videoSize: CGSize
    let availableWidth: CGFloat
    @ObservedObject var playback: TheatrePlayback
    @State private var controls = PlayerControlsVisibility()
    @State private var infoProgress = 0.0
    @State private var composerEditing = false
    @AppStorage(PlayerPreferences.animationKey) private var storedAnimation = PlayerControlAnimation.vertical.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var overlayPresented = false
    @State private var voiceOver = UIAccessibility.isVoiceOverRunning
    @State private var chatActive = UIApplication.shared.applicationState == .active
    private var currentChannel: FollowedChannel {
        services.presentationChannels.first { $0.id == channel.id } ?? channel
    }
    private var chatChannel: String? {
        guard chatActive, account != nil, services.state.account == account,
              services.state.session == .authenticated, channel.playbackAllowed,
              playback.contentGate == nil, [2, 3, 4, 8].contains(playback.phase) else { return nil }
        return channel.username
    }
    @MainActor
    private func resolveChatAvatar(_ userID: UInt32) async -> URL? {
        guard chatChannel != nil else { return nil }
        let request = SSNProfileRequest(avatarUserID: userID)
        defer { request.cancel() }
        while !Task.isCancelled, chatChannel != nil {
            request.poll()
            if request.phase == 1 {
                guard let text = request.result["avatarURL"] as? String else { return nil }
                return URL(string: text)
            }
            if request.phase != 0 { return nil }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return nil
    }
    @MainActor
    private func resolveCheerCatalogue() async -> ChatCheerCatalogue {
        var catalogue = ChatCheerCatalogue()
        guard chatChannel != nil else { return catalogue }
        let channelID = currentChannel.channelID
        for global in [true, false] {
            guard !Task.isCancelled, chatChannel != nil else { return ChatCheerCatalogue() }
            if !global && channelID.isEmpty { continue }
            let request = SSNProfileRequest(cheerChannelID: channelID, global: global)
            defer { request.cancel() }
            while !Task.isCancelled, chatChannel != nil {
                request.poll()
                if request.phase == 1 { catalogue.merge(request.result); SSNChatArtEvent(global ? 0 : 2); break }
                if request.phase != 0 { SSNChatArtEvent(global ? 1 : 3); break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        return catalogue
    }
    @MainActor
    private func resolveChatBadges() async -> (ChatBadgeCatalogue, Bool) {
        let channelID = currentChannel.channelID
        let global = SSNProfileRequest(badgeChannelID: channelID, global: true)
        let room = channelID.isEmpty ? nil : SSNProfileRequest(badgeChannelID: channelID, global: false)
        defer { global.cancel(); room?.cancel() }
        while !Task.isCancelled, chatChannel != nil {
            global.poll()
            room?.poll()
            if global.phase != 0, room?.phase != 0 {
                var catalogue = ChatBadgeCatalogue()
                for request in [global, room].compactMap({ $0 }) where request.phase == 1 {
                    if let rows = request.result["badges"] as? [[String: String]] { catalogue.merge(rows) }
                }
                return (catalogue, global.phase == 1 && room?.phase == 1)
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return (ChatBadgeCatalogue(), false)
    }

    private var chatSendAvailable: Bool {
        chatChannel != nil && !currentChannel.channelID.isEmpty
    }

    @MainActor
    private func sendChatMessage(_ message: String, replyToMessageID: String?) async -> ChatDelivery {
        guard !Task.isCancelled, chatSendAvailable, SSNNavigationPermitted(),
              UIApplication.shared.applicationState == .active else { return .unconfirmed }
        let request = SSNProfileRequest(chatChannelID: currentChannel.channelID, message: message,
                                        replyToMessageID: replyToMessageID)
        defer { request.cancel() }
        while !Task.isCancelled, chatSendAvailable {
            request.poll()
            if request.phase == 1, let sent = request.result["sent"] as? Bool { return sent ? .sent : .rejected }
            if request.phase != 0 { return .unconfirmed }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return .unconfirmed
    }
    private var infoAlwaysVisible: Bool {
        playback.native == nil || playback.contentGate != nil || playback.phase == 6 || playback.phase == 7
    }

    private func setComposerEditing(_ editing: Bool) {
        guard composerEditing != editing else { return }
        if !reduceMotion && (infoAlwaysVisible || controls.visible) {
            withAnimation(.easeInOut(duration: 0.28)) { composerEditing = editing }
        } else {
            // Changing keyboard focus must not reveal hidden player details.
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { composerEditing = editing }
        }
    }

    private func interact() { controls.reveal(now: ProcessInfo.processInfo.systemUptime) }
    init(channel: FollowedChannel, services: NativeServices, playback: TheatrePlayback, videoSize: CGSize, availableWidth: CGFloat, minimize: @escaping () -> Void, stop: @escaping () -> Void) {
        self.channel = channel; self.services = services; self.minimize = minimize; self.stop = stop
        self.account = services.state.account; self.playback = playback; self.videoSize = videoSize; self.availableWidth = availableWidth
    }
    var body: some View {
        VStack(spacing: 0) {
            TheatreVideoSlot(size: videoSize) {
                if let gate = playback.contentGate {
                    // The canvas owns video geometry, not the warning's ideal size.
                    Color.black.aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .overlay { MarkedContentWarning(gate: gate) }
                } else if playback.localTest != nil {
                    Color.clear.aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .overlay(alignment: .topLeading) {
                            Button(action: minimize) {
                                Image(systemName: "chevron.down").padding(12).background(.regularMaterial, in: Circle())
                            }.accessibilityLabel("Minimize local test stream").padding(8)
                        }
                } else if playback.native != nil {
                    PlayerCanvas(zoom: playback.zoom, toggleControls: {
                        SSNPlayerControlEvent(0)
                        controls.toggle(now: ProcessInfo.processInfo.systemUptime)
                    }) {
                        PlayerControls(visible: controls.visible, channel: currentChannel, clock: services.clock,
                                       paused: playback.paused, muted: playback.muted,
                                       close: minimize, pause: playback.togglePaused,
                                       mute: playback.toggleMuted, interact: interact,
                                       presentationChanged: { overlayPresented = $0 },
                                       closeTitle: "Minimize stream", qualities: playback.qualities, preferredQuality: playback.preferredQuality,
                                       effectiveQuality: playback.effectiveQuality, selectQuality: playback.selectQuality,
                                       motionTargetChanged: { infoProgress = $0 })
                    }
                }
            }
            TheatreInfoStrip(width: availableWidth, compact: composerEditing) {
                Button { SSNSwiftUIHost.profileFromTheatre(currentChannel) } label: {
                    HStack(spacing: 10) {
                        RemoteChannelImage(url: currentChannel.avatarURL, images: services.images,
                            generation: services.imageGeneration, localImage: currentChannel.localTest == nil ? nil : LocalTestArtwork.avatar, avatar: true)
                            .frame(width: 32, height: 32).clipShape(Circle())
                        VerifiedChannelName(channel: currentChannel).font(.headline)
                    }
                }.buttonStyle(.plain).accessibilityLabel("View " + currentChannel.displayName + " profile")
            } title: {
                Text(currentChannel.title).font(.subheadline).lineLimit(composerEditing ? 1 : 2)
            } status: {
                HStack {
                    if playback.phase == 1 || playback.phase == 2 || playback.phase == 4 { ProgressView() }
                    Text(playback.contentGate == nil ? playback.message : "Review the content warning to continue.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !composerEditing { Spacer(minLength: 0) }
                    if playback.phase == 6 || playback.phase == 7 {
                        Button("Retry") { interact(); playback.start() }.disabled(playback.error == 1)
                    }
                }
            }
            .modifier(PlayerInfoReveal(progress: infoAlwaysVisible ? 1 : infoProgress,
                                       style: PlayerControlAnimation.effective(stored: storedAnimation, reduceMotion: reduceMotion)))
            .allowsHitTesting(infoAlwaysVisible || controls.visible)
            .accessibilityHidden(!infoAlwaysVisible && !controls.visible)
            Divider()
            if playback.localTest != nil {
                Text("Chat is unavailable for local test streams.").font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if playback.contentGate != nil {
                Text("Chat opens after you continue.").font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TheatreChat(channel: chatChannel, channelID: currentChannel.channelID, session: playback.chat,
                            images: services.images, resolveAvatar: resolveChatAvatar, canSend: chatSendAvailable,
                            send: sendChatMessage, resolveCheers: resolveCheerCatalogue, resolveBadges: resolveChatBadges,
                            editingChanged: setComposerEditing)
            }
        }
        .onAppear { interact() }
        .task {
            while !Task.isCancelled {
                controls.tick(now: ProcessInfo.processInfo.systemUptime,
                              keepVisible: playback.contentGate != nil || overlayPresented || voiceOver)
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            }
        }
        .onChange(of: services.state.session) { session in
            if session != .authenticated { stop() }
        }
        .onChange(of: services.state.account) { if $0 != account { stop() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            chatActive = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            chatActive = false
            if playback.contentGate != nil { stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.voiceOverStatusDidChangeNotification)) { _ in
            voiceOver = UIAccessibility.isVoiceOverRunning; interact()
        }
        .task {
            // Reuse the authenticated native account/feed client, with its request
            // guard. Do not reload thumbnails or poll when the app is inactive.
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { return }
                if playback.localTest == nil && UIApplication.shared.applicationState == .active && playback.contentGate == nil && playback.phase != 6 && playback.phase != 7 { services.refreshPlayerInfo() }
            }
        }
    }
}

// One view identity per owned playback, independent of theatre/dock state.
struct PlaybackMedia: View {
    @ObservedObject var playback: TheatrePlayback
    var body: some View {
        ZStack {
            Color.black
            if playback.contentGate == nil {
                if playback.localTest != nil { LocalTestMedia() }
                else if let native = playback.native {
                    ZoomedPlayerSurface(surface: native.view, zoom: playback.zoom)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                playback.update()
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            }
        }
    }
}
