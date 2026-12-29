import GameCore

// Decision 610 (FACADE-REAL, NEXT_PRIORITIES §24.6 7a): the real
// buildings' outlines (decisions 239 and 389, some 1.96 million) close up
// on the side that looks onto a street: arcade pillars (騎樓), window
// grilles (鐵窗), air conditioners, blade signs (直式招牌) and rooftop rooms
// (頂樓加蓋). Decision 267's parts and colours, on the walls decision 352
// finds facing a street (`adWalls`, `facesStreet`), in sizes and shares from
// the Taipei streetscape notes of hebe13579/slop-taipei (MIT; §c.1, §c.8,
// §c.12 below). No models made by hand; the same every time for the same
// building (seeded where it stands on the map).
//
// Decision 1392: the shopfronts set back in the ground floor's frame: at
// each bay a fascia (門楣) in the colours of the shop whose projecting sign
// (upright, square or round) hangs beside it, the shop's window or its
// rolling shutter on the wall behind, a warm light along its top; and an old
// town's narrow fronts: a shophouse or house of up to five storeys on a
// street wall of at most 30 m in bays of 3.2–4.2 m (a 透天厝's frontage), the
// arcade's pillars that much closer, where larger lots and towers keep 5 m.
//
// Decision 2000: Taiwan's shopfronts in narrow, middling and wide units side
// by side, one shop each: its own awning, lit, dim or shuttered, its window
// standing out beside a dark doorway set back in the wall. The idea of units
// of different widths and the awnings' share of each colour are
// hebe13579/slop-taipei's (MIT, Copyright (c) 2026 Mr.doob); no code of it.

/// Decision 610: when the 3D map draws the real buildings' street fronts.
public enum Map3DRealFacade {
    /// Whether the map draws them: not when it draws fewer pixels (Battery
    /// Saver, Low Power Mode or a hot phone, ``Map3DQuality/plan(lowPower:heat:)``)
    /// nor on the lowest tier's rungs, where an older device starts and
    /// memory running short steps down to (decision 417's ``Map3DLoadGovernor/relieve()``).
    public static func draws(quality: Map3DQuality, lowPower: Bool, heat: Map3DQuality.Heat, tier: Map3DDeviceTier?) -> Bool {
        guard let tier, tier > .lower else { return false }
        return !quality.plan(lowPower: lowPower, heat: heat).fewerPixels
    }

    /// Decision 610 續 (review L12-1): whether the map may ever draw them
    /// on this device with this 3D look: only above the lowest tier, the
    /// highest rung it climbs to (``Map3DQuality/tier(device:)``). The scene
    /// is built without them when not, so their memory is not kept; Low
    /// Power Mode and heat change while the map is open, so they only stop
    /// the drawing (``draws(quality:lowPower:heat:tier:)``).
    public static func mayDraw(quality: Map3DQuality, device: Map3DDeviceTier?) -> Bool {
        guard let tier = quality.tier(device: device) else { return false }
        return tier > .lower
    }

    /// Decision 610 續 (review L12-2): the most chunks' street fronts the
    /// 3D map puts on the GPU in one frame (each at most some 0.9 MB).
    public static let uploadsAFrame = 2

    /// A shopfront's bay along a street wall (§c.1: columns 4–6 m apart).
    static let bay: Float = 5
    /// The most bays a wall is given, and walls a building.
    static let mostBays = 24
    static let mostWalls = 4
    /// The lowest floors above the ground floor that get grilles and air
    /// conditioners: a walk-up's (§c.12's 1970s–90s four- and five-storey
    /// homes); a tower's upper floors are seen from far below.
    static let floorsDrawn = 3
    /// §c.12: a grille on 50–70% of a home's windows.
    static let grilleShare: Float = 0.6
    /// An air conditioner under most windows without one.
    static let conditionerShare: Float = 0.2
    /// §c.8: 0–2 blade signs a shopfront.
    static let signShare: Float = 0.55
    /// Decision 2388: the same at the most a station's commerce lifts it.
    static let liftedSignShare: Float = 0.9
    /// The light along a shop window's top, metres deep, and decision
    /// 2388's at the most: a chunk's fronts are as many as its budget holds
    /// either way, so by a station's commerce each one shines more.
    static let lightBand: Float = 0.2
    static let liftedLightBand: Float = 0.4
    /// §c.12: a rooftop room on 30–50% of older walk-ups.
    static let roomShare: Float = 0.4
    /// Decision 1392: an old town's narrow bay, metres (a 透天厝's 3.2–4.2 m
    /// frontage), on a shophouse or house of at most ``fineMostStoreys``
    /// on a street wall at most ``fineLongestWall`` long.
    static let fineBay: ClosedRange<Float> = 3.2...4.2
    static let fineMostStoreys = 5
    static let fineLongestWall: Float = 30
    /// Decision 1392: a shopfront behind a rolling shutter (鐵捲門) at one in
    /// five bays.
    static let shutterShare: Float = 0.2
    /// Decision 1392: how far the shopfront's frame (the arcade's pillars
    /// and fascia, or the fascia alone) stands out of the wall it is set
    /// back behind, and the fascia's height, metres.
    static let arcadeFrame: Float = 0.5
    static let fasciaFrame: Float = 0.35
    static let fasciaHeight: Float = 0.6
    /// Decision 1392: the shop's light, rolling shutter and painted front
    /// (``Map3DPalette``).
    static let shopLight = Map3DPalette.shopLight
    static let shutterGrey = Map3DPalette.shutterGrey
    static let shopInterior = Map3DPalette.shopInterior

