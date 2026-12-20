import Foundation

/// The interval, in minutes, between automatic retry checks.
public enum RetryInterval {
    /// The quick choices offered in the settings window.
    public static let presets = [1, 5, 15]
    /// What a custom interval may be: one minute up to a full day.
    public static let allowed = 1...1440

    /// Cleans up what the user typed in the custom field.
    ///
    /// Returns the text to show (digits only, capped at the largest allowed value)
    /// and the interval it stands for, or `nil` when there is no usable number yet
    /// (an empty field, or zero).
    public static func parseCustom(_ input: String) -> (text: String, minutes: Int?) {
        let digits = String(input.filter { ("0"..."9").contains($0) }.prefix(4))
        guard let value = Int(digits) else { return ("", nil) }
        if value > allowed.upperBound {
            return (String(allowed.upperBound), allowed.upperBound)
        }
        return (digits, value >= allowed.lowerBound ? value : nil)
    }

    /// Brings a stored value back into the allowed range.
    public static func clamped(_ minutes: Int) -> Int {
        min(max(minutes, allowed.lowerBound), allowed.upperBound)
    }
}
