import SwiftUI

// Buttons, toggles, lists, toolbars and the tab bar are native SwiftUI (Liquid Glass) controls.
// Only Yoopa-specific visuals live here.

// MARK: - Avatar

/// Initials avatar used across the app.
struct AvatarView: View {
    enum Decoration {
        case none
        /// Border drawn inside the circle.
        case border(Color, width: CGFloat = 2, dashed: Bool = false)
        /// Ring drawn outside the circle.
        case ring(Color, width: CGFloat = 2)
    }

    let initials: String
    var size: CGFloat = 40
    var font: Font = .ui(13, .semibold)
    var background: Color = .ypAvatar
    var foreground: Color = .ypText
    var decoration: Decoration = .none

    var body: some View {
        Circle()
            .fill(background)
            .frame(width: size, height: size)
            .overlay {
                Text(initials)
                    .font(font)
                    .foregroundStyle(foreground)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(2)
            }
            .overlay {
                switch decoration {
                case .none:
                    EmptyView()
                case let .border(color, width, dashed):
                    Circle().strokeBorder(color, style: StrokeStyle(lineWidth: width, dash: dashed ? [5, 3.5] : []))
                case let .ring(color, width):
                    Circle().stroke(color, lineWidth: width).padding(-width / 2)
                }
            }
    }
}

enum Initials {
    /// "Maya Jordan" → "MJ", "Adit" → "AD".
    static func from(_ name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        if words.count >= 2, let first = words[0].first, let second = words[1].first {
            return "\(first)\(second)".uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }

    static func firstName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? name
    }
}

// MARK: - Pills, dots, tiles

/// Small non-interactive status label: "Live", "Going", "Joined".
struct StatusPill: View {
    let title: String
    var foreground: Color = .ypTealText
    var background: Color = .ypTeal.opacity(0.16)

    var body: some View {
        Text(title)
            .font(.ui(12, .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(background, in: Capsule())
            .lineLimit(1)
            .fixedSize()
    }

    static let live = StatusPill(title: "Live")
}

/// Settings-style tinted square behind an SF Symbol.
struct IconTile: View {
    let systemName: String
    var tint: Color
    var background: Color
    var size: CGFloat = 30
    var cornerRadius: CGFloat = 8
    var iconSize: CGFloat = 15
    var outline: Color?

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(background)
            .overlay {
                if let outline {
                    RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(outline, lineWidth: 1)
                }
            }
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: systemName)
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Cards

extension View {
    /// Rounded surface card with a faint inner stroke.
    func yoopaCard(cornerRadius: CGFloat = YoopaRadius.card, fill: Color = .ypSurface, stroke: Double = 0.06) -> some View {
        background {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(fill)
                .overlay {
                    if stroke > 0 {
                        RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color.white.opacity(stroke), lineWidth: 1)
                    }
                }
        }
    }

    /// Native grouped list on the Yoopa background, with brand-surface rows.
    func yoopaListStyle() -> some View {
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(.ypBackground)
    }
}
