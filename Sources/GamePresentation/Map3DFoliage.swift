import Foundation
import GameCore

// Decision 1285 (Metal phase 3B): the 3D map's trees move in the wind and
// turn with the seasons, both worked out by the GPU for the draws that are
// of trees (`map3dInstancedVertex` in `Map3DShaders.metal`): no mesh is
// rebuilt, no instance is changed, and nothing but the vegetation models
// (``Map3DTrackClearance/vegetationModelHeights``) moves or changes colour.
// Here are the numbers the shader is handed, and the same sums in Swift for
// the tests.

/// Decision 1285: where the year is for the trees' leaves, from the game's
/// own date (``GameDate``, the real calendar's): a number that runs evenly
/// from 1 January to the next, so a colour never changes at a step.
public struct Map3DSeason: Hashable, Sendable {
    /// Days since the year began, 0 at 00:00 on 1 January to just under
    /// 365 (every year as 2026, as the sun's path takes it,
    /// ``Map3DSunPath/realDayOfYear(gameDay:)``).
    public let yearDay: Double

    public init(yearDay: Double) {
        let wrapped = yearDay.truncatingRemainder(dividingBy: Self.yearDays)
        self.yearDay = wrapped < 0 ? wrapped + Self.yearDays : wrapped
    }

    /// The season at game second `second` (``GameTime/seconds``).
    public init(gameSecond second: Int64) {
        let perDay = GameTime.secondsPerDay
        var day = second / perDay
        if second % perDay < 0 { day -= 1 }
        let within = Double(second - day * perDay) / Double(perDay)
        self.init(yearDay: Double(Map3DSunPath.realDayOfYear(gameDay: day) - 1) + within)
    }

    public static let yearDays = 365.0

    /// A leaf colour of a time of year: the day it is at its fullest, the
    /// colour the crown turns toward (`0xRRGGBB`) and how far, 0 (the
    /// model's own colour) to 1.
    struct Key: Sendable {
        let day: Double
        let colour: UInt32
        let share: Float
    }

    /// The colours, drawn from the palette's own greens and warm tones so
    /// nothing new stands out on the map: a bud's light green, a summer
    /// leaf's green (for the trees whose model is their show colour), an
    /// autumn leaf's orange and red, and a bare crown's grey-brown.
    static let bud: UInt32 = 0xB5D06A
    static let freshGreen: UInt32 = 0x9CC46A
    static let summerGreen: UInt32 = 0x6FA05A
    static let autumnGold: UInt32 = 0xD9A53C
    static let autumnOrange: UInt32 = 0xD9903C
    static let autumnRed: UInt32 = 0xC8643C
    static let bare: UInt32 = 0x958B7C
    static let winterNeedle: UInt32 = 0x6F8F7A

    /// Each kind's year. The days are the Japan Meteorological Agency's
    /// 1991–2020 normals for Kyushu and Kansai, the maps these trees stand
    /// on: Somei-Yoshino cherry flowering 22 March (Fukuoka) and 27 March
    /// (Osaka), in full bloom 31 March and 4 April; ginkgo turning yellow
    /// 20 November (Fukuoka). The cherry and the ginkgo are modelled in
    /// their show colour (blossom, gold), which they keep for those weeks
    /// (share 0) and leave for green, autumn and bare wood the rest of the
    /// year. The others are modelled green, which is their summer.
    static func keys(_ kind: Map3DFoliage.Kind) -> [Key] {
        switch kind {
        case .broadleaf:
            [Key(day: 15, colour: bare, share: 0.55), Key(day: 60, colour: bare, share: 0.55),
             Key(day: 95, colour: bud, share: 0.45), Key(day: 135, colour: bud, share: 0),
             Key(day: 285, colour: autumnOrange, share: 0), Key(day: 325, colour: autumnOrange, share: 0.6),
             Key(day: 345, colour: autumnRed, share: 0.5)]
        case .sakura:
            [Key(day: 30, colour: bare, share: 0.7), Key(day: 70, colour: bare, share: 0.7),
             Key(day: 82, colour: bare, share: 0), Key(day: 97, colour: freshGreen, share: 0),
             Key(day: 115, colour: freshGreen, share: 0.8), Key(day: 160, colour: summerGreen, share: 0.85),
             Key(day: 285, colour: summerGreen, share: 0.85), Key(day: 320, colour: autumnRed, share: 0.75),
             Key(day: 350, colour: bare, share: 0.7)]
        case .ginkgo:
            [Key(day: 20, colour: bare, share: 0.6), Key(day: 75, colour: bare, share: 0.6),
             Key(day: 105, colour: freshGreen, share: 0.75), Key(day: 150, colour: summerGreen, share: 0.8),
             Key(day: 285, colour: summerGreen, share: 0.8), Key(day: 316, colour: autumnGold, share: 0),
             Key(day: 340, colour: autumnGold, share: 0), Key(day: 356, colour: bare, share: 0.6)]
        case .conifer:
            [Key(day: 20, colour: winterNeedle, share: 0.12), Key(day: 60, colour: winterNeedle, share: 0.12),
             Key(day: 100, colour: winterNeedle, share: 0), Key(day: 320, colour: winterNeedle, share: 0),
             Key(day: 355, colour: winterNeedle, share: 0.12)]
        case .shrub:
            [Key(day: 15, colour: bare, share: 0.25), Key(day: 60, colour: bare, share: 0.25),
             Key(day: 95, colour: bud, share: 0.3), Key(day: 135, colour: bud, share: 0),
             Key(day: 290, colour: autumnOrange, share: 0), Key(day: 330, colour: autumnOrange, share: 0.3),
             Key(day: 350, colour: bare, share: 0.25)]
        case .evergreen:
            []
        }
    }

