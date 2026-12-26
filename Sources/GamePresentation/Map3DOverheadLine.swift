import GameCore

// ARCHITECTURE decision 326: the overhead line over the track in the open,
// close up only. A steel mast beside the track every 40 m or less (the
// Web city view's `rails.js` `MAST_SPACING`), closer on a curve so the
// wire stays over the track, on the side away from other track and clear
// of a platform where it can; a cantilever arm across to the wire; the
// contact wire, zigzagging a little either side of the middle, and the
// messenger wire sagging above it. Decision 395: in a tunnel, no mast:
// the wires hang from a bracket under the bore's roof, and they are part
// of what is under the ground (the chunk's base). A track with other
// track either side hangs its wires from its neighbours' masts. On a
// real-world map, none on track laid along a real line run without one:
// the four diesel branch lines (`main-reference.js` `DIESEL_BRANCH_IDS`),
// the forest railway, and Taiwan's metros, on a third rail or none; the
// lines of the maps outside Taiwan all have one (KYUSHU-OVERHEAD-LINE).
// None either where the ground is drawn over the track.
//
// OHL-MAST-ON-DECK (the placement audit of 2026-11-29, ticket C): a mast
// stood 2.45 m from the track's middle whatever it stood on, and a metro's
// or a light rail's viaduct is 2.2 m to its edge: all 283 masts of the
// Danhai light rail's, the South Island Line's and the Kumamoto tram's
// viaducts hung in the air beside the deck, and a railway viaduct's (2.5 m)
// stood half off it. On a deck too narrow for its footing a mast now
// stands in the parapet's line (``mastOffset(onDeck:)``). And a road's
// bridge over the track holds its deck 6.5 m over the rails' bed
// (``Map3DRoadBridges/overTrack``), its girder 1.6 m deep under that: the
// wires ran through the girder and a mast under it through the road.
// Under one, the wires come down to hang from the girder
// (``lowBridges(over:)``, ``wireSupports(_:under:)``), and no mast stands
// under it.
//
// Decision 1937: what stands beside the track in the modern look differs by
// where the map is (``Map3DOverheadLook``): Taiwan's round concrete poles,
// Finland's wire at 6.1 m; Japan's and Hong Kong's steel masts as they were.
// And how far apart by the kind of line: decision 1530's spans
// (``Map3DOverheadLook/spacing(_:)``), closer on a curve as before. The
// vintage masts, the trams' and the four-track gantries are untouched.

extension Map3DPalette {
    /// Decision 326: the masts' steel and the wires (the rail-3d viaduct
    /// scene's `mastSteel` #b9bcb6 and `wire` #4c4a46).
    static let mastSteel = Map3DColor.rgb(0xB9BCB6)
    static let overheadWire = Map3DColor.rgb(0x4C4A46)
}

/// Decision 1937: an overhead line's heights over the rails, metres, and
/// its poles, by where the map is.
struct Map3DOverheadLook: Sendable, Equatable {
    enum Pole: Sendable, Equatable {
        /// A square steel mast.
        case steel
        /// A round one of spun concrete.
        case concrete
    }

    let contact: Float
    let messenger: Float
    let arm: Float
    let top: Float
    var pole: Pole

    /// Japan's and Hong Kong's, and every map's before decision 1937.
    static let steel = Map3DOverheadLook(contact: 5.2, messenger: 5.9, arm: 5.95, top: 6.4, pole: .steel)
    /// The Taiwan Railway's lines stand mostly on concrete poles; on its
    /// steel bridges, steel ones.
    static let taiwan = Map3DOverheadLook(contact: steel.contact, messenger: steel.messenger, arm: steel.arm, top: steel.top, pole: .concrete)
    /// Finland's 1,524 mm lines: the contact wire 6.1 m over the rails
    /// (Regulation (EU) 1301/2014, annex 4.2.9.1: 6.0 to 6.3 m on that
    /// gauge), the rest as far over it as elsewhere.
    static let finland = Map3DOverheadLook(contact: 6.1, messenger: 6.8, arm: 6.85, top: 7.3, pole: .steel)

    /// The look of `streets`' maps.
    init(_ streets: Map3DStreetRegion) {
        switch streets {
        case .taiwan: self = .taiwan
        case .finland: self = .finland
        case .hongKong, .japan: self = .steel
        }
    }

    init(contact: Float, messenger: Float, arm: Float, top: Float, pole: Pole) {
        self.contact = contact
        self.messenger = messenger
        self.arm = arm
        self.top = top
        self.pole = pole
    }

    /// A concrete pole's radius, metres (within the plinth that holds it in
    /// a parapet), and its faces.
    static let poleRadius: Float = 0.14
    static let poleSides = 8

    /// The farthest apart the masts of a line on `viaduct`'s kind of
    /// railway stand on the straight, metres (decision 1530's
    /// `baseSpanM`).
    static func spacing(_ viaduct: Map3DViaduct) -> Float {
        Map3DViaductBarrierCatenaryRegistry.lineClassRule(viaduct.lineClass).map { Float($0.baseSpanM) } ?? Map3DScene.Builder.mastSpacing
    }
}

extension Map3DScene {
    /// Decision 326: the systems whose lines run under an overhead line
    /// (``RealRailways/System/id``): TRA's, the high-speed line's and the
    /// two light rails' in New Taipei. KYUSHU-OVERHEAD-LINE: and every
    /// line of the maps outside Taiwan, all of them electrified from
    /// above: the Kyushu Shinkansen (25 kV), the Fukuoka City Subway's
    /// three lines (1,500 V), the MTR's (25 kV on the East Rail Line,
    /// 1,500 V on the others) and VR's two lines at Rovaniemi (25 kV);
    /// decision 1028, JR Kyushu's conventional lines (20 kV); decision
    /// 1029, the Sanyo Shinkansen (25 kV); decision 1041, the Kumamoto
    /// City Tram (600 V); decision 1102, the Nagasaki Electric Tramway
    /// (600 V); decision 1119, the Kagoshima City Tram (600 V). Decision
    /// 1262: Kansai's Tokaido Shinkansen (25 kV), JR West's conventional
    /// lines and Hankyu (1,500 V); not Osaka Metro's Midosuji Line, which
    /// takes 750 V from a third rail. Decision 1349: Keihan and Nankai
    /// (1,500 V).
    static let wiredSystems: Set<String> = ["tra_sched", "thsr_sched", "ntdlrt", "ntalrt",
                                            "kyushushinkansen", "jrkyushu", "sanyoshinkansen", "fksubway", "hkmtr", "vr",
                                            "kumamotocity", "nagasakitram", "kagoshimatram",
                                            "tokaidoshinkansen", "jrwest", "hankyu", "hanshin", "kintetsu",
                                            "keihan", "nankai", "jreast"]
    /// TRA's lines run by diesel railcars (`DIESEL_BRANCH_IDS`: pingxi,
    /// shenao, jiji, neiwan), by the start of their names; the Neiwan Line
    /// only past Zhuzhong, where the Liujia Line's wires end.
    static let dieselBranches = ["平溪線", "深澳線", "集集線", "內灣線"]
    static let neiwanWiresEnd = "竹中"
    /// Decision 1144: JR Kyushu's Hohi Line is wired from Kumamoto only as
    /// far as Higo-Ozu; beyond it diesel railcars run over Aso to Oita.
    static let hohiLine = "jrkyushu|HH"
    static let hohiWiresEnd = "肥後大津"
}