    /// Decision 1392: whether a building of `kind` and `storeys` whose
    /// longest street wall is `longestWall` long has an old town's narrow
    /// fronts.
    static func isFineGrain(kind: Map3DScene.Builder.RealKind, storeys: Int, longestWall: Float) -> Bool {
        switch kind {
        case .shophouse, .house: storeys <= fineMostStoreys && longestWall <= fineLongestWall
        default: false
        }
    }

    /// Decision 1392: the bays along a street wall `length` long: an old
    /// town's narrow ones (``fineBay``, its width by `share`) or ``bay``'s.
    static func bays(along length: Float, fine: Bool, share: Float) -> Int {
        let share = min(max(share, 0), 1)
        let width = fine ? fineBay.lowerBound + (fineBay.upperBound - fineBay.lowerBound) * share : bay
        return min(mostBays, max(1, Int((length / width).rounded())))
    }

    /// Decision 2000: the share of Taiwan's real homes of two to five
    /// storeys whose use the data does not tell that are drawn over a shop
    /// (透天店屋): most on a main street, a few on a lane.
    static let mainStreetShopShare: Float = 0.85
    static let laneShopShare: Float = 0.12
    /// Decision 2388: the most of Japan's homes of two storeys and up over
    /// a shop, by a station's mall; none without commerce.
    static let japaneseShopShare: Float = 0.4

    /// Decision 2000: a shop's stretch of a street wall: from `start`
    /// metres along it, `width` wide.
    struct ShopUnit: Equatable, Sendable {
        let start: Float
        let width: Float
    }

    /// Decision 2000: a Taiwanese shop's width, narrow, middling or wide
    /// (metres), with its share of the shops: a large building's, and an
    /// old town's narrow fronts' (``isFineGrain(kind:storeys:longestWall:)``).
    static let unitWidths: [(width: Float, share: Float)] = [(3.4, 0.35), (5, 0.40), (7.6, 0.25)]
    static let fineUnitWidths: [(width: Float, share: Float)] = [(3.1, 0.35), (3.8, 0.40), (4.8, 0.25)]

    /// Decision 2000: the shops along a street wall `length` long, each one's
    /// width chosen by `random` (its number along the wall), stretched or
    /// drawn in together to fill the wall from end to end; at most
    /// ``mostBays``.
    static func shopUnits(along length: Float, fine: Bool, random: (Int) -> Float) -> [ShopUnit] {
        let choices = fine ? fineUnitWidths : unitWidths
        var widths: [Float] = [], total: Float = 0
        while widths.count < mostBays {
            var roll = min(max(random(widths.count), 0), 0.999_9), width = choices[choices.count - 1].width
            for choice in choices {
                if roll < choice.share { width = choice.width; break }
                roll -= choice.share
            }
            // The last one only where at least half of it fits.
            guard widths.isEmpty || length - total >= width / 2 else { break }
            widths.append(width)
            total += width
            if total >= length { break }
        }
        let stretch = length / total
        var units: [ShopUnit] = [], start: Float = 0
        for width in widths {
            units.append(ShopUnit(start: start, width: width * stretch))
            start += width * stretch
        }
        return units
    }

    /// Decision 2000: how a shop stands this hour: open under its whole
    /// light, open under one small lamp, or behind its shutter.
    enum ShopState: CaseIterable, Sendable {
        case bright, dim, shuttered

        /// By a number from 0 to 1: half bright, 28% dim, 22% shuttered.
        /// Decision 2388: by a station's commerce more of them open, by
        /// `lift` (0 to 1): 90% bright and none shuttered at its most.
        static func pick(_ share: Float, lift: Float = 0) -> ShopState {
            share < 0.50 + 0.40 * lift ? .bright : share < 0.78 + 0.22 * lift ? .dim : .shuttered
        }
    }

    /// Decision 2000: the share of shops with an awning (遮雨棚), and its
    /// plain colours by weight: red, green, orange, blue, dark grey, each a
    /// slot the palette already has.
    static let awningShare: Float = 0.5
    static let awnings: [(color: UInt32, weight: Float)] = [
        (Map3DPalette.tinAwnings[2], 35), (Map3DPalette.tinAwnings[1], 30), (Map3DPalette.containers[3], 13),
        (Map3DPalette.tinAwnings[0], 12), (Map3DPalette.slateRoofTile, 10),
    ]

