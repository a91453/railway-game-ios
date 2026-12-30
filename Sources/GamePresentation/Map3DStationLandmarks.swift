import GameCore

/// Decision 1020: the station landmarks (``Map3DStationLandmark``):
/// Hakata's, Kumamoto's and Duoliang's buildings, which the track runs
/// through rather than round. One rule for all of them (the owner,
/// 2026-11-27: 「車站的規則要統一」):
///
/// 1. It stands whether or not its line is bought, its own rails
///    (``Map3DStationLandmark/railHeight``) on the drawn rails under it,
///    moved across the track a few metres at most where that keeps more
///    of it out of the room the trains and the platforms' people need
///    (``stationRoom(_:within:above:)``). What of it is still in that
///    room is cut away, when that is no more than ``stationCutShare`` of
///    it; when more is, it is not drawn, and `Map3DStationLandmarksTests`
///    turns red, rather than it going quietly.
/// 2. A station of the game whose platforms' middle it stands over draws
///    no building, entrances or canopies of its own; its platforms stay.
/// 3. With no line bought it is scenery, as any landmark.
///
/// Whether it stands and where is asked of the whole network, so every
/// block of chunks built apart (decision 358) agrees, as decision 625's
/// studies are.
extension Map3DScene.Builder {
    /// Either side of a track's middle: a car's half width (the Shinkansen's
    /// 3.38 m, the widest the game runs), and a little more. Narrower than
    /// ``Map3DTrainRoom/trackHalf``, which keeps an overhead line's mast
    /// clear too: a station's building stands clear of the cars; its
    /// platforms keep the masts.
    static let stationCarHalf: Float = 1.9
    /// Over a platform: people under the building's roof (the game's
    /// canopy is left out where a station landmark stands), from the
    /// rails' height.
    static let stationPlatformAbove: Float = 5
    /// How much of a model (its triangles' area) may be cut away where it
    /// is in the room: a column or a strip of wall where the game lays
    /// its platforms a few metres from the real ones (Hakata's 0.2 % on one
    /// line, rising across multiple acquired Shinkansen and conventional
    /// lines; Kumamoto's 2 %); more is a model built round other track.
    static let stationCutShare: Float = 0.15
    /// How far either way across the track under it a model may be moved
    /// (metres, in steps of ``stationShiftStep``): the drawn line a few
    /// metres from the real one (Duoliang's 3.6 m).
    static let stationShift: Float = 6
    static let stationShiftStep: Float = 0.5
    /// Decision 1284: the least share of its own rails' height
    /// (``Map3DStationLandmark/railHeight``) over its ground the drawn
    /// rails under a station landmark must have for it to stand on them;
    /// lower ones are another storey's.
    static let stationRailsShare: Float = 0.5
    /// Decision 2234: how far apart, metres, the middles of two tracks side
    /// by side may be for the ground between them to be no platform's: the
    /// Shinkansen's 5 m, and a little more.
    static let tracksTogether: Float = 6

    /// Where a station landmark stands: its middle on its ground, its
    /// ground, its rails and the drawn ones over that, the room it is cut
    /// clear of, how much of its near model is cut away (square metres
    /// and its share) and the ground its far model covers.
    struct StationLandmarkPlace {
        let centre: Map3DPoint
        let ground: Float
        let plinths: [(ring: [LandmarkMesh.P2], top: Float, bottom: Float, colour: UInt32)]
        let rails: (model: Float, drawn: Float)?
        /// Decision 1284: how high over its foot it keeps its own heights
        /// while its rails are put on the drawn ones
        /// (``Map3DStationLandmark/keepsBelow``).
        var keeps: Float = 0
        let room: Map3DTrainRoom
        let intrusion: Float
        let share: Float
        let plan: LandmarkPlan
        /// Decision 2290: how low over its foot the drawn rails may be
        /// (``Map3DStationLandmark/minRailHeight``).
        var lowest: Float = 0
        /// Decision 2308: the part of it that goes with another station's
        /// floor, where in the scene the seam between them is and
        /// (decision 2312) how high the other's roof over it is; `nil`
        /// with no such part, or with the other station not standing.
        var joined: (part: Map3DStationLandmark.Connection, at: Map3DPoint, roof: Float?)?
        /// Decision 2442: ``Map3DStationLandmark/hasSheetPlatforms``.
        var hasSheets = false
        var stands: Bool { share <= Map3DScene.Builder.stationCutShare && (rails?.drawn ?? .infinity) >= lowest }

