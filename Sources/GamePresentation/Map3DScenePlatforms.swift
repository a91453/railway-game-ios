import GameCore

/// The platforms beside the player's track on the native 3D map (decision
/// 229, 392). Moved as they were out of `Map3DScene.swift` (TRACK-SPLIT),
/// whose builder these belong to.
extension Map3DScene.Builder {
    /// Decision 976: the platforms as laid, kept while the scene is built
    /// (``LayerStates/platforms``).
    struct PlatformState {
        /// Decision 263: the platforms' lines.
        var platformLines: [[Map3DPoint]] = []
        var guides: [Map3DScene.PlatformGuide] = []
        /// Decision 321: the platforms as laid, for the station kit.
        var laidPlatforms: [LaidPlatform] = []
        /// Decision 2452: the colour each line is drawn in where the palette
        /// gives it another than its own (``Map3DLineBands/colours``), for
        /// the transfer signs.
        var lineColours: [LineID: Int] = [:]
        /// Decision 1905: where a viaduct's parapet gives way to a low
        /// platform (``Map3DLightRailStation/Opening``).
        var openings: [Map3DLightRailStation.Opening] = []
        /// Decision 2438: the station landmarks' own platforms, as read
        /// (``stationDeck(for:line:side:snapshot:frame:decks:whole:owned:)``).
        var decks = Map3DStationDecks()
    }

    // MARK: Platforms

