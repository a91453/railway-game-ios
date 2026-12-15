import GameCore

// Decision 1493 (MAP3D-CORRIDOR-LANDSCAPE-SPEC): the natural landscape
// beside Taiwan's and Japan's high-speed and main lines as plain values: the
// field parcels' quantization rules and their seasonal patchwork of tones,
// six corridor biomes, the clearances that keep fields and trees off the
// line, and the visual layers from river bed up to the viaduct's barrier.
// Nothing here draws; ``Map3DCorridorLandscapeEngine`` reads it. Colours
// are never written here: a tone names a ``Map3DPalette/GroundKind`` and a
// shade step, so decision 891's palette guard has nothing new to check.

// MARK: - Biomes

/// Decision 1493: the six kinds of corridor landscape.
public enum Map3DCorridorBiome: String, CaseIterable, Codable, Hashable, Sendable {
    /// Changhua, Yunlin and Chiayi: paddies, windbreaks, wide braided rivers.
    case taiwanWesternPlain
    /// Hualien and Taitung: a narrow valley of terraced paddies between two ranges.
    case taiwanEastRiftValley
    /// Shizuoka: tea on the hills, coastal pines, the Fuji and Oi rivers.
    case tokaidoFujiTeaHills
    /// The Nobi plain to Keihanshin: dense towns and small fields between.
    case tokaidoNobiKansaiUrban
    /// The Sanyo line: long tunnels, Seto Inland Sea hills and citrus.
    case sanyoSetoInlandTunnel
    /// Kyushu: Aso and Kagoshima's volcanic hills and fields.
    case kyushuVolcanicValley
}

/// Decision 1493: the four kinds of tree a corridor plants.
public enum Map3DCorridorTreeKind: String, CaseIterable, Codable, Hashable, Sendable {
    case conifer, broadleaf, bamboo, teaRow
}

/// Decision 1493: what a viaduct carries at its edges.
public enum Map3DCorridorNoiseBarrier: String, CaseIterable, Codable, Hashable, Sendable {
    case noBarrier, lowParapet, concreteWall, transparentPanel
}

/// Decision 1493: how a river's banks are built.
public enum Map3DCorridorBankStyle: String, CaseIterable, Codable, Hashable, Sendable {
    case concreteRevetment, riprap, gabion, naturalBank
}

/// Decision 1493: what a corridor's orchards grow.
public enum Map3DCorridorOrchardCrop: String, CaseIterable, Codable, Hashable, Sendable {
    case tea, citrus, fruitTrees
}

/// Decision 1493: a biome's share of each kind of tree, in percent (sum 100).
public struct Map3DCorridorTreeMix: Codable, Hashable, Sendable {
    public var conifer: Int
    public var broadleaf: Int
    public var bamboo: Int
    public var teaRow: Int

    public init(conifer: Int, broadleaf: Int, bamboo: Int, teaRow: Int) {
        self.conifer = conifer
        self.broadleaf = broadleaf
        self.bamboo = bamboo
        self.teaRow = teaRow
    }

    public func share(of kind: Map3DCorridorTreeKind) -> Int {
        switch kind {
        case .conifer: conifer
        case .broadleaf: broadleaf
        case .bamboo: bamboo
        case .teaRow: teaRow
        }
    }

    public var total: Int { conifer + broadleaf + bamboo + teaRow }
}

/// Decision 1493: a biome's share of the land beside the line, in percent
/// (sum 100).
public struct Map3DCorridorCoverMix: Codable, Hashable, Sendable {
    public var field: Int
    public var orchard: Int
    public var forest: Int
    public var urban: Int
    public var river: Int

    public init(field: Int, orchard: Int, forest: Int, urban: Int, river: Int) {
        self.field = field
        self.orchard = orchard
        self.forest = forest
        self.urban = urban
        self.river = river
    }

    public var total: Int { field + orchard + forest + urban + river }
}

