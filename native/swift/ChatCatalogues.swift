import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct TwitchChatBadge: Hashable, Sendable {
    let set: String
    let version: String

    init?(set: String, version: String) {
        guard ChatRichText.validID(set), ChatRichText.validID(version) else { return nil }
        self.set = set
        self.version = version
    }

    static func parse(_ tag: Substring?) -> [Self] {
        guard let tag, tag.utf8.count <= 2048 else { return [] }
        var seen = Set<Self>()
        return tag.split(separator: ",").prefix(16).compactMap { item in
            let pair = item.split(separator: "/", omittingEmptySubsequences: false)
            guard pair.count == 2, let badge = Self(set: String(pair[0]), version: String(pair[1])),
                  seen.insert(badge).inserted else { return nil }
            return badge
        }
    }
}

struct ChatBadgeCatalogue: Equatable, Sendable {
    struct Badge: Equatable, Sendable {
        let title: String
        let artwork: ChatArtworkRequest
    }
    private var badges: [TwitchChatBadge: Badge] = [:]

    mutating func merge(_ rows: [[String: String]]) {
        for row in rows.prefix(4096) {
            guard let set = row["set"], let version = row["version"],
                  let badge = TwitchChatBadge(set: set, version: version),
                  let text = row["url"], let url = URL(string: text),
                  url.host == "static-cdn.jtvnw.net", url.path.hasPrefix("/badges/"),
                  ChatArtworkRequest.allowed(url) else { continue }
            badges[badge] = Badge(title: row["title"].flatMap { $0.isEmpty ? nil : $0 } ?? set,
                                  artwork: .init(animated: nil, still: url, reservedAspectRatio: 1))
        }
    }

    func artwork(for badges: [TwitchChatBadge]) -> [Badge] {
        badges.compactMap { self.badges[$0] }
    }
}

struct ChatEmoteCatalogue: Sendable {
    struct Entry: Sendable {
        let artwork: ChatArtworkRequest
        var overlay = false
    }
    let revision = UUID()
    var entries: [String: Entry] = [:]
}

enum ChatEmoteProvider: CaseIterable, Equatable, Sendable {
    // Merge low to high. Room aliases take precedence over all globals.
    case frankerFaceZ, betterTTV, sevenTV

    func endpoint(channelID: String?) -> URL {
        switch self {
        case .frankerFaceZ:
            return URL(string: "https://api.frankerfacez.com/v1/" + (channelID.map { "room/id/" + $0 } ?? "set/global"))!
        case .betterTTV:
            return URL(string: "https://api.betterttv.net/3/cached/" + (channelID.map { "users/twitch/" + $0 } ?? "emotes/global"))!
        case .sevenTV:
            return URL(string: "https://7tv.io/v3/" + (channelID.map { "users/twitch/" + $0 } ?? "emote-sets/global"))!
        }
    }

