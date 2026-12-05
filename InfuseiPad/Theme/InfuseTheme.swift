import SwiftUI

enum InfuseTheme {
    // Core OLED Black & Dark Elevation Hierarchy (matching Infuse 8 iPadOS)
    static let oledBlack = Color.black
    static let surfaceCard = Color(red: 28/255, green: 28/255, blue: 30/255)        // #1C1C1E
    static let surfaceSidebar = Color(red: 34/255, green: 34/255, blue: 38/255)     // #222226
    static let surfaceElevated = Color(red: 44/255, green: 44/255, blue: 46/255)    // #2C2C2E
    static let surfaceSelected = Color(red: 22/255, green: 22/255, blue: 24/255)    // #161618

    // Signature Infuse Accent
    static let orange = Color(red: 1.0, green: 128/255, blue: 0.0)                  // #FF8000
    static let orangeWarm = Color(red: 1.0, green: 159/255, blue: 10/255)           // #FF9F0A

    // Typography
    static let textPrimary = Color.white
    static let textSecondary = Color(red: 142/255, green: 142/255, blue: 147/255)   // #8E8E93
    static let textMuted = Color(red: 99/255, green: 99/255, blue: 102/255)       // #636366
    static let hairline = Color.white.opacity(0.09)

    static func favoriteGradient(for index: Int) -> LinearGradient {
        let pairs: [(Color, Color)] = [
            (Color(red: 0.96, green: 0.42, blue: 0.05), Color(red: 0.99, green: 0.67, blue: 0.14)),
            (Color(red: 0.08, green: 0.44, blue: 0.92), Color(red: 0.16, green: 0.72, blue: 0.96)),
            (Color(red: 0.92, green: 0.24, blue: 0.36), Color(red: 0.85, green: 0.25, blue: 0.68)),
            (Color(red: 0.12, green: 0.68, blue: 0.34), Color(red: 0.46, green: 0.84, blue: 0.24)),
            (Color(red: 0.94, green: 0.30, blue: 0.22), Color(red: 0.98, green: 0.56, blue: 0.38)),
            (Color(red: 0.88, green: 0.46, blue: 0.04), Color(red: 0.98, green: 0.78, blue: 0.18)),
        ]
        let pair = pairs[abs(index) % pairs.count]
        return LinearGradient(colors: [pair.0, pair.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func genreGradient(for genre: String) -> LinearGradient {
        switch genre.lowercased() {
        case "action":
            return LinearGradient(colors: [Color(red: 0.44, green: 0.22, blue: 0.78), Color(red: 0.92, green: 0.34, blue: 0.16)], startPoint: .leading, endPoint: .trailing)
        case "adventure":
            return LinearGradient(colors: [Color(red: 0.15, green: 0.28, blue: 0.48), Color(red: 0.26, green: 0.48, blue: 0.68)], startPoint: .leading, endPoint: .trailing)
        case "animation":
            return LinearGradient(colors: [Color(red: 0.08, green: 0.54, blue: 0.68), Color(red: 0.28, green: 0.78, blue: 0.36)], startPoint: .leading, endPoint: .trailing)
        case "comedy":
            return LinearGradient(colors: [Color(red: 0.92, green: 0.46, blue: 0.12), Color(red: 0.92, green: 0.22, blue: 0.48)], startPoint: .leading, endPoint: .trailing)
        case "drama":
            return LinearGradient(colors: [Color(red: 0.24, green: 0.16, blue: 0.46), Color(red: 0.56, green: 0.22, blue: 0.48)], startPoint: .leading, endPoint: .trailing)
        case "sci-fi", "science fiction":
            return LinearGradient(colors: [Color(red: 0.06, green: 0.22, blue: 0.46), Color(red: 0.10, green: 0.64, blue: 0.80)], startPoint: .leading, endPoint: .trailing)
        case "thriller", "crime", "mystery":
            return LinearGradient(colors: [Color(red: 0.55, green: 0.10, blue: 0.16), Color(red: 0.18, green: 0.18, blue: 0.24)], startPoint: .leading, endPoint: .trailing)
        default:
            return LinearGradient(colors: [Color(red: 0.22, green: 0.30, blue: 0.36), Color(red: 0.38, green: 0.46, blue: 0.34)], startPoint: .leading, endPoint: .trailing)
        }
    }

    static func color(fromHex hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

// MARK: - Subtitle Typography Helpers

extension SubtitleWeight {
    var swiftUIWeight: Font.Weight {
        switch self {
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semiBold: return .semibold
        case .bold: return .bold
        case .extraBold: return .heavy
        case .black: return .black
        }
    }

    func previewFont(family: String, size: CGFloat) -> Font {
        if let postScript = bundledPostScriptName(for: family) {
            return Font.custom(postScript, size: size)
        }
        if family == "SF Pro" {
            return Font.system(size: size, weight: swiftUIWeight)
        }
        return Font.custom(family, size: size).weight(swiftUIWeight)
    }
}

// MARK: - Theme Glossiness Environment

private struct InfuseGlossinessKey: EnvironmentKey {
    static let defaultValue: Double = 0.65
}

extension EnvironmentValues {
    var infuseGlossiness: Double {
        get { self[InfuseGlossinessKey.self] }
        set { self[InfuseGlossinessKey.self] = newValue }
    }
}

// MARK: - Liquid Glass surface (drawn strictly BEHIND content so taps always reach controls)

struct GlassSurface<S: InsettableShape>: View {
    @Environment(\.infuseGlossiness) private var glossiness
    let shape: S
    var tint: Color? = nil

    var body: some View {
        let g = max(0.0, min(1.0, glossiness))
        let topSheen = 0.04 + (0.28 * g)
        let edgeHighlight = 0.08 + (0.48 * g)

        ZStack {
            if #available(iOS 26.0, *) {
                if let tint {
                    let effectiveGlass: Glass = g >= 0.55 ? .clear.tint(tint) : .regular.tint(tint)
                    Color.clear.glassEffect(effectiveGlass, in: shape)
                } else if g < 0.50 {
                    let matteOpacity = 0.65 * (1.0 - (g / 0.50))
                    Color.clear.glassEffect(.regular.tint(Color.black.opacity(matteOpacity)), in: shape)
                } else {
                    let clearSheen = (g - 0.50) * 0.16
                    let effectiveGlass: Glass = g >= 0.65
                        ? .clear.tint(Color.white.opacity(clearSheen))
                        : .regular.tint(Color.white.opacity(clearSheen * 0.5))
                    Color.clear.glassEffect(effectiveGlass, in: shape)
                }
            } else {
                shape.fill(.ultraThinMaterial)
                let fallbackDark = tint == nil ? max(0.06, 0.72 * (1.0 - g * 0.85)) : max(0.10, 0.36 * (1.0 - g * 0.6))
                shape.fill((tint ?? Color.black).opacity(fallbackDark))
            }

            if g > 0.15 {
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(topSheen * 0.55),
                            Color.white.opacity(topSheen * 0.12),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }

            shape.strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(edgeHighlight), Color.white.opacity(edgeHighlight * 0.18)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.7 + (0.5 * g)
            )
        }
    }
}

/// Non-interactive passthrough wrapper (kept for source compatibility).
struct InfuseGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        content()
    }
}

extension View {
    /// Liquid Glass rendered as a background layer — never swallows touches on buttons or menus.
    func infuseGlass<S: InsettableShape>(in shape: S, interactive: Bool = false, tint: Color? = nil) -> some View {
        self
            .background { GlassSurface(shape: shape, tint: tint) }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.42), radius: 14, y: 5)
            .contentShape(shape)
    }

    func infuseCardSurface(cornerRadius: CGFloat = 14) -> some View {
        modifier(InfuseCardSurfaceModifier(cornerRadius: cornerRadius))
    }
}

