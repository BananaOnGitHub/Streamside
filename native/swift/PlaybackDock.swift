import SwiftUI
import UIKit
import Combine

private struct DockGlass: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduceTransparency { content.background(Color(uiColor: .secondarySystemBackground), in: shape) }
        else if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 0) { content.glassEffect(.regular, in: shape) }
        }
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
        .clipShape(RoundedRectangle(cornerRadius: 29, style: .continuous))
        .modifier(DockGlass(radius: 29))
    }
}

// The close control overlaps the upper-right video corner visually, but
// the two controls must never compete for the same touch.
private struct DockExpandHitShape: Shape {
    let stopReady: Bool
    func path(in rect: CGRect) -> Path {
        guard stopReady else { return Path(rect) }
        let overlap = PlaybackDockLayout.stopCenterInset + PlaybackDockLayout.stopHitSize / 2
        let left = max(rect.minX, rect.maxX - overlap)
        let bottom = min(rect.maxY, rect.minY + overlap)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: left, y: bottom))
        path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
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
    let closing: Bool
    let showTabs: () -> Void
    let expand: () -> Void
    let stop: () -> Void
    let finishStop: () -> Void
    let feed: (CGFloat) -> Feed
    let video: () -> Video
    let theatre: (CGSize, CGFloat) -> Theatre
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visualMode: PlaybackPresentationMode?
    @State private var closeReady = false
    @State private var arrivalGeneration: UInt64 = 0
    @State private var legacyArrival: Task<Void, Never>?
    @State private var visualClosing = false
    @State private var closeGeneration: UInt64 = 0
    @State private var legacyClose: Task<Void, Never>?
    private var docked: Bool { visualMode == .docked }
    private var expanded: Bool { visualMode == .theatre }
    private var minimizedTabs: Bool { docked && compact }
    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.88) }

    init(mode: PlaybackPresentationMode?, aspectRatio: Double, showBar: Bool, compact: Bool, closing: Bool = false,
         showTabs: @escaping () -> Void, expand: @escaping () -> Void, stop: @escaping () -> Void,
         finishStop: @escaping () -> Void,
         @ViewBuilder feed: @escaping (CGFloat) -> Feed, @ViewBuilder video: @escaping () -> Video,
         @ViewBuilder theatre: @escaping (CGSize, CGFloat) -> Theatre) {
        self.mode = mode; self.aspectRatio = aspectRatio; self.showBar = showBar; self.compact = compact; self.closing = closing
        _visualMode = State(initialValue: mode); _closeReady = State(initialValue: mode == .docked)
        self.showTabs = showTabs; self.expand = expand; self.stop = stop; self.finishStop = finishStop
        self.feed = feed; self.video = video; self.theatre = theatre
    }
    var body: some View {
        GeometryReader { proxy in
            let layout = PlaybackDockLayout(size: proxy.size, aspectRatio: aspectRatio, docked: docked, compact: minimizedTabs)
            let videoRect = expanded ? layout.theatre : layout.video
            let navLayout = visualClosing ? PlaybackDockLayout(size: proxy.size, aspectRatio: aspectRatio, docked: false, compact: false) : layout
            ZStack(alignment: .topLeading) {
                feed(showBar ? navLayout.reservedHeight : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(!expanded).accessibilityHidden(expanded)
                    .zIndex(0)
                if showBar && !expanded {
                    // During the diagonal compact transition the media's
                    // intermediate rect can intersect the tab bar. Keep the
                    // clipped navigation surface in front of the actual video.
                    DockNavigation(compact: minimizedTabs && !visualClosing, showTabs: showTabs)
                        .frame(width: navLayout.tabs.width, height: navLayout.tabs.height)
                        .compositingGroup()
                        .position(x: navLayout.tabs.midX, y: navLayout.tabs.midY)
                        .transition(.opacity).zIndex(8)
                }
                if expanded {
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                        .transition(.opacity).zIndex(2)
                }
                if docked {
                    Color.clear.modifier(DockGlass(radius: 20))
                        .frame(width: layout.panel.width, height: layout.panel.height)
                        .position(x: layout.panel.midX, y: layout.panel.midY)
                        .compositingGroup().opacity(visualClosing ? 0 : 1)
                        .allowsHitTesting(false).transition(.opacity).zIndex(3)
                }
                if visualMode != nil {
                    video()
                        .frame(width: videoRect.width, height: videoRect.height)
                        .clipShape(RoundedRectangle(cornerRadius: expanded ? 0 : 15, style: .continuous))
                        .position(x: videoRect.midX, y: videoRect.midY)
                        .opacity(visualClosing ? 0 : 1)
                        .allowsHitTesting(false).accessibilityHidden(true)
                        .zIndex(4)
                }
                if expanded {
                    theatre(layout.theatre.size, proxy.size.width).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .transition(.opacity).zIndex(5)
                } else if docked {
                    Button(action: expand) {
                        Color.clear.frame(width: layout.video.width, height: layout.video.height)
                            .contentShape(.interaction, DockExpandHitShape(stopReady: closeReady && !visualClosing && !closing))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Expand stream")
                    .accessibilityIdentifier("dock.expand")
                    .allowsHitTesting(!closing).accessibilityHidden(closing)
                    .position(x: layout.video.midX, y: layout.video.midY).zIndex(6)
                    Button(action: stop) {
                        Image(systemName: "xmark").font(.caption.weight(.semibold))
                            .foregroundStyle(.white).frame(width: 27, height: 27)
                            .background(.black.opacity(0.66), in: Circle())
                            .frame(width: PlaybackDockLayout.stopHitSize, height: PlaybackDockLayout.stopHitSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Stop stream")
                    .accessibilityIdentifier("dock.stop")
                    .opacity(closeReady && !visualClosing ? 1 : 0)
                    .allowsHitTesting(closeReady && !closing).accessibilityHidden(!closeReady || closing)
                    .position(x: layout.video.maxX - PlaybackDockLayout.stopCenterInset,
                              y: layout.video.minY + PlaybackDockLayout.stopCenterInset).zIndex(7)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .animation(motion, value: compact)
        .animation(motion, value: aspectRatio)
        .onChange(of: mode) { transition(to: $0) }
        .onChange(of: closing) { transitionClose(to: $0) }
        .onDisappear {
            legacyArrival?.cancel(); arrivalGeneration &+= 1
            legacyClose?.cancel(); closeGeneration &+= 1
        }
    }

    private func transitionClose(to requested: Bool) {
        closeGeneration &+= 1
        let generation = closeGeneration
        legacyClose?.cancel(); legacyClose = nil
        guard requested else { visualClosing = false; return }
        let complete = {
            guard closeGeneration == generation, visualClosing else { return }
            finishStop()
        }
        let fade = Animation.easeOut(duration: PlaybackDockTiming.closeFade)
        if #available(iOS 17.0, *) {
            withAnimation(fade, completionCriteria: .removed) { visualClosing = true } completion: { complete() }
        } else {
            withAnimation(fade) { visualClosing = true }
            legacyClose = Task { @MainActor in
                do { try await Task.sleep(nanoseconds: UInt64(PlaybackDockTiming.legacyRetirementDelay * 1_000_000_000)) }
                catch { return }
                complete()
            }
        }
    }

    private func transition(to target: PlaybackPresentationMode?) {
        arrivalGeneration &+= 1
        let generation = arrivalGeneration
        legacyArrival?.cancel(); legacyArrival = nil
        closeReady = false
        if target == nil {
            // A closing panel has already faded; account loss must not retain
            // a black/stale frame in an outgoing presentation animation.
            var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
            withTransaction(transaction) { visualMode = nil }
            return
        }
        guard target == .docked else { withAnimation(motion) { visualMode = target }; return }
        let reveal = {
            guard arrivalGeneration == generation, visualMode == .docked else { return }
            withAnimation(.easeIn(duration: PlaybackDockTiming.closeReveal)) { closeReady = true }
        }
        if reduceMotion {
            visualMode = target; reveal()
        } else if #available(iOS 17.0, *) {
            // This is the actual position/size animation transaction, not a
            // fixed timer guessing when the spring has settled.
            withAnimation(motion, completionCriteria: .removed) { visualMode = target } completion: { reveal() }
        } else {
            withAnimation(motion) { visualMode = target }
            legacyArrival = Task { @MainActor in
                do { try await Task.sleep(nanoseconds: UInt64(PlaybackDockTiming.legacyArrivalDelay * 1_000_000_000)) }
                catch { return }
                reveal()
            }
        }
    }
}

// Shared by the real theatre and the coordinate fixture: the controls and
// details start at precisely the same keyboard-aware bounds as live video.
struct TheatreVideoSlot<Content: View>: View {
    let size: CGSize
    let content: Content
    init(size: CGSize, @ViewBuilder content: () -> Content) { self.size = size; self.content = content() }
    var body: some View {
        content.frame(width: size.width, height: size.height)
            .clipped().frame(maxWidth: .infinity, alignment: .center)
    }
}

// A matching dock is the only player for this channel. Let the user expand
// that facade rather than allocate, decode or request a second live preview.
struct ProfilePlayingNotice: View {
    let watch: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            Label("This stream is playing", systemImage: "play.rectangle.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("profile.already-playing")
            Button(action: watch) { Label("Watch stream", systemImage: "play.fill") }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("profile.watch")
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// A single, stable UIKit navigation container hosted beneath the dock.
// Clearance updates are published asynchronously to the separate SwiftUI roots
// (feed and profile) rather than replacing their controllers or navigation state.
@MainActor final class DockBrowsingClearance: ObservableObject {
    @Published private(set) var height: CGFloat = 0
    func update(_ height: CGFloat) {
        guard self.height != height else { return }
        self.height = height
    }
}

@MainActor struct DockBrowsingNavigation: UIViewControllerRepresentable {
    let controller: ProfileNavigationController
    let clearance: DockBrowsingClearance
    let reserved: CGFloat

    func makeUIViewController(context: Context) -> ProfileNavigationController { controller }
    func updateUIViewController(_ controller: ProfileNavigationController, context: Context) {
        context.coordinator.update(clearance, reserved: reserved)
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    @MainActor final class Coordinator {
        private var pending: CGFloat?
        func update(_ clearance: DockBrowsingClearance, reserved: CGFloat) {
            // Coalesce updates to final layout, outside the representable pass.
            if pending != nil { pending = reserved; return }
            pending = reserved
            DispatchQueue.main.async { [weak self, weak clearance] in
                guard let self, let next = self.pending else { return }
                self.pending = nil
                clearance?.update(next)
            }
        }
    }
}

// Preserve the scroll viewport behind the floating dock. An animated safe-area
// inset can clip the entire list above the outgoing panel, even outside its frame.
// Reserve clearance in the content instead, so the last channel remains reachable.
struct DockFeedClearance: View {
    let height: CGFloat
    var body: some View {
        Color.clear
            .frame(height: max(0, height))
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transaction { $0.animation = nil }
    }
}

// Keep one set of header elements as the keyboard changes the layout. AnyLayout
// moves the same views between their vertical and horizontal positions instead
// of fading between two copies. Only the compact arrangement scrolls sideways.
struct TheatreInfoStrip<Identity: View, Title: View, Status: View>: View {
    let width: CGFloat
    let compact: Bool
    let identity: Identity
    let title: Title
    let status: Status

    init(width: CGFloat, compact: Bool, @ViewBuilder identity: () -> Identity,
         @ViewBuilder title: () -> Title, @ViewBuilder status: () -> Status) {
        self.width = width; self.compact = compact
        self.identity = identity(); self.title = title(); self.status = status()
    }

    var body: some View {
        let layout = compact ? AnyLayout(HStackLayout(alignment: .center, spacing: 14))
                             : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        ScrollView(.horizontal, showsIndicators: false) {
            layout {
                identity.fixedSize(horizontal: compact, vertical: false)
                title.fixedSize(horizontal: compact, vertical: true)
                status.fixedSize(horizontal: compact, vertical: false)
            }
            .frame(width: compact ? nil : max(1, width - 32), alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, compact ? 6 : 16)
        }
        .scrollDisabled(!compact)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: width, alignment: .leading)
    }
}

// Only a user-driven scroll is allowed to change the bar. Clearance changes,
// feed refresh and programmatic list updates must not collapse it.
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
    let state: DockScrollController?
    // Used by the owned simulator fixture to observe actual scroll geometry.
    var sampleViewport: ((CGSize) -> Void)? = nil
    @State private var scrolling = false
    private struct Observation: Equatable {
        let offset: CGFloat
        let viewport: CGSize
    }
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, phase in
                scrolling = phase == .interacting
            }.onScrollGeometryChange(for: Observation.self) { geometry in
                Observation(offset: (max(0, geometry.contentOffset.y + geometry.contentInsets.top) / 4).rounded(.down) * 4,
                            viewport: CGSize(width: geometry.contentInsets.bottom, height: geometry.containerSize.height))
            } action: { old, new in
                if enabled {
                    if scrolling || old.viewport != new.viewport { sampleViewport?(new.viewport) }
                    if scrolling { state?.update(from: old.offset, to: new.offset) }
                }
            }
        } else {
            content.simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                if enabled, abs(value.translation.height) > abs(value.translation.width) {
                    state?.update(from: 100, to: 100 - value.translation.height)
                }
            })
        }
    }
}