    func decode(_ data: Data, room: Bool) -> [String: ChatEmoteCatalogue.Entry]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let object = json as? [String: Any] ?? [:]
        let rows: [[String: Any]]
        switch self {
        case .frankerFaceZ:
            guard let sets = object["sets"] as? [String: [String: Any]] else { return nil }
            let ids: [Int]
            if room {
                guard let room = object["room"] as? [String: Any], let id = room["set"] as? Int else { return nil }
                ids = [id]
            } else {
                guard let defaults = object["default_sets"] as? [Int] else { return nil }
                ids = defaults
            }
            rows = ids.prefix(16).flatMap { (sets[String($0)]?["emoticons"] as? [[String: Any]] ?? []).prefix(2048) }
        case .betterTTV:
            if room {
                guard let shared = object["sharedEmotes"] as? [[String: Any]],
                      let own = object["channelEmotes"] as? [[String: Any]] else { return nil }
                rows = Array(shared.prefix(1024)) + Array(own.prefix(1024))
            } else {
                guard let globals = json as? [[String: Any]] else { return nil }
                rows = globals
            }
        case .sevenTV:
            let set = room ? object["emote_set"] as? [String: Any] : object
            if room, object["emote_set"] is NSNull { return [:] }
            guard let set else { return nil }
            rows = set["emotes"] as? [[String: Any]] ?? []
        }
        var entries: [String: ChatEmoteCatalogue.Entry] = [:]
        for row in rows.prefix(2048) {
            let rawName = row[self == .betterTTV ? "code" : "name"]
            guard let name = rawName as? String, (1...128).contains(name.utf8.count),
                  !name.contains(where: \.isWhitespace), let entry = entry(row) else { continue }
            entries[name] = entry
        }
        return entries
    }

    private func entry(_ row: [String: Any]) -> ChatEmoteCatalogue.Entry? {
        switch self {
        case .betterTTV:
            guard let id = row["id"] as? String, ChatRichText.validID(id),
                  let url = URL(string: "https://cdn.betterttv.net/emote/" + id + "/2x") else { return nil }
            let animated = row["animated"] as? Bool ?? ((row["imageType"] as? String) == "gif")
            return .init(artwork: .init(animated: animated ? url : nil, still: animated ? nil : url))
        case .frankerFaceZ:
            let still = ffzURL(row["urls"])
            let animated = ffzURL(row["animated"])
            guard animated != nil || still != nil else { return nil }
            return .init(artwork: .init(animated: animated, still: still,
                                       reservedAspectRatio: aspect(row["width"], row["height"])))
        case .sevenTV:
            guard let data = row["data"] as? [String: Any],
                  let host = data["host"] as? [String: Any],
                  let base = host["url"] as? String,
                  let files = host["files"] as? [[String: Any]] else { return nil }
            for scale in ["2x", "1x", "3x", "4x"] {
                guard let file = files.first(where: { ($0["name"] as? String) == scale + ".webp" }),
                      let url = imageURL(base + "/" + scale + ".webp", hosts: ["cdn.7tv.app", "cdn.7tv.io"]) else { continue }
                let animated = data["animated"] as? Bool == true || (file["frame_count"] as? Int ?? 1) > 1
                let still = (file["static_name"] as? String) == scale + "_static.webp"
                    ? imageURL(base + "/" + scale + "_static.webp", hosts: ["cdn.7tv.app", "cdn.7tv.io"]) : nil
                let overlay = (row["flags"] as? Int ?? 0) & 1 != 0
                return .init(artwork: .init(animated: animated ? url : nil, still: animated ? still : url,
                                           reservedAspectRatio: aspect(file["width"], file["height"])), overlay: overlay)
            }
            return nil
        }
    }

    private func ffzURL(_ value: Any?) -> URL? {
        guard let sizes = value as? [String: String] else { return nil }
        return ["2", "1", "4"].compactMap { sizes[$0] }.compactMap {
            imageURL($0, hosts: ["cdn.frankerfacez.com", "cdn2.frankerfacez.com"])
        }.first
    }

    private func imageURL(_ value: String, hosts: Set<String>) -> URL? {
        guard value.utf8.count <= 2048,
              let url = URL(string: value.hasPrefix("//") ? "https:" + value : value),
              let host = url.host, hosts.contains(host), ChatArtworkRequest.allowed(url) else { return nil }
        return url
    }

    private func aspect(_ width: Any?, _ height: Any?) -> Double? {
        guard let w = width as? Int, let h = height as? Int, w > 0, h > 0 else { return nil }
        return Double(w) / Double(h)
    }
}

private final class ChatCatalogueRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

actor ChatEmoteClient {
    static let shared = ChatEmoteClient()
    private struct Cached {
        let entries: [String: ChatEmoteCatalogue.Entry]
        let expires: TimeInterval
    }
    private let session: URLSession
    private var cache: [URL: Cached] = [:]

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 7
        session = URLSession(configuration: configuration, delegate: ChatCatalogueRedirect(), delegateQueue: nil)
    }

    func catalogue(channelID: String?) async -> ChatEmoteCatalogue {
        let id = channelID.flatMap { value in
            (1...32).contains(value.utf8.count) && value.utf8.allSatisfy { (48...57).contains($0) } ? value : nil
        }
        let requests = [String?.none, id].prefix(id == nil ? 1 : 2).flatMap { room in
            ChatEmoteProvider.allCases.map { ($0, room) }
        }
        return await withTaskGroup(of: (Int, [String: ChatEmoteCatalogue.Entry]).self) { group in
            for (index, request) in requests.enumerated() {
                group.addTask { (index, await self.load(request.0, channelID: request.1)) }
            }
            var sets: [Int: [String: ChatEmoteCatalogue.Entry]] = [:]
            for await (index, entries) in group { sets[index] = entries }
            var result = ChatEmoteCatalogue()
            for index in requests.indices {
                if let entries = sets[index] { result.entries.merge(entries) { _, new in new } }
            }
            return result
        }
    }

    private func load(_ provider: ChatEmoteProvider, channelID: String?) async -> [String: ChatEmoteCatalogue.Entry] {
        let url = provider.endpoint(channelID: channelID)
        let now = ProcessInfo.processInfo.systemUptime
        let previous = cache[url]
        if let previous, previous.expires > now { return previous.entries }
        let entries: [String: ChatEmoteCatalogue.Entry]?
        do {
            let (data, response) = try await session.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode
            if status == 404, channelID != nil { entries = [:] }
            else if status == 200, data.count <= 4_000_000 {
                entries = provider.decode(data, room: channelID != nil)
            } else { entries = nil }
        } catch { entries = nil }
        guard !Task.isCancelled else { return [:] }
        let result = entries ?? previous?.entries ?? [:]
        cache[url] = Cached(entries: result, expires: now + (entries == nil ? 30 : 600))
        if cache.count > 24, let oldest = cache.min(by: { $0.value.expires < $1.value.expires })?.key {
            cache.removeValue(forKey: oldest)
        }
        return result
    }
}
