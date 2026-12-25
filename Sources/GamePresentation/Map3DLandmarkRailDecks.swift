import GameCore

/// Decision 2162: a bridge landmark a real line's track runs on
/// (Ounaskosken silta's upper deck, the road inside its truss). The game's
/// bridges stand ``TrackRise/carriedHeight`` over the water; such a bridge
/// has its rails where they really are, and everything under them is the
/// model's:
///
/// 1. the real line's bridge of that OpenStreetMap way is laid level at the
///    landmark's rails (``RealRailStructures/Structure/rail``), when it is
///    bought and where it is scenery; every other bridge as before;
/// 2. on the deck the game draws the rails, their sleepers, the masts and the
///    wires, not its own viaduct or truss
///    (``Map3DScene/Builder/addTrackPiece``);
/// 3. the real map's own road bridge under it is left out, as under a road
///    bridge's landmark (``Map3DLandmarkRegistration/deck``);
/// 4. where the company's track runs over it at another height (a line
///    bought before this) or beside its deck, it does not stand, and the
///    track and the map's road are drawn as they were.
struct Map3DLandmarkRailDeck: Sendable {
    /// The OpenStreetMap way of the track on it, as `rail_structures.json`
    /// names it.
    let way: Int
    /// Where that way begins and ends.
    let from: (latitude: Double, longitude: Double)
    let to: (latitude: Double, longitude: Double)
    /// The top of its rails over the model's foot (metres).
    let rail: Float
    /// The model's foot over the map's datum (metres).
    let foot: Float

    /// The height its track is laid at over the map's datum (metres): the
    /// rails are drawn ``Map3DScene/railLift`` over it.
    var trackLevel: Double { Double(foot) + Double(rail) - Double(Map3DScene.railLift) }

    /// Every landmark a real line runs on.
    static let all: [Map3DLandmarkRailDeck] = [Map3DOunaskoskenSilta.railDeck]

    /// The height the track on OpenStreetMap's way `way` is laid at, metres,
    /// where a landmark carries it.
    static func trackLevel(ofWay way: Int) -> Double? {
        all.first { $0.way == way }?.trackLevel
    }
}

extension Map3DScene.Builder {
    /// Decision 2162: a landmark's rail deck where it stands in the scene.
    struct PlacedRailDeck: Sendable, Equatable {
        let landmark: String
        /// Its ends, on level ground.
        let from: Map3DPoint
        let to: Map3DPoint
        /// Where its rails' tops are.
        let rails: Float

        var length: Float { (to - from).length }
        private var way: Map3DPoint { (to - from) * (1 / length) }

        /// How far along the deck from its beginning `p` is, and how far to
        /// the side of its middle.
        func place(_ p: Map3DPoint) -> (along: Float, across: Float) {
            let d = Map3DPoint(p.x - from.x, 0, p.z - from.z), way = way
            return (d.dot(way), d.x * way.z - d.z * way.x)
        }

        /// Whether `p`, a point of the drawn rails, is on its deck.
        func holds(_ p: Map3DPoint) -> Bool {
            let at = place(p)
            return at.along >= -Self.end && at.along <= length + Self.end && abs(at.across) <= Self.side && abs(p.y - rails) <= Self.gap
        }

        /// How far past its ends, beside its middle and over or under its
        /// rails track may be and still run on it (metres): its nodes are
        /// rounded to the game's units and thinned in drawing.
        static let end: Float = 0.6, side: Float = 0.6, gap: Float = 0.12
        /// How far to the side of its middle no other track may run: its
        /// piers' ice noses (metres).
        static let clear: Float = 13
        /// How far under its rails' tops its sleepers are: over the model's
        /// ballast by enough not to flicker with it from afar (metres).
        static let bed: Float = 0.08
    }

    /// Decision 2162: the rail decks of the landmarks that stand in the scene,
    /// asked once, of the whole network, so every block of chunks agrees.
    mutating func railDecks(_ snapshot: RailwaySnapshot?, frame: RealWorldFrame) -> [PlacedRailDeck] {
        if let held = state.landmarks.railDecks { return held }
        let placed = Map3DLandmarkRegistry.landmarks.compactMap { landmark -> PlacedRailDeck? in
            guard let deck = landmark.railDeck else { return nil }
            let middle = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            guard contains(x: middle.x, y: middle.y) else { return nil }
            let ends = [deck.from, deck.to].map { end -> Map3DPoint in
                let at = frame.worldPosition(latitude: end.latitude, longitude: end.longitude)
                return point(x: at.x, y: at.y, height: 0)
            }
            let found = PlacedRailDeck(landmark: landmark.id, from: ends[0], to: ends[1], rails: deck.foot + deck.rail)
            return snapshot.map { stands(found, under: $0) } ?? true ? found : nil
        }
        state.landmarks.railDecks = placed
        return placed
    }

