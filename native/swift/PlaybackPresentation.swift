import Combine
import Foundation

// Whether a retained profile may own an inline preview. A matching dock
// needs only an affordance to expand its existing video.
enum ProfilePlaybackDisposition: Equatable { case covered, alreadyPlaying, preview }

// One root-owned audible player. The screen is presentation only: mode changes
// never call start/stop, alter mute intent, or replace the playback facade.
@MainActor final class PlaybackPresentation: ObservableObject {
    struct Item {
        let id: UUID
        let channel: FollowedChannel
        let account: StreamsideAccount?
        let playback: TheatrePlayback
        var mode: PlaybackPresentationMode
    }
    @Published private(set) var item: Item?
    @Published private(set) var aspectRatio = 16.0 / 9.0
    @Published private(set) var dockClosing = false
    private var retirement: Task<Void, Never>?
    private var ratioObservation: AnyCancellable?
    private var valid: () -> Bool = { false }
    var changed: (PlaybackPresentationMode?) -> Void = { _ in }
    var canBrowse: Bool { item?.mode != .theatre }
    var previewPrimary: TheatrePlayback? {
        guard let item, item.mode == .docked, ![0, 6, 7].contains(item.playback.phase) else { return nil }
        return item.playback
    }

    func profileDisposition(for channel: FollowedChannel) -> ProfilePlaybackDisposition {
        guard canBrowse else { return .covered }
        if let item, item.mode == .docked, item.channel.id == channel.id { return .alreadyPlaying }
        return .preview
    }

    func open(channel: FollowedChannel, account: StreamsideAccount?, shared: TheatrePlayback? = nil,
              valid: @escaping () -> Bool, prepare: (TheatrePlayback) -> Void) -> Bool {
        guard canBrowse, valid(), channel.isLive, channel.playbackAllowed else { return false }
        if !dockClosing, let item, item.mode == .docked, item.channel.id == channel.id, item.account == account {
            guard expand() else { return false }
            if let shared, shared !== item.playback { shared.stop() }
            return true
        }
        // Replace the prior dock in one presentation update rather than
        // publishing an intermediate idle screen. Retire its audio before
        // promoting the muted secondary, retaining the stage's spring path.
        retirement?.cancel(); retirement = nil
        ratioObservation = nil
        item?.playback.stop()
        let playback = shared ?? TheatrePlayback(channel: channel.username, localTest: channel.localTest)
        let id = UUID()
        self.valid = valid
        playback.bindContentOwner(valid: { [weak self] in
            self?.item?.id == id && valid()
        }, close: { [weak self] in self?.stop(id: id) })
        if shared == nil { prepare(playback) }
        item = Item(id: id, channel: channel, account: account, playback: playback, mode: .theatre)
        dockClosing = false
        aspectRatio = playback.aspectRatio
        ratioObservation = playback.$aspectRatio.removeDuplicates().sink { [weak self] in self?.aspectRatio = $0 }
        changed(.theatre)
        // Watch is the explicit audio-promotion boundary, not minimization.
        if shared != nil { playback.enterTheatre() }
        playback.startIfNeeded()
        return true
    }
    @discardableResult func minimize() -> Bool {
        guard var current = item, current.mode == .theatre, current.playback.contentGate == nil, valid() else { return false }
        // The mini-player always displays the full uncropped stream.
        current.playback.zoom.setTheatre(false)
        current.mode = .docked; item = current; changed(.docked)
        return true
    }
    @discardableResult func expand() -> Bool {
        guard !dockClosing, var current = item, current.mode == .docked, valid() else { return false }
        current.playback.zoom.setTheatre(true)
        current.playback.chat.timeline.reopen()
        current.mode = .theatre; item = current; changed(.theatre)
        return true
    }
    func validateAccount(_ state: NativeServiceState) {
        if let item, state.session != .authenticated || state.account != item.account { stop() }
    }
    // Explicit dock close is a two-step transaction. Keep the surface alive
    // for the fade, silence stream audio immediately, then retire the SDK.
    // Account loss/replacement/background can still stop immediately.
    @discardableResult func requestDockStop() -> Bool {
        guard !dockClosing, let current = item, current.mode == .docked else { return false }
        dockClosing = true
        current.playback.setMuted(true)
        let id = current.id
        retirement = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(PlaybackDockTiming.retirementWatchdog * 1_000_000_000)) }
            catch { return }
            self?.stop(id: id)
        }
        return true
    }
    func finishDockStop(id: UUID) {
        guard dockClosing, item?.id == id else { return }
        stop(id: id)
    }
    func stop(id: UUID? = nil) {
        guard let current = item, id == nil || id == current.id else { return }
        retirement?.cancel(); retirement = nil
        ratioObservation = nil
        item = nil; dockClosing = false; aspectRatio = 16.0 / 9.0; valid = { false }
        current.playback.stop(); changed(nil)
    }
    func cancelPendingConsent() { if dockClosing || item?.playback.contentGate != nil { stop() } }
}
