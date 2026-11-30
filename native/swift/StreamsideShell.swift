import SwiftUI
import UIKit
import Combine

// The media stage owns the entire browsing navigation container, rather than
// living inside its first screen. A UIKit profile push cannot replace the dock.
struct StreamsideShell: View {
    @ObservedObject var services: NativeServices
    @ObservedObject var presentation: PlaybackPresentation
    @ObservedObject var dockScroll: DockScrollController
    let clearance: DockBrowsingClearance
    let navigation: ProfileNavigationController

    var body: some View {
        let itemID = presentation.item?.id
        PlaybackDockScene(mode: presentation.item?.mode, aspectRatio: presentation.aspectRatio,
                          showBar: services.state.session == .authenticated,
                          compact: dockScroll.compact, closing: presentation.dockClosing,
                          showTabs: { SSNSwiftUIHost.showFollowed() },
                          expand: { SSNSwiftUIHost.expandDock() }, stop: { _ = presentation.requestDockStop() },
                          finishStop: { if let itemID { presentation.finishDockStop(id: itemID) } }) { reserved in
            DockBrowsingNavigation(controller: navigation, clearance: clearance, reserved: reserved)
                .ignoresSafeArea()
        } video: {
            if let item = presentation.item { PlaybackMedia(playback: item.playback).id(item.id) }
        } theatre: { videoSize, width in
            if let item = presentation.item {
                TheatreContent(channel: item.channel, services: services, playback: item.playback, videoSize: videoSize, availableWidth: width,
                               minimize: { _ = presentation.minimize() }, stop: { presentation.stop(id: item.id) })
                    .id(item.id)
            }
        }
        .onChange(of: presentation.item?.mode) { _ in dockScroll.expand() }
        .onChange(of: services.state.session) { _ in presentation.validateAccount(services.state) }
        .onChange(of: services.state.account) { _ in presentation.validateAccount(services.state) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            presentation.cancelPendingConsent()
        }
    }
}

struct FollowedStreamsScreen: View {
    @ObservedObject var services: NativeServices
    @ObservedObject var presentation: PlaybackPresentation
    @ObservedObject var clearance: DockBrowsingClearance
    let dockScroll: DockScrollController
    @State private var settings = false
    @State private var diagnostics = false

    var body: some View { NavigationStack { followList(reserved: clearance.height) } }

    private func followList(reserved: CGFloat) -> some View {
        List {
                if services.state.session == .authenticated {
                    if let local = services.localTestChannel {
                        Section("Local test stream") {
                            if local.isLive {
                                LiveChannelRow(channel: local, images: services.images,
                                    generation: services.imageGeneration, clock: services.clock, haptics: services.titleHaptics,
                                    open: { services.open(local) }, preview: { services.preview(local, source: $0) }, profile: { services.profile(local) })
                            } else { OfflineChannelRow(channel: local, images: services.images, generation: services.imageGeneration) }
                        }
                    }
                    let feed = FollowedFeed(services.state.channels)
                    Section {
                        if services.state.phase == 3 {
                            ProgressView("Loading followed channels")
                        } else if feed.live.isEmpty && services.state.phase != 10 {
                            Label("No followed channels are live right now", systemImage: "moon")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(feed.live) { channel in
                                LiveChannelRow(channel: channel, images: services.images,
                                               generation: services.imageGeneration, clock: services.clock, haptics: services.titleHaptics,
                                               open: { services.open(channel) }, preview: { services.preview(channel, source: $0) }, profile: { services.profile(channel) })
                            }
                        }
                    } header: { Text("Live · \(feed.live.count)") }
                    if !feed.offline.isEmpty {
                        Section {
                            DisclosureGroup("Offline (\(feed.offline.count))") {
                                ForEach(feed.offline) { channel in
                                    OfflineChannelRow(channel: channel, images: services.images,
                                                      generation: services.imageGeneration, profile: { services.profile(channel) })
                                }
                            }
                        }
                    }
                } else {
                    Section { AccountPanel(services: services) }
                }
                if services.state.session == .authenticated && services.state.phase == 10 {
                    Section {
                        Text(services.state.channels.isEmpty ? "Couldn’t load followed channels." : "Couldn’t update followed channels. Showing the last loaded list.")
                        Button("Try again") { Task { await services.refresh() } }
                    }
                }
                if let message = services.refreshMessage {
                    Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
                }
                if let error = services.actionError {
                    Section { Text(error).foregroundStyle(.red) }
                }
                if reserved > 0 { DockFeedClearance(height: reserved) }
            }
            .listStyle(.plain)
            .modifier(DockScrollObserver(enabled: presentation.item?.mode == .docked && !presentation.dockClosing, state: dockScroll))
            .navigationTitle("Followed Streams")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await services.refresh() }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if services.state.session == .authenticated {
                        Button { settings = true } label: { Label("Settings", systemImage: "gearshape") }
                    } else {
                        Button { diagnostics = true } label: { Label("Diagnostics", systemImage: "waveform.path.ecg") }
                    }
                }
            }
            .sheet(isPresented: $settings) { AccountSettings(services: services) }
            .sheet(isPresented: $diagnostics) { DiagnosticsView(services: services, baseline: false) }
            .onChange(of: services.state.session) { session in
                if session == .signedOut { settings = false }
            }
    }
}

