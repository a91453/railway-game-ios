import GameCore

// Decision 799: what the 3D map draws differently on a map of the far
// north (Rovaniemi's, decision 789): the ground under snow, and the track
// at Finland's gauge. Only what is drawn changes, and both come from where
// the map is (its anchor), so no save records either and every other map
// is drawn as before.

/// Decision 799: the gauge the 3D map lays its rails at.
public enum Map3DTrackGauge {
    /// Taiwan's 1,067 mm, which every map was drawn at.
    public static let cape: Float = 1.067
    /// Finland's 1,524 mm.
    public static let finnish: Float = 1.524

    /// The gauge of `world`'s map, metres: Finland's on a map anchored in
    /// Finland, else Taiwan's (a map with no anchor, the generated ones,
    /// too).
    public static func metres(world: GameWorld) -> Float {
        Map3DRegionLook(world: world).gauge
    }

    /// Finland within 59.5–70.2° N and 19.0–31.6° E (decision 802:
    /// ``Map3DRegionLook/init(anchor:)``).
    static func metres(anchor: GeoAnchor) -> Float {
        Map3DRegionLook(anchor: anchor).gauge
    }

    /// A rail gauge, metres.
    static func metres(_ rail: RailGauge) -> Float {
        Float(rail.millimetres) / 1_000
    }

    /// Decision 984: the gauges the rails of track of `gauge` are laid
    /// at, metres, widest first, on a map drawn at `map`
    /// (``Map3DRegionLook/gauge``): its own rail gauges (decision 970),
    /// but the map's for track of the gauge nothing sets
    /// (``TrackGauge/default``), so Finland's map still draws such track
    /// at 1,524 mm (decision 799). More than one for the three-rail track
    /// an old save's conversion lays: each gauge's two rails, about the
    /// one centre line the trains of either are drawn on.
    static func drawn(_ gauge: TrackGauge, map: Float) -> [Float] {
        guard gauge != .default else { return [map] }
        return gauge.sortedRails.reversed().map(metres)
    }

    /// Decision 984: the same for the track of a real line the player has
    /// not bought, by its system as ``TrackGauge/ofRealLine(_:)`` knows it
    /// (`tra_sched`, `mrt`, `hkmtr`); the map's for a system it does not.
    static func drawn(realLine system: String, map: Float) -> [Float] {
        TrackGauge.ofRealLine(system).map { drawn($0, map: map) } ?? [map]
    }
}

/// Decision 2582 (H2 + H10): soft miniature palette tones for Rovaniemi's
/// snow-free seasons (June–August midnight-sun summer and September Arctic
/// *ruska*), kept inside ``Map3DPalette`` per decision 891 so tracks, roads,
/// and trains stay crisp against the ground.
extension Map3DPalette {
    // Rovaniemi midnight-sun summer (June–August): cool Nordic tundra & boreal forest greens.
    public static let nordicSummerGround = Map3DColor.rgb(0xDDE9D4)
    public static let nordicSummerGrass = Map3DColor.rgb(0xCFE4BE)
    public static let nordicSummerPark = Map3DColor.rgb(0xBDD9B0)
    public static let nordicSummerYard = Map3DColor.rgb(0xD4E6C5)
    public static let nordicSummerForestFloor = Map3DColor.rgb(0xC4DEC9)
    public static let nordicSummerWood = Map3DColor.rgb(0xA9D2BE)
    public static let nordicSummerWetland = Map3DColor.rgb(0xC6DDD6)

    // Rovaniemi Arctic autumn ruska (September): warm lichen-ochre & bilberry-russet tundra.
    public static let nordicRuskaGround = Map3DColor.rgb(0xE5D7B8)
    public static let nordicRuskaGrass = Map3DColor.rgb(0xDFC699)
    public static let nordicRuskaPark = Map3DColor.rgb(0xD4B28E)
    public static let nordicRuskaYard = Map3DColor.rgb(0xE2D1AE)
    public static let nordicRuskaForestFloor = Map3DColor.rgb(0xCFC7A6)
    public static let nordicRuskaWood = Map3DColor.rgb(0xBEB998)
    public static let nordicRuskaWetland = Map3DColor.rgb(0xC9C2B0)
    public static let nordicRuskaEmbankment = Map3DColor.rgb(0xB6A278)
    /// Lapland birch gold and bilberry russet for September ruska tree crowns.
    public static let nordicRuskaBirch = Map3DColor.rgb(0xD9A53C)
    public static let nordicRuskaBerry = Map3DColor.rgb(0xC8643C)
}

