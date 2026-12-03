import Foundation

/// Decision 1109: Ocean Park's cable car (海洋公園纜車), from the Waterfront
/// station (``Map3DOceanParkCableStationLower``) up over Nam Long Shan to
/// the Summit (``Map3DOceanParkCableStationUpper``), on the Hong Kong map:
/// the studio's towers (`hk-ocean-park-cable-tower`) where OpenStreetMap
/// maps the line's 17, each as tall as the ground under its two spans
/// needs, the rope's loop hung between them a little sagged and round
/// the two stations' 10 m wheels, and the studio's cabins
/// (`hk-ocean-park-gondola`) riding it on the wall clock, up on one rope
/// and down on the other; still with Reduce Motion. Laid once with the
/// scene (``Map3DScene/Builder/addOceanParkCableway(frame:)``), drawn each
/// frame round the camera (``add(to:pack:eye:second:reach:)``). It is
/// scenery: no player runs it and no passenger rides it.
public struct Map3DOceanParkCableway: Equatable, Sendable {
    /// One tower: its foot, its height and the way its crossarm points.
    public struct Tower: Equatable, Sendable {
        public let foot: Map3DPoint
        public let height: Float
        public let across: Map3DPoint
    }

    /// The rope's loop, closed (its last point back to its first): the
    /// cabins' clamps ride it.
    let loop: [Map3DPoint]
    /// Each loop point's metres along it from the first; one more, the
    /// whole loop's length, at the end.
    let along: [Float]
    let towers: [Tower]

    public init() {
        self.init(loop: [], towers: [])
    }

    init(loop: [Map3DPoint], towers: [Tower]) {
        self.loop = loop
        self.towers = towers
        var metres: [Float] = [0]
        for i in loop.indices { metres.append(metres[i] + (loop[(i + 1) % loop.count] - loop[i]).length) }
        along = loop.isEmpty ? [] : metres
    }

    public var isEmpty: Bool { loop.isEmpty }
    var length: Float { along.last ?? 0 }

    // MARK: - The line

    /// The towers' middles, metres along the straight line from the lower
    /// station's middle to the upper's: OpenStreetMap's tower nodes of its
    /// two cable lines (ways 92241263, 92241275), the middle between each
    /// pair, which lie within 4 m of that line.
    static let towerMetres: [Float] = [
        50.1, 177.1, 216.6, 244.9, 390.1, 433.2, 474.5, 522.6, 607.0, 643.1, 763.7, 842.9, 1016.0, 1041.6, 1148.5, 1283.7, 1434.0,
    ]
    /// The rope over a station's foot, round its wheel (the studio's 8 m),
    /// and the wheel's radius, half the distance between the two ropes.
    static let stationRope: Float = 8
    static let wheelRadius: Float = 5
    /// The rope under a tower's top (the studio's sheaves, `H - 0.68`).
    static let ropeUnderTop: Float = 0.68
    /// The heights its towers come in, metres: the studio's 20 m one
    /// stretched below its head (``towerModel(height:far:)``).
    static let towerHeights: [Float] = [12, 16, 20, 25, 30, 35, 42, 50]
    /// How far the rope stays over the ground between towers: the cabin's
    /// 4 m under it and some 6 m clear over the trees on the hill.
    static let clearance: Float = 10
    /// Within this of a station's middle, the rope comes down to its
    /// wheel and asks no clearance.
    static let stationReach: Float = 20
    /// The longest piece of rope drawn straight, metres.
    static let ropePiece: Float = 20
    /// The cabins' spacing on the loop and their speed (the real line's
    /// some 250 cabins on its 3 km loop, 3 m/s).
    static let cabinSpacing: Float = 12
    static let speed: Double = 3

    /// Within this of the eye (``Map3DCoaches``'s stop reaches, decision
    /// 417's `reach` bringing it nearer) a tower is whole, within the far
    /// reach its far model, beyond nothing; the rope within
    /// ``Map3DCableways/farReach``; the cabins, which have no far model,
    /// within ``cabinReach``, at most ``mostCabins`` of them, the nearest.
    static let nearReach: Float = Map3DCoaches.stopNearReach
    static let farReach: Float = Map3DCoaches.stopFarReach
    static let cabinReach: Float = 800
    static let mostCabins = 80

