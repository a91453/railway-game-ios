import Foundation
import GameCore

// Decision 1172: the company's wharves and marinas on the shore. A plot on
// the shore lies across the 64 m grid's edge between a water cell and the
// land beside it, whose drawn ground runs down to the water across the
// whole cell. Standing the whole layout on the ground at its middle, with
// a block of water of its own 0.3 m over that, left the boats over or
// under the map's water and the quay under the higher ground. So:
//
// - what floats (boats, floating piers) is on the map's own water, each
//   boat down by its waterline; where part of the layout's water half is
//   over land, a sheet of water over the highest ground there, walled
//   down to the lowest, is the harbour's basin;
// - what stands ashore is on a quay whose top is the highest ground under
//   it (decision 1162's way), and at least ``shoreFreeboard`` over the
//   water, its walls down under the lowest ground and the water;
// - a gangway from the quay down to each floating pier when the quay is
//   higher than the pier's deck;
// - from farther, the studio's far versions on the same quay and water.

extension Map3DScene.Builder.PlacedKitLayout {
    typealias Part = (model: Map3DModelPack.Model, x: Float, right: Float, lift: Float, angle: Float)
    /// A level rectangle of a layout: `x` ahead of its middle, `z` right.
    typealias Rectangle = (minX: Float, maxX: Float, minZ: Float, maxZ: Float)

    /// What a layout on the shore has besides its ``mesh``.
    struct Shore {
        /// What floats, the water at 0.
        var afloat: Map3DMesh
        /// From farther: what stands on the quay (its top at 0) and what
        /// floats (the water at 0).
        var far: Map3DMesh
        var farAfloat: Map3DMesh
        /// The quay and the water half.
        var quay: Rectangle
        var water: Rectangle
        /// Where a gangway leaves the quay's edge for a floating pier
        /// ahead of it: `x` the edge, `z` the pier's middle.
        var gangways: [(x: Float, z: Float)]
    }

    /// A layout on the shore: `ashore` on the quay (a lift over its top),
    /// `afloat` on the water (a lift over it: a boat's less its
    /// waterline), and the far versions of each.
    init(ashore: [Part], afloat: [Part], far: [Part], farAfloat: [Part], quay: Rectangle, water: Rectangle, gangways: [(x: Float, z: Float)]) {
        self.init(ashore, pad: nil, recolours: false)
        func laid(_ parts: [Part]) -> Map3DMesh {
            var builder = StationKitBuilder()
            for part in parts {
                builder.add(part.model, at: Map3DPoint(part.x, part.lift, part.right), angle: part.angle)
            }
            return builder.mesh
        }
        shore = Shore(afloat: laid(afloat), far: laid(far), farAfloat: laid(farAfloat), quay: quay, water: water, gangways: gangways)
    }

    /// How far a floating pier's deck is over the water, and the pier's
    /// origin (``Map3DCoastalKit/Part/floatingPontoon``'s connectors).
    static let pierDeck: Float = connector(.floatingPontoon, "deck") - connector(.floatingPontoon, "waterline")
    static func connector(_ part: Map3DCoastalKit.Part, _ name: String) -> Float {
        part.connectors.first { $0.name == name }?.position.z ?? 0
    }
    /// A kit part afloat at `x`, `right`: its origin its waterline under
    /// the water.
    static func afloat(_ part: Map3DCoastalKit.Part, _ x: Float, _ right: Float, _ angle: Float = 0) -> Part {
        (Map3DCoastalKit.model(for: part), x, right, -connector(part, "waterline"), angle)
    }
    static func ashore(_ part: Map3DCoastalKit.Part, _ x: Float, _ right: Float, _ angle: Float = 0) -> Part {
        (Map3DCoastalKit.model(for: part), x, right, 0, angle)
    }

    /// The wharf (22 m): the kit's fishing harbour as it lays it, its
    /// quay top and water both ``Map3DCoastalKit/quayTop`` there.
    static let wharf: Self = {
        typealias Kit = Map3DCoastalKit
        typealias Studio = Map3DCoastalRedesign
        let placements = Kit.placements(for: .fishingHarbor), extras = Kit.extras(for: .fishingHarbor)
        func part(_ placement: Kit.Placement, _ model: Map3DModelPack.Model? = nil) -> Part {
            (model ?? Kit.model(for: placement.part), placement.position.x, -placement.position.y, placement.position.z - Kit.quayTop, placement.angle)
        }
        func floats(_ placement: Kit.Placement) -> Bool { placement.part.connectors.contains { $0.name == "waterline" } }
        let boats = extras.map { Part($0.model, $0.position.x, -$0.position.y, $0.position.z - Kit.quayTop, $0.angle) }
        let farBoat = Studio.far[Studio.fishingBoatName]
        let farFloats = placements.filter(floats).compactMap { placement in
            Kit.farModel(for: placement.part).map { part(placement, $0) }
        }
        return Self(ashore: placements.filter { !floats($0) }.map { part($0) },
                    afloat: placements.filter(floats).map { part($0) } + boats,
                    far: placements.filter { $0.part == .auctionShelter }.compactMap { placement in
                        Studio.far[Studio.shelterName].map { part(placement, $0) }
                    },
                    farAfloat: farFloats + boats.compactMap { boat in farBoat.map { Part($0, boat.x, boat.right, boat.lift, boat.angle) } },
                    quay: (-10, 1, -10, 10), water: (1, 10, -10, 10),
                    gangways: placements.filter { $0.part == .floatingPontoon }.map { (1, -$0.position.y) })
    }()

