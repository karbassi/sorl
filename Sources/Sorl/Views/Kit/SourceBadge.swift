import SwiftUI
import SorlCore

enum MediaSource: Equatable {
    case youtube, soundcloud, other, unknown

    init(url: URL?) {
        guard let url, let link = LinkParser.parse(url.absoluteString) else { self = .unknown; return }
        let host = link.displayHost
        func isHost(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if link.isYouTube || isHost("youtube.com") || isHost("youtube-nocookie.com") || host == "youtu.be" {
            self = .youtube
        } else {
            self = isHost("soundcloud.com") ? .soundcloud : .other
        }
    }

    var symbol: String? {
        switch self {
        case .youtube, .unknown: return nil
        case .soundcloud: return "cloud.fill"
        case .other: return "globe"
        }
    }

    var accessibilityName: String? {
        switch self {
        case .soundcloud: return "SoundCloud"
        case .other: return "Other source"
        case .youtube, .unknown: return nil
        }
    }
}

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
