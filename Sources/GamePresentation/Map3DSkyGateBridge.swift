import Foundation
import GameCore
import Map3DMeshData

/// Decision 2236: Sky Gate Bridge R, the double-deck bridge from Rinku Town to
/// Kansai Airport: six lanes on top, the railway inside its truss. Modelled by
/// the local studio in four pieces (``encoded``: +X along the bridge, +Y to
/// its left, the sea at 0 with the feet ``sink`` under it) on OpenStreetMap's
/// way 394999725 (ODbL), the Geospatial Information Authority of Japan's
/// elevation and aerial tiles and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 4.0`; the game lays them
/// one after another from joint to joint:
///
/// 1. seven approach boxes from the first joint, 18 truss spans on one line,
///    their end pier, then seven boxes round the bend to the airport's shore,
///    and the abutment there. The two faces at a joint are cut along the line
///    that halves its bend (``Span/skewIn``, ``Span/skewOut``), so they
///    close; the spans' lengths are the map's between the joints (the map is
///    true to scale at its own anchor only);
/// 2. JR's track on it is laid level at ``rail`` when it is bought, both of
///    its lanes on the lower deck (``Map3DLandmarkRailDeck/trackLevel(ofWay:system:)``).
///    Nankai's, which the game lays on a viaduct of its own beside it
///    (decision 1349), stays where it was;
/// 3. the real map's two carriageways run on its upper deck
///    (``Map3DBaseMap/carried(on:)``), so the cars cross on it;
/// 4. where the company's track is by it at another height (a line bought
///    before this), it does not stand (decision 2162).
enum Map3DSkyGateBridge {
    static let id = "jp-landmark-sky-gate-bridge"

    /// The joints where the bridge's line bends, and its two ends, from the
    /// studio's table clear of Rinku Town's slip roads: the first seven spans
    /// are boxes, the next 18 the truss, then a box between each two.
    static let bends: [(latitude: Double, longitude: Double)] = [
        (34.41532175, 135.29302262), (34.41787266, 135.28958727), (34.43429999, 135.26783206), (34.43476517, 135.26723763),
        (34.43524143, 135.26665606), (34.43573668, 135.26609797), (34.43625013, 135.26556427), (34.43677501, 135.26504693),
        (34.43730213, 135.26453291), (34.43783, 135.26402),
    ]
    /// How many spans there are between each two of ``bends``.
    static let spans = [7, 18, 1, 1, 1, 1, 1, 1, 1]
    static let truss = 1

    /// How far to the left of the studio's line it stands, metres: the game
    /// lays JR's second lane 5 m to the left of the surveyed one, and both
    /// are to run between the lower deck's barriers. At its Rinku Town end
    /// 1.4 m more: the surveyed track runs in to it from that side.
    static let aside: Float = 2.3, asideAtStart: Float = 3.7

    /// How far under the sea its feet reach, and heights over the sea, metres:
    /// the lower deck, the tops of the rails, the road.
    static let sink: Float = 4, floor: Float = 8.71, rail: Float = 10, road: Float = 23
    /// Half its upper deck's width, and how far from its middle each
    /// carriageway's middle runs, metres.
    static let half: Float = 14.75, carriageway: Double = 7.4

    /// How far past its two ends each carriageway has swung back to where it
    /// is mapped, metres: at Rinku Town before the slip roads join it, 19 m
    /// off; at the airport by where the railway is out from under it.
    static let swing = (start: 18.0, end: 70.0)

    /// How far before its Rinku Town end JR's track, coming down to it between
    /// the carriageways, is drawn on the viaduct it really has, metres.
    static let approach: Float = 280

    /// How far before its Rinku Town end the road is up at its height, metres:
    /// to where both companies' tracks have come out from under the
    /// carriageways that cross over them. Nankai's joins JR's farther back
    /// than JR's own comes under the road (decision 2305).
    static let roadApproach: Float = 440

    /// The OpenStreetMap way of the track on it, and whose is laid there.
    static let way = 394_999_725, systems: Set<String> = ["jrwest", "nankai"]
    /// The height that track is laid at over the sea, metres: its rails are
    /// drawn ``Map3DScene/railLift`` over it.
    static var trackLevel: Double { Double(rail) - Double(Map3DScene.railLift) }