/// Decision 1493: one corridor biome. The weights are look targets for the
/// scene's mix, rounded, not survey figures (the decision's §3).
public struct Map3DCorridorBiomeProfile: Codable, Hashable, Sendable {
    public var biome: Map3DCorridorBiome
    /// The game's regions whose maps the biome lies in.
    public var regions: [RegionID]
    public var calendar: Map3DCorridorCropCalendar
    public var cover: Map3DCorridorCoverMix
    public var trees: Map3DCorridorTreeMix
    public var orchardCrop: Map3DCorridorOrchardCrop
    /// The share of the fields laid as terraces, in percent.
    public var terracedFieldPercent: Int
    /// The distance between two piers of the usual viaduct.
    public var pierSpacingCentimetres: Int
    /// The share of the line on viaduct and in tunnel, in percent.
    public var viaductPercent: Int
    public var tunnelPercent: Int
    public var noiseBarrier: Map3DCorridorNoiseBarrier
    /// The barrier's height above the deck; 0 with no barrier.
    public var barrierHeightCentimetres: Int
    /// The share of a river's bed between its banks that lies dry as
    /// gravel bars outside floods, in percent.
    public var riverSandbarPercent: Int
    public var bankStyle: Map3DCorridorBankStyle
    /// How high the hills nearest the line rise above it.
    public var hillReliefMetres: Int
    /// The distance between two windbreak rows across the fields; 0 for none.
    public var windbreakSpacingMetres: Int

    public init(
        biome: Map3DCorridorBiome, regions: [RegionID], calendar: Map3DCorridorCropCalendar,
        cover: Map3DCorridorCoverMix, trees: Map3DCorridorTreeMix, orchardCrop: Map3DCorridorOrchardCrop,
        terracedFieldPercent: Int, pierSpacingCentimetres: Int, viaductPercent: Int, tunnelPercent: Int,
        noiseBarrier: Map3DCorridorNoiseBarrier, barrierHeightCentimetres: Int, riverSandbarPercent: Int,
        bankStyle: Map3DCorridorBankStyle, hillReliefMetres: Int, windbreakSpacingMetres: Int
    ) {
        self.biome = biome
        self.regions = regions
        self.calendar = calendar
        self.cover = cover
        self.trees = trees
        self.orchardCrop = orchardCrop
        self.terracedFieldPercent = terracedFieldPercent
        self.pierSpacingCentimetres = pierSpacingCentimetres
        self.viaductPercent = viaductPercent
        self.tunnelPercent = tunnelPercent
        self.noiseBarrier = noiseBarrier
        self.barrierHeightCentimetres = barrierHeightCentimetres
        self.riverSandbarPercent = riverSandbarPercent
        self.bankStyle = bankStyle
        self.hillReliefMetres = hillReliefMetres
        self.windbreakSpacingMetres = windbreakSpacingMetres
    }
}

// MARK: - Seasons and tones

/// Decision 1493: the season of a month (spring March to May).
public enum Map3DCorridorSeason: String, CaseIterable, Codable, Hashable, Sendable {
    case spring, summer, autumn, winter

    /// The season of `month` (1...12, wrapped into it).
    public init(month: Int) {
        switch Map3DCorridorCropCalendar.monthIndex(month) + 1 {
        case 3...5: self = .spring
        case 6...8: self = .summer
        case 9...11: self = .autumn
        default: self = .winter
        }
    }
}

/// Decision 1493: a field parcel's eight tones, index 0...7.
public enum Map3DCorridorParcelTone: Int, CaseIterable, Codable, Hashable, Sendable {
    /// Flooded for planting: the sky in the water.
    case floodedMirror = 0
    case seedlingGreen = 1
    case lushGreen = 2
    case deepGreen = 3
    case ripeningGold = 4
    case harvestGold = 5
    /// Ploughed or stubble, left over winter.
    case ploughedSoil = 6
    /// Rape or green manure in flower.
    case rapeseedYellow = 7

    /// The palette's ground the tone starts from (decision 891: no colour
    /// of its own).
    public var groundKind: Map3DPalette.GroundKind {
        switch self {
        case .floodedMirror: .marsh
        case .seedlingGreen, .lushGreen, .deepGreen: .field
        case .ripeningGold, .harvestGold: .meadow
        case .ploughedSoil: .bareGround
        case .rapeseedYellow: .meadow
        }
    }

    /// How many lightness steps the tone lies from its ground: negative
    /// deeper, positive paler (each step a few L*, within decision 811's
    /// 5 L* of the plain ground for the steps -2...2).
    public var shadeStep: Int {
        switch self {
        case .floodedMirror: 1
        case .seedlingGreen: 1
        case .lushGreen: 0
        case .deepGreen: -2
        case .ripeningGold: 0
        case .harvestGold: 1
        case .ploughedSoil: -1
        case .rapeseedYellow: 2
        }
    }
}