extension Map3DScene.Builder {
    /// Decision 976: the real lines' overhead line, kept while the scene is
    /// built (``LayerStates/overhead``).
    struct OverheadState {
        /// Decision 326: on a real-world map, the real lines round the
        /// scene and whether each runs under an overhead line.
        var realLines: [(points: [Map3DPoint], wired: Bool)] = []
        /// OHL-MAST-ON-DECK: the viaduct each of the track's lines
        /// (``TrackState/trackLines``, by its place there) on a viaduct or
        /// a bridge is laid on. Decision 1937: and the one a line on the
        /// ground would be, for how far apart its masts stand.
        var viaducts: [Int: Map3DViaduct] = [:]
        /// OHL-MAST-ON-DECK: every mast stood and every wire hung, for the
        /// placement audit (`Map3DPlacementAuditOverheadLineTests`).
        var masts: [Mast] = []
        var wires: [(from: Map3DPoint, to: Map3DPoint)] = []
        /// FUSE-LINE-ERA: track lines (by their index in
        /// ``TrackState/trackLines``) rendered with vintage catenary masts
        /// (wooden pole or steel lattice mast). Empty by default so modern
        /// lines keep their procedural steel masts.
        var vintageMasts: [Int: Map3DVintageLineAccessories.MastStyle] = [:]

        /// A mast as it was stood.
        struct Mast {
            /// The track's line (its place in ``TrackState/trackLines``)
            /// and the middle of its rails beside the mast.
            let line: Int
            let rails: Map3DPoint
            /// The middle of its foot, and its top's height.
            let foot: Map3DPoint
            let top: Float
            /// How far from the rails' middle its footing reaches.
            let reach: Float
            /// On a viaduct or a bridge and not on a platform, how far
            /// from the rails' middle what carries it reaches
            /// (``deckReach(_:over:)``); else `nil`.
            let deck: Float?
        }
    }

    /// OHL-MAST-ON-DECK: a road's bridge over a line's track, lower than
    /// the line's top: from `from` to `to` metres along the line, its
    /// girder's underside `room` metres over the rails at its lowest.
    struct LowBridge: Equatable {
        var from: Float
        var to: Float
        var room: Float

        /// The contact and messenger wires' heights over the rails under
        /// it: as near under its girder as they hang, and no lower than a
        /// train's pantograph runs.
        var contact: Float { max(room - Map3DScene.Builder.bridgeContactDrop, Map3DScene.Builder.lowestContact) }
        var messenger: Float { contact + Map3DScene.Builder.bridgeContactDrop - Map3DScene.Builder.bridgeMessengerDrop }
        /// Whether the wires pass under it: else they end at its faces.
        var passes: Bool { room - Map3DScene.Builder.bridgeContactDrop >= Map3DScene.Builder.lowestContact }
    }

    /// OHL-MAST-ON-DECK: one support of a line's wires: how far along the
    /// line, the contact and messenger wires' heights over the rails
    /// there, and what holds them.
    struct WireSupport: Equatable {
        var distance: Float
        /// The line's heights in the open.
        var look = Map3DOverheadLook.steel
        var contact: Float
        var messenger: Float
        var hold = Hold.mast

        init(distance: Float, look: Map3DOverheadLook = .steel) {
            self.distance = distance
            self.look = look
            contact = look.contact
            messenger = look.messenger
        }

        enum Hold: Equatable {
            /// A mast beside the track (in a tunnel, the bore's bracket).
            case mast
            /// A bracket under a road bridge's girder.
            case hanger
            /// Nothing: the wire ends at the face of a bridge too low for it.
            case anchor
            /// No wire: under a bridge too low for it.
            case cut
        }
        /// Whether the wires are lower here than in the open.
        var lowered: Bool { contact != look.contact || messenger != look.messenger }
    }

    /// Decision 326: `railways`' lines round the scene, in scene metres,
    /// each piece with whether it runs under an overhead line.
    mutating func addRealLines(_ railways: RealRailways, frame: RealWorldFrame) {
        let reach = 1_000 * Self.metre
        func scene(_ c: RealRailways.Coordinate) -> Map3DPoint {
            let at = frame.worldPosition(latitude: c.latitude, longitude: c.longitude)
            return point(x: at.x, y: at.y, height: 0)
        }
        func station(_ name: String, of system: String = "tra_sched") -> Map3DPoint? {
            railways.stations(named: name, near: nil).first { $0.system.id == system }.map { scene($0.coordinate) }
        }
        let zhuzhong = station(Map3DScene.neiwanWiresEnd), hsinchu = station("新竹")
        let ozu = station(Map3DScene.hohiWiresEnd, of: "jrkyushu"), kumamoto = station("熊本", of: "jrkyushu")
        /// The line split at the point nearest `end`, the piece towards
        /// `wiredFrom` wired.
        func split(_ points: [Map3DPoint], at end: Map3DPoint, wiredFrom: Map3DPoint) {
            guard let first = points.first, let last = points.last else { return }
            let cut = points.indices.min { (points[$0] - end).length < (points[$1] - end).length } ?? 0
            let fromStart = (first - wiredFrom).length < (last - wiredFrom).length
            state.overhead.realLines.append((Array(points[...cut]), fromStart))
            state.overhead.realLines.append((Array(points[cut...]), !fromStart))
        }
        // Decision 876: the lines' boxes on the map, the scene's builds'
        // own: a line whose box is clear of the reach has no point in it,
        // and is not read point by point.
        let boxes = shared.lineBoxes(of: railways, frame: frame)
        for (number, line) in railways.lines.enumerated() {
            guard boxes[number].meets(minX: region.minX - reach, minY: region.minY - reach, maxX: region.maxX + reach, maxY: region.maxY + reach)
            else { continue }
            let worlds = line.points.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
            guard worlds.contains(where: { $0.x >= region.minX - reach && $0.x <= region.maxX + reach && $0.y >= region.minY - reach && $0.y <= region.maxY + reach })
            else { continue }
            let points = line.points.map(scene)
            let wired = Map3DScene.wiredSystems.contains(line.system.id)
            if wired, line.lineKey == Map3DScene.hohiLine, let ozu, let kumamoto {
                split(points, at: ozu, wiredFrom: kumamoto)
                continue
            }
            guard wired, let branch = Map3DScene.dieselBranches.first(where: { line.name.hasPrefix($0) }) else {
                state.overhead.realLines.append((points, wired))
                continue
            }
            // The Neiwan Line is wired from Hsinchu as far as Zhuzhong.
            if branch == "內灣線", let zhuzhong, let hsinchu {
                split(points, at: zhuzhong, wiredFrom: hsinchu)
            } else {
                state.overhead.realLines.append((points, false))
            }
        }
    }

