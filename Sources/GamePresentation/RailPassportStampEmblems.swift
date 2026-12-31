/// Decision 2329: the emblem in the middle of a city's stamp
/// (``RailPassportStampCatalogue``), the thing its `rewardText` names, drawn
/// from paths alone. Android's `RailPassportStampEmblems.kt` has the same
/// table character by character, and its tests read this file: change both.
public struct RailPassportStampEmblem: Hashable, Sendable, Identifiable {
    /// The stamp's own ID.
    public let id: String
    /// What it shows, in a few words.
    public let label: RailPassportText
    /// From the back to the front.
    public let layers: [Layer]

    /// A colour of the theme: the frame's ink, or the emblem's one accent.
    public enum Tone: String, Hashable, Sendable, CaseIterable {
        case primary
        /// Too pale for a light card by itself: a fill in it has an edge in the ink.
        case goldFill
        /// Gold for a line, which darkens on a light card.
        case goldLine
        case red, green, teal, orange
    }

    public struct Layer: Hashable, Sendable {
        public let tone: Tone
        /// The line's width, as a share of the emblem's side; `nil` for a fill.
        public let width: Double?
        public let path: String
        public let commands: [Command]

        static func fill(_ tone: Tone, _ path: String) -> Layer { .init(tone: tone, width: nil, path: path) }
        static func stroke(_ tone: Tone, _ width: Double, _ path: String) -> Layer { .init(tone: tone, width: width, path: path) }

        private init(tone: Tone, width: Double?, path: String) {
            self.tone = tone
            self.width = width
            self.path = path
            commands = RailPassportStampEmblem.commands(path) ?? []
        }
    }

    // MARK: - Paths

    public struct Point: Hashable, Sendable {
        public let x, y: Double
    }

    /// A step of a path in the unit square, y downwards. Degrees are 0 to
    /// the right and grow clockwise on the screen.
    public enum Command: Hashable, Sendable {
        case move(Point)
        case line(Point)
        case quad(Point, to: Point)
        case cubic(Point, Point, to: Point)
        case close
        /// Always a stretch of its own, not joined to what is before it.
        case arc(Point, radius: Double, start: Double, end: Double)
        /// `O` and `E`: a whole ellipse, turned about its middle.
        case oval(Point, radiusX: Double, radiusY: Double, degrees: Double)
    }

    /// `M x y`, `L x y`, `Q cx cy x y`, `C c1x c1y c2x c2y x y`, `Z`,
    /// `A cx cy r start end`, `O cx cy r` and `E cx cy rx ry degrees`, each
    /// with its letter; `nil` for anything else, and for a line from nowhere.
    static func commands(_ path: String) -> [Command]? {
        var found: [Command] = []
        var hasPoint = false
        var words = path.split(separator: " ", omittingEmptySubsequences: false)[...]
        while let word = words.popFirst() {
            guard let letter = word.first, let count = ["M": 2, "L": 2, "Q": 4, "C": 6, "Z": 0, "A": 5, "O": 3, "E": 5][letter] else { return nil }
            var numbers: [Double] = []
            if count > 0 {
                guard words.count >= count - 1 else { return nil }
                for text in [word.dropFirst()] + words.prefix(count - 1) {
                    guard text.allSatisfy({ "-.0123456789".contains($0) }), let number = Double(text) else { return nil }
                    numbers.append(number)
                }
                words = words.dropFirst(count - 1)
            } else if word.count > 1 {
                return nil
            }
            if "LQCZ".contains(letter), !hasPoint { return nil }
            hasPoint = "MLQCA".contains(letter)
            func point(_ index: Int) -> Point { Point(x: numbers[index], y: numbers[index + 1]) }
            switch letter {
            case "M": found.append(.move(point(0)))
            case "L": found.append(.line(point(0)))
            case "Q": found.append(.quad(point(0), to: point(2)))
            case "C": found.append(.cubic(point(0), point(2), to: point(4)))
            case "A": found.append(.arc(point(0), radius: numbers[2], start: numbers[3], end: numbers[4]))
            case "O": found.append(.oval(point(0), radiusX: numbers[2], radiusY: numbers[2], degrees: 0))
            case "E": found.append(.oval(point(0), radiusX: numbers[2], radiusY: numbers[3], degrees: numbers[4]))
            default: found.append(.close)
            }
        }
        return found
    }

