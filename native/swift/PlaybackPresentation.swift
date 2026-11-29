import Combine
import Foundation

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
    private var ratioObservation: AnyCancellable?
    private var valid: () -> Bool = { false }
    var changed: (PlaybackPresentationMode?) -> Void = { _ in }
    var canBrowse: Bool { item?.mode != .theatre }

    func open(channel: FollowedChannel, account: StreamsideAccount?, shared: TheatrePlayback? = nil,
              valid: @escaping () -> Bool, prepare: (TheatrePlayback) -> Void) -> Bool {
        guard canBrowse, valid(), channel.isLive, channel.playbackAllowed else { return false }
        if shared == nil, let item, item.mode == .docked, item.channel.id == channel.id, item.account == account {
            return expand()
        }
        stop()
        let playback = shared ?? TheatrePlayback(channel: channel.username, localTest: channel.localTest)
        let id = UUID()
        self.valid = valid
        playback.bindContentOwner(valid: { [weak self] in
            self?.item?.id == id && valid()
        }, close: { [weak self] in self?.stop(id: id) })
        if shared == nil { prepare(playback) }
        item = Item(id: id, channel: channel, account: account, playback: playback, mode: .theatre)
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
        current.mode = .docked; item = current; changed(.docked)
        return true
    }
    @discardableResult func expand() -> Bool {
        guard var current = item, current.mode == .docked, valid() else { return false }
        current.mode = .theatre; item = current; changed(.theatre)
        return true
    }
    func validateAccount(_ state: NativeServiceState) {
        if let item, state.session != .authenticated || state.account != item.account { stop() }
    }
    func stop(id: UUID? = nil) {
        guard let current = item, id == nil || id == current.id else { return }
        ratioObservation = nil
        item = nil; aspectRatio = 16.0 / 9.0; valid = { false }
        current.playback.stop(); changed(nil)
    }
    func cancelPendingConsent() { if item?.playback.contentGate != nil { stop() } }
}
