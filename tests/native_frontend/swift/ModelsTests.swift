import Foundation
import CoreGraphics

// Synthetic presentation fixtures. No donor, network or live account is used.
@main struct ModelsTests {
    @MainActor static func contentWarnings() async {
        for marked in [false, true] {
            for show in [false, true] {
                precondition(MarkedContentPreferences.needsWarning(marked: marked, showWarnings: show) == (marked && show))
            }
        }
        for remember in [false, true] {
            var warnings = true, thumbnails = false, completions: [Bool] = []
            let gate = MarkedContentGate(load: { ["Actual native fixture label"] }, valid: { true },
                saveWarnings: { warnings = $0 }, saveThumbnails: { thumbnails = $0 }, completion: { completions.append($0) })
            gate.start()
            for _ in 0..<100 where gate.stage == .loading { await Task.yield() }
            precondition(gate.stage == .warning && gate.labels == ["Actual native fixture label"])
            gate.dontShowAgain = remember; gate.close(); gate.close(); gate.proceed()
            precondition(warnings && !thumbnails && completions == [false], "Close must ignore the checkbox and complete once")
        }
        for remember in [false, true] {
            for showThumbnails in [false, true] {
                var warnings = true, thumbnails = false, completions: [Bool] = []
                let gate = MarkedContentGate(load: { ["Label"] }, valid: { true },
                    saveWarnings: { warnings = $0 }, saveThumbnails: { thumbnails = $0 }, completion: { completions.append($0) })
                gate.start()
                for _ in 0..<100 where gate.stage == .loading { await Task.yield() }
                gate.dontShowAgain = remember; gate.proceed()
                if remember {
                    precondition(!warnings && completions.isEmpty && gate.stage == .thumbnails, "Must choose thumbnails before media admission")
                    gate.chooseThumbnails(showThumbnails)
                    precondition(thumbnails == showThumbnails)
                } else { precondition(warnings && !thumbnails) }
                precondition(completions == [true]); gate.close(); gate.proceed(); precondition(completions == [true])
            }
        }
        for close in [false, true] {
            var thumbnails = false, warnings = true, completions: [Bool] = []
            let gate = MarkedContentGate(load: { ["Label"] }, valid: { true },
                saveWarnings: { warnings = $0 }, saveThumbnails: { _ in fatalError("Existing enabled choice must not be overwritten") },
                thumbnailsEnabled: { thumbnails }, completion: { completions.append($0) })
            gate.start()
            for _ in 0..<100 where gate.stage == .loading { await Task.yield() }
            precondition(gate.stage == .warning && completions.isEmpty)
            // Read the saved setting at Continue, not only when the gate opens.
            thumbnails = true; gate.dontShowAgain = true
            if close { gate.close(); precondition(warnings && completions == [false]) }
            else {
                gate.proceed()
                precondition(!warnings && gate.stage == .finished && completions == [true], "Already-enabled thumbnails must skip the redundant prompt")
            }
            precondition(thumbnails)
        }
        print("PASS: marked thumbnail preference skips redundant prompt and survives Close")
        var valid = true, loaded = false, completed: [Bool] = []
        let cancel = MarkedContentGate(load: {
            try? await Task.sleep(nanoseconds: 20_000_000); loaded = true; return ["Late label"]
        }, valid: { valid }, saveWarnings: { _ in fatalError("Cancellation persisted warnings") },
            saveThumbnails: { _ in fatalError("Cancellation persisted thumbnails") }, completion: { completed.append($0) })
        cancel.start(); await Task.yield(); valid = false; cancel.close()
        try? await Task.sleep(nanoseconds: 30_000_000)
        precondition(cancel.stage == .finished && completed == [false]); _ = loaded
        var attempts = 0
        let retry = MarkedContentGate(load: { attempts += 1; return attempts == 1 ? nil : ["Recovered label"] }, valid: { true },
            saveWarnings: { _ in }, saveThumbnails: { _ in }, completion: { _ in })
        retry.start(); for _ in 0..<100 where retry.stage == .loading { await Task.yield() }
        precondition(retry.stage == .failed)
        retry.start(); for _ in 0..<100 where retry.stage == .loading { await Task.yield() }
        precondition(retry.stage == .warning && attempts == 2); retry.close()
        var admitted: Bool?
        let failure = MarkedContentGate(load: { nil }, valid: { true },
            saveWarnings: { _ in }, saveThumbnails: { _ in }, completion: { admitted = $0 })
        failure.start(); for _ in 0..<100 where failure.stage == .loading { await Task.yield() }
        failure.proceed(); precondition(admitted == false, "Missing labels must not admit playback")
        print("PASS: marked consent, discard-on-close, independent thumbnail choice before playback, failure and cancellation")
    }
    static func repeatedRenderValues() {
        // Reproduce both fade directions with multiple body evaluations at the
        // same rendered value. Duplicates must not erase the last real movement.
        for (start, middle) in [(0.3, 0.5), (0.7, 0.5)] {
            var frames = RenderedFrameDirection()
            frames.record(style: .fade, progress: start)
            frames.record(style: .fade, progress: middle)
            let sequence = frames.latest!.sequence
            for _ in 0..<20 { frames.record(style: .fade, progress: middle) }
            precondition(frames.latest!.progress == middle && frames.latest!.previous == start)
            precondition(frames.latest!.sequence == sequence)
            precondition((frames.latest!.progress > frames.latest!.previous) == (start < middle))
            frames.record(style: .fade, progress: start)
            precondition(frames.latest!.sequence > sequence && frames.latest!.previous == middle)
            frames.record(style: .horizontal, progress: 0.5)
            precondition(frames.latest!.progress == frames.latest!.previous, "A style change is not directional motion")
        }
        print("PASS: duplicate render direction preserved through entry, exit and reversal")
    }
    @MainActor static func localTestData() {
        let name = "dev.streamside.local-models-fixture"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LocalTestStreamStore(defaults: defaults)
        precondition(store.channel == nil)
        var draft = LocalTestStream(); draft.enabled = true
        draft.username = "an_actual_channel_name"; draft.name = "Edited name"
        draft.title = "Full local title"; draft.category = "Local category"
        draft.tags = "English, Test, Test"; draft.labels = "First label, Second label"
        draft.viewers = -1; draft.status = .loading
        store.save(draft)
        if DevelopmentTools.enabled {
            let channel = store.channel!
            precondition(channel.id == "dev.streamside.local-test" && channel.displayName == "Local test · Edited name")
            precondition(channel.title == draft.title && channel.category == draft.category && channel.viewerCount == 0)
            precondition(channel.avatarURL == nil && channel.thumbnailURL == nil && channel.channelID.isEmpty)
            precondition(channel.localTest?.contentLabels == ["First label", "Second label"] && channel.thumbnailRestricted)
            precondition(LocalTestStreamStore(defaults: defaults).channel == channel, "Local data must restore independently of donor snapshots")
            store.remove(); precondition(store.channel == nil && LocalTestStreamStore(defaults: defaults).channel == nil)
        } else {
            precondition(store.channel == nil && defaults.data(forKey: LocalTestStreamStore.key) == nil,
                "Disabled components cannot persist or materialize local entries")
        }
        let native = FollowedChannel(snapshot: ["username":"real", "isLive":"1", "localTest":true])!
        precondition(native.localTest == nil, "Native snapshots cannot claim local origin")
        print("PASS: local test data, saved metadata, removal, typed origin and development isolation")
    }
    static func chatMessages() {
        let input = [
            ":tmi.twitch.tv 001 guest :Welcome",
            ":tmi.twitch.tv ROOMSTATE #fixture",
            "@id=one;first-msg=1;user-id=123;color=#AB09cd;display-name=艺术家 :artist_user!user@host PRIVMSG #fixture :Hello: **plain text**",
            #"@id=two;first-msg=0;color=;display-name=Some\sName\: :other_user!user@host PRIVMSG #fixture :你好"#,
            "@id=three;user-id=4294967296;color=#12XYZ9;display-name=Fixture :fixture!user@host PRIVMSG #fixture :\u{1}ACTION waves\u{1}",
            "@id=four;color=#112233;display-name=Outside :outside!user@host PRIVMSG #elsewhere :Ignore",
            "@display-name=Missing :missing!user@host PRIVMSG #fixture :No stable ID",
            "PING :tmi.twitch.tv",
            ":tmi.twitch.tv RECONNECT"
        ].joined(separator: "\r\n")
        let events = TwitchChatMessages.parse(input, channel: "Fixture")
        precondition(events.count == 7 && events.prefix(2).elementsEqual([.welcome, .joined]))
        precondition(events.suffix(2).elementsEqual([.ping("tmi.twitch.tv"), .reconnect]))
        var transcript = TwitchChatTranscript()
        transcript.apply(events)
        transcript.apply(events)
        precondition(transcript.messages.map(\.author) == ["艺术家 (artist_user)", "Some Name; (other_user)", "Fixture"])
        precondition(transcript.messages.map(\.body) == ["Hello: **plain text**", "你好", "waves"])
        precondition(transcript.messages.map(\.color) == [0xAB09CD, nil, nil])
        precondition(transcript.messages.map(\.userID) == [123, nil, nil])
        precondition(transcript.messages.map(\.isFirstMessage) == [true, false, false])
        for value in ["", "0", "01", "true", "invalid"] {
            let malformed = TwitchChatMessages.parse("@id=ordinary;first-msg=\(value) :fixture!user@host PRIVMSG #fixture :Normal", channel: "fixture")
            guard case .message(let message)? = malformed.first else { preconditionFailure("Expected ordinary message") }
            precondition(!message.isFirstMessage, "Only an explicit server first-msg=1 may highlight a message")
        }
        let removals = TwitchChatMessages.parse(
            "@target-msg-id=one :tmi.twitch.tv CLEARMSG #fixture :removed\r\n:tmi.twitch.tv CLEARCHAT #fixture :other_user",
            channel: "fixture")
        transcript.apply(removals)
        precondition(transcript.messages.map(\.id) == ["three"])
        transcript.apply(TwitchChatMessages.parse(":tmi.twitch.tv CLEARCHAT #fixture", channel: "fixture"))
        precondition(transcript.messages.isEmpty)
        precondition(TwitchChatMessages.parse(":tmi.twitch.tv NOTICE * :Login unsuccessful", channel: "fixture") == [.unavailable])
        precondition(TwitchChatMessages.parse(":tmi.twitch.tv ROOMSTATE\r\nPING", channel: "fixture").isEmpty)
        precondition(TwitchChatMessages.parse("PING tmi.twitch.tv", channel: "fixture") == [.ping("tmi.twitch.tv")])
        precondition(TwitchChatMessages.parse("PING :sample", channel: "fixture\r\nextra").isEmpty)
        precondition(TwitchChatMessages.parse(String(repeating: "x", count: 65537), channel: "fixture").isEmpty)
        for id in 0...220 {
            transcript.apply([.message(.init(id: String(id), login: "fixture", displayName: "",
                                             color: nil, body: "Owned fixture"))])
        }
        precondition(transcript.messages.count == 200 && transcript.messages.first?.id == "21")
        precondition(transcript.messages.last?.author == "fixture")
        var timeline = TwitchChatTimeline()
        timeline.apply(events)
        timeline.pause()
        precondition(timeline.isPaused && timeline.unreadCount == 0)
        func message(_ id: String) -> TwitchChatEvent {
            .message(.init(id: id, login: "fixture", displayName: "", color: nil, body: "Owned fixture"))
        }
        timeline.apply([message("four"), message("five"), message("four")])
        precondition(timeline.messages.map(\.id) == ["one", "two", "three"] && timeline.unreadCount == 2)
        timeline.apply([.removeMessage("four"), .removeMessage("two")])
        precondition(timeline.messages.map(\.id) == ["one", "three"] && timeline.unreadCount == 1)
        timeline.resume()
        precondition(!timeline.isPaused && timeline.unreadCount == 0 && timeline.firstNewMessageID == "five")
        precondition(timeline.messages.map(\.id) == ["one", "three", "five"])
        timeline.pause()
        timeline.apply((0...220).map { message("burst-\($0)") })
        precondition(timeline.messages.map(\.id) == ["one", "three", "five"] && timeline.unreadCount == 200)
        timeline.resume()
        precondition(timeline.firstNewMessageID == "burst-21" && timeline.messages.last?.id == "burst-220")
        print("PASS: read-only chat parsing, display names, colors, moderation, bounded transcript, and unread catch-up")
    }