    /// The marina (30 m): the studio's clubhouse and beacon tower on the
    /// quay, two floating piers out into the water, its sailing dinghies,
    /// a skiff and a motor dinghy moored along them.
    static let marina: Self = {
        typealias Studio = Map3DCoastalRedesign
        let piers: [Float] = [-6, 6]
        var floating = piers.flatMap { z in [Float(2.1), 6.3, 10.5].map { afloat(.floatingPontoon, $0, z) } }
        floating += [afloat(.rowingSkiff, 9.5, 3.5), afloat(.motorDinghy, 10.5, 8.6)]
        if let sailboat = Studio.sailboat {
            floating += [(4.5, -3.5), (9.5, -8.5), (5, 8.5)].map { Part(sailboat, $0.0, $0.1, -Studio.sailboatWaterline, 0) }
        }
        var standing = [ashore(.mooringBollard, -0.6, -2.6), ashore(.mooringBollard, -0.6, 2.6), ashore(.lifeRingStand, -1, 0),
                        ashore(.beaconTower, -2.5, -12.5), ashore(.kayakRack, -11, -7, .pi / 2), ashore(.campTable, -4.5, -2.0)]
        var far: [Part] = []
        if let clubhouse = Studio.clubhouse {
            standing.append((clubhouse, -8.5, 6, 0, 0))
            if let model = Studio.far[Studio.clubhouseName] { far.append((model, -8.5, 6, 0, 0)) }
        }
        if let model = Studio.far[Studio.towerName] { far.append((model, -2.5, -12.5, 0, 0)) }
        var farAfloat: [Part] = []
        if let farDinghy = Map3DCoastalKit.farModel(for: .motorDinghy) {
            farAfloat.append((farDinghy, 10.5, 8.6, -connector(.motorDinghy, "waterline"), 0))
        }
        return Self(ashore: standing, afloat: floating, far: far, farAfloat: farAfloat,
                    quay: (-15, 0, -15, 15), water: (0, 15, -15, 15), gangways: piers.map { (0, $0) })
    }()
}

extension Map3DScene.Builder {
    /// The least a quay's top is over its water, in metres: the kit's
    /// harbour's, and a floating pier's deck over the water.
    static let shoreFreeboard: Float = PlacedKitLayout.pierDeck
    /// How far over the highest ground under it a basin's water is.
    static let shoreBasinLift: Float = 0.03
    /// A gangway's width and thickness, and the least drop it is laid
    /// for, in metres; it runs ``shoreGangwayRun`` times its drop out, at
    /// least ``shoreGangwayLeast`` and no farther than a pier is long.
    static let shoreGangway: (width: Float, thickness: Float, least: Float) = (1.1, 0.08, 0.12)
    static let shoreGangwayRun: Float = 3
    static let shoreGangwayReach: (least: Float, most: Float) = (1.2, 3.6)

    /// Where a layout on the shore stands at `base`, facing `facing`: the
    /// water its boats float on, the basin's sheet if it needs one (part
    /// of its water half over land), its quay's top, and the lowest
    /// ground and water under each, read every 2 m or nearer.
    mutating func shoreLevels(_ shore: PlacedKitLayout.Shore, base: Map3DPoint, facing: Map3DPoint)
        -> (water: Float, basin: Bool, waterLow: Float, quay: Float, quayLow: Float) {
        let right = facing.cross(.up), cell = Double(Land.cellLength)
        // The water the scene draws (decision 1057: the world's own and
        // the whole map's), the world's own where no ground is levelled.
        let levels = levelling?.waterLevels, source = levelling?.waterSource, world = world
        func wet(_ row: Int, _ column: Int) -> Bool {
            if let levels, let source { return levels.level(row: row, column: column, of: source) != nil }
            return world.isWater(row: row, column: column)
        }
        func read(_ rectangle: PlacedKitLayout.Rectangle, _ builder: inout Self) -> (high: Float, low: Float, dry: Bool) {
            let columns = max(1, Int(((rectangle.maxX - rectangle.minX) / 2).rounded(.up)))
            let rows = max(1, Int(((rectangle.maxZ - rectangle.minZ) / 2).rounded(.up)))
            var high = -Float.infinity, low = Float.infinity, dry = false
            for column in 0...columns {
                for row in 0...rows {
                    // A hair inside the rectangle, so its edge on the
                    // grid's reads the cell it is in.
                    let x = rectangle.minX + (rectangle.maxX - rectangle.minX) * min(max(Float(column) / Float(columns), 0.001), 0.999)
                    let z = rectangle.minZ + (rectangle.maxZ - rectangle.minZ) * min(max(Float(row) / Float(rows), 0.001), 0.999)
                    let point = base + facing * x + right * z
                    let height = builder.drawnGround(x: point.x, z: point.z)
                    high = max(high, height)
                    low = min(low, height)
                    let worldX = builder.originX + Double(point.x) * Self.metre, worldY = builder.originY + Double(point.z) * Self.metre
                    if !wet(Int((worldY / cell).rounded(.down)), Int((worldX / cell).rounded(.down))) { dry = true }
                }
            }
            return (high, low, dry)
        }
        let wet = read(shore.water, &self), land = read(shore.quay, &self)
        let water = wet.high + (wet.dry ? Self.shoreBasinLift : 0)
        return (water, wet.dry, wet.low, max(land.high, water + Self.shoreFreeboard), min(land.low, wet.low))
    }

