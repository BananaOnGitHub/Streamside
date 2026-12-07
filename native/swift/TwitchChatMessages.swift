import Foundation
import Combine

struct TwitchChatMessage: Identifiable, Equatable, Sendable {
    let id: String
    let login: String
    let displayName: String
    let color: UInt32?
    let body: String
    var userID: UInt32? = nil
    var emotes: [ChatEmoteSpan] = []
    var bits: Int = 0
    var isFirstMessage = false
    var badges: [TwitchChatBadge] = []

    var author: String {
        if displayName.isEmpty { return login }
        if displayName.caseInsensitiveCompare(login) == .orderedSame { return displayName }
        return "\(displayName) (\(login))"
    }
}

struct ChatReplyTarget: Equatable, Sendable {
    let id: String
    let author: String
    let excerpt: String
    private let login: String

    init?(_ message: TwitchChatMessage) {
        guard message.id.utf8.count <= 64, ChatRichText.validID(message.id) else { return nil }
        id = message.id
        author = message.author
        excerpt = String(message.body.prefix(160))
        login = message.login
    }

    func isRemoved(by event: TwitchChatEvent) -> Bool {
        switch event {
        case .removeMessage(let id): return id == self.id
        case .clear(let login): return login == nil || login == self.login
        default: return false
        }
    }
}

enum TwitchChatEvent: Equatable, Sendable {
    case welcome, joined, unavailable, reconnect
    case ping(String)
    case message(TwitchChatMessage)
    case removeMessage(String)
    case clear(login: String?)
}

enum TwitchChatMessages {
    static func normalizedLogin(_ value: String) -> String? {
        guard (1...25).contains(value.utf8.count),
              value.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95 })
        else { return nil }
        return value.lowercased()
    }

    static func parse(_ frame: String, channel: String) -> [TwitchChatEvent] {
        guard frame.utf8.count <= 64 * 1024, let channel = normalizedLogin(channel) else { return [] }
        let room = Substring("#" + channel)
        return frame.unicodeScalars.split(whereSeparator: { $0.value == 10 || $0.value == 13 })
            .compactMap { parseLine(String($0), room: room) }
    }

    private static func parseLine(_ line: String, room: Substring) -> TwitchChatEvent? {
        guard line.utf8.count <= 8192 else { return nil }
        var rest = line[...]
        var tags: [Substring: Substring] = [:]
        if rest.first == "@", let space = rest.firstIndex(of: " ") {
            for item in rest[rest.index(after: rest.startIndex)..<space].split(separator: ";") {
                if let equals = item.firstIndex(of: "=") {
                    tags[item[..<equals]] = item[item.index(after: equals)...]
                }
            }
            rest = rest[rest.index(after: space)...]
        }

        var prefix: Substring = ""
        if rest.first == ":", let space = rest.firstIndex(of: " ") {
            prefix = rest[rest.index(after: rest.startIndex)..<space]
            rest = rest[rest.index(after: space)...]
        }

        let separator = rest.range(of: " :")
        let body = separator.map { rest[$0.upperBound...] }
        let words = (separator.map { rest[..<$0.lowerBound] } ?? rest).split(separator: " ")
        guard let command = words.first else { return nil }
        let destination = words.dropFirst().first ?? ""
        let inRoom = destination == room

        switch command {
        case "001": return .welcome
        case "PING":
            let payload = body ?? destination
            guard !payload.isEmpty else { return nil }
            return .ping(String(payload))
        case "RECONNECT": return .reconnect
        case "CAP": return words.contains("NAK") ? .unavailable : nil
        case "NOTICE":
            let denied = ["msg_banned", "msg_channel_suspended", "msg_room_not_found", "no_permission"]
            if destination == "*" || (inRoom && denied.contains(String(tags["msg-id"] ?? ""))) {
                return .unavailable
            }
            return nil
        case "ROOMSTATE": return inRoom ? .joined : nil
        case "PRIVMSG":
            guard inRoom, let rawBody = body, !rawBody.isEmpty,
                  let rawLogin = prefix.split(separator: "!", maxSplits: 1).first,
                  let login = normalizedLogin(String(rawLogin)), let id = identifier(tags["id"]) else { return nil }
            let text = rawBody.hasPrefix("\u{1}ACTION ") && rawBody.hasSuffix("\u{1}")
                ? rawBody.dropFirst(8).dropLast() : rawBody
            guard !text.isEmpty else { return nil }
            let userID = tags["user-id"].flatMap { UInt32($0) }.flatMap { $0 == 0 ? nil : $0 }
            return .message(TwitchChatMessage(id: id, login: login, displayName: displayName(tags["display-name"] ?? ""),
                                              color: color(tags["color"]), body: String(text), userID: userID,
                                              emotes: ChatRichText.spans(tags["emotes"], body: String(text)),
                                              bits: tags["bits"].flatMap { Int($0) }.flatMap { (1...100_000_000).contains($0) ? $0 : nil } ?? 0,
                                              isFirstMessage: tags["first-msg"] == "1",
                                              badges: TwitchChatBadge.parse(tags["badges"])))
        case "CLEARMSG":
            guard inRoom, let id = identifier(tags["target-msg-id"]) else { return nil }
            return .removeMessage(id)
        case "CLEARCHAT":
            guard inRoom else { return nil }
            guard let body else { return .clear(login: nil) }
            return normalizedLogin(String(body)).map { .clear(login: $0) }
        default: return nil
        }
    }

    private static func identifier(_ value: Substring?) -> String? {
        guard let value, (1...64).contains(value.utf8.count) else { return nil }
        return String(value)
    }

    private static func color(_ value: Substring?) -> UInt32? {
        guard let value, value.utf8.count == 7, value.first == "#" else { return nil }
        let hex = value.dropFirst()
        guard hex.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { return nil }
        return UInt32(hex, radix: 16)
    }

    private static func displayName(_ value: Substring) -> String {
        var name = ""
        var escaped = false
        for scalar in value.unicodeScalars {
            if escaped {
                switch scalar {
                case "s": name.append(" ")
                case ":": name.append(";")
                case "r", "n": break
                default: name.unicodeScalars.append(scalar)
                }
                escaped = false
            } else if scalar == "\\" {
                escaped = true
            } else if !CharacterSet.controlCharacters.contains(scalar) {
                name.unicodeScalars.append(scalar)
            }
        }
        return String(name.trimmingCharacters(in: .whitespaces).prefix(64))
    }
}

