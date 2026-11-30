import Foundation
import CoreGraphics

// The stage's coordinate space is the shell's safe area. Video boxes have
// their own aspect ratio, not the 44pt height of stock music accessories.
enum PlaybackPresentationMode: Equatable { case theatre, docked }

// The visual exit and owned retirement use one deadline; the SDK's potentially
// blocking pause/detach comes after the panel has faded out.
enum PlaybackDockTiming {
    static let closeFade = 0.22
    static let legacyRetirementDelay = 0.28
    static let retirementWatchdog = 1.2
    static let closeReveal = 0.18
    static let legacyArrivalDelay = 0.75
}

struct PlaybackDockLayout: Equatable {
    static let stopHitSize: CGFloat = 44
    static let stopCenterInset: CGFloat = 18

    let theatre: CGRect
    let tabs: CGRect
    let panel: CGRect
    let video: CGRect
    let reservedHeight: CGFloat

    init(size: CGSize, aspectRatio: Double, docked: Bool, compact: Bool) {
        let width = max(1, size.width), height = max(1, size.height)
        let margin = min(14, width * 0.04), bottom: CGFloat = 8, gap: CGFloat = 8, pad: CGFloat = 5
        let tabHeight = min(58, height * 0.15)
        let tabWidth = min(440, max(1, width - 2 * margin))
        let expandedTab = CGRect(x: (width - tabWidth) / 2, y: max(0, height - bottom - tabHeight), width: tabWidth, height: tabHeight)
        // The keyboard reduces the shell's usable height. Preserve the
        // 16:9 header and leave room for the details, chat and composer.
        let theatreHeight = min(width * 9 / 16, max(height * 0.35, height - 270))
        let theatreWidth = min(width, theatreHeight == width * 9 / 16 ? width : theatreHeight * 16 / 9)
        theatre = CGRect(x: (width - theatreWidth) / 2, y: 0, width: theatreWidth, height: theatreHeight)
        guard docked else { tabs = expandedTab; panel = .zero; video = .zero; reservedHeight = bottom + tabHeight + 8; return }
        let ratio = CGFloat(aspectRatio.isFinite && (0.25...4).contains(aspectRatio) ? aspectRatio : 16.0 / 9.0)
        if compact {
            let circle = min(tabHeight, max(1, width * 0.2))
            let available = max(1, width - 2 * margin - circle - gap - 2 * pad)
            let videoWidth = min(available, 280, height * 0.28 * ratio)
            let videoHeight = videoWidth / ratio
            let panelWidth = videoWidth + 2 * pad, panelHeight = videoHeight + 2 * pad
            panel = CGRect(x: width - margin - panelWidth, y: max(0, height - bottom - panelHeight), width: panelWidth, height: panelHeight)
            tabs = CGRect(x: margin, y: max(0, height - bottom - circle), width: circle, height: circle)
            video = panel.insetBy(dx: pad, dy: pad)
            reservedHeight = bottom + max(panelHeight, circle) + 8
        } else {
            tabs = expandedTab
            let videoWidth = min(max(1, tabWidth - 2 * pad), height * 0.40 * ratio)
            let videoHeight = videoWidth / ratio
            let panelWidth = videoWidth + 2 * pad, panelHeight = videoHeight + 2 * pad
            panel = CGRect(x: (width - panelWidth) / 2, y: max(0, tabs.minY - gap - panelHeight), width: panelWidth, height: panelHeight)
            video = panel.insetBy(dx: pad, dy: pad)
            reservedHeight = height - min(tabs.minY, panel.minY) + 8
        }
    }
}

// Hysteresis prevents refresh bounce, changing bottom insets, and tiny scroll
// reversals from repeatedly toggling the glass dock.
struct PlaybackDockScroll {
    private(set) var compact = false
    private var travel: CGFloat = 0
    mutating func update(from old: CGFloat, to new: CGFloat) -> Bool {
        let previous = compact
        if new <= 4 { compact = false; travel = 0; return previous != compact }
        let delta = new - old
        guard abs(delta) > 0.5 else { return false }
        if (delta > 0 && travel < 0) || (delta < 0 && travel > 0) { travel = 0 }
        travel += delta
        if travel > 24 { compact = true; travel = 0 }
        if travel < -24 { compact = false; travel = 0 }
        return previous != compact
    }
    mutating func expand() { compact = false; travel = 0 }
}
