import SwiftUI
import UIKit

@MainActor
struct TheatreChat: View {
    let channel: String?
    let channelID: String
    @ObservedObject var session: TheatreChatSession
    @StateObject private var art = ChatArtworkStore()
    @AppStorage(ChatPreferences.thirdPartyEmotesKey) private var thirdPartyEmotes = true
    let canSend: Bool
    let send: @MainActor (String, String?) async -> ChatDelivery
    @State private var reply: ChatReplyTarget?
    let editingChanged: (Bool) -> Void
    @State private var status: TwitchGuestChat.Status = .connecting
    @State private var connectionID = UUID()
    @FocusState private var composerFocused: Bool
    @StateObject private var avatars: ChatAvatars
    let resolveCheers: @MainActor () async -> ChatCheerCatalogue
    let resolveBadges: @MainActor () async -> (ChatBadgeCatalogue, Bool)

    init(channel: String?, channelID: String, session: TheatreChatSession,
         images: ChannelImageCache, resolveAvatar: @escaping ChatAvatars.Resolver,
         canSend: Bool, send: @escaping @MainActor (String, String?) async -> ChatDelivery,
         resolveCheers: @escaping @MainActor () async -> ChatCheerCatalogue,
         resolveBadges: @escaping @MainActor () async -> (ChatBadgeCatalogue, Bool),
         editingChanged: @escaping (Bool) -> Void) {
        self.channel = channel
        self.channelID = channelID
        self.session = session
        self.resolveBadges = resolveBadges
        self.canSend = canSend
        self.send = send
        self.resolveCheers = resolveCheers
        self.editingChanged = editingChanged
        _avatars = StateObject(wrappedValue: ChatAvatars(cache: images, resolve: resolveAvatar))
    }

    private var replyAction: (@MainActor (TwitchChatMessage) -> Void)? {
        guard canSend else { return nil }
        return { message in selectReply(message) }
    }

    private var transcript: StreamChatTranscript {
        StreamChatTranscript(
            timeline: $session.timeline,
            statusText: statusText,
            listening: status == .listening,
            avatars: avatars.images,
            requestAvatars: avatars.updateVisible,
            dismissKeyboard: { composerFocused = false },
            catalogue: session.cheers ?? ChatCheerCatalogue(),
            catalogueReady: session.cheers != nil,
            emotes: thirdPartyEmotes ? session.emotes : nil,
            badges: session.badges,
            artwork: art.images,
            failedArtwork: art.failed,
            requestArtwork: art.update,
            artworkActive: channel != nil,
            onReply: replyAction
        )
    }

    private var composer: ChatComposer {
        ChatComposer(available: canSend, focus: $composerFocused, reply: $reply, send: send)
    }

    var body: some View {
        VStack(spacing: 0) {
            transcript
            composer.layoutPriority(1)
        }
        .onAppear {
            avatars.setActive(channel != nil)
            art.setActive(channel != nil)
        }
        .onChange(of: channel) { avatars.setActive($0 != nil); art.setActive($0 != nil) }
        .onChange(of: canSend) { if !$0 { reply = nil } }
        .onChange(of: composerFocused) { editingChanged($0) }
        .onDisappear { avatars.setActive(false); art.setActive(false); editingChanged(false) }
        .task(id: channel) {
            guard channel != nil, !session.retired, session.cheers == nil else { return }
            let catalogue = await resolveCheers()
            if !Task.isCancelled, !session.retired { session.cheers = catalogue }
        }
        .task(id: channel != nil && thirdPartyEmotes ? channelID : nil) {
            guard channel != nil, thirdPartyEmotes, !session.retired else { return }
            let catalogue = await ChatEmoteClient.shared.catalogue(channelID: channelID)
            if !Task.isCancelled, !session.retired { session.emotes = catalogue }
        }
        .task(id: channel == nil ? nil : channelID) {
            guard channel != nil, !session.retired, !session.badgesLoaded else { return }
            let (catalogue, complete) = await resolveBadges()
            if !Task.isCancelled, !session.retired {
                session.badges = catalogue
                session.badgesLoaded = complete
            }
        }
        .task(id: channel) { await listenForChat() }
    }

    private func listenForChat() async {
        let id = UUID()
        connectionID = id
        guard let channel else { return }
        await TwitchGuestChat.listen(channel: channel) { update in
            guard connectionID == id, !session.retired, !Task.isCancelled else { return }
            switch update {
            case .status(let next):
                if next != status { status = next }
            case .events(let events):
                withTransaction(Transaction(animation: nil)) { session.timeline.apply(events) }
                if let target = reply, events.contains(where: { target.isRemoved(by: $0) }) {
                    reply = nil
                }
            }
        }
    }

