// Decision 1498 (TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC): how a Fields of The
// World (FTW) parcel of Taiwan's farmland is shaded on the 3D map: its
// season by farming region and month, its fill and bund colours, how much
// its flooded water shines, how it blends into ESA WorldCover's ground
// under it, how it dims after dark, and where it gives way to the railway,
// buildings and landmarks. Pure values: no Metal, no UIKit, no Foundation,
// so Linux tests can read every number.
//
// Colours are written as integer sRGB triples (``FarmlandSRGB``), never
// as hexadecimal literals, so decision 891's palette guard sees no new
// loose colour. Each set is named after the ``Map3DPalette`` slot it sits
// beside (``Map3DPalette/farm``, ``Map3DPalette/water``,
// ``Map3DPalette/park``): soft, a little warm, low in saturation.

// MARK: - Colour

/// An sRGB colour as three 0–255 integers. ``packed`` is the 3D map's own
/// layout (``Map3DColor``: red in the low byte, opaque).
public struct FarmlandSRGB: Hashable, Sendable {
    public let r: Int
    public let g: Int
    public let b: Int

    public init(_ r: Int, _ g: Int, _ b: Int) {
        self.r = min(max(r, 0), 255)
        self.g = min(max(g, 0), 255)
        self.b = min(max(b, 0), 255)
    }

    /// ``Map3DColor``'s layout: red, green, blue from the low byte up, then
    /// an opaque alpha.
    public var packed: UInt32 {
        UInt32(r) | UInt32(g) << 8 | UInt32(b) << 16 | 0xFF << 24
    }

    /// Rec. 709 luma of the encoded channels, in permille (0...1000).
    public var lumaPermille: Int {
        (2126 * r + 7152 * g + 722 * b) / 2550
    }

    /// The largest channel less the smallest: a cheap saturation measure.
    public var channelSpread: Int {
        max(r, g, b) - min(r, g, b)
    }

    /// Each channel times `permille` / 1000, rounded.
    public func scaled(permille: Int) -> FarmlandSRGB {
        let p = min(max(permille, 0), 1000)
        return FarmlandSRGB((r * p + 500) / 1000, (g * p + 500) / 1000, (b * p + 500) / 1000)
    }

    /// Each channel moved by `step`, clamped.
    public func nudged(_ step: Int) -> FarmlandSRGB {
        FarmlandSRGB(r + step, g + step, b + step)
    }
}

// MARK: - The parcel record

/// One FTW parcel as the `fields/1` record decodes it: its colour seed
/// (0...15, so neighbouring fields differ), its confidence band (0...3),
/// its crop hint (0...15) and the month shown (1...12), with its area.
/// `nil` for any value out of range.
public struct FTWFieldParcel: Hashable, Sendable {
    public let colorSeed: Int
    public let confidenceBand: Int
    public let cropHint: Int
    public let month: Int
    public let areaSquareMetres: Int

    public init?(colorSeed: Int, confidenceBand: Int, cropHint: Int, month: Int, areaSquareMetres: Int) {
        guard Map3DFarmlandShadingSpec.colorSeedRange.contains(colorSeed),
              Map3DFarmlandShadingSpec.confidenceBandRange.contains(confidenceBand),
              Map3DFarmlandShadingSpec.cropHintRange.contains(cropHint),
              Map3DFarmlandShadingSpec.monthRange.contains(month),
              areaSquareMetres > 0 else { return nil }
        self.colorSeed = colorSeed
        self.confidenceBand = confidenceBand
        self.cropHint = cropHint
        self.month = month
        self.areaSquareMetres = areaSquareMetres
    }

    public var crop: TaiwanFarmlandCrop { TaiwanFarmlandCrop(cropHint: cropHint) }
}

// MARK: - Regions, crops and seasons