/// Decision 799 & 2582 (H2 + H10): the seasonal ground of a northern map
/// (anchored north of 60° N, e.g. Rovaniemi). Only what is drawn changes;
/// GameCore's `GeoAnchor.isUnderSnow` stays untouched.
/// - October–May (``Season/snow``): decision 799/833 snow-covered ground,
///   frozen matte ice (``ice``) and frosted trees (``Map3DSnowTrees``).
/// - June–August (``Season/summer``): snow-free midnight-sun Nordic tundra
///   and conifer-forest greens, liquid rippling water, and rainfall.
/// - September (``Season/ruska``): Arctic autumn *ruska* warm gold-ochre and
///   bilberry-russet tundra, liquid water, autumn birch/shrub crowns, and rainfall.
public enum Map3DSnowGround {
    /// Decision 2582 (H2 + H10): the presentation-layer ground season of a
    /// northern map (≥ 60° N) by calendar month.
    public enum Season: String, CaseIterable, Hashable, Sendable {
        /// October through May: snow ground, frozen rivers/lakes, snowfall.
        case snow
        /// June through August: midnight-sun snow-free Nordic tundra/conifer green, rainfall.
        case summer
        /// September: Arctic autumn *ruska* warm ochre/russet tundra, rainfall.
        case ruska

        /// Whether snow covers the ground and precipitation falls as snow.
        public var hasSnow: Bool { self == .snow }

        /// Maps calendar `month` (`1...12`) to the northern ground season.
        public static func forMonth(_ month: Int) -> Season {
            switch month {
            case 6...8: .summer
            case 9: .ruska
            default: .snow
            }
        }
    }

    /// Calendar month (`1...12`) at game second `second`.
    public static func month(atGameSecond second: Int64) -> Int {
        GameDate(day: GameDate.floorDivide(second, GameTime.secondsPerDay)).month
    }

    /// The presentation-layer northern season of `world`, or `nil` on maps
    /// south of 60° N (Taiwan, Hong Kong, Kyushu, Kansai) and made-up maps.
    public static func season(of world: GameWorld) -> Season? {
        guard Map3DRegionLook(world: world).snow else { return nil }
        return Season.forMonth(month(atGameSecond: world.clock.now.seconds))
    }

    /// Whether a map of `region` draws winter snow at game second `second`
    /// (Finland in October–May; `false` in June–September and in every other region).
    public static func hasSnow(region: Map3DStreetRegion, gameSecond second: Int64) -> Bool {
        region == .finland && Season.forMonth(month(atGameSecond: second)).hasSnow
    }

    /// Whether `world`'s map is currently drawn under snow in the 3D view:
    /// anchored north of 60° N and in the October–May snow season.
    public static func covers(_ world: GameWorld) -> Bool {
        season(of: world)?.hasSnow ?? false
    }

    /// Open snow, the brightest ground: the palette's pavement white.
    public static let field = Map3DPalette.sidewalk
    /// A wood under snow: halfway from the palette's wood to its ground
    /// (#D1E6E0). New with decision 799.
    public static let wood = Map3DColor.rgb(0xD1E6E0)

    /// What each of the ground's colours is drawn as under snow.
    static let colours: [UInt32: UInt32] = {
        // The fields and the grass are one colour today.
        var map: [UInt32: UInt32] = [:]
        for green in [Map3DPalette.farm, Map3DPalette.cover(.grass), Map3DPalette.park] { map[green] = field }
        map[Map3DPalette.cover(.sand)] = Map3DPalette.ground
        map[Map3DPalette.cover(.wood)] = wood
        // The grass banks of the track's bed: the lots' pale paving, so
        // the bed still stands off the snow beside it.
        map[Map3DPalette.embankment] = Map3DPalette.paved
        // The corners where the lots' grounds meet (decision 720), the
        // yards as plain ground. Two mixes of one colour give the first's.
        let all = Map3DPalette.GroundKind.allCases
        func snowed(_ kind: Map3DPalette.GroundKind) -> Map3DPalette.GroundKind { kind == .yard ? .plain : kind }
        for a in all { for b in all { for c in all { for d in all {
            let from = Map3DPalette.ground(mixing: [a, b, c, d]), to = Map3DPalette.ground(mixing: [a, b, c, d].map(snowed))
            if from != to, map[from] == nil { map[from] = to }
        } } } }
        return map
    }()