    /// The colour `kind`'s crown turns toward now and how far, between
    /// the two days round now (the year closes on itself), eased at both;
    /// between a day that has a colour and one that has none (share 0),
    /// the colour is the first's all the way, only fading.
    public func leaf(_ kind: Map3DFoliage.Kind) -> (colour: SIMD3<Float>, share: Float) {
        let keys = Self.keys(kind)
        guard !keys.isEmpty else { return (SIMD3(1, 1, 1), 0) }
        let after = keys.firstIndex { $0.day > yearDay } ?? 0
        let next = keys[after], last = keys[(after + keys.count - 1) % keys.count]
        var span = next.day - last.day, into = yearDay - last.day
        if span <= 0 { span += Self.yearDays }
        if into < 0 { into += Self.yearDays }
        let x = Float(min(max(into / span, 0), 1)), t = x * x * (3 - 2 * x)
        let share = last.share + (next.share - last.share) * t
        let weights = (last.share * (1 - t), next.share * t)
        let total = weights.0 + weights.1
        let from = Map3DLighting.rgb(last.colour), to = Map3DLighting.rgb(next.colour)
        let colour = total > 1e-6 ? (from * weights.0 + to * weights.1) / total : from
        return (colour, share)
    }

    /// How strongly a map shows the seasons on the trees that are green all
    /// year where it is: Japan's in full, Taiwan's and Hong Kong's (few
    /// trees there lose their leaves) by half and less; none on a map
    /// under snow (`snow`), whose trees keep decision 833's snow all year.
    /// The cherry and the ginkgo keep to their year wherever they stand,
    /// but under snow.
    public static func strength(region: Map3DStreetRegion, snow: Bool, kind: Map3DFoliage.Kind) -> Float {
        guard !snow else { return 0 }
        if kind == .sakura || kind == .ginkgo { return 1 }
        switch region {
        case .japan: return 1
        case .hongKong: return 0.4
        default: return 0.5
        }
    }

    /// Stack-only version of ``tintRow(_:strength:)`` for zero-allocation
    /// per-frame table updates (decision 1295).
    public func tint(_ kind: Map3DFoliage.Kind, strength: Float) -> SIMD4<Float> {
        let leaf = leaf(kind)
        let share = min(max(leaf.share * strength, 0), 1)
        guard share > 0 else { return SIMD4(1, 1, 1, 0) }
        let brightness = max(Self.brightness(leaf.colour), 1e-3)
        let colour = leaf.colour / brightness
        return SIMD4(min(colour.x, Self.brightestChannel), min(colour.y, Self.brightestChannel), min(colour.z, Self.brightestChannel), share)
    }

    /// The four floats the shader reads for a draw of `kind` (its
    /// `leafTint`): the colour taken to a brightness of 1 (so a leaf turned
    /// by it keeps its own brightness and nothing turns brighter than it
    /// was), each channel at most ``brightestChannel``, and the share.
    public func tintRow(_ kind: Map3DFoliage.Kind, strength: Float) -> [Float] {
        let v = tint(kind, strength: strength)
        return [v.x, v.y, v.z, v.w]
    }

