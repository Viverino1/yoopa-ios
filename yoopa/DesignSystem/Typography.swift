import SwiftUI

extension Font {
    /// System (SF) text for body copy, labels and controls, so screens read as native iOS.
    /// Picks the closest Dynamic Type text style for the design size.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(textStyle(for: size)).weight(weight)
    }

    /// Unbounded for headings, numbers and timers.
    static func unbounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .custom("Unbounded", size: size, relativeTo: textStyle(for: size)).weight(weight)
    }

    private static func textStyle(for size: CGFloat) -> Font.TextStyle {
        // System sizes at the default setting: caption2 11, caption 12, footnote 13, subheadline 15,
        // callout 16, body 17, title3 20, title2 22, title 28, largeTitle 34.
        switch size {
        case ..<12: .caption2
        case ..<13: .caption
        case ..<14: .footnote
        case ..<16: .subheadline
        case ..<17: .callout
        case ..<19: .body
        case ..<22: .title3
        case ..<28: .title2
        case ..<34: .title
        default: .largeTitle
        }
    }
}

/// Uppercase 13pt section label used above lists ("YOUR GROUPS", "PRIVACY").
struct SectionLabel: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.ui(13, .semibold))
            .tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(.ypSecondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}
