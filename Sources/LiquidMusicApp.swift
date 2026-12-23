import SwiftUI

@main
struct LiquidMusicApp: App {
    @State private var player = AudioPlayerManager()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(player)
                .preferredColorScheme(resolvedColorScheme)
                #if LIQUID_SIMULATOR_CHECKS && targetEnvironment(simulator)
                .task { await SimulatorChecks.run(player) }
                #endif
        }
    }

    private var resolvedColorScheme: ColorScheme? {
        switch player.config.preferredColorScheme {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }
}

struct RootTabView: View {
    @Environment(AudioPlayerManager.self) private var player
    @State private var selectedTab: AppTab = .home

    var body: some View {
        ZStack(alignment: .top) {
            // Native iOS 26 Liquid Glass TabView + floating mini-player accessory.
            TabView(selection: $selectedTab) {
                Tab("首页", systemImage: "house.fill", value: AppTab.home) {
                    HomeView()
                }

                Tab("广播", systemImage: "dot.radiowaves.left.and.right", value: AppTab.radio) {
                    RadioView()
                }

                Tab("资料库", systemImage: "music.note.square.stack.fill", value: AppTab.library) {
                    LibraryView()
                }

                // No .search role: iOS 26 would split search into its own
                // floating button. Apple Music keeps all four tabs in one bar.
                Tab("搜索", systemImage: "magnifyingglass", value: AppTab.search) {
                    SearchView(selectedTab: $selectedTab)
                }
            }
            .tint(.blue)
            // No tab-bar minimize: all four tabs stay visible in one bar,
            // like Apple Music; scrolling must not collapse it to one tab.
            .tabViewBottomAccessory {
                MiniPlayerAccessoryView()
            }
            .sheet(isPresented: Bindable(player).showNowPlaying) {
                NowPlayingSheetView()
                    .environment(player)
                    .presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: Bindable(player).showSourceCenter, onDismiss: {
                if player.openPlayerAfterSources {
                    player.openPlayerAfterSources = false
                    player.showNowPlaying = true
                }
            }) {
                SourceCenterSheet()
                    .environment(player)
                    .presentationDetents([.large])
            }

            // Floating Liquid Glass Toast Notification
            if let toast = player.toastMessage {
                Text(toast)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .zIndex(10)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: player.toastMessage)
        #if !(LIQUID_SIMULATOR_CHECKS && targetEnvironment(simulator))
        .task {
            await player.bootstrapOnlineCatalogIfNeeded()
        }
        #endif
    }
}

struct MiniPlayerAccessoryView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        let isInline = placement == .inline
        let track = player.currentTrack
        HStack(spacing: 0) {
            Button {
                player.showNowPlaying = true
            } label: {
                HStack(spacing: isInline ? 8 : 10) {
                    TrackArtworkView(track: track, cornerRadius: isInline ? 6 : 7)
                        .frame(width: isInline ? 28 : 36, height: isInline ? 28 : 36)
                        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.system(size: isInline ? 13.5 : 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .minimumScaleFactor(0.85)
                        if !isInline {
                            Text(player.playbackError != nil ? "播放失败，点按查看" : (track.isDemo ? track.mediaLabel : track.artist))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityHint("打开正在播放")
            Button {
                player.togglePlayPause()
            } label: {
                Group {
                    if player.isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    }
                }
                .frame(width: isInline ? 36 : 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(player.isLoading ? "取消加载" : (player.isPlaying ? "暂停" : "播放"))
            if !isInline {
                Button {
                    player.nextTrack()
                } label: {
                    Image(systemName: "forward.fill").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("下一首")
            }
        }
        .buttonStyle(.plain)
        .font(.body.bold())
        .padding(.leading, 10)
        .padding(.trailing, isInline ? 4 : 6)
    }
}