    /// Lays the line from the lower station's rope point `lower` to the
    /// upper's `upper` (their middles, each ``stationRope`` over its
    /// foot), its towers' feet on `ground`.
    static func laid(lower: Map3DPoint, upper: Map3DPoint, ground: (Float, Float) -> Float) -> Map3DOceanParkCableway? {
        guard let d = Map3DPoint(upper.x - lower.x, 0, upper.z - lower.z).normalized else { return nil }
        let left = Map3DPoint(d.z, 0, -d.x)
        let span = Map3DPoint(upper.x - lower.x, 0, upper.z - lower.z).length
        let feet: [Map3DPoint] = towerMetres.filter { $0 < span - stationReach }.map { metres in
            let at = lower + d * metres
            // On the lowest ground under its 4.5 m base.
            let low = [(0, 0), (-1, -1), (1, -1), (1, 1), (-1, 1)].map { ground(at.x + Float($0.0) * 2.3, at.z + Float($0.1) * 2.3) }.min()!
            return Map3DPoint(at.x, low, at.z)
        }
        let heights = towerHeights(lower: lower, upper: upper, feet: feet, left: left, ground: ground)
        let supports = [lower] + zip(feet, heights).map { Map3DPoint($0.x, $0.y + $1 - ropeUnderTop, $0.z) } + [upper]
        func lane(_ side: Float) -> [Map3DPoint] {
            var points: [Map3DPoint] = []
            for k in 0..<(supports.count - 1) {
                let a = supports[k] + left * (side * wheelRadius), b = supports[k + 1] + left * (side * wheelRadius)
                let flat = Map3DPoint(b.x - a.x, 0, b.z - a.z).length
                let pieces = max(1, Int((flat / ropePiece).rounded(.up)))
                points += Map3DCableCar.ropePoints(from: a, to: b, sag: flat * Map3DCableways.sagShare, segments: pieces).dropLast()
            }
            return points
        }
        /// Round the wheel at `middle`, from `from` (a unit way from its
        /// middle) through `beyond` to the other side, its points `steps`
        /// (eighths of the half turn).
        func wheel(_ middle: Map3DPoint, from: Map3DPoint, beyond: Map3DPoint, steps: ClosedRange<Int>) -> [Map3DPoint] {
            steps.map { i in
                let t = Float(i) * Float.pi / 8
                return middle + (from * cosf(t) + beyond * sinf(t)) * wheelRadius
            }
        }
        // Up on the rope to the right of the way up, round the summit's
        // wheel, down on the other and round the waterfront's.
        // (Each lane leaves out its point at the upper wheel, which the
        // wheel's half turn begins and ends with; the lower wheel's ends
        // are the lanes' first points.)
        let up = lane(-1), down = Array(lane(1).reversed())
        let loop = up + wheel(upper, from: left * -1, beyond: d, steps: 0...8) + down + wheel(lower, from: left, beyond: d * -1, steps: 1...7)
        let towers = zip(feet, heights).map { Tower(foot: $0, height: $1, across: left) }
        return Map3DOceanParkCableway(loop: loop, towers: towers)
    }

    /// Each tower's height: as short as it may be, raised until the rope
    /// over its spans is ``clearance`` over the ground under both ropes,
    /// then the next of ``towerHeights``.
    static func towerHeights(lower: Map3DPoint, upper: Map3DPoint, feet: [Map3DPoint], left: Map3DPoint,
                             ground: (Float, Float) -> Float) -> [Float] {
        let lowest = towerHeights.first!, highest = towerHeights.last!
        var heights = [Float](repeating: lowest, count: feet.count)
        for _ in 0..<16 {
            var raised = false
            let supports = [lower] + zip(feet, heights).map { Map3DPoint($0.x, $0.y + $1 - ropeUnderTop, $0.z) } + [upper]
            for k in 0..<(supports.count - 1) {
                let a = supports[k], b = supports[k + 1]
                let flat = Map3DPoint(b.x - a.x, 0, b.z - a.z).length
                let sag = flat * Map3DCableways.sagShare
                let samples = max(2, Int(flat / 6))
                var worst: (short: Float, share: Float) = (0, 0)
                for i in 1..<samples {
                    let s = Float(i) / Float(samples)
                    let p = a + (b - a) * s + Map3DPoint(0, -4 * sag * s * (1 - s), 0)
                    guard Map3DPoint(p.x - lower.x, 0, p.z - lower.z).length > stationReach,
                          Map3DPoint(p.x - upper.x, 0, p.z - upper.z).length > stationReach else { continue }
                    for side: Float in [-1, 1] {
                        let q = p + left * (side * wheelRadius)
                        let short = ground(q.x, q.z) + clearance - p.y
                        if short > worst.short { worst = (short, s) }
                    }
                }
                guard worst.short > 0.05 else { continue }
                // Raise the towers at its ends (a station stays): both by
                // as much, or the one by as much as its share needs.
                let first = k - 1, last = k < feet.count ? k : -1
                switch (first >= 0, last >= 0) {
                case (true, true):
                    heights[first] += worst.short
                    heights[last] += worst.short
                case (false, true):
                    heights[last] += worst.short / max(worst.share, 0.2)
                case (true, false):
                    heights[first] += worst.short / max(1 - worst.share, 0.2)
                case (false, false):
                    continue
                }
                raised = true
            }
            heights = heights.map { min($0, highest) }
            if !raised { break }
        }
        return heights.map { height in towerHeights.first { $0 >= height - 0.01 } ?? highest }
    }

