import Foundation
import GameCore

// Decision 2582 (H3): 12-month seasonal farmland recolouring for Taiwan,
// Kyushu & Yamaguchi, and Kansai. Pure vertex-colour post-pass (0 new
// triangles, 0 new textures, 0 new map-pack data): after the ground and
// base-map cover meshes are built, farmland vertices and their
// `Map3DPalette.groundMixes` blend corners are softly recoloured (55:45 with
// `Map3DPalette.farm` #E2EBCF) using a 64 m world-grid deterministic hash
// across four tones per crop stage, switching on half-month boundaries.
//
// Each region uses its own real-world rice calendar:
// - Taiwan: North / Lanyang / Central-South / East Rift sub-zones with
//   two-crop (and Lanyang single-crop) schedules and winter green-manure
//   flower bloom (~1/4 of fallow cells in #E8E3A4).
// - Kyushu & Yamaguchi: later transplanting (mid-June water mirror,
//   July–September growing green, October golden harvest, November–May fallow).
// - Kansai: mid-May water mirror, June–August growing green, September golden
//   harvest, October–April fallow.
// - Hong Kong, Rovaniemi, and non-anchored generated maps: untouched,
//   byte-for-byte identical.
//
// Colours come exclusively from `Map3DFarmlandShadingSpec` (decision 1498)
// blended with `Map3DPalette.farm`, introducing zero loose hex literals for
// decision 891's palette guard.

/// Decision 2582 (H3): seasonal farmland vertex-colouring rules and post-pass.
extension Map3DFieldSeason {
    /// Regions whose 3D farmland changes colour with the agricultural calendar.
    /// Hong Kong and Rovaniemi (<0.5% farmland) return `nil` and stay untouched.
    public enum Region: String, CaseIterable, Hashable, Sendable {
        case taiwan
        case kyushu
        case kansai
    }

    /// Taiwan's four agricultural phenology sub-zones for 12-month paddy colour.
    public enum TaiwanSubZone: String, CaseIterable, Hashable, Sendable {
        /// Taipei / Taoyuan / Hsinchu / Miaoli: two-crop plain, transplanting
        /// slightly later than the central/south plain.
        case north
        /// Yilan's Lanyang plain: single rice crop, autumn–winter stored water.
        case lanyang
        /// Taichung / Changhua / Yunlin / Chiayi / Tainan / Kaohsiung / Pingtung:
        /// early two-crop western plain with winter fallow flower fields.
        case centralSouth
        /// Hualien / Taitung (East Rift Valley): two-crop valley terraces with
        /// winter green-manure flowers and slightly earlier autumn harvest.
        case eastRift

        /// Classifies a Taiwan WGS-84 coordinate into its paddy phenology sub-zone.
        public static func classify(latitude: Double, longitude: Double) -> TaiwanSubZone {
            let spec = Map3DFarmlandShadingSpec.self
            if spec.lanyangLatitude.contains(latitude), spec.lanyangLongitude.contains(longitude) {
                return .lanyang
            }
            if latitude < eastRiftMaxLatitude, longitude >= eastRiftMinLongitude {
                return .eastRift
            }
            if latitude >= northMinLatitude {
                return .north
            }
            return .centralSouth
        }

        public static let northMinLatitude = 24.55
        public static let eastRiftMaxLatitude = 24.55
        public static let eastRiftMinLongitude = 121.10
    }

    /// A half-month slot of the calendar year (`0...23`): days 1–14 are the
    /// first half (`secondHalf == false`), days 15–31 the second half
    /// (`secondHalf == true`), so mid-month transplanting ("5 月中", "6 月中")
    /// begins cleanly on the 15th.
    public struct HalfMonth: Hashable, Sendable {
        /// Calendar month, `1...12`.
        public let month: Int
        /// `false` for days 1–14, `true` for days 15–31.
        public let secondHalf: Bool

        /// Zero-based half-month index, `0...23`.
        public var index: Int { (month - 1) * 2 + (secondHalf ? 1 : 0) }

        public init(month: Int, secondHalf: Bool) {
            self.month = min(max(month, 1), 12)
            self.secondHalf = secondHalf
        }