    /// Each platform beside its track: towards the other platform of
    /// its station across the next track within 15 m (an island
    /// between them), else on the side clear of other track, the left
    /// first; with a canopy. Decision 392: only where it stands clear
    /// of every other track, its edge as far from that one's middle as
    /// from its own, and at least ``narrowestPlatform`` wide; where
    /// there is no such room either side (the high-speed demo's through
    /// tracks between their loops, 5 m apart), none.
    /// Decision 1200: when `suppressed` is `nil` (the default), asks
    /// standing station landmarks whether any covered station suppresses
    /// generic platform slabs; pass `[:]` to keep all generic slabs (e.g.
    /// `before` comparison renders).
    mutating func addPlatforms(_ snapshot: RailwaySnapshot, frame: RealWorldFrame? = nil,
                               suppressed: [StationID: Map3DStationLandmark.PlatformSuppression]? = nil) {
        // Decision 1434: those laid here, from this one on.
        let firstLaid = state.platforms.laidPlatforms.count
        // Decision 860: those in tunnels, in their stations' boxes.
        addUndergroundPlatforms()
        let suppressed = suppressed ?? (frame ?? RealWorldFrame(world: world)).map {
            stationLandmarkSuppressions(snapshot, frame: $0, anchors: stationPlatformAnchors(of: snapshot).middles, onlySuppressing: true)
        } ?? [:]
        let platforms = snapshot.platforms.filter { $0.points.count > 1 && $0.structure != .tunnel }
        let middles = platforms.map { point($0.points[$0.points.count / 2]) }
        let neighbors = TrackNeighbors(snapshot.edges.map { ($0.edge.id, $0.geometry.points.map(point)) })
        let fast = world.highSpeedStations
        // Decision 1060: none beside a high-speed station's through tracks.
        let through = throughPlatforms(of: platforms, middles: middles)
        // Decision 947: beside a guideway, level with its cars' doors
        // and clear of its widest car.
        let guided = guideways(of: snapshot).edges
        // Decision 1033: the street trams' stops, beside embedded track.
        let kinds = trackKinds(of: snapshot)
        // Decision 1905: the light rails' stops, the studio's model too.
        let lightRail = lightRailPlatforms(of: platforms, kinds: kinds, frame: frame ?? RealWorldFrame(world: world))
        // Height plan, phase 3: whose viaduct a raised platform rests on.
        let fastTrack = highSpeedTrack()
        // Decision 1153: a signal station's track has no platform, as no
        // one boards there: the train stops by the track's end.
        let signals = Set(world.stations.filter(\.isSignal).map(\.id))
        for platform in state.underground.laidUnderground where !signals.contains(platform.station) {
            guard let edge = platform.edge else { continue }
            state.platforms.guides.append(.init(station: platform.station, edge: edge, line: platform.line, offset: platform.offset))
        }
        // Decision 1352: explicit quad-track island and side platforms (`nil`
        // on every non-quad world so existing lines follow their exact prior path).
        let quadIndex = Map3DQuadTrackGroups.index(in: world, snapshot: snapshot)
        let quadHandled: Set<QuadHandledPlatformKey> = quadIndex.map {
            addQuadPlatforms(snapshot, quadIndex: $0, suppressed: suppressed)
        } ?? []
        for (index, platform) in platforms.enumerated() {
            guard platform.points.contains(where: { contains(x: Double($0.x), y: Double($0.y)) }) else { continue }
            if !quadHandled.isEmpty,
               quadHandled.contains(QuadHandledPlatformKey(station: platform.platform.station, edge: platform.platform.edge)) {
                continue
            }
            var line = platform.points.map { point($0) + Self.lifted }
            // Decision 1196: flush surface tram stops onto the unified roadbed
            // matching the flushed embedded rails beside them.
            if guided[platform.platform.edge] == nil, kinds[platform.platform.edge] == .embedded,
               platform.structure == .surface, !state.roadBed.isEmpty {
                line = flushEmbeddedLine(line, isOnGround: true).points
            }
            let isQuadEdge = quadIndex?.owns(platform.platform.edge) ?? false
            if (!isQuadEdge && through.contains(index)) || signals.contains(platform.platform.station) {
                state.platforms.platformLines.append(line) // Decision 263: no street over it.
                continue
            }
            let middle = middles[index]
            let guideway = guided[platform.platform.edge]
            let edge = guideway?.platformEdge ?? (!isQuadEdge && fast.contains(platform.platform.station) ? Self.highSpeedPlatformEdge : Self.platformEdge)
            let near = Self.nearestTracks(beside: line, others: neighbors.near(line, excluding: platform.platform.edge))
            let placing = platformPlacing(index, of: platforms, middles: middles, line: line, near: near, edge: edge, through: through)
            let side = placing.side, curved = placing.curved, partner = placing.partner
            var width = placing.width
            if guideway == nil, let stands = lightRail[index],
               suppressed[platform.platform.station]?.suppresses(platform.structure) != true,
               Map3DLightRailStation.stands(length: Map3DStreetLife.Path(line)?.length ?? 0, island: partner || curved != nil,
                                            room: near[side > 0 ? 1 : 0]) {
                state.platforms.platformLines.append(line) // Decision 263: no street over it.
                addLightRailPlatform(platform, line: line, side: side, stands: stands)
                continue
            }
            // Decision 1033: a street tram's stop, low and unroofed, the
            // studio's model in place of the platform and its canopy.
            let stop = guideway == nil && Map3DTramStop.stands(
                track: kinds[platform.platform.edge], structure: platform.structure,
                length: Map3DStreetLife.Path(line)?.length ?? .infinity, island: partner || curved != nil)
            if stop { width = min(width, Map3DTramStop.width) }
            // Decision 947: what stands on a platform stands
            // ``platformHeight`` over its line, so a guideway's platform's
            // line is raised (or lowered) by the difference.
            let rise = guideway.map { $0.platformTop - Self.platformHeight } ?? (stop ? Map3DTramStop.top - Self.platformHeight : 0)
            var laid = rise == 0 ? line : line.map { $0 + Map3DPoint(0, rise, 0) }
            state.platforms.platformLines.append(laid) // Decision 263: no street over it.
            // Keep the rail height even at low tram stops. A landmark
            // replaces the slab but trains still use its platform edge.
            let standBack = stop ? Map3DTramStop.standBack(track: line, side: side, edge: edge) : 0
            state.platforms.guides.append(.init(station: platform.platform.station, edge: platform.platform.edge,
                                                line: line, offset: side * (edge + standBack)))
            // Decision 1200: a station landmark that models its own platforms
            // omits the game's generic slabs and props while keeping
            // `platformLines` (street exclusion) and `stationRoom` clearance.
            // Decision 2438: its waiting crowd is laid after them all;
            // decision 2442: and the strip from the trains to its edge.
            if suppressed[platform.platform.station]?.suppresses(platform.structure) == true { continue }
            // An island's `width` is its half on this track's side: the
            // whole of it is held to the narrowest, as its partner was
            // picked (decision 856; before, an island 2 to 4 m wide
            // between tracks 5.2 to 7.2 m apart, the Xinbeitou Branch
            // Line's, was picked and then not drawn at all).
            let island = partner || curved != nil
            guard (island ? 2 * width : width) >= Self.narrowestPlatform else { continue }
            let offset = side * (edge + standBack + width / 2)
            // Decision 2468: a street tram's stops at a street across it.
            if !stop, curved == nil, guideway == nil, platform.structure == .surface, kinds[platform.platform.edge] == .embedded {
                laid = clearOfStreets(laid, offset: offset, width: width)
            }
            // Decision 259: its waiting crowd, and the station's passengers
            // outside; decision 1210: omit `.stationFront` behind island
            // platforms (partner track sits 5 m out), elevated/bridge decks,
            // and street tram stops so pedestrians never land on tracks.
            let hasStationFront = !island && !stop && platform.structure == .surface
            addStationLife(line: laid, offset: offset, width: width, station: platform.platform.station, outside: hasStationFront)
            if stop, let path = Map3DStreetLife.Path(line) {
                // HEIGHT-AUDIT 1: the model's foot is the rails (its z 0),
                // so it is placed on `line`, not on `laid`, which is
                // lowered for what stands on it; on `laid` its top was
                // 0.45 m under the rails.
                let at = path.at(path.length / 2)
                let edgePoint = at.point + at.right * (side * (edge + standBack)), back = at.right * side
                let saved = target
                for (level, full) in [(Target.near, true), (.far, false)] {
                    target = level
                    let model = Map3DTramStop.placed(full: full, edge: edgePoint, along: at.along, back: back)
                    mesh(at: middle) { $0.append(model) }
                }
                target = saved
                state.platforms.laidPlatforms.append(LaidPlatform(station: platform.platform.station, line: laid, offset: offset, width: width,
                                                                  structure: platform.structure, island: false,
                                                                  edge: platform.platform.edge, tramStop: true))
                continue
            }
            // Height plan, phase 3: on the ground its walls reach down
            // to the ground under each edge (a retaining wall where it
            // stands on a bank or across a slope); on a viaduct it rests
            // on the deck, widened under it.
            let depth = Self.platformHeight + Self.bedDrop + rise
            let raised = platform.structure == .elevated || platform.structure == .bridge
            let halves = curved.map { $0.map { $0 / 2 } } ?? Array(repeating: width / 2, count: laid.count)
            let shifts = curved.map { $0.map { side * (edge + $0 / 2) } } ?? Array(repeating: offset, count: laid.count)
            let drops = raised ? nil : platformDrops(along: laid, shifts: shifts, halves: halves, depth: depth)
            var onDeck = false
            if raised, guideway == nil {
                let viaduct: Map3DViaduct = fastTrack.contains(platform.platform.edge) ? .highSpeed
                    : (kinds[platform.platform.edge] ?? .ballast).ridesMetroViaduct ? .metro : .railway
                // Not on a railway's truss, whose sides stand where the
                // slab would run.
                if viaduct != .railway || platform.structure != .bridge {
                    // (A bridge's concrete is its own colour, as its deck's.)
                    addPlatformDeck(under: laid, shifts: shifts, halves: halves, side: side, look: viaduct.look(),
                                    concrete: platform.structure == .bridge ? Map3DPalette.bridge : Map3DPalette.concrete, at: middle)
                    onDeck = true
                }
            }
            mesh(at: middle) { mesh in
                mesh.addRibbon(along: laid, width: width, offset: offset, lift: Self.platformHeight, depth: depth,
                               top: Map3DPalette.platform, side: Map3DPalette.platform, topPaint: Self.paving, sidePaint: Self.concrete,
                               widths: curved, offsets: curved?.map { side * (edge + $0 / 2) }, drops: drops)
                Self.addPlatformEnds(along: laid, shifts: shifts, halves: halves, depth: depth, drops: drops, into: &mesh)
                // Decision 721: its edge line lit after dark.
                let start = mesh.vertices.count
                mesh.addRibbon(along: laid, width: 0.3, offset: side * (edge + 0.35), lift: Self.platformHeight + 0.01,
                               top: Map3DPalette.platformEdge)
                mesh.makeNightLit(from: start)
            }
            addPlatformLight(laid, shifts: shifts, halves: halves)
            // Decision 321: its canopy and its station's building come
            // with the station kit (`addStations`).
            state.platforms.laidPlatforms.append(LaidPlatform(station: platform.platform.station, line: laid, offset: offset, width: width,
                                              structure: platform.structure, island: island,
                                              edge: platform.platform.edge, drops: drops, onDeck: onDeck))
        }
        // Decision 2438: the people waiting on the station landmarks' own,
        // the four-track stations' too; decision 2442: and their strips.
        addStationDeckLife(snapshot, frame: frame, suppressed: suppressed)
        // Decision 1434 (height plan, phase B7): the roads beside those
        // laid on the ground, registered (nothing drawn changes).
        let laidHere = state.platforms.laidPlatforms[firstLaid...]
        registerRoadsBesidePlatforms(laidHere)
    }