    /// Decision 2000: an awning's colour by a number from 0 to 1.
    static func awning(_ share: Float) -> UInt32 {
        var roll = min(max(share, 0), 0.999_9) * awnings.reduce(0) { $0 + $1.weight }
        for awning in awnings {
            if roll < awning.weight { return awning.color }
            roll -= awning.weight
        }
        return awnings[0].color
    }

    /// Decision 2000: how far an awning reaches past its shop's frame (with
    /// an arcade's frame, as far out as the longest blade sign), how much it
    /// falls, its hanging edge, and the least headroom under it, metres.
    static let awningDepth: Float = 0.9
    static let awningDrop: Float = 0.32
    static let awningEdge: Float = 0.2
    static let awningHeadroom: Float = 2.2
    /// Decision 2000: a shop's doorway, how far its window stands out beside
    /// it, and the narrowest window left beside one, metres.
    static let doorWidth: Float = 1.1
    static let windowOut: Float = 0.18
    static let leastWindow: Float = 1.2
    static let doorway = Map3DPalette.dark

    /// Decision 2000: how far a Taiwanese window's grille stands out of its
    /// wall, metres: a flat one (平面式鐵窗), drawn as its face and top alone.
    static let flatGrille: Float = 0.16

    /// The most triangles of street fronts a chunk holds: two thirds of
    /// decision 267's closest detail's busiest chunk round Banqiao
    /// (15,534), so the two together stay under twice it. Over it, a
    /// chunk keeps its buildings' fronts in the order of a number seeded
    /// where each stands (``Map3DScene/Builder/facadeRank``), whatever
    /// order they were built in, so a chunk built alone (decision 358)
    /// keeps the same ones.
    public static let chunkBudget = 10_000
    /// §c.12: grilles' dark grey-green metal.
    static let grille = Map3DColor.rgb(0x4A544E)
    /// §c.12: a rooftop room's corrugated walls, pale green, grey or white.
    static let roomWalls: [UInt32] = [Map3DColor.rgb(0xC6D6C3), Map3DColor.rgb(0xCDD0CC), Map3DColor.rgb(0xE6E5DE)]
}

extension Map3DScene.Builder {
    /// Decision 976: the real buildings' street fronts, kept while the
    /// scene is built (``LayerStates/facades``).
    struct FacadeState {
        /// Decision 610: each chunk's buildings' street fronts as built, with
        /// the number they are kept by (``addFacadeParts()``); decision
        /// 2388: and their words, hung only where the front is kept.
        var facadeParts: [ChunkKey: [(rank: Float, mesh: Map3DMesh, signs: [Map3DSign])]] = [:]
        /// Decision 817: each chunk's towers' reliefs (balconies, fins, bay
        /// windows) as built, kept by their number within their own budget
        /// (``Map3DFacadeVariety/chunkBudget``).
        var reliefParts: [ChunkKey: [(rank: Float, mesh: Map3DMesh)]] = [:]
        /// Decision 610: while the real buildings are built in full, the
        /// 4 m cells by their streets (``streetCells(within:)``), for
        /// ``addRealFacade``; `nil` builds no street fronts.
        var facadeStreets: Set<ChunkKey>?
        /// Decision 2000: of those, a Taiwanese map's main streets
        /// (``Map3DBaseMap/RoadKind`` tertiary and up), where homes over
        /// shops stand; `nil` where they are not worked out.
        var mainStreets: Set<ChunkKey>?
        /// Decision 610 續 (review L12-1): whether the street fronts are
        /// built at all; not on a device or 3D look that never draws them,
        /// so their memory is not kept for nothing.
        var buildsFacades = true
    }

    /// Decision 610: the street cells (``streetCells(within:)``) round the
    /// part of the region built in full: within ``Map3DScene/detailRadius``
    /// of ``detail`` and a chunk more, or all of it. Decision 2000: or the
    /// `main` streets' alone.
    func facadeStreetCells(main: Bool = false) -> Set<Map3DScene.ChunkKey> {
        let a = point(x: region.minX, y: region.minY, height: 0), b = point(x: region.maxX, y: region.maxY, height: 0)
        var low = Map3DPoint(min(a.x, b.x), 0, min(a.z, b.z)), high = Map3DPoint(max(a.x, b.x), 0, max(a.z, b.z))
        if let detail {
            let reach = Map3DScene.detailRadius + Map3DScene.chunkSize
            low = Map3DPoint(max(low.x, detail.x - reach), 0, max(low.z, detail.z - reach))
            high = Map3DPoint(min(high.x, detail.x + reach), 0, min(high.z, detail.z + reach))
        }
        guard low.x < high.x, low.z < high.z else { return [] }
        return streetCells(within: [(low, high)], main: main)
    }

