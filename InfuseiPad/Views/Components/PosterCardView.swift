import SwiftUI
import UIKit

struct ArtworkImageView: View {
    let item: MediaItem
    let isBackdrop: Bool
    var preferEpisodeStill: Bool = false

    var body: some View {
        Group {
            if preferEpisodeStill {
                if let still = item.episodeStillURLString, let url = URL(string: still) {
                    remoteImage(url)
                } else if let localPath = item.backdropPath, let uiImage = ArtworkCache.shared.localImage(at: localPath) {
                    Image(uiImage: uiImage).resizable().scaledToFill()
                } else if let bd = item.backdropURLString, let url = URL(string: bd) {
                    remoteImage(url)
                } else {
                    fallbackArtwork
                }
            } else if isBackdrop {
                if let bd = item.backdropURLString, let url = URL(string: bd) {
                    remoteImage(url)
                } else if let localPath = item.backdropPath, let uiImage = ArtworkCache.shared.localImage(at: localPath) {
                    Image(uiImage: uiImage).resizable().scaledToFill()
                } else if let still = item.episodeStillURLString, let url = URL(string: still) {
                    remoteImage(url)
                } else if let poster = item.posterURLString, let url = URL(string: poster) {
                    remoteImage(url)
                } else {
                    fallbackArtwork
                }
            } else {
                if let poster = item.posterURLString, let url = URL(string: poster) {
                    remoteImage(url)
                } else if let bd = item.backdropURLString, let url = URL(string: bd) {
                    remoteImage(url)
                } else if let localPath = item.backdropPath, let uiImage = ArtworkCache.shared.localImage(at: localPath) {
                    Image(uiImage: uiImage).resizable().scaledToFill()
                } else {
                    fallbackArtwork
                }
            }
        }
    }

    private func remoteImage(_ url: URL) -> some View {
        CachedRemoteImage(url: url) {
            fallbackArtwork
        }
    }

    private var fallbackArtwork: some View {
        let hash = abs(item.title.hashValue)
        let palettes: [(Color, Color)] = [
            (Color(red: 0.14, green: 0.22, blue: 0.38), Color(red: 0.07, green: 0.09, blue: 0.16)),
            (Color(red: 0.34, green: 0.14, blue: 0.24), Color(red: 0.09, green: 0.07, blue: 0.14)),
            (Color(red: 0.10, green: 0.28, blue: 0.28), Color(red: 0.05, green: 0.10, blue: 0.14)),
            (Color(red: 0.32, green: 0.20, blue: 0.08), Color(red: 0.10, green: 0.07, blue: 0.05)),
            (Color(red: 0.20, green: 0.16, blue: 0.38), Color(red: 0.07, green: 0.07, blue: 0.13)),
        ]
        let pal = palettes[hash % palettes.count]
        return ZStack {
            LinearGradient(colors: [pal.0, pal.1], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 6) {
                Image(systemName: item.mediaType == .episode ? "tv" : "film")
                    .font(.system(size: isBackdrop ? 28 : 22, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.28))
                Text(item.seriesTitle ?? item.title)
                    .font(.system(size: isBackdrop ? 16 : 13, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 10)
                if let res = item.resolutionBadge {
                    Text(res)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(InfuseTheme.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.35), in: Capsule())
                }
            }
        }
    }
}

private struct CachedRemoteImage<Placeholder: View>: View {
    let url: URL
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var loadedImage: UIImage?

    var body: some View {
        let displayImage = loadedImage ?? ArtworkCache.shared.memoryImage(for: url)
        Group {
            if let displayImage {
                Image(uiImage: displayImage)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            if loadedImage == nil {
                loadedImage = ArtworkCache.shared.memoryImage(for: url)
            }
            if loadedImage == nil {
                loadedImage = await ArtworkCache.shared.image(for: url)
            }
        }
    }
}

/// Renders a movie/series official transparent ClearLogo PNG if available (no opaque background),
/// trimmed for uniform visual size and horizontally centered over the Play/Resume button.
struct TitleLogoView: View {
    let item: MediaItem
    var maxWidth: CGFloat = 320
    var maxHeight: CGFloat = 104