    /// Draws `layout` on the shore at `base`, its water half towards
    /// `facing`: the quay and (if it needs one) the basin at every
    /// distance, close up the models and the gangways, from farther the
    /// far versions.
    mutating func addShoreLayout(_ layout: PlacedKitLayout, _ shore: PlacedKitLayout.Shore, base: Map3DPoint, facing: Map3DPoint) {
        let levels = shoreLevels(shore, base: base, facing: facing), right = facing.cross(.up)
        func foot(_ height: Float) -> Map3DPoint { Map3DPoint(base.x, height, base.z) }
        func slab(_ rectangle: PlacedKitLayout.Rectangle, top: Float, bottom: Float, colour: UInt32, to mesh: inout Map3DMesh) {
            let middle = foot(bottom) + facing * ((rectangle.minX + rectangle.maxX) / 2) + right * ((rectangle.minZ + rectangle.maxZ) / 2)
            mesh.addBox(base: middle, forward: facing, length: rectangle.maxX - rectangle.minX, width: rectangle.maxZ - rectangle.minZ,
                        height: top - bottom, top: colour, side: colour)
        }
        mesh(at: base) { mesh in
            slab(shore.quay, top: levels.quay, bottom: levels.quayLow - LandmarkMesh.plinthTuck, colour: Map3DPalette.concrete, to: &mesh)
            if levels.basin {
                slab(shore.water, top: levels.water, bottom: levels.waterLow - LandmarkMesh.plinthTuck, colour: Map3DPalette.water, to: &mesh)
            }
        }
        target = .close
        let deck = levels.water + PlacedKitLayout.pierDeck, drop = levels.quay - deck
        mesh(at: base) { mesh in
            mesh.append(layout.mesh, at: foot(levels.quay), forward: facing)
            mesh.append(shore.afloat, at: foot(levels.water), forward: facing)
            guard drop > Self.shoreGangway.least else { return }
            let reach = min(max(drop * Self.shoreGangwayRun, Self.shoreGangwayReach.least), Self.shoreGangwayReach.most)
            for gangway in shore.gangways {
                Self.addGangway(to: &mesh, from: foot(levels.quay) + facing * (gangway.x - 0.3) + right * gangway.z,
                                to: foot(deck) + facing * (gangway.x + reach) + right * gangway.z, right: right)
            }
        }
        for level in [Target.standIn, .far] {
            target = level
            mesh(at: base) { mesh in
                mesh.append(shore.far, at: foot(levels.quay), forward: facing)
                mesh.append(shore.farAfloat, at: foot(levels.water), forward: facing)
            }
        }
        target = .base
    }

    /// A gangway's plank from `top` on the quay down to `bottom` on a
    /// pier's deck, ``shoreGangway`` wide across `right`, in timber.
    static func addGangway(to mesh: inout Map3DMesh, from top: Map3DPoint, to bottom: Map3DPoint, right: Map3DPoint) {
        let half = right * (shoreGangway.width / 2), under = Map3DPoint(0, shoreGangway.thickness, 0), colour = Map3DPalette.timber
        // Its upper face a little over the quay and the deck, its lower
        // on them.
        let a = top - half + under, b = top + half + under, c = bottom + half + under, d = bottom - half + under
        let upper = [a, b, c, d], lower = [a - under, b - under, c - under, d - under]
        let middle = (top + bottom) * 0.5 + under * 0.5
        func face(_ corners: [Map3DPoint]) {
            guard let normal = (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized else { return }
            let centre = corners.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(corners.count))
            mesh.addFacet(normal.dot(centre - middle) >= 0 ? corners : corners.reversed(), color: colour)
        }
        face(upper)
        face(lower)
        for index in 0..<4 {
            let next = (index + 1) % 4
            face([upper[index], upper[next], lower[next], lower[index]])
        }
    }
}