        public init(month: Int, dayOfMonth: Int) {
            let day = min(max(dayOfMonth, 1), 31)
            self.init(month: month, secondHalf: day >= 15)
        }

        public init(gameSecond second: Int64) {
            let date = GameDate(day: GameDate.floorDivide(second, GameTime.secondsPerDay))
            self.init(month: date.month, dayOfMonth: date.dayOfMonth)
        }

        public init(world: GameWorld) {
            self.init(gameSecond: world.clock.now.seconds)
        }
    }

    /// Active seasonal farmland signature of a scene, used by `Map3DSceneKey`
    /// and `Map3DWeeklyRebuild.keepsFields(from:to:)` so ground meshes rebuild
    /// only when farmland colours actually change.
    public enum Signature: Hashable, Sendable {
        case taiwan(
            north: TaiwanFarmlandSeasonStage,
            lanyang: TaiwanFarmlandSeasonStage,
            centralSouth: TaiwanFarmlandSeasonStage,
            eastRift: TaiwanFarmlandSeasonStage
        )
        case kyushu(TaiwanFarmlandSeasonStage)
        case kansai(TaiwanFarmlandSeasonStage)
    }

    // MARK: - Constants

    /// Blend ratio between Decision 1498's raw crop stage tones (55%) and the
    /// existing soft farmland ground colour `Map3DPalette.farm` #E2EBCF (45%).
    public static let stageWeight = 55
    public static let baseWeight = 45

    /// Deterministic salt for the 64 m world-grid 4-tone cell hash.
    public static let hashSalt: Int32 = 2_582

    /// Expected soft rapeseed-flower colour in Taiwan winter fallow:
    /// `Map3DFarmlandShadingSpec.flowerTones[0]` (236, 220, 128) blended 55:45
    /// with `Map3DPalette.farm` (226, 235, 207) = (232, 227, 164) = `#E8E3A4`.
    public static let taiwanWinterFlowerColor: UInt32 = blended(Map3DFarmlandShadingSpec.flowerTones[0]).packed

    // MARK: - Region & signature lookup

    /// Which farmland-calendar region `anchor` belongs to; `nil` for Hong Kong
    /// and northern/Finnish maps (Rovaniemi) where farmland stays untouched.
    public static func region(anchor: GeoAnchor) -> Region? {
        let look = Map3DRegionLook(anchor: anchor)
        switch look.streets {
        case .taiwan:
            return look.snow ? nil : .taiwan
        case .japan:
            return Map3DTrafficArea.isKyushu(anchor, region: .japan) ? .kyushu : .kansai
        case .hongKong, .finland:
            return nil
        }
    }

    /// Which farmland-calendar region `world` belongs to; `nil` for generated
    /// maps without an anchor, Hong Kong, and northern maps (Rovaniemi).
    public static func region(of world: GameWorld) -> Region? {
        world.geoAnchor.flatMap(region(anchor:))
    }

    /// Active seasonal farmland signature for `region` at `halfMonth`.
    public static func signature(region: Region, halfMonth: HalfMonth) -> Signature {
        switch region {
        case .taiwan:
            return .taiwan(
                north: taiwanStage(subZone: .north, halfMonth: halfMonth),
                lanyang: taiwanStage(subZone: .lanyang, halfMonth: halfMonth),
                centralSouth: taiwanStage(subZone: .centralSouth, halfMonth: halfMonth),
                eastRift: taiwanStage(subZone: .eastRift, halfMonth: halfMonth)
            )
        case .kyushu:
            return .kyushu(kyushuStage(halfMonth: halfMonth))
        case .kansai:
            return .kansai(kansaiStage(halfMonth: halfMonth))
        }
    }

    /// Active seasonal farmland signature of `world`, or `nil` when seasonal
    /// farmland recolouring does not apply (Hong Kong, Rovaniemi, generated maps).
    public static func signature(of world: GameWorld) -> Signature? {
        guard let region = region(of: world) else { return nil }
        return signature(region: region, halfMonth: HalfMonth(world: world))
    }

    // MARK: - Half-month regional rice calendars (24 slots: 1上, 1下, ..., 12上, 12下)