struct TwitchChatTranscript {
    private(set) var messages: [TwitchChatMessage] = []
    private static let limit = 200

    mutating func apply(_ events: [TwitchChatEvent]) {
        // Track the rolling window by index during a burst. Compact once
        // instead of shifting the full array and scanning for every message.
        guard !events.isEmpty else { return }
        var ids = Set(messages.map(\.id)), start = 0
        for event in events {
            switch event {
            case .message(let message):
                guard ids.insert(message.id).inserted else { continue }
                messages.append(message)
                if messages.count - start > Self.limit {
                    ids.remove(messages[start].id); start += 1
                }
            case .removeMessage(let id):
                guard ids.remove(id) != nil else { continue }
                if start > 0 { messages.removeFirst(start); start = 0 }
                messages.removeAll { $0.id == id }
            case .clear(let login):
                if start > 0 { messages.removeFirst(start); start = 0 }
                if let login { messages.removeAll { $0.login == login } }
                else { messages.removeAll() }
                ids = Set(messages.map(\.id))
            default: break
            }
        }
        if start > 0 { messages.removeFirst(start) }
    }
}

struct TwitchChatTimeline {
    private var live = TwitchChatTranscript()
    private var held: TwitchChatTranscript?
    private(set) var firstNewMessageID: String?

    var messages: [TwitchChatMessage] { (held ?? live).messages }
    var isPaused: Bool { held != nil }
    var unreadCount: Int { unread.count }

    private var unread: [TwitchChatMessage] {
        guard let held else { return [] }
        let seen = Set(held.messages.map(\.id))
        return live.messages.filter { !seen.contains($0.id) }
    }

    mutating func pause() {
        guard held == nil, !live.messages.isEmpty else { return }
        held = live
    }

    mutating func resume() {
        guard held != nil else { return }
        if let first = unread.first { firstNewMessageID = first.id }
        held = nil
    }

    mutating func reopen() {
        held = nil
        firstNewMessageID = nil
    }

    mutating func apply(_ events: [TwitchChatEvent]) {
        live.apply(events)
        if held != nil {
            // Apply moderation immediately without moving older rows out of
            // the reader's viewport as the live window fills and trims.
            held?.apply(events.filter {
                switch $0 {
                case .removeMessage, .clear: return true
                default: return false
                }
            })
            if held?.messages.isEmpty == true { resume() }
        }
    }
}

// One bounded FIFO between the socket parser and SwiftUI. Only wake the
// consumer when there is work; the coalescing interval limits view commits,
// not the number of messages retained or the order of moderation events.
actor TwitchChatBatchBuffer {
    static let capacity = 512
    static let interval: UInt64 = 75_000_000
    private let notifications: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var pending: [TwitchChatEvent] = []

    init() {
        let pair = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        notifications = pair.stream; signal = pair.continuation
    }

    func enqueue(_ events: [TwitchChatEvent]) async {
        var cursor = 0
        while cursor < events.count, !Task.isCancelled {
            let count = min(Self.capacity - pending.count, events.count - cursor)
            if count == 0 {
                // Backpressure only at the memory bound, never discard a
                // moderation event or enqueue an unbounded main-actor task.
                do { try await Task.sleep(nanoseconds: Self.interval) } catch { return }
                continue
            }
            pending.append(contentsOf: events[cursor..<(cursor + count)])
            cursor += count
            signal.yield(())
        }
    }

    func finish() { signal.finish() }

    func deliver(_ publish: @escaping @MainActor @Sendable ([TwitchChatEvent]) -> Void) async {
        for await _ in notifications {
            do { try await Task.sleep(nanoseconds: Self.interval) } catch { return }
            guard !Task.isCancelled else { return }
            let batch = pending
            pending.removeAll(keepingCapacity: true)
            if !batch.isEmpty { await publish(batch) }
        }
    }
}

// Chat owns one rolling window per player. SwiftUI owns the socket and
// scroll interaction, so collapsing the theatre does not retain a live feed.
@MainActor
final class TheatreChatSession: ObservableObject {
    @Published var timeline = TwitchChatTimeline()
    @Published var badges = ChatBadgeCatalogue()
    @Published var emotes: ChatEmoteCatalogue?
    @Published var cheers: ChatCheerCatalogue?
    var badgesLoaded = false
    private(set) var retired = false

    func retire() {
        retired = true
        timeline = TwitchChatTimeline()
    }
}