    // MARK: - Models

    /// The cabins' roof colours, in turn round the loop: the studio's red,
    /// and the yellow and blue the line's cabins also wear.
    static let roofs: [(name: String, colour: UInt32)] = [
        ("red", Map3DPalette.lantern), ("yellow", Map3DPalette.platformEdge), ("blue", Map3DPalette.canopy),
    ]

    /// wallWhite, roofRed, roofTeal, steel: the studio's cabin and tower.
    static func palette(roof: UInt32 = Map3DPalette.lantern) -> [UInt32] {
        [Map3DPalette.tileWhite, roof, Map3DPalette.templeTeal, Map3DPalette.steel]
    }

    static func cabinName(_ roof: Int) -> String { "hk-ocean-park-gondola-" + roofs[roof].name }
    static func towerName(height: Float, far: Bool) -> String {
        "hk-ocean-park-cable-tower-\(Int(height))" + (far ? "-far" : "")
    }

    /// Its models, after the reindeer and before the route bus: the
    /// cabin in each roof colour, and each tower height, near and far.
    static var drawn: [Map3DModelPack.Model] {
        roofs.indices.compactMap(cabinModel) + towerHeights.flatMap { height in [false, true].compactMap { towerModel(height: height, far: $0) } }
    }

    static func cabinModel(_ roof: Int) -> Map3DModelPack.Model? {
        guard let bytes = bytes(of: "hk-ocean-park-gondola") else { return nil }
        return Map3DRedCommuter.decodedMesh(bytes, named: cabinName(roof), palette: palette(roof: roofs[roof].colour))
    }

    /// The studio's 20 m tower made `height` tall: its head (from 17 m
    /// up) moved up as one, the legs under it stretched, as the studio's
    /// `--height` builds its 12, 20 and 35 m ones; in centimetres, which
    /// reach 327 m.
    static func towerModel(height: Float, far: Bool) -> Map3DModelPack.Model? {
        guard var bytes = bytes(of: "hk-ocean-park-cable-tower" + (far ? "-far" : "")), bytes.count >= 2 else { return nil }
        let head: Float = 17, studio: Float = 20
        let count = Int(UInt16(bytes[0]) | UInt16(bytes[1]) << 8)
        guard bytes.count >= 2 + count * 6 else { return nil }
        for v in 0..<count {
            for axis in 0..<3 {
                let at = 2 + v * 6 + axis * 2
                var metres = Float(Int16(bitPattern: UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8)) / 1000
                if axis == 2 { metres = metres >= head ? metres + height - studio : metres * (height - 3) / head }
                let cm = UInt16(bitPattern: Int16((metres * 100).rounded()))
                bytes[at] = UInt8(cm & 0xFF)
                bytes[at + 1] = UInt8(cm >> 8)
            }
        }
        return Map3DRedCommuter.decodedMesh(bytes, named: towerName(height: height, far: far), palette: palette(), perMetre: 100)
    }