/// Decision 1493: a rice calendar: for each month, each tone's share of the
/// parcels in percent.
public enum Map3DCorridorCropCalendar: String, CaseIterable, Codable, Hashable, Sendable {
    /// Two crops a year: planted February to March and July to August,
    /// harvested June to July and October to November; rape or green manure
    /// over winter.
    case taiwanDoubleRice
    /// One crop a year: flooded and planted in May, harvested September to
    /// October; stubble and ploughed fields over winter.
    case japanSingleRice

    /// Rows January to December; columns the tones 0...7.
    public static let taiwanDoubleRiceWeights: [[Int]] = [
        [5, 5, 5, 0, 0, 0, 45, 40],
        [35, 20, 0, 0, 0, 0, 30, 15],
        [25, 45, 15, 0, 0, 0, 10, 5],
        [5, 25, 50, 20, 0, 0, 0, 0],
        [0, 5, 35, 40, 20, 0, 0, 0],
        [0, 0, 10, 25, 40, 20, 5, 0],
        [30, 10, 0, 5, 10, 30, 15, 0],
        [15, 40, 35, 10, 0, 0, 0, 0],
        [0, 10, 45, 40, 5, 0, 0, 0],
        [0, 0, 10, 30, 40, 20, 0, 0],
        [0, 0, 0, 5, 20, 45, 30, 0],
        [0, 0, 5, 0, 0, 10, 60, 25],
    ]

    /// Rows January to December; columns the tones 0...7.
    public static let japanSingleRiceWeights: [[Int]] = [
        [0, 0, 0, 0, 0, 5, 90, 5],
        [0, 0, 0, 0, 0, 5, 85, 10],
        [0, 5, 5, 0, 0, 0, 70, 20],
        [15, 10, 10, 0, 0, 0, 45, 20],
        [55, 25, 5, 0, 0, 0, 15, 0],
        [15, 50, 30, 5, 0, 0, 0, 0],
        [0, 10, 50, 40, 0, 0, 0, 0],
        [0, 0, 25, 50, 25, 0, 0, 0],
        [0, 0, 5, 20, 45, 30, 0, 0],
        [0, 0, 0, 5, 15, 50, 30, 0],
        [0, 0, 0, 0, 0, 25, 70, 5],
        [0, 0, 0, 0, 0, 10, 85, 5],
    ]

    public var monthWeights: [[Int]] {
        switch self {
        case .taiwanDoubleRice: Self.taiwanDoubleRiceWeights
        case .japanSingleRice: Self.japanSingleRiceWeights
        }
    }

    /// `month` (1...12, any other wrapped into it) as a row index 0...11.
    public static func monthIndex(_ month: Int) -> Int {
        ((month - 1) % 12 + 12) % 12
    }

    /// The weights of `month`.
    public func weights(month: Int) -> [Int] {
        monthWeights[Self.monthIndex(month)]
    }
}

// MARK: - Parcels and budgets

/// Decision 1493: how a field's outline becomes a low-polygon parcel.
public struct Map3DCorridorParcelRules: Codable, Hashable, Sendable {
    /// A parcel smaller than this is noise and dropped.
    public var minimumAreaSquareMetres: Int
    /// A parcel keeps at most this many corners.
    public var maximumVertices: Int
    /// The bund (the earth ridge or canal edge) shows as the parcel's
    /// edge inset by this much, the parcel's seed picking within it.
    public var minimumInsetCentimetres: Int
    public var maximumInsetCentimetres: Int
    /// A corner's inset may reach at most this many times the inset.
    public var miterLimit: Int

    public init(minimumAreaSquareMetres: Int, maximumVertices: Int, minimumInsetCentimetres: Int, maximumInsetCentimetres: Int, miterLimit: Int) {
        self.minimumAreaSquareMetres = minimumAreaSquareMetres
        self.maximumVertices = maximumVertices
        self.minimumInsetCentimetres = minimumInsetCentimetres
        self.maximumInsetCentimetres = maximumInsetCentimetres
        self.miterLimit = miterLimit
    }