    public static let brightestChannel: Float = 1.8

    /// A colour's brightness as the shaders weigh it.
    static func brightness(_ colour: SIMD3<Float>) -> Float {
        colour.x * 0.2126 + colour.y * 0.7152 + colour.z * 0.0722
    }

    /// `colour` (a crown's vertex) turned by `row` as the shader turns it:
    /// toward the season's colour at the leaf's own brightness (dimmed
    /// where a channel would pass 1, what the screen shows), by the row's
    /// share times `leaf` (how much of a leaf the vertex is).
    static func turned(_ colour: SIMD3<Float>, by row: [Float], leaf: Float = 1) -> SIMD3<Float> {
        var target = SIMD3(row[0], row[1], row[2]) * brightness(colour)
        target /= max(1, target.max())
        return colour + (target - colour) * (row[3] * leaf)
    }
}

/// Decision 1285: the 3D map's vegetation as the GPU sways and tints it.
public enum Map3DFoliage {
    /// What a vegetation model is, for its year (``Map3DSeason/keys(_:)``)
    /// and how it moves in the wind.
    public enum Kind: Hashable, Sendable, CaseIterable {
        /// A broadleaf tree that turns in autumn: the street tree, the
        /// woods' broadleaf and the zelkova.
        case broadleaf
        /// A cherry, modelled in blossom.
        case sakura
        /// A ginkgo, modelled in its autumn gold.
        case ginkgo
        /// Pine, spruce, cypress.
        case conifer
        /// A bush or a hedge.
        case shrub
        /// Green (or in flower) all year: the palm, the flowering shrub.
        case evergreen

        /// How far its top moves beside a broadleaf's: a conifer is
        /// stiffer, a palm's fronds freer.
        var sway: Float {
            switch self {
            case .conifer: 0.7
            case .evergreen: 1.2
            default: 1
            }
        }
    }

    /// A vegetation model as the shader needs it.
    public struct Model: Hashable, Sendable {
        public let kind: Kind
        /// Its height as modelled, metres.
        public let height: Float
        /// The share of its height its crown starts at, for a model whose
        /// leaves are its own colours; ``leavesByInstance`` for one whose
        /// leaves take the instance's colour (the shader then tints those
        /// and nothing else).
        public let crownFrom: Float
    }

    public static let leavesByInstance: Float = 2

    /// Every vegetation model of ``Map3DModelCatalog/standard``
    /// (``Map3DTrackClearance/vegetationModelHeights``'s, with what each
    /// is), by its index in the pack.
    public static let models: [Int: Model] = {
        let catalog = Map3DModelCatalog.standard
        let heights = Map3DTrackClearance.vegetationModelHeights
        var kinds: [(name: String, kind: Kind, crownFrom: Float)] = [(Map3DProp.tree.modelName, .broadleaf, leavesByInstance)]
        kinds += Map3DSceneryProp.conifers.map { ($0.modelName, .conifer, leavesByInstance) }
        kinds += Map3DSceneryProp.bushClumps.map { ($0.modelName, .shrub, leavesByInstance) }
        for unit in Map3DNatureTrees.Unit.allCases {
            let (kind, crownFrom): (Kind, Float) = switch unit {
            case .sakura, .sakuraFar: (.sakura, 0.3)
            case .icho, .ichoFar: (.ginkgo, 0.25)
            case .broadleaf, .broadleafFar: (.broadleaf, 0.3)
            case .spruce, .spruceFar: (.conifer, 0.12)
            case .cypress, .cypressFar: (.conifer, 0.1)
            case .palm, .palmFar: (.evergreen, 0.7)
            case .shrubRound, .shrubRoundFar, .shrubBank, .shrubBankFar: (.shrub, 0)
            case .shrubFlower, .shrubFlowerFar: (.evergreen, 0)
            // Decision 1393: an evergreen fig; its lowest leaves at 38.6% of its height.
            case .banyan, .banyanFar: (.evergreen, 0.38)
            }
            kinds.append((unit.modelName, kind, crownFrom))
        }
        var models: [Int: Model] = [:]
        for entry in kinds {
            guard let index = catalog.index(of: entry.name), let height = heights[index] else { continue }
            models[index] = Model(kind: entry.kind, height: height, crownFrom: entry.crownFrom)
        }
        return models
    }()