    /// Decision 326 (`rails.js`, metres): masts at most this far apart,
    /// this far to the side of the track's middle and this tall above the
    /// rails; the arm, the contact wire and the messenger wire this high
    /// above the rails. Decision 1937: this far apart in a tunnel and for
    /// a tram or a vintage line, else by the line's kind; these heights
    /// are ``Map3DOverheadLook/steel``'s.
    static let mastSpacing: Float = 40
    static let mastOffset: Float = 2.45
    /// Decision 888: how far a mast's foot stands clear of other track's
    /// middle: outside its rails and their sleepers' ends.
    static let mastClearOfTrack: Float = 2
    static let mastTop = Map3DOverheadLook.steel.top
    /// A mast on a side platform stands this far in from its back; one
    /// within ``sharedMast`` of another (an island's two tracks) is that
    /// one, with a second arm.
    static let mastFenceInset: Float = 0.4
    static let sharedMast: Float = 2.5
    static let armHeight = Map3DOverheadLook.steel.arm
    static let contactHeight = Map3DOverheadLook.steel.contact
    static let messengerHeight = Map3DOverheadLook.steel.messenger
    /// How far the contact wire swings either side of the track's middle
    /// from one mast to the next, so it wears the pantograph evenly, and
    /// the most the track may stray from the straight wire between two
    /// masts.
    static let wireStagger: Float = 0.2
    static let wireStray: Float = 0.3
    /// How thick a wire is drawn: more than a real one, so it shows.
    static let wireThickness: Float = 0.07
    /// Decision 395: in a tunnel, the bracket under the bore's flat roof
    /// (``boreCrown``, 6 m over the rails) the wires hang from, this far
    /// either side of the track's middle and this deep; the messenger and
    /// contact wires as high as in the open, so they run on through the
    /// portal unbroken.
    static let tunnelBracketHalfWidth: Float = 0.9
    static let tunnelBracketDepth: Float = 0.08
    /// How far into the tunnel the bracket at either end of its line hangs.
    static let tunnelEndInset: Float = 3
    /// OHL-MAST-ON-DECK: a mast's concrete footing is this long and wide.
    static let mastFooting: Float = 0.6
    /// OHL-MAST-ON-DECK: in a parapet's line, the plinth holding a mast:
    /// this wide (within the parapet's 0.35 m, so neither's faces lie in
    /// the other's) and this far over the parapet's top.
    static let mastPlinthWidth: Float = 0.3
    static let mastPlinthCap: Float = 0.1
    /// OHL-MAST-ON-DECK: under a road bridge whose girder comes within
    /// this of a mast's top, no mast: the wires hang from the girder, the
    /// messenger and the contact wire this far under it (a low bridge's
    /// short hangers), coming down to it over ``bridgeApproach`` metres of
    /// track either side.
    static let bridgeClear: Float = 0.3
    static let bridgeMessengerDrop: Float = 0.1
    static let bridgeContactDrop: Float = 0.3
    static let bridgeApproach: Float = 12
    /// OHL-MAST-ON-DECK: the lowest a contact wire hangs over the rails
    /// (the least a pantograph works at, about 4.2 m on Japan's and
    /// Taiwan's 1,067 mm lines). Under a bridge lower than that, the wire
    /// ends ``bridgeFace`` metres short of its faces (a bridge askew to
    /// the track is over the wire, 0.2 m to a side, before it is over the
    /// rails' middle): the bridge is too low for the line, which the
    /// road's height must mend, not the wire.
    static let lowestContact: Float = 4.2
    static let bridgeFace: Float = 1

    /// OHL-MAST-ON-DECK: how far from the rails' middle what carries a
    /// track on `viaduct` over `kind` reaches: half its deck, or out to a
    /// truss's sides.
    static func deckReach(_ viaduct: Map3DViaduct, over kind: TrackSectionKind) -> Float {
        kind == .bridge && viaduct == .railway ? Map3DViaduct.trussOffset + Map3DViaduct.trussMember / 2 : viaduct.look(over: kind).deckWidth / 2
    }

    /// OHL-MAST-ON-DECK: how far from the rails' middle a mast stands on
    /// a deck reaching `reach` from it: ``mastOffset`` where its footing
    /// fits on the deck (the high-speed line's, a truss's), else in the
    /// middle of the parapet at the deck's edge, as a viaduct's masts are
    /// cast into it.
    static func mastOffset(onDeck reach: Float) -> Float {
        reach >= mastOffset + mastFooting / 2 ? mastOffset : reach - Map3DViaduct.parapetWidth / 2
    }

    /// The supports of `path`'s wire, as distances along it: its start,
    /// then each as far on as `spacing` allows with the track no
    /// more than ``wireStray`` from the straight line to it, and its end.
    static func wireSupports(_ path: Map3DStreetLife.Path, spacing: Float = mastSpacing) -> [Float] {
        var supports: [Float] = [0]
        while let last = supports.last, path.length - last > 0.5 {
            let from = path.at(last).point
            var candidate = min(last + spacing, path.length)
            while candidate - last > 4 {
                let to = path.at(candidate).point
                guard let along = Map3DPoint(to.x - from.x, 0, to.z - from.z).normalized else { break }
                let across = Map3DPoint(-along.z, 0, along.x)
                let stray = stride(from: last + 2, to: candidate, by: Float(2)).map { (distance: Float) -> Float in
                    let p = path.at(distance).point
                    return abs(Map3DPoint(p.x - from.x, 0, p.z - from.z).dot(across))
                }.max() ?? 0
                if stray <= wireStray { break }
                candidate -= 2
            }
            supports.append(candidate)
        }
        return supports
    }

    /// OHL-MAST-ON-DECK: `regular` (``wireSupports(_:)``) with the road
    /// bridges over the line: a support under each one's two edges, the
    /// wires as low as it needs there and coming down to it from
    /// ``bridgeApproach`` metres out; none of `regular` within 2 m of
    /// those. Under one too low for the wire, none: it ends at the
    /// bridge's faces.
    static func wireSupports(_ regular: [Float], under bridges: [LowBridge], look: Map3DOverheadLook = .steel) -> [WireSupport] {
        guard !bridges.isEmpty, let first = regular.first, let last = regular.last else {
            return regular.map { WireSupport(distance: $0, look: look) }
        }
        var edges: [Float] = []
        for bridge in bridges {
            // Short of the faces of one too low, and one under its middle
            // that holds no wire: a narrow one has no other under it.
            let ends = bridge.passes ? [bridge.from, bridge.to] : [bridge.from - bridgeFace, (bridge.from + bridge.to) / 2, bridge.to + bridgeFace]
            edges += ends.filter { $0 - first > 2 && last - $0 > 2 }
        }
        let kept = regular.filter { distance in distance == first || distance == last || !edges.contains { abs($0 - distance) < 2 } }
        return (kept + edges).sorted().map { distance in
            var support = WireSupport(distance: distance, look: look)
            for bridge in bridges {
                let gap = max(bridge.from - distance, distance - bridge.to, 0)
                guard gap < bridgeApproach else { continue }
                if gap == 0 {
                    support.hold = bridge.passes && support.hold != .cut ? .hanger : .cut
                } else if !bridge.passes, gap <= bridgeFace + 0.01, support.hold == .mast {
                    support.hold = .anchor
                }
                let share = gap / bridgeApproach
                if bridge.contact < look.contact { support.contact = min(support.contact, bridge.contact + (look.contact - bridge.contact) * share) }
                if bridge.messenger < look.messenger {
                    support.messenger = min(support.messenger, bridge.messenger + (look.messenger - bridge.messenger) * share)
                }
            }
            return support
        }
    }

