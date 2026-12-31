import GameCore

/// Decision 964 (TRACK-KINDS): what ordinary track looks like under the
/// trains that run it, the rail reference's four kinds of track and its
/// third rail (`Railway/rail-reference/regions/taiwan/source/rail-3d/`
/// `garage-scenes/metro-kit.js`: `ballastTrack`, `slabTrack`, `guideway`,
/// `embeddedTrack`, `thirdRail`). Until now every track was ballast,
/// sleepers' bed and two rails under an overhead line, a metro's and a
/// light rail's too.
///
/// Worked out in the presentation alone, from the trains each line runs
/// (as decision 947 first worked out its beams): nothing of it is in the
/// world or a save. The three guideways of decision 951
/// (``Map3DGuideway``) are the track's own and come first.
enum Map3DTrackKind: Int, Hashable, Sendable, CaseIterable {
    /// Ballast and two rails under an overhead line: Taiwan Railway's and
    /// every train's without a kind of its own.
    case ballast
    /// A concrete bed, the rails fastened to it, under an overhead line:
    /// the High Speed Rail's (the reference's `thsr.js`).
    case slab
    /// A concrete bed and a third rail under its cover, no overhead line:
    /// the heavy metros' (`ntpc-metro.js`, `kaohsiung-metro.js`,
    /// `taichung-metro.js`).
    case thirdRail
    /// Two running pads for rubber tyres between two guide bars, no rails
    /// and no overhead line: the Wenhu line's (`wenhu.js`).
    case rubber
    /// Rails level with a lawn between kerbs on the ground, with paving
    /// on a viaduct or in a tunnel, under an overhead line: a light
    /// rail's (`ntpc-lrt.js`, `kaohsiung-lrt.js`).
    case embedded
    /// KYUSHU-OVERHEAD-LINE: a slab's concrete bed under an overhead line,
    /// on a metro's viaduct: the metros that take their power from above
    /// (``wiredMetros``), the MTR's and the Fukuoka City Subway's lines.
    case wiredMetro

    /// The track a train of `type` runs on: the people mover's
    /// (``TrainType/apm``, drawn as the Wenhu line's trains) its pads, the
    /// light metro's (``TrainType/c``, drawn as a tram) embedded, every
    /// other metro's (drawn as Taipei's high-capacity trains, which have
    /// no pantograph) a slab and a third rail, a high-speed set's a slab;
    /// ballast for the rest and for a train of no type. The same split as
    /// a depot's shed (``Map3DDepotFacilities/system(for:)``).
    init(_ type: TrainType?) {
        guard let type else {
            self = .ballast
            return
        }
        if type == .apm {
            self = .rubber
        } else if type == .c {
            self = .embedded
        } else {
            switch type.spec.family {
            case .metro: self = .thirdRail
            case .highSpeed: self = .slab
            case .railway, .special: self = .ballast
            }
        }
    }

    /// Whether an overhead line hangs over it.
    var hasOverheadLine: Bool { self != .thirdRail && self != .rubber }

    /// Whether it has two steel rails.
    var hasRails: Bool { self != .rubber }

    /// Whether a viaduct carrying it is a metro's (twin narrow girders on
    /// a round column, a bare concrete deck: ``Map3DViaduct/metro``)
    /// rather than the railway's ballasted one.
    var ridesMetroViaduct: Bool { self == .thirdRail || self == .rubber || self == .embedded || self == .wiredMetro }

    /// KYUSHU-OVERHEAD-LINE: the systems (``RealRailways/System/id``) whose
    /// metros run under an overhead line, not on a third rail: the MTR
    /// (1,500 V on its urban lines, 25 kV on the East Rail Line) and the
    /// Fukuoka City Subway (1,500 V). A metro train on a line bought from
    /// one runs on ``wiredMetro`` track.
    static let wiredMetros: Set<String> = ["hkmtr", "fksubway"]

