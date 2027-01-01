import GameCore

// Decision 2444: the walls between the through tracks and the platform tracks
// of the Taiwan High Speed Rail's stations on viaducts, which keep the wind
// and the noise of a train passing at 300 km/h off the platforms. Hsinchu's
// and Taichung's are thick concrete: a low wall, louvres one can see a train
// through, posts, and a concrete beam on top. The others' are light: panels
// between steel posts on a low kerb.
//
// ``Map3DViaductBarrier`` lays the line's outer barriers and leaves them out
// round a station; these stand inside it. They are laid along the track as it
// is drawn, the company's own or the real line's not bought, by one rule: the
// two middle tracks of four or six side by side are the through tracks, and a
// wall stands beside each where there is room for one. So a station bought by
// itself, which has its two through tracks alone, has none.
//
// Where a station is comes from ``HighSpeedStationHeights``, the High Speed
// Rail's stations on viaducts: no platform is in the real tracks' data.
// Whether it has walls, and where, is told by the tracks and by what a
// station's model has between them already, never by its name, so a station
// that gets a model of its own, or one with walls, needs nothing changed here.
// Its name tells only which of the two kinds stands there.

/// Decision 2444: the walls' measures, metres.
enum Map3DHighSpeedPlatformBarrier {
    /// A post at every bay's end, and the most bays either way of the
    /// platforms' middle: 424 m, longer than any platform. Decision 2554: a
    /// wall is as long as the platforms, where the tracks leave it room.
    static let bay: Float = 4
    static let bays = 53
    /// This many bays past a wall's end the tracks still run side by side,
    /// so it ends clear of the turnouts.
    static let throat = 3
    /// The tracks run side by side where the space between them changes by no
    /// more than this in a bay: a turnout's opens by 0.2 m or more.
    static let spread: Float = 0.08
    /// The fewest bays worth a wall: where a real line's tracks leave room
    /// for a shorter one only, none.
    static let fewest = 25

    /// The nearest any of it may be to a track's middle, metres: half a
    /// 3.38 m wide car and 0.21 m.
    static let clearOfTrack: Float = 1.9
    /// Half its widest part, an end post.
    static let halfWidth: Float = 0.12
    /// The farthest it stands from its through track's middle: midway to the
    /// platform's track, but where that is far off beside the through track.
    /// Two tracks over ``Map3DViaduct/neighbourReach`` apart have a deck each,
    /// and the platform's has its parapet 2.75 m or more from the through one.
    static let farthest: Float = 2.5
    /// Where two tracks are this far apart or more the overhead line's masts
    /// stand between them, 2.15 to 2.75 m from each (``Map3DScene/Builder/mastOffset``
    /// and half ``Map3DScene/Builder/mastFooting``): there it stands past the
    /// through track's.
    static let mastsBetween: Float = 7.5
    static let pastMasts: Float = 3
    /// How far from the through track's middle it stands where the tracks are
    /// `space` apart.
    static func offset(in space: Float) -> Float { space < mastsBetween ? min(space / 2, farthest) : pastMasts }
    /// The least space between two tracks' middles a wall fits in.
    static let room = 2 * (clearOfTrack + halfWidth)

    /// What the station already has keeps its place: anything this near a
    /// bay, and, this far from the tracks' middles, anything between them
    /// that is higher over the deck than a platform (1.5 m): a wall of its
    /// model's own, a column.
    static let beside: Float = 0.3
    static let modelClear: Float = 1.6
    static let overPlatform: Float = 1.7
    /// So many bays on end taken by something that high are a wall of the
    /// model's own, and that side is left to it.
    static let ownWall = 12

    /// Decision 2554: a platform that stands there is told by its top: level,
    /// this high over the deck, this near the station's own track across, and
    /// of at least this many square metres a face.
    static let platformTops: ClosedRange<Float> = 0.95...1.95
    static let platformReach: Float = 22
    static let platformFace: Float = 1

    /// Heights over the deck: the low wall's top, the beam's foot and top.
    static let wallTop: Float = 1
    static let beamFoot: Float = 2.25
    static let top: Float = 3
    /// How far its foot reaches into the deck.
    static let sink: Float = 0.1

