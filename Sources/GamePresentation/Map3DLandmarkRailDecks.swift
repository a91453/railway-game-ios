import Foundation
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

    /// The height `system`'s track on OpenStreetMap's way `way` is laid at,
    /// metres, where a landmark carries it. Decision 2236: Sky Gate Bridge R
    /// only JR's, not Nankai's, which had a viaduct of its own beside it;
    /// decision 2305: both, on its one pair of tracks (a line laid beside the
    /// bridge all the same takes no height of its,
    /// ``RealLineLaying/laysSharedTrack(of:)``).
    static func trackLevel(ofWay way: Int, system: String) -> Double? {
        if way == Map3DSkyGateBridge.way { return Map3DSkyGateBridge.systems.contains(system) ? Map3DSkyGateBridge.trackLevel : nil }
        return all.first { $0.way == way }?.trackLevel
    }
}

extension Map3DScene.Builder {
    /// Decision 2162: a landmark's rail deck where it stands in the scene.
    struct PlacedRailDeck: Sendable, Equatable {
        let landmark: String
        /// Its middle, on level ground: its two ends and (decision 2236) the
        /// joints between them where it bends.
        let line: [Map3DPoint]
        /// How far along it each of ``line`` is, metres.
        let starts: [Float]
        /// Where its rails' tops are.
        let rails: Float
        /// Decision 2236: the model's own floor under the bed, for a deck
        /// whose rails run higher over it than the bed is deep; `nil` for a
        /// deck with its ballast modelled.
        let floor: Float?
        /// How far to the side of its middle track may be and still run on it
        /// (metres): its nodes are rounded to the game's units and thinned in
        /// drawing; decision 2236: a deck of two tracks, between its barriers.
        let side: Float
        /// How far to the side of its middle no other track may run: its
        /// piers' ice noses, or its road's edge and a train's (metres).
        let clear: Float
        /// Decision 2236: how far before its beginning the real line comes to
        /// it on a viaduct (metres), where the game's rules, under
        /// ``TrackSectionRules/highestFill`` over the ground, make its track an
        /// embankment as wide as the roads beside it.
        let approach: Float

        init(landmark: String, line: [Map3DPoint], rails: Float, floor: Float? = nil, side: Float = 0.6, clear: Float = 13, approach: Float = 0) {
            self.landmark = landmark
            self.line = line
            self.rails = rails
            self.floor = floor
            self.side = side
            self.clear = clear
            self.approach = approach
            starts = zip(line, line.dropFirst()).reduce(into: [0]) { $0.append($0[$0.count - 1] + ($1.1 - $1.0).length) }
        }

        var length: Float { starts[starts.count - 1] }

        /// How far along the deck from its beginning `p` is, and how far to
        /// the left of its middle.
        func place(_ p: Map3DPoint) -> (along: Float, across: Float) {
            var best: (off: Float, along: Float, across: Float)?
            let last = line.count - 2
            for index in 0...last {
                let from = line[index], length = starts[index + 1] - starts[index], way = (line[index + 1] - from) * (1 / length)
                let d = Map3DPoint(p.x - from.x, 0, p.z - from.z)
                let along = d.dot(way), across = d.x * way.z - d.z * way.x
                // Past a bend's joint, as far off as the joint is.
                let kept = min(max(along, index == 0 ? -.infinity : 0), index == last ? .infinity : length)
                let off = kept == along ? abs(across) : hypot(along - kept, across)
                if off < best?.off ?? .infinity { best = (off, starts[index] + kept, across < 0 ? -off : off) }
            }
            return (best?.along ?? 0, best?.across ?? 0)
        }

        /// The level point `along` metres from its beginning, `across` to the
        /// left of its middle; at a bend, on the line that halves it.
        func point(along: Float, across: Float) -> Map3DPoint {
            let last = line.count - 2
            var index = 0
            while index < last, along > starts[index + 1] { index += 1 }
            func way(_ index: Int) -> Map3DPoint { (line[index + 1] - line[index]) * (1 / (starts[index + 1] - starts[index])) }
            func left(_ joint: Int) -> Map3DPoint {
                let after = way(min(joint, last)), both = way(max(joint - 1, 0)) + after, along = both * (1 / both.length)
                return Map3DPoint(along.z, 0, -along.x) * (1 / along.dot(after))
            }
            let share = (along - starts[index]) / (starts[index + 1] - starts[index])
            let a = line[index] + left(index) * across, b = line[index + 1] + left(index + 1) * across
            return a + (b - a) * share
        }