    /// The bounds the rules may not cross (the checker's).
    public static let floorAreaSquareMetres = 400
    public static let ceilingVertices = 16
    public static let insetRangeCentimetres = 120...200
}

/// Decision 1493: one 1 km × 1 km chunk's budget for its field parcels.
/// Coordinates are stored in decimetres, the first corner of a parcel as
/// two Int16 and each next corner as two Int16 deltas.
public struct Map3DCorridorChunkBudget: Codable, Hashable, Sendable {
    public var chunkSideMetres: Int
    public var nearTriangleBudget: Int
    public var farTriangleBudget: Int
    public var byteBudget: Int
    /// The chunk's header: its key, parcel count and calendar.
    public var chunkHeaderBytes: Int
    /// Each parcel's header: corner count, inset and seed.
    public var parcelHeaderBytes: Int
    /// Each corner: two Int16.
    public var vertexBytes: Int

    public init(chunkSideMetres: Int, nearTriangleBudget: Int, farTriangleBudget: Int, byteBudget: Int, chunkHeaderBytes: Int, parcelHeaderBytes: Int, vertexBytes: Int) {
        self.chunkSideMetres = chunkSideMetres
        self.nearTriangleBudget = nearTriangleBudget
        self.farTriangleBudget = farTriangleBudget
        self.byteBudget = byteBudget
        self.chunkHeaderBytes = chunkHeaderBytes
        self.parcelHeaderBytes = parcelHeaderBytes
        self.vertexBytes = vertexBytes
    }
}

/// Decision 1493: how a chunk's fields are drawn.
public enum Map3DCorridorChunkMode: String, CaseIterable, Codable, Hashable, Sendable {
    /// Parcels as meshes near and far.
    case meshParcels
    /// Parcels as meshes near; far, a texture draped on the ground.
    case meshNearDrapeFar
    /// Over budget: the fields only a texture on the ground.
    case drapeOnly
}

// MARK: - Clearances

/// Decision 1493: how a section of line is built.
public enum Map3DCorridorTrackForm: String, CaseIterable, Codable, Hashable, Sendable {
    case atGrade, embankment, cutting, viaduct, bridge, tunnel

    /// Whether the line runs on a deck above the ground.
    public var isElevated: Bool { self == .viaduct || self == .bridge }
}

/// Decision 1493: the distances that keep the landscape off the line.
public struct Map3DCorridorClearance: Codable, Hashable, Sendable {
    /// Beside a viaduct or bridge, a tree taller than the deck's underside
    /// stands at least this far from the centre line (its crown's edge).
    public var viaductTallTreeSetbackCentimetres: Int
    /// Beside a line on the ground, every parcel and tree stands at least
    /// this far from the centre line.
    public var atGradeSetbackCentimetres: Int
    /// Under a deck, a low plant's top stays this far below the deck.
    public var underDeckHeadroomCentimetres: Int
    /// A parcel under a viaduct keeps this far from a pier's centre.
    public var pierClearRadiusCentimetres: Int
    /// The strip along each bank (the revetment and its berm) no pier stands in.
    public var revetmentBermCentimetres: Int
    /// The margin beyond the low-water channel no pier stands in.
    public var channelMarginCentimetres: Int

    public init(viaductTallTreeSetbackCentimetres: Int, atGradeSetbackCentimetres: Int, underDeckHeadroomCentimetres: Int, pierClearRadiusCentimetres: Int, revetmentBermCentimetres: Int, channelMarginCentimetres: Int) {
        self.viaductTallTreeSetbackCentimetres = viaductTallTreeSetbackCentimetres
        self.atGradeSetbackCentimetres = atGradeSetbackCentimetres
        self.underDeckHeadroomCentimetres = underDeckHeadroomCentimetres
        self.pierClearRadiusCentimetres = pierClearRadiusCentimetres
        self.revetmentBermCentimetres = revetmentBermCentimetres
        self.channelMarginCentimetres = channelMarginCentimetres
    }

    /// The smallest setbacks the checker accepts.
    public static let floorViaductTallTreeSetbackCentimetres = 600
    public static let floorAtGradeSetbackCentimetres = 800
}

