import SwiftUI
import SorlCore

/// Where a track came from, derived from its URL host. Drives the small source badge on rows and now-playing.
enum MediaSource: Equatable {
    case youtube, soundcloud, other

    init(url: URL?) {
        guard let url, let link = LinkParser.parse(url.absoluteString) else { self = .other; return }
        let host = link.displayHost
        // Classify by host so a YouTube channel/@handle page (which parses to `.other`) still gets no badge.
        if link.isYouTube || host.hasSuffix("youtube.com") || host.hasSuffix("youtube-nocookie.com") || host == "youtu.be" {
            self = .youtube
        } else {
            self = host.hasSuffix("soundcloud.com") ? .soundcloud : .other
        }
    }

    /// The SF Symbol for the badge, or nil for YouTube (YouTube rows show no badge).
    var symbol: String? {
        switch self {
        case .youtube: return nil
        case .soundcloud: return "cloud.fill"
        case .other: return "globe"
        }
    }
}

/// A small glyph marking a non-YouTube source. Renders nothing for YouTube (or a nil/unparseable URL that is YouTube).
/// Designed to sit as a corner overlay on a thumbnail, or inline beside a title.
struct SourceBadge: View {
    let source: MediaSource
    var size: CGFloat = 9

    init(for url: URL?, size: CGFloat = 9) { self.source = MediaSource(url: url); self.size = size }
    init(source: MediaSource, size: CGFloat = 9) { self.source = source; self.size = size }

    var body: some View {
        if let symbol = source.symbol {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .padding(3)
                .background(.black.opacity(0.55), in: .circle)
                .accessibilityLabel(source == .soundcloud ? "SoundCloud" : "Other source")
        }
    }
}
