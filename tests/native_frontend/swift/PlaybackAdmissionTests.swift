import Foundation
import CoreGraphics

// Only the Objective-C media boundary is synthetic. Execute the production
// TheatrePlayback and MarkedContentGate state/ownership with no Apple video SDK.
@MainActor final class SSNPlayback {
    static var creations = 0
    var qualities: [String] = []
    var preferredQuality = "auto"
    var previewQualityLimit = 0
    var effectiveQuality: String { qualities.contains(preferredQuality) ? preferredQuality : "auto" }
    var phase = 0, errorCode = 0
    var videoAspectRatio = 16.0 / 9.0
    var isPaused = false, isMuted: Bool
    private(set) var starts = 0
    init(channel: String, preview: Bool = false) { Self.creations += 1; isMuted = preview }
    func start() { starts += 1; phase = 3 }
    func stop() { phase = 0 }
    func enterTheatre() -> Bool { true }
}
@main struct PlaybackAdmissionTests {
    @MainActor static func wait(_ gate: MarkedContentGate) async {
        for _ in 0..<1000 where gate.stage == .loading {
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        precondition(gate.stage != .loading, "Synthetic label result never resolved")
    }
    @MainActor static func main() async {
        for remember in [false, true] {
            let playback = TheatrePlayback(channel: "fixture", preview: true)
            var loads = 0, warnings = true, thumbnails = false, closes = 0
            playback.bindContentOwner(valid: { true }, close: { closes += 1 })
            playback.configureContentGate { completion in
                MarkedContentGate(load: { loads += 1; return ["Fixture label"] }, valid: { playback.contentIsValid },
                    saveWarnings: { warnings = $0 }, saveThumbnails: { thumbnails = $0 }, completion: completion)
            }
            let gate = playback.contentGate!
            playback.start(); playback.startIfNeeded(); playback.start()
            await wait(gate)
            precondition(loads == 1 && playback.native!.starts == 0 && gate.stage == .warning)
            gate.dontShowAgain = remember
            if remember {
                // A pending Watch rebinds the same facade/gate to a new owner.
                let identity = ObjectIdentifier(playback.native!)
                playback.bindContentOwner(valid: { true }, close: { closes += 10 })
                playback.enterTheatre(); playback.startIfNeeded()
                precondition(playback.native!.starts == 0 && !playback.muted && playback.contentGate === gate)
                gate.proceed()
                precondition(!warnings && !thumbnails && playback.native!.starts == 0 && gate.stage == .thumbnails)
                gate.chooseThumbnails(true)
                precondition(thumbnails && playback.contentGate == nil && playback.native!.starts == 1 && ObjectIdentifier(playback.native!) == identity)
                playback.startIfNeeded(); precondition(playback.native!.starts == 1 && closes == 0)
            } else {
                gate.dontShowAgain = true; gate.close()
                precondition(closes == 1 && warnings && !thumbnails && playback.native!.starts == 0)
                playback.startIfNeeded(); precondition(playback.native!.starts == 0 && closes == 1, "Cancelled appearance must not dismiss twice")
            }
            playback.stop()
        }
        let suite = "dev.streamside.quality-admission-fixture"
        let defaults = UserDefaults(suiteName: suite)!; defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let choices = TheatrePlayback(channel: "quality_channel", qualityDefaults: defaults)
        choices.native!.qualities = ["720p60", "480p"]; choices.update(); choices.selectQuality("480p")
        precondition(choices.preferredQuality == "480p" && choices.effectiveQuality == "480p")
        let restored = TheatrePlayback(channel: "QUALITY_CHANNEL", preview: true, qualityDefaults: defaults)
        restored.update(); precondition(restored.preferredQuality == "480p" && restored.effectiveQuality == "auto")
        restored.native!.qualities = ["480p"]; restored.update()
        precondition(restored.effectiveQuality == "480p" && restored.native!.starts == 0)
        restored.selectQuality("made up"); precondition(restored.preferredQuality == "480p")
        restored.selectQuality("auto"); precondition(StreamQualityPreferences(defaults: defaults).selection(for: "quality_channel") == "auto")
        restored.stop(); restored.selectQuality("480p"); precondition(restored.preferredQuality == "auto")
        choices.stop()
        let beforeLocal = SSNPlayback.creations
        for status in LocalTestStream.Status.allCases {
            var draft = LocalTestStream(); draft.status = status
            let local = TheatrePlayback(channel: "a_real_twitch_name", preview: true, localTest: draft)
            var allowed = true
            local.bindContentOwner(valid: { allowed }, close: {})
            local.configureContentGate { completion in
                MarkedContentGate(load: { draft.contentLabels }, valid: { allowed },
                    saveWarnings: { _ in }, saveThumbnails: { _ in }, completion: completion)
            }
            local.start(); await wait(local.contentGate!)
            precondition(local.native == nil && local.phase == 0)
            local.contentGate!.proceed()
            precondition(local.phase == (DevelopmentTools.enabled ? status.phase : 7) && local.muted)
            local.enterTheatre(); local.setMuted(false); local.togglePaused(); local.toggleMuted()
            precondition(local.native == nil && local.muted)
            allowed = false; local.stop(); local.startIfNeeded(); precondition(local.phase == 0)
        }
        precondition(SSNPlayback.creations == beforeLocal, "Local testing must never instantiate the donor playback facade")
        let cancelled = TheatrePlayback(channel: "fixture", preview: true)
        var valid = true, closes = 0
        cancelled.bindContentOwner(valid: { valid }, close: { closes += 1 })
        cancelled.configureContentGate { completion in
            MarkedContentGate(load: {
                try? await Task.sleep(nanoseconds: 20_000_000); return ["Late fixture label"]
            }, valid: { valid }, saveWarnings: { _ in fatalError("Cancelled preferences") }, saveThumbnails: { _ in fatalError("Cancelled thumbnails") }, completion: completion)
        }
        let gate = cancelled.contentGate!
        cancelled.start(); valid = false; cancelled.stop(); gate.proceed()
        try? await Task.sleep(nanoseconds: 30_000_000)
        precondition(cancelled.native!.starts == 0 && cancelled.contentGate == nil && closes == 0)
        let reowned = TheatrePlayback(channel: "fixture", preview: true)
        reowned.bindContentOwner(valid: { true }, close: { closes += 1 })
        reowned.configureContentGate { completion in
            MarkedContentGate(load: { ["Label"] }, valid: { true }, saveWarnings: { _ in }, saveThumbnails: { _ in }, completion: completion)
        }
        reowned.start(); await wait(reowned.contentGate!)
        reowned.bindContentOwner(valid: { true }, close: { closes += 10 })
        reowned.contentGate?.close()
        precondition(closes == 10 && reowned.native!.starts == 0, "Pending Close must use the current theatre owner")
        let presentation = PlaybackPresentation()
        let account = StreamsideAccount(username: "fixture", displayName: "Fixture")
        var channel = FollowedChannel(username: "one", displayName: "One"); channel.isLive = true
        var second = FollowedChannel(username: "two", displayName: "Two"); second.isLive = true
        let before = SSNPlayback.creations
        precondition(presentation.open(channel: channel, account: account, valid: { true }, prepare: { _ in }))
        let item = presentation.item!, native = item.playback.native!
        precondition(native.starts == 1 && SSNPlayback.creations == before + 1)
        item.playback.togglePaused(); item.playback.setMuted(true)
        native.videoAspectRatio = 4.0 / 3.0; item.playback.update()
        precondition(abs(presentation.aspectRatio - 4.0 / 3.0) < 0.001)
        let transcript = item.playback.chat
        transcript.timeline.apply((0..<220).map { index in
            .message(.init(id: String(index), login: "reader", displayName: "", color: nil, body: "Message"))
        })
        transcript.timeline.pause()
        transcript.timeline.apply([.removeMessage("219"),
            .message(.init(id: "220", login: "reader", displayName: "", color: nil, body: "Latest"))])
        for _ in 0..<3 {
            item.playback.zoom.update(PlayerZoomTransform(scale: 4, offset: CGPoint(x: 1, y: 1)))
            precondition(presentation.minimize() && presentation.item?.mode == .docked)
            precondition(item.playback.zoom.transform == PlayerZoomTransform(), "The dock must restore the full video without starting it again")
            item.playback.zoom.update(PlayerZoomTransform(scale: 2))
            precondition(item.playback.zoom.transform == PlayerZoomTransform(), "The dock must reject late theatre gesture updates")
            precondition(presentation.item?.id == item.id && presentation.item?.playback === item.playback)
            precondition(presentation.expand() && presentation.item?.mode == .theatre)
            precondition(native.starts == 1 && native.isPaused && native.isMuted)
            precondition(presentation.item?.playback.chat === transcript && !transcript.timeline.isPaused)
            precondition(transcript.timeline.messages.count == 200 && transcript.timeline.messages.last?.id == "220")
            precondition(!transcript.timeline.messages.contains { $0.id == "219" })
        }
        precondition(presentation.minimize())
        precondition(presentation.open(channel: channel, account: account, valid: { true }, prepare: { _ in fatalError("Reopen must not create a player") }))
        precondition(presentation.item?.id == item.id && native.starts == 1)
        precondition(presentation.minimize())
        precondition(presentation.open(channel: second, account: account, valid: { true }, prepare: { _ in }))
        precondition(native.phase == 0 && SSNPlayback.creations == before + 2 && presentation.item?.id != item.id)
        precondition(transcript.retired && transcript.timeline.messages.isEmpty, "Replacing a stream retires its chat")
        let replacementItem = presentation.item!
        let replacement = replacementItem.playback.native!
        precondition(replacementItem.playback.chat.timeline.messages.isEmpty, "History cannot leak into another stream")
        presentation.validateAccount(NativeServiceState())
        precondition(presentation.item == nil && replacement.phase == 0 && replacementItem.playback.chat.retired)
        // Browsing can run exactly one muted secondary while the docked
        // primary remains live. Only Watch retires the old facade.
        precondition(presentation.open(channel: channel, account: account, valid: { true }, prepare: { _ in }))
        let primary = presentation.item!.playback
        precondition(presentation.minimize() && presentation.previewPrimary === primary)
        let secondary = TheatrePlayback(channel: second.username, preview: true)
        secondary.updatePreviewBudget(primary: presentation.previewPrimary)
        secondary.start()
        precondition(primary.phase == 3 && !primary.muted && secondary.phase == 3 && secondary.muted &&
                     secondary.native?.previewQualityLimit == 360)
        primary.native!.phase = 4; primary.update()
        secondary.updatePreviewBudget(primary: presentation.previewPrimary)
        precondition(secondary.native?.previewQualityLimit == 160)
        primary.native!.phase = 3; primary.update()
        secondary.updatePreviewBudget(primary: presentation.previewPrimary)
        precondition(secondary.native?.previewQualityLimit == 160, "Do not thrash preview quality on every buffering transition")
        secondary.stop()
        precondition(primary.phase == 3 && !primary.muted && presentation.item?.playback === primary)
        let sameChannel = TheatrePlayback(channel: channel.username, preview: true); sameChannel.start()
        precondition(presentation.open(channel: channel, account: account, shared: sameChannel, valid: { true }, prepare: { _ in fatalError("Same channel must retain primary") }))
        precondition(presentation.item?.playback === primary && sameChannel.phase == 0 && primary.native?.starts == 1)
        precondition(presentation.minimize())
        let takeover = TheatrePlayback(channel: second.username, preview: true)
        takeover.updatePreviewBudget(primary: presentation.previewPrimary); takeover.start()
        precondition(presentation.open(channel: second, account: account, shared: takeover, valid: { true }, prepare: { _ in fatalError("Watch must use the prepared facade") }))
        precondition(primary.phase == 0 && presentation.item?.playback === takeover &&
                     takeover.native?.starts == 1 && takeover.native?.previewQualityLimit == 0 && !takeover.muted)
        presentation.stop()
        // Keep the same profile mounted throughout theatre and restore its
        // media disposition without restarting a matching docked channel.
        let profileMedia = ProfilePreviewLifetime()
        precondition(presentation.profileDisposition(for: channel) == .preview)
        precondition(presentation.open(channel: channel, account: account, valid: { true }, prepare: { _ in }))
        precondition(presentation.profileDisposition(for: second) == .covered)
        profileMedia.start(allowed: false) { fatalError("Covered profile must never start a preview") }
        let profilePrimary = presentation.item!.playback
        precondition(presentation.minimize())
        precondition(presentation.profileDisposition(for: channel) == .alreadyPlaying)
        profileMedia.start(allowed: presentation.profileDisposition(for: channel) == .preview) {
            fatalError("Matching dock must not start a duplicate preview")
        }
        precondition(profileMedia.playback == nil)
        precondition(presentation.profileDisposition(for: second) == .preview)
        profileMedia.start(allowed: true) { TheatrePlayback(channel: second.username, preview: true) }
        let firstInline = profileMedia.playback!
        precondition(firstInline.muted && firstInline.phase == 3)
        precondition(presentation.expand())
        profileMedia.suspend()
        precondition(firstInline.phase == 0 && profilePrimary.phase == 3 && presentation.item?.playback === profilePrimary)
        precondition(presentation.minimize())
        profileMedia.start(allowed: presentation.profileDisposition(for: second) == .preview) {
            TheatrePlayback(channel: second.username, preview: true)
        }
        let inline = profileMedia.playback!
        let transitionsBeforeWatch = presentation.item!.id
        var modes: [PlaybackPresentationMode?] = []
        presentation.changed = { modes.append($0) }
        var detached = false
        precondition(profileMedia.watch(detach: { player in
            precondition(player === inline && profileMedia.playback == nil)
            detached = true
        }, action: { player in
            precondition(detached && player === inline && profileMedia.playback == nil)
            return presentation.open(channel: second, account: account, shared: player, valid: { true }, prepare: { _ in fatalError("Do not recreate inline playback") })
        }))
        precondition(modes == [.theatre], "Dock replacement must not visit an idle screen")
        precondition(presentation.item?.id != transitionsBeforeWatch && presentation.item?.playback === inline &&
                     profilePrimary.phase == 0 && inline.phase == 3 && !inline.muted && inline.native?.starts == 1)
        profileMedia.suspend()
        precondition(inline.phase == 3 && presentation.minimize() && presentation.profileDisposition(for: second) == .alreadyPlaying)
        profileMedia.start(allowed: presentation.profileDisposition(for: second) == .preview) { fatalError("No duplicate after Watch") }
        precondition(presentation.expand() && presentation.item?.playback === inline && inline.native?.starts == 1)
        presentation.stop()
        presentation.changed = { _ in }
        precondition(presentation.profileDisposition(for: second) == .preview)
        profileMedia.start(allowed: true) { TheatrePlayback(channel: second.username, preview: true) }
        let rejected = profileMedia.playback!
        precondition(!profileMedia.watch(detach: { _ in }, action: { _ in false }) && rejected.phase == 0 && profileMedia.playback == nil)
        let shared = TheatrePlayback(channel: channel.username, preview: true); shared.start()
        precondition(presentation.open(channel: channel, account: account, shared: shared, valid: { true }, prepare: { _ in fatalError("Shared Watch must not configure twice") }))
        precondition(presentation.item?.playback === shared && shared.native?.starts == 1 && !shared.muted)
        let closingID = presentation.item!.id
        precondition(presentation.minimize() && presentation.requestDockStop())
        precondition(presentation.dockClosing && presentation.item?.id == closingID && shared.native?.phase == 3 && shared.muted)
        precondition(!presentation.expand() && !presentation.requestDockStop(), "Closing video remains single-owner and cannot be reopened")
        presentation.finishDockStop(id: UUID())
        precondition(presentation.item?.id == closingID && shared.native?.phase == 3)
        presentation.finishDockStop(id: closingID)
        precondition(presentation.item == nil && shared.native?.phase == 0 && !presentation.dockClosing)
        // A stale completion or watchdog from a closing stream must never
        // retire the replacement session.
        precondition(presentation.open(channel: channel, account: account, valid: { true }, prepare: { _ in }))
        let stale = presentation.item!, staleNative = stale.playback.native!
        precondition(presentation.minimize() && presentation.requestDockStop())
        precondition(presentation.open(channel: second, account: account, valid: { true }, prepare: { _ in }))
        presentation.finishDockStop(id: stale.id)
        precondition(staleNative.phase == 0 && presentation.item?.channel.id == second.id && presentation.item?.playback.native?.phase == 3 && !presentation.dockClosing)
        presentation.stop()
        precondition(presentation.open(channel: channel, account: account, valid: { true }, prepare: { playback in
            playback.configureContentGate { completion in
                MarkedContentGate(load: { ["Fixture label"] }, valid: { playback.contentIsValid },
                    saveWarnings: { _ in }, saveThumbnails: { _ in }, completion: completion)
            }
        }))
        precondition(!presentation.minimize() && presentation.item?.playback.native?.starts == 0)
        presentation.cancelPendingConsent(); precondition(presentation.item == nil)
        print("INLINE_ADMISSION PASS: deferred media; one label request; discard-on-close; same-facade Watch; thumbnail choice before start; cancelled late result; rebound Close")
        print("MINI_PLAYER_OWNERSHIP PASS: one primary, mode changes, concurrent muted preview budget, retained profile suspension, same-channel notice/reopen, atomic shared Watch takeover, account loss, pending consent and fade-before-retirement")
        print("CHAT_HISTORY PASS: bounded same-player history, moderation, live-edge restore and session isolation")
    }
}