    /// Sections across it, corner by corner round, metres away from the
    /// through track and over the deck.
    typealias Section = [(out: Float, up: Float)]
    static let wall: Section = [(-0.1, -sink), (0.1, -sink), (0.1, wallTop), (-0.1, wallTop)]
    /// Its top slopes down to the through track, as the real one turns the
    /// wind back.
    static let beam: Section = [(-0.11, beamFoot), (0.11, beamFoot), (0.11, top), (0, top), (-0.11, top - 0.2)]
    /// The louvres, 45° slats rising toward the platform.
    static let louvres: [Section] = {
        let count = 4, pitch = (beamFoot - wallTop) / Float(count)
        return (0..<count).map { index in
            let middle = wallTop + (Float(index) + 0.5) * pitch
            return [(-0.07, middle - 0.1), (0.07, middle + 0.04), (0.07, middle + 0.1), (-0.07, middle - 0.04)]
        }
    }()
    /// A post between the wall and the beam, and one at either end from the
    /// deck to a little over the beam: along and across.
    static let post: (along: Float, across: Float) = (0.18, 0.16)
    static let endPost: (along: Float, across: Float) = (0.3, 2 * halfWidth)
    static let endCap: Float = 0.06

    static let concrete = Map3DPalette.concrete
    static let slat = Map3DPalette.steel

    /// The two kinds that stand at the real stations.
    enum Style: CaseIterable, Sendable {
        /// The wall, the louvres and the beam above.
        case concrete
        /// A kerb, sound panels between steel posts, a rail on top.
        case panels

        /// Over the deck, without its end posts' caps.
        var top: Float { self == .concrete ? Map3DHighSpeedPlatformBarrier.top : Map3DHighSpeedPlatformBarrier.railTop }

        /// What runs along it, from the deck up.
        var parts: [(section: Section, colour: UInt32)] {
            switch self {
            case .concrete: [(wall, Map3DHighSpeedPlatformBarrier.concrete), (beam, Map3DHighSpeedPlatformBarrier.concrete)] + louvres.map { ($0, slat) }
            case .panels: [(kerb, Map3DHighSpeedPlatformBarrier.concrete), (panel, slat), (pane, Map3DPalette.paneSky), (rail, Map3DPalette.tankSteel)]
            }
        }

        /// Its posts: from in the part under them to in the part over them.
        var posts: (foot: Float, head: Float, along: Float, across: Float, colour: UInt32) {
            switch self {
            case .concrete: (wallTop - 0.02, beamFoot + 0.02, post.along, post.across, Map3DHighSpeedPlatformBarrier.concrete)
            case .panels: (kerbTop - 0.02, railTop - 0.04, 0.14, 0.14, Map3DPalette.tankSteel)
            }
        }

        /// Decision 2554: the one plain wall it is from afar, as high and in
        /// the colour of most of it.
        var farWall: (section: Section, colour: UInt32) {
            ([(-0.1, -sink), (0.1, -sink), (0.1, top), (-0.1, top)], self == .concrete ? Map3DHighSpeedPlatformBarrier.concrete : Map3DPalette.paneSky)
        }

        var endPosts: (along: Float, across: Float, colour: UInt32) {
            switch self {
            case .concrete: (endPost.along, endPost.across, Map3DHighSpeedPlatformBarrier.concrete)
            case .panels: (0.2, 2 * halfWidth, Map3DPalette.tankSteel)
            }
        }
    }

    /// The light ones' kerb, the metal panel on it, the clear one over that
    /// and the rail that holds them, metres over the deck.
    static let kerbTop: Float = 0.45
    static let panelTop: Float = 1.45
    static let railTop: Float = 2.8
    static let kerb: Section = [(-0.11, -sink), (0.11, -sink), (0.11, kerbTop), (-0.11, kerbTop)]
    static let panel: Section = [(-0.04, kerbTop - 0.02), (0.04, kerbTop - 0.02), (0.04, panelTop), (-0.04, panelTop)]
    static let pane: Section = [(-0.02, panelTop - 0.02), (0.02, panelTop - 0.02), (0.02, railTop - 0.04), (-0.02, railTop - 0.04)]
    static let rail: Section = [(-0.08, railTop - 0.08), (0.08, railTop - 0.08), (0.08, railTop), (-0.08, railTop)]

