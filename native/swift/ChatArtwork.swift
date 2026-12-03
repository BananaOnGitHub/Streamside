import SwiftUI
import UIKit
import ImageIO

private final class ChatArtworkRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(ChatArtworkRequest.allowed) == true ? request : nil)
    }
}

final class ChatArtwork: @unchecked Sendable {
    let first: UIImage
    let frames: [CGImage]
    let keyTimes: [NSNumber]
    let duration: TimeInterval
    let cost: Int

    init(frames: [CGImage], offsets: [TimeInterval], duration: TimeInterval, cost: Int) {
        first = UIImage(cgImage: frames[0])
        self.frames = frames
        self.duration = duration
        self.cost = cost
        keyTimes = offsets.map { NSNumber(value: $0 / duration) } + [1]
    }
}

actor ChatArtworkLoader {
    private let session: URLSession
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpMaximumConnectionsPerHost = 2
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 8
        config.urlCache = nil
        session = URLSession(configuration: config, delegate: ChatArtworkRedirect(), delegateQueue: nil)
    }
    func load(_ request: ChatArtworkRequest) async -> ChatArtwork? {
        for url in [request.animated, request.still].compactMap({ $0 }) {
            guard !Task.isCancelled else { return nil }
            guard ChatArtworkRequest.allowed(url) else { continue }
            do {
                let (data, response) = try await session.data(from: url)
                guard !Task.isCancelled, let http = response as? HTTPURLResponse, http.statusCode == 200,
                      http.url.map(ChatArtworkRequest.allowed) == true,
                      http.mimeType?.hasPrefix("image/") == true, data.count <= 1_500_000 else { continue }
                if let art = Self.decode(data) { return art }
            } catch { if Task.isCancelled { return nil } }
        }
        return nil
    }
    // Keep fast animations intact by trading decoded resolution for frames.
    // Exceptionally long sequences are sampled within the same memory budget,
    // preserving the elapsed time between the frames that remain.
    static func decode(_ data: Data) -> ChatArtwork? {
        guard data.count <= 1_500_000, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        let timingCount = count <= 1024 ? count : 1
        let retained = min(timingCount, 180)
        let budget = 2_000_000
        let maxPixelSize = (1...84).last { pixels in
            let rowBytes = ((pixels * 4 + 63) / 64) * 64
            return rowBytes * pixels * retained <= budget
        } ?? 1
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true]
        let webPDelays = webPFrameDelays(data, expected: timingCount)
        var frames: [CGImage] = [], offsets: [TimeInterval] = []
        var duration = 0.0, cost = 0
        for index in 0..<timingCount {
            guard !Task.isCancelled else { return nil }
            if index == frames.count * timingCount / retained {
                guard let frame = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { return nil }
                cost += frame.bytesPerRow * frame.height
                guard cost <= budget else { return nil }
                offsets.append(duration)
                frames.append(frame)
            }
            let delay = webPDelays?[index] ?? imageDelay(source, index: index)
            duration += min(10, delay.isFinite && delay > 0 ? delay : 0.1)
        }
        guard !frames.isEmpty else { return nil }
        return ChatArtwork(frames: frames, offsets: offsets, duration: duration, cost: cost)
    }

    private static func imageDelay(_ source: CGImageSource, index: Int) -> TimeInterval {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let webp = properties?[kCGImagePropertyWebPDictionary] as? [CFString: Any]
        let png = properties?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
        let gifDelay = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
            ?? gif?[kCGImagePropertyGIFDelayTime] as? Double
        let webpDelay = webp?[kCGImagePropertyWebPUnclampedDelayTime] as? Double
            ?? webp?[kCGImagePropertyWebPDelayTime] as? Double
        let pngDelay = png?[kCGImagePropertyAPNGUnclampedDelayTime] as? Double
            ?? png?[kCGImagePropertyAPNGDelayTime] as? Double
        return gifDelay ?? webpDelay ?? pngDelay ?? 0.1
    }

    // The RIFF animation frame header stores duration in milliseconds.
    // ImageIO still owns decoding and compositing the actual frame pixels.
    private static func webPFrameDelays(_ data: Data, expected: Int) -> [TimeInterval]? {
        guard expected > 1 else { return nil }
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [TimeInterval]? in
            guard bytes.count >= 12, bytes[0..<4].elementsEqual("RIFF".utf8),
                  bytes[8..<12].elementsEqual("WEBP".utf8) else { return nil }
            var cursor = 12
            var delays: [TimeInterval] = []
            while cursor + 8 <= bytes.count {
                let length = Int(bytes.loadUnaligned(fromByteOffset: cursor + 4, as: UInt32.self).littleEndian)
                let start = cursor + 8
                guard length <= bytes.count - start else { return nil }
                if bytes[cursor..<(cursor + 4)].elementsEqual("ANMF".utf8) {
                    guard length >= 16, delays.count < expected else { return nil }
                    let ms = Int(bytes[start + 12]) | Int(bytes[start + 13]) << 8 | Int(bytes[start + 14]) << 16
                    delays.append(Double(ms) / 1000)
                }
                cursor = start + length + (length & 1)
            }
            return delays.count == expected ? delays : nil
        }
    }
}