    // MARK: - In a stamp

    /// One fill or line to draw.
    public struct Mark: Hashable, Sendable {
        public let tone: Tone
        /// As a share of the emblem's side, with round ends and corners; `nil` for a fill.
        public let width: Double?
        public let isDashed: Bool
        public let commands: [Command]
    }

    /// The edge of a fill in ``Tone/goldFill``.
    static let goldEdge = 0.02
    static let lockedWidth = 0.04
    /// A dash and the gap after it, each.
    public static let lockedDash = 0.06
    public static let lockedOpacity = 0.35

    /// What to draw, from the back to the front: its layers in colour, or
    /// for a locked stamp their outlines, all in its one ink.
    public func marks(isUnlocked: Bool) -> [Mark] {
        guard isUnlocked else {
            return layers.map { Mark(tone: .primary, width: Self.lockedWidth, isDashed: true, commands: $0.commands) }
        }
        return layers.flatMap { layer in
            let mark = Mark(tone: layer.tone, width: layer.width, isDashed: false, commands: layer.commands)
            guard layer.tone == .goldFill, layer.width == nil else { return [mark] }
            return [mark, Mark(tone: .primary, width: Self.goldEdge, isDashed: false, commands: layer.commands)]
        }
    }

    /// Its square in a stamp `side` wide: in the middle, or lower in the gate, under the lintel.
    public static func square(inStamp side: Double, frame: StationPassportFrame) -> (x: Double, y: Double, side: Double) {
        let corner = side * (1 - 0.56) / 2
        return (corner, corner + (frame == .vermilionTorii ? side * 0.10 : 0), side * 0.56)
    }
}

public enum RailPassportStampEmblems {
    public static func emblem(stampID: String) -> RailPassportStampEmblem? { byID[stampID] }