    /// The kind of each of `world`'s trains whose track is not ballast:
    /// its type's (``init(_:)``), but a metro's on a line bought from one
    /// of the ``wiredMetros`` ``wiredMetro``.
    static func trainKinds(in world: GameWorld) -> [TrainID: Map3DTrackKind] {
        var kinds: [TrainID: Map3DTrackKind] = [:]
        for train in world.trains {
            let kind = Map3DTrackKind(train.type)
            if kind != .ballast { kinds[train.id] = kind }
        }
        let wired = Set(world.acquisitions.filter { bought in
            wiredMetros.contains { bought.realLine.hasPrefix("\($0):") }
        }.compactMap(\.line))
        guard !wired.isEmpty else { return kinds }
        for line in world.lines where wired.contains(line.id) {
            for train in line.assignedTrains where kinds[train] == .thirdRail { kinds[train] = .wiredMetro }
        }
        return kinds
    }

    // MARK: Sizes (metres) and colours

    // The reference's scenes are in units of a car 1.25 wide, so its
    // sizes are kept as shares of its rail (0.10 wide, 0.12 high) and of
    // its half gauge (0.46), against the game's rail (0.14 wide, 0.2
    // high) and gauge.

    /// The slab under the rails (the reference's a little over twice its
    /// gauge across), its top one rail's height under the rails' top.
    static let slabWidth: Float = 2.6
    static let slabTop: Float = -0.2
    /// The fastenings' dark strip under each rail.
    static let fasteningWidth: Float = 0.3

    /// The third rail: its middle out from the track's (inside a
    /// platform's edge, 1.6 m out), its top over the rails', and the
    /// cover over it.
    static let thirdRailOffset: Float = 1.35
    static let conductorWidth: Float = 0.09
    static let conductorTop: Float = 0.06
    static let coverWidth: Float = 0.26
    static let coverTop: Float = 0.2
    /// A bracket holding it every this many metres.
    static let bracketSpacing: Float = 5

    /// The rubber-tyred track: each pad's middle out from the track's
    /// (the VAL 256's tyres 1.88 m apart) and its width (wide enough for
    /// the 370's too, as the reference's "走行面取中間、做寬一點"); the
    /// guide bars out from the middle (clear of the 2.06 m car), their
    /// bottom and top over the pads.
    static let padOffset: Float = 0.94
    static let padWidth: Float = 0.5
    static let guideOffset: Float = 1.2
    static let guideBottom: Float = 0.13
    static let guideTop: Float = 0.33
    static let guidePostSpacing: Float = 4

    /// The embedded track: its lawn or paving across, the kerb each side,
    /// how far under the rails' top its surface lies, and a rail's head.
    static let embeddedWidth: Float = 2.9
    static let kerbWidth: Float = 0.25
    static let embeddedDrop: Float = 0.04
    static let embeddedRail: Float = 0.1
    static let grooveWidth: Float = 0.26
    /// Decision 1196 (TRAM-EMBEDDED-FLUSH): rail depth and groove drop when
    /// embedded rails sit flush in a street's asphalt surface
    /// (``Map3DScene/Builder/embeddedFlushLift`` over road top).
    static let embeddedFlushRailDepth: Float = 0.025
    static let embeddedFlushGrooveDrop: Float = 0.006

    static let slabColour = Map3DPalette.trackSlab
    static let padColour = Map3DPalette.trackPad
    static let fastening = Map3DPalette.trackFastening
    static let cover = Map3DPalette.thirdRailCover
    static let insulator = Map3DPalette.trackInsulator
    static let paving = Map3DPalette.trackPaving
    static let lawn = Map3DPalette.trackLawn

    // MARK: Which track