    /// A face already built: each corner along the tracks, across them and up.
    typealias Face = [[Float]]

    /// What `face` does to a bay from `a` to `b`: whether it is in its place,
    /// and whether it stands between the two tracks higher than a platform.
    static func takes(_ face: Face, from a: Place, to b: Place) -> (place: Bool, high: Bool) {
        let along = a.along...b.along, deck = max(a.deck, b.deck), highest = deck + top + endCap
        let left = min(a.across, b.across) - halfWidth - beside, right = max(a.across, b.across) + halfWidth + beside
        let from = max(a.between.lowerBound, b.between.lowerBound) + modelClear, to = min(a.between.upperBound, b.between.upperBound) - modelClear
        let high = reaches(face, into: [along, from...to, deck + overPlatform...highest])
        return (high || reaches(face, into: [along, left...right, deck + beside...highest]), high)
    }

    /// Decision 2554: from where to where along the tracks the platforms among
    /// the faces `standing` there are, `middle` across and over the deck at
    /// `deck`; `nil` where none stands.
    static func platforms(among standing: [Face], middle: Float, deck: Float) -> ClosedRange<Float>? {
        var found: ClosedRange<Float>?
        for face in standing where face.allSatisfy({ platformTops.contains($0[2] - deck) && abs($0[1] - middle) < platformReach }) {
            let a = face[0], b = face[1], c = face[2]
            let level = max(a[2], b[2], c[2]) - min(a[2], b[2], c[2]) < 0.1
            let area = abs((b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])) / 2
            guard level, area >= platformFace else { continue }
            let from = min(a[0], b[0], c[0]), to = max(a[0], b[0], c[0])
            found = min(found?.lowerBound ?? from, from)...max(found?.upperBound ?? to, to)
        }
        return found
    }

    /// Whether `face` has a part of it in `box`.
    private static func reaches(_ face: Face, into box: [ClosedRange<Float>]) -> Bool {
        var part = face
        for (axis, range) in box.enumerated() {
            for (limit, sign) in [(range.lowerBound, Float(1)), (range.upperBound, -1)] {
                var kept: Face = []
                for (index, p) in part.enumerated() {
                    let q = part[(index + 1) % part.count], from = (p[axis] - limit) * sign, to = (q[axis] - limit) * sign
                    if from >= 0 { kept.append(p) }
                    if (from >= 0) != (to >= 0) { kept.append(zip(p, q).map { $0 + ($1 - $0) * (from / (from - to)) }) }
                }
                guard kept.count >= 3 else { return false }
                part = kept
            }
        }
        return true
    }

    /// A wall as planned: a point at every bay's end.
    struct Run: Sendable {
        /// The station's name in ``HighSpeedStationHeights``.
        let station: String
        let style: Style
        /// On the deck's top under its middle; and the way across, away from
        /// the through track.
        let line: [Map3DPoint]
        let out: [Map3DPoint]

        /// The points of `bays` it turns at, its two ends with them: straight
        /// on past every one within `stray` metres of the way.
        func turns(in bays: ClosedRange<Int>, within stray: Float) -> [Int] {
            var points = [bays.lowerBound]
            for index in bays.dropFirst().dropLast() {
                let from = points[points.count - 1], a = line[from], b = line[index + 1]
                let strays = (from + 1...index).contains { at in
                    (a + (b - a) * (Float(at - from) / Float(index + 1 - from)) - line[at]).length > stray
                }
                if strays { points.append(index) }
            }
            return points + [bays.upperBound]
        }
    }

    /// Where a wall may stand at one place along the tracks: how far along
    /// and across, its deck, the space between the tracks either side of it
    /// and where they are.
    struct Place {
        let along: Float
        let across: Float
        let deck: Float
        let space: Float
        let between: ClosedRange<Float>
    }

    /// The high-speed tracks round a station, along and across its own.
    struct Tracks {
        let origin: Map3DPoint
        let forward: Map3DPoint
        let across: Map3DPoint
        /// How far across and how high the track nearest the origin is there.
        private var nearest: (across: Float, height: Float) = (0, 0)
        private var pieces: [(from: (along: Float, across: Float, height: Float), to: (along: Float, across: Float, height: Float))] = []

        /// How high the tracks are, and between what they lie across.
        var level: Float { nearest.height }
        var left: Float { nearest.across - Self.reach }
        var right: Float { nearest.across + Self.reach }

        /// This near its own track another is the station's, and at its level.
        static let reach: Float = 35
        static let storey: Float = 3

        /// `nil` where no track runs within ``HighSpeedStationHeights/reach``
        /// of `origin`.
        init?(round origin: Map3DPoint, within length: Float, of viaducts: [Map3DViaducts.Piece]) {
            var found: (distance: Float, forward: Map3DPoint, point: Map3DPoint)?
            var near: [(a: Map3DPoint, b: Map3DPoint)] = []
            for piece in viaducts where piece.viaduct == .highSpeed {
                for (a, b) in zip(piece.line, piece.line.dropFirst()) {
                    let run = Map3DPoint(b.x - a.x, 0, b.z - a.z), to = Map3DPoint(origin.x - a.x, 0, origin.z - a.z)
                    guard let way = run.normalized else { continue }
                    let share = min(max(to.dot(run) / run.dot(run), 0), 1), distance = (to - run * share).length
                    guard distance < length + Self.reach + Float(HighSpeedStationHeights.reach) else { continue }
                    near.append((a, b))
                    if distance < found?.distance ?? Float(HighSpeedStationHeights.reach) { found = (distance, way, a + (b - a) * share) }
                }
            }
            guard let found else { return nil }
            // The same way whichever way the track was laid.
            let forward = found.forward.z > 0 || (found.forward.z == 0 && found.forward.x > 0) ? found.forward : found.forward * -1
            self.origin = origin
            self.forward = forward
            across = Map3DPoint(-forward.z, 0, forward.x)
            nearest = (place(found.point).across, found.point.y)
            pieces = near.map { (place($0.a), place($0.b)) }
        }

        func place(_ p: Map3DPoint) -> (along: Float, across: Float, height: Float) {
            let from = Map3DPoint(p.x - origin.x, 0, p.z - origin.z)
            return (from.dot(forward), from.dot(across), p.y)
        }

        /// The tracks side by side `along` from the origin, from left to
        /// right; each once where a turnout's branch lies on its rails.
        func section(at along: Float) -> [(across: Float, height: Float)] {
            var found: [(across: Float, height: Float)] = []
            for (a, b) in pieces where (a.along <= along) != (b.along <= along) {
                let share = (along - a.along) / (b.along - a.along)
                let at = (across: a.across + (b.across - a.across) * share, height: a.height + (b.height - a.height) * share)
                if abs(at.across - nearest.across) < Self.reach, abs(at.height - nearest.height) < Self.storey { found.append(at) }
            }
            found.sort { $0.across < $1.across }
            return found.reduce(into: []) { kept, at in
                if let last = kept.last, at.across - last.across < 0.5 { return }
                kept.append(at)
            }
        }

        /// The middle of a wall on `side` (1 right, -1 left) of the through
        /// tracks `along` from the origin, its deck, and the space between the
        /// tracks either side of it; `nil` where the station's tracks are not
        /// four or six side by side with room for one.
        func wall(at along: Float, side: Int) -> Place? {
            let tracks = section(at: along)
            guard tracks.count >= 4, tracks.count.isMultiple(of: 2) else { return nil }
            let through = tracks[side > 0 ? tracks.count / 2 : tracks.count / 2 - 1], beside = tracks[side > 0 ? tracks.count / 2 + 1 : tracks.count / 2 - 2]
            let space = abs(beside.across - through.across)
            guard space >= Map3DHighSpeedPlatformBarrier.room else { return nil }
            return Place(along: along, across: through.across + Float(side) * Map3DHighSpeedPlatformBarrier.offset(in: space),
                         deck: min(through.height, beside.height) - Map3DScene.Builder.bedDrop, space: space,
                         between: min(through.across, beside.across)...max(through.across, beside.across))
        }
    }
}