        /// Decision 2222: whether it stands for a station with the middle
        /// of a platform at `point`: over it, or no further than `reach`
        /// metres beside it (``Map3DStationLandmark/platformReach``).
        func standsFor(_ point: Map3DPoint, reach: Float) -> Bool {
            if plan.covers(point) { return true }
            guard reach > 0 else { return false }
            let steps = Int((reach / LandmarkPlan.cell).rounded(.up)), step = reach / Float(steps)
            for east in -steps...steps {
                for south in -steps...steps where east * east + south * south <= steps * steps {
                    if plan.holds(point + Map3DPoint(Float(east) * step, 0, Float(south) * step)) { return true }
                }
            }
            return false
        }

        /// `model` stood here: its rails on the drawn ones, what is in the
        /// room cut away.
        func mesh(_ model: LandmarkMesh) -> Map3DMesh {
            room.carved(stood(model))
        }

        /// `model` stood here, not cut: what is under its rails stretched
        /// (or, decision 1284, squeezed) onto the drawn ones from
        /// ``keeps`` up, what is over them raised (or lowered) as much.
        func stood(_ model: LandmarkMesh) -> Map3DMesh {
            var model = model
            for plinth in plinths {
                model.addPlinth(plinth.ring, top: plinth.top, bottom: plinth.bottom, colour: plinth.colour)
            }
            let mesh = model.placed(origin: centre, ground: ground, rotation: 0)
            var vertices = mesh.vertices
            if let rails, rails.drawn != rails.model {
                let keeps = min(keeps, rails.model / 2)
                for i in vertices.indices where vertices[i].y - ground > keeps {
                    vertices[i].y = height(of: vertices[i].y - ground)
                }
            }
            // Decision 2308: the way across, as it was built, to the other
            // station's floor.
            if let (part, at, roof) = joined {
                let move = Map3DPoint(at.x - centre.x - part.seam.x, at.y - part.seam.z, at.z - centre.z + part.seam.y)
                for (i, vertex) in model.vertices.enumerated() where vertex.z <= part.top && part.holds(x: vertex.x, y: vertex.y) {
                    let share = part.eased(x: vertex.x, y: vertex.y)
                    vertices[i].x += move.x * share
                    vertices[i].z += move.z * share
                    guard vertex.z > part.above else { continue }
                    if let own = part.roof?.seam, let roof {
                        // Decision 2312: from floor to roof as at the other's.
                        vertices[i].y = at.y + (vertex.z - part.seam.z) * (roof - at.y) / (own - part.seam.z)
                    } else {
                        // Decision 2446: or as much of the way up or down as across.
                        let floor = vertex.z + move.y
                        vertices[i].y = part.climbs ? vertices[i].y + (floor - vertices[i].y) * share : floor
                    }
                }
            }
            let stood = Map3DMesh(vertices: vertices, indices: mesh.indices)
            return hasSheets ? Self.withoutUndersides(stood) : stood
        }

        /// Decision 2442: `mesh` without the level faces looking down that lie
        /// wholly on faces looking up at the same height.
        static func withoutUndersides(_ mesh: Map3DMesh) -> Map3DMesh {
            func level(_ height: Float) -> Int { Int((height * 100).rounded()) }
            func corners(_ at: Int) -> [Map3DVertex] { (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] } }
            let triangles = stride(from: 0, to: mesh.indices.count - 2, by: 3)
            var tops: [Int: [Map3DDeckSurfaces.Face]] = [:]
            for at in triangles {
                let c = corners(at)
                guard c[0].ny > 0.99 else { continue }
                tops[level(c[0].y), default: []].append(.init(a: c[0].position, b: c[1].position, c: c[2].position, colour: c[0].color))
            }
            var indices: [UInt32] = []
            for at in triangles {
                let c = corners(at)
                if c[0].ny < -0.99 {
                    let near = (-1...1).flatMap { tops[level(c[0].y) + $0] ?? [] }
                    let middle = (c[0].position + c[1].position + c[2].position) * (1 / Float(3))
                    let places = [middle] + c.map { $0.position + (middle - $0.position) * 0.02 }
                    if places.allSatisfy({ p in near.contains { $0.height(x: p.x, z: p.z).map { abs($0 - p.y) < 0.003 } ?? false } }) { continue }
                }
                indices += mesh.indices[at..<(at + 3)]
            }
            return Map3DMesh(vertices: mesh.vertices, indices: indices)
        }