    /// The kind of the trains `line` runs in `world`: `nil` when it has
    /// none (it says nothing of its track), ballast when they are of more
    /// than one kind. A high-speed line's is a slab whatever set runs it,
    /// and with none (decision 2445: its viaduct is the High Speed Rail's
    /// from the start).
    static func kind(of line: ServiceLine, kinds: [TrainID: Map3DTrackKind]) -> Map3DTrackKind? {
        if line.isHighSpeed { return .slab }
        let trains = line.assignedTrains
        guard !trains.isEmpty else { return nil }
        let found = Set(trains.map { kinds[$0] ?? .ballast })
        return found.count == 1 ? found.first : .ballast
    }

    /// Each edge of `world`'s track that is not ballast, and its kind:
    /// every edge the journey of a line of one kind runs on (its own and
    /// each stopping pattern's with a train, and a ring's both ways round:
    /// decision 1908), but those a line of another
    /// kind runs on too, which stay ballast. Of the ballast lines only
    /// those calling at a station one of the others calls at are driven:
    /// a line elsewhere does not reach their track. Decision 2445: and the
    /// track no line runs on that is joined to it (``joined(to:in:driving:)``):
    /// a crossover, a loop, a siding, a turnback. Empty when every train
    /// runs on ballast.
    static func edges(in world: GameWorld) -> [TrackEdgeID: Map3DTrackKind] {
        let kinds = trainKinds(in: world)
        let own = world.lines.map { kind(of: $0, kinds: kinds) }
        let stations = Set(zip(world.lines, own).filter { $0.1 != nil && $0.1 != .ballast }.flatMap(\.0.stops))
        let quadGroups = Map3DQuadTrackGroups.activeGroups(in: world)
        guard !stations.isEmpty || !quadGroups.isEmpty else { return [:] }
        var laid: [TrackEdgeID: Map3DTrackKind] = [:]
        if !stations.isEmpty {
            // `all`: its services with no train too.
            func edges(of line: ServiceLine, all: Bool = false) -> Set<TrackEdgeID> {
                var services: [Int?] = line.trains.isEmpty && !all ? [] : [nil]
                for (index, pattern) in line.patterns.enumerated() where !pattern.trains.isEmpty || all { services.append(index) }
                var journeys = services.map { world.lineJourney(line.id, pattern: $0) }
                // Decision 1908: a ring's own journey is its inner lap
                // alone; its outer trains run on the other track.
                if line.isRing, !line.trains.isEmpty || all { journeys.append(world.ringJourney(line.id, way: .outer)) }
                var found = Set<TrackEdgeID>()
                for case let journey? in journeys {
                    for leg in GameWorld.legEdges(of: journey) { found.formUnion(leg.edges) }
                }
                return found
            }
            for (line, own) in zip(world.lines, own) {
                guard let own else { continue }
                if own == .ballast, !line.stops.contains(where: stations.contains) { continue }
                for edge in edges(of: line, all: line.isHighSpeed) {
                    if let other = laid[edge], other != own {
                        laid[edge] = .ballast
                    } else {
                        laid[edge] = own
                    }
                }
            }
            // Decision 1196: crossovers and turnback switches linking two embedded
            // tram tracks (with no non-embedded track touching them) are embedded
            // too, so streetcar crossovers flush with the road instead of standing
            // out as raised ballast in the middle of the avenue. Decision 2445:
            // every kind's, and the rest of the track no line runs on.
            laid.merge(joined(to: laid, in: world) { edges(of: $0, all: true) }) { own, _ in own }
        }
        // Decision 1352: enabled quad-track members (including stopping sidings
        // and crossovers) explicitly take conventional ballast/slab + DC 1,500 V
        // overhead catenary without adding `jrwest` to `wiredMetros` or touching
        // any non-member line such as the Osaka Loop Line.
        if !quadGroups.isEmpty {
            for group in quadGroups {
                for edge in group.allOwnedEdges {
                    let resolved = group.resolvedTrackKind(for: edge)
                    if resolved == .ballast {
                        laid.removeValue(forKey: edge)
                    } else {
                        laid[edge] = resolved
                    }
                }
            }
        }
        return laid.filter { $0.value != .ballast }
    }

