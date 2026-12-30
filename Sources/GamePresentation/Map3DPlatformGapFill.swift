import GameCore

/// Decision 2442: the strip between the trains and a station landmark's own
/// platform (``StationDeck``) that stands back from them, as high and of the
/// same colour as it: from where the edge of the game's platform would be to
/// where the model's begins.
///
/// Only along a platform the model has where it stands, cut for the trains:
/// nothing is laid where the reading found none, so none hangs in the air.
enum Map3DPlatformGapFill {
    /// The nearest a strip comes to a track's middle, metres.
    static let nearest: Float = 1.55
    /// The narrowest gap worth closing.
    static let narrowest: Float = 0.05
    /// How far from the track's middle the model's edge may be at both ends
    /// of a strip (Aso's 4.40 m; Tokuyama's 4.47 m is past it), and anywhere
    /// between them: the strip is no wider than the game's own platform
    /// (``Map3DScene/Builder/platformWidth``).
    static let farthest: Float = 4.45
    static let farthestBetween: Float = 4.70
    /// The least its floor runs in from the edge (``StationDeck/floor``):
    /// Hyugashi's 0.8 m is the foot of its glass wall, not a platform.
    static let shallowest: Float = 1
    /// Where the model's edge moves more than this between two samples it
    /// ends square there, rather than running askew.
    static let jump: Float = 0.3

    /// A strip along the rails: across from `inner` to `outer` at each point
    /// of `line`, metres from the track's middle.
    struct Strip: Equatable, Sendable {
        let line: [Map3DPoint]
        let inner: Float
        let outer: [Float]
    }

    /// The strips of `deck` beside the rails `line`, from `inner`. `tracks`:
    /// every track drawn near, for none to be under a strip.
    static func strips(of deck: StationDeck, line: [Map3DPoint], inner: Float, tracks: [(a: Map3DPoint, b: Map3DPoint)]) -> [Strip] {
        guard deck.floor >= shallowest, let path = Map3DStreetLife.Path(line) else { return [] }
        let inner = max(inner, nearest), step = Map3DStationDecks.step
        func at(_ index: Int) -> (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint) { path.at(Float(index) * step) }
        let edges = deck.modelEdge.enumerated().map { index, edge -> Float? in
            guard let edge, edge <= farthestBetween, Float(index) * step <= path.length + 0.01,
                  isClear(at(index), side: deck.side, from: inner, to: edge, tracks: tracks) else { return nil }
            return edge
        }
        var strips: [Strip] = [], first = 0
        while first < edges.count {
            guard edges[first] != nil else { first += 1; continue }
            var end = first
            while end + 1 < edges.count, edges[end + 1] != nil { end += 1 }
            // Its two ends no further out than the farthest.
            let near = (first...end).filter { edges[$0]! <= farthest }
            if let from = near.first, let to = near.last, Float(to - from) * step >= Map3DStationDecks.shortestRun {
                strips += pieces(edges[from...to].map { $0! }).filter { $0.contains { $0.edge > inner + narrowest } }.map { piece in
                    Strip(line: piece.map { at(from + $0.index).point }, inner: inner, outer: piece.map { max($0.edge, inner + 0.01) })
                }
            }
            first = end + 1
        }
        return strips
    }

    /// `edges` in stretches with no ``jump``, each stretch where there is one
    /// out to the farther of its two ends.
    private static func pieces(_ edges: [Float]) -> [[(index: Int, edge: Float)]] {
        var pieces: [[(index: Int, edge: Float)]] = [], piece = [(index: 0, edge: edges[0])]
        for (index, (edge, next)) in zip(edges, edges.dropFirst()).enumerated() {
            if abs(next - edge) <= jump {
                piece.append((index + 1, next))
            } else if next > edge {
                pieces.append(piece)
                piece = [(index, next), (index + 1, next)]
            } else {
                pieces.append(piece + [(index + 1, edge)])
                piece = [(index + 1, next)]
            }
        }
        return (pieces + [piece]).filter { $0.count > 1 }
    }

    /// Whether no track but the platform's own is within ``nearest`` of the
    /// strip across `at`.
    private static func isClear(_ at: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint), side: Float, from inner: Float, to edge: Float,
                                tracks: [(a: Map3DPoint, b: Map3DPoint)]) -> Bool {
        let from = at.point + at.right * (side * inner), to = at.point + at.right * (side * max(edge, inner))
        let steps = max(1, Int(((to - from).length / 0.5).rounded(.up)))
        return tracks.allSatisfy { track in
            guard min(abs(track.a.y - at.point.y), abs(track.b.y - at.point.y)) < Map3DStationDecks.sameLevel,
                  Map3DStationDecks.distance(at.point, track) >= 0.5 else { return true }
            return (0...steps).allSatisfy { Map3DStationDecks.distance(from + (to - from) * (Float($0) / Float(steps)), track) >= nearest }
        }
    }
}

extension Map3DScene.Builder {
    /// Decision 2442: `strips` beside `deck`, solid from its top down to the
    /// track's bed (on the ground, to the ground under it), closed all round;
    /// whether there was any. All of a platform's are in the chunk its middle
    /// (`middle`) is in, as the game's own is.
    @discardableResult
    mutating func addPlatformGapFill(_ strips: [Map3DPlatformGapFill.Strip], beside deck: StationDeck, raised: Bool, at middle: Map3DPoint) -> Bool {
        let depth = deck.top + Self.bedDrop
        for strip in strips {
            // Only the points its edges turn at.
            let side = deck.side, inner = Array(repeating: side * strip.inner, count: strip.line.count)
            let kept = Self.turns(of: strip.line, inner: inner, outer: strip.outer.map { side * $0 }, tolerance: 0.01)
            // ``platformHeight`` under its top, as a platform's line is.
            let line = kept.map { strip.line[$0] + Map3DPoint(0, deck.top - Self.platformHeight, 0) }
            let widths = kept.map { strip.outer[$0] - strip.inner }, shifts = kept.map { side * (strip.outer[$0] + strip.inner) / 2 }
            let halves = widths.map { $0 / 2 }
            let drops = raised ? nil : platformDrops(along: line, shifts: shifts, halves: halves, depth: depth)
            mesh(at: middle) { mesh in
                mesh.addRibbon(along: line, width: 0, lift: Self.platformHeight, depth: depth, top: deck.colour, side: deck.colour,
                               widths: widths, offsets: shifts, drops: drops)
                Self.addPlatformEnds(along: line, shifts: shifts, halves: halves, depth: depth, drops: drops, color: deck.colour, paint: nil, into: &mesh)
                guard raised else { return }
                // Seen from the street under a viaduct.
                let across = Map3DMesh.acrossDirections(line), foot = Map3DPoint(0, Self.platformHeight - depth, 0)
                let left = line.indices.map { line[$0] + across[$0] * (shifts[$0] - halves[$0]) + foot }
                let right = line.indices.map { line[$0] + across[$0] * (shifts[$0] + halves[$0]) + foot }
                for index in 0..<(line.count - 1) {
                    mesh.addQuad(left[index], left[index + 1], right[index + 1], right[index], color: Map3DColor.shaded(deck.colour, 0.6))
                }
            }
        }
        return !strips.isEmpty
    }
}