    /// Decision 2000: whether a road is a main street: tertiary and up,
    /// but no motorway nor link road, which no shop opens onto.
    static func isMainStreet(_ road: (kind: Map3DBaseMap.RoadKind, ramp: Bool)) -> Bool {
        !road.ramp && road.kind.rawValue >= Map3DBaseMap.RoadKind.tertiary.rawValue && road.kind != .motorway
    }

    /// Decision 2000: whether a Taiwanese home (``RealKind/house``) of
    /// `outline` stands over a shop (透天店屋), by its longest wall on a
    /// street and its own number `share`: most on a main street, a few on a
    /// lane, none of one floor or where the streets are not worked out.
    /// Decision 2388: more of them by a station's commerce, by `lift`, and
    /// then some of Japan's too (``Map3DRealFacade/japaneseShopShare``).
    func opensShop(_ outline: [Map3DPoint], centre: Map3DPoint, storeys: Int, share: Float, lift: Float = 0) -> Bool {
        let taiwanese = look.buildings == .taiwan
        func lifted(_ share: Float) -> Float { share + (1 - share) * lift / 2 }
        let most = taiwanese ? lifted(Map3DRealFacade.mainStreetShopShare) : Map3DRealFacade.japaneseShopShare * lift
        guard storeys >= 2, let streets = state.facades.facadeStreets, share < most, !isCoarse(key(of: centre)) else { return false }
        let walls = Self.adWalls(outline) { Self.facesStreet(streets, middle: $0, normal: $1) }.filter { $0.street && $0.length >= 3 }
        guard let front = walls.max(by: { $0.length < $1.length }) else { return false }
        guard taiwanese else { return true }
        guard let main = state.facades.mainStreets else { return false }
        let middle = front.start + front.direction * (front.length / 2)
        return share < lifted(Self.facesStreet(main, middle: middle, normal: front.normal) ? Map3DRealFacade.mainStreetShopShare : Map3DRealFacade.laneShopShare)
    }

    /// What a real building's ground floor has on its streets.
    struct FrontStreetLevel {
        /// Arcade pillars at its bays (a shophouse's, or flats' over shops).
        var arcade = false
        /// Shops, with blade signs.
        var shops = false
        /// Its height, metres (0: homes to the ground).
        var height: Float = 0
    }