    /// Decision 2445: the track no line runs on that takes the kind of the
    /// track it is joined to. `laid` is the kind of each edge the lines run
    /// on, ballast where they share it. Left on ballast, a high-speed
    /// station's crossovers and sidings stood out as dark blocks, cut off
    /// square, on the pale deck of its viaduct.
    ///
    /// - An edge whose both ends are on track of one kind alone (a
    ///   crossover).
    /// - From there along the track no line runs on (a loop, a station's
    ///   end, a siding, a depot's leads), up to where another kind's track
    ///   or any other line's begins: a link both reach, one to a railway's
    ///   too, stays ballast. `driving` gives the edges a line runs on, asked only of
    ///   the lines that call on what was found.
    /// - But a depot's own track on the ground, its yard, keeps its
    ///   ballast (decision 1908); a street tram's with a bridge along it
    ///   too (decision 2468).
    ///
    /// The same way round as the high-speed viaducts' own track
    /// (``Map3DScene/Builder/highSpeedTrack(in:)``).
    static func joined(to laid: [TrackEdgeID: Map3DTrackKind], in world: GameWorld,
                       driving: (ServiceLine) -> Set<TrackEdgeID>) -> [TrackEdgeID: Map3DTrackKind] {
        guard laid.values.contains(where: { $0 != .ballast }) else { return [:] }
        let network = world.network
        var at: [TrackNodeID: [TrackEdge]] = [:]
        var touching: [TrackNodeID: Set<Map3DTrackKind>] = [:]
        for edge in network.edges {
            for node in [edge.from, edge.to] {
                at[node, default: []].append(edge)
                if let kind = laid[edge.id] { touching[node, default: []].insert(kind) }
            }
        }
        // The one kind of track at a node; `nil` with none, or with two.
        func only(_ node: TrackNodeID) -> Map3DTrackKind? {
            guard let kinds = touching[node], kinds.count == 1, let kind = kinds.first, kind != .ballast else { return nil }
            return kind
        }
        /// Each edge reached from track of a kind, and the kinds that do,
        /// none of `held` nor through its ends. `held`, another line's,
        /// counts as ballast.
        func reach(held: Set<TrackEdgeID>) -> [TrackEdgeID: Set<Map3DTrackKind>] {
            let shut = Set(network.edges.filter { held.contains($0.id) }.flatMap { [$0.from, $0.to] })
            var found: [TrackEdgeID: Set<Map3DTrackKind>] = [:]
            for kind in Set(laid.values).union([.ballast]) {
                var open = kind == .ballast ? touching.filter { $0.value.contains(.ballast) }.map(\.key) + shut
                    : touching.keys.filter { only($0) == kind && !shut.contains($0) }
                var seen = Set(open)
                while let node = open.popLast() {
                    for edge in at[node] ?? [] where laid[edge.id] == nil && !held.contains(edge.id) {
                        found[edge.id, default: []].insert(kind)
                        let next = edge.from == node ? edge.to : edge.from
                        // On from track with none of the lines' alone.
                        guard touching[next] == nil, !shut.contains(next), seen.insert(next).inserted else { continue }
                        open.append(next)
                    }
                }
            }
            return found
        }
        var found = reach(held: [])
        // The lines that call on it but were not asked above: one on
        // ballast elsewhere, one with no trains.
        var held = Set<TrackEdgeID>()
        for line in world.lines where line.stops.contains(where: { network.platforms(of: $0).contains { found[$0.edge].map { $0 != [.ballast] } ?? false } }) {
            held.formUnion(driving(line))
        }
        held.subtract(laid.keys)
        if !held.isEmpty { found = reach(held: held) }
        var kinds = found.compactMapValues { $0.count == 1 && $0 != [.ballast] ? $0.first : nil }
        for edge in network.edges where laid[edge.id] == nil {
            if let kind = only(edge.from), kind == only(edge.to) { kinds[edge.id] = kind }
        }
        // The yards: the track found that is joined to a depot's sidings
        // short of the lines' own, where it lies on the ground and no other
        // station has a platform on it.
        var sidings = Set<TrackEdgeID>(), open: [TrackEdge] = []
        for depot in world.stations where depot.isDepot {
            for platform in network.platforms(of: depot.id) where kinds[platform.edge] != nil {
                guard let edge = network.edge(platform.edge), sidings.insert(edge.id).inserted else { continue }
                open.append(edge)
            }
        }
        while let edge = open.popLast() {
            for node in [edge.from, edge.to] where touching[node] == nil {
                for next in at[node] ?? [] where kinds[next.id] != nil && sidings.insert(next.id).inserted { open.append(next) }
            }
        }
        for station in world.stations where !station.isDepot { sidings.subtract(network.platforms(of: station.id).map(\.edge)) }
        // Decision 2468: a street tram's yard is one however it lies: a
        // siding of 浦上車庫's bank that crosses a road on a bridge stood
        // out as street track, with a tram stop in the air on it.
        for id in sidings {
            guard let spans = network.edge(id)?.sectionSpans else { continue }
            if kinds[id] == .embedded ? spans.contains(where: \.kind.isGroundLevel) : spans.allSatisfy(\.kind.isGroundLevel) { kinds[id] = nil }
        }
        return kinds
    }