    private func selectReply(_ message: TwitchChatMessage) {
        guard canSend, session.timeline.messages.contains(where: { $0.id == message.id }),
              let target = ChatReplyTarget(message) else { return }
        reply = target
        composerFocused = true
    }

    private var statusText: String {
        if channel == nil { return "Waiting for stream chat…" }
        switch status {
        case .connecting: return "Connecting to chat…"
        case .listening: return "Waiting for messages…"
        case .reconnecting: return "Reconnecting to chat…"
        case .unavailable: return "Chat is unavailable."
        }
    }
}

// The IRC first-message flag changes only the row's surround; all existing
// author colors, artwork, text, avatars and moderation behavior remain intact.
private struct FirstChatterHighlight: ViewModifier {
    let active: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        if active {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            content
                .padding(.horizontal, 6).padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.purple.opacity(0.13), in: shape)
                .overlay { shape.strokeBorder(Color.purple.opacity(contrast == .increased ? 0.9 : 0.55), lineWidth: contrast == .increased ? 2 : 1).allowsHitTesting(false) }
                .overlay(alignment: .topTrailing) {
                    // Let the badge straddle the upper-right corner.
                    Text("#1")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4).padding(.vertical, 2)
                        .background(Color.purple, in: RoundedRectangle(cornerRadius: 4))
                        .rotationEffect(.degrees(20))
                        .frame(width: 24, height: 24)
                        .offset(x: 9, y: -9)
                        .accessibilityIdentifier("chat.first-message-badge")
                        .accessibilityLabel("First message")
                        .allowsHitTesting(false)
                }
                .padding(.top, 10)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("First-time chatter")
                .accessibilityIdentifier("chat.first-time-chatter")
        } else { content }
    }
}

struct StreamChatTranscript: View {
    @Binding var timeline: TwitchChatTimeline
    let statusText: String
    let listening: Bool
    let avatars: [UInt32: UIImage]
    let requestAvatars: ([UInt32]) -> Void
    let dismissKeyboard: () -> Void
    var catalogue = ChatCheerCatalogue()
    var catalogueReady = true
    var emotes: ChatEmoteCatalogue? = nil
    var badges = ChatBadgeCatalogue()
    var artwork: [ChatArtworkRequest: ChatArtwork] = [:]
    var failedArtwork: Set<ChatArtworkRequest> = []
    var requestArtwork: ([ChatArtworkRequest]) -> Void = { _ in }
    var artworkActive = false
    var onReply: (@MainActor (TwitchChatMessage) -> Void)? = nil
    @State private var replySwipe = ChatReplySwipeCoordinator()
    @Environment(\.colorScheme) private var colorScheme
    @State private var visibleRowIDs = Set<String>()
    @State private var richParts = ChatRichTextMemo()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @GestureState private var legacyDragging = false
    @State private var legacyBottom: CGFloat = 0
    private let bottomTolerance: CGFloat = 12
    private var followTarget: String? { timeline.isPaused ? nil : timeline.messages.last?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Stream chat").font(.footnote.weight(.semibold))
                Spacer()
                if !timeline.messages.isEmpty, !listening {
                    Text(statusText).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            if timeline.messages.isEmpty {
                Text(statusText).font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                trackedScroll
                    .overlay(alignment: .bottom) { catchUpPill }
                    .clipped()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })
        .onChange(of: catalogue) { _ in updateArtwork() }
        .onChange(of: catalogueReady) { _ in updateArtwork() }
        .onChange(of: badges) { _ in updateArtwork() }
        .onChange(of: emotes?.revision) { _ in updateArtwork() }
        .onChange(of: colorScheme) { _ in updateArtwork() }
        .onChange(of: artworkActive) { _ in updateArtwork() }
    }

