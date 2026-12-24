import SwiftUI

// MARK: - Raw neutral scale
//
// The 18-step GV neutral scale is defined as adaptive color sets in
// Assets.xcassets and auto-generated into Color extensions by Xcode
// (ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES).
// Light end (50) is the lightest; dark end (1200) is the darkest.
// Use semantic aliases (below) in views.
//
// Available: Color.gvNeutral50 … gvNeutral1200, Color.gvLoggedBlue

// MARK: - Semantic aliases

extension Color {
    static var gvBackground: Color    { .gvNeutral1100 }
    static var gvSurface: Color       { .gvNeutral1000 }
    static var gvDivider: Color       { .gvNeutral200 }
    static var gvTextBright: Color    { .gvNeutral300 }
    static var gvTextPrimary: Color   { .gvNeutral400 }
    static var gvTextSecondary: Color { .gvNeutral500 }

    static var gvAppBackground: Color { .gvBackground }
}

// MARK: - Appearance

extension View {
    /// GV is dark-only for now: every color above has one value, the dark one.
    /// System-styled pieces (navigation titles, unstyled text, sheets, tab bars)
    /// follow the device instead, so on a light-mode device they came out as
    /// black text and white surfaces over the dark background. This pins them
    /// to dark as well.
    ///
    /// Applied in two places, the app root (GainzvilleApp) and `.gvPreview()`,
    /// because a `#Preview` doesn't go through the app root. A light theme
    /// starts by giving the color sets light values and removing this.
    func gvAppearance() -> some View {
        preferredColorScheme(.dark)
    }
}

// MARK: - Action tokens

extension Color {
    static var gvPrimaryAction: Color { .gvLoggedBlue }
}

// MARK: - Entry tokens

extension Color {
    static var entryScalarBackground: Color   { .gvNeutral900 }
    static var entrySequenceBackground: Color { .gvAppBackground }
    static var entryScalarBorder: Color       { .gvNeutral850 }
    static var entrySequenceBorder: Color     { .gvNeutral800 }
    static var entryTextPrimary: Color            { .gvNeutral350 }
    static var entryTextSecondary: Color          { .gvNeutral500 }
}

