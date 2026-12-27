import Foundation
import GameCore

// Decision 2237: a landmark road bridge (``Map3DLandmarkRegistration/deck``)
// and the roads that come onto it.
//
// - Its deck is level with the banks its roads are laid on
//   (``Map3DScene/Builder/bankGround(x:z:)``), not with the drawn ground:
//   beside a river that runs down to the water across a whole 64 m cell,
//   and Togetsukyo's deck lay on the Katsura, its piers under it.
// - Raised so, its piers may end over the water: their feet go on down to
//   the ground the map draws.
// - The roads that end on it come up or down to its deck, over as long a
//   way as their grade needs, along every road joined to them.

extension Map3DScene.Builder {
    /// How high the foot of a bridge landmark stands whose `deck` ends at
    /// `ends` (``deckEnds(of:deck:)``), its middle on `centre`: its deck on
    /// the mean of the two banks, but never under water anywhere between.
    mutating func bridgeFoot(deck: Float, ends: [(x: Float, y: Float)], centre: Map3DPoint) -> Float {
        let banks = ends.map { bankGround(x: centre.x + $0.x, z: centre.z - $0.y) }
        var level = banks.reduce(0, +) / Float(banks.count)
        if let first = ends.first, let last = ends.last {
            let steps = max(1, Int((hypot(last.x - first.x, last.y - first.y) / 16).rounded(.up)))
            for step in 0...steps {
                let t = Float(step) / Float(steps)
                let x = centre.x + first.x + (last.x - first.x) * t, z = centre.z - first.y - (last.y - first.y) * t
                if let water = waterSurface(x: x, z: z) { level = max(level, water) }
            }
        }
        return level - deck
    }

    /// The height of the water at scene point (`x`, `z`), `nil` on land.
    private func waterSurface(x: Float, z: Float) -> Float? {
        guard let water = levelling?.waterLevels, let source = levelling?.waterSource else { return nil }
        let cell = Double(Land.cellLength)
        return water.level(row: Int(((originY + Double(z) * Self.metre) / cell).rounded(.down)),
                           column: Int(((originX + Double(x) * Self.metre) / cell).rounded(.down)), of: source)
    }

    /// `model`, set with its 0 at `ground` over `centre`, its feet that end
    /// over the drawn ground let down into it: a pier's foot goes straight
    /// down, and nothing over the foot moves.
    mutating func reachingGround(_ model: LandmarkMesh, centre: Map3DPoint, ground: Float) -> LandmarkMesh {
        guard let foot = model.vertices.map(\.z).min() else { return model }
        var model = model
        for index in model.vertices.indices where model.vertices[index].z <= foot + Self.bridgeFootBand {
            let vertex = model.vertices[index]
            let under = drawnGround(x: centre.x + vertex.x, z: centre.z - vertex.y) - ground
            if under < foot { model.vertices[index].z = under - LandmarkMesh.plinthTuck }
        }
        return model
    }

    /// How far over its lowest point a bridge's feet reach, metres.
    static let bridgeFootBand: Float = 0.05

    /// An end of a landmark bridge's deck.
    struct BridgeDeckEnd: Sendable {
        /// The deck's corner there, in the scene, and its height over the
        /// sea.
        let point: Map3DBaseMap.Point
        let level: Float
        /// The way off the bridge, level.
        let out: (x: Double, z: Double)
        /// How far either side of `point` the deck reaches across that way
        /// (negative on its left).
        let across: ClosedRange<Double>

        /// How far along the deck from its end a road may stop short of it
        /// or run onto it, metres.
        static let reach = 6.0

        /// Whether a road that ends at `p` and leaves it along `away` comes
        /// onto the deck here.
        func takes(_ p: Map3DBaseMap.Point, away: (x: Double, z: Double)) -> Bool {
            let dx = p.x - point.x, dz = p.z - point.z
            return abs(dx * out.x + dz * out.z) <= Self.reach && across.contains(dz * out.x - dx * out.z)
                && away.x * out.x + away.z * out.z > 0.5
        }
    }