    /// `points`, the way of its track from Rinku Town to the airport, cut where
    /// the bridge begins; `nil` for a line that does not pass there.
    static func cut(_ points: [RealRailways.Coordinate]) -> (before: [RealRailways.Coordinate], on: [RealRailways.Coordinate])? {
        let from = bends[0], to = bends[1], east = cos(from.latitude * .pi / 180)
        let way = (x: (to.longitude - from.longitude) * east, y: to.latitude - from.latitude)
        let places = points.map { ($0.longitude - from.longitude) * east * way.x + ($0.latitude - from.latitude) * way.y }
        guard let first = places.indices.dropFirst().first(where: { places[$0 - 1] < 0 && places[$0] > 0 }) else { return nil }
        let a = points[first - 1], b = points[first], share = -places[first - 1] / (places[first] - places[first - 1])
        let joint = RealRailways.Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * share, longitude: a.longitude + (b.longitude - a.longitude) * share)
        return (Array(points[..<first]) + [joint], [joint] + points[first...])
    }

    /// The pieces' lengths along the bridge in the studio's model, metres.
    static let trussLength: Float = 150, boxLength: Float = 75

    /// tankSteel, railTop, paved, slateRoofTile, bridge, paneSky, rail, steel,
    /// concrete, signBracket, terrazzo.
    static let palette: [UInt32] = [
        Map3DPalette.tankSteel, Map3DPalette.railTop, Map3DPalette.paved, Map3DPalette.slateRoofTile, Map3DPalette.bridge, Map3DPalette.paneSky,
        Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.concrete, Map3DPalette.signBracket, Map3DPalette.terrazzo,
    ]

    /// The model `name` in full close by, or its far model; empty if it does
    /// not decode (`Map3DSkyGateBridgeTests` keeps that from happening).
    static func model(_ name: String, full: Bool) -> LandmarkMesh {
        guard let text = encoded[full ? name : name + "-far"], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let mesh = LandmarkMesh.decodedLandmark(Array(data), full: full, palette: palette, glass: [])
        else { return LandmarkMesh(full: full) }
        return mesh
    }

    static var encoded: [String: String] { Map3DMeshData.Map3DSkyGateBridgeMesh.encoded }

    /// One span, or the pier or the abutment at a joint, where it stands.
    struct Span: Sendable, Equatable {
        let model: String
        /// Its model's middle, on level ground, and the degrees it is turned.
        let middle: Map3DPoint
        let turn: Float
        /// How much of its modelled length it takes, and how far its two end
        /// faces run on along the bridge for each metre to the left.
        var stretch: Float = 1, skewIn: Float = 0, skewOut: Float = 0
        /// The model's length, metres; 0 for a pier or an abutment.
        var length: Float = 0

        /// Whether it is the model as it is but for its length.
        var isStraight: Bool { abs(skewIn) < 1e-5 && abs(skewOut) < 1e-5 }

        /// `model`, cut and stretched to stand from joint to joint.
        func fitted(_ model: LandmarkMesh) -> LandmarkMesh {
            guard length > 0 else { return model }
            var fitted = model
            for index in fitted.vertices.indices {
                let v = fitted.vertices[index], share = v.x / length + 0.5
                fitted.vertices[index].x = v.x * stretch + v.y * (skewIn + (skewOut - skewIn) * share)
            }
            return fitted
        }
    }

    /// The bridge in a scene: its line on level ground and what stands on it.
    struct Placed: Sendable, Equatable {
        /// Its joints, `aside` to the left of the studio's.
        let joints: [Map3DPoint]
        /// The joints where it bends, and its ends.
        let line: [Map3DPoint]
        let spans: [Span]
    }

    /// Where it stands with its joints projected by `point`.
    static func placed(aside: Float = aside, atStart: Float = asideAtStart, _ point: (_ latitude: Double, _ longitude: Double) -> Map3DPoint) -> Placed {
        func way(_ a: Map3DPoint, _ b: Map3DPoint) -> Map3DPoint { (b - a) * (1 / (b - a).length) }
        /// The ways between the bends of `line`, and at each bend the level
        /// line that halves it, to the left and as long as keeps what is a
        /// metre aside of both ways on it.
        func cut(_ line: [Map3DPoint]) -> (ways: [Map3DPoint], cuts: [Map3DPoint]) {
            let ways = zip(line, line.dropFirst()).map { way($0, $1) }
            return (ways, line.indices.map { index in
                let before = ways[max(index - 1, 0)], after = ways[min(index, ways.count - 1)]
                let along = way(.zero, before + after), left = Map3DPoint(along.z, 0, -along.x)
                return left * (1 / left.dot(Map3DPoint(after.z, 0, -after.x)))
            })
        }
        let bends = Self.bends.map { point($0.latitude, $0.longitude) }
        let line = zip(bends, cut(bends).cuts).enumerated().map { index, bend in bend.0 + bend.1 * (index == 0 ? atStart : aside) }
        let (ways, cuts) = cut(line)
        var joints = [line[0]], spans: [Span] = []
        for (part, count) in Self.spans.enumerated() {
            let along = ways[part], left = Map3DPoint(along.z, 0, -along.x)
            let turn = atan2(-along.z, along.x) * 180 / .pi
            let isTruss = part == truss, length = isTruss ? trussLength : boxLength
            let pitch = (line[part + 1] - line[part]) * (1 / Float(count))
            /// How far the cut at a bend runs on along this part for each
            /// metre to its left.
            func skew(_ bend: Int) -> Float { cuts[bend].dot(along) / cuts[bend].dot(left) }
            for number in 0..<count {
                spans.append(Span(model: isTruss ? "jp-skygate-truss-span" : "jp-skygate-approach-box",
                                  middle: line[part] + pitch * (Float(number) + 0.5), turn: turn, stretch: pitch.length / length,
                                  skewIn: number == 0 ? skew(part) : 0, skewOut: number == count - 1 ? skew(part + 1) : 0, length: length))
                joints.append(line[part] + pitch * Float(number + 1))
            }
            if isTruss { spans.append(Span(model: "jp-skygate-truss-end-pier", middle: line[part + 1], turn: turn)) }
            // The airport's shore. The studio's other abutment stands 70 m
            // out at sea, where the game's own viaduct comes to the bridge.
            if part == Self.spans.count - 1 { spans.append(Span(model: "jp-skygate-abutment", middle: line[part + 1], turn: turn + 180)) }
        }
        return Placed(joints: joints, line: line, spans: spans)
    }

    /// The bridge's stretches between its bends as decks the map's road is
    /// held on (decision 944), and before them its approach at Rinku Town,
    /// level with it (``roadApproach``).
    static func roadDecks(_ line: [Map3DPoint]) -> [Map3DArchBridgeDeck.Placed] {
        let way = (line[1] - line[0]) * (1 / (line[1] - line[0]).length), before = roadApproach / 2
        // No part of the bridge: nothing of it is under the road there
        // (``Map3DArchBridgeDeck/Placed/covers(x:z:)``), which has piers.
        let approach = Map3DArchBridgeDeck(latitude: bends[0].latitude, longitude: bends[0].longitude, bearing: 0, half: before, width: -half, top: road, foot: 0)
        return [.init(middle: line[0] - way * before, along: way, across: Map3DPoint(-way.z, 0, way.x), deck: approach)] + line.indices.dropLast().map { index in
            let along = (line[index + 1] - line[index]) * (1 / (line[index + 1] - line[index]).length)
            // Past a bend's joint, so that none of the road outside it is
            // between the two.
            let a = index == 0 ? line[index] : line[index] - along * bendLap
            let b = index == line.count - 2 ? line[index + 1] : line[index + 1] + along * bendLap
            let deck = Map3DArchBridgeDeck(latitude: bends[0].latitude, longitude: bends[0].longitude, bearing: 0, half: (b - a).length / 2, width: half, top: road, foot: 0)
            return .init(middle: (a + b) * 0.5, along: along, across: Map3DPoint(-along.z, 0, along.x), deck: deck)
        }
    }

    /// How far each stretch of ``roadDecks(_:)`` runs on past a bend, metres:
    /// more than half its road's width times the sharpest joint's cut.
    static let bendLap: Float = 0.4
}

