import SwiftUI

/// One blurred color circle inside a GlassGlow, positioned in the design's coordinate space.
struct GlowBlob: Hashable {
    var color: Color
    /// Left/top offset of the circle's bounding box, in design points.
    var x: CGFloat
    var y: CGFloat
    var diameter: CGFloat
    var blur: CGFloat
    var opacity: Double = 1
}

/// The blob arrangement for one use of GlassGlow, copied from the HTML at its design size.
/// Rendering scales x and diameter by the actual width and y by the actual height.
struct GlowLayout: Hashable {
    var designSize: CGSize
    var blobs: [GlowBlob]
}

/// Frosted layer drawn over the blobs.
struct GlowFrost: Hashable {
    var tintColor: Color = Color(hex: "#14141A")
    var tint: Double
    var stroke: Double = 0.16
    var highlight: Double = 0.4
    var highlightWidth: CGFloat = 1
    /// The blobs are already blurred and sit on an opaque base, so a system material only adds a grey
    /// wash that drains the color compared with the HTML. Off by default; enable for glass over live content.
    var usesMaterial = false
    /// CSS `backdrop-filter: blur()` radius; folded into each blob's blur when the glow is clipped.
    var backdropBlur: CGFloat = 10

    /// Map hangout bubbles: rgba(20,20,26,0.28), 1px top highlight at 40%, 16% ring.
    static let bubble = GlowFrost(tint: 0.28)
    /// New group card: rgba(18,18,24,0.42), 35% highlight, 14% ring.
    static let card = GlowFrost(tintColor: Color(hex: "#121218"), tint: 0.42, stroke: 0.14, highlight: 0.35, backdropBlur: 24)
    /// Live hangout orb: rgba(18,18,24,0.40), 2px highlight at 35%, 16% ring.
    static let orb = GlowFrost(tintColor: Color(hex: "#121218"), tint: 0.40, stroke: 0.16, highlight: 0.35, highlightWidth: 2, backdropBlur: 22)
}

/// The signature Yoopa surface: color only appears when people are together.
/// A dark container with two or three blurred brand-color circles, optionally frosted.
struct GlassGlow<S: InsettableShape>: View {
    var shape: S
    var layout: GlowLayout
    var frost: GlowFrost?
    /// When false the blobs bleed past the shape (Live orb, profile halo) and no dark base is drawn.
    var clipsGlow = true
    /// Fixed size; nil fills the proposed space (used as a card background).
    var size: CGSize?