    /// The ends of the decks of the registry's bridge landmarks whose
    /// approaches may reach the region: a block of the scene beside a
    /// bridge lays its roads as the whole scene does.
    mutating func bridgeDeckEnds() -> [BridgeDeckEnd] {
        guard let frame = RealWorldFrame(world: world) else { return [] }
        var result: [BridgeDeckEnd] = []
        for landmark in Map3DLandmarkRegistry.landmarks {
            guard let deck = landmark.deck else { continue }
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            guard reaches(landmark, at: place) else { continue }
            let model = landmark.model(full: true), centre = point(x: place.x, y: place.y, height: 0)
            guard let ends = landmark.levelDeckEnds ?? Self.deckEnds(of: model, deck: deck), ends.count == 2 else { continue }
            // Decision 2300: its height at each end, where it climbs.
            let heights = landmark.deckEnds.isEmpty ? [deck, deck] : landmark.deckEnds.map(\.height)
            let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: model), origin: centre, rotation: 0)
            let ground = landmarkFooting(of: model, body: body, centre: centre, baseHeight: landmark.baseHeight, sink: landmark.sink,
                                         deck: deck, registration: landmark).ground
            let run = (x: ends[1].x - ends[0].x, y: ends[1].y - ends[0].y), climb = heights[1] - heights[0]
            let top = model.vertices.filter { vertex in
                let along = ((vertex.x - ends[0].x) * run.x + (vertex.y - ends[0].y) * run.y) / max(run.x * run.x + run.y * run.y, 1)
                return abs(vertex.z - heights[0] - climb * along) <= 0.5
            }
            for (end, other, height) in [(ends[0], ends[1], heights[0]), (ends[1], ends[0], heights[1])] {
                let dx = Double(end.x - other.x), dz = -Double(end.y - other.y), length = (dx * dx + dz * dz).squareRoot()
                guard length > 1 else { continue }
                let out = (x: dx / length, z: dz / length)
                let sides = top.map { -Double($0.y - end.y) * out.x - Double($0.x - end.x) * out.z }
                guard let left = sides.min(), let right = sides.max() else { continue }
                result.append(BridgeDeckEnd(point: .init(x: Double(centre.x + end.x), z: Double(centre.z - end.y)), level: ground + height, out: out,
                                            across: (left - 1)...(right + 1)))
            }
        }
        return result
    }

    /// Whether `landmark`, its middle at world position `place`, stands
    /// within ``Map3DRoadBed/reach`` of the region.
    func reaches(_ landmark: Map3DLandmarkRegistration, at place: (x: Double, y: Double)) -> Bool {
        let x = (Double(landmark.size.x) / 2 + Map3DRoadBed.reach) * Self.metre, y = (Double(landmark.size.y) / 2 + Map3DRoadBed.reach) * Self.metre
        return place.x + x >= region.minX && place.x - x <= region.maxX && place.y + y >= region.minY && place.y - y <= region.maxY
    }
}

extension Map3DLandmarkRegistration {
    /// Decision 2300: where the ends of its climbing deck (``deckEnds``) are,
    /// metres east and north of its middle; `nil` for a level one.
    var levelDeckEnds: [(x: Float, y: Float)]? {
        deckEnds.isEmpty ? nil : deckEnds.map { ($0.east, $0.north) }
    }
}

/// Decision 2237: how far along the roads each point of a road is from
/// where a road comes onto a bridge, over the roads joined to it.
struct Map3DRoadReach: Sendable {
    /// Where one road meets another: how far along each, metres.
    struct Link: Sendable {
        let at: Double
        let road: Int
        let there: Double
    }

    /// By road, how far along it the ways reach it and how far they have
    /// come by then.
    private(set) var arrivals: [Int: [(at: Double, travelled: Double)]] = [:]

    /// The ways of at most `limit` metres from `at` metres along `road`.
    init(from road: Int, at: Double, limit: Double, links: [Int: [Link]]) {
        var open = [(road: road, at: at, travelled: 0.0)]
        while let next = open.indices.min(by: { open[$0].travelled < open[$1].travelled }) {
            let way = open.remove(at: next)
            if let known = distance(on: way.road, at: way.at), known <= way.travelled + 0.01 { continue }
            arrivals[way.road, default: []].append((way.at, way.travelled))
            for link in links[way.road] ?? [] {
                let travelled = way.travelled + abs(link.at - way.at)
                if travelled < limit { open.append((link.road, link.there, travelled)) }
            }
        }
    }

    /// How far the shortest way to `at` metres along `road` is; `nil`
    /// where none goes.
    func distance(on road: Int, at: Double) -> Double? {
        arrivals[road]?.map { $0.travelled + abs(at - $0.at) }.min()
    }
}