    /// OHL-MAST-ON-DECK: the underside of the lowest road bridge's girder
    /// over point `p` (a deck whose road is above it), metres over the
    /// sea; `nil` under none.
    mutating func roadSoffit(over p: Map3DPoint) -> Float? {
        guard !state.roadBridges.pieces.isEmpty else { return nil }
        let at = Map3DBaseMap.Point(x: Double(p.x), z: Double(p.z))
        var lowest: Float?
        for (number, index) in state.roadBridges.segments[Map3DRoadBridges.key(at.x, at.z)] ?? [] {
            let piece = state.roadBridges.pieces[number]
            let a = piece.points[index - 1], b = piece.points[index]
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            // The deck is level across: as high as its road's middle there.
            let on = Map3DRoadBridges.nearest(at, a, b)
            guard length > 0, on.distance <= Double(Map3DRoadBridges.half(piece.kind, ramp: piece.isRamp)) else { continue }
            let surface = roadSurface(at: on.point, along: (dx / length, dz / length), onDeck: true)
            guard surface.kind == .deck else { continue }
            let top = surface.height + Self.lift(of: piece.kind)
            let under = top - 0.04 - Map3DElevatedLook.roadBridge.girderDepth
            if top > p.y, under < lowest ?? .infinity { lowest = under }
        }
        return lowest
    }

    /// OHL-MAST-ON-DECK: the road bridges over `path`'s track whose
    /// girders come within ``bridgeClear`` of a mast's `top`, each from its
    /// one edge to its other along the path (to a quarter of a metre).
    mutating func lowBridges(over path: Map3DStreetLife.Path, top: Float = mastTop) -> [LowBridge] {
        guard !state.roadBridges.pieces.isEmpty else { return [] }
        func room(_ distance: Float) -> Float? {
            let p = path.at(distance).point
            guard let soffit = roadSoffit(over: p), soffit - p.y < top + Self.bridgeClear else { return nil }
            return soffit - p.y
        }
        /// The bridge's edge between `out` (clear of it) and `under` it.
        func edge(out: Float, under: Float) -> Float {
            var out = out, under = under
            for _ in 0..<3 {
                let middle = (out + under) / 2
                if room(middle) != nil { under = middle } else { out = middle }
            }
            return under
        }
        var bridges: [LowBridge] = []
        var open: LowBridge?
        var before: Float = 0, step = 0
        while true {
            let distance = min(Float(step) * 2, path.length)
            if let here = room(distance) {
                if var bridge = open {
                    bridge.to = distance
                    bridge.room = min(bridge.room, here)
                    open = bridge
                } else {
                    open = LowBridge(from: step == 0 ? 0 : edge(out: before, under: distance), to: distance, room: here)
                }
            } else if var bridge = open {
                bridge.to = edge(out: distance, under: before)
                bridges.append(bridge)
                open = nil
            }
            guard distance < path.length else { break }
            before = distance
            step += 1
        }
        if let open { bridges.append(open) }
        return bridges
    }