private struct AccountPanel: View {
    @ObservedObject var services: NativeServices
    @State private var confirmSignOut = false
    var body: some View {
        Group {
            switch services.state.session {
            case .authenticated:
                if let account = services.state.account {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(account.displayName).font(.headline)
                            Text("@\(account.username)").foregroundStyle(.secondary)
                        }
                    } icon: {
                        RemoteChannelImage(url: account.avatarURL, images: services.images,
                            generation: services.imageGeneration, avatar: true)
                            .frame(width: 40, height: 40).clipShape(Circle())
                    }
                    Button("Refresh") { Task { await services.refresh() } }.disabled(services.state.isBusy)
                    if services.state.canSignOut {
                        Button("Sign out", role: .destructive) { confirmSignOut = true }
                    }
                }
            case .restoring, .checkingAccount: ProgressView("Checking your existing account")
            case .signingOut: ProgressView("Signing out")
            case .signedOut:
                Label("Welcome to Streamside", systemImage: "person.crop.circle").font(.headline)
                Text("You’re signed out. Sign in using Twitch’s existing authentication.")
                    .foregroundStyle(.secondary)
                Button("Sign in") { services.signIn() }.disabled(!services.canSignIn)
                if !services.canSignIn {
                    Text("Waiting for Twitch’s native sign-in screen. See diagnostics if it remains unavailable.")
                        .foregroundStyle(.secondary)
                }
                Button("Check for an existing account") { Task { await services.refresh() } }
            case .failure:
                Text("Your account could not be verified. Check your connection and try again.")
                Button("Check account") { Task { await services.refresh() } }
            case .unavailable:
                Text("Account services are unavailable. Open diagnostics for details.")
            }
        }
        .confirmationDialog("Sign out of Twitch?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { services.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("You can sign in again using Twitch’s native authentication screen.") }
    }
}

private struct AccountSettings: View {
    @ObservedObject var services: NativeServices
    @Environment(\.dismiss) private var dismiss
    @State private var diagnostics = false
    var body: some View {
        NavigationStack {
            List {
                Section("Account") { AccountPanel(services: services) }
                Section {
                    NavigationLink { GeneralSettings() } label: { Label("General", systemImage: "gearshape") }
                    NavigationLink { ProfileSettings() } label: { Label("Profile", systemImage: "person.crop.circle") }
                    NavigationLink { FollowedStreamSettings() } label: {
                        Label("Followed streams", systemImage: "heart.fill")
                    }
                    NavigationLink { PlayerSettings() } label: {
                        Label("Player", systemImage: "play.rectangle")
                    }
                }
                Section { Button("Diagnostics") { diagnostics = true } }
            }
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $diagnostics) { DiagnosticsView(services: services, baseline: false) }
        }
    }
}