        /// How high in the scene what is `up` over the model's foot stands:
        /// its rails on the drawn ones.
        func height(of up: Float) -> Float {
            guard let rails, up > min(keeps, rails.model / 2) else { return ground + up }
            let keeps = min(keeps, rails.model / 2), scale = (rails.drawn - keeps) / (rails.model - keeps)
            return ground + (up < rails.model ? keeps + (up - keeps) * scale : up + rails.drawn - rails.model)
        }
    }

    /// The room `snapshot`'s track (the player's, not in a tunnel) and the
    /// real lines' track drawn need within `box` on the ground: a car's
    /// width (``stationCarHalf``) up to ``Map3DTrainRoom/trackAbove`` over
    /// the rails; and over each platform beside its track, people's
    /// (``stationPlatformAbove``). Under the rails only their own 30 cm: a
    /// viaduct's deck may run through a station's floor under its
    /// platforms.
    /// Decision 1272: without `guideways`, a guideway's track and its
    /// platforms are left out (a landmark built round the guideway,
    /// ``Map3DStationLandmark/guideway``).
    /// Decision 1902: without `platforms`, the people's room over them is
    /// left out (``Map3DStationLandmark/ownsPlatforms``).
    /// Decision 2234: with `between`, the room between two tracks side by
    /// side is taken too (``Map3DStationLandmark/clearsBetweenTracks``).
    /// Decision 2442: without `raised`, only the raised platforms' is left out
    /// (``Map3DStationLandmark/clearsGroundPlatforms``).
    func stationRoom(_ snapshot: RailwaySnapshot?, within box: (min: Map3DPoint, max: Map3DPoint),
                     above: Float = Map3DTrainRoom.trackAbove, guideways: Bool = true, platforms: Bool = true,
                     raised: Bool = true, between: Bool = false) -> Map3DTrainRoom {
        var room = Map3DTrainRoom(), tracks: [[Map3DPoint]] = []
        func reaches(_ a: Map3DPoint, _ b: Map3DPoint) -> Bool {
            max(a.x, b.x) > box.min.x - 20 && min(a.x, b.x) < box.max.x + 20 && max(a.z, b.z) > box.min.z - 20 && min(a.z, b.z) < box.max.z + 20
        }
        func runs(_ line: [Map3DPoint]) -> [[Map3DPoint]] {
            var runs: [[Map3DPoint]] = [], run: [Map3DPoint] = []
            for (a, b) in zip(line, line.dropFirst()) {
                if reaches(a, b) {
                    if run.isEmpty { run.append(a) }
                    run.append(b)
                } else if !run.isEmpty {
                    runs.append(run); run = []
                }
            }
            if run.count > 1 { runs.append(run) }
            return runs
        }
        if let snapshot {
            let past = (Double(20) + 1) * Self.metre
            let near = WorldRegion(minX: originX + Double(box.min.x) * Self.metre, minY: originY + Double(box.min.z) * Self.metre,
                                   maxX: originX + Double(box.max.x) * Self.metre, maxY: originY + Double(box.max.z) * Self.metre)
            var guided: Set<TrackEdgeID> = []
            for (alignment, spans) in zip(snapshot.edges, shared.samples(of: snapshot).edges) {
                let guideway = alignment.edge.system.isGuideway
                if guideway { guided.insert(alignment.edge.id) }
                if guideway && !guideways { continue }
                for span in spans where span.end > span.start && span.kind != .tunnel && span.reaches(near, by: past) {
                    for run in runs(span.line.map { point($0) + Self.lifted }) {
                        room.add(line: run, half: Self.stationCarHalf, above: above, ground: 0, below: 0.3, guideway: guideway)
                        if between { tracks.append(run) }
                    }
                }
            }
            let island = Float(PlatformTrackLayout.island.spacing) / Float(WorldCoordinate.unitsPerMetre) / 2
            let platformHalf = max(Self.highSpeedPlatformEdge + Self.platformWidth, island)
            for platform in snapshot.platforms where platforms && platform.structure != .tunnel && platform.points.count > 1
                && (raised || !Map3DStationLandmark.PlatformSuppression.elevated.suppresses(platform.structure))
                && (guideways || !guided.contains(platform.platform.edge)) {
                for run in runs(platform.points.map { point($0) + Self.lifted }) {
                    room.add(line: run, half: platformHalf, above: Self.stationPlatformAbove, ground: 0, below: 0.3)
                }
            }
            // Decision 1352: include explicit quad-track island envelopes (including
            // closed faces without a GameCore TrackPlatform) in station room clearance.
            if platforms, var quadIndex = Map3DQuadTrackGroups.index(in: world, snapshot: snapshot) {
                if !raised {
                    let ground = quadIndex.islands.filter { !Map3DStationLandmark.PlatformSuppression.elevated.suppresses($0.structure) }
                    quadIndex = .init(groups: [Map3DQuadTrackGroup(id: "", tracks: [], auxiliaryEdges: [], islands: ground)])
                }
                addQuadStationRoomClearance(snapshot, quadIndex: quadIndex, within: box, into: &room)
            }
        }
        for line in state.realTrains.realTrackLines {
            for run in runs(line) {
                room.add(line: run, half: Self.stationCarHalf, above: above, ground: 0, below: 0.3)
                if between { tracks.append(run) }
            }
        }
        for (index, track) in tracks.enumerated() {
            for other in tracks.dropFirst(index + 1) {
                var middles: [Map3DPoint] = [], gap: Float = 0
                for point in track {
                    guard let found = Self.beside(point, on: other) else { continue }
                    middles.append((point + found) * 0.5)
                    gap = max(gap, (found - point).length)
                }
                guard middles.count > 1, gap > 2 * Self.stationCarHalf else { continue }
                room.add(line: middles, half: gap / 2 - Self.stationCarHalf, above: above, ground: 0, below: 0.3)
            }
        }
        return room
    }

    /// Decision 2234: the point of `line` straight across from `point` on
    /// the ground, no further than ``tracksTogether`` and on its level;
    /// `nil` where the line does not pass beside it.
    static func beside(_ point: Map3DPoint, on line: [Map3DPoint]) -> Map3DPoint? {
        var best: (distance: Float, point: Map3DPoint)?
        for (a, b) in zip(line, line.dropFirst()) {
            let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), ap = Map3DPoint(point.x - a.x, 0, point.z - a.z)
            let share = ab.dot(ap) / max(ab.dot(ab), 1e-6), distance = (ap - ab * share).length
            guard share >= 0, share <= 1, distance <= tracksTogether, distance < best?.distance ?? .greatestFiniteMagnitude else { continue }
            let q = a + (b - a) * share
            guard abs(q.y - point.y) < 1 else { continue }
            best = (distance, q)
        }
        return best?.point
    }

    /// Decision 1272: the drawn lines of `snapshot`'s guideways
    /// (``TrackSystem/isGuideway``, not in a tunnel) within `box`.
    func guidewayLines(_ snapshot: RailwaySnapshot, within box: (min: Map3DPoint, max: Map3DPoint)) -> [[Map3DPoint]] {
        let near = WorldRegion(minX: originX + Double(box.min.x) * Self.metre, minY: originY + Double(box.min.z) * Self.metre,
                               maxX: originX + Double(box.max.x) * Self.metre, maxY: originY + Double(box.max.z) * Self.metre)
        var lines: [[Map3DPoint]] = []
        for (alignment, spans) in zip(snapshot.edges, shared.samples(of: snapshot).edges) where alignment.edge.system.isGuideway {
            for span in spans where span.end > span.start && span.kind != .tunnel && span.reaches(near, by: Self.metre) {
                lines.append(span.line.map { point($0) + Self.lifted })
            }
        }
        return lines
    }

    /// Decision 1272: where the guideway `beam` of a landmark standing at
    /// `centre` comes nearest a line of `lines` running its way (within
    /// 15°) no further than ``guidewayReach`` across it: how far across
    /// (along the beam's right-hand normal) and the line's drawn height
    /// there; `nil` where none does.
    static func guideway(_ beam: Map3DStationLandmark.Guideway, at centre: Map3DPoint, lines: [[Map3DPoint]]) -> (across: Float, height: Float)? {
        let p = Map3DPoint(centre.x + beam.x, 0, centre.z + beam.z)
        let normal = Map3DPoint(-beam.way.z, 0, beam.way.x)
        var best: (distance: Float, across: Float, height: Float)?
        for line in lines {
            for (a, b) in zip(line, line.dropFirst()) {
                let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z)
                guard let along = ab.normalized, abs(along.x * beam.way.x + along.z * beam.way.z) > 0.9659258 /* cos 15° */ else { continue }
                let ap = Map3DPoint(p.x - a.x, 0, p.z - a.z)
                let share = min(max(ab.dot(ap) / max(ab.dot(ab), 1e-6), 0), 1)
                let q = Map3DPoint(a.x + ab.x * share, 0, a.z + ab.z * share)
                let distance = (Map3DPoint(p.x - q.x, 0, p.z - q.z)).length
                guard distance <= guidewayReach, distance < best?.distance ?? .greatestFiniteMagnitude else { continue }
                best = (distance, (q - p).dot(normal), a.y + (b.y - a.y) * share)
            }
        }
        return best.map { ($0.across, $0.height) }
    }

    /// Decision 1272: how far across its beam a landmark built round a
    /// guideway is moved onto the game's: the game draws a real line's
    /// track where its map's projection puts it, a metre or so off a
    /// model a hundred metres from its origin (Kokura's beams, 1.0 m).
    static let guidewayReach: Float = 4

    /// Where `landmark` (a station landmark) stands and whether it does:
    /// on the lowest ground under it, its rails
    /// (``Map3DStationLandmark/railHeight``) on those of the track drawn
    /// nearest its middle, moved across that track as far as
    /// ``stationShift`` where that leaves less of it in the room.
    mutating func stationLandmarkPlace(_ landmark: Map3DLandmarkRegistration, snapshot: RailwaySnapshot?,
                                       frame: RealWorldFrame) -> StationLandmarkPlace {
        if let held = state.landmarks.stationPlaces[landmark.id] { return held }
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        var real = point(x: place.x, y: place.y, height: 0)
        let near = landmark.model(full: true), far = landmark.model(full: false)
        let half = Map3DHongKongLandmark.body(of: near)
        // Decision 2179: its footprint's middle from its origin.
        let middle = landmark.station.map { Map3DPoint($0.middle.x, 0, -$0.middle.y) } ?? .zero
        let body = LandmarkMesh.corners(half, origin: real + middle, rotation: 0)
        let reach = landmark.station?.maxShift.map { max(0, min(Self.stationShift, $0)) } ?? Self.stationShift
        let box = (min: Map3DPoint(body.map(\.x).min()! - reach, 0, body.map(\.z).min()! - reach),
                   max: Map3DPoint(body.map(\.x).max()! + reach, 0, body.map(\.z).max()! + reach))
        let beam = landmark.station?.guideway
        let owned = landmark.station?.ownsPlatforms == true
        let room = stationRoom(snapshot, within: box, guideways: beam == nil,
                               platforms: !owned || landmark.station?.clearsGroundPlatforms == true, raised: !owned,
                               between: landmark.station?.clearsBetweenTracks == true)
        // Decision 2308: the other station's floor its way across comes out on.
        let joined = connected(landmark, snapshot: snapshot, frame: frame)
        // Decision 1272: across onto the game's guideway where it runs
        // along the model's beam, and that guideway's height there.
        let guidewayLines = beam != nil ? snapshot.map { guidewayLines($0, within: box) } ?? [] : []
        var snappedGuideway = false
        if let beam, let found = Self.guideway(beam, at: real, lines: guidewayLines) {
            real = real + Map3DPoint(-beam.way.z, 0, beam.way.x) * found.across
            snappedGuideway = true
        }
        func placed(at centre: Map3DPoint) -> StationLandmarkPlace {
            let corners = LandmarkMesh.corners(half, origin: centre + middle, rotation: 0)
            var found = landmark.sink > 0 ? drawnGround(x: centre.x, z: centre.z) : corners.map { drawnGround(x: $0.x, z: $0.z) }.min() ?? 0
            var plinths: [(ring: [LandmarkMesh.P2], top: Float, bottom: Float, colour: UInt32)] = []
            if let colour = landmark.plinth, landmark.sink == 0, let foot = near.footConnectedParts() {
                let heights = foot.rings.flatMap { LandmarkMesh.plinthSamples($0, step: 2) }.map {
                    drawnGround(x: centre.x + $0.x, z: centre.z - $0.y)
                }
                if let high = heights.max(), let low = heights.min() {
                    found = high
                    plinths = foot.rings.map {
                        ($0, foot.z, foot.z - (high - low) - LandmarkMesh.plinthTuck, colour)
                    }
                }
            }
            var ground = max(found, landmark.baseHeight) - landmark.sink
            var rails: (model: Float, drawn: Float)?
            // Decision 1284: rails under half its own height over its
            // ground are a lower storey's (JR's on the ground under Kyoto's
            // Shinkansen), not the ones it was built round, and leave it on
            // the ground; and where the drawn rails are lower than its own
            // it is squeezed down onto them rather than set into the ground
            // (decision 1162's half metre; Hakata's 12.3 m over the
            // viaduct's 10 m had stood 2.3 m deep).
            // Decision 1384: nor are rails a storey over the one it was
            // built round (``Map3DStationLandmark/maxRailAboveGround``):
            // the Shinkansen's 18 m over Shin-Osaka's ground, over the
            // Midosuji Line's 10 m its 5.9 m rails stand for.
            let ceiling = landmark.station?.maxRailAboveGround.map { ground + $0 }
            if let model = landmark.station?.railHeight,
               let height = room.railHeight(near: centre, within: max(half.x, half.y), below: ceiling) {
                if height - ground >= model * Self.stationRailsShare {
                    rails = (model, height - ground)
                }
            } else if let beam, let height = Self.guideway(beam, at: centre, lines: guidewayLines)?.height {
                // Decision 1272: with no rails under it, its guideway on
                // the game's, as its rails would be.
                if height - ground > beam.line {
                    rails = (beam.line, height - ground)
                } else {
                    ground = height - beam.line
                }
            }
            let keeps = landmark.station?.keepsBelow ?? 0
            let stood = StationLandmarkPlace(centre: centre, ground: ground, plinths: plinths, rails: rails, keeps: keeps, room: room,
                                             intrusion: 0, share: 0, plan: LandmarkPlan(far.placed(origin: centre, ground: ground, rotation: 0)),
                                             joined: joined, hasSheets: landmark.station?.hasSheetPlatforms == true)
            let mesh = stood.stood(near)
            let intrusion = room.intrusion(of: mesh)
            return StationLandmarkPlace(centre: centre, ground: ground, plinths: plinths, rails: rails, keeps: keeps, room: room, intrusion: intrusion,
                                        share: intrusion / max(Map3DTrainRoom.area(of: mesh), 1), plan: stood.plan,
                                        lowest: landmark.station?.minRailHeight ?? 0, joined: joined, hasSheets: stood.hasSheets)
        }
        var made = placed(at: real)
        if made.intrusion > 0, reach >= Self.stationShiftStep, let across = room.across(near: real, within: max(half.x, half.y)) {
            // Decision 1781: once snapped onto a landmark's guideway portal
            // (Kokura Station's monorail beams), slide strictly along the beam
            // axis so intrusion adjustments across the railway tracks never
            // drift the station sideways off the monorail beams.
            let shiftAxis: Map3DPoint = if snappedGuideway, let beam {
                Map3DPoint(beam.way.x, 0, beam.way.z)
            } else {
                across
            }
            let steps = Int((reach / Self.stationShiftStep).rounded())
            for step in 1...steps {
                for sign: Float in [1, -1] {
                    let moved = placed(at: real + shiftAxis * (sign * Float(step) * Self.stationShiftStep))
                    if moved.intrusion < made.intrusion { made = moved }
                }
                if made.intrusion == 0 { break }
            }
        }
        state.landmarks.stationPlaces[landmark.id] = made
        return made
    }

    /// Decision 2308: where `landmark`'s way across to another station
    /// landmark (``Map3DStationLandmark/connection``) meets it, asked of the
    /// other wherever it is in the list and whichever block draws it; `nil`
    /// where the other does not stand.
    private mutating func connected(_ landmark: Map3DLandmarkRegistration, snapshot: RailwaySnapshot?,
                                    frame: RealWorldFrame) -> (part: Map3DStationLandmark.Connection, at: Map3DPoint, roof: Float?)? {
        guard let part = landmark.station?.connection, let other = Map3DLandmarkRegistry.registration(part.landmark),
              other.station != nil, other.station?.connection == nil else { return nil }
        let place = stationLandmarkPlace(other, snapshot: snapshot, frame: frame)
        guard place.stands else { return nil }
        let seam = part.otherSeam
        return (part, Map3DPoint(place.centre.x + seam.x, place.height(of: seam.z), place.centre.z - seam.y),
                part.roof.map { place.height(of: $0.other) })
    }

    /// Each station's platform middles (from the whole network so every
    /// chunk block agrees) and its longest platform's middle.
    func stationPlatformAnchors(of snapshot: RailwaySnapshot)
        -> (middles: [StationID: [Map3DPoint]], longest: [StationID: Map3DPoint]) {
        var longestOf: [StationID: Map3DStreetLife.Path] = [:]
        var middles: [StationID: [Map3DPoint]] = [:]
        for platform in snapshot.platforms where platform.points.count > 1 {
            guard let path = Map3DStreetLife.Path(platform.points.map { point($0) }) else { continue }
            let id = platform.platform.station
            middles[id, default: []].append(path.at(path.length / 2).point)
            if let held = longestOf[id], held.length >= path.length { continue }
            longestOf[id] = path
        }
        return (middles, longestOf.mapValues { $0.at($0.length / 2).point })
    }

    /// Decision 1200: the stations of the game standing station landmarks
    /// cover, mapped to the strongest platform suppression any covering
    /// landmark asks for (`onlySuppressing` skips landmarks with `.none`).
    mutating func stationLandmarkSuppressions(_ snapshot: RailwaySnapshot, frame: RealWorldFrame?,
                                             anchors: [StationID: [Map3DPoint]],
                                             onlySuppressing: Bool = false) -> [StationID: Map3DStationLandmark.PlatformSuppression] {
        guard let frame else { return [:] }
        // Only those whose ground may reach into the scene.
        let margin = 400 * Self.metre
        let stood = Map3DLandmarkRegistry.landmarks.compactMap { landmark -> (place: StationLandmarkPlace, reach: Float, suppression: Map3DStationLandmark.PlatformSuppression)? in
            guard let station = landmark.station else { return nil }
            if onlySuppressing && station.suppressesPlatforms == .none { return nil }
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            guard place.x > region.minX - margin && place.x < region.maxX + margin
                && place.y > region.minY - margin && place.y < region.maxY + margin else { return nil }
            let placed = stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            guard placed.stands else { return nil }
            // Decision 1284: one built round rails but standing on the
            // ground (the drawn rails under it another storey's, or none)
            // has no platforms of its own where the game's stop: theirs stay.
            return (placed, station.platformReach, station.railHeight != nil && placed.rails == nil ? .none : station.suppressesPlatforms)
        }
        guard !stood.isEmpty else { return [:] }
        var covered: [StationID: Map3DStationLandmark.PlatformSuppression] = [:]
        for (id, points) in anchors {
            for item in stood where points.contains(where: { item.place.standsFor($0, reach: item.reach) }) {
                covered[id] = max(covered[id] ?? .none, item.suppression)
            }
        }
        return covered
    }

    /// The stations of the game a standing station landmark stands for:
    /// those with any platform whose middle (from the whole network) it
    /// stands over, or as near beside as it asks
    /// (``Map3DStationLandmark/platformReach``).
    mutating func stationsUnderLandmarks(_ snapshot: RailwaySnapshot, frame: RealWorldFrame?,
                                         anchors: [StationID: [Map3DPoint]]) -> Set<StationID> {
        Set(stationLandmarkSuppressions(snapshot, frame: frame, anchors: anchors).keys)
    }
}