    @MainActor private final class BatchObservations {
        var batches: [[TwitchChatEvent]] = []
    }

    @MainActor static func chatBurstDelivery() async {
        let buffer = TwitchChatBatchBuffer()
        let observed = BatchObservations()
        let events: [TwitchChatEvent] = (0..<2048).flatMap { index -> [TwitchChatEvent] in
            let message = TwitchChatEvent.message(.init(id: "burst-\(index)", login: "fixture",
                displayName: "", color: nil, body: "Owned fixture"))
            if index == 1024 { return [message, .clear(login: "fixture")] }
            if index.isMultiple(of: 61) { return [message, .removeMessage("burst-\(index)")] }
            return [message]
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await buffer.deliver { observed.batches.append($0) } }
            await buffer.enqueue(events)
            await buffer.finish()
        }
        precondition(observed.batches.flatMap { $0 } == events, "Burst delivery must preserve every event and its moderation order")
        precondition(observed.batches.count < events.count / 10)
        precondition(observed.batches.allSatisfy { !$0.isEmpty && $0.count <= TwitchChatBatchBuffer.capacity })
        var batched = TwitchChatTranscript(), reference = TwitchChatTranscript()
        for batch in observed.batches { batched.apply(batch) }
        for event in events { reference.apply([event]) }
        precondition(batched.messages == reference.messages && batched.messages.count == 200)
        print("PASS: bounded burst delivery, ordered moderation and rolling transcript")
    }

    static func playerZoomGeometry() {
        let neutral = PlayerZoomTransform()
        let anchor = CGPoint(x: 0.2, y: -0.15)
        let zoom = neutral.pinched(by: 2, from: anchor, to: anchor)
        precondition(zoom.scale == 2 && abs(zoom.offset.x + 0.2) < 0.0001 && abs(zoom.offset.y - 0.15) < 0.0001)
        let moved = zoom.pinched(by: 1, from: anchor, to: CGPoint(x: 0.3, y: -0.1))
        precondition(abs(moved.offset.x + 0.1) < 0.0001 && abs(moved.offset.y - 0.2) < 0.0001)
        let maxZoom = moved.pinched(by: 100, from: .zero, to: .zero)
        precondition(maxZoom.scale == 4)
        let panned = maxZoom.panned(by: CGPoint(x: -10, y: 10))
        precondition(panned.offset == CGPoint(x: -1.5, y: 1.5))
        precondition(panned.pinched(by: 0.01, from: .zero, to: .zero) == neutral)
        precondition(neutral.pinched(by: .nan, from: .zero, to: .zero) == neutral)
        precondition(PlayerZoomTransform(scale: .infinity, offset: CGPoint(x: 100, y: 100)) == neutral)
        print("PASS: theatre zoom focal geometry, four-times limit, pan bounds and full-size reset")
    }

    static func chatRichText() {
        let input = "@id=rich;emotes=25:2-6,8-12/emotesv2_abc:14-17;bits=150 :reader!user@host PRIVMSG #fixture :😀 Kappa Kappa Wave Themed150"
        guard case .message(let message)? = TwitchChatMessages.parse(input, channel: "fixture").first else { fatalError("Rich chat message") }
        precondition(message.emotes.count == 3 && message.bits == 150)
        var catalogue = ChatCheerCatalogue()
        catalogue.merge(["groups": [["prefix": "Themed", "template":
            "https://d3aqoihi2n8ty8.cloudfront.net/actions/PREFIX/BACKGROUND/ANIMATION/TIER/SCALE.EXTENSION",
            "tiers": [1, 100, 500]]], "colors": [["bits": 100, "color": "#9C3EE8"]]])
        let parts = ChatRichText.parts(message, catalogue: catalogue, dark: true)
        let emotes = parts.compactMap { part -> String? in
            if case .emote(let text, _, _) = part { return text }; return nil
        }
        precondition(emotes == ["Kappa", "Kappa", "Wave"])
        guard case .cheer(let word, let bits, let rgb, let artwork)? = parts.last else { fatalError("Themed cheer") }
        precondition(word == "Themed150" && bits == 150 && rgb == 0x9C3EE8)
        precondition(artwork.animated?.absoluteString.hasSuffix("/themed/dark/animated/100/2.gif") == true)
        precondition(artwork.still?.absoluteString.hasSuffix("/themed/dark/static/100/2.png") == true)
        let ordinary = TwitchChatMessage(id: "plain", login: "reader", displayName: "", color: nil, body: "Themed150")
        precondition(ChatRichText.parts(ordinary, catalogue: catalogue, dark: true) == [.text("Themed150")])
        var mismatch = ordinary; mismatch.bits = 151
        precondition(ChatRichText.parts(mismatch, catalogue: catalogue, dark: true) == [.text("Themed150")])
        let repeated = TwitchChatMessage(id: "multi", login: "reader", displayName: "", color: nil, body: "Themed100 Themed50", bits: 150)
        precondition(ChatRichText.parts(repeated, catalogue: catalogue, dark: false).compactMap(\.artwork).count == 2)
        precondition(ChatRichText.spans("25:0-4/26:2-6", body: "KappaXX").isEmpty)
        precondition(ChatRichText.spans("25:1-999/evil%2F:0-1", body: "Kappa").isEmpty)
        let action = "@id=act;emotes=25:0-4 :reader!user@host PRIVMSG #fixture :\u{1}ACTION Kappa\u{1}"
        guard case .message(let acted)? = TwitchChatMessages.parse(action, channel: "fixture").first else { fatalError("Action emote") }
        precondition(acted.body == "Kappa" && acted.emotes.count == 1)
        precondition(ChatArtworkRequest.emote("x/../../", dark: true) == nil)
        precondition(!ChatArtworkRequest.allowed(URL(string: "https://static-cdn.jtvnw.net.evil.invalid/emote")!))
        print("PASS: Twitch emote ranges, Unicode, verified Bits tokens, tier colors, and channel artwork templates")
    }

    static func replyTarget() {
        let message = TwitchChatMessage(id: "e6b7c3d1-4d2a-432e-93b4-2adcbff0a672", login: "reader",
            displayName: "芸術家", color: nil, body: String(repeating: "😀", count: 200))
        let target = ChatReplyTarget(message)!
        precondition(target.id == message.id && target.author == "芸術家 (reader)" && target.excerpt.count == 160)
        precondition(target.isRemoved(by: .removeMessage(message.id)) && !target.isRemoved(by: .removeMessage("other")))
        precondition(target.isRemoved(by: .clear(login: nil)) && target.isRemoved(by: .clear(login: "reader")))
        precondition(!target.isRemoved(by: .clear(login: "other")) && !target.isRemoved(by: .message(message)))
        let malformed = TwitchChatMessage(id: "bad id", login: "reader", displayName: "", color: nil, body: "Hello")
        precondition(ChatReplyTarget(malformed) == nil)
    }

    static func chatCatalogues() {
        let input = "@id=badge;badges=moderator/1,subscriber/12,invalid/,moderator/1 :reader!user@host PRIVMSG #fixture :Hello"
        guard case .message(let message)? = TwitchChatMessages.parse(input, channel: "fixture").first else {
            fatalError("Badge message")
        }
        precondition(message.badges.map(\.set) == ["moderator", "subscriber"])
        var badges = ChatBadgeCatalogue()
        let cdn = "https://static-cdn.jtvnw.net/badges/v1/"
        badges.merge([
            ["set": "moderator", "version": "1", "title": "Moderator", "url": cdn + "global-mod/2"],
            ["set": "subscriber", "version": "12", "title": "Generic", "url": cdn + "generic/2"]
        ])
        badges.merge([
            ["set": "subscriber", "version": "12", "title": "Channel subscriber", "url": cdn + "channel/2"],
            ["set": "moderator", "version": "1", "title": "Invalid", "url": "https://cdn.betterttv.net/badges/v1/invalid/2"]
        ])
        precondition(badges.artwork(for: message.badges).map(\.title) == ["Moderator", "Channel subscriber"])

        let seven = Data(#"""
        {"emote_set":{"emotes":[
            {"name":"WideWave","flags":0,"data":{"name":"Original","animated":true,"host":{"url":"//cdn.7tv.app/emote/fixture","files":[{"name":"2x.webp","static_name":"2x_static.webp","width":72,"height":36,"frame_count":2}]}}},
            {"name":"HAT","flags":1,"data":{"animated":false,"host":{"url":"//cdn.7tv.app/emote/hat","files":[{"name":"1x.webp","width":30,"height":30}]}}},
            {"name":"Unsafe","data":{"host":{"url":"//cdn.7tv.app.invalid/emote/unsafe","files":[{"name":"2x.webp"}]}}}
        ]}}
        """#.utf8)
        let better = Data(#"""
        {"sharedEmotes":[{"id":"shared","code":"Wave","imageType":"gif"}],
         "channelEmotes":[{"id":"owned","code":"Wave","imageType":"png"}]}
        """#.utf8)
        let franker = Data(#"""
        {"default_sets":[3],"sets":{
           "3":{"emoticons":[{"name":"Tall","width":18,"height":36,"urls":{"1":"https://cdn.frankerfacez.com/emote/4/1"}}]},
           "4":{"emoticons":[{"name":"Unused","urls":{"1":"https://cdn.frankerfacez.com/emote/3/1"}}]}
        }}
        """#.utf8)
        let sevenTV = ChatEmoteProvider.sevenTV.decode(seven, room: true)!
        let bttv = ChatEmoteProvider.betterTTV.decode(better, room: true)!
        let ffz = ChatEmoteProvider.frankerFaceZ.decode(franker, room: false)!
        precondition(sevenTV["Original"] == nil && sevenTV["Unsafe"] == nil)
        precondition(sevenTV["WideWave"]?.artwork.animated?.lastPathComponent == "2x.webp")
        precondition(sevenTV["WideWave"]?.artwork.still?.lastPathComponent == "2x_static.webp")
        precondition(sevenTV["WideWave"]?.artwork.reservedAspectRatio == 2 && ffz["Tall"]?.artwork.reservedAspectRatio == 0.5)
        precondition(bttv["Wave"]?.artwork.still?.path == "/emote/owned/2x" && ffz["Unused"] == nil)
        var emotes = ChatEmoteCatalogue()
        for set in [sevenTV, bttv, ffz] { emotes.entries.merge(set) { first, _ in first } }
        emotes.entries["Kappa"] = bttv["Wave"]
        let mixed = TwitchChatMessage(id: "mixed", login: "reader", displayName: "", color: nil,
            body: "Kappa HAT WideWave  Wave Tall widewave WideWave,",
            emotes: [.init(id: "25", start: 0, end: 4)])
        let parts = ChatRichText.parts(mixed, catalogue: ChatCheerCatalogue(), emotes: emotes, dark: true)
        guard case .emote("Kappa", let native, let overlays)? = parts.first else { fatalError("Twitch emote takes precedence") }
        precondition(native.still?.path.contains("/25/") == true && overlays.map(\.code) == ["HAT"])
        precondition(parts.last == .text(" widewave WideWave,"))
        precondition(parts.flatMap(\.artworkRequests).count == 5)
        print("PASS: Twitch chat badges and third-party emote catalogues, exact tokens, and zero-width layers")
    }

    @MainActor static func main() async {
        localTestData()
        chatMessages()
        await chatBurstDelivery()
        chatRichText()
        chatCatalogues()
        replyTarget()
        playerZoomGeometry()
        let suite = "dev.streamside.quality-models-fixture"
        let defaults = UserDefaults(suiteName: suite)!; defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let quality = StreamQualityPreferences(defaults: defaults)
        precondition(quality.selection(for: "one") == "auto")
        quality.save("720p60", for: "One"); quality.save("480p", for: "two")
        precondition(StreamQualityPreferences(defaults: defaults).selection(for: "ONE") == "720p60")
        precondition(quality.selection(for: "two") == "480p")
        quality.save("auto", for: "one"); precondition(quality.selection(for: "one") == "auto" && quality.selection(for: "two") == "480p")
        quality.save("bad", for: "https://example.com"); precondition(quality.selection(for: "https://example.com") == "auto")
        for index in 0..<300 { quality.save("480p", for: "channel_\(index)") }
        precondition((defaults.dictionary(forKey: StreamQualityPreferences.key)?.count ?? 0) <= 256)
        let noAvatar = StreamsideAccount(username: "fixture", displayName: "Fixture")
        let avatar = StreamsideAccount(username: "fixture", displayName: "Fixture", avatarURL: URL(string: "https://static-cdn.jtvnw.net/test.png"))
        precondition(noAvatar == avatar && avatar.avatarURL != nil, "Avatar refresh must not imply account loss or close playback")
        precondition(avatar != StreamsideAccount(username: "other", displayName: "Fixture"))
        quality.save("audio_only", for: "removed_audio")
        precondition(quality.selection(for: "removed_audio") == "auto")
        print("PASS: per-channel quality persistence, Auto, isolation and bound; account avatar identity")
        repeatedRenderValues()
        await contentWarnings()
        precondition(VerificationStyle.resolve("unknown") == .twitch)
        for style in VerificationStyle.allCases { precondition(VerificationStyle.resolve(style.rawValue) == style) }
        for raw in ["0", "", "true", "partner"] {
            precondition(FollowedChannel(snapshot: ["username":"fixture", "isLive":"1", "isVerified":raw])?.isVerified == false)
        }
        precondition(FollowedChannel(snapshot: ["username":"fixture", "isLive":"0", "isVerified":"1"])?.isVerified == true)
        precondition(FollowedChannel(snapshot: ["username":"fixture", "isLive":"1", "isVerified":true])?.isVerified == false)

        for style in PlayerControlAnimation.allCases {
            precondition(PlayerControlAnimation.effective(stored: style.rawValue, reduceMotion: false) == style)
            precondition(PlayerControlAnimation.effective(stored: style.rawValue, reduceMotion: true) == .fade)
        }
        precondition(PlayerControlAnimation.effective(stored: "unknown", reduceMotion: false) == .vertical)
        for style in PlayerControlAnimation.allCases {
            for region in [PlayerControlRegion.topLeading, .topTrailing, .bottomLeading, .bottomTrailing, .center, .shade] {
                let shown = PlayerControlMotion.frame(progress: 1, style: style, region: region, width: 400, height: 225)
                precondition(shown.x == 0 && shown.y == 0 && shown.opacity == 1)
                let hidden = PlayerControlMotion.frame(progress: 0, style: style, region: region, width: 400, height: 225)
                precondition(hidden.opacity == 0)
                if style == .fade { precondition(hidden.x == 0 && hidden.y == 0) }
            }
        }
        let travel = PlayerControlMotion.travel(canvasWidth: 400, canvasHeight: 225)
        precondition(travel.width == 188 && travel.height == 50)
        let narrow = PlayerControlMotion.travel(canvasWidth: 160, canvasHeight: 90)
        precondition(narrow.width == 160 && narrow.height == 50)
        for style in [PlayerControlAnimation.vertical, .horizontal] {
            // Exercise entry and reversed exit through the whole interval.
            // Center alpha must track normalized edge travel, with no separate phase.
            for step in 1..<100 {
                let progress = Double(step) / 100
                let center = PlayerControlMotion.frame(progress: progress, style: style, region: .center, width: 400, height: 225)
                precondition(center.x == 0 && center.y == 0 && center.opacity > 0 && center.opacity < 1)
                var pairedDistance: Double?
                for region in [PlayerControlRegion.topLeading, .topTrailing, .bottomLeading, .bottomTrailing] {
                    let edge = PlayerControlMotion.frame(progress: progress, style: style, region: region, width: travel.width, height: travel.height)
                    let absoluteDistance = abs(edge.x) + abs(edge.y)
                    if let pairedDistance { precondition(abs(absoluteDistance - pairedDistance) < 0.000001) }
                    else { pairedDistance = absoluteDistance }
                    let distance = style == .horizontal ? abs(edge.x) / travel.width : abs(edge.y) / travel.height
                    precondition(abs(distance + center.opacity - 1) < 0.000001, "Center and edges must finish together")
                }
            }
        }
        // No slow-start dead zone: ten percent of entry has already covered
        // over a quarter of the travel; Fade retains its existing curve.
        for style in [PlayerControlAnimation.vertical, .horizontal] {
            let early = PlayerControlMotion.frame(progress: 0.1, style: style, region: .center, width: 400, height: 225)
            precondition(early.opacity > 0.25 && early.opacity < 0.3)
        }
        let halfFade = PlayerControlMotion.frame(progress: 0.5, style: .fade, region: .topTrailing, width: 400, height: 225)
        precondition(abs(halfFade.opacity - 0.5) < 0.0001 && halfFade.x == 0 && halfFade.y == 0)
        var controls = PlayerControlsVisibility()
        controls.reveal(now: 100)
        controls.tick(now: 103.99, keepVisible: false); precondition(controls.visible)
        controls.tick(now: 104, keepVisible: false); precondition(!controls.visible)
        controls.toggle(now: 105); precondition(controls.visible)
        controls.tick(now: 109, keepVisible: true); precondition(controls.visible)
        controls.tick(now: 112.99, keepVisible: false); precondition(controls.visible)
        controls.tick(now: 113, keepVisible: false); precondition(!controls.visible)
        controls.reveal(now: 114); controls.toggle(now: 115); precondition(!controls.visible)
        precondition(StreamShareLink.url(username: "real_login123")?.absoluteString == "https://www.twitch.tv/real_login123")
        for name in ["", "../token", "user?token=x", "user@evil.invalid", "é", String(repeating: "a", count: 129)] {
            precondition(StreamShareLink.url(username: name) == nil)
        }
        // Tags stay structured, bounded, localized and absent for offline rows.
        let tagSnapshot: [String: Any] = ["username": "fixture", "isLive": "1", "tags": [" English ", "Anime", "English", "", "日本語"]]
        precondition(FollowedChannel(snapshot: tagSnapshot)?.tags == ["English", "Anime", "日本語"])
        precondition(FollowedChannel(snapshot: ["username": "fixture", "isLive": "0", "tags": ["stale"]])?.tags == [])
        precondition(FollowedChannel(snapshot: ["username": "fixture", "isLive": "1", "tags": 7])?.tags == [])
        precondition(FollowedChannel(snapshot: ["username": 7, "isLive": "1"]) == nil)
        precondition(StreamTagPacking.indices(widths: [110, 30, 30, 30], available: 102) == [1, 2, 3])
        precondition(StreamTagPacking.indices(widths: [60, 30, 30, 30], available: 102) == [1, 2, 3])
        precondition(StreamTagPacking.indices(widths: [60, 30, 30], available: 96) == [0, 1])
        precondition(StreamTagPacking.indices(widths: [90, 20], available: 20) == [1])
        precondition(StreamTagPacking.indices(widths: [.infinity, 20, .nan], available: 20) == [1])
        precondition(StreamTagPacking.indices(widths: [20], available: 19).isEmpty)
        // Exhaustive subset oracle independently checks maximum count and native
        // priority for every width in a small varied-width fixture.
        let tagWidths = [65.0, 22, 41, 18, 90, 35]
        for width in 0...260 {
            let selected = StreamTagPacking.indices(widths: tagWidths, available: Double(width))
            var best: [Int] = []
            for mask in 1..<(1 << tagWidths.count) {
                let indices = tagWidths.indices.filter { mask & (1 << $0) != 0 }
                let used = indices.map { tagWidths[$0] }.reduce(0, +) + Double(indices.count - 1) * 6
                if used <= Double(width), indices.count > best.count ||
                    (used <= Double(width) && indices.count == best.count && indices.lexicographicallyPrecedes(best)) { best = indices }
            }
            precondition(selected == best, "Tag packing lost width or native priority")
        }
        let account = StreamsideAccount(username: "fixture", displayName: "Fixture")
        let channels = [FollowedChannel(username: "channel", displayName: "Channel")]
        var state = NativeServiceState(phase: 4, account: account, channels: channels)
        precondition(state.session == .authenticated)
        state.enforceSessionBoundary()
        precondition(state.account == account && state.channels == channels)
        for phase in [0, 1, 2, 6, 7, 8, 9] {
            var next = NativeServiceState(phase: phase, account: account, channels: channels)
            next.enforceSessionBoundary()
            precondition(next.account == nil && next.channels.isEmpty, "Stale account data survived phase \(phase)")
        }
        for signOutState in [1, 2] {
            var next = NativeServiceState(phase: 4, account: account, channels: channels, signOutState: signOutState)
            next.enforceSessionBoundary()
            precondition(next.account == nil && next.channels.isEmpty)
        }
        let missing = NativeServiceState(phase: 4)
        precondition(missing.session == .failure)
        var loading = NativeServiceState(phase: 3, account: account, channels: channels)
        loading.enforceSessionBoundary()
        precondition(loading.account == account && loading.channels.isEmpty && loading.isBusy)
        precondition(NativeServiceState(phase: 1).session == .signedOut)
        for phase in [0, 1, 2, 6, 7, 8, 9] {
            let session = NativeServiceState(phase: phase, account: account).session
            precondition(!AuthenticationReturn.shouldReturn(session: session))
        }
        for phase in [3, 4, 5] {
            precondition(AuthenticationReturn.shouldReturn(session: NativeServiceState(phase: phase, account: account).session))
            precondition(!AuthenticationReturn.shouldReturn(session: NativeServiceState(phase: phase).session))
        }
        precondition(!AuthenticationReturn.shouldReturn(session: .signingOut))
        var feedFailure = NativeServiceState(phase: 10, account: account, channels: channels)
        feedFailure.enforceSessionBoundary()
        precondition(feedFailure.session == .authenticated && feedFailure.account == account && feedFailure.channels == channels)
        precondition(NativeServiceState(phase: 10).session == .failure)
        var refreshing = NativeServiceState(phase: 4, account: account, channels: channels, refreshing: true)
        refreshing.enforceSessionBoundary()
        precondition(refreshing.isBusy && refreshing.account == account && refreshing.channels == channels)
        refreshing.phase = 8 // Authoritative account invalidation always wins.
        refreshing.enforceSessionBoundary()
        precondition(refreshing.account == nil && refreshing.channels.isEmpty)
        for phone in [true, false] {
            for twoLines in [true, false] {
                precondition(FeedPreferences.titleLines(twoLines: twoLines, phone: phone, accessible: false) == (phone && twoLines ? 2 : 1))
                precondition(FeedPreferences.titleLines(twoLines: twoLines, phone: phone, accessible: true) == 3)
            }
        }
        let start = Date(timeIntervalSince1970: 100)
        precondition(StreamElapsed.seconds(startedAt: start, now: start.addingTimeInterval(1)) == 1)
        precondition(StreamElapsed.seconds(startedAt: start, now: start.addingTimeInterval(81)) == 81, "Resume must include elapsed background time")
        // Exercise the Foundation optional/value bridging used by the native
        // mapper, without assuming Optional, Date or URL memory layouts.
        struct CategoryFixture: Equatable { let title: String; let code: Int }
        let category = CategoryFixture(title: "Fixture", code: 1)
        let boxedCategory = Optional.some(category) as AnyObject
        let absentCategory = Optional<CategoryFixture>.none as AnyObject
        precondition(boxedCategory as? CategoryFixture == category)
        precondition(absentCategory is NSNull)
        precondition((Date(timeIntervalSince1970: 100) as AnyObject) is NSDate)
        precondition((Optional.some(URL(string: "https://static-cdn.jtvnw.net/image.jpg")!) as AnyObject) is NSURL)
        var gate = RefreshGate()
        precondition(gate.begin(now: 100))
        precondition(!gate.begin(now: 106), "Concurrent refresh bypassed the gate")
        gate.finish()
        precondition(!gate.begin(now: 104.999), "Five-second cooldown was bypassed")
        precondition(gate.begin(now: 105))
        gate.finish()
        var live = FollowedChannel(username: "live", displayName: "Live")
        live.isLive = true; live.viewerCount = 100
        var bigger = FollowedChannel(username: "big", displayName: "Big")
        bigger.isLive = true; bigger.viewerCount = 200
        let offline = FollowedChannel(username: "offline", displayName: "Offline")
        let stale = FollowedChannel(username: "LIVE", displayName: "Stale offline duplicate")
        let feed = FollowedFeed([offline, live, bigger, stale, live])
        precondition(feed.live.map { $0.username } == ["big", "live"])
        precondition(feed.offline.map { $0.username } == ["offline"])
        let mapped = FollowedChannel(snapshot: ["username":"fixture", "isLive":"1", "title":"Title", "category":"Category", "viewerCount":"1234", "startedAt":"100", "thumbnailRestricted":"1", "thumbnailURL":"https://static-cdn.jtvnw.net/image.jpg"])
        precondition(mapped?.viewerCount == 1234 && mapped?.thumbnailURL != nil && mapped?.thumbnailRestricted == true && mapped?.playbackAllowed == false)
        precondition(mapped?.startedAt == Date(timeIntervalSince1970: 100))
        precondition(FollowedChannel(snapshot:["username":"fixture"]) == nil, "Unknown status became offline")
        precondition(FollowedChannel(snapshot:["username":"fixture","isLive":"1","viewerCount":"-1"])?.viewerCount == nil)
        precondition(StreamElapsed.label(seconds: 3601) == "1:00:01")
        precondition(StreamElapsed.seconds(startedAt: Date(timeIntervalSince1970: 200), now: Date(timeIntervalSince1970: 100)) == 0)
        for text in ["https://static-cdn.jtvnw.net/preview.jpg", "https://static-cdn.jtvnw.net/avatar.png"] {
            precondition(ChannelImagePolicy.allowed(URL(string:text)!))
        }
        for text in ["http://static-cdn.jtvnw.net/image.jpg", "https://jtvnw.net.attacker.invalid/image.jpg", "https://user:pass@static-cdn.jtvnw.net/image.jpg", "https://static-cdn.jtvnw.net:8443/image.jpg", "file:///private/image.jpg"] {
            precondition(!ChannelImagePolicy.allowed(URL(string:text)!))
        }
        let avatarStem = "https://static-cdn.jtvnw.net/jtv_user_pictures/fixture-profile_image-"
        let lowRes = URL(string: avatarStem + "70x70.png")!
        precondition(ChannelImagePolicy.largerProfileAvatar(lowRes)?.absoluteString == avatarStem + "600x600.png")
        for unchanged in [avatarStem + "600x600.png", avatarStem + "1200x1200.png",
                          avatarStem + "300x300.png?signature=fixture",
                          "https://static-cdn.jtvnw.net/jtv_user_pictures/fixture-banner-300x300.png",
                          "https://images.example.invalid/jtv_user_pictures/fixture-profile_image-70x70.png"] {
            precondition(ChannelImagePolicy.largerProfileAvatar(URL(string: unchanged)!) == nil)
        }
        let cycles: [TimeInterval?] = [0.5, 1, 2.5, 3.75, 5, 10, nil]
        for index in 0...6 { precondition(LivePingCycle.seconds(index: index) == cycles[index]) }
        precondition(LivePingCycle.seconds(index: 2) == 2.5)
        precondition(LivePingCycle.seconds(index: -1) == 2.5 && LivePingCycle.seconds(index: 99) == 2.5)
        precondition(LivePingCycle.progress(at: 1.25, cycle: 2.5) == 0.5)
        precondition(LivePingCycle.progress(at: 2.5, cycle: 2.5) == 0)
        precondition(LivePingCycle.progress(at: -1.25, cycle: 2.5) == 0.5)
        precondition(LivePingCycle.progress(at: .infinity, cycle: 0) == 0)
        // A held endpoint must never produce repeated accepted selections.
        for endpoint in [0, 6] {
            var detent = CycleDetentSelection(index: endpoint)
            var ticks = 0
            for step in 0..<1000 {
                let offset = Double(step % 7 - 3) * 0.025
                if detent.move(to: Double(endpoint) + offset) { ticks += 1 }
                precondition(!detent.step(increasing: endpoint == 6))
            }
            precondition(ticks == 0 && detent.index == endpoint, "Endpoint jitter emitted a tick")
        }
        var detent = CycleDetentSelection(index: 2)
        precondition(!detent.move(to: 2.5))
        precondition(detent.move(to: 2.63) && detent.index == 3)
        for position in [2.48, 2.52, 2.4, 2.6] { precondition(!detent.move(to: position)) }
        precondition(detent.move(to: 2.37) && detent.index == 2)
        precondition(detent.move(to: 100) && detent.index == 6)
        precondition(!detent.move(to: 100) && !detent.move(to: .infinity) && !detent.move(to: .nan))
        precondition(detent.move(to: -100) && detent.index == 0)
        for value in 1...6 { precondition(detent.step(increasing: true) && detent.index == value) }
        precondition(!detent.step(increasing: true))
        for value in (0...5).reversed() { precondition(detent.step(increasing: false) && detent.index == value) }
        precondition(!detent.step(increasing: false))
        for size in [CGSize(width: 320, height: 590), CGSize(width: 402, height: 780), CGSize(width: 820, height: 1000)] {
            for ratio in [4.0 / 3.0, 16.0 / 9.0, 9.0 / 16.0] {
                let bounds = CGRect(origin: .zero, size: size)
                let full = PlaybackDockLayout(size: size, aspectRatio: ratio, docked: true, compact: false)
                let mini = PlaybackDockLayout(size: size, aspectRatio: ratio, docked: true, compact: true)
                precondition(bounds.contains(full.video) && bounds.contains(mini.video))
                precondition(abs(Double(full.video.width / full.video.height) - ratio) < 0.001)
                precondition(abs(Double(mini.video.width / mini.video.height) - ratio) < 0.001)
                precondition(full.panel.maxY < full.tabs.minY && mini.tabs.maxX < mini.panel.minX)
                precondition(mini.video.width <= full.video.width && mini.reservedHeight < full.reservedHeight)
                precondition(full.theatre.minY == 0 && full.theatre.width == size.width)
            }
        }
        let regularTheatre = PlaybackDockLayout(size: CGSize(width: 402, height: 780), aspectRatio: 16.0 / 9.0, docked: false, compact: false).theatre
        for height in [CGFloat(340), 390, 420, 450] {
            let constrained = PlaybackDockLayout(size: CGSize(width: 402, height: height), aspectRatio: 16.0 / 9.0, docked: false, compact: false).theatre
            precondition(constrained.width < regularTheatre.width && constrained.height < regularTheatre.height)
            precondition(abs(Double(constrained.width / constrained.height) - 16.0 / 9.0) < 0.001)
            precondition(constrained.minY == 0 && abs(constrained.midX - regularTheatre.midX) < 0.001)
            precondition(constrained.maxY < height && height - constrained.height >= min(270, height * 0.65) - 1)
        }
        precondition(PlaybackDockTiming.legacyRetirementDelay > PlaybackDockTiming.closeFade && PlaybackDockTiming.retirementWatchdog > PlaybackDockTiming.legacyRetirementDelay)
        var dockScroll = PlaybackDockScroll()
        precondition(!dockScroll.update(from: 0, to: 8) && !dockScroll.compact)
        precondition(dockScroll.update(from: 8, to: 40) && dockScroll.compact)
        precondition(!dockScroll.update(from: 40, to: 36) && dockScroll.compact)
        precondition(dockScroll.update(from: 36, to: 8) && !dockScroll.compact)
        precondition(dockScroll.update(from: 8, to: 44) && dockScroll.compact)
        dockScroll.expand(); precondition(!dockScroll.compact)
        print("PASS: mini-player dock geometry, video aspect ratios and scroll hysteresis")
        print("PASS: session boundaries, feed grouping/fields, five-second refresh gate, elapsed time and image URL policy")
    }
}