private struct InfuseCardSurfaceModifier: ViewModifier {
    @Environment(\.infuseGlossiness) private var glossiness
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let g = max(0.0, min(1.0, glossiness))
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(InfuseTheme.surfaceCard)
                    if g > 0.15 {
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.09 * g), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .center
                            )
                        )
                    }
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.05 + 0.24 * g), Color.white.opacity(0.02 + 0.04 * g)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                }
            }
            .clipShape(shape)
    }
}

/// Shared Play / Resume capsule button matching MediaDetailView's signature white progress-fill button.
struct InfusePlayCapsuleButton: View {
    let item: MediaItem
    var action: () -> Void

    private var titleText: String {
        if item.isInProgress {
            return "Resume \(Self.formatTimestamp(item.watchedSeconds))"
        }
        if item.mediaType == .episode, let s = item.season, let e = item.episode {
            return "Play S\(s) · E\(e)"
        }
        return "Play"
    }

    private static func formatTimestamp(_ sec: Double) -> String {
        let total = max(0, Int(sec))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.28))

                if item.progress > 0.02 {
                    GeometryReader { geo in
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: geo.size.width * item.progress)
                    }
                    .clipShape(Capsule())
                } else {
                    Capsule()
                        .fill(Color.white)
                }

                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text(titleText)
                        .font(.system(size: 15, weight: .bold))
                }
                .foregroundStyle(Color(red: 24/255, green: 24/255, blue: 26/255))
                .frame(maxWidth: .infinity)
            }
            .frame(height: 44)
            .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
    }
}