/// Taiwan's three farming regions as the 3D map shades them.
public enum TaiwanFarmlandZone: String, CaseIterable, Sendable {
    /// Changhua, Yunlin, Chiayi and Tainan: the Chianan plain's two rice
    /// crops a year.
    case westernDoubleCropPlain
    /// Yilan's Lanyang plain: one rice crop, then fields left flooded
    /// through the autumn and winter.
    case lanyangSingleCropPlain
    /// The Huatung valley's narrow terraces and the western foothills'
    /// tea gardens and orchards.
    case eastRiftAndFoothillTerrace

    /// The region a parcel at (`latitude`, `longitude`), `elevationMetres`
    /// up, is shaded as: the Lanyang plain's box first, then east of the
    /// Central Range, then any foothill at or above
    /// ``Map3DFarmlandShadingSpec/foothillElevationMetres``; the rest is
    /// the western plain.
    public static func classify(latitude: Double, longitude: Double, elevationMetres: Double) -> TaiwanFarmlandZone {
        let spec = Map3DFarmlandShadingSpec.self
        if spec.lanyangLatitude.contains(latitude), spec.lanyangLongitude.contains(longitude) {
            return .lanyangSingleCropPlain
        }
        if longitude >= spec.eastRiftMinimumLongitude, latitude < spec.eastRiftMaximumLatitude {
            return .eastRiftAndFoothillTerrace
        }
        if elevationMetres >= spec.foothillElevationMetres { return .eastRiftAndFoothillTerrace }
        return .westernDoubleCropPlain
    }
}

/// What a parcel grows, from FTW's crop hint: 1 tea, 2 orchard, 3
/// terrace; 0 and every other hint the region's rice.
public enum TaiwanFarmlandCrop: String, CaseIterable, Sendable {
    case paddy, tea, orchard, terrace

    public init(cropHint: Int) {
        switch cropHint {
        case 1: self = .tea
        case 2: self = .orchard
        case 3: self = .terrace
        default: self = .paddy
        }
    }
}

/// What a field looks like in a month.
public enum TaiwanFarmlandSeasonStage: String, CaseIterable, Sendable {
    /// 插秧水鏡: flooded for transplanting, the sky in it.
    case floodedTransplant
    /// 稻浪: the rice growing, green.
    case growingGreen
    /// 金黃稻穗: ripe, harvested this month.
    case goldenHarvest
    /// 冬休犁田: ploughed and left dry.
    case tilledFallow
    /// 綠肥花海: rapeseed or cosmos sown as green manure, in flower.
    case flowerBloom
    /// 蘭陽冬休蓄水: left flooded after the one crop.
    case storedWaterFallow
    /// 茶園: evergreen rows.
    case evergreenTea
    /// 果園: an orchard's canopy.
    case orchardCanopy

    /// The stages whose water shows.
    public var isWaterMirror: Bool { self == .floodedTransplant || self == .storedWaterFallow }
}

/// The light the map is drawn in.
public enum FarmlandLighting: String, CaseIterable, Sendable {
    case day, overcastRain, dusk, night

    /// How bright a field's colours are drawn, in permille of the day's.
    /// The night's stays at or under
    /// ``Map3DFarmlandShadingSpec/nightLuminanceCeilingPermille``, so the
    /// fields stay quiet beside the stations' lights.
    public var luminancePermille: Int {
        switch self {
        case .day: 1000
        case .overcastRain: 760
        case .dusk: 560
        case .night: 160
        }
    }

    /// How much of the water's shine is left, in permille.
    public var specularPermille: Int {
        switch self {
        case .day: 1000
        case .overcastRain: 450
        case .dusk: 900
        case .night: 250
        }
    }
}

// MARK: - The contract

public enum Map3DFarmlandShadingSpec {
    public static let specID = "TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC"
    public static let decision = 1498

    /// The credit FTW's CC BY 4.0 licence asks for, word for word.
    public static let requiredAttribution =
        "Fields of The World, second edition (CC BY 4.0) Contains modified Copernicus Sentinel data (2025), Taylor Geospatial mosaics"
    /// The credit shown wherever the fields are drawn.
    public static let attribution = requiredAttribution