    /// Where platform `index` of `platforms` stands beside its track
    /// (`line`, its rails; `near`, the nearest other track each side,
    /// ``nearestTracks(beside:others:)``; `edge`, how far its edge
    /// stands from the rails' middle): the side (1 right, -1 left), its
    /// width (an island's half on this track's side), an island's widths
    /// along a curve, and whether it is an island with a partner across.
    func platformPlacing(_ index: Int, of platforms: [RailwaySnapshot.Platform], middles: [Map3DPoint], line: [Map3DPoint], near: [Float],
                         edge: Float, through: Set<Int> = []) -> (side: Float, width: Float, curved: [Float]?, partner: Bool) {
        let platform = platforms[index], middle = middles[index]
        let across = Map3DMesh.acrossDirections(line)[line.count / 2]
        // The other platforms of its station across the nearest
        // track either side, far enough for an island between.
        // Decision 507: two islands with the double track between
        // them, the platform beside across it too near for one.
        let candidates: [(index: Int, lateral: Float)] = platforms.indices
            .filter { $0 != index && platforms[$0].platform.station == platform.platform.station && platforms[$0].platform.edge != platform.platform.edge }
            .filter { !through.contains($0) }
            .map { (index: $0, lateral: (middles[$0] - middle).dot(across)) }
        let wide = Self.narrowestPlatform / 2 + edge
        let partner = candidates
            .filter { abs($0.lateral) < 15 && abs(abs($0.lateral) - near[$0.lateral >= 0 ? 1 : 0]) < 1 && abs($0.lateral) / 2 >= wide }
            .min { abs($0.lateral) < abs($1.lateral) }
        var side: Float = -1, width = Self.platformWidth
        // Decision 792's sequel: an island between two tracks that
        // run apart along it on a sharp curve (Zhongzhou's, 12 to
        // 17 m): half of it each side, as wide as the gap where it
        // stands.
        var curved: [Float]?
        if partner == nil, let island = Self.curvedIsland(
            beside: line, partners: candidates.map { platforms[$0.index].points.map { point($0) + Self.lifted } },
            near: near, wide: wide
        ) {
            side = island.side
            curved = island.gaps.map { $0 / 2 - edge }
            width = curved!.min()!
        } else if let partner {
            side = partner.lateral >= 0 ? 1 : -1
            width = abs(partner.lateral) / 2 - edge
        } else {
            func room(_ side: Float) -> Float { min(Self.platformWidth, near[side > 0 ? 1 : 0] - 2 * edge) }
            if room(-1) < Self.platformWidth, room(1) > room(-1) { side = 1 }
            width = room(side)
        }
        return (side, width, curved, partner != nil)
    }

