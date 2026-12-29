import SwiftUI
import FootballCore

@MainActor
struct TeamCrest: View {
    let team: Team
    var size: CGFloat = 24

    private final class CachedImage {
        let image: Image
        init(_ image: Image) { self.image = image }
    }
    private static let cache: NSCache<NSURL, CachedImage> = {
        let cache = NSCache<NSURL, CachedImage>()
        cache.countLimit = 128
        return cache
    }()

    var body: some View {
        Group {
            if let url = team.crestURL {
                if let cached = Self.cache.object(forKey: url as NSURL) {
                    cached.image.resizable().scaledToFit()
                } else {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                                .onAppear { Self.cache.setObject(CachedImage(image), forKey: url as NSURL) }
                        } else {
                            placeholder
                        }
                    }.id(url)
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        let name = team.name.officialName.folding(options: .diacriticInsensitive, locale: .current)
        let initial = name.uppercased().first { ("A"..."Z").contains(String($0)) }
        return ZStack {
            Circle().fill(Color(uiColor: .tertiarySystemFill))
            Text(initial.map(String.init) ?? "·")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        }
    }
}