    /// Decision 610: the street fronts of the real building of `outline`
    /// (scene points, level) standing `height` metres on `ground` at
    /// `centre`, of `storeys` and `kind`, its walls `wall`, `street` its
    /// ground floor, `rooms` whether a rooftop room may stand on it (none
    /// stands there yet). Into ``Map3DScene/Chunk/facade``, only while
    /// ``facadeStreets`` is set and its chunk is built in full. Decision
    /// 2388: `lift`, how much a station's commerce brings its shops to
    /// life (``quarterLift(at:)``): 0 as it always was.
    mutating func addRealFacade(_ outline: [Map3DPoint], centre: Map3DPoint, ground: Float, height: Float, storeys: Int, kind: RealKind,
                                wall: UInt32, street: FrontStreetLevel, rooms: Bool, lift: Float = 0, r: (Int32) -> Float) {
        guard state.facades.buildsFacades, let sheet = look.buildings.signs, let streets = state.facades.facadeStreets, outline.count >= 3, !isCoarse(key(of: centre)) else { return }
        let homes: Bool
        switch kind {
        case .shophouse, .house: homes = true
        case .flats: homes = storeys <= 7
        case .office: homes = false
        default: return
        }
        let walls = Self.adWalls(outline) { Self.facesStreet(streets, middle: $0, normal: $1) }.filter { $0.street && $0.length >= 3 }
        guard !walls.isEmpty else { return }
        let above = street.height > 0 ? max(0, storeys - 1) : storeys
        let storey = above > 0 ? (height - street.height) / Float(above) : 0
        let polygon = [outline]
        var front = Map3DMesh(), words: [Map3DSign] = []
        let sides = walls.sorted(by: { $0.length > $1.length }).prefix(Map3DRealFacade.mostWalls)
        // Decision 1392: an old town's narrow fronts.
        let taiwanese = look.buildings == .taiwan
        let fine = Map3DRealFacade.isFineGrain(kind: kind, storeys: storeys, longestWall: sides.first?.length ?? 0)
        for (index, side) in sides.enumerated() {
            let count = Map3DRealFacade.bays(along: side.length, fine: fine, share: r(990))
            let bay = side.length / Float(count)
            let along = side.direction, out = side.normal
            // Decision 2000: the ground floor's shops, on a Taiwanese map each
            // as wide as it is; elsewhere one a bay.
            let taiwan = taiwanese && street.height > 0
            let units = taiwan
                ? Map3DRealFacade.shopUnits(along: side.length, fine: fine) { r(Int32(12_000 + index * 64 + $0)) }
                : (0..<count).map { Map3DRealFacade.ShopUnit(start: bay * Float($0), width: bay) }
            for (at, unit) in units.enumerated() {
                let salt = Int32(1_000 + index * 2_000 + at * 64)
                let foot = side.start + along * (unit.start + unit.width / 2) + Map3DPoint(0, ground, 0)
                // The ground floor: a pillar at each unit's edge, the wall's
                // ends kept inside its corners (§c.1: 0.4–0.6 m square).
                if street.arcade, street.height > 0 {
                    for edge in at == units.count - 1 ? [Float(0), 1] : [0] {
                        let inset: Float = at == 0 && edge == 0 ? 0.3 : at == units.count - 1 && edge == 1 ? -0.3 : 0
                        let spot = side.start + along * (unit.start + unit.width * edge + inset) + out * 0.25 + Map3DPoint(0, ground, 0)
                        Self.addStub(&front, base: spot, out: out, depth: 0.5, width: 0.5, height: street.height,
                                     top: Map3DColor.shaded(wall, 0.92), side: Map3DColor.shaded(wall, 0.88))
                    }
                }
                guard street.shops else { continue }
                // Decision 1392: the unit's shop, whose fascia and sign are
                // one shop's colours.
                let shop = sheet.shop(r(salt + 3)), board = Map3DColor.rgb(shop.board)
                let opens = Map3DRealFacade.ShopState.pick(r(salt + 41), lift: lift)
                let shutter = taiwan ? opens == .shuttered : r(salt + 41) < Map3DRealFacade.shutterShare * (1 - lift)
                // Decision 2388: whether its words hang, and until when
                // they are lit: not at all behind its shutter.
                let named = lift > 0 && street.height > 0 && r(salt + 46) < lift
                let closes = named && !shutter ? sheet.closes(shop.picture, share: r(salt + 47)) : 0
                let light = Map3DRealFacade.lightBand + (Map3DRealFacade.liftedLightBand - Map3DRealFacade.lightBand) * lift
                if named { words += Self.quarterFascia(foot: foot, out: out, bay: unit.width, street: street, shop: shop, closes: closes) }
                if taiwan {
                    Self.addShopfront(&front, foot: foot, along: along, out: out, bay: unit.width, street: street, board: board,
                                      state: opens, look: r(salt + 42), doorAtEnd: r(salt + 45) < 0.5,
                                      awning: r(salt + 43) < Map3DRealFacade.awningShare ? Map3DRealFacade.awning(r(salt + 44)) : nil, light: light)
                } else {
                    Self.addShopfront(&front, foot: foot, along: along, out: out, bay: unit.width, street: street, board: board,
                                      shutter: shutter, look: r(salt + 42), light: light)
                }
                // §c.8: a blade sign at the unit's edge, 0.9–1.4 m out,
                // 2–4.5 m tall from just over the ground floor.
                // Decision 1392: or a square or round one on a bracket.
                if street.height > 0, above > 0,
                   r(salt) < Map3DRealFacade.signShare + (Map3DRealFacade.liftedSignShare - Map3DRealFacade.signShare) * lift {
                    let reach = 0.9 + 0.5 * r(salt + 1)
                    let tall = min(2 + 2.5 * r(salt + 2), height - street.height - 0.6)
                    let form = Map3DShopSignForm.pick(r(salt + 40))
                    let wallFoot = foot + along * (unit.width / 2 - 0.6) + Map3DPoint(0, street.height + 0.3, 0)
                    if form != .vertical, height - street.height - 0.3 >= Map3DShopSignForm.squareSide + 0.4 {
                        let middle = Self.addShopSignBody(&front, form: form, wall: wallFoot, facing: out, board: board)
                        if named { words += Self.shopSignFaces(form: form, middle: middle, facing: out, shop: shop, closes: closes) }
                    } else if tall >= 1.5 {
                        Self.addStub(&front, base: wallFoot + out * (reach / 2), out: out, depth: reach, width: 0.25, height: tall,
                                     top: Map3DPalette.tileWhite, side: board)
                        if named {
                            words += Self.bladeSigns(middle: wallFoot + out * (reach / 2) + Map3DPoint(0, tall / 2, 0), facing: out, depth: reach,
                                                     height: tall, board: shop.board, word: shop.picture, closes: closes)
                        }
                    }
                }
            }
            for at in 0..<count {
                let salt = Int32(1_000 + index * 2_000 + at * 64)
                let foot = side.start + along * (bay * (Float(at) + 0.5)) + Map3DPoint(0, ground, 0)
                // The floors above: a grille over a home's window (and a
                // tin awning over some), or an air conditioner.
                guard storey >= 2.4 else { continue }
                for floor in 0..<min(above, Map3DRealFacade.floorsDrawn) {
                    let level = foot + Map3DPoint(0, street.height + storey * Float(floor), 0)
                    let roll = r(salt + 4 + Int32(floor) * 4)
                    if homes, roll < Map3DRealFacade.grilleShare {
                        let width = min(2.6, bay - 1.4), tall = min(1.5, storey - 1.3)
                        guard width >= 0.8, tall >= 0.8 else { continue }
                        // Decision 2000: on a Taiwanese map close to the
                        // wall, with no flanks: what its shops cost.
                        let deep: Float = taiwanese ? Map3DRealFacade.flatGrille : 0.3
                        Self.addStub(&front, base: level + out * (deep / 2) + Map3DPoint(0, 0.9, 0), out: out, depth: deep, width: width, height: tall,
                                     top: Map3DColor.shaded(Map3DRealFacade.grille, 1.15), side: Map3DRealFacade.grille, frontPaint: Self.metal,
                                     flanks: !taiwanese)
                        if r(salt + 5 + Int32(floor) * 4) < 0.35 {
                            Self.addSlope(&front, from: level + out * 0.02 + Map3DPoint(0, min(2.55, storey - 0.2), 0), facing: out, width: width + 0.4,
                                          depth: 0.55, drop: 0.18, color: Self.pick(Map3DPalette.tinAwnings, r(salt + 6 + Int32(floor) * 4)))
                        }
                    } else if homes, roll < Map3DRealFacade.grilleShare + Map3DRealFacade.conditionerShare {
                        let shift: Float = r(salt + 7 + Int32(floor) * 4) < 0.5 ? -1 : 1
                        Self.addStub(&front, base: level + along * (shift * bay / 4) + out * 0.2 + Map3DPoint(0, 0.5, 0), out: out,
                                     depth: 0.35, width: 0.8, height: 0.55, top: Map3DPalette.acUnit, side: Map3DPalette.acUnit)
                    }
                }
                // §c.12: a sheet-steel room on the roof, set back from the
                // parapet, under a pent roof falling to the street.
                guard homes, rooms, storeys <= 6, r(salt + 60) < Map3DRealFacade.roomShare else { continue }
                let deep = 3 + 1.5 * r(salt + 61), wide = bay - 0.6
                let middle = foot - out * (0.6 + deep / 2) + Map3DPoint(0, height, 0)
                let corners = [middle + out * (deep / 2) + along * (wide / 2), middle + out * (deep / 2) - along * (wide / 2),
                               middle - out * (deep / 2) + along * (wide / 2), middle - out * (deep / 2) - along * (wide / 2)]
                guard corners.allSatisfy({ Self.inside($0, polygon) }) else { continue }
                let tin = Self.pick(Map3DPalette.tinRoofs, r(salt + 62))
                front.addBox(base: middle, forward: out, length: deep, width: wide, height: 2.4, top: tin,
                             side: Self.pick(Map3DRealFacade.roomWalls, r(salt + 63)), frontPaint: Self.metal, flankPaint: Self.metal, capped: false)
                Self.addSlope(&front, from: middle - out * (deep / 2 + 0.15) + Map3DPoint(0, 2.9, 0), facing: out, width: wide + 0.3,
                              depth: deep + 0.3, drop: 0.5, color: tin)
            }
        }
        guard !front.isEmpty else { return }
        // Decision 2000: where a chunk has more fronts than its budget, twice
        // the chance for one on a Taiwanese main street.
        let isMain = sides.first.map { side in
            state.facades.mainStreets.map { Self.facesStreet($0, middle: side.start + side.direction * (side.length / 2), normal: side.normal) } ?? false
        } ?? false
        // Decision 2388: and up to four times by a station's commerce.
        state.facades.facadeParts[key(of: centre), default: []].append(((isMain ? r(999) / 2 : r(999)) / (1 + 3 * lift), front, words))
    }