    /// Whether every track of `snapshot` by `deck`, but a tunnel's, runs on it.
    private func stands(_ deck: PlacedRailDeck, under snapshot: RailwaySnapshot) -> Bool {
        let reach = PlacedRailDeck.clear
        let low = Map3DPoint(min(deck.from.x, deck.to.x) - reach, 0, min(deck.from.z, deck.to.z) - reach)
        let high = Map3DPoint(max(deck.from.x, deck.to.x) + reach, 0, max(deck.from.z, deck.to.z) + reach)
        /// Whether what runs from `a` to `b` is clear of it or on it.
        func keeps(_ a: Map3DPoint, _ b: Map3DPoint) -> Bool {
            guard max(a.x, b.x) >= low.x, min(a.x, b.x) <= high.x, max(a.z, b.z) >= low.z, min(a.z, b.z) <= high.z else { return true }
            let steps = max(1, Int((b - a).length.rounded(.up)))
            return (0...steps).allSatisfy { step in
                let p = a + (b - a) * (Float(step) / Float(steps)), at = deck.place(p)
                guard at.along > 0, at.along < deck.length, abs(at.across) < reach else { return true }
                return deck.holds(p)
            }
        }
        func keeps(_ line: [Map3DPoint]) -> Bool { zip(line, line.dropFirst()).allSatisfy { keeps($0, $1) } }
        for spans in shared.samples(of: snapshot).edges {
            for span in spans where span.end > span.start && span.kind != .tunnel {
                guard keeps(span.line.map { point($0) + Self.lifted }) else { return false }
            }
        }
        // Nor does a station stand on it.
        return !snapshot.platforms.contains { platform in
            platform.structure != .tunnel && platform.points.contains { coordinate in
                let at = deck.place(point(coordinate))
                return at.along > 0 && at.along < deck.length && abs(at.across) < reach
            }
        }
    }

    /// Whether the whole of `line` (its rails) runs on a landmark's deck.
    func isOnRailDeck(_ line: [Map3DPoint]) -> Bool {
        guard let decks = state.landmarks.railDecks, !decks.isEmpty else { return false }
        return decks.contains { deck in line.allSatisfy(deck.holds) }
    }

    /// `line` (its rails) cut at the ends of the landmarks' decks it runs
    /// on, each part with whether it is on one and how far along `line` it
    /// starts (metres); `nil` where it runs on none.
    func cutAtRailDecks(_ line: [Map3DPoint]) -> [(line: [Map3DPoint], isOn: Bool, start: Float)]? {
        guard let decks = state.landmarks.railDecks, !decks.isEmpty, line.count > 1 else { return nil }
        for deck in decks {
            let places = line.map(deck.place)
            // A straight piece over it whose points stand past its ends too.
            guard zip(places, places.dropFirst()).contains(where: { a, b in
                max(a.along, b.along) > 1 && min(a.along, b.along) < deck.length - 1 && min(abs(a.across), abs(b.across)) <= PlacedRailDeck.side
            }) else { continue }
            var parts: [(line: [Map3DPoint], isOn: Bool, start: Float)] = []
            var travelled: Float = 0
            func add(_ a: Map3DPoint, _ b: Map3DPoint) {
                let isOn = deck.holds(a) && deck.holds(b), length = (b - a).length
                if let last = parts.last, last.isOn == isOn {
                    parts[parts.count - 1].line.append(b)
                } else {
                    parts.append(([a, b], isOn, travelled))
                }
                travelled += length
            }
            for index in 1..<line.count {
                let a = line[index - 1], b = line[index], from = places[index - 1].along, to = places[index].along
                let cuts = [0, deck.length].map { ($0 - from) / (to - from) }.filter { $0 > 0.001 && $0 < 0.999 }.sorted()
                let points = [a] + cuts.map { a + (b - a) * $0 } + [b]
                for (p, q) in zip(points, points.dropFirst()) { add(p, q) }
            }
            return parts.contains { $0.isOn } ? parts : nil
        }
        return nil
    }
}
