import SwiftUI

struct RadioView: View {
    @Environment(AudioPlayerManager.self) private var player

    private let columns = [
        GridItem(.flexible(), spacing: 11),
        GridItem(.flexible(), spacing: 11),
        GridItem(.flexible(), spacing: 11)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("离线电台")
                            .font(.system(size: 20, weight: .bold))
                            .padding(.horizontal, 20)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                LiveRadioBannerCard(
                                    title: "HOLIDAY\nHITS",
                                    caption: "立即聆听",
                                    badge: "试听",
                                    colors: [Color(red: 0, green: 0.72, blue: 0.24), Color(red: 0, green: 0.58, blue: 0.16)],
                                    isItalic: true
                                ) { player.playStation("holiday") }

                                LiveRadioBannerCard(
                                    title: "Listen Now",
                                    caption: "立即聆听",
                                    badge: "试听",
                                    colors: [Color(red: 0, green: 0.72, blue: 0.24), Color(red: 0, green: 0.58, blue: 0.16)],
                                    isItalic: false
                                ) { player.playStation("hits") }

                                LiveRadioBannerCard(
                                    title: "云端漫游",
                                    caption: "轻松一下",
                                    badge: "试听",
                                    colors: [Color(red: 0.89, green: 0.16, blue: 0.22), Color(red: 0.60, green: 0.06, blue: 0.11)],
                                    isItalic: false
                                ) { player.playStation("netease-fm") }

                                LiveRadioBannerCard(
                                    title: "蔚蓝波点",
                                    caption: "合成器流行",
                                    badge: "试听",
                                    colors: [Color(red: 0.11, green: 0.48, blue: 1.0), Color(red: 0.05, green: 0.27, blue: 0.71)],
                                    isItalic: false
                                ) { player.playStation("bodian-fm") }
                            }
                            .padding(.horizontal, 20)
                        }
                    }

                    LazyVGrid(columns: columns, spacing: 11) {
                        RadioStationSquareTile(stationKey: "one", kind: .one, accent: Color(red: 0.92, green: 0.16, blue: 0.22), active: player.isPlaying && player.currentTrack.id == "st-one")
                        RadioStationSquareTile(stationKey: "hits", kind: .hits, accent: Color(red: 0.11, green: 0.51, blue: 1.0), active: player.isPlaying && player.currentTrack.id == "st-hits")
                        RadioStationSquareTile(stationKey: "country", kind: .country, accent: Color(red: 0.90, green: 0.66, blue: 0.14), active: player.isPlaying && player.currentTrack.id == "st-country")
                        RadioStationSquareTile(stationKey: "musica", kind: .musica, accent: Color(red: 0.84, green: 0.23, blue: 0.55), active: player.isPlaying && player.currentTrack.id == "st-musica")
                        RadioStationSquareTile(stationKey: "club", kind: .club, accent: .primary, active: player.isPlaying && player.currentTrack.id == "st-club")
                        RadioStationSquareTile(stationKey: "chill", kind: .chill, accent: Color(red: 0.30, green: 0.58, blue: 0.97), active: player.isPlaying && player.currentTrack.id == "st-chill")
                    }
                    .padding(.horizontal, 20)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("精选节目")
                            .font(.system(size: 21, weight: .bold))
                            .padding(.horizontal, 20)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                Button {
                                    player.playStation("one")
                                } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                                            .fill(Color(.secondarySystemBackground))
                                        Text("1")
                                            .font(.system(size: 168, weight: .black))
                                            .foregroundStyle(Color(red: 0.92, green: 0.16, blue: 0.22))
                                        VStack {
                                            Spacer()
                                            HStack {
                                                Text("Liquid 1 · 都市节拍")
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(.secondary)
                                                Spacer()
                                            }
                                        }
                                        .padding(16)
                                    }
                                    .frame(width: 318, height: 228)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    player.playStation("hits")
                                } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                                            .fill(Color(.secondarySystemBackground))
                                        VStack(spacing: -14) {
                                            Text("HITS").foregroundStyle(Color(red: 0.11, green: 0.34, blue: 0.91))
                                            Text("HITS").foregroundStyle(Color(red: 0.18, green: 0.57, blue: 0.96))
                                            Text("HITS").foregroundStyle(Color(red: 0.36, green: 0.80, blue: 0.97))
                                        }
                                        .font(.system(size: 54, weight: .black))
                                        .italic()
                                        VStack {
                                            Spacer()
                                            HStack {
                                                Text("Liquid Hits · 流行旋律")
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(.secondary)
                                                Spacer()
                                            }
                                        }
                                        .padding(16)
                                    }
                                    .frame(width: 318, height: 228)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 20)
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .background(Color(.systemBackground))
            .navigationTitle("广播")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        }
    }
}

private struct LiveRadioBannerCard: View {
    let title: String
    let caption: String
    let badge: String
    let colors: [Color]
    let isItalic: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                ZStack {
                    LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    Canvas { context, size in
                        let colors = [Color.yellow, Color.orange, Color.blue, Color.red]
                        for i in 0..<16 {
                            let x = CGFloat(i * 37 % 97) * size.width / 100
                            let y = (i.isMultiple(of: 2) ? 0.06 : 0.74) * size.height + CGFloat(i % 4) * 3
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 4, height: 9)), with: .color(colors[i % 4]))
                        }
                    }.accessibilityHidden(true)
                    Text(title)
                        .font(.system(size: isItalic ? 21 : 19, weight: .black))
                        .italic(isItalic)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                    VStack {
                        HStack {
                            Spacer()
                            Text(badge)
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color(red: 0.92, green: 0.20, blue: 0.14))
                                .clipShape(Capsule())
                        }
                        Spacer()
                        Text("♫ music radio")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(8)
                }
                .frame(width: 174, height: 106)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.09), radius: 8, y: 4)

                Text(caption)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct RadioStationSquareTile: View {
    @Environment(AudioPlayerManager.self) private var player
    let stationKey: String
    let kind: BuiltInArtwork
    let accent: Color
    let active: Bool

    var body: some View {
        Button {
            player.playStation(stationKey)
        } label: {
            VStack(spacing: 4) {
                BuiltInArtworkGraphic(kind: kind)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1.15, contentMode: .fit)
                HStack(spacing: 2) {
                    Text("♫ music")
                        .foregroundStyle(.primary)
                    Text("radio")
                        .foregroundStyle(accent)
                }
                .font(.system(size: 10, weight: .bold))
                .padding(.bottom, 7)
            }
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(active ? Color.blue : Color.black.opacity(0.04), lineWidth: active ? 2.2 : 0.6)
            )
            .shadow(color: .black.opacity(0.05), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("试听电台 " + stationKey)
    }
}