    static func bytes(of name: String) -> [UInt8]? {
        guard let text = Map3DOceanParkCableCar.encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters)
        else { return nil }
        return [UInt8](data)
    }

    // MARK: - Each frame

    /// The point `metres` along the loop and the way it runs there.
    func point(at metres: Float) -> (point: Map3DPoint, forward: Map3DPoint) {
        var low = 0, high = loop.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if along[mid] <= metres { low = mid } else { high = mid - 1 }
        }
        let a = loop[low], b = loop[(low + 1) % loop.count]
        let t = min(max((metres - along[low]) / max(along[low + 1] - along[low], 0.001), 0), 1)
        return (a + (b - a) * t, (b - a).normalized ?? Map3DPoint(1, 0, 0))
    }

    /// Adds what is seen from `eye` to `frame`: the towers, the rope and
    /// the cabins where they are at `second` (wall-clock seconds; one
    /// fixed second for Reduce Motion). Nothing when the pack lacks the
    /// models.
    public func add(to frame: inout Map3DTrains.Frame, pack: Map3DModelPack, eye: Map3DPoint, second: Double, reach: Float = 1) {
        guard !isEmpty, let rope = pack.index(of: "cablecar-rope") else { return }
        let cabins = Self.roofs.indices.compactMap { pack.index(of: Self.cabinName($0)) }
        guard cabins.count == Self.roofs.count else { return }
        for tower in towers {
            let away = (tower.foot - eye).length
            guard away < Self.farReach else { continue }
            let far = away >= Self.nearReach * reach
            guard let model = pack.index(of: Self.towerName(height: tower.height, far: far)) else { continue }
            frame.instances.append(.prop(model, at: tower.foot, forward: tower.across, scale: 1, tint: 0xFFFFFF))
        }
        for i in loop.indices {
            let a = loop[i], b = loop[(i + 1) % loop.count]
            guard ((a + b) * 0.5 - eye).length < Map3DCableways.farReach, let x = (b - a).normalized else { continue }
            let left = Map3DPoint(x.z, 0, -x.x).normalized ?? Map3DPoint(0, 0, 1)
            frame.instances.append(Map3DCableways.rope(rope, from: a, to: b, left: left))
        }
        let count = Int(length / Self.cabinSpacing)
        guard count > 0 else { return }
        let spacing = length / Float(count)
        let moved = Float((second * Self.speed).truncatingRemainder(dividingBy: Double(length)))
        var seen: [(away: Float, instance: Map3DInstance)] = []
        for number in 0..<count {
            var metres = moved + Float(number) * spacing
            if metres >= length { metres -= length }
            let at = point(at: metres)
            let away = (at.point - eye).length
            guard away < Self.cabinReach * reach else { continue }
            // Its arm bulges out, away from the loop's middle: to the right
            // of the way it runs.
            let outward = Map3DPoint(-at.forward.z, 0, at.forward.x)
            seen.append((away, .prop(cabins[number % cabins.count], at: at.point, forward: outward, scale: 1, tint: 0xFFFFFF)))
        }
        if seen.count > Self.mostCabins { seen.sort { $0.away < $1.away } }
        frame.instances += seen.prefix(Self.mostCabins).map(\.instance)
    }
}

extension Map3DScene.Builder {
    /// Decision 1109: Ocean Park's cable car, laid when both its stations
    /// stand (``LandmarkState/placedGround``), after the landmarks.
    mutating func addOceanParkCableway(frame: RealWorldFrame?) -> Map3DOceanParkCableway {
        let lower = Map3DOceanParkCableStationLower.registration, upper = Map3DOceanParkCableStationUpper.registration
        guard let frame, let lowGround = state.landmarks.placedGround[lower.id], let highGround = state.landmarks.placedGround[upper.id]
        else { return Map3DOceanParkCableway() }
        func rope(_ station: Map3DLandmarkRegistration, _ ground: Float) -> Map3DPoint {
            let place = frame.worldPosition(latitude: station.latitude, longitude: station.longitude)
            let middle = point(x: place.x, y: place.y, height: 0)
            return Map3DPoint(middle.x, ground + Map3DOceanParkCableway.stationRope, middle.z)
        }
        let ends = (rope(lower, lowGround), rope(upper, highGround))
        return Map3DOceanParkCableway.laid(lower: ends.0, upper: ends.1) { x, z in self.drawnGround(x: x, z: z) } ?? Map3DOceanParkCableway()
    }
}