    /// Builds a colour remapping table for a snow-free northern season,
    /// including all 4-corner blends of `Map3DPalette.groundMixes`.
    private static func makeGroundColours(
        plain: UInt32,
        yard: UInt32,
        forest: UInt32,
        fieldGrass: UInt32,
        park: UInt32,
        wood: UInt32,
        wetland: UInt32,
        embankment: UInt32? = nil
    ) -> [UInt32: UInt32] {
        func mapped(_ kind: Map3DPalette.GroundKind) -> UInt32 {
            switch kind {
            case .plain: plain
            case .yard: yard
            case .paved, .bareGround: Map3DPalette.paved
            case .forest: forest
            case .field, .meadow: fieldGrass
            case .marsh: wetland
            }
        }
        func mix4(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) -> UInt32 {
            let r = ((a & 0xFF) + (b & 0xFF) + (c & 0xFF) + (d & 0xFF) + 2) / 4
            let g = (((a >> 8) & 0xFF) + ((b >> 8) & 0xFF) + ((c >> 8) & 0xFF) + ((d >> 8) & 0xFF) + 2) / 4
            let bl = (((a >> 16) & 0xFF) + ((b >> 16) & 0xFF) + ((c >> 16) & 0xFF) + ((d >> 16) & 0xFF) + 2) / 4
            return r | (g << 8) | (bl << 16) | 0xFF00_0000
        }
        var map: [UInt32: UInt32] = [:]
        map[Map3DPalette.ground] = plain
        map[Map3DPalette.yard] = yard
        map[Map3DPalette.forestFloor] = forest
        map[Map3DPalette.farm] = fieldGrass
        map[Map3DPalette.cover(.grass)] = fieldGrass
        map[Map3DPalette.park] = park
        map[Map3DPalette.cover(.wood)] = wood
        map[Map3DPalette.cover(.wetland)] = wetland
        if let embankment { map[Map3DPalette.embankment] = embankment }
        let all = Map3DPalette.GroundKind.allCases
        for a in all {
            for b in all {
                for c in all {
                    for d in all {
                        let from = Map3DPalette.ground(mixing: [a, b, c, d])
                        let to = mix4(mapped(a), mapped(b), mapped(c), mapped(d))
                        if from != to, map[from] == nil { map[from] = to }
                    }
                }
            }
        }
        return map
    }

    /// Decision 2582 (H2): Rovaniemi midnight-sun summer (June–August) ground colours.
    static let summerColours: [UInt32: UInt32] = makeGroundColours(
        plain: Map3DPalette.nordicSummerGround,
        yard: Map3DPalette.nordicSummerYard,
        forest: Map3DPalette.nordicSummerForestFloor,
        fieldGrass: Map3DPalette.nordicSummerGrass,
        park: Map3DPalette.nordicSummerPark,
        wood: Map3DPalette.nordicSummerWood,
        wetland: Map3DPalette.nordicSummerWetland
    )

    /// Decision 2582 (H2): Rovaniemi September *ruska* warm autumn tundra colours.
    static let ruskaColours: [UInt32: UInt32] = makeGroundColours(
        plain: Map3DPalette.nordicRuskaGround,
        yard: Map3DPalette.nordicRuskaYard,
        forest: Map3DPalette.nordicRuskaForestFloor,
        fieldGrass: Map3DPalette.nordicRuskaGrass,
        park: Map3DPalette.nordicRuskaPark,
        wood: Map3DPalette.nordicRuskaWood,
        wetland: Map3DPalette.nordicRuskaWetland,
        embankment: Map3DPalette.nordicRuskaEmbankment
    )

    /// Decision 833: the rivers and lakes frozen over: the palette's
    /// wetland blue-grey (``Map3DPalette/cover(_:)``'s `.wetland`), the
    /// frozen bog's, a step darker than the snow beside it, so the ice
    /// still reads as water under snow. Matte: it takes no ripples and
    /// mirrors no sky (``Map3DVertex/ice``).
    public static let ice = Map3DPalette.cover(.wetland)

    /// `mesh`'s ground under winter snow. Decision 833: and its water frozen
    /// (``ice``).
    static func cover(_ mesh: inout Map3DMesh) {
        cover(&mesh, season: .snow)
    }

    /// Decision 2582 (H2): restyles `mesh`'s northern ground for `season`:
    /// - `.snow`: freezes water to matte ice and applies winter snow whites.
    /// - `.summer`: keeps water liquid and applies Nordic tundra/conifer greens
    ///   to upward-facing ground/cover vertices.
    /// - `.ruska`: keeps water liquid and applies warm autumn ochre/russet
    ///   tundra colours to upward-facing ground/cover vertices.
    public static func cover(_ mesh: inout Map3DMesh, season: Season) {
        if season == .snow {
            var last: (from: UInt32, to: UInt32)?
            mesh.restyleVertices { vertex in
                if vertex.layer == Map3DVertex.water {
                    vertex.color = (ice & 0x00FF_FFFF) | (vertex.color & 0xFF00_0000)
                    vertex.layer = Map3DVertex.ice
                    // Decision 2259: no shallows and no foam under it.
                    vertex.u = 0
                    return
                }
                let from = vertex.color
                if let last, last.from == from {
                    vertex.color = last.to
                } else {
                    let to = colours[from | 0xFF00_0000].map { ($0 & 0x00FF_FFFF) | (from & 0xFF00_0000) } ?? from
                    vertex.color = to
                    last = (from, to)
                }
            }
            return
        }
        let table = season == .summer ? summerColours : ruskaColours
        var last: (from: UInt32, to: UInt32)?
        mesh.restyleVertices { vertex in
            guard vertex.ny > 0.25, vertex.layer == Map3DVertex.plain || vertex.surface == .grass else { return }
            let from = vertex.color
            if let last, last.from == from {
                vertex.color = last.to
            } else {
                let to = table[from | 0xFF00_0000].map { ($0 & 0x00FF_FFFF) | (from & 0xFF00_0000) } ?? from
                vertex.color = to
                last = (from, to)
            }
        }
    }
}