@MainActor
final class ChatArtworkStore: ObservableObject {
    @Published private(set) var images: [ChatArtworkRequest: ChatArtwork] = [:]
    @Published private(set) var failed: Set<ChatArtworkRequest> = []
    private let loader = ChatArtworkLoader()
    private var wanted: [ChatArtworkRequest] = []
    private var attempted: [ChatArtworkRequest: TimeInterval] = [:]
    private var order: [ChatArtworkRequest] = []
    private var worker: Task<Void, Never>?
    private var active = false
    func setActive(_ value: Bool) {
        active = value
        if value { startIfNeeded() }
        else { worker?.cancel(); wanted = [] }
    }
    func update(_ requests: [ChatArtworkRequest]) {
        var seen = Set<ChatArtworkRequest>()
        wanted = Array(requests.filter { seen.insert($0).inserted }.prefix(48))
        startIfNeeded()
    }
    private func next() -> ChatArtworkRequest? {
        let now = ProcessInfo.processInfo.systemUptime
        return wanted.first { images[$0] == nil && attempted[$0].map { now - $0 >= 90 } != false }
    }
    private func startIfNeeded() {
        guard active, worker == nil, next() != nil else { return }
        worker = Task {
            while active, !Task.isCancelled, let key = next() {
                let art = await loader.load(key)
                guard active, !Task.isCancelled else { break }
                attempted[key] = ProcessInfo.processInfo.systemUptime
                order.removeAll { $0 == key }; order.append(key)
                if let art { failed.remove(key); images[key] = art; SSNChatArtEvent(art.frames.count == 1 ? 4 : 5) }
                else { failed.insert(key); SSNChatArtEvent(6) }
                while order.count > 96 || images.values.reduce(0, { $0 + $1.cost }) > 12 * 1024 * 1024 {
                    let evicted = order.removeFirst()
                    images.removeValue(forKey: evicted); failed.remove(evicted)
                    // Keep a short suppression for a visible but evicted asset.
                    if !wanted.contains(evicted) { attempted.removeValue(forKey: evicted) }
                }
                if attempted.count > 192 { attempted = attempted.filter { order.contains($0.key) || wanted.contains($0.key) } }
            }
            worker = nil
            if Task.isCancelled { startIfNeeded() }
        }
    }
}

// Core Animation applies discrete frames at their source timestamps.
final class ChatInlineArtworkView: UIView {
    private var artwork: ChatArtwork?
    private var animateArtwork = false
    private let animationKey = "chat.frames"

    func show(_ next: ChatArtwork?, animated: Bool) {
        guard artwork !== next || animateArtwork != animated else { return }
        artwork = next
        animateArtwork = animated
        layer.contentsGravity = .resizeAspect
        layer.contents = next?.first.cgImage
        updateAnimation()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateAnimation()
    }

    private func updateAnimation() {
        layer.removeAnimation(forKey: animationKey)
        guard window != nil, animateArtwork, let artwork, artwork.frames.count > 1 else { return }
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.calculationMode = .discrete
        animation.values = artwork.frames
        animation.keyTimes = artwork.keyTimes
        animation.duration = artwork.duration
        animation.repeatCount = .infinity
        layer.add(animation, forKey: animationKey)
    }
}

