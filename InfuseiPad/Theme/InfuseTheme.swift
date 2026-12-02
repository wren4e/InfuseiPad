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

// MARK: - Apple Liquid Glass (iOS 26+ Native + Specular Frosted Fallback for iOS 17-18)
struct InfuseGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

extension View {
    @ViewBuilder
    func infuseGlass<S: InsettableShape>(in shape: S, interactive: Bool = false, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                if interactive {
                    self.glassEffect(.regular.tint(tint).interactive(), in: shape)
                } else {
                    self.glassEffect(.regular.tint(tint), in: shape)
                }
            } else {
                if interactive {
                    self.glassEffect(.regular.interactive(), in: shape)
                } else {
                    self.glassEffect(.regular, in: shape)
                }
            }
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .background((tint ?? Color.black).opacity(tint == nil ? 0.35 : 0.25), in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.32), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                )
                .shadow(color: .black.opacity(0.45), radius: 16, y: 6)
        }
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
