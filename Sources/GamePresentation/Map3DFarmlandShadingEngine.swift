// Decision 1498 (TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC): the rules of
// ``Map3DFarmlandShadingSpec`` applied to one parcel or one 512 m chunk.
// Every answer follows from its inputs alone: no clock, no random draw.

/// How a parcel is drawn by day: its colours, its water's shine, its
/// bund's width and how opaque it is over the land cover's ground.
public struct FarmlandMaterialAppearance: Hashable, Sendable {
    public let zone: TaiwanFarmlandZone
    public let crop: TaiwanFarmlandCrop
    public let stage: TaiwanFarmlandSeasonStage
    public let fill: FarmlandSRGB
    public let bund: FarmlandSRGB
    /// 0...1000.
    public let waterSpecularPermille: Int
    public let bundWidthCentimetres: Int
    /// 0...1000.
    public let alphaPermille: Int

    /// The same parcel in `lighting`.
    public func lit(_ lighting: FarmlandLighting) -> FarmlandLitAppearance {
        FarmlandLitAppearance(
            lighting: lighting,
            fill: fill.scaled(permille: lighting.luminancePermille),
            bund: bund.scaled(permille: lighting.luminancePermille),
            waterSpecularPermille: waterSpecularPermille * lighting.specularPermille / 1000,
            alphaPermille: alphaPermille
        )
    }
}

/// A parcel's colours and shine in one light.
public struct FarmlandLitAppearance: Hashable, Sendable {
    public let lighting: FarmlandLighting
    public let fill: FarmlandSRGB
    public let bund: FarmlandSRGB
    public let waterSpecularPermille: Int
    public let alphaPermille: Int
}

/// A parcel as a chunk's plan sees it.
public struct FarmlandChunkParcel: Hashable, Sendable {
    public let id: Int
    public let confidenceBand: Int
    public let vertexCount: Int
    public let footprint: FarmlandExclusionRules.Footprint
    /// The nearest railway beside it, if any, and how far the parcel's
    /// nearest edge lies from that line's centre.
    public let rightOfWay: FarmlandExclusionRules.RightOfWay?
    public let edgeFromCentrelineMetres: Double

    public init(
        id: Int, confidenceBand: Int, vertexCount: Int,
        footprint: FarmlandExclusionRules.Footprint = .open,
        rightOfWay: FarmlandExclusionRules.RightOfWay? = nil, edgeFromCentrelineMetres: Double = .infinity
    ) {
        self.id = id
        self.confidenceBand = confidenceBand
        self.vertexCount = vertexCount
        self.footprint = footprint
        self.rightOfWay = rightOfWay
        self.edgeFromCentrelineMetres = edgeFromCentrelineMetres
    }
}

/// What the chunk's plan does with a parcel.
public struct FarmlandChunkPlacement: Hashable, Sendable {
    public enum Outcome: String, Sendable {
        /// Drawn with its own material.
        case shaded
        /// Left to the land cover's ground (``Map3DFarmlandShadingEngine/groundTintFallback``).
        case groundTint
        /// Not drawn: a building or landmark stands on it.
        case hidden
    }

    public enum Reason: String, Sendable {
        case underFootprint, overVertexCap, overChunkBudget
    }

    public let id: Int
    public let outcome: Outcome
    public let reason: Reason?
    /// How far the parcel's edge is pulled back from the railway.
    public let rightOfWayInsetMetres: Double
    /// Its triangles when shaded, else 0.
    public let triangles: Int
}

public enum Map3DFarmlandShadingEngine {
    /// The colour a parcel falls back to: the land cover's own field.
    public static let groundTintFallback: UInt32 = Map3DPalette.farm

    /// A region's and crop's twelve months, January first, before the
    /// western plain's winter flowers.
    public static func calendar(zone: TaiwanFarmlandZone, crop: TaiwanFarmlandCrop) -> [TaiwanFarmlandSeasonStage] {
        switch crop {
        case .tea: return Array(repeating: .evergreenTea, count: 12)
        case .orchard: return Array(repeating: .orchardCanopy, count: 12)
        case .paddy, .terrace:
            switch zone {
            case .westernDoubleCropPlain: return Map3DFarmlandShadingSpec.westernPaddyCalendar
            case .lanyangSingleCropPlain: return Map3DFarmlandShadingSpec.lanyangPaddyCalendar
            case .eastRiftAndFoothillTerrace: return Map3DFarmlandShadingSpec.eastTerraceCalendar
            }
        }
    }

    /// The stage of a parcel of `crop` in `zone` in `month` (1...12): on
    /// the western plain a ploughed field whose seed is a multiple of
    /// ``Map3DFarmlandShadingSpec/westernWinterFlowerSeedModulus`` is in
    /// flower.
    public static func stage(zone: TaiwanFarmlandZone, crop: TaiwanFarmlandCrop, month: Int, colorSeed: Int) -> TaiwanFarmlandSeasonStage {
        let months = calendar(zone: zone, crop: crop)
        let index = (min(max(month, 1), 12)) - 1
        let found = months[index]
        if found == .tilledFallow, zone == .westernDoubleCropPlain,
           colorSeed % Map3DFarmlandShadingSpec.westernWinterFlowerSeedModulus == 0 {
            return .flowerBloom
        }
        return found
    }

    /// The twelve stages of one parcel, January first.
    public static func seasonTable(zone: TaiwanFarmlandZone, crop: TaiwanFarmlandCrop, colorSeed: Int) -> [TaiwanFarmlandSeasonStage] {
        (1...12).map { stage(zone: zone, crop: crop, month: $0, colorSeed: colorSeed) }
    }