    /// Decision 326: the overhead line over every track laid in the open
    /// (``trackLines``), its masts beside the platforms laid
    /// (``laidPlatforms``); in the closest detail only (decision 267's
    /// ``Map3DScene/Chunk/close``): farther off a mast is under a pixel
    /// wide and a wire less. Decision 380: in a coarse chunk too, where
    /// the rest of the closest detail is left out.
    ///
    /// Decision 395: in a tunnel too, its wires hung from the bore's roof
    /// (``addTunnelHanger(at:right:contact:)``) and drawn with the chunk's
    /// ground and track, as the bore is; where two lines meet (a portal),
    /// the second's contact wire ends where the first's does.
    mutating func addOverheadLine() {
        // Decision 947: none over a guideway.
        let lines = state.track.trackLines.enumerated().filter { !state.track.guidedTrackLines.contains($0.offset) }.compactMap { item in
            Map3DStreetLife.Path(item.element.points).map { (index: item.offset, path: $0, kind: item.element.kind) }
        }
        // Every piece of track in the open by 32 m cell, to find a track's
        // neighbours; and where each line ends.
        struct Cell: Hashable { let x: Int, z: Int }
        func cell(_ p: Map3DPoint) -> Cell { Cell(x: Int((p.x / 32).rounded(.down)), z: Int((p.z / 32).rounded(.down))) }
        var pieces: [Cell: [(line: Int, a: Map3DPoint, b: Map3DPoint)]] = [:]
        var ends: [Cell: [(line: Int, point: Map3DPoint)]] = [:]
        // Decision 1937: and the tunnels' ends.
        var portals: [Cell: [Map3DPoint]] = [:]
        for line in lines {
            for (a, b) in zip(line.path.points, line.path.points.dropFirst()) {
                let low = cell(Map3DPoint(min(a.x, b.x), 0, min(a.z, b.z))), high = cell(Map3DPoint(max(a.x, b.x), 0, max(a.z, b.z)))
                for x in low.x...high.x {
                    for z in low.z...high.z { pieces[Cell(x: x, z: z), default: []].append((line.index, a, b)) }
                }
            }
            // Decision 395 rule 7 (review H5): not a tunnel's: out of one,
            // the mast outside holds the portal's point.
            if line.kind != .tunnel, let last = line.path.points.last { ends[cell(last), default: []].append((line.index, last)) }
            if line.kind == .tunnel {
                for end in [line.path.points.first, line.path.points.last].compactMap({ $0 }) { portals[cell(end), default: []].append(end) }
            }
        }
        func around(_ p: Map3DPoint) -> [Cell] {
            let c = cell(p)
            return (-1...1).flatMap { dx in (-1...1).map { dz in Cell(x: c.x + dx, z: c.z + dz) } }
        }
        func level(_ v: Map3DPoint) -> Map3DPoint { Map3DPoint(v.x, 0, v.z) }
        /// Whether other track runs beside `p` on its right (`side` 1) or
        /// left (-1), its middle 1.8 to 7.5 m away.
        func neighbour(of line: Int, at p: Map3DPoint, along: Map3DPoint, right: Map3DPoint, side: Float) -> Bool {
            around(p).contains { key in
                (pieces[key] ?? []).contains { piece in
                    guard piece.line != line else { return false }
                    let ab = level(piece.b - piece.a), length = ab.dot(ab)
                    let share = length > 0 ? min(max(level(p - piece.a).dot(ab) / length, 0), 1) : 0
                    let v = level(piece.a + (piece.b - piece.a) * share - p)
                    let across = v.dot(right) * side
                    return abs(v.dot(along)) < 4 && across > 1.8 && across < 7.5
                }
            }
        }
        /// Decision 888: whether other track runs within 2 m of `p` (a mast's
        /// foot): at a diamond, beside the node, the other track's.
        func onOtherTrack(_ p: Map3DPoint, of line: Int) -> Bool {
            around(p).contains { key in
                (pieces[key] ?? []).contains { piece in
                    guard piece.line != line else { return false }
                    let ab = level(piece.b - piece.a), length = ab.dot(ab)
                    let share = length > 0 ? min(max(level(p - piece.a).dot(ab) / length, 0), 1) : 0
                    return level(piece.a + (piece.b - piece.a) * share - p).length < Self.mastClearOfTrack && abs(piece.a.y - p.y) < 3
                }
            }
        }
        let diamonds = state.track.diamonds
        /// Near enough a diamond for a mast's foot to reach the other
        /// track: the flatter the crossing, the farther out.
        func nearDiamond(_ p: Map3DPoint) -> Bool {
            diamonds.contains { level($0.point - p).length < (Self.mastOffset + Self.mastClearOfTrack) / $0.sine + 4 }
        }
        let platforms = state.platforms.laidPlatforms.compactMap { platform in Map3DStreetLife.Path(platform.line).map { (path: $0, platform: platform) } }
        /// The platform beside the track at `p` on `side`, if one is.
        func platform(at p: Map3DPoint, side: Float) -> LaidPlatform? {
            platforms.first { item in
                guard item.platform.offset * side > 0,
                      p.x >= item.path.minimum.x - 1, p.x <= item.path.maximum.x + 1,
                      p.z >= item.path.minimum.z - 1, p.z <= item.path.maximum.z + 1 else { return false }
                return zip(item.path.points, item.path.points.dropFirst()).contains { a, b in
                    let ab = level(b - a), length = ab.dot(ab)
                    guard length > 0 else { return false }
                    let share = level(p - a).dot(ab) / length
                    return share >= 0 && share <= 1 && level(a + (b - a) * share - p).length < 0.5
                }
            }?.platform
        }
        // The real lines' pieces by cell, to tell whether the track at a
        // point is laid along one run without an overhead line: the
        // nearest within 30 m.
        var real: [Cell: [(a: Map3DPoint, b: Map3DPoint, wired: Bool)]] = [:]
        for line in state.overhead.realLines {
            for (a, b) in zip(line.points, line.points.dropFirst()) {
                let low = cell(Map3DPoint(min(a.x, b.x), 0, min(a.z, b.z))), high = cell(Map3DPoint(max(a.x, b.x), 0, max(a.z, b.z)))
                guard high.x - low.x < 64, high.z - low.z < 64 else { continue }
                for x in low.x...high.x {
                    for z in low.z...high.z { real[Cell(x: x, z: z), default: []].append((a, b, line.wired)) }
                }
            }
        }
        func isWired(_ p: Map3DPoint) -> Bool {
            var nearest: (distance: Float, wired: Bool) = (30, true)
            for key in around(p) {
                for piece in real[key] ?? [] {
                    let ab = level(piece.b - piece.a), length = ab.dot(ab)
                    let share = length > 0 ? min(max(level(p - piece.a).dot(ab) / length, 0), 1) : 0
                    let distance = level(piece.a + (piece.b - piece.a) * share - p).length
                    if distance < nearest.distance { nearest = (distance, piece.wired) }
                }
            }
            return nearest.wired
        }
        /// Whether `p` lies on a street at one of its level crossings.
        func inStreet(_ p: Map3DPoint) -> Bool {
            state.streets.crossings.contains { crossing in
                let d = level(p - crossing.point)
                return abs(d.dot(crossing.along)) < Self.mastSpacing
                    && abs(d.x * crossing.along.z - d.z * crossing.along.x) <= crossing.halfWidth + 0.5
            }
        }
        var masts: [Cell: [Map3DPoint]] = [:]
        var mastBases: [Cell: [Map3DPoint]] = [:]
        // Decision 395: each line's contact wire's ends, and whether it is
        // in a tunnel.
        var wireEnds: [Cell: [(point: Map3DPoint, inTunnel: Bool)]] = [:]
        // Decision 1352: enabled quad-track main spans are routed to the
        // shared DC 1,500 V portal overhead builder; empty on non-quad worlds.
        let quadOverheadLines = state.quadTrack.overheadLineIndices
        for line in lines where !quadOverheadLines.contains(line.index) {
            let inTunnel = line.kind == .tunnel
            target = inTunnel ? .base : .wires
            // Decision 1095 (FUSE-LINE-ERA): explicit test override wins; else
            // vintage-styled lines pick steel-lattice masts on double-track or
            // mainline corridors and wooden poles on single-track branch lines.
            var lineVintageStyle = state.overhead.vintageMasts[line.index]
            if lineVintageStyle == nil, let isMainline = state.track.vintageTrackLines[line.index] {
                if isMainline {
                    lineVintageStyle = .lattice
                } else {
                    let probes: [Float] = line.path.length > 20 ? [0.25, 0.5, 0.75] : [0.5]
                    let hasParallel = probes.contains { share in
                        let sample = line.path.at(line.path.length * share)
                        return neighbour(of: line.index, at: sample.point, along: sample.along, right: sample.right, side: 1)
                            || neighbour(of: line.index, at: sample.point, along: sample.along, right: sample.right, side: -1)
                    }
                    lineVintageStyle = hasParallel ? .lattice : .wood
                }
            }
            // Decision 1937: its poles and heights by the map, but a
            // tunnel's wires under its roof and a vintage line's as they
            // were; its masts as far apart as its kind of line's, a
            // tram's, a vintage line's and a tunnel's brackets as before.
            let isTram = state.track.lightRailTrackLines.contains(line.index)
            var look = inTunnel || lineVintageStyle != nil ? Map3DOverheadLook.steel : Map3DOverheadLook(self.look.streets)
            let viaduct = state.overhead.viaducts[line.index] ?? .railway
            if isTram || (line.kind == .bridge && viaduct == .railway) { look.pole = .steel }
            let spacing = inTunnel || isTram || lineVintageStyle != nil ? Self.mastSpacing : Map3DOverheadLook.spacing(viaduct)
            // OHL-MAST-ON-DECK: with the road bridges over it too low for
            // its masts, where any of it runs under a wire.
            let regular = Self.wireSupports(line.path, spacing: spacing)
            let bridges = inTunnel || !(state.overhead.realLines.isEmpty || regular.contains { isWired(line.path.at($0).point) })
                ? [] : lowBridges(over: line.path, top: look.top)
            let supports = Self.wireSupports(regular, under: bridges, look: look)
            var wires: [(contact: Map3DPoint, messenger: Map3DPoint, lowered: Bool)?] = []
            for (order, planned) in supports.enumerated() {
                var support = planned
                let distance = support.distance
                let (p, along, right) = line.path.at(distance)
                // Decision 1753: under a stacked track or station, the
                // bore's roof is lower (``stackedCrown``): the wires hang
                // under it as under a low bridge, from the supports either
                // side of it too, so no wire rises into it between them.
                let stackedRoof = inTunnel && [distance - Self.mastSpacing, distance, distance + Self.mastSpacing].contains { at in
                    let q = line.path.at(min(max(at, 0), line.path.length)).point
                    return boreStacking(at: q).above || state.underground.undergroundStations.isUnderStackedBox(q)
                }
                if stackedRoof {
                    let room = LowBridge(from: distance, to: distance, room: Self.stackedCrown)
                    support.contact = room.contact
                    support.messenger = room.messenger
                }
                // None where the ground is drawn over the track (the
                // heights file's ground above a track the world laid lower),
                // but in a trench cut for it (decision 375) or a tunnel
                // (decision 395).
                guard support.hold != .cut, state.overhead.realLines.isEmpty || isWired(p),
                      inTunnel || drawnGround(x: p.x, z: p.z) < p.y + 1
                        || trackCover.trenches.piece(at: Map3DBaseMap.Point(x: Double(p.x), z: Double(p.z))) != nil
                else {
                    wires.append(nil)
                    continue
                }
                // Decision 1937: at a portal, no higher than the wires
                // under the bore's roof, which run on from these.
                let isEnd = order == 0 || order == supports.count - 1
                if isEnd, !inTunnel, look.messenger > Self.messengerHeight,
                   around(p).contains(where: { (portals[$0] ?? []).contains { ($0 - p).length < 1.5 } }) {
                    support.contact = min(support.contact, Self.contactHeight)
                    support.messenger = min(support.messenger, Self.messengerHeight)
                }
                let stagger: Float = order.isMultiple(of: 2) ? Self.wireStagger : -Self.wireStagger
                var contact = p + right * stagger + Map3DPoint(0, support.contact, 0)
                // Decision 395: at a portal, on from the wire on the other
                // side of it.
                if isEnd {
                    let wanted = contact
                    let others = around(p).flatMap { wireEnds[$0] ?? [] }
                    if let other = others.first(where: { $0.inTunnel != inTunnel && level($0.point - wanted).length < 1.5 && abs($0.point.y - wanted.y) < 1 }) {
                        contact = other.point
                    }
                }
                wires.append((contact, p + Map3DPoint(0, support.messenger, 0), support.lowered))
                if isEnd { wireEnds[cell(p), default: []].append((contact, inTunnel)) }
                if inTunnel {
                    // At its ends, a little way in: not in a portal's
                    // opening, where the mast outside holds the wire.
                    var at = p
                    if isEnd {
                        let inward = order == 0 ? min(Self.tunnelEndInset, line.path.length / 2)
                            : max(line.path.length - Self.tunnelEndInset, line.path.length / 2)
                        at = line.path.at(inward).point
                    }
                    addTunnelHanger(at: at, right: right, contact: contact + (at - p),
                                    crown: stackedRoof ? Self.stackedCrown : Self.boreCrown)
                    continue
                }
                // OHL-MAST-ON-DECK: under a road's bridge, from its girder;
                // at the face of one too low, nothing.
                if support.hold == .hanger {
                    // Its bar under the girder at both its ends: a deck
                    // comes down along its road from where it crosses.
                    let reach = right * Self.tunnelBracketHalfWidth
                    if let soffit = [p, p - reach, p + reach].compactMap({ roadSoffit(over: $0) }).min() {
                        addHanger(at: p, roof: soffit - Self.tunnelBracketDepth / 2, right: right, contact: contact)
                    }
                }
                if support.hold != .mast { continue }
                // Where another line ends, its mast holds this one's wire.
                if order == 0, around(p).contains(where: { (ends[$0] ?? []).contains { $0.line != line.index && level($0.point - p).length < 1.5 } }) {
                    continue
                }
                if around(p).contains(where: { (masts[$0] ?? []).contains { level($0 - p).length < 2 } }) { continue }
                let open = [Float(1), -1].filter {
                    !neighbour(of: line.index, at: p, along: along, right: right, side: $0)
                        && !(nearDiamond(p) && onOtherTrack(p + right * ($0 * Self.mastOffset), of: line.index))
                }
                // OHL-MAST-ON-DECK: nor on a side where a road's bridge is
                // over the mast, lower than its top.
                let clear = state.roadBridges.pieces.isEmpty ? open : open.filter {
                    roadSoffit(over: p + right * ($0 * Self.mastOffset)).map { $0 >= p.y + look.top + Self.bridgeClear } ?? true
                }
                guard let side = clear.first(where: { platform(at: p, side: $0) == nil }) ?? clear.first else { continue }
                // None in a street crossing the track: the wire spans over
                // it to the masts either side.
                if inStreet(p + right * (side * Self.mastOffset)) { continue }
                masts[cell(p), default: []].append(p)
                var offset = Self.mastOffset, foot: Float
                var deck: Float?
                if let standing = platform(at: p, side: side) {
                    // At its back, out of the passengers' way: an island's
                    // middle, where the mast of the track across stands
                    // too, or a side platform's fence.
                    offset = abs(standing.offset) + standing.width / 2 - (standing.island ? 0 : Self.mastFenceInset)
                    // Decision 1905: a low tram stop is no footing at
                    // that height; its mast goes down to the track's bed.
                    foot = standing.tramStop ? p.y - Self.bedDrop : p.y + Self.platformHeight
                } else if line.kind == .viaduct || line.kind == .bridge {
                    // OHL-MAST-ON-DECK: on the deck, however narrow.
                    let reach = Self.deckReach(viaduct, over: line.kind)
                    offset = Self.mastOffset(onDeck: reach)
                    // Decision 2236: on a landmark's own floor, where it has one.
                    foot = railDeck(under: [p])?.floor ?? p.y - Self.bedDrop
                    deck = reach
                } else {
                    let at = p + right * (side * offset)
                    foot = min(drawnGround(x: at.x, z: at.z), p.y - Self.bedDrop)
                }
                let base = p + right * (side * offset)
                let shared = mastBases[cell(base), default: []].contains { level($0 - base).length < Self.sharedMast }
                if !shared { mastBases[cell(base), default: []].append(base) }
                // In the parapet's line, a plinth in the parapet holds it;
                // else its footing.
                let inParapet = deck != nil && offset != Self.mastOffset
                let vintage = lineVintageStyle
                addMast(at: p, along: along, right: right * side, offset: offset, foot: foot, contact: contact, look: look,
                        pole: !shared, inParapet: inParapet, vintage: vintage)
                if !shared {
                    let useVintage = vintage != nil && !inParapet && abs(offset - Self.mastOffset) < 0.05
                    let mastTop = useVintage ? (vintage?.mastTop ?? Self.mastTop) : look.top
                    let half = (inParapet ? Self.mastPlinthWidth : Self.mastFooting) / 2
                    state.overhead.masts.append(.init(line: line.index, rails: p, foot: Map3DPoint(base.x, foot, base.z), top: p.y + mastTop,
                                                      reach: offset + half, deck: deck))
                }
            }
            // Each span in the chunk at its middle: a chunk's box holding a
            // whole line's wires would be seen, and drawn close up, from
            // all along it.
            for case let (a?, b?) in zip(wires, wires.dropFirst()) {
                // OHL-MAST-ON-DECK: where the wires come down to a bridge,
                // the messenger sags no lower than half way to the contact
                // wire.
                let sag: Float = a.lowered || b.lowered ? min(0.35, min(a.messenger.y - a.contact.y, b.messenger.y - b.contact.y) / 2) : 0.35
                let middle = (a.messenger + b.messenger) * 0.5 - Map3DPoint(0, sag, 0)
                state.overhead.wires += [(a.contact, b.contact), (a.messenger, middle), (middle, b.messenger)]
                mesh(at: middle) { mesh in
                    mesh.addWire(from: a.contact, to: b.contact, thickness: Self.wireThickness, color: Map3DPalette.overheadWire)
                    mesh.addWire(from: a.messenger, to: middle, thickness: Self.wireThickness, color: Map3DPalette.overheadWire)
                    mesh.addWire(from: middle, to: b.messenger, thickness: Self.wireThickness, color: Map3DPalette.overheadWire)
                }
            }
        }
        // Decision 1095 (FUSE-LINE-ERA): vintage trackside semaphore signals
        // and seamless timber fences along open vintage track spans (including
        // non-electrified diesel branch lines).
        if !state.track.vintageTrackLines.isEmpty {
            target = .wires
            var semaphores: [Cell: [Map3DPoint]] = [:]
            var signalOrder = 0
            for line in lines where state.track.vintageTrackLines[line.index] != nil {
                guard line.kind == .surface || line.kind == .embankment || line.kind == .cutting else { continue }
                let length = line.path.length
                guard length >= 30 else { continue }
                var candidates: [Float] = []
                if length < 80 {
                    candidates = [length * 0.5]
                } else {
                    let startInset: Float = 20
                    let endInset: Float = length - 20
                    var d = startInset
                    while d < endInset - 60 {
                        candidates.append(d)
                        d += 200
                    }
                    candidates.append(endInset)
                }
                for rawDistance in candidates {
                    let probes = [rawDistance, min(length - 4, rawDistance + 8), max(4, rawDistance - 8)]
                    var placedHere = false
                    for distance in probes where !placedHere && distance >= 2 && distance <= length - 2 {
                        let (p, along, right) = line.path.at(distance)
                        guard drawnGround(x: p.x, z: p.z) < p.y + 1, !nearDiamond(p) else { continue }
                        for side in [Float(-1), 1] {
                            let at = p + right * (side * Self.mastOffset)
                            guard !neighbour(of: line.index, at: p, along: along, right: right, side: side),
                                  !onOtherTrack(at, of: line.index),
                                  platform(at: p, side: side) == nil,
                                  !inStreet(at) else { continue }
                            if !state.roadBridges.pieces.isEmpty,
                               let soffit = roadSoffit(over: at), soffit < p.y + 7.5 { continue }
                            let nearMast = around(at).contains { (mastBases[$0] ?? []).contains { level($0 - at).length < 4 } }
                            let nearSignal = around(at).contains { (semaphores[$0] ?? []).contains { level($0 - at).length < 25 } }
                            guard !nearMast, !nearSignal else { continue }
                            let groundY = drawnGround(x: at.x, z: at.z)
                            let baseY = p.y - Self.bedDrop
                            let seatY = max(baseY, min(groundY, p.y))
                            let footY = min(groundY, seatY)
                            guard seatY - footY <= 3.0 else { continue }
                            let foot = Map3DPoint(at.x, seatY, at.z)
                            // Left-hand-running: side < 0 faces oncoming +along,
                            // side > 0 faces oncoming -along; blade always points
                            // outward away from the track loading gauge.
                            let facing = side < 0 ? along : along * -1
                            let go = signalOrder.isMultiple(of: 2)
                            mesh(at: foot) { mesh in
                                if Map3DVintageLineAccessories.addSemaphore(go: go, to: &mesh, at: foot, facingOncoming: facing),
                                   footY < seatY {
                                    mesh.addBox(base: Map3DPoint(at.x, footY, at.z), forward: along,
                                                length: 0.50, width: 0.50, height: (seatY - footY) + 0.05,
                                                top: Map3DPalette.concrete, side: Map3DPalette.concrete)
                                }
                            }
                            semaphores[cell(at), default: []].append(at)
                            signalOrder += 1
                            placedHere = true
                            break
                        }
                    }
                }
            }
            // Seamless 10 m timber fence runs along straight, level surface
            // vintage track edges, placed outside the ballast and mast line
            // (offset 3.25 m) in close-detail chunks only.
            target = .close
            let fenceOffset: Float = 3.25
            let segment = Map3DVintageLineAccessories.fenceSegmentLength
            let halfSegment = segment / 2
            for line in lines where state.track.vintageTrackLines[line.index] != nil && line.kind == .surface {
                let length = line.path.length
                guard length >= segment + 4 else { continue }
                for side in [Float(-1), 1] {
                    var distance = halfSegment + 2
                    while distance + halfSegment <= length - 2 {
                        let sample = line.path.at(distance)
                        let startSample = line.path.at(distance - halfSegment)
                        let endSample = line.path.at(distance + halfSegment)
                        if startSample.along.dot(endSample.along) > 0.992 {
                            let outward = sample.right * side
                            let midAt = sample.point + outward * fenceOffset
                            let aAt = startSample.point + startSample.right * (side * fenceOffset)
                            let bAt = endSample.point + endSample.right * (side * fenceOffset)
                            let clearOfOthers =
                                !neighbour(of: line.index, at: sample.point, along: sample.along, right: sample.right, side: side)
                                && !neighbour(of: line.index, at: startSample.point, along: startSample.along, right: startSample.right, side: side)
                                && !neighbour(of: line.index, at: endSample.point, along: endSample.along, right: endSample.right, side: side)
                                && !onOtherTrack(midAt, of: line.index) && !onOtherTrack(aAt, of: line.index) && !onOtherTrack(bAt, of: line.index)
                                && !nearDiamond(sample.point)
                                && platform(at: sample.point, side: side) == nil
                                && platform(at: startSample.point, side: side) == nil
                                && platform(at: endSample.point, side: side) == nil
                                && !inStreet(midAt) && !inStreet(aAt) && !inStreet(bAt)
                            if clearOfOthers {
                                let gMid = drawnGround(x: midAt.x, z: midAt.z)
                                let gA = drawnGround(x: aAt.x, z: aAt.z)
                                let gB = drawnGround(x: bAt.x, z: bAt.z)
                                let railBase = sample.point.y - Self.bedDrop
                                if gMid < sample.point.y + 0.5,
                                   abs(gMid - railBase) <= 0.9,
                                   abs(gA - gMid) <= 0.35,
                                   abs(gB - gMid) <= 0.35 {
                                    let foot = Map3DPoint(midAt.x, min(gMid, gA, gB), midAt.z)
                                    mesh(at: foot) { mesh in
                                        Map3DVintageLineAccessories.addWoodFence(to: &mesh, at: foot, along: sample.along, outward: outward)
                                    }
                                }
                            }
                        }
                        distance += segment
                    }
                }
            }
        }
        if !quadOverheadLines.isEmpty {
            addQuadOverheadLines()
        }
        target = .base
    }