extension Map3DTrainRoom {
    /// The rails' height of the track stretch (``Map3DScene/Builder/stationCarHalf``
    /// wide) whose middle line comes nearest `point` on the ground, within
    /// `reach` metres. When a multi-level hub (such as Hakata) has both
    /// elevated Shinkansen and lower conventional tracks within reach
    /// (separated by at least 4 m vertically), the upper track level wins so
    /// acquiring a lower conventional line never sinks the station building
    /// down through the upper viaduct; single-level sloped stations keep the
    /// nearest stretch.
    ///
    /// Decision 1272 (KITAKYUSHU-KOKURA-MONORAIL-STAGE2): a guideway's
    /// stretches are not read: a landmark's deck stands at rails, and a
    /// beam's running surface (``Map3DGuideway/Kind/runningSurface``) is
    /// no rail. Kokura's, with only the Kitakyushu Monorail bought there,
    /// set its 12.3 m Shinkansen deck on the monorail's line, 1.6 m under
    /// where its own beams stand over the ground; the monorail is laid to
    /// the model's beams instead (``RealBranchLine/landmarkGuideway(system:network:name:)``).
    ///
    /// Decision 1384 (KANSAI-OSAKA-SHINOSAKA-STATION-ALIGNMENT): given
    /// `ceiling` (a height of the scene), stretches whose rails are over
    /// it there are not read either: a storey over the one the landmark
    /// was built round (``Map3DStationLandmark/maxRailAboveGround``), so
    /// the upper level that wins is the highest under the ceiling.
    func railHeight(near point: Map3DPoint, within reach: Float, below ceiling: Float? = nil) -> Float? {
        var candidates: [(distance: Float, height: Float)] = []
        for s in stretches where s.half == Map3DScene.Builder.stationCarHalf && !s.guideway {
            let ab = Map3DPoint(s.b.x - s.a.x, 0, s.b.z - s.a.z), ap = Map3DPoint(point.x - s.a.x, 0, point.z - s.a.z)
            let share = min(max(ab.dot(ap) / max(ab.dot(ab), 1e-6), 0), 1)
            let distance = (ap - ab * share).length
            guard distance <= reach else { continue }
            let height = s.a.y + (s.b.y - s.a.y) * share
            if let ceiling, height > ceiling { continue }
            candidates.append((distance, height))
        }
        guard let nearest = candidates.min(by: { $0.distance < $1.distance }),
              let highest = candidates.map(\.height).max() else { return nil }
        guard highest - nearest.height >= 4.0 else { return nearest.height }
        return candidates
            .filter { $0.height >= highest - 4.0 }
            .min { $0.distance < $1.distance }?
            .height
    }