private struct FollowedStreamSettings: View {
    @AppStorage(MarkedContentPreferences.thumbnailsKey) private var markedThumbnails = false
    @AppStorage(FeedPreferences.twoLineTitlesKey) private var twoLineTitles = false
    @AppStorage(FeedPreferences.livePingIndexKey) private var pingIndex = 2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Form {
            Section {
                Toggle("Load marked stream thumbnails", isOn: $markedThumbnails)
                if UIDevice.current.userInterfaceIdiom == .phone {
                    Toggle("Two-line stream titles", isOn: $twoLineTitles)
                }
                VStack(alignment: .leading, spacing: 10) {
                    LabeledContent("Live ring cycle", value: LivePingCycle.label(index: pingIndex))
                    CycleSlider(index: $pingIndex)
                    HStack(spacing: 0) {
                        ForEach(LivePingCycle.labels, id: \.self) { label in
                            Text(label).font(.caption2).frame(maxWidth: .infinity)
                        }
                    }.accessibilityHidden(true)
                }
                .disabled(reduceMotion)
                .opacity(reduceMotion ? 0.45 : 1)
                if reduceMotion {
                    Text("Reduce Motion keeps live rings still.").font(.footnote).foregroundStyle(.secondary)
                }
                Text("Hold a truncated stream title for one second to read it in full.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Followed streams")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DiagnosticsView: View {
    @ObservedObject var services: NativeServices
    let baseline: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var export: ReportExport?

    private var rootOwnerText: String {
        switch services.rootOwner {
        case 1: return "Streamside SwiftUI"
        case 2: return "Twitch / another controller"
        case 3: return "Missing"
        default: return "Unobserved"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Status") {
                    Text(services.diagnosticSummary).font(.body.monospaced())
                    Text("Window root: \(rootOwnerText)")
                    if !baseline && services.rootOwner == 2 {
                        Text("Twitch replaced the Streamside interface. Appearance does not identify its runtime; use the entry counts below.")
                    }
                    if baseline {
                        Text("Twitch owns startup and navigation. Exercise normal screens to confirm positive runtime observations.")
                    }
                }
                if services.launchSelector {
                    Section("Development launch") {
                        if services.nativeMode {
                            Button(services.originalLaunchPending ? "Cancel original Twitch launch" : "Launch original Twitch UI") {
                                services.scheduleOriginalLaunch(!services.originalLaunchPending)
                            }
                            Text(services.originalLaunchPending
                                 ? "Saved for the next process launch. Fully close the app, then reopen it. The launch after that returns to Streamside Native."
                                 : "Schedules Twitch’s original startup for one launch. The current interface and playback keep running until you close the app.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("Original Twitch startup for this process. Fully close and reopen the app to return to Streamside Native.")
                        }
                        if services.launchError != 0 {
                            Text("Launch preference error \(services.launchError). Original startup requires a confirmed one-shot preference deletion.").foregroundStyle(.red)
                        }
                        if let error = services.actionError { Text(error).foregroundStyle(.red) }
                    }
                }
                if !baseline && services.localTestsAvailable {
                    Section("Development testing") {
                        NavigationLink { LocalTestStreamEditor(store: services.testStreams) } label: {
                            Label("Local test stream", systemImage: "testtube.2")
                        }
                    }
                }
                Section("Runtime entry counts") {
                    ForEach(services.runtimeCounts) { item in
                        LabeledContent(item.name, value: String(item.count))
                            .font(.body.monospaced())
                    }
                }
                Section {
                    Button("Refresh diagnostics") { services.reloadSnapshot() }
                    Button(services.nativeMode ? "Export native reports" : "Export baseline reports") {
                        export = ReportExport(urls: services.exportReports())
                    }
                } footer: {
                    Text("Reports contain counts and build information. They exclude account and channel names, credentials, and request content.")
                }
            }
            .navigationTitle("Diagnostics")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(baseline ? "Return to Twitch" : "Done") { dismiss() }
                }
            }
            .sheet(item: $export) { ReportShareSheet(urls: $0.urls) }
            .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
                services.reloadSnapshot()
            }
        }
    }
}

private struct ReportExport: Identifiable {
    let id = UUID()
    let urls: [URL]
}

private struct ReportShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