    /// Northern Taiwan (Taipei / Taoyuan / Hsinchu / Miaoli): two-crop paddy.
    /// June golden harvest, August flooded water mirror, winter fallow + 1/4 flowers.
    public static let taiwanNorthCalendar: [TaiwanFarmlandSeasonStage] = [
        // Jan               Feb                 Mar                 Apr
        .tilledFallow, .tilledFallow, .tilledFallow, .floodedTransplant, .floodedTransplant, .floodedTransplant, .growingGreen, .growingGreen,
        // May               Jun                 Jul                 Aug
        .growingGreen, .growingGreen, .goldenHarvest, .goldenHarvest, .goldenHarvest, .tilledFallow, .floodedTransplant, .floodedTransplant,
        // Sep               Oct                 Nov                 Dec
        .growingGreen, .growingGreen, .growingGreen, .growingGreen, .goldenHarvest, .goldenHarvest, .tilledFallow, .tilledFallow,
    ]

    /// Yilan Lanyang Plain: single crop (June–July harvest) + Aug–Jan stored water mirror.
    public static let taiwanLanyangCalendar: [TaiwanFarmlandSeasonStage] = [
        // Jan               Feb                 Mar                 Apr
        .storedWaterFallow, .storedWaterFallow, .floodedTransplant, .floodedTransplant, .floodedTransplant, .floodedTransplant, .growingGreen, .growingGreen,
        // May               Jun                 Jul                 Aug
        .growingGreen, .growingGreen, .growingGreen, .goldenHarvest, .goldenHarvest, .goldenHarvest, .storedWaterFallow, .storedWaterFallow,
        // Sep               Oct                 Nov                 Dec
        .storedWaterFallow, .storedWaterFallow, .storedWaterFallow, .storedWaterFallow, .storedWaterFallow, .storedWaterFallow, .storedWaterFallow, .storedWaterFallow,
    ]

    /// Central & Southern Taiwan (Taichung / Changhua / Yunlin / Chiayi / Tainan / Kaohsiung / Pingtung):
    /// two-crop plain; June golden harvest, late July–August water mirror, Dec–Jan fallow + 1/4 flowers.
    public static let taiwanCentralSouthCalendar: [TaiwanFarmlandSeasonStage] = [
        // Jan               Feb                 Mar                 Apr
        .tilledFallow, .tilledFallow, .floodedTransplant, .floodedTransplant, .floodedTransplant, .growingGreen, .growingGreen, .growingGreen,
        // May               Jun                 Jul                 Aug
        .growingGreen, .growingGreen, .goldenHarvest, .goldenHarvest, .tilledFallow, .floodedTransplant, .floodedTransplant, .floodedTransplant,
        // Sep               Oct                 Nov                 Dec
        .growingGreen, .growingGreen, .growingGreen, .growingGreen, .goldenHarvest, .goldenHarvest, .tilledFallow, .tilledFallow,
    ]

    /// East Rift Valley (Hualien / Taitung): two-crop terraces; June golden harvest,
    /// late July–August water mirror, late Oct–early Nov 2nd harvest, winter fallow + 1/4 flowers.
    public static let taiwanEastRiftCalendar: [TaiwanFarmlandSeasonStage] = [
        // Jan               Feb                 Mar                 Apr
        .tilledFallow, .tilledFallow, .floodedTransplant, .floodedTransplant, .floodedTransplant, .floodedTransplant, .growingGreen, .growingGreen,
        // May               Jun                 Jul                 Aug
        .growingGreen, .growingGreen, .goldenHarvest, .goldenHarvest, .tilledFallow, .floodedTransplant, .floodedTransplant, .floodedTransplant,
        // Sep               Oct                 Nov                 Dec
        .growingGreen, .growingGreen, .growingGreen, .goldenHarvest, .goldenHarvest, .tilledFallow, .tilledFallow, .tilledFallow,
    ]

    /// Kyushu & Yamaguchi: later transplanting — mid-June water mirror, July–Sep
    /// growing green, Oct golden harvest, Nov–early June fallow/tilled.
    public static let kyushuCalendar: [TaiwanFarmlandSeasonStage] = [
        // Jan               Feb                 Mar                 Apr
        .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow,
        // May               Jun                 Jul                 Aug
        .tilledFallow, .tilledFallow, .tilledFallow, .floodedTransplant, .growingGreen, .growingGreen, .growingGreen, .growingGreen,
        // Sep               Oct                 Nov                 Dec
        .growingGreen, .growingGreen, .goldenHarvest, .goldenHarvest, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow,
    ]