    /// Decision 395: what holds the wires over `p` in a tunnel: a bar
    /// across under the bore's roof, its white insulator, and a drop to
    /// the contact wire.
    /// Decision 1753: under `crown`, the bore's roof over the rails there.
    mutating func addTunnelHanger(at p: Map3DPoint, right: Map3DPoint, contact: Map3DPoint, crown: Float = Map3DScene.Builder.boreCrown) {
        addHanger(at: p, roof: p.y + crown - Self.tunnelBracketDepth / 2, right: right, contact: contact)
    }

    /// Decision 395, and OHL-MAST-ON-DECK under a road bridge's girder:
    /// the bar across over `p`, its middle at height `roof`, its white
    /// insulator and the drop to the contact wire.
    mutating func addHanger(at p: Map3DPoint, roof: Float, right: Map3DPoint, contact: Map3DPoint) {
        let middle = Map3DPoint(p.x, roof, p.z), half = right * Self.tunnelBracketHalfWidth
        mesh(at: middle) { mesh in
            mesh.addWire(from: middle - half, to: middle + half, thickness: Self.tunnelBracketDepth, color: Map3DPalette.mastSteel)
            let hanger = Map3DPoint(contact.x, roof, contact.z)
            mesh.addWire(from: hanger, to: hanger - Map3DPoint(0, 0.2, 0), thickness: 0.16, color: Map3DPalette.tileWhite)
            mesh.addWire(from: hanger - Map3DPoint(0, 0.2, 0), to: contact, thickness: 0.06, color: Map3DPalette.mastSteel)
        }
    }