    /// Decision 1060 (THSR-TAICHUNG): which of `platforms` (`middles`,
    /// each one's middle in the scene) stand beside a high-speed
    /// station's through track (``Map3DStoppingTracks``) and are not drawn.
    func throughPlatforms(of platforms: [RailwaySnapshot.Platform], middles: [Map3DPoint]) -> Set<Int> {
        let stopping = Map3DStoppingTracks(world: world)
        guard !stopping.named.isEmpty else { return [] }
        var through: Set<Int> = []
        for (index, platform) in platforms.enumerated() where stopping.fast.contains(platform.platform.station) {
            let line = platform.points.map { point($0) }
            let across = Map3DMesh.acrossDirections(line)[line.count / 2]
            let others = platforms.indices
                .filter { $0 != index && platforms[$0].platform.station == platform.platform.station }
                .map { (edge: platforms[$0].platform.edge, lateral: (middles[$0] - middles[index]).dot(across)) }
            if stopping.isThrough(station: platform.platform.station, edge: platform.platform.edge, others: others) { through.insert(index) }
        }
        return through
    }

    /// Spatial index of every edge's track polyline for local ``nearestTracks``
    /// lookups (`64 m` grid cells plus overflow for huge synthetic edges).
    struct TrackNeighbors: Sendable {
        let edges: [(edge: TrackEdgeID, points: [Map3DPoint])]
        let cells: [Map3DScene.ChunkKey: [Int]]
        let overflow: [Int]
        private static let cellSize: Float = 64

        init(_ edges: [(TrackEdgeID, [Map3DPoint])]) {
            self.edges = edges.map { (edge: $0.0, points: $0.1) }
            var buckets: [Map3DScene.ChunkKey: [Int]] = [:]
            var large: [Int] = []
            for (index, entry) in self.edges.enumerated() {
                var seen = Set<Map3DScene.ChunkKey>()
                var isLarge = false
                for (a, b) in zip(entry.points, entry.points.dropFirst()) {
                    let lowCol = Int((min(a.x, b.x) / Self.cellSize).rounded(.down))
                    let highCol = Int((max(a.x, b.x) / Self.cellSize).rounded(.down))
                    let lowRow = Int((min(a.z, b.z) / Self.cellSize).rounded(.down))
                    let highRow = Int((max(a.z, b.z) / Self.cellSize).rounded(.down))
                    if (highCol - lowCol + 1) * (highRow - lowRow + 1) > 64 {
                        isLarge = true
                        break
                    }
                    for row in lowRow...highRow {
                        for col in lowCol...highCol {
                            let key = Map3DScene.ChunkKey(column: col, row: row)
                            if seen.insert(key).inserted { buckets[key, default: []].append(index) }
                        }
                    }
                }
                if isLarge { large.append(index) }
            }
            cells = buckets
            overflow = large
        }

        func near(_ line: [Map3DPoint], excluding edge: TrackEdgeID, reach: Float = 15) -> [[Map3DPoint]] {
            guard !line.isEmpty else { return [] }
            let minX = line.map(\.x).min()! - reach, maxX = line.map(\.x).max()! + reach
            let minZ = line.map(\.z).min()! - reach, maxZ = line.map(\.z).max()! + reach
            let lowCol = Int((minX / Self.cellSize).rounded(.down))
            let highCol = Int((maxX / Self.cellSize).rounded(.down))
            let lowRow = Int((minZ / Self.cellSize).rounded(.down))
            let highRow = Int((maxZ / Self.cellSize).rounded(.down))
            var seen = Set<Int>()
            var result: [[Map3DPoint]] = []
            for index in overflow where edges[index].edge != edge && seen.insert(index).inserted {
                result.append(edges[index].points)
            }
            for row in lowRow...highRow {
                for col in lowCol...highCol {
                    for index in cells[Map3DScene.ChunkKey(column: col, row: row)] ?? []
                    where edges[index].edge != edge && seen.insert(index).inserted {
                        result.append(edges[index].points)
                    }
                }
            }
            return result
        }
    }

    struct PlatformSidesCache: Sendable {
        let platforms: [RailwaySnapshot.Platform]
        let byEdge: [TrackEdgeID: [Int]]
        let middles: [Map3DPoint]
        let neighbors: TrackNeighbors
        let guided: [TrackEdgeID: Map3DGuideway.Kind]
        let kinds: [TrackEdgeID: Map3DTrackKind]
        let fast: Set<StationID>
        let through: Set<Int>
        /// Decision 1905: ``lightRailPlatforms(of:kinds:frame:)``.
        let lightRail: Set<Int>
        let quadIndex: Map3DQuadTrackGroups.Index?
    }