struct ChatAnimatedArtwork: UIViewRepresentable {
    let artwork: ChatArtwork?
    let original: String
    let failed: Bool
    let animate: Bool
    let displaySize: CGSize
    func makeUIView(context: Context) -> ChatInlineArtworkView {
        let view = ChatInlineArtworkView()
        view.clipsToBounds = true
        view.isAccessibilityElement = true
        view.accessibilityTraits = .image
        view.accessibilityIdentifier = "chat.artwork-slot"
        return view
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ChatInlineArtworkView, context: Context) -> CGSize? {
        displaySize
    }
    func updateUIView(_ view: ChatInlineArtworkView, context: Context) {
        view.show(artwork, animated: animate)
        view.backgroundColor = artwork == nil ? UIColor.secondaryLabel.withAlphaComponent(failed ? 0.20 : 0.10) : .clear
        view.layer.cornerRadius = artwork == nil ? 4 : 0
        view.accessibilityLabel = original
        view.accessibilityValue = artwork != nil ? "Artwork loaded" : (failed ? "Artwork unavailable" : "Artwork pending")
    }
    static func dismantleUIView(_ view: ChatInlineArtworkView, coordinator: ()) {
        view.show(nil, animated: false)
    }
}

// A flowing inline layout keeps emotes and their surrounding words in the
// same paragraph, without imposing square artwork or fixed-width characters.
struct ChatInlineLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? 300, subviews: subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrange(width: bounds.width, subviews: subviews)
        for (index, rect) in layout.rects.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                                  anchor: .topLeading, proposal: ProposedViewSize(rect.size))
        }
    }
    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, rects: [CGRect]) {
        let limit = max(1, width)
        var rects: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0, start = 0
        func finish() {
            for index in start..<rects.count { rects[index].origin.y = y + (height - rects[index].height) / 2 }
            y += height
            start = rects.count; x = 0; height = 0
        }
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            if size.width > limit { size = view.sizeThatFits(ProposedViewSize(width: limit, height: nil)) }
            if x > 0 && x + size.width > limit { finish(); y += 2 }
            rects.append(CGRect(x: x, y: y, width: min(limit, size.width), height: size.height))
            x += size.width; height = max(height, size.height)
        }
        finish()
        return (CGSize(width: limit, height: y), rects)
    }
}

struct ChatRichRow: View {
    let author: String
    let authorColor: Color
    let parts: [ChatRichText.Part]
    let images: [ChatArtworkRequest: ChatArtwork]
    var failed: Set<ChatArtworkRequest> = []
    let animate: Bool
    @ScaledMetric(relativeTo: .subheadline) private var iconHeight: CGFloat = 23
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ChatInlineLayout {
            Text(verbatim: author + ": ").bold().foregroundColor(authorColor)
            ForEach(parts.indices, id: \.self) { index in
                switch parts[index] {
                case .text(let text):
                    let words = ChatRichText.words(text)
                    ForEach(words.indices, id: \.self) { index in
                        Text(verbatim: words[index])
                    }
                case .emote(let original, let art, let overlays):
                    icon(art, original: original)
                        .overlay {
                            ForEach(overlays.indices, id: \.self) { index in
                                let layer = overlays[index]
                                // A pending overlay must not obscure a loaded base emote.
                                if images[layer.artwork] != nil { icon(layer.artwork, original: layer.code) }
                            }
                        }
                case .cheer(let original, let amount, let rgb, let art):
                    HStack(spacing: 2) {
                        icon(art, original: original)
                        Text(verbatim: String(amount)).bold().foregroundColor(Color(red: Double((rgb >> 16) & 255) / 255,
                            green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255))
                    }.fixedSize()
                }
            }
        }.font(.subheadline)
    }
    @ViewBuilder private func icon(_ key: ChatArtworkRequest, original: String) -> some View {
        let art = images[key]
        let natural = art.map { $0.first.size.width / max(1, $0.first.size.height) }
        let ratio = max(0.25, min(4, key.reservedAspectRatio.map { CGFloat($0) } ?? natural ?? 1))
        let size = CGSize(width: iconHeight * ratio, height: iconHeight)
        ChatAnimatedArtwork(artwork: art, original: original, failed: failed.contains(key), animate: animate && !reduceMotion, displaySize: size)
            .frame(width: size.width, height: size.height)
            .clipped()
    }
}

struct ChatBadgeStrip: View {
    let badges: [ChatBadgeCatalogue.Badge]
    let images: [ChatArtworkRequest: ChatArtwork]
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 15

    var body: some View {
        HStack(spacing: 3) {
            ForEach(badges.indices, id: \.self) { index in
                let badge = badges[index]
                if let image = images[badge.artwork]?.first {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(width: size, height: size)
                } else {
                    Color.clear.frame(width: size, height: size)
                }
            }
        }
        .frame(height: size + 3, alignment: .bottom)
        .accessibilityHidden(true)
    }
}