    /// One mast `offset` to `out` of the track's middle `p`, standing at
    /// height `foot` on a concrete footing, its arm reaching back over the
    /// track to the wire's `contact` point. When `vintage` is set on a
    /// standard-offset standalone mast, stamps the studio's wooden or
    /// steel-lattice catenary mast (`FUSE-LINE-ERA`). Decision 1937: at
    /// `look`'s heights and on its kind of pole; without `pole`, its arm
    /// alone, on the mast already there.
    mutating func addMast(at p: Map3DPoint, along: Map3DPoint, right out: Map3DPoint, offset: Float, foot: Float, contact: Map3DPoint,
                          look: Map3DOverheadLook = .steel, pole: Bool = true, inParapet: Bool = false,
                          vintage: Map3DVintageLineAccessories.MastStyle? = nil) {
        let base = Map3DPoint(p.x, foot, p.z) + out * offset
        let top = p.y + look.top
        mesh(at: base) { mesh in
            if let vintage, pole, !inParapet, abs(offset - Self.mastOffset) < 0.05 {
                let railBase = Map3DPoint(base.x, p.y, base.z)
                let inward = out * -1
                if Map3DVintageLineAccessories.addCatenaryMast(vintage, to: &mesh, at: railBase, along: along, towardTrack: inward) {
                    if foot < p.y {
                        mesh.addBox(base: base, forward: along, length: vintage.foundationWidth, width: vintage.foundationWidth,
                                    height: (p.y - foot) + 0.05, top: Map3DPalette.concrete, side: Map3DPalette.concrete)
                    }
                    // Bridge the outward wireStagger (+0.20 m -> 2.65 m) past
                    // the model's 2.55 m registration arm tip so the contact
                    // wire stays visually attached on both stagger phases.
                    let reach = Map3DVintageLineAccessories.catenaryRegistrationReach
                    let contactOffset = Map3DPoint(contact.x - railBase.x, 0, contact.z - railBase.z).dot(inward)
                    if contactOffset > reach + 0.01 {
                        let armTip = railBase + inward * reach + Map3DPoint(0, Self.contactHeight, 0)
                        mesh.addWire(from: armTip, to: contact, thickness: 0.05, color: Map3DPalette.steel)
                    }
                    return
                }
            }
            // On the ground, not into it: a chunk reaching below its ground
            // would be drawn from farther off.
            if pole {
                // OHL-MAST-ON-DECK: in a viaduct's parapet, a plinth within
                // it, its cap just over the parapet's top.
                if inParapet {
                    mesh.addBox(base: base, forward: along, length: Self.mastFooting, width: Self.mastPlinthWidth,
                                height: Map3DViaduct.parapetHeight + Self.mastPlinthCap, top: Map3DPalette.concrete, side: Map3DPalette.concrete)
                } else {
                    mesh.addBox(base: base, forward: along, length: 0.6, width: 0.6, height: 0.25,
                                top: Map3DPalette.concrete, side: Map3DPalette.concrete)
                }
                switch look.pole {
                case .steel:
                    mesh.addBox(base: base, forward: along, length: 0.22, width: 0.22, height: top - foot,
                                top: Map3DPalette.mastSteel, side: Map3DPalette.mastSteel)
                case .concrete:
                    mesh.addCylinder(base: base, radius: Map3DOverheadLook.poleRadius, height: top - foot, sides: Map3DOverheadLook.poleSides,
                                     top: Map3DPalette.concrete, side: Map3DPalette.concrete)
                }
            }
            // The arm, from the mast to a little past the wire.
            let armFrom = Map3DPoint(base.x, p.y + look.arm, base.z), armTo = Map3DPoint(contact.x, p.y + look.arm, contact.z) - out * 0.3
            mesh.addWire(from: armFrom, to: armTo, thickness: 0.11, color: Map3DPalette.mastSteel)
            // Its brace from lower on the mast, and its white insulator by
            // the mast.
            mesh.addWire(from: Map3DPoint(base.x, p.y + look.contact - 0.4, base.z), to: armFrom + (armTo - armFrom) * 0.45,
                         thickness: 0.07, color: Map3DPalette.mastSteel)
            mesh.addWire(from: armFrom + (armTo - armFrom) * 0.08, to: armFrom + (armTo - armFrom) * 0.2, thickness: 0.16, color: Map3DPalette.tileWhite)
            // The drop arm holding the contact wire.
            mesh.addWire(from: Map3DPoint(contact.x, p.y + look.arm, contact.z), to: contact, thickness: 0.06, color: Map3DPalette.mastSteel)
        }
    }
}

extension Map3DMesh {
    /// Decision 326: a square bar `thickness` thick from `a` to `b`, its
    /// four long sides and no ends: a wire, an arm, a brace.
    mutating func addWire(from a: Map3DPoint, to b: Map3DPoint, thickness: Float, color: UInt32) {
        guard let direction = (b - a).normalized else { return }
        let side = direction.cross(.up).normalized ?? Map3DPoint(1, 0, 0)
        let up = side.cross(direction)
        let h = thickness / 2
        let rim = [side + up, up - side, (side + up) * -1, side - up].map { $0 * h }
        for index in 0..<4 {
            let p = rim[index], q = rim[(index + 1) % 4]
            var corners = [a + p, b + p, b + q, a + q]
            if let normal = Self.normal(of: corners), normal.dot(p + q) < 0 { corners.reverse() }
            addQuad(corners[0], corners[1], corners[2], corners[3], color: color)
        }
    }
}
