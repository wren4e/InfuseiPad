import WidgetKit
import SwiftUI
import AppIntents
import UIKit

struct DimNextSlideIntent: AppIntent {
    static var title: LocalizedStringResource = "Next Slide"
    static var description = IntentDescription("Show the next title in the Dim widget.")

    init() {}

    func perform() async throws -> some IntentResult {
        DimWidgetStorage.stepIndex(delta: 1)
        WidgetCenter.shared.reloadTimelines(ofKind: DimWidgetConstants.widgetKind)
        return .result()
    }
}

struct DimPrevSlideIntent: AppIntent {
    static var title: LocalizedStringResource = "Previous Slide"
    static var description = IntentDescription("Show the previous title in the Dim widget.")

    init() {}

    func perform() async throws -> some IntentResult {
        DimWidgetStorage.stepIndex(delta: -1)
        WidgetCenter.shared.reloadTimelines(ofKind: DimWidgetConstants.widgetKind)
        return .result()
    }
}

struct DimTimelineEntry: TimelineEntry {
    let date: Date
    let slide: WidgetSlideItem?
    let slideIndex: Int
    let totalSlides: Int
}

struct DimTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> DimTimelineEntry {
        DimTimelineEntry(
            date: Date(),
            slide: WidgetSlideItem(
                id: "placeholder",
                title: "DIM CINEMA",
                playButtonLabel: "Play",
                progress: 0,
                backdropFilename: nil,
                logoFilename: nil,
                dateAdded: Date()
            ),
            slideIndex: 0,
            totalSlides: 1
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (DimTimelineEntry) -> Void) {
        let slides = DimWidgetStorage.loadSlides()
        let idx = DimWidgetStorage.currentIndex(count: slides.count)
        let entry = DimTimelineEntry(
            date: Date(),
            slide: slides.isEmpty ? nil : slides[idx],
            slideIndex: idx,
            totalSlides: slides.count
        )
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DimTimelineEntry>) -> Void) {
        let slides = DimWidgetStorage.loadSlides()
        let now = Date()

        guard !slides.isEmpty else {
            let empty = DimTimelineEntry(date: now, slide: nil, slideIndex: 0, totalSlides: 0)
            let refresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
            completion(Timeline(entries: [empty], policy: .after(refresh)))
            return
        }

        let baseIdx = DimWidgetStorage.currentIndex(count: slides.count)
        let steps = min(slides.count, 12)
        var entries: [DimTimelineEntry] = []

        for step in 0..<steps {
            let idx = (baseIdx + step) % slides.count
            let entryDate = now.addingTimeInterval(TimeInterval(step * 300))
            entries.append(
                DimTimelineEntry(
                    date: entryDate,
                    slide: slides[idx],
                    slideIndex: idx,
                    totalSlides: slides.count
                )
            )
        }

        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct DimWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DimTimelineEntry

    var body: some View {
        Group {
            if let slide = entry.slide {
                populatedView(slide: slide)
            } else {
                emptyView
                    .widgetURL(URL(string: "\(DimWidgetConstants.urlScheme)://home"))
            }
        }
        .containerBackground(for: .widget) {
            Color.black
        }
    }

    private func populatedView(slide: WidgetSlideItem) -> some View {
        let isMedium = (family == .systemMedium)
        let buttonWidth: CGFloat = isMedium ? 160 : (family == .systemExtraLarge ? 260 : 210)
        let logoMaxH: CGFloat = isMedium ? 44 : (family == .systemExtraLarge ? 82 : 66)
        let edgePad: CGFloat = isMedium ? 14 : 20
        let playButtonHeight: CGFloat = isMedium ? 32 : 40
        let homeFallback = URL(string: "\(DimWidgetConstants.urlScheme)://home")!
        let detailURL = DimWidgetStorage.deepLinkURL(for: slide, action: "detail") ?? homeFallback
        let playURL = DimWidgetStorage.deepLinkURL(for: slide, action: "play") ?? detailURL

        return GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                ZStack(alignment: .bottomLeading) {
                    // Tapping the artwork / backdrop / title opens the movie's detail page without auto-playing
                    Link(destination: detailURL) {
                        ZStack(alignment: .bottomLeading) {
                            backdropView(for: slide, size: geo.size)

                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.25),
                                    .init(color: .black.opacity(0.76), location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )

                            VStack(alignment: .center, spacing: isMedium ? 8 : 12) {
                                logoOrTitle(for: slide, maxWidth: buttonWidth, maxHeight: logoMaxH, isMedium: isMedium)

                                Color.clear
                                    .frame(width: buttonWidth, height: playButtonHeight)
                            }
                            .padding(.leading, edgePad)
                            .padding(.bottom, edgePad)
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    // Tapping specifically the Play / Resume capsule starts playback
                    Link(destination: playURL) {
                        playCapsule(label: slide.playButtonLabel, progress: slide.progress, compact: isMedium)
                            .frame(width: buttonWidth)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, edgePad)
                    .padding(.bottom, edgePad)
                }

                if entry.totalSlides > 1 {
                    HStack(spacing: 8) {
                        Button(intent: DimPrevSlideIntent()) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: isMedium ? 12 : 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: isMedium ? 28 : 34, height: isMedium ? 28 : 34)
                                .background(Color.black.opacity(0.45), in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)

                        Button(intent: DimNextSlideIntent()) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: isMedium ? 12 : 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: isMedium ? 28 : 34, height: isMedium ? 28 : 34)
                                .background(Color.black.opacity(0.45), in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.trailing, edgePad)
                    .padding(.bottom, edgePad)
                }
            }
        }
    }

    @ViewBuilder
    private func backdropView(for slide: WidgetSlideItem, size: CGSize) -> some View {
        if let url = DimWidgetStorage.artworkFileURL(filename: slide.backdropFilename),
           let uiImg = UIImage(contentsOfFile: url.path) {
            Image(uiImage: uiImg)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        } else {
            LinearGradient(
                colors: [Color(red: 0.14, green: 0.10, blue: 0.16), Color(red: 0.05, green: 0.05, blue: 0.07)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .frame(width: size.width, height: size.height)
        }
    }

    @ViewBuilder
    private func logoOrTitle(for slide: WidgetSlideItem, maxWidth: CGFloat, maxHeight: CGFloat, isMedium: Bool) -> some View {
        if let url = DimWidgetStorage.artworkFileURL(filename: slide.logoFilename),
           let logoImg = UIImage(contentsOfFile: url.path) {
            Image(uiImage: logoImg)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: maxWidth, maxHeight: maxHeight, alignment: .bottom)
                .frame(width: maxWidth, alignment: .center)
                .shadow(color: .black.opacity(0.75), radius: 8, y: 2)
        } else {
            Text(slide.title.uppercased())
                .font(.system(size: isMedium ? 18 : 24, weight: .black))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .frame(width: maxWidth, alignment: .center)
                .shadow(color: .black.opacity(0.7), radius: 6, y: 2)
        }
    }

    private func playCapsule(label: String, progress: Double, compact: Bool) -> some View {
        let height: CGFloat = compact ? 32 : 40
        return ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(0.30))

            if progress > 0.02 {
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: geo.size.width * min(1, max(0, progress)))
                }
                .clipShape(Capsule())
            } else {
                Capsule()
                    .fill(Color.white)
            }

            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                    .font(.system(size: compact ? 11 : 13, weight: .bold))
                Text(label)
                    .font(.system(size: compact ? 12.5 : 14, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color(red: 24/255, green: 24/255, blue: 26/255))
            .frame(maxWidth: .infinity)
        }
        .frame(height: height)
        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
    }

    private var emptyView: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.10, blue: 0.13), Color(red: 0.03, green: 0.03, blue: 0.04)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 8) {
                Text("dim")
                    .font(.system(size: 32, weight: .black))
                    .foregroundStyle(.white)
                Text(DimWidgetStorage.containerURL != nil
                     ? "Open Dim to load your library slider"
                     : "Open Dim · Shared App Group not available")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .multilineTextAlignment(.center)
            }
            .padding()
        }
    }
}

struct DimHeroSliderWidget: Widget {
    let kind: String = DimWidgetConstants.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DimTimelineProvider()) { entry in
            DimWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Dim Slider")
        .description("Featured movies and shows with 3-day priority for new additions.")
        .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

@main
struct DimWidgetBundle: WidgetBundle {
    var body: some Widget {
        DimHeroSliderWidget()
    }
}
