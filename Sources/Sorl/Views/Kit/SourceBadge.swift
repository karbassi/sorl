import SwiftUI
import SorlCore

/// Where a track came from, derived from its URL host. Drives the small source badge on rows and now-playing.
enum MediaSource: Equatable {
    case youtube, soundcloud, other, unknown

    init(url: URL?) {
        // A missing or unparseable URL is unknown, not "other": it shows no badge, matching the `nil = no badge` contract
        // (e.g. a now-playing header mid-resolve before the track or queue item exists).
        guard let url, let link = LinkParser.parse(url.absoluteString) else { self = .unknown; return }
        let host = link.displayHost
        // Match the registered domain or a real subdomain, never an arbitrary suffix, so `evil-soundcloud.com`
        // doesn't read as SoundCloud. Classify by host so a YouTube channel/@handle page (which parses to `.other`)
        // still gets no badge.
        func isHost(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if link.isYouTube || isHost("youtube.com") || isHost("youtube-nocookie.com") || host == "youtu.be" {
            self = .youtube
        } else {
            self = isHost("soundcloud.com") ? .soundcloud : .other
        }
    }

    /// The SF Symbol for the badge, or nil for YouTube and unknown (no badge).
    var symbol: String? {
        switch self {
        case .youtube, .unknown: return nil
        case .soundcloud: return "cloud.fill"
        case .other: return "globe"
        }
    }

    /// How VoiceOver names the source, for a non-YouTube badge.
    var accessibilityName: String? {
        switch self {
        case .soundcloud: return "SoundCloud"
        case .other: return "Other source"
        case .youtube, .unknown: return nil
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