/// Decision 833 & 2582: the trees of a northern map through its seasons.
/// In winter (``Map3DSnowGround/Season/snow``), each tree's, bush's and
/// conifer's green is taken part of the way to snow white: conifers least,
/// broadleaf/birch further, bushes most. In summer (``.summer``), trees keep
/// their lush greens. In September *ruska* (``.ruska``), broadleaf birches
/// turn golden and low shrubs turn berry-russet while conifers stay spruce green.
public enum Map3DSnowTrees {
    /// How far toward the snow's white each kind of tree's green goes.
    public static let coniferShare: Float = 0.45
    public static let broadleafShare: Float = 0.62
    public static let bushShare: Float = 0.75
    /// Decision 2582: how far broadleaf birches and low berry shrubs turn
    /// toward autumn tones during September *ruska*.
    public static let ruskaBroadleafShare: Float = 0.55
    public static let ruskaBushShare: Float = 0.55

    /// The share for each model of ``Map3DModelCatalog/standard`` that is
    /// a tree: the street tree's (also the woods' broadleaf), the
    /// conifers' and the bushes'.
    static let shares: [Int: Float] = {
        var shares: [Int: Float] = [:]
        let catalog = Map3DModelCatalog.standard
        if let tree = catalog.index(of: Map3DProp.tree.modelName) { shares[tree] = broadleafShare }
        for conifer in Map3DSceneryProp.conifers {
            if let index = catalog.index(of: conifer.modelName) { shares[index] = coniferShare }
        }
        for bush in [Map3DSceneryProp.bushes, .bushesLarge] {
            if let index = catalog.index(of: bush.modelName) { shares[index] = bushShare }
        }
        return shares
    }()

    /// September *ruska* tint targets for broadleaf birches and low berry shrubs
    /// (conifers stay evergreen spruce).
    static let ruskaTargets: [Int: (colour: UInt32, share: Float)] = {
        var targets: [Int: (colour: UInt32, share: Float)] = [:]
        let catalog = Map3DModelCatalog.standard
        if let tree = catalog.index(of: Map3DProp.tree.modelName) {
            targets[tree] = (Map3DPalette.nordicRuskaBirch, ruskaBroadleafShare)
        }
        for bush in [Map3DSceneryProp.bushes, .bushesLarge] {
            if let index = catalog.index(of: bush.modelName) {
                targets[index] = (Map3DPalette.nordicRuskaBerry, ruskaBushShare)
            }
        }
        return targets
    }()

    /// `props` with their trees under winter snow.
    static func cover(_ props: [Map3DInstance]) -> [Map3DInstance] {
        props.map { prop in
            guard let share = shares[prop.model] else { return prop }
            return tinted(prop, toward: Map3DSnowGround.field, share: share)
        }
    }

    /// Decision 2582: `props` styled for northern `season` (frosted in `.snow`,
    /// unfrosted summer greens in `.summer`, golden birch & berry-russet shrubs
    /// in `.ruska`).
    public static func cover(_ props: [Map3DInstance], season: Map3DSnowGround.Season) -> [Map3DInstance] {
        switch season {
        case .snow:
            return cover(props)
        case .summer:
            return props
        case .ruska:
            return props.map { prop in
                guard let target = ruskaTargets[prop.model] else { return prop }
                return tinted(prop, toward: target.colour, share: target.share)
            }
        }
    }

    private static func tinted(_ prop: Map3DInstance, toward colour: UInt32, share: Float) -> Map3DInstance {
        func channel(_ value: Float, _ shift: UInt32) -> Float {
            let target = Float((colour >> shift) & 0xFF) / 255
            return value + (target - value) * share
        }
        var styled = Map3DInstance(
            model: prop.model,
            transform: prop.transform,
            stripe: (channel(prop.stripe.0, 0), channel(prop.stripe.1, 8), channel(prop.stripe.2, 16))
        )
        styled.group = prop.group
        styled.lit = prop.lit
        styled.livery = prop.livery
        return styled
    }
}