    // MARK: The wind

    /// How far the top of a tree moves in a breeze, metres for each metre
    /// it is tall (an 8 m tree's top, 16 cm): a breeze, not a gale, and
    /// well inside a texel of the sun's shadow map (21 cm at its finest),
    /// so the crown never leaves the shadow drawn for the tree at rest
    /// (the shadow itself does not sway: the map is drawn again only when
    /// the sun, the camera or the scene has moved).
    public static let topPerMetre: Float = 0.02
    /// The leaves' own quicker tremble, as a share of the top's sway.
    public static let flutterShare: Float = 0.2
    /// The level way the wind blows, one metre long (toward the scene's
    /// +x and a little +z): the same over the whole map.
    public static let windWay: (x: Float, z: Float) = (0.8, 0.6)
    /// The sway's clock runs round every this many seconds, and each
    /// motion a whole number of times in it (``swayTurns``, ``gustTurns``,
    /// ``flutterTurns``), so nothing jumps when it starts again: a sway
    /// every 6.7 s, a gust over it every 3.5 s, the leaves every 1.2 s.
    public static let clockPeriod = 60.0
    public static let swayTurns: Float = 9
    public static let gustTurns: Float = 17
    public static let flutterTurns: Float = 50
    /// How much of the gust is laid over the sway.
    public static let gustShare: Float = 0.5
    /// How the phase runs over the ground, turns a metre across x and z:
    /// the trees of a wood lean one after another as a gust crosses it.
    public static let phaseRuns: (x: Float, z: Float) = (0.0137, 0.0091)

    /// The seconds the shader's sway runs on: `seconds` (any clock) within
    /// ``clockPeriod``, which a `Float` holds to a hundredth of a
    /// millisecond however long the map is open.
    public static func shaderSeconds(_ seconds: Double) -> Float {
        Float(seconds - (seconds / clockPeriod).rounded(.down) * clockPeriod)
    }

    /// Whether the wind blows on the screen: eased to stillness while the
    /// game is paused or Reduce Motion is on, and back, over
    /// ``settleSeconds``, so the trees neither freeze mid-sway nor start
    /// with a jerk: they come to rest upright.
    public struct Wind: Hashable, Sendable {
        /// 0 still to 1 blowing, in a straight line.
        public private(set) var share: Float

        public init(still: Bool = false) {
            share = still ? 0 : 1
        }

        public static let settleSeconds = 0.6

        public mutating func advance(still: Bool, elapsed: Double) {
            let step = Float(min(max(elapsed, 0), 1) / Self.settleSeconds)
            share = still ? max(0, share - step) : min(1, share + step)
        }

        /// As the shader takes it: eased at both ends.
        public var shown: Float { share * share * (3 - 2 * share) }
    }

    // MARK: What the shader reads

    /// Where the two rows of a draw of trees start among the uniforms'
    /// floats (`Map3DUniforms.foliage` and `leafTint` in
    /// `Map3DShaders.metal`), and how many floats they are.
    public static let uniformOffset = 148
    public static let uniformFloats = 8

    /// The eight floats for a draw of `model`: how far its top sways now,
    /// metres (0: still), the sway's seconds, its height and where its
    /// crown starts; then the season's tint (``Map3DSeason/tintRow(_:strength:)``).
    /// `wind` is ``Wind/shown`` times the day's wind (``Map3DRain/wind``).
    public static func rows(_ model: Model, wind: Float, seconds: Double, season: Map3DSeason, region: Map3DStreetRegion, snow: Bool) -> [Float] {
        [model.height * topPerMetre * model.kind.sway * max(wind, 0), shaderSeconds(seconds), model.height, model.crownFrom]
            + season.tintRow(model.kind, strength: Map3DSeason.strength(region: region, snow: snow, kind: model.kind))
    }

    /// This frame's rows for every vegetation model, by its index.
    public static func table(wind: Float, seconds: Double, season: Map3DSeason, region: Map3DStreetRegion, snow: Bool) -> [Int: [Float]] {
        var out: [Int: [Float]] = Dictionary(minimumCapacity: models.count)
        updateTable(&out, wind: wind, seconds: seconds, season: season, region: region, snow: snow)
        return out
    }