    /// Decision 1392: a shopfront set back in its bay of the ground floor
    /// (`bay` wide, its middle at `foot` on the wall): the fascia (門楣)
    /// across the bay's top in the shop's `board`, standing out of the
    /// wall as far as the arcade's pillars (``Map3DRealFacade/arcadeFrame``)
    /// or, with no arcade, ``Map3DRealFacade/fasciaFrame``; under it, on the
    /// wall, the shop's window (a shop's front painted, one of `look`'s) or,
    /// `shutter`, its rolling shutter, from a step's height (nothing but an
    /// arcade's pillars stands from the pavement itself); along the window's
    /// top the warm light inside. 12 triangles (10 behind a shutter).
    static func addShopfront(_ mesh: inout Map3DMesh, foot: Map3DPoint, along: Map3DPoint, out: Map3DPoint, bay: Float, street: FrontStreetLevel,
                             board: UInt32, shutter: Bool, look: Float, light: Float = Map3DRealFacade.lightBand) {
        let fascia = Map3DRealFacade.fasciaHeight, step: Float = 0.12
        let opening = street.height - fascia - step
        guard opening >= 1.9, bay >= 2 else { return }
        let frame = street.arcade ? Map3DRealFacade.arcadeFrame : Map3DRealFacade.fasciaFrame
        // Between the pillars under an arcade; the bay less a reveal at
        // each end without one.
        let wide = street.arcade ? bay - 0.5 : bay - 0.3
        addStub(&mesh, base: foot + out * (frame / 2) + Map3DPoint(0, street.height - fascia, 0), out: out, depth: frame, width: wide,
                height: fascia, top: Map3DColor.shaded(board, 0.8), side: board)
        let window = wide - 0.2, bottom = foot + out * 0.03 + Map3DPoint(0, step, 0)
        let paint = shutter ? Map3DPaint.bays(.shutter, bay: window, floors: 1)
            : Map3DPaint.bays(pick(Map3DSurface.shops, look), bay: window, floors: 1)
        addWallPanel(&mesh, bottom: bottom, along: along, out: out, width: window, height: opening - (shutter ? 0 : light),
                     color: shutter ? Map3DRealFacade.shutterGrey : Map3DRealFacade.shopInterior, paint: paint)
        guard !shutter else { return }
        let lit = mesh.vertices.count
        addWallPanel(&mesh, bottom: bottom + Map3DPoint(0, opening - light, 0), along: along, out: out, width: window, height: light,
                     color: Map3DRealFacade.shopLight, paint: nil)
        mesh.makeGlowing(from: lit)
    }