    /// Decision 1901: whether the real line bought as `realLine`
    /// (``LineAcquisition/realLine``, `krtc:C`) is a light rail or a
    /// street tram: one the light metro (``TrainType/c``) runs.
    static func isLightRail(realLine: String) -> Bool {
        let parts = realLine.split(separator: ":", maxSplits: 1)
        guard parts.count == 2 else { return false }
        return DemoRealLines.trainType(ofLine: "\(parts[0])|\(parts[1])", system: String(parts[0])) == .c
    }

    /// Decision 1901: the edges of `world`'s track that are a light rail's
    /// or a street tram's, whose crossings with a road have no barriers
    /// and no bells: the embedded ones of `kinds` (``edges(in:)``), those a
    /// light rail's purchase laid, and the track joined to them that no
    /// train is timetabled over (a depot's yard, drawn on ballast). Not that track where another kind of train calls
    /// anywhere on the track it is joined to: it may run over it.
    static func lightRailEdges(in world: GameWorld, kinds: [TrackEdgeID: Map3DTrackKind]) -> Set<TrackEdgeID> {
        let own = Set(kinds.filter { $0.value == .embedded }.keys)
        let bought = world.acquisitions.filter { isLightRail(realLine: $0.realLine) }
        let seeds = own.union(bought.flatMap { $0.track ?? [] })
        guard !seeds.isEmpty else { return [] }
        // The stops of every line with trains of another kind.
        let trains = trainKinds(in: world)
        var others = Set<TrackEdgeID>()
        for line in world.lines {
            guard let kind = kind(of: line, kinds: trains), kind != .embedded else { continue }
            for stop in line.stops { others.formUnion(world.network.platforms(of: stop).map(\.edge)) }
        }
        var at: [TrackNodeID: [TrackEdge]] = [:]
        for edge in world.network.edges {
            at[edge.from, default: []].append(edge)
            at[edge.to, default: []].append(edge)
        }
        var found = own, seen = Set<TrackEdgeID>()
        for seed in seeds where !seen.contains(seed) {
            guard let start = world.network.edge(seed) else { continue }
            var joined: Set<TrackEdgeID> = [seed], next = [start]
            while let edge = next.popLast() {
                for other in (at[edge.from] ?? []) + (at[edge.to] ?? []) where joined.insert(other.id).inserted { next.append(other) }
            }
            seen.formUnion(joined)
            if joined.isDisjoint(with: others) { found.formUnion(joined) }
        }
        return found
    }

    // MARK: Drawing