extension HighSpeedStationHeights.Station {
    /// Decision 2444: the kind of wall beside its through tracks, by the
    /// place, whichever model stands there.
    var platformBarrier: Map3DHighSpeedPlatformBarrier.Style { ["新竹", "台中"].contains(name) ? .concrete : .panels }
}

extension Map3DScene.Builder {
    /// Decision 2444: the walls beside the through tracks of the High Speed
    /// Rail's stations on viaducts, along the track `laid`.
    func highSpeedPlatformBarriers(along laid: Map3DViaducts) -> [Map3DHighSpeedPlatformBarrier.Run] {
        typealias Barrier = Map3DHighSpeedPlatformBarrier
        guard laid.pieces.contains(where: { $0.viaduct == .highSpeed }), let frame = RealWorldFrame(world: world) else { return [] }
        let ends = Barrier.bays + Barrier.throat, length = Float(ends + 1) * Barrier.bay
        // A station's platforms may lie some 100 m along from its place.
        let reach = length + 150, far = Double(reach) * Self.metre
        return HighSpeedStationHeights.stations.flatMap { station -> [Barrier.Run] in
            let place = frame.worldPosition(latitude: station.latitude, longitude: station.longitude)
            guard place.x >= region.minX - far, place.x <= region.maxX + far, place.y >= region.minY - far, place.y <= region.maxY + far,
                  let tracks = Barrier.Tracks(round: point(x: place.x, y: place.y, height: 0), within: reach, of: laid.pieces) else { return [] }
            let start = modelMiddle(along: tracks, frame: frame) ?? platformsMiddle(along: tracks) ?? 0
            lazy var standing = standingFaces(along: tracks, from: start - length, to: start + length)
            lazy var platforms = Barrier.platforms(among: standing, middle: (tracks.left + tracks.right) / 2, deck: tracks.level - Self.bedDrop)
            return [-1, 1].flatMap { side -> [Barrier.Run] in
                let walls = (-ends...ends).map { tracks.wall(at: start + Float($0) * Barrier.bay, side: side) }
                let steady = zip(walls, walls.dropFirst()).map { a, b in
                    guard let a, let b else { return false }
                    return abs(a.space - b.space) <= Barrier.spread && abs(Barrier.offset(in: a.space) - Barrier.offset(in: b.space)) <= Barrier.spread
                }
                var high = 0, isOwn = false
                let kept = (0..<2 * Barrier.bays).map { bay in
                    guard steady[bay...bay + 2 * Barrier.throat].allSatisfy({ $0 }), let a = walls[bay + Barrier.throat],
                          let b = walls[bay + Barrier.throat + 1], platforms?.contains((a.along + b.along) / 2) ?? true else { return false }
                    let taken = standing.lazy.map { Barrier.takes($0, from: a, to: b) }.reduce((place: false, high: false)) { ($0.place || $1.place, $0.high || $1.high) }
                    high = taken.high ? high + 1 : 0
                    isOwn = isOwn || high >= Barrier.ownWall
                    return !taken.place
                }
                guard !isOwn else { return [] }
                var runs: [Barrier.Run] = []
                var first = 0
                while first < kept.count {
                    guard kept[first] else { first += 1; continue }
                    let end = kept[first...].firstIndex(of: false) ?? kept.count
                    defer { first = end }
                    guard end - first >= Barrier.fewest else { continue }
                    let line = walls[(first + Barrier.throat)...(end + Barrier.throat)].compactMap { wall -> Map3DPoint? in
                        guard let wall else { return nil }
                        let at = tracks.origin + tracks.forward * wall.along + tracks.across * wall.across
                        return Map3DPoint(at.x, wall.deck, at.z)
                    }
                    runs.append(.init(station: station.name, style: station.platformBarrier, line: line, out: Map3DMesh.acrossDirections(line).map { $0 * Float(side) }))
                }
                return runs
            }
        }
    }