    private static func writeRow(
        _ row: inout [Float],
        sway: Float,
        time: Float,
        height: Float,
        crownFrom: Float,
        tint: SIMD4<Float>
    ) {
        if row.count == uniformFloats {
            row[0] = sway
            row[1] = time
            row[2] = height
            row[3] = crownFrom
            row[4] = tint.x
            row[5] = tint.y
            row[6] = tint.z
            row[7] = tint.w
        } else {
            row = [sway, time, height, crownFrom, tint.x, tint.y, tint.z, tint.w]
        }
    }

    /// Decision 1295: updates `table` in place with this frame's rows for
    /// every vegetation model, reusing each entry's `[Float]` storage so
    /// frames after warm-up do not reallocate the dictionary or row buffers.
    public static func updateTable(
        _ table: inout [Int: [Float]],
        wind: Float,
        seconds: Double,
        season: Map3DSeason,
        region: Map3DStreetRegion,
        snow: Bool
    ) {
        let clampedWind = max(wind, 0)
        let time = shaderSeconds(seconds)
        for (index, model) in models {
            let tint = season.tint(model.kind, strength: Map3DSeason.strength(region: region, snow: snow, kind: model.kind))
            let sway = model.height * topPerMetre * model.kind.sway * clampedWind
            writeRow(&table[index, default: []], sway: sway, time: time, height: model.height, crownFrom: model.crownFrom, tint: tint)
        }
    }

    /// The frame's `uniforms` for one draw: its last row the near trees'
    /// (`nearTree`, decision 1233) and its foliage rows `foliage`, each
    /// left as the frame has it (all 0: not a draw of trees) when `nil`.
    public static func uniforms(_ uniforms: [Float], nearTree: [Float]?, foliage: [Float]?) -> [Float] {
        var drawn: [Float] = []
        writeUniforms(into: &drawn, base: uniforms, nearTree: nearTree, foliage: foliage)
        return drawn
    }

    /// Decision 1295: writes the per-draw uniform floats into `drawn`,
    /// reusing its buffer capacity across vegetation model switches so the
    /// render loop avoids copying a fresh `[Float]` array on every switch.
    public static func writeUniforms(
        into drawn: inout [Float],
        base uniforms: [Float],
        nearTree: [Float]?,
        foliage: [Float]?
    ) {
        drawn.removeAll(keepingCapacity: true)
        drawn.append(contentsOf: uniforms)
        if let nearTree, nearTree.count == 4, drawn.count >= 4 {
            drawn.replaceSubrange(drawn.count - 4..<drawn.count, with: nearTree)
        }
        if let foliage, foliage.count == uniformFloats, drawn.count >= uniformOffset + uniformFloats {
            drawn.replaceSubrange(uniformOffset..<uniformOffset + uniformFloats, with: foliage)
        }
    }

    /// How far a vertex `height` metres up a tree (as modelled, times the
    /// instance's `scale`) whose foot stands at (`footX`, `footZ`) is
    /// moved across x and z, in metres, as the shader works it out from
    /// `row` (``rows(_:wind:seconds:season:region:snow:)``'s first four);
    /// `across` is the vertex's own place in the model (x, y), which sets
    /// its leaves' tremble apart from its neighbours'.
    static func sway(height: Float, across: (x: Float, y: Float) = (0, 0), footX: Float, footZ: Float, scale: Float = 1, row: [Float]) -> (x: Float, z: Float) {
        guard row[2] > 0, row[0] > 0 else { return (0, 0) }
        let up = min(max(height / row[2], 0), 1)
        let turn = 2 * Float.pi / Float(clockPeriod)
        let runs = footX * phaseRuns.x + footZ * phaseRuns.z
        let phase = (runs - runs.rounded(.down)) * 2 * Float.pi
        let t = row[1] * turn
        let lean = sinf(t * swayTurns + phase) + gustShare * sinf(t * gustTurns + phase * 1.6)
        let tremble = sinf(t * flutterTurns + phase * 3.1 + across.x * 2.3 + across.y * 1.9) * up * flutterShare
        let along = lean * up * up, reach = row[0] * scale
        return ((windWay.x * along - windWay.z * tremble) * reach, (windWay.z * along + windWay.x * tremble) * reach)
    }
}