    /// Decision 2000: a Taiwanese shop's front in its unit of the ground
    /// floor: the fascia of ``addShopfront(_:foot:along:out:bay:street:board:shutter:look:)``;
    /// under it a dark doorway on the wall at one end (the far one along the
    /// wall, `doorAtEnd`) and the window beside it, standing out
    /// ``Map3DRealFacade/windowOut`` so the doorway is set back; along the
    /// window's top its light, whole or, `dim`, one small lamp's; or its
    /// shutter alone. Over it, when it has one, a plain `awning` out from the
    /// fascia's foot, never lower than ``Map3DRealFacade/awningHeadroom``.
    /// At most 20 triangles.
    static func addShopfront(_ mesh: inout Map3DMesh, foot: Map3DPoint, along: Map3DPoint, out: Map3DPoint, bay: Float, street: FrontStreetLevel,
                             board: UInt32, state: Map3DRealFacade.ShopState, look: Float, doorAtEnd: Bool, awning: UInt32?,
                             light: Float = Map3DRealFacade.lightBand) {
        let fascia = Map3DRealFacade.fasciaHeight, step: Float = 0.12
        let opening = street.height - fascia - step
        guard opening >= 1.9, bay >= 2 else { return }
        let frame = street.arcade ? Map3DRealFacade.arcadeFrame : Map3DRealFacade.fasciaFrame
        let wide = street.arcade ? bay - 0.5 : bay - 0.3
        addStub(&mesh, base: foot + out * (frame / 2) + Map3DPoint(0, street.height - fascia, 0), out: out, depth: frame, width: wide,
                height: fascia, top: Map3DColor.shaded(board, 0.8), side: board, flanks: false)
        let inner = wide - 0.2, wall = foot + out * 0.03 + Map3DPoint(0, step, 0)
        // A wide shop's window or shutter in panes of the same width as a
        // narrow one's, not one stretched.
        func paint(_ surface: Map3DSurface, _ width: Float) -> Map3DPaint { .bays(surface, bay: width / max(1, (width / 4.5).rounded()), floors: 1) }
        if state == .shuttered {
            addWallPanel(&mesh, bottom: wall, along: along, out: out, width: inner, height: opening, color: Map3DRealFacade.shutterGrey,
                         paint: paint(.shutter, inner))
        } else {
            let door = inner - Map3DRealFacade.doorWidth >= Map3DRealFacade.leastWindow ? Map3DRealFacade.doorWidth : 0
            let end: Float = doorAtEnd ? 1 : -1, window = inner - door, tall = opening - light
            let middle = foot + out * Map3DRealFacade.windowOut + along * (-end * door / 2) + Map3DPoint(0, step, 0)
            addWallPanel(&mesh, bottom: middle, along: along, out: out, width: window, height: tall, color: Map3DRealFacade.shopInterior,
                         paint: paint(pick(Map3DSurface.shops, look), window))
            if door > 0 {
                addWallPanel(&mesh, bottom: wall + along * (end * window / 2), along: along, out: out, width: door, height: opening,
                             color: Map3DRealFacade.doorway, paint: nil)
                // The window's side, which the doorway shows.
                let deep = Map3DRealFacade.windowOut - 0.03
                addWallPanel(&mesh, bottom: middle + along * (end * window / 2) - out * (deep / 2), along: out, out: along * end, width: deep,
                             height: opening, color: Map3DColor.shaded(board, 0.8), paint: nil)
            }
            let lit = mesh.vertices.count
            addWallPanel(&mesh, bottom: middle + Map3DPoint(0, tall, 0), along: along, out: out, width: state == .dim ? window * 0.3 : window,
                         height: state == .dim ? 0.12 + (light - Map3DRealFacade.lightBand) / 2 : light, color: Map3DRealFacade.shopLight, paint: nil)
            mesh.makeGlowing(from: lit)
        }
        let high = street.height - fascia, low = high - Map3DRealFacade.awningDrop - Map3DRealFacade.awningEdge
        guard let awning, low >= Map3DRealFacade.awningHeadroom else { return }
        let top = foot + out * frame + Map3DPoint(0, high, 0)
        addSlope(&mesh, from: top, facing: out, width: wide, depth: Map3DRealFacade.awningDepth, drop: Map3DRealFacade.awningDrop, color: awning)
        addPanel(&mesh, at: top + out * Map3DRealFacade.awningDepth - Map3DPoint(0, Map3DRealFacade.awningDrop, 0), facing: out, width: wide,
                 height: Map3DRealFacade.awningEdge, color: Map3DColor.shaded(awning, 0.86))
    }

