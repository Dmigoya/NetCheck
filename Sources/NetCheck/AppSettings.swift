import Foundation
import NetCheckCore

enum SettingsKey {
    static let portalAddress = "portalAddress"
    static let internetAddress = "internetAddress"
    static let retryMinutes = "retryMinutes"
    /// Whether the interval was typed in the custom field instead of picked from a preset.
    static let retryUsesCustom = "retryUsesCustom"
    /// Whether the portal page is opened in the browser as soon as a check finds it.
    static let opensPortalAutomatically = "opensPortalAutomatically"
}

/// Out-of-the-box values. Change them here to ship the tool for another network.
enum SettingsDefault {
    static let portalAddress = "https://secure.etecsa.net:8443"
    static let internetAddress = "https://www.google.com/generate_204"
    static let retryMinutes = 1
    static let opensPortalAutomatically = true
}

/// Read access to the user's settings. The settings window writes them through `@AppStorage`.
struct AppSettings {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            SettingsKey.portalAddress: SettingsDefault.portalAddress,
            SettingsKey.internetAddress: SettingsDefault.internetAddress,
            SettingsKey.retryMinutes: SettingsDefault.retryMinutes,
            SettingsKey.opensPortalAutomatically: SettingsDefault.opensPortalAutomatically,
        ])
    }

    var configuration: CheckConfiguration {
        CheckConfiguration(
            internetURL: CheckConfiguration.parseAddress(defaults.string(forKey: SettingsKey.internetAddress) ?? ""),
            portalURL: CheckConfiguration.parseAddress(defaults.string(forKey: SettingsKey.portalAddress) ?? "")
        )
    }

    var portalURL: URL? { configuration.portalURL }

    var opensPortalAutomatically: Bool { defaults.bool(forKey: SettingsKey.opensPortalAutomatically) }

    var retryMinutes: Int { RetryInterval.clamped(defaults.integer(forKey: SettingsKey.retryMinutes)) }
}