    /// Whether `text` carries the whole of ``requiredAttribution``.
    public static func attributionIsComplete(_ text: String) -> Bool {
        text.contains(requiredAttribution)
    }

    // The `fields/1` record's ranges.
    public static let colorSeedRange = 0...15
    public static let confidenceBandRange = 0...3
    public static let cropHintRange = 0...15
    public static let monthRange = 1...12

    // Where each region lies (``TaiwanFarmlandZone/classify``).
    public static let lanyangLatitude = 24.55...24.95
    public static let lanyangLongitude = 121.55...121.95
    public static let eastRiftMinimumLongitude = 121.15
    public static let eastRiftMaximumLatitude = 24.35
    public static let foothillElevationMetres = 100.0

    // MARK: Season calendars, January first

    /// The Chianan plain: first crop flooded February–March, green
    /// April–May, cut in June; second crop flooded July–August, green
    /// September–October, cut in November; ploughed December–January,
    /// some of it in flower (``westernWinterFlowerSeedModulus``).
    public static let westernPaddyCalendar: [TaiwanFarmlandSeasonStage] = [
        .tilledFallow, .floodedTransplant, .floodedTransplant, .growingGreen,
        .growingGreen, .goldenHarvest, .floodedTransplant, .floodedTransplant,
        .growingGreen, .growingGreen, .goldenHarvest, .tilledFallow,
    ]

    /// The Lanyang plain: flooded February–March, green April–June, cut
    /// in July, then left flooded August–January.
    public static let lanyangPaddyCalendar: [TaiwanFarmlandSeasonStage] = [
        .storedWaterFallow, .floodedTransplant, .floodedTransplant, .growingGreen,
        .growingGreen, .growingGreen, .goldenHarvest, .storedWaterFallow,
        .storedWaterFallow, .storedWaterFallow, .storedWaterFallow, .storedWaterFallow,
    ]

    /// The Huatung valley's terraces: rapeseed and cosmos in flower in
    /// January, flooded February–March, green April–May, cut in June;
    /// flooded again in July, green August–September, cut in October;
    /// ploughed and sown with green manure November–December.
    public static let eastTerraceCalendar: [TaiwanFarmlandSeasonStage] = [
        .flowerBloom, .floodedTransplant, .floodedTransplant, .growingGreen,
        .growingGreen, .goldenHarvest, .floodedTransplant, .growingGreen,
        .growingGreen, .goldenHarvest, .tilledFallow, .tilledFallow,
    ]

    /// On the western plain one ploughed field in this many (its colour
    /// seed a multiple of it) is in flower instead.
    public static let westernWinterFlowerSeedModulus = 4

    // MARK: Palettes: four seasons by four tones, then the crop slots