    /// The fill of a stage for `colorSeed` (0...15): the seed's low two
    /// bits pick the tone, its high two bits the step, so all sixteen
    /// differ and next seeds never share a tone.
    public static func fill(_ stage: TaiwanFarmlandSeasonStage, colorSeed: Int, month: Int) -> FarmlandSRGB {
        let seed = colorSeed & 15
        let tone = Map3DFarmlandShadingSpec.tones(stage)[seed & 3]
        var step = Map3DFarmlandShadingSpec.seedSteps[seed >> 2]
        if stage == .evergreenTea { step += Map3DFarmlandShadingSpec.teaMonthStep(month) }
        return tone.nudged(step)
    }

    public static func waterSpecularPermille(_ stage: TaiwanFarmlandSeasonStage, colorSeed: Int) -> Int {
        let specular = Map3DFarmlandShadingSpec.specular(stage)
        return specular.base + (colorSeed & 3) * specular.step
    }

    public static func bundWidthCentimetres(zone: TaiwanFarmlandZone, crop: TaiwanFarmlandCrop, areaSquareMetres: Int) -> Int {
        let spec = Map3DFarmlandShadingSpec.self
        var width = spec.bundBaseCentimetres(zone) + spec.bundCropCentimetres(crop)
        if areaSquareMetres < spec.smallParcelSquareMetres {
            width -= 10
        } else if areaSquareMetres >= spec.largeParcelSquareMetres {
            width += 20
        } else if areaSquareMetres >= spec.mediumParcelSquareMetres {
            width += 10
        }
        return min(max(width, spec.bundWidthRange.lowerBound), spec.bundWidthRange.upperBound)
    }

    public static func alphaPermille(confidenceBand: Int) -> Int {
        let bands = Map3DFarmlandShadingSpec.alphaPermilleByBand
        return bands[min(max(confidenceBand, 0), bands.count - 1)]
    }

    /// A parcel in `zone` by day.
    public static func appearance(zone: TaiwanFarmlandZone, parcel: FTWFieldParcel) -> FarmlandMaterialAppearance {
        let crop = parcel.crop
        let season = stage(zone: zone, crop: crop, month: parcel.month, colorSeed: parcel.colorSeed)
        return FarmlandMaterialAppearance(
            zone: zone,
            crop: crop,
            stage: season,
            fill: fill(season, colorSeed: parcel.colorSeed, month: parcel.month),
            bund: Map3DFarmlandShadingSpec.bundSoil(season),
            waterSpecularPermille: waterSpecularPermille(season, colorSeed: parcel.colorSeed),
            bundWidthCentimetres: bundWidthCentimetres(zone: zone, crop: crop, areaSquareMetres: parcel.areaSquareMetres),
            alphaPermille: alphaPermille(confidenceBand: parcel.confidenceBand)
        )
    }

    /// How far a parcel's edge `edgeFromCentrelineMetres` from a line's
    /// centre is pulled back to clear `rightOfWay`.
    public static func rightOfWayInsetMetres(_ rightOfWay: FarmlandExclusionRules.RightOfWay?, edgeFromCentrelineMetres: Double) -> Double {
        guard let rightOfWay else { return 0 }
        return max(0, rightOfWay.clearanceMetres - edgeFromCentrelineMetres)
    }

    /// One 512 m chunk's parcels, in the order given: those under a
    /// building or landmark hidden, those over the vertex cap left to the
    /// ground, then, while the rest pass the chunk's triangle budget, the
    /// least sure left to the ground first (the larger first within a
    /// band, then by id).
    public static func planChunk(_ parcels: [FarmlandChunkParcel]) -> [FarmlandChunkPlacement] {
        let rules = FarmlandExclusionRules.self
        var outcome: [FarmlandChunkPlacement.Outcome] = []
        var reason: [FarmlandChunkPlacement.Reason?] = []
        var cost: [Int] = []
        for parcel in parcels {
            let triangles = rules.triangles(vertexCount: parcel.vertexCount)
            cost.append(triangles)
            if !parcel.footprint.drawsParcel {
                outcome.append(.hidden)
                reason.append(.underFootprint)
            } else if parcel.vertexCount > rules.maxVerticesPerParcel || triangles == 0 {
                outcome.append(.groundTint)
                reason.append(.overVertexCap)
            } else {
                outcome.append(.shaded)
                reason.append(nil)
            }
        }
        var total = 0
        for index in parcels.indices where outcome[index] == .shaded { total += cost[index] }
        if total > rules.maxTrianglesPerChunk {
            let order = parcels.indices.filter { outcome[$0] == .shaded }.sorted { a, b in
                let pa = parcels[a], pb = parcels[b]
                if pa.confidenceBand != pb.confidenceBand { return pa.confidenceBand < pb.confidenceBand }
                if cost[a] != cost[b] { return cost[a] > cost[b] }
                return pa.id < pb.id
            }
            for index in order where total > rules.maxTrianglesPerChunk {
                outcome[index] = .groundTint
                reason[index] = .overChunkBudget
                total -= cost[index]
            }
        }
        return parcels.indices.map { index in
            let parcel = parcels[index]
            let shaded = outcome[index] == .shaded
            return FarmlandChunkPlacement(
                id: parcel.id,
                outcome: outcome[index],
                reason: reason[index],
                rightOfWayInsetMetres: shaded
                    ? rightOfWayInsetMetres(parcel.rightOfWay, edgeFromCentrelineMetres: parcel.edgeFromCentrelineMetres)
                    : 0,
                triangles: shaded ? cost[index] : 0
            )
        }
    }
}