    /// Kansai (Kyoto / Osaka / Kobe): mid-May water mirror, June–Aug growing
    /// green, Sep golden harvest, Oct–early May fallow/tilled.
    public static let kansaiCalendar: [TaiwanFarmlandSeasonStage] = [
        // Jan               Feb                 Mar                 Apr
        .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow,
        // May               Jun                 Jul                 Aug
        .tilledFallow, .floodedTransplant, .growingGreen, .growingGreen, .growingGreen, .growingGreen, .growingGreen, .growingGreen,
        // Sep               Oct                 Nov                 Dec
        .goldenHarvest, .goldenHarvest, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow, .tilledFallow,
    ]

    /// Base crop stage for a Taiwan sub-zone at `halfMonth` (before 1/4 winter flower selection).
    public static func taiwanStage(subZone: TaiwanSubZone, halfMonth: HalfMonth) -> TaiwanFarmlandSeasonStage {
        switch subZone {
        case .north: taiwanNorthCalendar[halfMonth.index]
        case .lanyang: taiwanLanyangCalendar[halfMonth.index]
        case .centralSouth: taiwanCentralSouthCalendar[halfMonth.index]
        case .eastRift: taiwanEastRiftCalendar[halfMonth.index]
        }
    }

    /// Crop stage for Kyushu & Yamaguchi at `halfMonth`.
    public static func kyushuStage(halfMonth: HalfMonth) -> TaiwanFarmlandSeasonStage {
        kyushuCalendar[halfMonth.index]
    }

    /// Crop stage for Kansai at `halfMonth`.
    public static func kansaiStage(halfMonth: HalfMonth) -> TaiwanFarmlandSeasonStage {
        kansaiCalendar[halfMonth.index]
    }

    /// Effective crop stage for a specific 64 m cell `(cellColumn, cellRow)`:
    /// during Taiwan's winter fallow (Dec–Feb `.tilledFallow`), cells whose
    /// deterministic 4-tone hash equals `0` (~1/4 of cells) show `.flowerBloom`.
    public static func stage(
        region: Region,
        halfMonth: HalfMonth,
        taiwanSubZone: TaiwanSubZone = .centralSouth,
        toneIndex: Int
    ) -> TaiwanFarmlandSeasonStage {
        let base: TaiwanFarmlandSeasonStage = switch region {
        case .taiwan: taiwanStage(subZone: taiwanSubZone, halfMonth: halfMonth)
        case .kyushu: kyushuStage(halfMonth: halfMonth)
        case .kansai: kansaiStage(halfMonth: halfMonth)
        }
        if region == .taiwan, base == .tilledFallow, (halfMonth.month == 12 || halfMonth.month <= 2), (toneIndex & 3) == 0 {
            return .flowerBloom
        }
        return base
    }

    // MARK: - 55:45 soft colour blending & 64 m cell hashing

    /// Softly blends a Decision 1498 crop-stage sRGB tone (55%) with
    /// `Map3DPalette.farm` #E2EBCF (45%) so fields read clearly without
    /// competing with trains, tracks, or signals.
    public static func blended(_ tone: FarmlandSRGB) -> FarmlandSRGB {
        let farm = Map3DPalette.farm
        let baseR = Int(farm & 0xFF)
        let baseG = Int((farm >> 8) & 0xFF)
        let baseB = Int((farm >> 16) & 0xFF)
        return FarmlandSRGB(
            (tone.r * stageWeight + baseR * baseWeight + 50) / 100,
            (tone.g * stageWeight + baseG * baseWeight + 50) / 100,
            (tone.b * stageWeight + baseB * baseWeight + 50) / 100
        )
    }

    /// The four softly blended sRGB tones for `stage`.
    public static func blendedTones(_ stage: TaiwanFarmlandSeasonStage) -> [FarmlandSRGB] {
        Map3DFarmlandShadingSpec.tones(stage).map(blended)
    }