/// Unified 1.5x back button placed identically at top-leading across every page.
struct InfuseBackButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 27, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .infuseGlass(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
    }
}

/// Interactive left-edge swipe-right gesture for navigating back without scrolling underlying content.
struct InfuseBackSwipeModifier: ViewModifier {
    let isEnabled: Bool
    let interactiveSlide: Bool
    let edgeThreshold: CGFloat
    let onBack: () -> Void

    @State private var dragOffsetX: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: interactiveSlide ? dragOffsetX : 0)
            .overlay(alignment: .leading) {
                if isEnabled {
                    Color.clear
                        .frame(width: edgeThreshold)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 10, coordinateSpace: .global)
                                .onChanged { value in
                                    guard value.translation.width > 0,
                                          abs(value.translation.width) > abs(value.translation.height) * 0.9 else {
                                        return
                                    }
                                    if interactiveSlide {
                                        dragOffsetX = value.translation.width
                                    }
                                }
                                .onEnded { value in
                                    let isRightSwipe = value.translation.width > 0
                                        && abs(value.translation.width) > abs(value.translation.height) * 0.9
                                    let shouldDismiss = isRightSwipe
                                        && (value.translation.width > 80 || value.predictedEndTranslation.width > 160)
                                    if shouldDismiss {
                                        if interactiveSlide {
                                            withAnimation(.easeOut(duration: 0.16)) {
                                                dragOffsetX = 0
                                            }
                                        }
                                        onBack()
                                    } else if interactiveSlide {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                            dragOffsetX = 0
                                        }
                                    }
                                }
                        )
                }
            }
    }
}

extension View {
    func infuseBackSwipe(
        isEnabled: Bool = true,
        interactiveSlide: Bool = false,
        edgeThreshold: CGFloat = 26,
        onBack: @escaping () -> Void
    ) -> some View {
        modifier(
            InfuseBackSwipeModifier(
                isEnabled: isEnabled,
                interactiveSlide: interactiveSlide,
                edgeThreshold: edgeThreshold,
                onBack: onBack
            )
        )
    }
}

/// Top-right orange unwatched corner triangle matching Infuse 8 poster cards
struct UnwatchedCornerTriangle: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: 24, y: 0))
            path.addLine(to: CGPoint(x: 24, y: 24))
            path.closeSubpath()
        }
        .fill(InfuseTheme.orange)
        .frame(width: 24, height: 24)
    }
}

struct InfuseProgressBar: View {
    let progress: Double
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.22))
                Capsule()
                    .fill(InfuseTheme.orange)
                    .frame(width: max(0, min(1, progress)) * geo.size.width)
            }
        }
        .frame(height: height)
    }
}