    /// Across (on the ground, a unit length) the track stretch whose
    /// middle line comes nearest `point`, within `reach` metres.
    func across(near point: Map3DPoint, within reach: Float) -> Map3DPoint? {
        var best: (distance: Float, across: Map3DPoint)?
        for s in stretches where s.half == Map3DScene.Builder.stationCarHalf {
            let ab = Map3DPoint(s.b.x - s.a.x, 0, s.b.z - s.a.z), ap = Map3DPoint(point.x - s.a.x, 0, point.z - s.a.z)
            guard let along = ab.normalized else { continue }
            let share = min(max(ab.dot(ap) / max(ab.dot(ab), 1e-6), 0), 1)
            let distance = (ap - ab * share).length
            guard distance <= reach, distance < best?.distance ?? .greatestFiniteMagnitude else { continue }
            best = (distance, Map3DPoint(-along.z, 0, along.x))
        }
        return best?.across
    }

    /// The area of `polygon` (square metres).
    static func area(_ polygon: [Map3DVertex]) -> Float {
        guard polygon.count > 2 else { return 0 }
        return (1..<(polygon.count - 1)).reduce(0) { $0 + (polygon[$1].position - polygon[0].position).cross(polygon[$1 + 1].position - polygon[0].position).length / 2 }
    }