    mutating func makePlatformSidesCache(_ snapshot: RailwaySnapshot) -> PlatformSidesCache {
        let platforms = snapshot.platforms.filter { $0.points.count > 1 && $0.structure != .tunnel }
        let middles = platforms.map { point($0.points[$0.points.count / 2]) }
        var byEdge: [TrackEdgeID: [Int]] = [:]
        for (index, platform) in platforms.enumerated() {
            byEdge[platform.platform.edge, default: []].append(index)
        }
        return PlatformSidesCache(
            platforms: platforms,
            byEdge: byEdge,
            middles: middles,
            neighbors: TrackNeighbors(snapshot.edges.map { ($0.edge.id, $0.geometry.points.map(point)) }),
            guided: guideways(of: snapshot).edges,
            kinds: trackKinds(of: snapshot),
            fast: world.highSpeedStations,
            through: throughPlatforms(of: platforms, middles: middles),
            lightRail: Set(lightRailPlatforms(of: platforms, kinds: trackKinds(of: snapshot), frame: RealWorldFrame(world: world)).keys),
            quadIndex: Map3DQuadTrackGroups.index(in: world, snapshot: snapshot)
        )
    }

    /// Height plan, phase 3: the platforms on `edge` that are not in a
    /// tunnel, each with its rails' line and the side of them it stands
    /// on, as ``addPlatforms(_:)`` places it, for the trench cut behind it
    /// (``Map3DTrackCover``).
    func platformSides(on edge: TrackEdgeID, using cache: PlatformSidesCache) -> [(line: [Map3DPoint], side: Float, top: Float)] {
        if let quadIndex = cache.quadIndex, let explicit = quadPlatformSides(on: edge, using: cache, quadIndex: quadIndex) {
            return explicit
        }
        guard let indices = cache.byEdge[edge] else { return [] }
        return indices.filter { !cache.through.contains($0) }.map { index in
            let platform = cache.platforms[index]
            let line = platform.points.map { point($0) + Self.lifted }
            let guideway = cache.guided[edge]
            let reach = guideway?.platformEdge ?? (cache.fast.contains(platform.platform.station) ? Self.highSpeedPlatformEdge : Self.platformEdge)
            let near = Self.nearestTracks(beside: line, others: cache.neighbors.near(line, excluding: edge))
            let placing = platformPlacing(index, of: cache.platforms, middles: cache.middles, line: line, near: near, edge: reach, through: cache.through)
            let stop = guideway == nil && Map3DTramStop.stands(
                track: cache.kinds[edge], structure: platform.structure,
                length: Map3DStreetLife.Path(line)?.length ?? .infinity, island: placing.partner || placing.curved != nil)
            // Decision 1905: a light rail's is as low.
            let low = stop || guideway == nil && cache.lightRail.contains(index) && Map3DLightRailStation.stands(
                length: Map3DStreetLife.Path(line)?.length ?? 0,
                island: placing.partner || placing.curved != nil, room: near[placing.side > 0 ? 1 : 0])
            let top = guideway?.platformTop ?? (low ? Map3DTramStop.top : Self.platformHeight)
            return (line, placing.side, top)
        }
    }

    // MARK: A platform's foot (the height plan, phase 3)

    /// How far under the lowest ground at a platform's edge its wall
    /// reaches, metres, so its foot does not show where the ground
    /// between the points read dips (as a shed's base,
    /// ``Map3DDepotFacilities/baseTuck``).
    static let platformTuck: Float = 0.3

    /// How far a wall whose top is at `top` hangs to reach
    /// ``platformTuck`` under ground at `ground`, at least `depth` (the
    /// platform's own body, down to the bed's top).
    static func platformDrop(top: Float, ground: Float, depth: Float) -> Float {
        max(depth, top - (ground - platformTuck))
    }

    /// Height plan, phase 3 (the audit of 2026-11-29: 68 stations'
    /// platforms over the ground, their body a fixed 1.5 m deep whatever
    /// lay under it, 0.5 m over level ground and up to 10 m over the foot
    /// of a bank or the low side of a slope): how far each wall of a
    /// platform on the ground hangs at each point of `line` (its top
    /// ``platformHeight`` over that), its edges `shifts` ∓ `halves`
    /// across the line: `depth`, and further down to the open ground
    /// (``openGround(x:z:)``, the shared height layer's) under that edge,
    /// there and halfway to the points before and after, where that is
    /// lower: a retaining wall.
    mutating func platformDrops(along line: [Map3DPoint], shifts: [Float], halves: [Float], depth: Float) -> (left: [Float], right: [Float]) {
        let across = Map3DMesh.acrossDirections(line)
        func edge(_ sign: Float) -> [Float] {
            let points = line.indices.map { line[$0] + across[$0] * (shifts[$0] + sign * halves[$0]) }
            return points.indices.map { index in
                var ground = openGround(x: points[index].x, z: points[index].z)
                for other in [index - 1, index + 1] where points.indices.contains(other) {
                    let between = (points[index] + points[other]) * 0.5
                    ground = min(ground, openGround(x: between.x, z: between.z))
                }
                return Self.platformDrop(top: line[index].y + Self.platformHeight, ground: ground, depth: depth)
            }
        }
        return (edge(-1), edge(1))
    }

