import SwiftUI
import UIKit

/// Renders local artwork, remote artwork (AsyncImage), or crisp 1:1 Apple Music native vector station graphics.
struct TrackArtworkView: View {
    let track: Track
    var cornerRadius: CGFloat = 12
    @State private var localImage: UIImage?

    private static let localCache = NSCache<NSString, UIImage>()

    var body: some View {
        // Color.clear takes exactly the proposed frame and the artwork
        // is overlaid inside it. Without this, a resizable image with
        // scaledToFill reports a fill-sized ideal size (a square cover
        // proposed a tall phone screen wants to be screen-height wide),
        // which silently widens every ancestor layout and pushes
        // padded content off both screen edges. This view must never
        // be wider or taller than the frame its parent proposes.
        Color.clear
            .overlay { artworkContent }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    @ViewBuilder
    private var artworkContent: some View {
        Group {
            if let localPath = PlaybackRules.importedPath(track.localArtworkPath) {
                if let localImage {
                    Image(uiImage: localImage)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .scaledToFill()
                } else {
                    BuiltInArtworkGraphic(kind: track.builtInArtwork)
                        .task(id: localPath) {
                            await loadLocalArtwork(path: localPath)
                        }
                }
            } else if let url = remoteArtworkURL {
                AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.2))) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .interpolation(.high)
                            .antialiased(true)
                            .scaledToFill()
                    case .failure:
                        ZStack {
                            BuiltInArtworkGraphic(kind: track.builtInArtwork)
                            Image(systemName: "photo.badge.exclamationmark")
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    default:
                        ZStack {
                            BuiltInArtworkGraphic(kind: track.builtInArtwork)
                            ProgressView()
                        }
                    }
                }
            } else {
                BuiltInArtworkGraphic(kind: track.builtInArtwork)
            }
        }
    }

    private var remoteArtworkURL: URL? {
        // Upgrade provider thumbnails to hi-res before display so the
        // full-screen cover is not a blurry 300px image stretched wide.
        PlaybackRules.hiResArtworkURL(track.artworkURL)
    }

    private func loadLocalArtwork(path: String) async {
        if let cached = Self.localCache.object(forKey: path as NSString) {
            localImage = cached
            return
        }
        // Decode + downsample off the main thread; never decode a full-size
        // cover synchronously inside body.
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let full = UIImage(contentsOfFile: path) else { return nil }
            return full.preparingThumbnail(of: CGSize(width: 600, height: 600)) ?? full
        }.value
        guard !Task.isCancelled, let image else { return }
        Self.localCache.setObject(image, forKey: path as NSString,
                                  cost: Int(image.size.width * image.size.height * 4))
        localImage = image
    }
}