    var body: some View {
        GeometryReader { proxy in
            let scaleX = proxy.size.width / layout.designSize.width
            let scaleY = proxy.size.height / layout.designSize.height
            // Two stacked Gaussian blurs combine as sqrt(a² + b²).
            let backdrop = clipsGlow ? (frost?.backdropBlur ?? 0) : 0
            ZStack(alignment: .topLeading) {
                if clipsGlow {
                    shape.fill(.ypGlassBase)
                }
                ForEach(Array(layout.blobs.enumerated()), id: \.offset) { _, blob in
                    Circle()
                        .fill(blob.color)
                        .frame(width: blob.diameter * scaleX, height: blob.diameter * scaleX)
                        .blur(radius: (blob.blur * blob.blur + backdrop * backdrop).squareRoot() * scaleX)
                        .opacity(blob.opacity)
                        .offset(x: blob.x * scaleX, y: blob.y * scaleY)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .mask {
                if clipsGlow {
                    shape
                } else {
                    Rectangle().padding(-max(proxy.size.width, proxy.size.height))
                }
            }
            .overlay {
                if let frost {
                    FrostLayer(shape: shape, frost: frost)
                }
            }
        }
        .frame(width: size?.width, height: size?.height)
        .accessibilityHidden(true)
    }
}

extension GlassGlow {
    init(_ shape: S, size: CGSize? = nil, layout: GlowLayout, frost: GlowFrost? = nil, clipsGlow: Bool = true) {
        self.shape = shape
        self.layout = layout
        self.frost = frost
        self.clipsGlow = clipsGlow
        self.size = size
    }
}

private struct FrostLayer<S: InsettableShape>: View {
    let shape: S
    let frost: GlowFrost

    var body: some View {
        ZStack {
            if frost.usesMaterial {
                shape.fill(.ultraThinMaterial)
            }
            shape.fill(frost.tintColor.opacity(frost.tint))
            shape.strokeBorder(Color.white.opacity(frost.stroke), lineWidth: 1)
            InnerTopHighlight(shape: shape, width: frost.highlightWidth, opacity: frost.highlight)
        }
        // The light material washes the glow out to grey; Yoopa's glass is always dark.
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
    }
}

/// Recreates CSS `inset 0 1px 0 rgba(255,255,255,x)`: a thin crescent that follows the shape's top edge.
struct InnerTopHighlight<S: Shape>: View {
    let shape: S
    var width: CGFloat = 1
    var opacity: Double

    var body: some View {
        shape
            .fill(Color.white.opacity(opacity))
            .mask {
                ZStack {
                    shape.fill(.black)
                    shape.fill(.black).offset(y: width).blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Layouts copied from the HTML

extension GlowLayout {
    static let groupColors: [Color] = [.ypOrange, .ypPink, .ypTeal]
    static let duoColors: [Color] = [.ypPink, .ypTeal]

    /// Home map bubble for 3+ people (158×68 capsule).
    static func groupBubble(_ colors: [Color] = groupColors) -> GlowLayout {
        GlowLayout(designSize: CGSize(width: 158, height: 68), blobs: place(colors, [
            (-10, -10, 80), (50, 10, 70), (100, -10, 80)
        ], blur: 18))
    }

    /// Home map bubble for a duo (96×56 capsule).
    static func duoBubble(_ colors: [Color] = duoColors) -> GlowLayout {
        GlowLayout(designSize: CGSize(width: 96, height: 56), blobs: place(colors, [
            (-10, -6, 60), (50, 0, 60)
        ], blur: 14))
    }

    /// 44pt "Active now" row tile.
    static func rowTile(_ colors: [Color]) -> GlowLayout {
        let frames: [(CGFloat, CGFloat, CGFloat)] = colors.count >= 3
            ? [(-6, 4, 30), (20, -6, 30), (18, 20, 30)]
            : [(-6, 4, 32), (18, 10, 32)]
        return GlowLayout(designSize: CGSize(width: 44, height: 44), blobs: place(colors, frames, blur: 7))
    }

    /// 52pt Groups list tile. `variant` picks one of the two arrangements the HTML uses for each color count.
    static func groupTile(_ colors: [Color], variant: Int) -> GlowLayout {
        let frames: [(CGFloat, CGFloat, CGFloat)]
        switch (colors.count >= 3, variant % 2) {
        case (true, 0): frames = [(-6, 6, 36), (24, -8, 36), (20, 24, 36)]
        case (true, _): frames = [(-4, -4, 36), (22, 2, 34), (6, 26, 34)]
        case (false, 0): frames = [(-6, 4, 38), (22, 14, 38)]
        case (false, _): frames = [(-4, 14, 34), (22, 14, 34)]
        }
        return GlowLayout(designSize: CGSize(width: 52, height: 52), blobs: place(colors, frames, blur: 8))
    }

    /// 250pt Live hangout orb. Blobs bleed outside the circle.
    static func orb(_ colors: [Color] = groupColors) -> GlowLayout {
        let frames: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (-10, 20, 160, 40), (110, -10, 150, 40), (90, 110, 170, 42)
        ]
        let blobs = zip(colors, frames).map { color, frame in
            GlowBlob(color: color, x: frame.0, y: frame.1, diameter: frame.2, blur: frame.3)
        }
        return GlowLayout(designSize: CGSize(width: 250, height: 250), blobs: blobs)
    }

    /// 104pt profile avatar halo (also reused behind the permissions sidebar).
    static func halo(_ colors: [Color] = groupColors) -> GlowLayout {
        let frames: [(CGFloat, CGFloat, CGFloat)] = [(-8, 4, 70), (44, -8, 66), (38, 46, 70)]
        return GlowLayout(designSize: CGSize(width: 104, height: 104), blobs: place(colors, frames, blur: 18))
    }

    /// New group card (350pt wide in the design, about 158pt tall).
    static func newGroupCard(_ colors: [Color] = groupColors) -> GlowLayout {
        // Teal is `right: -40px` on a 350pt card, which is left = 350 + 40 - 170.
        let frames: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)] = [
            (-30, -20, 170, 40, 0.85), (120, 60, 170, 44, 0.8), (220, -30, 170, 44, 0.85)
        ]
        let blobs = zip(colors, frames).map { color, frame in
            GlowBlob(color: color, x: frame.0, y: frame.1, diameter: frame.2, blur: frame.3, opacity: frame.4)
        }
        return GlowLayout(designSize: CGSize(width: 350, height: 158), blobs: blobs)
    }

    private static func place(_ colors: [Color], _ frames: [(CGFloat, CGFloat, CGFloat)], blur: CGFloat) -> [GlowBlob] {
        zip(colors, frames).map { color, frame in
            GlowBlob(color: color, x: frame.0, y: frame.1, diameter: frame.2, blur: blur)
        }
    }
}

/// Stable per-hangout colors so a hangout looks the same on the map, in lists and on the Live screen.
struct GlowPalette {
    let colors: [Color]
    let variant: Int

    init(id: String, isDuo: Bool) {
        // String.hashValue changes every launch, so sum the scalars for a stable seed.
        let seed = id.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        variant = seed % 2
        if isDuo {
            colors = variant == 0 ? [.ypPink, .ypOrange] : [.ypOrange, .ypTeal]
        } else {
            colors = variant == 0 ? [.ypOrange, .ypPink, .ypTeal] : [.ypTeal, .ypOrange, .ypPink]
        }
    }
}

#Preview("GlassGlow") {
    VStack(spacing: 32) {
        GlassGlow(Capsule(), layout: .groupBubble(), frost: .bubble)
            .frame(width: 158, height: 68)
        GlassGlow(Capsule(), layout: .duoBubble(), frost: .bubble)
            .frame(width: 96, height: 56)
        HStack(spacing: 16) {
            GlassGlow(RoundedRectangle(cornerRadius: 16), layout: .groupTile(GlowLayout.groupColors, variant: 0))
                .frame(width: 52, height: 52)
            GlassGlow(RoundedRectangle(cornerRadius: 16), layout: .groupTile([.ypPink, .ypOrange], variant: 0))
                .frame(width: 52, height: 52)
        }
        GlassGlow(Circle(), layout: .orb(), frost: .orb, clipsGlow: false)
            .frame(width: 250, height: 250)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.ypBackground)
    .preferredColorScheme(.dark)
}
