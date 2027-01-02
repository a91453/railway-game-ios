import GameCore

// Decision 2353: the postcard with the official-looking route map
// (`PostcardSchematic`, decision 2350) on it: which map the player asked
// for, which way round the card stands, and what of the drawing the app's
// canvas would otherwise have to work out. Android's
// `PostcardSchematicPoster.kt` has the same rules.

/// Which map the network postcard shows.
public enum PostcardMapStyle: String, CaseIterable, Sendable {
    /// The network as an official route map draws it.
    case schematic
    /// The lines where they really run, on the land and the sea.
    case geographic

    /// The setting's key on the device (`@AppStorage`).
    public static let key = "postcard.mapStyle"
    /// What a player who never chose sees.
    public static let standard = PostcardMapStyle.schematic

    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .schematic: language.text("Diagram", "路線圖")
        case .geographic: language.text("Map", "地理圖")
        }
    }

    /// What the choice between the two is called.
    public static func choiceTitle(in language: DisplayLanguage) -> String {
        language.text("Map style", "地圖樣式")
    }
}

/// The route map fitted to a postcard. Working it out takes a while on a
/// large network, so the app does it off the main actor and keeps it.
public struct PostcardSchematicPoster: Hashable, Sendable {
    /// Which way round the card stands: as the drawing itself asks
    /// (``PostcardSchematic/aspectShape``), whatever the land's shape.
    public let shape: NetworkPostcard.Shape
    public let drawing: PostcardSchematic

    /// The ground it is drawn on: warm paper, and the dark map's own ground.
    public static let lightPaperRGB = 0xFAF2E0
    public static let darkPaperRGB = 0x262C57
    /// A plain station's mark on a map of up to 40 stations, smaller than an
    /// interchange's; ``PostcardSchematic/Density`` has every map's.
    public static let plainDotRadius = 2.0
    public static let plainDotEdge = 0.9
    /// How far the edge round a line faint on the paper reaches past it:
    /// two of them side by side still leave no line under another's.
    public static let faintEdge = 0.4
    /// What is under a name: the paper, this opaque, this far inside the
    /// name's own frame, so no leader or dot beside it runs into its letters.
    public static let haloOpacity = 0.85
    public static let haloInset = 1.0

    public init(world: GameWorld) {
        self.init(input: PostcardSchematicInput(world: world), hasLegend: world.lines.count > 1)
    }

    public init(input: PostcardSchematicInput, hasLegend: Bool) {
        // The wide card is always asked first. The drawing's own shape can
        // change with the room it is given, so asking either card by turns
        // could leave a squarish network small on a tall one.
        let wide = PostcardSchematic(input: input, size: Self.mapSize(.wide, hasLegend: hasLegend))
        shape = wide.aspectShape
        drawing = shape == .wide ? wide : PostcardSchematic(input: input, size: Self.mapSize(.tall, hasLegend: hasLegend))
    }

    /// Whether there is nothing on it: no station but depots.
    public var isEmpty: Bool { drawing.dots.isEmpty }

    /// The map's size on a card of `shape`: the figures under or beside it
    /// keep their place whether there are any or not.
    static func mapSize(_ shape: NetworkPostcard.Shape, hasLegend: Bool) -> ScreenSize {
        let map = PostcardLayout.schematicParts(shape: shape, legend: hasLegend ? 1 : 0, figures: 0).map
        return ScreenSize(width: map.width, height: map.height)
    }

    /// Whether a line of colour `rgb` needs an edge in ink on the paper:
    /// under 3 : 1 against it (WCAG 1.4.11), as
    /// ``LineBadge/needsLightMapContrastCasing(rgb:)`` asks on the map.
    public static func needsEdge(rgb: Int, onDarkPaper isDark: Bool) -> Bool {
        LineBadge.contrastRatio(rgb, isDark ? darkPaperRGB : lightPaperRGB) < 3
    }

    /// What the map says instead, with no station to draw.
    public static func emptyNote(in language: DisplayLanguage) -> String {
        language.text("Build a station and it appears here.", "蓋好車站，就會畫在這裡。")
    }
}

