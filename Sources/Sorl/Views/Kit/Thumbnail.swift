import SwiftUI
import SorlCore

struct Thumbnail: View {
    let url: URL?
    var side: CGFloat = PanelStyle.thumbSide
    var radius: CGFloat = PanelStyle.thumbRadius
    @State private var fetched: (url: URL, image: NSImage)?

    private var image: NSImage? {
        guard let url else { return nil }
        if let fetched, fetched.url == url { return fetched.image }
        return ArtworkLoader.shared.cached(url)
    }

    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(PanelStyle.artPlaceholder)
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
            .frame(width: side, height: side)
            .clipShape(.rect(cornerRadius: radius))
            .accessibilityHidden(true)
            .task(id: url) {
                guard let url, ArtworkLoader.shared.cached(url) == nil else { return }
                if let loaded = await ArtworkLoader.shared.image(for: url) { fetched = (url, loaded) }
            }
    }

    static func url(videoID: String?) -> URL? {
        guard let videoID, !videoID.hasPrefix(DemoFixtures.idPrefix) else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(videoID)/mqdefault.jpg")
    }

    static func url(for link: URL) -> URL? {
        url(videoID: LinkParser.parse(link.absoluteString)?.videoID)
    }
}