    /// Beside ``Map3DPalette/water``, paler and greyer: the sky in a
    /// flooded field. Also the Lanyang plain's winter water.
    public static let floodedTones: [FarmlandSRGB] = [
        FarmlandSRGB(176, 212, 220), FarmlandSRGB(166, 204, 214),
        FarmlandSRGB(186, 218, 222), FarmlandSRGB(170, 210, 208),
    ]
    /// Beside ``Map3DPalette/park``, a little livelier: young rice.
    public static let growingTones: [FarmlandSRGB] = [
        FarmlandSRGB(190, 216, 160), FarmlandSRGB(180, 208, 150),
        FarmlandSRGB(198, 222, 170), FarmlandSRGB(186, 204, 152),
    ]
    /// Beside ``Map3DPalette/plaza``, warmer: ripe rice.
    public static let goldenTones: [FarmlandSRGB] = [
        FarmlandSRGB(226, 206, 140), FarmlandSRGB(232, 214, 154),
        FarmlandSRGB(218, 196, 132), FarmlandSRGB(228, 204, 150),
    ]
    /// Beside ``Map3DPalette/paved``, browner: ploughed soil.
    public static let tilledTones: [FarmlandSRGB] = [
        FarmlandSRGB(204, 186, 160), FarmlandSRGB(194, 176, 150),
        FarmlandSRGB(212, 196, 170), FarmlandSRGB(200, 186, 152),
    ]
    /// Deeper than ``Map3DPalette/park``: tea rows.
    public static let teaTones: [FarmlandSRGB] = [
        FarmlandSRGB(150, 186, 130), FarmlandSRGB(140, 178, 124),
        FarmlandSRGB(158, 192, 140), FarmlandSRGB(146, 184, 132),
    ]
    /// Between ``Map3DPalette/park`` and the woods: an orchard.
    public static let orchardTones: [FarmlandSRGB] = [
        FarmlandSRGB(170, 196, 140), FarmlandSRGB(162, 188, 132),
        FarmlandSRGB(178, 202, 150), FarmlandSRGB(160, 192, 140),
    ]
    /// Rapeseed yellow and cosmos pink, softened.
    public static let flowerTones: [FarmlandSRGB] = [
        FarmlandSRGB(236, 220, 128), FarmlandSRGB(240, 228, 142),
        FarmlandSRGB(232, 198, 204), FarmlandSRGB(226, 206, 212),
    ]

    /// A stage's four tones; ``colorSeed`` picks one and its own step.
    public static func tones(_ stage: TaiwanFarmlandSeasonStage) -> [FarmlandSRGB] {
        switch stage {
        case .floodedTransplant, .storedWaterFallow: floodedTones
        case .growingGreen: growingTones
        case .goldenHarvest: goldenTones
        case .tilledFallow: tilledTones
        case .flowerBloom: flowerTones
        case .evergreenTea: teaTones
        case .orchardCanopy: orchardTones
        }
    }

    /// The four steps the colour seed's upper two bits move a tone by, so
    /// all sixteen seeds of a stage differ.
    public static let seedSteps = [-3, -1, 1, 3]

    /// The bund's soil, darker than the field it rings.
    public static func bundSoil(_ stage: TaiwanFarmlandSeasonStage) -> FarmlandSRGB {
        switch stage {
        case .floodedTransplant, .storedWaterFallow: FarmlandSRGB(168, 152, 124)
        case .growingGreen: FarmlandSRGB(166, 158, 124)
        case .goldenHarvest: FarmlandSRGB(172, 150, 112)
        case .tilledFallow: FarmlandSRGB(156, 136, 108)
        case .flowerBloom: FarmlandSRGB(170, 154, 120)
        case .evergreenTea: FarmlandSRGB(128, 114, 92)
        case .orchardCanopy: FarmlandSRGB(166, 150, 118)
        }
    }

    // MARK: Water shine (permille)

    /// A stage's shine: `base` plus `step` for each of the seed's tone.
    public struct Specular: Hashable, Sendable {
        public let base: Int
        public let step: Int
        public var range: ClosedRange<Int> { base...(base + 3 * step) }
    }

    public static func specular(_ stage: TaiwanFarmlandSeasonStage) -> Specular {
        switch stage {
        case .floodedTransplant: Specular(base: 640, step: 40)
        case .storedWaterFallow: Specular(base: 580, step: 30)
        case .growingGreen: Specular(base: 240, step: 30)
        case .goldenHarvest: Specular(base: 60, step: 15)
        case .tilledFallow: Specular(base: 40, step: 10)
        case .flowerBloom: Specular(base: 60, step: 10)
        case .evergreenTea: Specular(base: 60, step: 10)
        case .orchardCanopy: Specular(base: 80, step: 10)
        }
    }

    /// Where the water stages' shine lies.
    public static let waterMirrorSpecular = 550...780
    /// Where the ripe and ploughed stages' shine lies.
    public static let drySpecular = 40...120

    // MARK: Bunds, blending and night