struct BuiltInArtworkGraphic: View {
    let kind: BuiltInArtwork

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                switch kind {
                case .hits:
                    Color(red: 0.96, green: 0.97, blue: 0.99)
                    VStack(spacing: -s * 0.06) {
                        Text("HITS").foregroundStyle(Color(red: 0.11, green: 0.34, blue: 0.91))
                        Text("HITS").foregroundStyle(Color(red: 0.18, green: 0.57, blue: 0.96))
                        Text("HITS").foregroundStyle(Color(red: 0.36, green: 0.80, blue: 0.97))
                    }
                    .font(.system(size: s * 0.27, weight: .black, design: .default))
                    .italic()
                    .offset(y: -s * 0.05)

                case .one:
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                    Text("1")
                        .font(.system(size: s * 0.66, weight: .black, design: .default))
                        .foregroundStyle(Color(red: 0.92, green: 0.16, blue: 0.22))
                        .offset(y: -s * 0.05)

                case .holiday:
                    LinearGradient(
                        colors: [Color(red: 0.31, green: 0.66, blue: 0.25), Color(red: 0.20, green: 0.50, blue: 0.16)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    VStack(spacing: -s * 0.04) {
                        Text("HOLIDAY").font(.system(size: s * 0.15, weight: .black)).italic()
                        Text("HITS").font(.system(size: s * 0.24, weight: .black)).italic()
                    }
                    .foregroundStyle(.white)

                case .country:
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                    Image(systemName: "star.fill")
                        .font(.system(size: s * 0.58))
                        .foregroundStyle(Color(red: 0.96, green: 0.73, blue: 0.25))
                    Text("COUNTRY")
                        .font(.system(size: s * 0.16, weight: .black))
                        .foregroundStyle(Color(red: 0.08, green: 0.29, blue: 0.84))
                        .scaleEffect(y: 1.25)

                case .musica:
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                    VStack(spacing: -s * 0.04) {
                        Text("MÚSICA")
                        Text("UNO")
                    }
                    .font(.system(size: s * 0.20, weight: .black))
                    .italic()
                    .foregroundStyle(Color(red: 0.84, green: 0.23, blue: 0.55))

                case .club:
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                    ZStack {
                        Text("club")
                            .font(.system(size: s * 0.32, weight: .black))
                            .italic()
                            .foregroundStyle(.black)
                            .scaleEffect(1.06)
                        Text("club")
                            .font(.system(size: s * 0.32, weight: .black))
                            .italic()
                            .foregroundStyle(.white)
                    }

                case .chill:
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                    Text("Chill")
                        .font(.system(size: s * 0.31, weight: .black, design: .rounded))
                        .foregroundStyle(Color(red: 0.30, green: 0.58, blue: 0.97))

                case .neteaseRed:
                    LinearGradient(
                        colors: [Color(red: 0.98, green: 0.22, blue: 0.27), Color(red: 0.58, green: 0.03, blue: 0.09)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Circle()
                        .stroke(.white.opacity(0.32), lineWidth: max(1.5, s * 0.015))
                        .frame(width: s * 0.62, height: s * 0.62)
                    Text("云")
                        .font(.system(size: s * 0.28, weight: .bold))
                        .foregroundStyle(.white)

                case .neteaseNight:
                    LinearGradient(
                        colors: [Color(red: 0.25, green: 0.12, blue: 0.40), Color(red: 0.05, green: 0.10, blue: 0.24)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Circle()
                        .fill(Color.pink.opacity(0.45))
                        .frame(width: s * 0.45, height: s * 0.45)
                        .offset(x: s * 0.18, y: -s * 0.16)
                        .blur(radius: s * 0.08)
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: s * 0.30))
                        .foregroundStyle(.white.opacity(0.92))

                case .qqGreen:
                    LinearGradient(
                        colors: [Color(red: 0.20, green: 0.80, blue: 0.52), Color(red: 0.06, green: 0.44, blue: 0.28)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Circle()
                        .stroke(.white.opacity(0.30), lineWidth: max(1.5, s * 0.015))
                        .frame(width: s * 0.62, height: s * 0.62)
                    Text("QQ")
                        .font(.system(size: s * 0.27, weight: .black, design: .rounded))
                        .foregroundStyle(.white)

                case .bodianBlue:
                    LinearGradient(
                        colors: [Color(red: 0.18, green: 0.64, blue: 1.0), Color(red: 0.10, green: 0.25, blue: 0.68)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Circle()
                        .fill(.white.opacity(0.2))
                        .frame(width: s * 0.54, height: s * 0.54)
                    Circle()
                        .fill(.white.opacity(0.94))
                        .frame(width: s * 0.24, height: s * 0.24)

                case .bodianGold:
                    LinearGradient(
                        colors: [Color(red: 0.96, green: 0.72, blue: 0.23), Color(red: 0.71, green: 0.36, blue: 0.10)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Image(systemName: "guitars.fill")
                        .font(.system(size: s * 0.34))
                        .foregroundStyle(.white.opacity(0.92))

                case .violetDream:
                    LinearGradient(
                        colors: [Color(red: 0.60, green: 0.48, blue: 0.95), Color(red: 0.28, green: 0.16, blue: 0.60)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: s * 0.38))
                        .foregroundStyle(.white.opacity(0.92))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}