    /// The bed under `kind`'s rails (or pads) along `line` (the rails'
    /// top) where ballast would lie, `depth` metres deep under
    /// ``Map3DScene/Builder/bedDrop``: concrete, and on it the embedded
    /// track's kerbs and its lawn (`green`) or paving, level with the
    /// rails.
    /// Decision 2349: `lean`, how the track stands on a curve.
    static func addBed(_ kind: Map3DTrackKind, along line: [Map3DPoint], depth: Float, green: Bool, lean: Map3DRibbonLean? = nil,
                       into mesh: inout Map3DMesh) {
        typealias Builder = Map3DScene.Builder
        let concrete = Map3DPalette.concrete
        mesh.addRibbon(along: line, width: Builder.bedTop, lift: -Builder.bedDrop, depth: depth, top: concrete, side: concrete,
                       topPaint: Builder.concrete, sidePaint: Builder.concrete, lean: lean?.standing(.hinged))
        guard kind == .embedded else { return }
        addEmbeddedSurface(along: line, green: green, into: &mesh)
    }

    /// The embedded track's surface on what carries it (a bed, a deck):
    /// kerbs and the lawn or paving between them, up to the rails' top.
    static func addEmbeddedSurface(along line: [Map3DPoint], green: Bool, into mesh: inout Map3DMesh) {
        let concrete = Map3DPalette.concrete
        for side in [Float(-1), 1] {
            mesh.addRibbon(along: line, width: kerbWidth, offset: side * (embeddedWidth + kerbWidth) / 2, lift: 0, depth: Map3DScene.Builder.bedDrop,
                           top: concrete, side: concrete)
        }
        mesh.addRibbon(along: line, width: embeddedWidth, lift: -embeddedDrop, top: green ? lawn : paving)
    }

    /// What `kind` has in place of ballast track's two rails, drawn at
    /// every distance: the rubber-tyred track's two pads. The others keep
    /// their rails (the embedded track's narrow heads are
    /// ``addRails(_:along:gauge:into:)``'s).
    static func addPads(along line: [Map3DPoint], into mesh: inout Map3DMesh) {
        for side in [Float(-1), 1] {
            mesh.addRibbon(along: line, width: padWidth, offset: side * padOffset, lift: 0, depth: Map3DScene.Builder.bedDrop,
                           top: padColour, side: Map3DPalette.concrete)
        }
    }

    /// The embedded track's rails: their heads alone, level with the
    /// surface, `offset` out from the middle.
    static func addEmbeddedRail(along line: [Map3DPoint], offset: Float, depth: Float = embeddedDrop, into mesh: inout Map3DMesh) {
        mesh.addRibbon(along: line, width: embeddedRail, offset: offset, lift: 0, depth: depth, top: Map3DPalette.railTop,
                       side: Map3DPalette.rail)
    }

    /// Decision 1196: close-up rail grooves for street-flushed embedded track,
    /// seated ``embeddedFlushGrooveDrop`` below the rail top so they stay
    /// cleanly above the road asphalt without z-fighting.
    static func addEmbeddedFlushDetails(along line: [Map3DPoint], railOffset: Float, into mesh: inout Map3DMesh) {
        for side in [Float(-1), 1] {
            mesh.addRibbon(along: line, width: grooveWidth, offset: side * railOffset, lift: -embeddedFlushGrooveDrop, top: fastening)
        }
    }