    @State private var logoImage: UIImage?
    @State private var checkedURLString: String?

    var body: some View {
        let syncCandidate: UIImage? = {
            if let urlStr = item.logoURLString, let url = URL(string: urlStr) {
                return ArtworkCache.shared.memoryTrimmedLogo(for: url)
            }
            return nil
        }()

        let activeLogo = logoImage ?? syncCandidate

        Group {
            if let activeLogo {
                let aspect = activeLogo.size.width / max(1, activeLogo.size.height)
                let boxWidth = aspect > 2.8 ? min(maxWidth * 1.15, 368) : maxWidth
                Image(uiImage: activeLogo)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: boxWidth, maxHeight: maxHeight, alignment: .bottom)
                    .frame(width: boxWidth, alignment: .center)
                    .shadow(color: .black.opacity(0.68), radius: 10, y: 3)
            } else {
                Text((item.seriesTitle ?? item.title).uppercased())
                    .font(.system(size: 32, weight: .black, design: .default))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .frame(width: maxWidth, alignment: .center)
                    .shadow(color: .black.opacity(0.6), radius: 8, y: 2)
            }
        }
        .task(id: item.logoURLString ?? item.id) {
            guard let urlStr = item.logoURLString, let url = URL(string: urlStr) else {
                logoImage = nil
                return
            }
            if checkedURLString == urlStr, logoImage != nil { return }
            checkedURLString = urlStr
            if let raw = await ArtworkCache.shared.image(for: url),
               let trimmed = ArtworkCache.shared.trimmedTransparentLogo(for: url, rawImage: raw) {
                logoImage = trimmed
            } else {
                logoImage = nil
            }
        }
    }
}

/// Portrait 2:3 movie or unified TV series poster card
struct PosterCardView: View {
    @Environment(\.infuseGlossiness) private var glossiness
    let item: MediaItem
    let displayTitle: String
    let displaySubtitle: String
    let isWatched: Bool
    var episodeCountBadge: Int? = nil
    var showUnwatchedBadge: Bool = true
    var width: CGFloat? = nil

    init(
        entry: LibraryEntry,
        showUnwatchedBadge: Bool = true,
        showFilename: Bool = false,
        width: CGFloat? = nil
    ) {
        self.item = entry.primaryItem
        self.displayTitle = (showFilename && entry.episodeCountBadge == nil) ? entry.primaryItem.originalFilename : entry.title
        self.displaySubtitle = entry.subtitleLine
        self.isWatched = entry.isWatched
        self.episodeCountBadge = entry.episodeCountBadge
        self.showUnwatchedBadge = showUnwatchedBadge
        self.width = width
    }

    init(
        item: MediaItem,
        showUnwatchedBadge: Bool = true,
        width: CGFloat? = nil
    ) {
        self.item = item
        self.displayTitle = item.title
        self.displaySubtitle = item.subtitleLine
        self.isWatched = item.isWatched
        self.episodeCountBadge = nil
        self.showUnwatchedBadge = showUnwatchedBadge
        self.width = width
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .frame(width: width)
                    .aspectRatio(2.0/3.0, contentMode: .fit)
                    .background(InfuseTheme.surfaceCard)
                    .overlay {
                        ArtworkImageView(item: item, isBackdrop: false)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.06 + 0.26 * glossiness),
                                        Color.white.opacity(0.04 + 0.06 * glossiness)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.65
                            )
                    )

                if showUnwatchedBadge && !isWatched {
                    UnwatchedCornerTriangle()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let count = episodeCountBadge, count > 1 {
                    VStack {
                        Spacer()
                        HStack {
                            Text("\(count) EP")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.72), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                            Spacer()
                        }
                        .padding(7)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(displayTitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(InfuseTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(displaySubtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(InfuseTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: width, alignment: .leading)
        }
    }
}