    /// Phase 3: a platform's two ends closed, from its top down as far
    /// as its walls hang there (`drops`, or `depth` without): before, a
    /// platform was open at both ends, which a wall some metres high
    /// would show.
    static func addPlatformEnds(along line: [Map3DPoint], shifts: [Float], halves: [Float], depth: Float,
                                drops: (left: [Float], right: [Float])?, color: UInt32 = Map3DPalette.platform, paint: Map3DPaint? = Self.concrete,
                                into mesh: inout Map3DMesh) {
        guard line.count > 1 else { return }
        let across = Map3DMesh.acrossDirections(line)
        let color = Map3DColor.shaded(color, 0.78)
        for (index, start) in [(0, true), (line.count - 1, false)] {
            let top = line[index] + Map3DPoint(0, platformHeight, 0)
            let left = top + across[index] * (shifts[index] - halves[index]), right = top + across[index] * (shifts[index] + halves[index])
            let leftFoot = left + Map3DPoint(0, -(drops?.left[index] ?? depth), 0), rightFoot = right + Map3DPoint(0, -(drops?.right[index] ?? depth), 0)
            // Counter-clockwise seen from outside, looking along the
            // line at its start and back along it at its end.
            if start {
                mesh.addQuad(leftFoot, rightFoot, right, left, color: color, paint: paint)
            } else {
                mesh.addQuad(rightFoot, leftFoot, left, right, color: color, paint: paint)
            }
        }
    }

    /// Phase 3: under a platform on a viaduct or a bridge, the deck
    /// widened out to the platform's outer edge, as deep as the
    /// viaduct's own slab (`look`), so the platform rests on the viaduct
    /// rather than hanging beside a deck 2.2 to 4.25 m wide each way;
    /// close up, a cross beam under it from the girder every
    /// ``platformBeamEvery`` metres. `line` is the platform's (its
    /// rails'), `side` the side of the track it is on.
    mutating func addPlatformDeck(under line: [Map3DPoint], shifts: [Float], halves: [Float], side: Float,
                                  look: Map3DViaduct.Look, concrete: UInt32 = Map3DPalette.concrete, at middle: Map3DPoint) {
        guard line.count > 1 else { return }
        let deck = look.deckWidth / 2 - 0.05
        // From the deck's edge (or the platform's inner edge, where that
        // is further out) to the platform's outer edge.
        let inner = line.indices.map { max(deck, abs(shifts[$0]) - halves[$0]) }, outer = line.indices.map { abs(shifts[$0]) + halves[$0] }
        guard zip(inner, outer).contains(where: { $1 - $0 > 0.1 }) else { return }
        // Only the points its two edges turn at: a straight platform's
        // slab is one piece, not one every 2 m.
        let kept = Self.turns(of: line, inner: inner.map { side * $0 }, outer: outer.map { side * $0 })
        let widths = kept.map { max(0.02, outer[$0] - inner[$0]) }, offsets = kept.map { side * (inner[$0] + outer[$0]) / 2 }
        let lift = -Self.bedDrop
        mesh(at: middle) { mesh in
            mesh.addRibbon(along: kept.map { line[$0] }, width: 0, lift: lift, depth: look.slabDepth, top: concrete, side: concrete,
                           topPaint: Self.concrete, sidePaint: Self.concrete, widths: widths, offsets: offsets)
        }
        guard let path = Map3DStreetLife.Path(line) else { return }
        let saved = target
        target = .near
        defer { target = saved }
        let count = max(1, Int((path.length / Self.platformBeamEvery).rounded()))
        let reach = outer.max()!, from = look.girderWidth / 2
        guard reach - from > 0.3 else { return }
        mesh(at: middle) { mesh in
            for number in 0..<count {
                let at = path.at(path.length * (Float(number) + 0.5) / Float(count))
                let base = at.point + at.right * (side * (from + reach) / 2) + Map3DPoint(0, lift - look.slabDepth - Self.platformBeamDepth, 0)
                mesh.addBox(base: base, forward: at.along, length: Self.platformBeamWidth, width: reach - from, height: Self.platformBeamDepth,
                            top: concrete, side: concrete, capped: false)
            }
        }
    }

    /// The points of `line` a strip between `inner` and `outer` across
    /// it (metres to its right) turns at: its two ends, and each point
    /// before either edge would leave the straight line between the
    /// points kept by more than `tolerance`, level or in height.
    static func turns(of line: [Map3DPoint], inner: [Float], outer: [Float], tolerance: Float = 0.03) -> [Int] {
        guard line.count > 2 else { return Array(line.indices) }
        let across = Map3DMesh.acrossDirections(line)
        let edges = [inner, outer].map { reach in line.indices.map { line[$0] + across[$0] * reach[$0] } }
        func straight(_ from: Int, _ to: Int) -> Bool {
            edges.allSatisfy { edge in
                let chord = edge[to] - edge[from], squared = chord.dot(chord)
                return (from + 1..<to).allSatisfy { index in
                    let offset = edge[index] - edge[from]
                    let share = squared > 0 ? min(max(offset.dot(chord) / squared, 0), 1) : 0
                    return (offset - chord * share).length <= tolerance
                }
            }
        }
        var kept = [0]
        for index in 1..<line.count - 1 where !straight(kept[kept.count - 1], index + 1) { kept.append(index) }
        return kept + [line.count - 1]
    }

    /// The cross beams under a raised platform's deck: how far apart
    /// along it, how wide along it and how deep, metres.
    static let platformBeamEvery: Float = 10
    static let platformBeamWidth: Float = 0.8
    static let platformBeamDepth: Float = 0.7