    /// Where along `tracks` the middle of the station model that stands on
    /// them is: the longest whose footprint they run through.
    private func modelMiddle(along tracks: Map3DHighSpeedPlatformBarrier.Tracks, frame: RealWorldFrame) -> Float? {
        Map3DLandmarkRegistry.landmarks.compactMap { landmark -> (length: Float, along: Float)? in
            guard let station = landmark.station, let rail = station.railHeight, rail > Map3DRealTrains.viaductHeight else { return nil }
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let middle = point(x: place.x, y: place.y, height: 0) + Map3DPoint(station.middle.x, 0, -station.middle.y)
            let along = tracks.place(middle).along
            guard abs(along) < 150, let track = tracks.section(at: along).first else { return nil }
            let on = tracks.origin + tracks.forward * along + tracks.across * track.across
            guard abs(on.x - middle.x) <= landmark.size.x / 2, abs(on.z - middle.z) <= landmark.size.y / 2 else { return nil }
            return (max(landmark.size.x, landmark.size.y), along)
        }.max { $0.length < $1.length }?.along
    }

    /// The faces already built round the station (its model, the game's own
    /// station and platforms) at the height of a wall, `from` to `to` along
    /// `tracks`: each corner along, across and up.
    private func standingFaces(along tracks: Map3DHighSpeedPlatformBarrier.Tracks, from: Float, to: Float) -> [Map3DHighSpeedPlatformBarrier.Face] {
        typealias Barrier = Map3DHighSpeedPlatformBarrier
        // The station's tracks are level to within a metre.
        let deck = tracks.level - Self.bedDrop, low = deck - 1, high = deck + Barrier.top + 1
        // A model is whole in its middle's chunk, not each part in its own.
        let middle = tracks.origin + tracks.forward * ((from + to) / 2), size = Map3DScene.chunkSize
        let keys = Set((-1...1).flatMap { x in (-1...1).map { z in key(of: middle + Map3DPoint(Float(x) * size, 0, Float(z) * size)) } })
        var faces: [Barrier.Face] = []
        for mesh in keys.flatMap({ [meshes[$0], nearMeshes[$0]] }).compactMap({ $0 }) {
            for index in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                let a = mesh.vertices[Int(mesh.indices[index])], b = mesh.vertices[Int(mesh.indices[index + 1])], c = mesh.vertices[Int(mesh.indices[index + 2])]
                guard max(a.y, b.y, c.y) > low, min(a.y, b.y, c.y) < high else { continue }
                let corners = [tracks.place(a.position), tracks.place(b.position), tracks.place(c.position)]
                guard corners.contains(where: { $0.along > from }), corners.contains(where: { $0.along < to }),
                      corners.contains(where: { $0.across > tracks.left }), corners.contains(where: { $0.across < tracks.right }) else { continue }
                faces.append(corners.map { [$0.along, $0.across, $0.height] })
            }
        }
        return faces
    }

    /// Where along `tracks` the middle of the station's own platforms is.
    private func platformsMiddle(along tracks: Map3DHighSpeedPlatformBarrier.Tracks) -> Float? {
        let beside = tracks.section(at: 0)
        return state.platforms.platformLines.compactMap { line -> Float? in
            guard let a = line.first.map(tracks.place), let b = line.last.map(tracks.place),
                  beside.contains(where: { abs($0.across - (a.across + b.across) / 2) < 3 && abs($0.height - (a.height + b.height) / 2) < 3 }) else { return nil }
            return (a.along + b.along) / 2
        }.min()
    }

    /// Decision 2444: lays them, in the near detail as the stations' models
    /// are, each chunk its own bays. Decision 2554: and a plain wall in their
    /// place in the chunk's simplified city, which is drawn instead of the
    /// near detail, never with it.
    mutating func addHighSpeedPlatformBarriers(along laid: Map3DViaducts) {
        layHighSpeedPlatformBarriers(highSpeedPlatformBarriers(along: laid))
    }

    mutating func layHighSpeedPlatformBarriers(_ runs: [Map3DHighSpeedPlatformBarrier.Run]) {
        let saved = target
        defer { target = saved }
        for run in runs {
            let bays = run.line.count - 1
            var first = 0
            while first < bays {
                let chunk = key(of: (run.line[first] + run.line[first + 1]) * 0.5)
                var end = first + 1
                while end < bays, key(of: (run.line[end] + run.line[end + 1]) * 0.5) == chunk { end += 1 }
                defer { first = end }
                let range = first...end, at = (run.line[first] + run.line[first + 1]) * 0.5
                target = .near
                mesh(at: at) { $0.addHighSpeedPlatformBarrier(run, bays: range) }
                target = .far
                mesh(at: at) { $0.addFarHighSpeedPlatformBarrier(run, bays: range) }
            }
        }
    }
}