    private static let byID = Dictionary(emblems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    /// In the stamps' order.
    public static let emblems: [RailPassportStampEmblem] = [
        .init(id: "tw:city:north", label: .init("Gold River Line", "河口金線", "河口の金の線"), layers: [
            .stroke(.primary, 0.07, "M0.08 0.58 L0.28 0.36 L0.42 0.50 L0.60 0.28 L0.92 0.58"),
            .stroke(.primary, 0.05, "M0.06 0.70 L0.94 0.70"),
            .stroke(.goldLine, 0.1, "M0.50 0.96 C0.30 0.86 0.70 0.80 0.50 0.70"),
        ]),
        .init(id: "tw:city:central", label: .init("Rice Ear Border", "稻穗花邊", "稲穂の縁飾り"), layers: [
            .stroke(.primary, 0.06, "M0.30 0.92 Q0.42 0.55 0.70 0.18"),
            .fill(.goldFill, "E0.34 0.64 0.075 0.04 -55 E0.42 0.48 0.075 0.04 -55 E0.52 0.34 0.075 0.04 -55 E0.50 0.70 0.075 0.04 -55 E0.58 0.54 0.075 0.04 -55 E0.66 0.40 0.075 0.04 -55"),
            .stroke(.primary, 0.05, "M0.10 0.86 Q0.30 0.80 0.50 0.86 Q0.70 0.92 0.90 0.86"),
        ]),
        .init(id: "tw:city:south", label: .init("Flame-Tree Sprig", "鳳凰花枝", "鳳凰木の花"), layers: [
            .fill(.red, "O0.500 0.270 0.10 O0.643 0.374 0.10 O0.588 0.541 0.10 O0.412 0.541 0.10 O0.357 0.374 0.10"),
            .fill(.primary, "O0.50 0.42 0.05"),
            .stroke(.primary, 0.05, "M0.50 0.52 Q0.46 0.66 0.56 0.74"),
            .stroke(.primary, 0.06, "M0.08 0.84 Q0.22 0.76 0.36 0.84 Q0.50 0.92 0.64 0.84 Q0.78 0.76 0.92 0.84"),
        ]),
        .init(id: "tw:city:east", label: .init("Breaking Wave", "浪花一道", "波しぶき"), layers: [
            .stroke(.primary, 0.07, "M0.08 0.30 L0.34 0.62 L0.50 0.48 L0.66 0.62 L0.92 0.30"),
            .stroke(.teal, 0.08, "M0.08 0.84 Q0.30 0.70 0.52 0.84 Q0.62 0.90 0.70 0.80 Q0.76 0.70 0.66 0.66"),
        ]),
        .init(id: "jp-kansai:city:osaka", label: .init("River Lights", "河面燈影", "川面の灯り"), layers: [
            .fill(.primary, "M0.42 0.36 L0.58 0.36 L0.50 0.24 Z M0.36 0.46 L0.64 0.46 L0.60 0.36 L0.40 0.36 Z M0.30 0.56 L0.70 0.56 L0.64 0.46 L0.36 0.46 Z M0.34 0.56 L0.66 0.56 L0.66 0.66 L0.34 0.66 Z"),
            .stroke(.primary, 0.05, "M0.06 0.76 L0.94 0.76"),
            .stroke(.goldLine, 0.05, "M0.18 0.82 L0.18 0.90 M0.34 0.82 L0.34 0.92 M0.50 0.82 L0.50 0.90 M0.66 0.82 L0.66 0.92 M0.82 0.82 L0.82 0.90"),
        ]),
        .init(id: "jp-kansai:city:kyoto", label: .init("Red Maple Leaf", "紅楓一片", "紅葉ひとひら"), layers: [
            .fill(.red, "M0.50 0.20 L0.56 0.38 L0.74 0.30 L0.66 0.48 L0.84 0.54 L0.64 0.60 L0.68 0.74 L0.52 0.66 L0.50 0.80 L0.48 0.66 L0.32 0.74 L0.36 0.60 L0.16 0.54 L0.34 0.48 L0.26 0.30 L0.44 0.38 Z"),
            .stroke(.primary, 0.05, "M0.50 0.80 L0.50 0.92"),
        ]),
        .init(id: "jp-kansai:city:kobe", label: .init("Little Anchor", "港口小錨", "港の小さな錨"), layers: [
            .fill(.goldFill, "O0.50 0.22 0.07 M0.22 0.62 L0.14 0.72 L0.28 0.70 Z M0.78 0.62 L0.86 0.72 L0.72 0.70 Z"),
            .stroke(.primary, 0.07, "O0.50 0.22 0.07 M0.50 0.29 L0.50 0.84 M0.34 0.38 L0.66 0.38 M0.22 0.62 Q0.26 0.84 0.50 0.84 Q0.74 0.84 0.78 0.62"),
        ]),
        .init(id: "jp-kyushu:city:fukuoka", label: .init("Paper Lantern", "紙燈籠", "紙の提灯"), layers: [
            .fill(.red, "E0.50 0.52 0.20 0.24 0"),
            .stroke(.primary, 0.04, "M0.32 0.42 Q0.50 0.46 0.68 0.42 M0.30 0.52 Q0.50 0.56 0.70 0.52 M0.32 0.62 Q0.50 0.66 0.68 0.62 M0.50 0.10 L0.50 0.24"),
            .fill(.primary, "M0.40 0.24 L0.60 0.24 L0.60 0.30 L0.40 0.30 Z M0.40 0.74 L0.60 0.74 L0.60 0.80 L0.40 0.80 Z"),
            .stroke(.primary, 0.05, "M0.08 0.90 Q0.30 0.84 0.50 0.90 Q0.70 0.96 0.92 0.90"),
        ]),
        .init(id: "jp-kyushu:city:nagasaki", label: .init("Twin-Arch Bridge", "雙拱石橋", "二連アーチ石橋"), layers: [
            .stroke(.primary, 0.07, "M0.08 0.44 L0.92 0.44 A0.32 0.62 0.16 180 360 A0.68 0.62 0.16 180 360"),
            .stroke(.primary, 0.05, "M0.08 0.44 L0.08 0.62 L0.16 0.62 M0.48 0.62 L0.52 0.62 M0.84 0.62 L0.92 0.62 L0.92 0.44"),
            .stroke(.teal, 0.04, "A0.32 0.62 0.16 0 180 A0.68 0.62 0.16 0 180"),
        ]),
        .init(id: "jp-kyushu:city:kagoshima", label: .init("Volcano Smoke", "火山噴煙", "噴煙ひとすじ"), layers: [
            .fill(.primary, "M0.12 0.86 L0.40 0.46 L0.60 0.46 L0.88 0.86 Z"),
            .stroke(.primary, 0.05, "M0.06 0.92 L0.94 0.92"),
            .stroke(.orange, 0.08, "M0.50 0.44 C0.40 0.34 0.62 0.28 0.52 0.18 C0.46 0.12 0.58 0.08 0.64 0.10"),
        ]),
        .init(id: "jp-kyushu:city:beppu-oita", label: .init("Three Steam Plumes", "三道湯煙", "湯けむり三本"), layers: [
            .stroke(.primary, 0.07, "E0.50 0.76 0.30 0.10 0"),
            .stroke(.red, 0.07, "M0.32 0.60 C0.24 0.50 0.40 0.42 0.32 0.30 M0.50 0.58 C0.42 0.46 0.58 0.38 0.50 0.24 M0.68 0.60 C0.60 0.50 0.76 0.42 0.68 0.30"),
        ]),
        .init(id: "jp-kyushu:city:kumamoto", label: .init("Curved Stone Wall", "弧形石垣", "反りの石垣"), layers: [
            .fill(.primary, "M0.12 0.90 Q0.34 0.84 0.38 0.40 L0.62 0.40 Q0.66 0.84 0.88 0.90 Z"),
            .stroke(.goldFill, 0.03, "M0.24 0.80 L0.76 0.80 M0.32 0.68 L0.68 0.68 M0.36 0.56 L0.64 0.56"),
            .fill(.primary, "M0.40 0.40 L0.60 0.40 L0.56 0.30 L0.44 0.30 Z"),
        ]),
        .init(id: "hk:city:island-kowloon", label: .init("Red Sail", "一面紅帆", "赤い帆"), layers: [
            .fill(.red, "M0.30 0.18 Q0.66 0.20 0.78 0.30 L0.70 0.78 L0.30 0.78 Z"),
            .stroke(.primary, 0.04, "M0.30 0.32 L0.76 0.36 M0.30 0.46 L0.74 0.50 M0.30 0.60 L0.72 0.64"),
            .stroke(.primary, 0.06, "M0.30 0.12 L0.30 0.84"),
            .fill(.primary, "M0.14 0.84 L0.86 0.84 L0.78 0.92 L0.22 0.92 Z"),
        ]),
        .init(id: "hk:city:nt-lantau", label: .init("Lotus Flower", "一朵蓮花", "蓮の花"), layers: [
            .fill(.red, "M0.50 0.20 Q0.62 0.44 0.50 0.70 Q0.38 0.44 0.50 0.20 Z M0.50 0.70 Q0.22 0.62 0.20 0.36 Q0.42 0.42 0.50 0.70 Z M0.50 0.70 Q0.58 0.42 0.80 0.36 Q0.78 0.62 0.50 0.70 Z"),
            .stroke(.primary, 0.05, "M0.12 0.80 Q0.50 0.70 0.88 0.80 M0.08 0.88 L0.92 0.88"),
        ]),
        .init(id: "fi-rovaniemi:city:rovaniemi", label: .init("Aurora Band", "北極光帶", "オーロラの帯"), layers: [
            .stroke(.green, 0.08, "M0.12 0.40 Q0.30 0.22 0.50 0.36 Q0.70 0.50 0.88 0.30"),
            .stroke(.green, 0.05, "M0.16 0.54 Q0.34 0.38 0.52 0.50 Q0.70 0.62 0.84 0.46"),
            .fill(.primary, "M0.30 0.86 L0.38 0.66 L0.46 0.86 Z M0.54 0.86 L0.64 0.60 L0.74 0.86 Z"),
            .stroke(.primary, 0.03, "M0.10 0.90 L0.90 0.90"),
        ]),
    ]
}
