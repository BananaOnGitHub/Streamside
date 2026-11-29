import SwiftUI
import UIKit

// The production dock scene, scroll observer and playback owner with one real
// UIKit display surface. The SDK itself is the existing synthetic facade.
@MainActor struct MiniPlayerFixture: View {
    @StateObject private var presentation = PlaybackPresentation()
    @StateObject private var scroll = DockScrollController()
    @State private var parentID: ObjectIdentifier?
    @State private var sameSurface = true
    @State private var retired = false
    @State private var surfaceAttached = false
    private let account = StreamsideAccount(username: "fixture", displayName: "Fixture")
    private var channel: FollowedChannel {
        var row = FollowedChannel(username: "fixture_live", displayName: "Fixture stream")
        row.isLive = true; return row
    }
    private var ownership: String {
        guard let playback = presentation.item?.playback, let native = playback.native else { return retired ? "Stream retired" : "Idle" }
        return "Starts: \(native.startCount); same surface: \(sameSurface && surfaceAttached ? "yes" : "no")"
    }
    var body: some View {
        PlaybackDockScene(mode: presentation.item?.mode, aspectRatio: presentation.aspectRatio, showBar: true,
                          compact: scroll.compact, showTabs: { scroll.expand() },
                          expand: { _ = presentation.expand() }, stop: stop) { reserved in
            NavigationStack {
                List {
                    Button("Open fixture stream", action: open).accessibilityIdentifier("dock.fixture.open")
                    ForEach(1...42, id: \.self) { index in Text("Fixture followed channel \(index)").frame(height: 44) }
                }
                .listStyle(.plain)
                .safeAreaInset(edge: .top, spacing: 0) {
                    Text(ownership).font(.caption).padding(6).frame(maxWidth: .infinity)
                        .background(Color(uiColor: .systemBackground)).accessibilityIdentifier("dock.fixture.ownership")
                }
                .modifier(DockScrollObserver(enabled: presentation.item?.mode == .docked, state: scroll))
                .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: reserved).allowsHitTesting(false) }
                .accessibilityIdentifier("dock.fixture.feed")
                .navigationTitle("Followed Streams").navigationBarTitleDisplayMode(.inline)
            }
        } video: {
            if let item = presentation.item, let native = item.playback.native {
                PassivePlayerSurface(surface: native.view)
                    .id(item.id)
                    .task {
                        // Verify the *actual* UIView remains in the same container,
                        // not just that a model identifier stays constant.
                        while !Task.isCancelled {
                            if let parent = native.view.superview, native.view.window != nil {
                                let id = ObjectIdentifier(parent)
                                if let parentID, parentID != id { sameSurface = false }
                                if parentID == nil { parentID = id }
                                if !surfaceAttached { surfaceAttached = true }
                            }
                            do { try await Task.sleep(nanoseconds: 30_000_000) } catch { return }
                        }
                    }
            }
        } theatre: {
            VStack(spacing: 0) {
                Color.clear.aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay(alignment: .topLeading) {
                        Button { _ = presentation.minimize() } label: {
                            Image(systemName: "chevron.down").font(.title3).padding(10)
                                .foregroundStyle(.white).background(.black.opacity(0.6), in: Circle())
                        }.padding(12).accessibilityLabel("Minimize stream").accessibilityIdentifier("dock.fixture.minimize")
                    }
                Text("Fixture theatre").font(.headline).padding()
                Text(ownership).accessibilityIdentifier("dock.fixture.ownership")
                Spacer()
            }
        }
        .onChange(of: presentation.item?.mode) { _ in scroll.expand() }
    }
    private func open() {
        retired = false; parentID = nil; sameSurface = true; surfaceAttached = false
        guard presentation.open(channel: channel, account: account, valid: { true }, prepare: { _ in }),
              let native = presentation.item?.playback.native else { return }
        native.view.backgroundColor = .systemTeal
        native.videoAspectRatio = 4.0 / 3.0
        presentation.item?.playback.update()
    }
    private func stop() {
        let player = presentation.item?.playback.native
        presentation.stop(); retired = player?.phase == 0
    }
}