extension Map3DScene.Builder {
    /// Decision 2236: the bridge in this scene, wherever the scene is.
    func skyGateBridge(frame: RealWorldFrame) -> Map3DSkyGateBridge.Placed {
        Map3DSkyGateBridge.placed { latitude, longitude in
            let at = frame.worldPosition(latitude: latitude, longitude: longitude)
            return point(x: at.x, y: at.y, height: 0)
        }
    }

    /// Whether what stands along `line` reaches within `reach` metres of what
    /// the scene covers.
    func reaches(_ line: [Map3DPoint], within reach: Float) -> Bool {
        let xs = line.map { originX + Double($0.x) * Self.metre }, ys = line.map { originY + Double($0.z) * Self.metre }, pad = Double(reach) * Self.metre
        guard let west = xs.min(), let east = xs.max(), let north = ys.min(), let south = ys.max() else { return false }
        return east >= region.minX - pad && west <= region.maxX + pad && south >= region.minY - pad && north <= region.maxY + pad
    }

    /// The bridge's lower deck, where it stands in the scene (``railDecks(_:frame:)``).
    var skyGateDeck: PlacedRailDeck? { state.landmarks.railDecks?.first { $0.landmark == Map3DSkyGateBridge.id } }

    /// Decision 2236: the bridge's spans, piers and abutment the scene holds,
    /// where it stands: a straight truss span as an instance of its shared
    /// mesh, every other cut to its joints; in full close by, the far models
    /// from afar. Returns how many were built.
    @discardableResult
    mutating func addSkyGateBridge(frame: RealWorldFrame) -> Int {
        guard skyGateDeck != nil else { return 0 }
        typealias Bridge = Map3DSkyGateBridge
        var models: [String: [Bool: LandmarkMesh]] = [:], built = 0
        let saved = target
        for span in skyGateBridge(frame: frame).spans {
            guard contains(x: originX + Double(span.middle.x) * Self.metre, y: originY + Double(span.middle.z) * Self.metre) else { continue }
            if models[span.model] == nil { models[span.model] = [true: Bridge.model(span.model, full: true), false: Bridge.model(span.model, full: false)] }
            let model = models[span.model]!, foot = -Bridge.sink
            let shared = span.isStraight && addSharedLandmark(span.model, foot: Map3DPoint(span.middle.x, foot, span.middle.z), turn: span.turn,
                                                              stretch: span.stretch, at: span.middle)
            for (level, full) in [(Target.near, true), (.far, false)] {
                target = level
                let mesh = span.fitted(model[full]!).placed(origin: span.middle, ground: foot, rotation: span.turn)
                keepLandmarkColours(mesh.vertices.lazy.map(\.color), at: span.middle)
                if !shared { self.mesh(at: span.middle) { $0.append(mesh) } }
                if !full { state.landmarks.landmarkPlans.append(LandmarkPlan(mesh)) }
            }
            built += 1
        }
        target = saved
        return built
    }
}

