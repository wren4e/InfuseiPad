import SwiftUI

struct ArtworkImageView: View {
    let item: MediaItem
    let isBackdrop: Bool

    var body: some View {
        Group {
            if isBackdrop, let localPath = item.backdropPath, let uiImage = UIImage(contentsOfFile: localPath) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else if let urlStr = isBackdrop ? (item.backdropURLString ?? item.posterURLString) : (item.posterURLString ?? item.backdropURLString),
                      let url = URL(string: urlStr) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        fallbackArtwork
                    }
                }
            } else if let localPath = item.backdropPath, let uiImage = UIImage(contentsOfFile: localPath) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                fallbackArtwork
            }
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
                Text(item.title)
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

/// Portrait 2:3 movie/show poster card matching Infuse 8 Home & Search grid
struct PosterCardView: View {
    let item: MediaItem
    var showUnwatchedBadge: Bool = true
    var width: CGFloat? = nil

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
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                    )

                if showUnwatchedBadge && !item.isWatched {
                    UnwatchedCornerTriangle()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(InfuseTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(item.subtitleLine)
                    .font(.system(size: 11.5))
                    .foregroundStyle(InfuseTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: width, alignment: .leading)
        }
    }
}

/// Landscape 16:9 Up Next / Hero card matching Infuse 8 top carousel
struct UpNextCardView: View {
    let item: MediaItem
    var width: CGFloat = 330
    var onPlay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                ArtworkImageView(item: item, isBackdrop: true)
                    .frame(width: width, height: width * 9.0 / 16.0)
                    .background(InfuseTheme.surfaceCard)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6)
                    )

                // Frosted circular play overlay
                Button(action: onPlay) {
                    ZStack {
                        Circle()
                            .fill(.ultraThinMaterial)
                            .frame(width: 54, height: 54)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
                            )
                        Image(systemName: "play.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .offset(x: 2)
                    }
                }
                .buttonStyle(.plain)
            }

            if item.progress > 0 {
                InfuseProgressBar(progress: item.progress, height: 3)
                    .frame(width: width)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.seriesTitle ?? item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(InfuseTheme.textPrimary)
                    .lineLimit(1)
                Text(item.subtitleLine)
                    .font(.system(size: 12))
                    .foregroundStyle(InfuseTheme.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: width, alignment: .leading)
        }
    }
}

/// Gradient Favorites category tile matching Infuse 8 Favorites row
struct FavoriteTileView: View {
    let title: String
    let systemImage: String
    let gradientIndex: Int
    var width: CGFloat = 178

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                InfuseTheme.favoriteGradient(for: gradientIndex)
                Image(systemName: systemImage)
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(.white.opacity(0.95))
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            }
            .frame(width: width, height: width * 0.56)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
            )

            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(InfuseTheme.textPrimary)
                .lineLimit(1)
        }
    }
}