    /// Target softly blended sRGB colour for a 64 m farmland cell.
    public static func cellColor(
        region: Region,
        halfMonth: HalfMonth,
        taiwanSubZone: TaiwanSubZone = .centralSouth,
        cellColumn: Int,
        cellRow: Int
    ) -> FarmlandSRGB {
        let tone = toneIndex(cellColumn: cellColumn, cellRow: cellRow)
        let effective = stage(region: region, halfMonth: halfMonth, taiwanSubZone: taiwanSubZone, toneIndex: tone)
        return blended(Map3DFarmlandShadingSpec.tones(effective)[tone])
    }

    /// World-space 64 m cell coordinate of a scene coordinate (`x` or `z`, metres)
    /// relative to scene `origin` (world units). Non-finite inputs return `0`, and
    /// extreme coordinates clamp into `Int32` bounds for 1:1 Android parity.
    public static func cellCoordinate(sceneMetres value: Float, origin: Double) -> Int {
        guard value.isFinite, origin.isFinite else { return 0 }
        let worldUnits = origin + Double(value) * Double(WorldCoordinate.unitsPerMetre)
        guard worldUnits.isFinite else { return 0 }
        let floored = (worldUnits / Double(Land.cellLength)).rounded(.down)
        let clamped = min(max(floored, Double(Int32.min)), Double(Int32.max))
        return Int(clamped)
    }

    /// Deterministic 4-level tone index (`0...3`) for 64 m world cell `(cellColumn, cellRow)`.
    public static func toneIndex(cellColumn: Int, cellRow: Int) -> Int {
        let draw = map3DRandom(Int32(truncatingIfNeeded: cellColumn), Int32(truncatingIfNeeded: cellRow), salt: hashSalt)
        return min(3, max(0, Int(draw * 4)))
    }

    // MARK: - Ground-mix corner decomposition

    /// Precomputed decomposition of a `Map3DPalette.groundMixes` colour that
    /// includes one or more `.field` squares (`fieldCount` in `1...4`).
    struct FieldMix: Hashable, Sendable {
        let fieldCount: UInt32
        let otherR: UInt32
        let otherG: UInt32
        let otherB: UInt32

        func recoloured(to target: FarmlandSRGB, preservingAlphaOf original: UInt32) -> UInt32 {
            let r = (otherR + fieldCount * UInt32(target.r) + 2) / 4
            let g = (otherG + fieldCount * UInt32(target.g) + 2) / 4
            let b = (otherB + fieldCount * UInt32(target.b) + 2) / 4
            return r | (g << 8) | (b << 16) | (original & 0xFF00_0000)
        }
    }

    /// Every opaque colour in `Map3DPalette.groundMixes` that contains at least
    /// one `.field` corner (including pure `Map3DPalette.farm` with
    /// `fieldCount == 4`), mapped to its exact non-field channel sum.
    /// Zero RGB collisions occur across different field counts among all 125
    /// colours of `Map3DPalette.groundMixes`.
    static let fieldMixes: [UInt32: FieldMix] = {
        let kinds: [Map3DPalette.GroundKind] = [.plain, .yard, .paved, .forest, .field, .marsh]
        var table: [UInt32: FieldMix] = [:]
        for a in kinds {
            for b in kinds {
                for c in kinds {
                    for d in kinds {
                        let quad = [a, b, c, d]
                        var fieldCount: UInt32 = 0
                        var otherR: UInt32 = 0
                        var otherG: UInt32 = 0
                        var otherB: UInt32 = 0
                        for kind in quad {
                            if kind == .field {
                                fieldCount += 1
                            } else {
                                let col = kind.colour
                                otherR += col & 0xFF
                                otherG += (col >> 8) & 0xFF
                                otherB += (col >> 16) & 0xFF
                            }
                        }
                        guard fieldCount > 0 else { continue }
                        let key = Map3DPalette.ground(mixing: quad)
                        if table[key] == nil {
                            table[key] = FieldMix(fieldCount: fieldCount, otherR: otherR, otherG: otherG, otherB: otherB)
                        }
                    }
                }
            }
        }
        return table
    }()

    // MARK: - Vertex-colour restyling pass (0 new triangles)