        /// Whether `p`, a point of the drawn rails, is on its deck.
        func holds(_ p: Map3DPoint) -> Bool {
            guard abs(p.y - rails) <= Self.gap else { return false }
            let at = place(p)
            return at.along >= -Self.end && at.along <= length + Self.end && abs(at.across) <= side
        }

        /// How far past its ends, and over or under its rails, track may be
        /// and still run on it (metres).
        static let end: Float = 0.6, gap: Float = 0.12
        /// How far under its rails' tops its sleepers are: over the model's
        /// ballast by enough not to flicker with it from afar (metres).
        static let bed: Float = 0.08
    }

    /// Decision 2162: the rail decks of the landmarks that stand in the scene,
    /// asked once, of the whole network, so every block of chunks agrees.
    mutating func railDecks(_ snapshot: RailwaySnapshot?, frame: RealWorldFrame) -> [PlacedRailDeck] {
        if let held = state.landmarks.railDecks { return held }
        var placed = Map3DLandmarkRegistry.landmarks.compactMap { landmark -> PlacedRailDeck? in
            guard let deck = landmark.railDeck else { return nil }
            let middle = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            guard contains(x: middle.x, y: middle.y) else { return nil }
            let ends = [deck.from, deck.to].map { end -> Map3DPoint in
                let at = frame.worldPosition(latitude: end.latitude, longitude: end.longitude)
                return point(x: at.x, y: at.y, height: 0)
            }
            let found = PlacedRailDeck(landmark: landmark.id, line: ends, rails: deck.foot + deck.rail)
            return snapshot.map { stands(found, under: $0) } ?? true ? found : nil
        }
        // Decision 2236: and Sky Gate Bridge R's, wherever any of it is near.
        let skyGate = skyGateBridge(frame: frame).line
        if reaches(skyGate, within: Float(Map3DBaseMap.bridgeReach)) {
            typealias Bridge = Map3DSkyGateBridge
            let deck = PlacedRailDeck(landmark: Bridge.id, line: skyGate, rails: Bridge.rail, floor: Bridge.floor, side: 5.2, clear: Bridge.half + 2,
                                      approach: Bridge.approach)
            if snapshot.map({ stands(deck, under: $0) }) ?? true { placed.append(deck) }
        }
        state.landmarks.railDecks = placed
        return placed
    }

    /// Whether every track of `snapshot` by `deck`, but a tunnel's, runs on it.
    private func stands(_ deck: PlacedRailDeck, under snapshot: RailwaySnapshot) -> Bool {
        let reach = deck.clear, xs = deck.line.map(\.x), zs = deck.line.map(\.z)
        let low = Map3DPoint(xs.min()! - reach, 0, zs.min()! - reach), high = Map3DPoint(xs.max()! + reach, 0, zs.max()! + reach)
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

    /// The landmark's deck the whole of `line` (its rails) runs on, if any.
    func railDeck(under line: [Map3DPoint]) -> PlacedRailDeck? {
        guard let decks = state.landmarks.railDecks, !decks.isEmpty else { return nil }
        return decks.first { deck in line.allSatisfy(deck.holds) }
    }

    /// Whether the whole of `line` (its rails) runs on a landmark's deck.
    func isOnRailDeck(_ line: [Map3DPoint]) -> Bool { railDeck(under: line) != nil }

    /// Decision 2236: whether `line` (its rails), on an embankment by the
    /// game's rules, is a landmark's viaduct up to its deck
    /// (``PlacedRailDeck/approach``).
    func isBeforeRailDeck(_ line: [Map3DPoint], kind: TrackSectionKind) -> Bool {
        guard kind == .embankment, let decks = state.landmarks.railDecks else { return false }
        return decks.contains { deck in
            deck.approach > 0 && line.allSatisfy { p in
                let at = deck.place(p)
                return at.along >= -deck.approach && at.along <= PlacedRailDeck.end && abs(at.across) <= deck.clear + deck.side
            }
        }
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
                max(a.along, b.along) > 1 && min(a.along, b.along) < deck.length - 1 && min(abs(a.across), abs(b.across)) <= deck.side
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
