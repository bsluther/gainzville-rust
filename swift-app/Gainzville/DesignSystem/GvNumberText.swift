import Foundation

/// A whole number as text, for the values and settings of integer attributes.
///
/// Use this, not `String(Int(value))`. Converting a `Double` to `Int` traps
/// when the value is outside `Int`'s range or isn't finite, and core accepts
/// any finite whole number where an attribute sets no maximum. A 21-digit
/// entry was saved and then crashed the app on display, and it would do so
/// again each time the entry was shown.
///
/// Values that fit in an `Int` print exactly as before. Larger ones print all
/// their digits; a `Double` holds only about 16 significant digits, so the
/// trailing ones may differ from what was typed.
func gvIntegerText(_ value: Double) -> String {
    let rounded = value.rounded()
    if let exact = Int(exactly: rounded) {
        return String(exact)
    }
    return wholeNumberFormatter.string(from: rounded as NSNumber) ?? String(rounded)
}

private let wholeNumberFormatter: NumberFormatter = {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.maximumFractionDigits = 0
    f.usesGroupingSeparator = false
    return f
}()