    @ViewBuilder private var trackedScroll: some View {
        if #available(iOS 18.0, *) {
            transcriptScroll(measureBottom: false)
                .contentMargins(.trailing, 14, for: .scrollContent)
                .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.1) { visibleRows in
                    let visible = Set(visibleRows)
                    guard visible != visibleRowIDs else { return }
                    visibleRowIDs = visible
                    updateArtwork()
                    requestAvatars(timeline.messages.reversed().compactMap {
                        visible.contains($0.id) ? $0.userID : nil
                    })
                }
                .modifier(ChatLiveScrollPosition(followTarget: followTarget, bottomTolerance: bottomTolerance,
                                                 pause: { timeline.pause() }, resume: { timeline.resume() }))
                // The avatar gutter belongs to the viewport and stays put
                // when SwiftUI repositions the lazy content during a resize.
                .clipped()
                .padding(.leading, 14)
        } else {
            ScrollViewReader { reader in
                GeometryReader { viewport in
                    transcriptScroll(measureBottom: true)
                        .coordinateSpace(name: "chat.viewport")
                        .onPreferenceChange(ChatBottomEdge.self) { legacyBottom = $0 }
                        .simultaneousGesture(DragGesture(minimumDistance: 4).updating($legacyDragging) { value, dragging, _ in
                            if abs(value.translation.height) > abs(value.translation.width) { dragging = true }
                        })
                        .onChange(of: legacyDragging) { dragging in
                            if dragging { timeline.pause() }
                            else if legacyBottom - viewport.size.height <= bottomTolerance { timeline.resume() }
                        }
                        .onChange(of: viewport.size.height) { _ in scrollToBottom(reader) }
                }
                .onAppear {
                    scrollToBottom(reader)
                    requestRecentAvatars()
                    updateArtwork()
                }
                .onChange(of: timeline.messages) { _ in updateArtwork() }
                .onChange(of: followTarget) { _ in
                    scrollToBottom(reader)
                    requestRecentAvatars()
                }
            }
        }
    }

    private func transcriptScroll(measureBottom: Bool) -> some View {
        ScrollView {
            // Modern scroll positions follow the semantic bottom edge.
            // The legacy geometry fallback retains exact eager measurement.
            rows(measureBottom: measureBottom)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, measureBottom ? 14 : 0)
                .padding(.vertical, 4)
                .background {
                    if measureBottom {
                        GeometryReader { geometry in
                            Color.clear.preference(key: ChatBottomEdge.self,
                                value: geometry.frame(in: .named("chat.viewport")).maxY)
                        }
                    }
                }
        }
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("chat.transcript")
    }

    @ViewBuilder private func rows(measureBottom: Bool) -> some View {
        if #available(iOS 18.0, *) {
            LazyVStack(alignment: .leading, spacing: 5) {
                messageRows
            }.scrollTargetLayout()
        } else {
            messageStack(measureBottom: measureBottom)
        }
    }

    private func messageStack(measureBottom: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            messageRows
            if measureBottom {
                Color.clear.frame(height: 1).id(ChatBottomEdge.target)
                    .accessibilityHidden(true)
            }
        }
    }

    private var messageRows: some View {
        ForEach(timeline.messages) { message in
            VStack(alignment: .leading, spacing: 5) {
                if message.id == timeline.firstNewMessageID { unreadMarker }
                if let onReply {
                    highlightedRow(message)
                        .modifier(ChatReplySwipe(coordinator: replySwipe, messageID: message.id) { onReply(message) })
                } else {
                    highlightedRow(message)
                }
            }
            .id(message.id)
        }
    }

    private func highlightedRow(_ message: TwitchChatMessage) -> some View {
        row(message).modifier(FirstChatterHighlight(active: message.isFirstMessage))
    }

    private func requestRecentAvatars() {
        guard !timeline.isPaused else { return }
        requestAvatars(timeline.messages.suffix(24).reversed().compactMap { $0.userID })
    }

    private func isArtworkVisible(_ id: String) -> Bool {
        if #available(iOS 18.0, *) { return visibleRowIDs.contains(id) }
        return timeline.messages.suffix(24).contains { $0.id == id }
    }

    private func updateArtwork() {
        guard artworkActive else { requestArtwork([]); return }
        let rows: [TwitchChatMessage]
        if #available(iOS 18.0, *) {
            rows = timeline.messages.filter { visibleRowIDs.contains($0.id) }
        } else { rows = Array(timeline.messages.suffix(24)) }
        requestArtwork(rows.reversed().flatMap { message in
            badges.artwork(for: message.badges).map(\.artwork) + richParts.parts(message, catalogue: catalogue,
                emotes: emotes, dark: colorScheme == .dark).flatMap(\.artworkRequests)
        })
    }

    private var catchUpPill: some View {
        let unread = timeline.unreadCount
        return VStack {
            if unread > 0 {
                Button {
                    timeline.resume()
                } label: {
                    pillSurface(unread == 1 ? "1 new message" : "\(unread) new messages")
                }
                .buttonStyle(.plain)
                .contentShape(.interaction, Capsule())
                .accessibilityIdentifier("chat.catch-up")
                .accessibilityHint("Jump to the latest messages")
                .padding(.bottom, 10)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: reduceMotion ? 0.16 : 0.24), value: unread > 0)
    }

    @ViewBuilder private func pillSurface(_ title: String) -> some View {
        let label = Label(title, systemImage: "arrow.down")
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .contentShape(.interaction, Capsule())
        if reduceTransparency {
            label.background(Color(uiColor: .secondarySystemBackground), in: Capsule())
        } else if #available(iOS 26.0, *) {
            label.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            label.background(.regularMaterial, in: Capsule())
        }
    }

    private var unreadMarker: some View {
        HStack {
            Rectangle().frame(height: 1)
            Text("New messages").font(.caption2.weight(.semibold)).fixedSize()
            Rectangle().frame(height: 1)
        }
        .foregroundStyle(Color.accentColor)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chat.new-messages")
    }

    private func row(_ message: TwitchChatMessage) -> some View {
        let color = message.color.map { rgb in
            Color(red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255,
                  blue: Double(rgb & 255) / 255)
        } ?? .primary
        let author = Text(verbatim: message.author).bold().foregroundColor(color)
        let rowBadges = badges.artwork(for: message.badges)
        let replyAction = ChatReplyAccessibility(message: message, onReply: onReply)
        return HStack(alignment: .top, spacing: 6) {
            if !rowBadges.isEmpty { ChatBadgeStrip(badges: rowBadges, images: artwork) }
            avatar(message.userID.flatMap { avatars[$0] })
            let badgeTitles = rowBadges.map(\.title).joined(separator: ", ")
            let label = (badgeTitles.isEmpty ? "" : badgeTitles + ", ") + message.author + ": " + message.body
            let parts = richParts.parts(message, catalogue: catalogue, emotes: emotes, dark: colorScheme == .dark)
            if message.bits > 0 && !catalogueReady {
                // Until themed metadata arrives we cannot identify a cheer
                // token reliably. Keep normal chat live, reserve a neutral
                // body slot for this rare row, and expose its original text
                // to accessibility rather than flashing unparsed cheer text.
                HStack(spacing: 4) {
                    Text(verbatim: message.author + ":").bold().foregroundColor(color)
                    RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12))
                        .frame(width: 66, height: 18)
                }.font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: label))
                    .modifier(replyAction)
            } else if parts.contains(where: { $0.artwork != nil }) {
                ChatRichRow(author: message.author, authorColor: color, parts: parts, images: artwork,
                            failed: failedArtwork, animate: artworkActive && isArtworkVisible(message.id))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: label))
                    .modifier(replyAction)
            } else {
                Text("\(author): \(Text(verbatim: message.body))")
                    .font(.subheadline)
                    .accessibilityLabel(Text(verbatim: label))
                    .modifier(replyAction)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func avatar(_ image: UIImage?) -> some View {
        Circle()
            .fill(Color.secondary.opacity(0.12))
            .frame(width: 18, height: 18)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "person.fill").font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            .clipShape(Circle())
            .accessibilityHidden(true)
    }

    private func scrollToBottom(_ reader: ScrollViewProxy) {
        guard followTarget != nil else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { reader.scrollTo(ChatBottomEdge.target, anchor: .bottom) }
    }
}