extension PostcardLayout {
    /// The parts of a card with the route map: a tall one's map is always as
    /// wide as it may be, for the names beside its lines.
    static func schematicParts(shape: NetworkPostcard.Shape, legend: Int, figures: Int) -> Parts {
        parts(shape: shape, aspect: 1, legend: legend, figures: figures)
    }

    /// The parts of `postcard`'s card with `style`'s map. `schematic` is the
    /// route map's own shape, `nil` until it is worked out: the network's
    /// shape on the land stands in for it.
    public static func parts(of postcard: NetworkPostcard, style: PostcardMapStyle, schematic: NetworkPostcard.Shape?) -> Parts {
        switch style {
        case .geographic: parts(of: postcard)
        case .schematic:
            schematicParts(shape: schematic ?? postcard.shape, legend: postcard.legend.count, figures: postcard.figures.count)
        }
    }
}

extension PostcardSchematic.Label {
    /// How far the plate is turned about its middle, in degrees clockwise on
    /// the screen (whose y runs down): a slanted name climbs to the right.
    public var clockwiseDegrees: Double { -Double(angle) }
}

extension PostcardSchematic.Stroke {
    /// One step of the way a pen takes along the stroke.
    public enum Step: Hashable, Sendable {
        case line(to: ScreenPoint)
        /// Round a corner: a cubic curve and its two control points.
        case curve(ScreenPoint, ScreenPoint, to: ScreenPoint)
    }

    /// The stroke with its corners rounded; empty with fewer than two
    /// points. A closed one ends where it starts.
    public var outline: (start: ScreenPoint, steps: [Step]) {
        guard points.count > 1 else { return (points.first ?? ScreenPoint(x: 0, y: 0), []) }
        let turns = points.indices.map(turn(at:))
        var steps: [Step] = []
        func round(_ turn: Turn) {
            steps.append(.line(to: turn.entry))
            if turn.entry != turn.exit { steps.append(.curve(turn.control, turn.otherControl, to: turn.exit)) }
        }
        turns.dropFirst().forEach(round)
        if isClosed { round(turns[0]) }
        return (turns[0].exit, steps)
    }

    private struct Turn {
        var entry: ScreenPoint, control: ScreenPoint, otherControl: ScreenPoint, exit: ScreenPoint
    }

    /// Where the arc at a corner leaves the leg before it and joins the one
    /// after. It takes at most half of either leg, which the radius alone
    /// does not promise: a sharp corner's arc starts further off than its
    /// radius.
    private func turn(at index: Int) -> Turn {
        let corner = points[index], count = points.count
        let square = Turn(entry: corner, control: corner, otherControl: corner, exit: corner)
        guard cornerRadii[index] > 0, isClosed || (index > 0 && index < count - 1) else { return square }
        let before = points[(index + count - 1) % count], after = points[(index + 1) % count]
        let inX = corner.x - before.x, inY = corner.y - before.y, outX = after.x - corner.x, outY = after.y - corner.y
        let inLength = (inX * inX + inY * inY).squareRoot(), outLength = (outX * outX + outY * outY).squareRoot()
        guard inLength > 0, outLength > 0 else { return square }
        let ux = inX / inLength, uy = inY / inLength, vx = outX / outLength, vy = outY / outLength
        let cosine = ux * vx + uy * vy
        // Straight on, or straight back: nothing to round.
        guard cosine < 1 - 1e-9, cosine > -1 + 1e-9 else { return square }
        // The tangent of half the turn, and of a quarter of it.
        let half = ((1 - cosine) / (1 + cosine)).squareRoot()
        let quarter = ((1 + half * half).squareRoot() - 1) / half
        let reach = min(cornerRadii[index] * half, min(inLength, outLength) / 2)
        // The usual cubic for an arc: 4/3 of that tangent times the radius.
        let handle = 4.0 / 3.0 * quarter * (reach / half)
        let entry = ScreenPoint(x: corner.x - ux * reach, y: corner.y - uy * reach)
        let exit = ScreenPoint(x: corner.x + vx * reach, y: corner.y + vy * reach)
        return Turn(
            entry: entry, control: ScreenPoint(x: entry.x + ux * handle, y: entry.y + uy * handle),
            otherControl: ScreenPoint(x: exit.x - vx * handle, y: exit.y - vy * handle), exit: exit
        )
    }
}