    /// `kind`'s small parts, seen close up only: the slab under the rails
    /// and their fastenings (`railOffset` out), the third rail under its
    /// cover on its brackets, the guide bars on their posts, the grooves
    /// beside the embedded rails.
    /// Decision 2349: `leaning`, `line` where its track leans on a curve, in
    /// place of it (a tram's and a rubber-tyred track are always level).
    static func addDetails(_ kind: Map3DTrackKind, along line: [Map3DPoint], railOffset: Float, leaning: Map3DLeaningLine? = nil,
                           into mesh: inout Map3DMesh) {
        let bedDrop = Map3DScene.Builder.bedDrop
        let line = leaning?.points ?? line, lean = leaning?.lean
        switch kind {
        case .ballast:
            break
        case .slab, .thirdRail, .wiredMetro:
            let slabStart = mesh.vertices.count
            mesh.addRibbon(along: line, width: slabWidth, lift: slabTop, depth: bedDrop + slabTop, top: slabColour, side: slabColour, beat: .slabs,
                           lean: lean?.standing(.standing))
            mesh.makeNightLit(from: slabStart)
            for side in [Float(-1), 1] {
                mesh.addRibbon(along: line, width: fasteningWidth, offset: side * railOffset, lift: slabTop + 0.02, top: fastening, lean: lean)
            }
            guard kind == .thirdRail else { break }
            mesh.addRibbon(along: line, width: conductorWidth, offset: thirdRailOffset, lift: conductorTop, depth: 0.06, top: Map3DPalette.railTop,
                           side: Map3DPalette.rail, lean: lean)
            mesh.addRibbon(along: line, width: coverWidth, offset: thirdRailOffset, lift: coverTop, depth: 0.08, top: cover,
                           side: Map3DColor.shaded(cover, 0.82), lean: lean)
            addPosts(along: line, every: bracketSpacing, offset: thirdRailOffset + 0.08, across: 0.1, bottom: -bedDrop, top: coverTop - 0.02,
                     colour: insulator, leaning: leaning, into: &mesh)
        case .rubber:
            let slabStart = mesh.vertices.count
            mesh.addRibbon(along: line, width: 2 * guideOffset + 0.4, lift: slabTop, depth: bedDrop + slabTop, top: slabColour, side: slabColour,
                           beat: .slabs)
            mesh.makeNightLit(from: slabStart)
            for side in [Float(-1), 1] {
                mesh.addRibbon(along: line, width: 0.06, offset: side * guideOffset, lift: guideTop, depth: guideTop - guideBottom,
                               top: Map3DPalette.railTop, side: Map3DPalette.steel)
                addPosts(along: line, every: guidePostSpacing, offset: side * (guideOffset + 0.08), across: 0.1, bottom: slabTop, top: guideTop - 0.03,
                         colour: insulator, into: &mesh)
            }
        case .embedded:
            for side in [Float(-1), 1] {
                mesh.addRibbon(along: line, width: grooveWidth, offset: side * railOffset, lift: -embeddedDrop + 0.015, top: fastening)
            }
        }
    }

    /// A post 0.1 m along the line every `spacing` metres of it, half a
    /// spacing in from its start, `offset` right of its middle, `across`
    /// wide, from `bottom` to `top` over the rails' top.
    static func addPosts(along line: [Map3DPoint], every spacing: Float, offset: Float, across: Float, bottom: Float, top: Float, colour: UInt32,
                         leaning: Map3DLeaningLine? = nil, into mesh: inout Map3DMesh) {
        guard let path = Map3DStreetLife.Path(line), top > bottom else { return }
        var distance = spacing / 2
        while distance < path.length {
            let at = path.at(distance)
            if let forward = Map3DPoint(at.along.x, 0, at.along.z).normalized {
                let right = Map3DPoint(-forward.z, 0, forward.x), start = mesh.vertices.count
                mesh.addBox(base: at.point + right * offset + Map3DPoint(0, bottom, 0), forward: forward, length: 0.1, width: across,
                            height: top - bottom, top: colour, side: colour)
                if let leaning { mesh.lean(from: start, about: at.point, facing: forward, leaning.pose(at: distance)) }
            }
            distance += spacing
        }
    }
}

/// Decision 964: what tells whether the kinds of the track can have
/// changed without the track's count changing: every line with a train,
/// its trains' kinds, its stops and which of its stopping patterns have
/// trains. Empty while every train runs on ballast. Decision 2445: and the
/// lines with no train, whose track takes no other's kind. For the 3D
/// map's scene key.
public struct Map3DTrackKindSignature: Hashable, Sendable {
    let lines: [Int]

