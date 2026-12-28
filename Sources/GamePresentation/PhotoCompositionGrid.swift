/// Decision 2333: the photo mode's composition lines, over the 3D map and
/// never in a picture: none, the thirds, or the thirds with a cross at the
/// centre. Geometry and figures only; Android's `PhotoCompositionGrid.kt`
/// has the same, and its tests read this file.
public enum PhotoCompositionGrid: String, CaseIterable, Hashable, Sendable {
    case off
    case thirds
    case thirdsAndCross

    /// What a tap on the button gives: each in turn, then none again.
    public var next: PhotoCompositionGrid {
        switch self {
        case .off: .thirds
        case .thirds: .thirdsAndCross
        case .thirdsAndCross: .off
        }
    }

    // MARK: - The lines

    /// A straight line, as shares of the picture's width and height from
    /// its upper left corner.
    public struct Line: Equatable, Sendable {
        public let x1: Double
        public let y1: Double
        public let x2: Double
        public let y2: Double

        public init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
            self.x1 = x1
            self.y1 = y1
            self.x2 = x2
            self.y2 = y2
        }
    }

    /// The upright thirds, then the level ones, from edge to edge.
    public static let thirdLines: [Line] = [
        Line(1.0 / 3, 0, 1.0 / 3, 1),
        Line(2.0 / 3, 0, 2.0 / 3, 1),
        Line(0, 1.0 / 3, 1, 1.0 / 3),
        Line(0, 2.0 / 3, 1, 2.0 / 3),
    ]

    /// How far the cross reaches from the centre, as a share of the
    /// picture's shorter side, so its arms are as long either way.
    public static let crossReach = 0.035

    /// The lines over a picture `width` by `height` (points or pixels:
    /// only their proportion counts); none where there is no picture.
    public func lines(width: Double, height: Double) -> [Line] {
        guard self != .off, width > 0, height > 0, width.isFinite, height.isFinite else { return [] }
        guard self == .thirdsAndCross else { return Self.thirdLines }
        let reach = Self.crossReach * min(width, height)
        let x = reach / width, y = reach / height
        return Self.thirdLines + [Line(0.5 - x, 0.5, 0.5 + x, 0.5), Line(0.5, 0.5 - y, 0.5, 0.5 + y)]
    }

    // MARK: - How they are drawn

    /// One pass over all the lines, as one path, so nothing doubles where
    /// they cross.
    public struct Stroke: Equatable, Sendable {
        /// `0xRRGGBB`, the same in the light and the dark appearance: it
        /// lies on the picture, not on a panel.
        public let rgb: Int
        public let opacity: Double
        /// In points (Android: dp).
        public let width: Double

        public init(rgb: Int, opacity: Double, width: Double) {
            self.rgb = rgb
            self.opacity = opacity
            self.width = width
        }
    }

    /// In the order drawn: a soft navy edge, then a white hairline. The one
    /// or the other stands out at 3:1 or more from any grey behind it, a
    /// bright sky's or a night's.
    public static let strokes: [Stroke] = [
        Stroke(rgb: 0x262C57, opacity: 0.2, width: 4.5),
        Stroke(rgb: 0x262C57, opacity: 0.45, width: 2.5),
        Stroke(rgb: 0xFFFFFF, opacity: 0.75, width: 1),
    ]

    // MARK: - Words

    /// The button's name.
    public static func name(in language: DisplayLanguage) -> String {
        language.text("Composition Grid", "構圖格線")
    }

    /// What the button does, for VoiceOver.
    public static func hint(in language: DisplayLanguage) -> String {
        language.text("Changes the lines that help you frame the picture. They are never in the photo.", "切換幫你構圖的線條。線條不會出現在照片裡。")
    }

    /// What is shown now.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .off: language.text("Off", "關閉")
        case .thirds: language.text("Thirds", "九宮格")
        case .thirdsAndCross: language.text("Thirds and Center Cross", "九宮格與中心十字")
        }
    }
}