    /// The area of `mesh`'s triangles (square metres).
    static func area(of mesh: Map3DMesh) -> Float {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).reduce(0) { sum, at in
            sum + area((0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] })
        }
    }

    /// `mesh` with what of it is in the room cut away: a triangle the room
    /// does not reach as it is, one it does in the pieces left out of it.
    func carved(_ mesh: Map3DMesh) -> Map3DMesh {
        var vertices: [Map3DVertex] = [], indices: [UInt32] = []
        var kept: [UInt32: UInt32] = [:]
        for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let corners = (0..<3).map { mesh.indices[at + $0] }
            let triangle = corners.map { mesh.vertices[Int($0)] }
            let pieces = outside(triangle, marking: false)
            if pieces.count == 1, pieces[0].polygon.count == 3, zip(pieces[0].polygon, triangle).allSatisfy({ $0.position == $1.position }) {
                for corner in corners {
                    if let index = kept[corner] {
                        indices.append(index)
                    } else {
                        kept[corner] = UInt32(vertices.count)
                        indices.append(UInt32(vertices.count))
                        vertices.append(mesh.vertices[Int(corner)])
                    }
                }
                continue
            }
            for piece in pieces where piece.polygon.count > 2 && Self.area(piece.polygon) > 1e-6 {
                let first = UInt32(vertices.count)
                vertices.append(contentsOf: piece.polygon)
                for i in 1..<(piece.polygon.count - 1) {
                    indices.append(contentsOf: [first, first + UInt32(i), first + UInt32(i + 1)])
                }
            }
        }
        return Map3DMesh(vertices: vertices, indices: indices)
    }

    /// How much of `mesh` (square metres of its triangles) is in the room.
    func intrusion(of mesh: Map3DMesh) -> Float {
        var inside: Float = 0
        for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let triangle = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }
            let whole = Self.area(triangle)
            guard whole > 1e-6 else { continue }
            let kept = outside(triangle, marking: false).reduce(0) { $0 + Self.area($1.polygon) }
            inside += max(0, whole - kept)
        }
        return inside
    }
}