extension Map3DMesh {
    /// Decision 2444: the part of `run` between its points `bays`, with the
    /// posts at each of them but the last, and at the run's own two ends.
    mutating func addHighSpeedPlatformBarrier(_ run: Map3DHighSpeedPlatformBarrier.Run, bays: ClosedRange<Int>) {
        typealias Barrier = Map3DHighSpeedPlatformBarrier
        let points = run.turns(in: bays, within: 0.015)
        for part in run.style.parts { addSweep(part.section, along: run, at: points, color: part.colour) }
        let posts = run.style.posts, ends = run.style.endPosts
        func forward(_ index: Int) -> Map3DPoint { Map3DPoint(run.out[index].z, 0, -run.out[index].x) }
        for index in bays {
            if index == 0 || index == run.line.count - 1 {
                addBox(base: run.line[index] + Map3DPoint(0, -Barrier.sink, 0), forward: forward(index), length: ends.along, width: ends.across,
                       height: Barrier.sink + run.style.top + Barrier.endCap, top: ends.colour, side: ends.colour)
            } else if index < bays.upperBound {
                addBox(base: run.line[index] + Map3DPoint(0, posts.foot, 0), forward: forward(index), length: posts.along, width: posts.across,
                       height: posts.head - posts.foot, top: posts.colour, side: posts.colour, capped: false)
            }
        }
    }