    /// Decision 792's sequel: the side (1 right, -1 left) of `line` on
    /// which one of `partners` (the other platforms' tracks of its
    /// station) runs alongside it 2 × `narrowest` to 18 m away all the
    /// way, with no other track between (`near`, as
    /// ``nearestTracks(beside:others:)`` gives it), and how far away
    /// it runs at each point of `line`; the nearest such, `nil` where
    /// none does. For the islands ``addPlatforms(_:)``'s middle-to-
    /// middle test misses: tracks running apart on a sharp curve.
    static func curvedIsland(beside line: [Map3DPoint], partners: [[Map3DPoint]], near: [Float], wide: Float)
        -> (side: Float, gaps: [Float])? {
        let across = Map3DMesh.acrossDirections(line)
        var best: (side: Float, gaps: [Float])?
        for other in partners where other.count > 1 {
            // How far across `line` the other runs at each point, where
            // it runs beside that point (not past either of its ends).
            let laterals: [Float?] = line.indices.map { index in
                var closest: (point: Map3DPoint, distance: Float, end: Bool)?
                for (k, (a, b)) in zip(other, other.dropFirst()).enumerated() {
                    let ab = b - a, length = ab.dot(ab)
                    let t = length > 0 ? min(1, max(0, (line[index] - a).dot(ab) / length)) : 0
                    let at = a + ab * t, distance = (at - line[index]).length
                    let end = (k == 0 && t == 0) || (k == other.count - 2 && t == 1)
                    if closest == nil || distance < closest!.distance { closest = (at, distance, end) }
                }
                guard let closest else { return nil }
                let offset = closest.point - line[index], lateral = across[index].dot(offset)
                // Past its end: much further than straight across.
                guard !closest.end || closest.distance - abs(lateral) < 0.5, abs(offset.y) < 3 else { return nil }
                return lateral
            }
            let found = laterals.compactMap { $0 }
            guard found.count * 2 >= line.count, let first = found.first else { continue }
            let side: Float = first >= 0 ? 1 : -1
            let gaps = found.map { $0 * side }
            guard let low = gaps.min(), let high = gaps.max(), low < 15, low / 2 >= wide, high <= 18,
                  near[side > 0 ? 1 : 0] > low - 1 else { continue }
            // Where it does not run beside a point, the gap at the
            // nearest point it does.
            var filled: [Float] = []
            for index in line.indices {
                if let lateral = laterals[index] { filled.append(lateral * side); continue }
                let nearest = line.indices.filter { laterals[$0] != nil }.min { abs($0 - index) < abs($1 - index) }!
                filled.append(laterals[nearest]! * side)
            }
            if best == nil || low < best!.gaps.min()! { best = (side, filled) }
        }
        return best
    }

    /// How far over a platform's top its lamps' light lies, metres: over
    /// the slab and its edge line (``addPlatforms(_:frame:)``, 0.01).
    static let platformLightLift: Float = 0.03

    /// Decision 721: a platform's lamps after dark, one every
    /// ``Map3DNight/platformPool``'s `every` metres along it (drawn with
    /// the street lights' pools).
    ///
    /// Decision 2419: their light lies on the platform itself, `lift` over
    /// `line`, from edge to edge (`halves` each side of `shifts` across
    /// it, as its slab), not on the ground under it: beside a viaduct's
    /// platform it lit the street 10 m down. One band a platform, bright
    /// under each lamp and fading to its reach.
    mutating func addPlatformLight(_ line: [Map3DPoint], shifts: [Float], halves: [Float], lift: Float = Self.platformHeight) {
        let rows = Self.platformLightRows(line, shifts: shifts, halves: halves, lift: lift + Self.platformLightLift)
        guard rows.count > 1 else { return }
        let middle = rows[rows.count / 2]
        shadow(at: key(of: (middle.left + middle.right) * 0.5), size: 4 * Map3DNight.platformPool.radius) {
            $0.addLightBand(rows, colour: Map3DProp.lampLight)
        }
    }

    /// Decision 2419: the band ``addPlatformLight(_:shifts:halves:lift:)``
    /// lays: across the platform at its two ends, wherever its edges turn,
    /// under each lamp and halfway between two.
    static func platformLightRows(_ line: [Map3DPoint], shifts: [Float], halves: [Float], lift: Float) -> [Map3DMesh.LightRow] {
        guard line.count > 1, shifts.count == line.count, halves.count == line.count else { return [] }
        let pool = Map3DNight.platformPool, across = Map3DMesh.acrossDirections(line), up = Map3DPoint(0, lift, 0)
        var along: [Float] = [0]
        for (a, b) in zip(line, line.dropFirst()) { along.append(along[along.count - 1] + (b - a).length) }
        let length = along[along.count - 1]
        guard length > 0 else { return [] }
        let count = max(1, Int((length / pool.every).rounded())), step = length / Float(count)
        let lamps = (0..<count).map { (Float($0) + 0.5) * step }
        let inner = line.indices.map { shifts[$0] - halves[$0] }, outer = line.indices.map { shifts[$0] + halves[$0] }
        let stops = (turns(of: line, inner: inner, outer: outer, tolerance: 0.01).map { along[$0] } + lamps + (1..<count).map { Float($0) * step }).sorted()
        var rows: [Map3DMesh.LightRow] = [], last = -Float.infinity, piece = 0
        for at in stops where at - last > 0.01 {
            last = at
            while piece < line.count - 2, along[piece + 1] < at { piece += 1 }
            let span = along[piece + 1] - along[piece], share = span > 0 ? min(max((at - along[piece]) / span, 0), 1) : 0
            func edge(_ reach: [Float]) -> Map3DPoint {
                let from = line[piece] + across[piece] * reach[piece], to = line[piece + 1] + across[piece + 1] * reach[piece + 1]
                return from + (to - from) * share + up
            }
            let near = lamps.map { abs($0 - at) }.min()!
            rows.append(.init(left: edge(inner), right: edge(outer), strength: pool.strength * max(0, 1 - near / pool.radius)))
        }
        return rows
    }