    /// Restyles farmland vertices (and `Map3DPalette.groundMixes` farmland blend
    /// corners) of `mesh` in place for `region` at `halfMonth`, without adding
    /// or removing any vertex or triangle.
    ///
    /// - Parameters:
    ///   - mesh: Ground or cover mesh whose vertices are restyled in place.
    ///   - region: Active farming region (`.taiwan`, `.kyushu`, or `.kansai`).
    ///   - halfMonth: Calendar half-month slot (`0...23`).
    ///   - originX: Scene world-unit X origin (0 for standalone unit meshes).
    ///   - originY: Scene world-unit Y origin (0 for standalone unit meshes).
    ///   - frame: Optional `RealWorldFrame` used in Taiwan to classify each 64 m
    ///     cell into `.north`, `.lanyang`, `.centralSouth`, or `.eastRift`.
    ///   - fallbackTaiwanSubZone: Sub-zone used in Taiwan when `frame` is `nil`.
    ///   - shouldSkip: Optional predicate returning `true` for non-farmland
    ///     vertices sharing `#E2EBCF` (base-map `.grass` lawns / `.meadow`-only
    ///     ground corners).
    public static func restyle(
        _ mesh: inout Map3DMesh,
        region: Region,
        halfMonth: HalfMonth,
        originX: Double = 0,
        originY: Double = 0,
        frame: RealWorldFrame? = nil,
        fallbackTaiwanSubZone: TaiwanSubZone = .centralSouth,
        shouldSkip: (Map3DVertex, Int, Int) -> Bool = { _, _, _ in false }
    ) {
        let cellLen = Double(Land.cellLength)
        var lastCell: (col: Int, row: Int, color: FarmlandSRGB)?
        mesh.restyleVertices { vertex in
            guard vertex.ny > 0.25, vertex.layer == Map3DVertex.plain || vertex.surface == .grass else { return }
            let opaque = vertex.color | 0xFF00_0000
            guard let mix = fieldMixes[opaque] else { return }
            let col = cellCoordinate(sceneMetres: vertex.x, origin: originX)
            let row = cellCoordinate(sceneMetres: vertex.z, origin: originY)
            if shouldSkip(vertex, col, row) { return }
            let target: FarmlandSRGB
            if let cached = lastCell, cached.col == col, cached.row == row {
                target = cached.color
            } else {
                let subZone: TaiwanSubZone
                if region == .taiwan, let frame {
                    let coord = frame.coordinate(worldX: (Double(col) + 0.5) * cellLen, worldY: (Double(row) + 0.5) * cellLen)
                    subZone = TaiwanSubZone.classify(latitude: coord.latitude, longitude: coord.longitude)
                } else {
                    subZone = fallbackTaiwanSubZone
                }
                target = cellColor(region: region, halfMonth: halfMonth, taiwanSubZone: subZone, cellColumn: col, cellRow: row)
                lastCell = (col, row, target)
            }
            vertex.color = mix.recoloured(to: target, preservingAlphaOf: vertex.color)
        }
    }

    /// Convenience entry point for a `GameWorld`: restyles `mesh` in place on
    /// Taiwan, Kyushu, and Kansai maps, and leaves Hong Kong, Rovaniemi, and
    /// generated maps completely untouched (byte-for-byte identical).
    public static func restyle(
        _ mesh: inout Map3DMesh,
        world: GameWorld,
        originX: Double = 0,
        originY: Double = 0,
        frame: RealWorldFrame? = nil,
        shouldSkip: (Map3DVertex, Int, Int) -> Bool = { _, _, _ in false }
    ) {
        guard let region = region(of: world) else { return }
        let resolvedFrame = frame ?? RealWorldFrame(world: world)
        let fallbackZone: TaiwanSubZone = if region == .taiwan, let anchor = world.geoAnchor {
            TaiwanSubZone.classify(latitude: anchor.latitudeDegrees, longitude: anchor.longitudeDegrees)
        } else {
            .centralSouth
        }
        restyle(
            &mesh,
            region: region,
            halfMonth: HalfMonth(world: world),
            originX: originX,
            originY: originY,
            frame: resolvedFrame,
            fallbackTaiwanSubZone: fallbackZone,
            shouldSkip: shouldSkip
        )
    }
}
