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
    @State private var closingBeforeRetirement = false
    @State private var surfaceAttached = false
    @State private var mediaSize = CGSize.zero
    @FocusState private var composerFocused: Bool
    @State private var draft = ""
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
        let itemID = presentation.item?.id
        GeometryReader { viewport in
            PlaybackDockScene(mode: presentation.item?.mode, aspectRatio: presentation.aspectRatio, showBar: true,
                              compact: scroll.compact, closing: presentation.dockClosing, showTabs: { if !presentation.dockClosing { scroll.expand() } },
                              expand: { _ = presentation.expand() }, stop: { _ = presentation.requestDockStop() },
                              finishStop: { if let itemID { finishStop(id: itemID) } }) { reserved in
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
                    .modifier(DockScrollObserver(enabled: presentation.item?.mode == .docked && !presentation.dockClosing, state: scroll))
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: reserved).allowsHitTesting(false) }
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
                                    let size = native.view.bounds.size
                                    if abs(size.width - mediaSize.width) > 0.5 || abs(size.height - mediaSize.height) > 0.5 { mediaSize = size }
                                }
                                do { try await Task.sleep(nanoseconds: 30_000_000) } catch { return }
                            }
                        }
                }
            } theatre: { videoSize in
                VStack(spacing: 0) {
                    TheatreVideoSlot(size: videoSize) {
                        PlayerCanvas(toggleControls: {}) {
                            VStack {
                                HStack {
                                    Button { composerFocused = false; _ = presentation.minimize() } label: {
                                        Image(systemName: "chevron.down").font(.title3).padding(10)
                                            .foregroundStyle(.white).background(.black.opacity(0.6), in: Circle())
                                    }.padding(12).accessibilityLabel("Minimize stream").accessibilityIdentifier("dock.fixture.minimize")
                                    Spacer()
                                }
                                Spacer()
                            }
                        }
                    }
                    Text("Fixture theatre").font(.headline).padding()
                        .accessibilityIdentifier("dock.fixture.geometry")
                        .accessibilityValue(abs(mediaSize.width - videoSize.width) < 2 && abs(mediaSize.height - videoSize.height) < 2 ? "Video matches header" : "Video does not match header")
                    Text(ownership).accessibilityIdentifier("dock.fixture.ownership")
                    Spacer()
                    TextField("Fixture composer", text: $draft).textFieldStyle(.roundedBorder)
                        .focused($composerFocused).accessibilityIdentifier("dock.fixture.composer").padding(8)
                    Button("Dismiss fixture keyboard") { composerFocused = false }.padding(.bottom, 6)
                }
            }
            // Exercise the same short viewport even on hosted simulators with a
            // connected hardware keyboard. A real software keyboard can reduce it further.
            .frame(height: composerFocused ? min(viewport.size.height, 420) : viewport.size.height)
            .onChange(of: presentation.item?.mode) { _ in scroll.expand(); composerFocused = false }
            .onChange(of: presentation.dockClosing) { closing in
                if closing, let player = presentation.item?.playback.native {
                    closingBeforeRetirement = player.phase == 3 && player.isMuted
                }
            }
        }
    }
    private func open() {
        retired = false; closingBeforeRetirement = false; parentID = nil; sameSurface = true; surfaceAttached = false
        guard presentation.open(channel: channel, account: account, valid: { true }, prepare: { _ in }),
              let native = presentation.item?.playback.native else { return }
        native.view.backgroundColor = .systemTeal
        native.videoAspectRatio = 4.0 / 3.0
        presentation.item?.playback.update()
    }
    private func finishStop(id: UUID) {
        let player = presentation.item?.playback.native
        presentation.finishDockStop(id: id); retired = player?.phase == 0 && closingBeforeRetirement
    }
}