    /// Decision 2554: the part of `run` between its points `bays` from afar:
    /// one plain wall, closed at both its ends, as the chunk beside may be
    /// drawn near.
    mutating func addFarHighSpeedPlatformBarrier(_ run: Map3DHighSpeedPlatformBarrier.Run, bays: ClosedRange<Int>) {
        let wall = run.style.farWall
        addSweep(wall.section, along: run, at: run.turns(in: bays, within: 0.05), color: wall.colour)
        for (index, way) in [(bays.lowerBound, Float(-1)), (bays.upperBound, 1)] {
            let end = wall.section.map { run.line[index] + run.out[index] * $0.out + Map3DPoint(0, $0.up, 0) }
            let normal = Map3DPoint(run.out[index].z, 0, -run.out[index].x) * way
            let turns = (end[1] - end[0]).cross(end[3] - end[0]).dot(normal) < 0
            addFan(turns ? end.reversed() : end, normal: normal, color: Map3DColor.shaded(wall.colour, 0.86))
        }
    }

    /// `section` drawn along `run` through its points `points`, each side
    /// facing out; open at its ends, which are in a post or run on.
    private mutating func addSweep(_ section: Map3DHighSpeedPlatformBarrier.Section, along run: Map3DHighSpeedPlatformBarrier.Run, at points: [Int], color: UInt32) {
        func corner(_ index: Int, _ at: (out: Float, up: Float)) -> Map3DPoint { run.line[index] + run.out[index] * at.out + Map3DPoint(0, at.up, 0) }
        for (index, from) in section.enumerated() {
            let to = section[(index + 1) % section.count]
            // The section goes round with its inside on the left.
            let out = to.up - from.up, up = from.out - to.out
            for (a, b) in zip(points, points.dropFirst()) {
                guard let normal = (run.out[a] * out + Map3DPoint(0, up, 0)).normalized else { continue }
                let face = [corner(a, from), corner(b, from), corner(b, to), corner(a, to)]
                let turns = (face[1] - face[0]).cross(face[3] - face[0]).dot(normal) < 0
                addFan(turns ? face.reversed() : face, normal: normal, color: normal.y > 0.5 ? color : Map3DColor.shaded(color, 0.86))
            }
        }
    }
}