extension Map3DBaseMap {
    /// Decision 2236: the map with its motorway's two carriageways on
    /// `bridge`'s upper deck: along it, each ``Map3DSkyGateBridge/carriageway``
    /// from its middle on the side it runs, a bridge from end to end (the map
    /// has the last 70 m on the ground), at a level under the slip roads'
    /// beside its end, so that only the deck's own height holds it
    /// (``Map3DScene/Builder/archBridges()``); past each end it swings back
    /// to where it is mapped (``Map3DSkyGateBridge/swing``), at the airport
    /// still a bridge, as the railway comes out from under it there.
    func carried(on bridge: Map3DScene.Builder.PlacedRailDeck) -> Map3DBaseMap {
        let level = 2, length = Double(bridge.length), swing = Map3DSkyGateBridge.swing
        let from = -swing.start, to = length + swing.end
        // Where the road takes a point besides its own: at the bridge's bends,
        // and closely where it swings, so its asphalt and its deck, cut
        // apart, bend at the same points.
        let step = 2.0
        let stops = stride(from: from, to: 0, by: step) + bridge.starts.map(Double.init) + stride(from: length + step, through: to, by: step)
        /// `points` in parts, each on a bridge or not; `nil` for a line that
        /// does not run along it.
        func parts(_ points: [Point]) -> [(points: [Point], isOn: Bool)]? {
            guard points.count > 1 else { return nil }
            let places = points.map { p -> (along: Double, across: Double) in
                let at = bridge.place(Map3DPoint(Float(p.x), 0, Float(p.z)))
                return (Double(at.along), Double(at.across))
            }
            guard zip(places, places.dropFirst()).contains(where: { a, b in
                min(max(a.along, b.along), to) - max(min(a.along, b.along), from) > 1 && min(abs(a.across), abs(b.across)) < 20
            }) else { return nil }
            let near = places.filter { $0.along > -50 && $0.along < length + 100 }
            let side: Double = (near.isEmpty ? places : near).reduce(0) { $0 + $1.across } < 0 ? -1 : 1
            /// Where the road runs `along` the bridge, mapped at `p`.
            func place(_ along: Double, _ p: Point) -> Point {
                let out = min(max(along < 0 ? -along / swing.start : (along - length) / swing.end, 0), 1), share = out * out * (3 - 2 * out)
                let on = bridge.point(along: Float(along), across: Float(side * Map3DSkyGateBridge.carriageway))
                return Point(x: Double(on.x) + (p.x - Double(on.x)) * share, z: Double(on.z) + (p.z - Double(on.z)) * share)
            }
            var found: [(points: [Point], isOn: Bool)] = []
            for index in 1..<points.count {
                let a = places[index - 1].along, b = places[index].along, p = points[index - 1], q = points[index]
                let low = min(a, b), high = max(a, b)
                var cuts = [low] + stops.filter { $0 > low + 0.05 && $0 < high - 0.05 } + [high]
                if a > b { cuts.reverse() }
                func at(_ along: Double) -> Point {
                    let share = high - low > 0.01 ? (along - a) / (b - a) : along == a ? 0 : 1
                    let mapped = share == 0 ? p : share == 1 ? q : Point(x: p.x + (q.x - p.x) * share, z: p.z + (q.z - p.z) * share)
                    return along > from && along < to ? place(along, mapped) : mapped
                }
                for (s, e) in zip(cuts, cuts.dropFirst()) {
                    let isOn = (s + e) / 2 > 0 && (s + e) / 2 < to
                    if let last = found.last, last.isOn == isOn { found[found.count - 1].points.append(at(e)) } else { found.append(([at(s), at(e)], isOn)) }
                }
            }
            return found
        }
        var map = self
        map.roads = roads.flatMap { road -> [Road] in
            guard road.kind == .motorway, !road.isRamp, let parts = parts(road.points) else { return [road] }
            return parts.map { part in
                Road(kind: road.kind, isRamp: false, points: part.points, bounds: road.bounds, bridgeLevel: part.isOn || road.bridgeLevel > 0 ? level : 0,
                     oneway: road.oneway, name: road.name)
            }
        }
        map.bridges = bridges.flatMap { one -> [Bridge] in
            guard one.kind == .motorway, !one.isRamp, let parts = parts(one.points) else { return [one] }
            return parts.map { Bridge(kind: one.kind, level: level, points: $0.points, wet: one.wet) }
        }
        map.groundRoads = groundRoads.flatMap { road -> [(kind: RoadKind, points: [Point], isRamp: Bool)] in
            guard road.kind == .motorway, !road.isRamp, let parts = parts(road.points) else { return [road] }
            map.bridges += parts.filter(\.isOn).map { Bridge(kind: road.kind, level: level, points: $0.points) }
            return parts.filter { !$0.isOn }.map { (road.kind, $0.points, false) }
        }
        return map
    }
}