    public static let bundWidthRange = 120...180
    /// Consolidated western plots, Lanyang's, the east's terraces.
    public static func bundBaseCentimetres(_ zone: TaiwanFarmlandZone) -> Int {
        switch zone {
        case .westernDoubleCropPlain: 140
        case .lanyangSingleCropPlain: 130
        case .eastRiftAndFoothillTerrace: 150
        }
    }
    public static func bundCropCentimetres(_ crop: TaiwanFarmlandCrop) -> Int {
        switch crop {
        case .paddy: 0
        case .tea, .orchard: 10
        case .terrace: 20
        }
    }
    /// Smaller than this, the bund is 10 cm narrower.
    public static let smallParcelSquareMetres = 1_500
    /// From this up, 10 cm wider; from ``largeParcelSquareMetres`` 20.
    public static let mediumParcelSquareMetres = 6_000
    public static let largeParcelSquareMetres = 20_000

    /// How opaque a parcel is over the land cover's ground, by confidence
    /// band: a doubtful field blends into ESA WorldCover's, a sure one is
    /// drawn whole.
    public static let alphaPermilleByBand = [550, 700, 850, 1000]

    public static let nightLuminanceCeilingPermille = 180

    /// A spring flush brightens the tea a step, the winter darkens it.
    public static func teaMonthStep(_ month: Int) -> Int {
        switch month {
        case 3...5: 4
        case 12, 1, 2: -4
        default: 0
        }
    }
}

// MARK: - Giving way

/// Where fields give way: the railway's land, buildings, landmarks and
/// the chunk's triangle budget.
public enum FarmlandExclusionRules {
    /// The railway's land beside a field.
    public enum RightOfWay: String, CaseIterable, Sendable {
        case elevatedViaduct, groundLine, embankment

        /// How far from the line's centre, each side, no field is drawn:
        /// clear of a viaduct's piers, and of a ground line's or an
        /// embankment's ballast and slopes.
        public var clearanceMetres: Double {
            switch self {
            case .elevatedViaduct: 6.0
            case .groundLine, .embankment: 8.0
            }
        }
    }

    /// What stands on a parcel's ground.
    public enum Footprint: String, CaseIterable, Sendable {
        case open, replacedPlot, underLandmark

        /// Only open ground draws its field: under a replaced plot or a
        /// landmark the field is cut away, never through a floor.
        public var drawsParcel: Bool { self == .open }
    }

    /// The order things are drawn in, bottom first, each lifted a little
    /// above the one below.
    public enum Layer: Int, CaseIterable, Comparable, Sendable {
        case landCoverGround, farmlandFill, farmlandBund, railwayRightOfWay, buildingFootprint, landmark

        public static func < (a: Layer, b: Layer) -> Bool { a.rawValue < b.rawValue }

        public var liftCentimetres: Int {
            switch self {
            case .landCoverGround: 0
            case .farmlandFill: 2
            case .farmlandBund: 4
            case .railwayRightOfWay: 6
            case .buildingFootprint: 8
            case .landmark: 10
            }
        }
    }

    /// A parcel's outline at most this many points in one z16 tile.
    public static let maxVerticesPerParcel = 64
    public static let chunkSideMetres = 512
    /// The fields' triangles in one 512 m chunk.
    public static let maxTrianglesPerChunk = 8_192

    /// A parcel's triangles: its fill's fan (`n` − 2) and its bund's ring
    /// (2`n`).
    public static func triangles(vertexCount n: Int) -> Int {
        n < 3 ? 0 : (n - 2) + 2 * n
    }

    /// Whether a parcel is drawn over the land cover's `cover`: not over
    /// forest (its trees stand there), built-up land (the city's lots) or
    /// water.
    public static func drawsOver(_ cover: LandCoverGrid.Cover) -> Bool {
        switch cover {
        case .forest, .builtUp, .water: false
        case .unknown, .shrubland, .grassland, .cropland, .bare, .wetland: true
        }
    }
}
