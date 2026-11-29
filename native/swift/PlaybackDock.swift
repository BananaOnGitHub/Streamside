import SwiftUI
import UIKit
import Combine

private struct DockGlass: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduceTransparency { content.background(Color(uiColor: .secondarySystemBackground), in: shape) }
        else if #available(iOS 26.0, *) { content.glassEffect(.regular, in: shape) }
        else { content.background(.regularMaterial, in: shape) }
    }
}

private struct DockNavigation: View {
    let compact: Bool
    let showTabs: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            Button(action: showTabs) {
                VStack(spacing: 3) {
                    Image(systemName: "heart.fill").font(.system(size: 21, weight: .semibold))
                    if !compact { Text("Followed").font(.caption2.weight(.semibold)) }
                }
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(compact ? "Followed, show tabs" : "Followed")
            .accessibilityAddTraits(.isSelected)
            .accessibilityIdentifier("dock.followed")
            if !compact {
                Button(action: {}) {
                    VStack(spacing: 3) {
                        Image(systemName: "magnifyingglass").font(.system(size: 21, weight: .semibold))
                        Text("Search").font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(true)
                .accessibilityLabel("Search, coming later")
                .accessibilityIdentifier("dock.search")
            }
        }
        .padding(4)
        .modifier(DockGlass(radius: 29))
    }
}

// One persistent video slot moves across the shell's coordinate space. The
// theatre and dock supply their own hit targets above it, never another media
// representable. This view is also exercised with an actual synthetic UIView.
struct PlaybackDockScene<Feed: View, Video: View, Theatre: View>: View {
    let mode: PlaybackPresentationMode?
    let aspectRatio: Double
    let showBar: Bool
    let compact: Bool
    let showTabs: () -> Void
    let expand: () -> Void
    let stop: () -> Void
    let feed: (CGFloat) -> Feed
    let video: () -> Video
    let theatre: () -> Theatre
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var docked: Bool { mode == .docked }
    private var expanded: Bool { mode == .theatre }
    private var minimizedTabs: Bool { docked && compact }
    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.88) }

    init(mode: PlaybackPresentationMode?, aspectRatio: Double, showBar: Bool, compact: Bool,
         showTabs: @escaping () -> Void, expand: @escaping () -> Void, stop: @escaping () -> Void,
         @ViewBuilder feed: @escaping (CGFloat) -> Feed, @ViewBuilder video: @escaping () -> Video,
         @ViewBuilder theatre: @escaping () -> Theatre) {
        self.mode = mode; self.aspectRatio = aspectRatio; self.showBar = showBar; self.compact = compact
        self.showTabs = showTabs; self.expand = expand; self.stop = stop
        self.feed = feed; self.video = video; self.theatre = theatre
    }
    var body: some View {
        GeometryReader { proxy in
            let layout = PlaybackDockLayout(size: proxy.size, aspectRatio: aspectRatio, docked: docked, compact: minimizedTabs)
            let videoRect = expanded ? layout.theatre : layout.video
            ZStack(alignment: .topLeading) {
                feed(showBar ? layout.reservedHeight : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(!expanded).accessibilityHidden(expanded)
                    .zIndex(0)
                if showBar && !expanded {
                    DockNavigation(compact: minimizedTabs, showTabs: showTabs)
                        .frame(width: layout.tabs.width, height: layout.tabs.height)
                        .position(x: layout.tabs.midX, y: layout.tabs.midY)
                        .transition(.opacity).zIndex(1)
                }
                if expanded {
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                        .transition(.opacity).zIndex(2)
                }
                if docked {
                    Color.clear.modifier(DockGlass(radius: 20))
                        .frame(width: layout.panel.width, height: layout.panel.height)
                        .position(x: layout.panel.midX, y: layout.panel.midY)
                        .allowsHitTesting(false).transition(.opacity).zIndex(3)
                }
                if mode != nil {
                    video()
                        .frame(width: videoRect.width, height: videoRect.height)
                        .clipShape(RoundedRectangle(cornerRadius: expanded ? 0 : 15, style: .continuous))
                        .position(x: videoRect.midX, y: videoRect.midY)
                        .allowsHitTesting(false).accessibilityHidden(true)
                        .zIndex(4)
                }
                if expanded {
                    theatre().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .transition(.opacity).zIndex(5)
                } else if docked {
                    Button(action: expand) {
                        Color.clear.frame(width: layout.video.width, height: layout.video.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Expand stream")
                    .accessibilityIdentifier("dock.expand")
                    .position(x: layout.video.midX, y: layout.video.midY).zIndex(6)
                    Button(action: stop) {
                        Image(systemName: "xmark").font(.caption.weight(.semibold))
                            .foregroundStyle(.white).frame(width: 27, height: 27)
                            .background(.black.opacity(0.66), in: Circle())
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Stop stream")
                    .accessibilityIdentifier("dock.stop")
                    .position(x: layout.video.maxX - 18, y: layout.video.minY + 18).zIndex(7)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .animation(motion, value: mode)
        .animation(motion, value: compact)
        .animation(motion, value: aspectRatio)
    }
}

// Only a user-driven scroll is allowed to change the bar. The inset animation
// itself, feed refresh and programmatic list updates must not collapse it.
@MainActor final class DockScrollController: ObservableObject {
    @Published private(set) var compact = false
    private var tracker = PlaybackDockScroll()
    func update(from old: CGFloat, to new: CGFloat) {
        if tracker.update(from: old, to: new) { compact = tracker.compact }
    }
    func expand() { tracker.expand(); if compact { compact = false } }
}

struct DockScrollObserver: ViewModifier {
    let enabled: Bool
    let state: DockScrollController
    @State private var scrolling = false
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, phase in
                scrolling = phase == .interacting
            }.onScrollGeometryChange(for: CGFloat.self) { geometry in
                (max(0, geometry.contentOffset.y + geometry.contentInsets.top) / 4).rounded(.down) * 4
            } action: { old, new in
                if enabled && scrolling { state.update(from: old, to: new) }
            }
        } else {
            content.simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                if enabled, abs(value.translation.height) > abs(value.translation.width) {
                    state.update(from: 100, to: 100 - value.translation.height)
                }
            })
        }
    }
}