/// Decision 1493: a river's cross-section where the line bridges it,
/// measured from the left bank.
public struct Map3DCorridorRiverSection: Codable, Hashable, Sendable {
    /// Bank to bank.
    public var widthCentimetres: Int
    /// The low-water channel, which only a span crosses.
    public var mainChannelFromCentimetres: Int
    public var mainChannelToCentimetres: Int
    public var bankStyle: Map3DCorridorBankStyle

    public init(widthCentimetres: Int, mainChannelFromCentimetres: Int, mainChannelToCentimetres: Int, bankStyle: Map3DCorridorBankStyle) {
        self.widthCentimetres = widthCentimetres
        self.mainChannelFromCentimetres = mainChannelFromCentimetres
        self.mainChannelToCentimetres = mainChannelToCentimetres
        self.bankStyle = bankStyle
    }
}

// MARK: - Layers

/// Decision 1493: the visual layers of a corridor, in draw order from the
/// river bed up. Flat layers lie at their lift above the plain ground so
/// no two of them fight for the same depth.
public enum Map3DCorridorLayer: Int, CaseIterable, Codable, Hashable, Sendable {
    case riverBed = 0
    case groundPlain
    case fieldParcel
    case bundAndCanal
    case revetment
    case understorey
    case canopy
    case pierShaft
    case deck
    case barrier

    /// Whether the layer is a flat sheet on the ground.
    public var isFlat: Bool {
        switch self {
        case .riverBed, .groundPlain, .fieldParcel, .bundAndCanal: true
        default: false
        }
    }

    /// A flat layer's lift above the plain ground; 0 for a solid layer.
    public var liftCentimetres: Int {
        switch self {
        case .riverBed: -80
        case .groundPlain: 0
        case .fieldParcel: 3
        case .bundAndCanal: 25
        default: 0
        }
    }

    /// The smallest gap between two flat layers.
    public static let minimumFlatGapCentimetres = 2
}

// MARK: - The specification

/// Decision 1493: the whole specification.
public struct Map3DCorridorLandscapeSpec: Codable, Hashable, Sendable {
    public var parcels: Map3DCorridorParcelRules
    public var budget: Map3DCorridorChunkBudget
    public var clearance: Map3DCorridorClearance
    public var biomes: [Map3DCorridorBiomeProfile]

    public init(parcels: Map3DCorridorParcelRules, budget: Map3DCorridorChunkBudget, clearance: Map3DCorridorClearance, biomes: [Map3DCorridorBiomeProfile]) {
        self.parcels = parcels
        self.budget = budget
        self.clearance = clearance
        self.biomes = biomes
    }

    /// The profile of `biome`.
    public func profile(_ biome: Map3DCorridorBiome) -> Map3DCorridorBiomeProfile? {
        biomes.first { $0.biome == biome }
    }