// Scrolling to a row during a viewport resize can align it under the home
// indicator. Position the actual scroll edge so the system includes its insets.
@available(iOS 18.0, *)
private struct ChatLiveScrollPosition: ViewModifier {
    let followTarget: String?
    let bottomTolerance: CGFloat
    let pause: () -> Void
    let resume: () -> Void
    @State private var position = ScrollPosition(idType: String.self, edge: .bottom)
    @State private var userScrolling = false

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(followTarget == nil ? nil : .bottom, for: .sizeChanges)
            .onChange(of: followTarget) { _, _ in follow() }
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting {
                    userScrolling = true
                    pause()
                } else if phase == .idle, userScrolling {
                    userScrolling = false
                    let geometry = context.geometry
                    if followTarget != nil { follow() }
                    else if Self.bottomOffset(geometry) - geometry.contentOffset.y <= bottomTolerance { resume() }
                }
            }
    }

    nonisolated private static func bottomOffset(_ geometry: ScrollGeometry) -> CGFloat {
        max(-geometry.contentInsets.top,
            geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height)
    }

    private func follow() {
        guard followTarget != nil, !userScrolling else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { position.scrollTo(edge: .bottom) }
    }
}

private struct ChatBottomEdge: PreferenceKey {
    enum Target: Hashable { case bottom }
    static let target = Target.bottom
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
