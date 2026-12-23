import SwiftUI

struct NowPlayingSheetView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.dismiss) private var dismiss

    enum SubMode { case artwork, lyrics, eq, queue }
    @State private var subMode: SubMode = .artwork
    @State private var isScrubbing: Bool = false
    @State private var scrubValue: Double = 0

    private let eqLabels = ["60Hz", "230Hz", "910Hz", "3.6k", "14k"]
    private let eqPresets: [(String, [Double])] = [
        ("标准", [0, 0, 0, 0, 0]),
        ("低音增强", [7, 4, 0, 1, 2]),
        ("人声清澈", [-2, 1, 5, 4, 1]),
        ("电子氛围", [5, 2, -1, 3, 5]),
        ("古典声场", [2, 1, 0, 3, 5])
    ]

    var body: some View {
        ZStack {
            // Dynamic Living Artwork Gradient Backdrop
            LinearGradient(
                colors: player.currentTrack.primaryGradientColors + [Color.black.opacity(0.92)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 16) {
                // Top Grabber Bar
                Capsule()
                    .fill(.white.opacity(0.42))
                    .frame(width: 40, height: 5)
                    .padding(.top, 10)
                    .onTapGesture { dismiss() }

                // Center Content: Artwork / Lyrics / EQ / Queue
                Group {
                    switch subMode {
                    case .artwork:
                        artworkStage
                    case .lyrics:
                        lyricsStage
                    case .eq:
                        eqStage
                    case .queue:
                        queueStage
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Track Metadata + Favorite
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(player.currentTrack.title)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(player.currentTrack.artist)
                            .font(.system(size: 16))
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            Text(player.currentTrack.mediaLabel)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(.white.opacity(0.18))
                                .clipShape(Capsule())
                            Text(player.currentTrack.playbackQuality)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(.white.opacity(0.14))
                                .clipShape(Capsule())
                        }
                        .padding(.top, 2)
                    }

                    Spacer()

                    Button {
                        player.toggleFavorite()
                    } label: {
                        let isFav = player.favorites.contains(player.currentTrack.id)
                        Image(systemName: isFav ? "heart.fill" : "heart")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(isFav ? Color(red: 1.0, green: 0.22, blue: 0.37) : .white)
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular.interactive(), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("收藏歌曲")
                }

                // Scrubber Timeline
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { isScrubbing ? scrubValue : player.currentTime },
                            set: { val in scrubValue = val }
                        ),
                        in: 0...max(1, player.duration),
                        onEditingChanged: { editing in
                            isScrubbing = editing
                            if !editing { player.seek(to: scrubValue) }
                        }
                    )
                    .tint(.white)

                    HStack {
                        Text(formatTime(isScrubbing ? scrubValue : player.currentTime))
                        Spacer()
                        Text("-\(formatTime(max(0, player.duration - (isScrubbing ? scrubValue : player.currentTime))))")
                    }
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                }

                // Native iOS 26 Liquid Glass Transport Controls inside GlassEffectContainer
                GlassEffectContainer(spacing: 14) {
                    HStack(spacing: 18) {
                        Button {
                            player.toggleShuffle()
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(player.isShuffle ? Color.cyan : .white.opacity(0.85))
                                .frame(width: 44, height: 44)
                                .glassEffect(.regular.interactive(), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.previousTrack()
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 52, height: 52)
                                .glassEffect(.regular.interactive(), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.togglePlayPause()
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 68, height: 68)
                                .glassEffect(.regular.interactive(), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.nextTrack()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 52, height: 52)
                                .glassEffect(.regular.interactive(), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.cycleRepeat()
                        } label: {
                            Image(systemName: player.repeatMode.systemImage)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.6) : Color.cyan)
                                .frame(width: 44, height: 44)
                                .glassEffect(.regular.interactive(), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)

                // Volume Bar
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                    Slider(
                        value: Binding(
                            get: { Double(player.volume) },
                            set: { player.setVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .tint(.white)
                    Image(systemName: "speaker.wave.3.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.7))
                }

                // Bottom Mode Bar (Lyrics / EQ / Queue) inside GlassEffectContainer
                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 14) {
                        modeButton(title: "歌词", icon: "quote.bubble", mode: .lyrics)
                        modeButton(title: "均衡器", icon: "slider.vertical.3", mode: .eq)
                        modeButton(title: "队列", icon: "list.bullet", mode: .queue)
                    }
                }
                .padding(.bottom, 10)
            }
            .padding(.horizontal, 26)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Sub-Modes

    private var artworkStage: some View {
        VStack(spacing: 18) {
            TrackArtworkView(track: player.currentTrack, cornerRadius: 20)
                .frame(width: 280, height: 280)
                .scaleEffect(player.isPlaying ? 1.0 : 0.88)
                .shadow(color: .black.opacity(0.45), radius: player.isPlaying ? 30 : 18, y: 14)
                .animation(.spring(response: 0.48, dampingFraction: 0.72), value: player.isPlaying)

            // Live Audio Waveform Bar
            TimelineView(.animation(minimumInterval: player.isPlaying ? 0.08 : 0.3)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                HStack(spacing: 4) {
                    ForEach(0..<24, id: \.self) { i in
                        let amp = player.isPlaying
                            ? (0.25 + 0.72 * abs(sin(t * 5.2 + Double(i) * 0.55)))
                            : 0.16
                        Capsule()
                            .fill(.white.opacity(0.38 + amp * 0.52))
                            .frame(width: 5, height: max(4, 30 * amp))
                    }
                }
                .frame(height: 32)
            }
        }
    }

    private var lyricsStage: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(player.parsedLyrics) { line in
                        let isActive = line.id == player.activeLyricIndex
                        Text(line.text)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(isActive ? .white : .white.opacity(0.38))
                            .blur(radius: isActive ? 0 : 0.8)
                            .scaleEffect(isActive ? 1.03 : 1.0, anchor: .leading)
                            .animation(.easeOut(duration: 0.28), value: player.activeLyricIndex)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                            .onTapGesture {
                                player.seek(to: line.time)
                            }
                    }
                }
                .padding(.vertical, 32)
            }
            .onChange(of: player.activeLyricIndex) { _, newIdx in
                withAnimation(.easeInOut(duration: 0.32)) {
                    proxy.scrollTo(newIdx, anchor: .center)
                }
            }
        }
    }

    private var eqStage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("空间均衡器 · 5-Band EQ")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(eqPresets, id: \.0) { preset in
                        let active = player.eqPresetName == preset.0
                        Button(preset.0) {
                            player.applyEQPreset(preset.0, values: preset.1)
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(active ? .black : .white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(active ? Color.white : Color.white.opacity(0.14))
                        .clipShape(Capsule())
                    }
                }
            }

            VStack(spacing: 12) {
                ForEach(0..<eqLabels.count, id: \.self) { idx in
                    HStack(spacing: 10) {
                        Text(eqLabels[idx])
                            .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 48, alignment: .leading)

                        Slider(
                            value: Binding(
                                get: { player.eqBands.indices.contains(idx) ? player.eqBands[idx] : 0 },
                                set: { newVal in
                                    if player.eqBands.indices.contains(idx) {
                                        player.eqBands[idx] = newVal
                                        player.eqPresetName = "自定义"
                                    }
                                }
                            ),
                            in: -12...12,
                            step: 1
                        )
                        .tint(.white)

                        let val = Int(player.eqBands.indices.contains(idx) ? player.eqBands[idx] : 0)
                        Text("\(val > 0 ? "+" : "")\(val)dB")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
            .padding(16)
            .background(.white.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var queueStage: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                Text("待播清单 (\(player.tracks.count) 首)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))

                ForEach(Array(player.tracks.enumerated()), id: \.element.id) { idx, track in
                    let isCur = idx == player.currentIndex
                    Button {
                        player.playTrack(at: idx)
                    } label: {
                        HStack(spacing: 12) {
                            TrackArtworkView(track: track, cornerRadius: 9)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text("\(track.artist) · \(track.mediaLabel)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.72))
                                    .lineLimit(1)
                            }
                            Spacer()
                            if isCur {
                                Image(systemName: "waveform")
                                    .foregroundStyle(Color.cyan)
                            }
                        }
                        .padding(10)
                        .background(isCur ? .white.opacity(0.20) : .white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func modeButton(title: String, icon: String, mode: SubMode) -> some View {
        let active = subMode == mode
        return Button {
            withAnimation(.snappy) {
                subMode = active ? .artwork : mode
            }
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? Color.cyan : .white.opacity(0.88))
                .padding(.horizontal, 14)
                .frame(height: 40)
                .glassEffect(active ? .regular.tint(.white.opacity(0.22)).interactive() : .regular.interactive(), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func formatTime(_ sec: TimeInterval) -> String {
        let total = max(0, Int(sec))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