    public init(world: GameWorld) {
        let kinds = Map3DTrackKind.trainKinds(in: world)
        var lines: [Int] = []
        var special = false
        for line in world.lines {
            let trains = line.assignedTrains
            let fast = line.isHighSpeed
            let mask = trains.reduce(fast ? 1 << Map3DTrackKind.slab.rawValue : 0) { $0 | 1 << (kinds[$1] ?? .ballast).rawValue }
            if !trains.isEmpty || fast, mask != 1 << Map3DTrackKind.ballast.rawValue { special = true }
            var hasher = Hasher()
            hasher.combine(line.id.rawValue)
            hasher.combine(mask)
            hasher.combine(fast)
            hasher.combine(line.stops)
            hasher.combine(line.patterns.map(\.trains.isEmpty))
            hasher.combine(line.trains.isEmpty)
            lines.append(hasher.finalize())
        }
        self.lines = special ? lines : []
    }
}

extension Map3DScene.Builder {
    /// Decision 976: the track that is not ballast, kept while the scene is
    /// built (``LayerStates/trackKinds``).
    struct TrackKindState {
        /// Decision 964: the kind of each edge that is not ballast, once
        /// worked out (``trackKinds(of:)``).
        var trackKindEdges: [TrackEdgeID: Map3DTrackKind]?
        /// Decision 1901: the light rails' and street trams' edges, once
        /// worked out (``lightRailEdges(of:)``).
        var lightRailEdges: Set<TrackEdgeID>?
    }

    /// Decision 964: the kind of each edge of `snapshot`'s track that is
    /// not ballast (``Map3DTrackKind/edges(in:)``, kept by the scene's
    /// shared build).
    mutating func trackKinds(of snapshot: RailwaySnapshot) -> [TrackEdgeID: Map3DTrackKind] {
        if let trackKindEdges = state.trackKinds.trackKindEdges { return trackKindEdges }
        let edges = shared.trackKinds(of: snapshot, world: world)
        state.trackKinds.trackKindEdges = edges
        return edges
    }

    /// Decision 1901: the edges of `snapshot`'s track whose crossings with
    /// a road have no barriers (``Map3DTrackKind/lightRailEdges(in:kinds:)``,
    /// kept by the scene's shared build).
    mutating func lightRailEdges(of snapshot: RailwaySnapshot) -> Set<TrackEdgeID> {
        if let lightRailEdges = state.trackKinds.lightRailEdges { return lightRailEdges }
        let edges = shared.lightRailEdges(of: snapshot, world: world)
        state.trackKinds.lightRailEdges = edges
        return edges
    }
}

/// Decision 964: the track kinds' colours, the reference kit's materials
/// (`slab`, `pad`, `fastener`, `cover`, `insulator`, `paving`), which the
/// palette had no concrete, yellowed cover or lawn close enough to stand
/// for; the lawn is its `#5f8a48` lightened to sit with the game's ground.
extension Map3DPalette {
    /// A slab track's concrete bed.
    static let trackSlab = Map3DColor.rgb(0xBDB8AB)
    /// A rubber-tyred train's running pads, darker than their bed.
    static let trackPad = Map3DColor.rgb(0x8D8F8C)
    /// The fastenings along a slab track's rails.
    static let trackFastening = Map3DColor.rgb(0x4A4C4E)
    /// A third rail's cover board.
    static let thirdRailCover = Map3DColor.rgb(0xD6CBA2)
    /// The brackets and posts that hold a third rail or a guide bar.
    static let trackInsulator = Map3DColor.rgb(0x6F6257)
    /// An embedded track's paving on a viaduct and in a tunnel.
    static let trackPaving = Map3DColor.rgb(0x9D9A90)
    /// An embedded track's lawn.
    static let trackLawn = Map3DColor.rgb(0x86A96B)
}
