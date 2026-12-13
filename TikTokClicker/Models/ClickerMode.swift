import Foundation

enum ClickerMode: String, CaseIterable, Identifiable {
    case tap = "Tap"
    case scroll = "Scroll"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .tap:
            return "hand.tap.fill"
        case .scroll:
            return "arrow.up.and.down.circle.fill"
        }
    }
}

enum ClickerDefaults {
    static let tiktokURL = URL(string: "https://www.tiktok.com")!
    static let mobileSafariUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    // Tap mode bounds (milliseconds)
    static let minTapIntervalMs: Double = 30
    static let maxTapIntervalMs: Double = 2000
    static let defaultTapIntervalMs: Double = 120

    static let minTapJitterMs: Double = 0
    static let maxTapJitterMs: Double = 30
    static let defaultTapJitterMs: Double = 15

    // Auto-scroll mode bounds (seconds)
    static let minScrollIntervalSec: Double = 3
    static let maxScrollIntervalSec: Double = 60
    static let defaultScrollIntervalSec: Double = 12

    static let minScrollJitterSec: Double = 0
    static let maxScrollJitterSec: Double = 5
    static let defaultScrollJitterSec: Double = 2
}