    /// Decision 392: how far beside `line` the nearest of `others`'
    /// middles runs within 15 m (beyond 1.5 m), on its left (across
    /// it, negative) and its right, alongside it and at its level;
    /// `.infinity` where none does.
    static func nearestTracks(beside line: [Map3DPoint], others: [[Map3DPoint]]) -> [Float] {
        let reach: Float = 15, step: Float = 2
        let across = Map3DMesh.acrossDirections(line)
        let minX = line.map(\.x).min()! - reach, maxX = line.map(\.x).max()! + reach
        let minZ = line.map(\.z).min()! - reach, maxZ = line.map(\.z).max()! + reach
        var nearest: [Float] = [.infinity, .infinity]
        func consider(_ point: Map3DPoint) {
            guard point.x > minX, point.x < maxX, point.z > minZ, point.z < maxZ,
                  let index = line.indices.min(by: { (line[$0] - point).length < (line[$1] - point).length })
            else { return }
            let offset = point - line[index], forward = Map3DPoint(across[index].z, 0, -across[index].x)
            let beyond = forward.dot(offset)
            guard abs(offset.y) < 3, !(index == 0 && beyond < -1), !(index == line.count - 1 && beyond > 1) else { return }
            let lateral = across[index].dot(offset)
            // Closer than any other track could be: the platform's own,
            // past a node.
            guard abs(lateral) < reach, abs(lateral) > 1.5 else { return }
            let side = lateral >= 0 ? 1 : 0
            nearest[side] = min(nearest[side], abs(lateral))
        }
        for points in others {
            for (a, b) in zip(points, points.dropFirst()) {
                guard max(a.x, b.x) > minX, min(a.x, b.x) < maxX, max(a.z, b.z) > minZ, min(a.z, b.z) < maxZ else { continue }
                let pieces = max(1, Int(((b - a).length / step).rounded(.up)))
                for piece in 0...pieces { consider(a + (b - a) * (Float(piece) / Float(pieces))) }
            }
        }
        return nearest
    }

    /// The middle `share` of `line`, by length.
    static func middle(of line: [Map3DPoint], share: Float) -> [Map3DPoint] {
        guard let path = Map3DStreetLife.Path(line) else { return line }
        let from = path.length * (1 - share) / 2, to = path.length - from
        var points = [path.at(from).point]
        for (point, distance) in zip(path.points, path.distances) where distance > from && distance < to { points.append(point) }
        points.append(path.at(to).point)
        return points
    }
}

extension Map3DStationLandmark.PlatformSuppression {
    func suppresses(_ structure: TrackStructure) -> Bool {
        switch self {
        case .none: false
        case .elevated: structure == .elevated || structure == .bridge
        case .all: structure != .tunnel
        }
    }
}

/// Decision 1060 (THSR-TAICHUNG, 2026-11-30): the tracks the trains are
/// sent to at each high-speed station (those a line's route preference
/// names, its alternates too), which tells its through tracks: a track
/// none names with one named on either side of it (the Taiwan High Speed
/// Rail's two main tracks between the loops its stopping trains take,
/// decision 993). The real stations have no platform there, and the map
/// draws none: before, a strip 2.5 m wide stood between each loop and
/// the through track beside it, on the wrong side of the stopping train,
/// and under the ground (Taoyuan, Taipei) an island was laid from each
/// track to the one two across, over the track between (the author,
/// 2026-11-30: the trains seemed to hit Taoyuan's platform).
struct Map3DStoppingTracks: Hashable, Sendable {
    struct Track: Hashable, Sendable {
        let station: StationID
        let edge: TrackEdgeID
    }

    var fast: Set<StationID> = []
    var named: Set<Track> = []

    /// None.
    init() {}

    init(world: GameWorld) {
        fast = world.highSpeedStations
        guard !fast.isEmpty else { return }
        for line in world.lines {
            for route in line.routePreferences + line.patterns.flatMap(\.routePreferences) {
                for platform in [route.platform] + route.alternates where fast.contains(platform.station) {
                    named.insert(Track(station: platform.station, edge: platform.edge))
                }
            }
        }
    }

    /// Whether the track `edge` at `station` is a through track: none
    /// names it, and of the station's other platforms' tracks (`others`,
    /// each how far across it, positive on its right) one named lies on
    /// either side.
    func isThrough(station: StationID, edge: TrackEdgeID, others: [(edge: TrackEdgeID, lateral: Float)]) -> Bool {
        guard fast.contains(station), !named.contains(Track(station: station, edge: edge)) else { return false }
        let stopping = others.filter { named.contains(Track(station: station, edge: $0.edge)) }
        return stopping.contains { $0.lateral > 0 } && stopping.contains { $0.lateral < 0 }
    }
}
