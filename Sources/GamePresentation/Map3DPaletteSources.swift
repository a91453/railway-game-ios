// Decision 2501: the palette asked by the map's own types: the base map's
// covers and roads, the city's lots and the land cover grid. The colours are
// all in `Map3DPalette.swift`, which knows none of these.

extension Map3DPalette {
    /// The colour of the base map's land cover.
    static func cover(_ cover: Map3DBaseMap.Cover) -> UInt32 {
        switch cover {
        case .farmland: tone(of: Cover.farmland)
        case .grass: tone(of: Cover.grass)
        case .sand: tone(of: Cover.sand)
        case .wetland: tone(of: Cover.wetland)
        case .wood: tone(of: Cover.wood)
        case .park: tone(of: Cover.park)
        case .water: tone(of: Cover.water)
        }
    }

    /// The colour of the base map's roads.
    static func road(_ kind: Map3DBaseMap.RoadKind) -> UInt32 {
        switch kind {
        case .service: tone(of: Road.service)
        case .minor: tone(of: Road.minor)
        case .tertiary: tone(of: Road.tertiary)
        case .secondary: tone(of: Road.secondary)
        case .primary: tone(of: Road.primary)
        case .trunk: tone(of: Road.trunk)
        case .motorway: tone(of: Road.motorway)
        }
    }
}

extension Map3DPalette.GroundKind {
    /// A lot's ground: none for open ground, which draws its own park
    /// or field. Decision 1006: none for a lot with a house or two
    /// (``CitySkyline/thinFill``), whose ground is the land cover's.
    init?(_ lot: CitySkyline.Lot) {
        guard !lot.isOpenGround, lot.fill >= CitySkyline.thinFill else { return nil }
        self = lot.use == .residential && lot.density <= 2 ? .yard : .paved
    }

    /// Decision 811: the land cover's ground: none for the built-up
    /// land, water (the base map's lies on it) and what is not known.
    init?(_ cover: LandCoverGrid.Cover) {
        switch cover {
        case .forest: self = .forest
        case .cropland: self = .field
        case .shrubland, .grassland: self = .meadow
        case .bare: self = .bareGround
        case .wetland: self = .marsh
        case .unknown, .builtUp, .water: return nil
        }
    }
}