    public static let standard = Map3DCorridorLandscapeSpec(
        parcels: Map3DCorridorParcelRules(
            minimumAreaSquareMetres: 400,
            maximumVertices: 16,
            minimumInsetCentimetres: 120,
            maximumInsetCentimetres: 200,
            miterLimit: 3
        ),
        budget: Map3DCorridorChunkBudget(
            chunkSideMetres: 1000,
            nearTriangleBudget: 24_000,
            farTriangleBudget: 6_000,
            byteBudget: 49_152,
            chunkHeaderBytes: 16,
            parcelHeaderBytes: 4,
            vertexBytes: 4
        ),
        clearance: Map3DCorridorClearance(
            viaductTallTreeSetbackCentimetres: 750,
            atGradeSetbackCentimetres: 800,
            underDeckHeadroomCentimetres: 100,
            pierClearRadiusCentimetres: 300,
            revetmentBermCentimetres: 1000,
            channelMarginCentimetres: 500
        ),
        biomes: [
            Map3DCorridorBiomeProfile(
                biome: .taiwanWesternPlain, regions: [.taiwan], calendar: .taiwanDoubleRice,
                cover: Map3DCorridorCoverMix(field: 62, orchard: 6, forest: 8, urban: 16, river: 8),
                trees: Map3DCorridorTreeMix(conifer: 10, broadleaf: 60, bamboo: 25, teaRow: 5),
                orchardCrop: .fruitTrees, terracedFieldPercent: 0,
                pierSpacingCentimetres: 3000, viaductPercent: 75, tunnelPercent: 3,
                noiseBarrier: .lowParapet, barrierHeightCentimetres: 110,
                riverSandbarPercent: 70, bankStyle: .concreteRevetment,
                hillReliefMetres: 10, windbreakSpacingMetres: 300
            ),
            Map3DCorridorBiomeProfile(
                biome: .taiwanEastRiftValley, regions: [.taiwan], calendar: .taiwanDoubleRice,
                cover: Map3DCorridorCoverMix(field: 45, orchard: 5, forest: 35, urban: 5, river: 10),
                trees: Map3DCorridorTreeMix(conifer: 15, broadleaf: 55, bamboo: 25, teaRow: 5),
                orchardCrop: .fruitTrees, terracedFieldPercent: 35,
                pierSpacingCentimetres: 3000, viaductPercent: 15, tunnelPercent: 10,
                noiseBarrier: .noBarrier, barrierHeightCentimetres: 0,
                riverSandbarPercent: 75, bankStyle: .riprap,
                hillReliefMetres: 1200, windbreakSpacingMetres: 0
            ),
            Map3DCorridorBiomeProfile(
                biome: .tokaidoFujiTeaHills, regions: [.jpNagoya, .jpTokyo], calendar: .japanSingleRice,
                cover: Map3DCorridorCoverMix(field: 30, orchard: 30, forest: 25, urban: 10, river: 5),
                trees: Map3DCorridorTreeMix(conifer: 45, broadleaf: 20, bamboo: 10, teaRow: 25),
                orchardCrop: .tea, terracedFieldPercent: 20,
                pierSpacingCentimetres: 1000, viaductPercent: 30, tunnelPercent: 15,
                noiseBarrier: .concreteWall, barrierHeightCentimetres: 200,
                riverSandbarPercent: 60, bankStyle: .riprap,
                hillReliefMetres: 300, windbreakSpacingMetres: 0
            ),
            Map3DCorridorBiomeProfile(
                biome: .tokaidoNobiKansaiUrban, regions: [.jpNagoya, .jpKansai], calendar: .japanSingleRice,
                cover: Map3DCorridorCoverMix(field: 30, orchard: 2, forest: 8, urban: 52, river: 8),
                trees: Map3DCorridorTreeMix(conifer: 20, broadleaf: 60, bamboo: 20, teaRow: 0),
                orchardCrop: .fruitTrees, terracedFieldPercent: 0,
                pierSpacingCentimetres: 1000, viaductPercent: 45, tunnelPercent: 5,
                noiseBarrier: .transparentPanel, barrierHeightCentimetres: 200,
                riverSandbarPercent: 25, bankStyle: .concreteRevetment,
                hillReliefMetres: 20, windbreakSpacingMetres: 0
            ),
            Map3DCorridorBiomeProfile(
                biome: .sanyoSetoInlandTunnel, regions: [.jpKansai, .jpSanyo], calendar: .japanSingleRice,
                cover: Map3DCorridorCoverMix(field: 20, orchard: 20, forest: 45, urban: 10, river: 5),
                trees: Map3DCorridorTreeMix(conifer: 40, broadleaf: 45, bamboo: 15, teaRow: 0),
                orchardCrop: .citrus, terracedFieldPercent: 30,
                pierSpacingCentimetres: 1000, viaductPercent: 20, tunnelPercent: 55,
                noiseBarrier: .concreteWall, barrierHeightCentimetres: 200,
                riverSandbarPercent: 20, bankStyle: .riprap,
                hillReliefMetres: 400, windbreakSpacingMetres: 0
            ),
            Map3DCorridorBiomeProfile(
                biome: .kyushuVolcanicValley, regions: [.fukuoka], calendar: .japanSingleRice,
                cover: Map3DCorridorCoverMix(field: 35, orchard: 10, forest: 40, urban: 10, river: 5),
                trees: Map3DCorridorTreeMix(conifer: 45, broadleaf: 35, bamboo: 15, teaRow: 5),
                orchardCrop: .tea, terracedFieldPercent: 40,
                pierSpacingCentimetres: 1000, viaductPercent: 25, tunnelPercent: 50,
                noiseBarrier: .concreteWall, barrierHeightCentimetres: 200,
                riverSandbarPercent: 30, bankStyle: .naturalBank,
                hillReliefMetres: 900, windbreakSpacingMetres: 0
            ),
        ]
    )
}