    /// Decision 1392: a flat upright panel `width` wide and `height` tall
    /// on a wall, its bottom edge's middle at `bottom`, facing `out`.
    static func addWallPanel(_ mesh: inout Map3DMesh, bottom: Map3DPoint, along: Map3DPoint, out: Map3DPoint, width: Float, height: Float,
                             color: UInt32, paint: Map3DPaint?) {
        guard width > 0, height > 0 else { return }
        let side = along * (width / 2), up = Map3DPoint(0, height, 0)
        var corners = [bottom - side, bottom + side, bottom + side + up, bottom - side + up]
        if let normal = Map3DMesh.normal(of: corners), normal.dot(out) < 0 { corners.reverse() }
        mesh.addQuad(corners[0], corners[1], corners[2], corners[3], color: color, paint: paint)
    }

    /// Decision 610: the street fronts of each chunk into its ``Map3DScene/Chunk/facade``,
    /// those of the lowest ranks first, up to ``Map3DRealFacade/chunkBudget``
    /// triangles.
    mutating func addFacadeParts() {
        for (key, parts) in state.facades.facadeParts {
            var kept = Map3DMesh(), words: [Map3DSign] = []
            for part in parts.sorted(by: { ($0.rank, $0.mesh.triangleCount) < ($1.rank, $1.mesh.triangleCount) }) {
                guard kept.triangleCount + part.mesh.triangleCount <= Map3DRealFacade.chunkBudget else { continue }
                kept.append(part.mesh)
                words += part.signs
            }
            facadeMeshes[key, default: Map3DMesh()].append(kept)
            if !words.isEmpty { signs[key, default: []] += words }
        }
        state.facades.facadeParts = [:]
        // Decision 817: the towers' reliefs, within their own budget.
        for (key, parts) in state.facades.reliefParts {
            var kept = Map3DMesh()
            for part in parts.sorted(by: { ($0.rank, $0.mesh.triangleCount) < ($1.rank, $1.mesh.triangleCount) }) {
                guard kept.triangleCount + part.mesh.triangleCount <= Map3DFacadeVariety.chunkBudget else { continue }
                kept.append(part.mesh)
            }
            facadeMeshes[key, default: Map3DMesh()].append(kept)
        }
        state.facades.reliefParts = [:]
    }

    /// Decision 610: a box `depth` out from a wall along `out`, `width`
    /// along it and `height` up, standing on `base` (its middle): its top,
    /// its face (painted `frontPaint`) and its two flanks, shaded as
    /// ``Map3DMesh/addBox(base:forward:length:width:height:top:side:topPaint:frontPaint:flankPaint:capped:shaded:)``'s,
    /// but no back against the wall, which nothing sees: 8 triangles.
    /// Decision 2000: 4 without its `flanks`, for one that stands close to
    /// the wall or between two others.
    static func addStub(_ mesh: inout Map3DMesh, base: Map3DPoint, out: Map3DPoint, depth: Float, width: Float, height: Float,
                        top: UInt32, side: UInt32, frontPaint: Map3DPaint? = nil, flanks: Bool = true) {
        guard depth > 0, width > 0, height > 0, let along = Map3DPoint(out.x, 0, out.z).normalized else { return }
        let across = Map3DPoint(-along.z, 0, along.x)
        let f = along * (depth / 2), r = across * (width / 2), h = Map3DPoint(0, height, 0)
        let corners = [base + f - r, base + f + r, base - f + r, base - f - r]
        let up = corners.map { $0 + h }
        mesh.addQuad(up[0], up[3], up[2], up[1], color: top)
        mesh.addQuad(corners[1], corners[0], up[0], up[1], color: Map3DColor.shaded(side, 0.92), paint: frontPaint)
        guard flanks else { return }
        mesh.addQuad(corners[2], corners[1], up[1], up[2], color: Map3DColor.shaded(side, 0.80))
        mesh.addQuad(corners[0], corners[3], up[3], up[0], color: Map3DColor.shaded(side, 0.86))
    }
}
