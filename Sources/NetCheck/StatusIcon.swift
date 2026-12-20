import AppKit

/// What the menu bar icon has to convey.
enum StatusIndicator: CaseIterable {
    case unknown
    case checking
    case connected
    case portalAvailable
    case offline
    case retrying
}

/// Builds the menu bar icon. Every state has its own shape, and the three
/// outcomes also get a color, so the state never depends on color alone.
enum StatusIcon {
    private static func appearance(for indicator: StatusIndicator) -> (symbol: String, color: NSColor?) {
        switch indicator {
        case .unknown: return ("wifi", nil)
        case .checking: return ("dot.radiowaves.left.and.right", nil)
        case .connected: return ("wifi", .systemGreen)
        case .portalAvailable: return ("wifi.exclamationmark", .systemOrange)
        case .offline: return ("wifi.slash", .systemRed)
        case .retrying: return ("arrow.triangle.2.circlepath", .systemRed)
        }
    }

    static func image(for indicator: StatusIndicator, accessibilityDescription: String? = nil) -> NSImage {
        let (symbol, color) = appearance(for: indicator)
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        let base = NSImage(systemSymbolName: symbol, accessibilityDescription: accessibilityDescription)
            ?? NSImage(systemSymbolName: "wifi", accessibilityDescription: accessibilityDescription)
        guard let symbolImage = base?.withSymbolConfiguration(configuration) else { return NSImage() }

        guard let color else {
            // Template images follow the menu bar's own light/dark color.
            symbolImage.isTemplate = true
            return symbolImage
        }

        let tinted = NSImage(size: symbolImage.size, flipped: false) { rect in
            symbolImage.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.isTemplate = false
        tinted.accessibilityDescription = accessibilityDescription
        return tinted
    }
}
