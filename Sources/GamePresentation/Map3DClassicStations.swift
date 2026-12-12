import Foundation
import Map3DMeshData

/// Decision 1337: Zhuifen's 1922 timber station on the Coast Line, from
/// the local studio (revision 2 of the three classic timber stations;
/// lessons in the studio's `tw-stations-zhuifen-baoan-jiji` file), in
/// place of the kit's `coastTimber` building: cream walls over a dark
/// boarded dado, a dark tiled gable roof along the platforms, the cross
/// gable with its round window over the platform side, a long lean-to on
/// braced posts front and back, its fascia a dark brick red (no
/// lettering). 20.4 × 11.5 × 7.2 m, OpenStreetMap's outline.
enum Map3DZhuifenStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// wallCream, woodDark, verandaMetal, verandaEdge, ridgeGrey,
    /// roofTile, paneSky, entryDark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.limestoneWarm, Map3DPalette.timberSiding, Map3DPalette.concrete, Map3DPalette.heritageBrick,
        Map3DPalette.roofSlate, Map3DPalette.slateRoofTile, Map3DPalette.paneSky, Map3DPalette.tymetroDark,
    ]
    static var encoded: [String: String] { Map3DMeshData.Map3DZhuifenStationMesh.encoded }
}

/// Decision 1337: Bao'an's 1909 timber station in Tainan, from the same
/// studio ticket, in place of the kit's `baoan` building: the low white
/// boarded hall under its dark hip-and-gable roof, the skirt roof below
/// the eaves (deep over the platform side, on six white posts), the
/// gabled porch at the front, the lean-to at one end. 21.1 × 9.1 × 6.8 m.
enum Map3DBaoanStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// wallWhite, trimWhite, verandaRoof, plinthGrey, frameDark, roofTile,
    /// paneSky, entryDark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.terrazzo, Map3DPalette.tileWhite, Map3DPalette.roofSlate, Map3DPalette.concrete,
        Map3DPalette.commDarkRoof, Map3DPalette.slateRoofTile, Map3DPalette.paneSky, Map3DPalette.tymetroDark,
    ]
    static var encoded: [String: String] { Map3DMeshData.Map3DBaoanStationMesh.encoded }
}

/// Decision 1337: Jiji's station on the Jiji Line (1930, rebuilt after the
/// 1999 earthquake), from the same studio ticket, in place of the kit's
/// `jiji` building: the pale boarded hall under its dark gable roof, its
/// gables grey-blue, a grey veranda roof all round on pale posts with
/// forked braces and warm ochre feet, the small gable over the way in, the
/// low annex at the west end. 24.8 × 13.0 × 6.6 m.
enum Map3DJijiStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// wallPale, postPale, plinthWarm, gableBlue, verandaMetal, roofTile,
    /// paneSky, entryDark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.thirdRailCover, Map3DPalette.bridge,
        Map3DPalette.trackPad, Map3DPalette.slateRoofTile, Map3DPalette.paneSky, Map3DPalette.tymetroDark,
    ]
    static var encoded: [String: String] { Map3DMeshData.Map3DJijiStationMesh.encoded }
}

extension Map3DStudioStation {
    /// Decision 1337: whether the kit's recipe for the station keeps its
    /// forecourt, its fence, trees and name boards round the studio's
    /// building (``StationKitBuilder/classicStation(_:back:)``), rather
    /// than the building standing alone.
    var keepsKitForecourt: Bool {
        self == .zhuifen || self == .baoan || self == .jiji
    }

    /// The studio's building for the kit's `profile`, if it has one that
    /// keeps the kit's forecourt.
    init?(classic profile: Map3DStationKit.Profile) {
        switch profile {
        case .coastTimber: self = .zhuifen
        case .baoan: self = .baoan
        case .jiji: self = .jiji
        default: return nil
        }
    }
}

extension StationKitBuilder {
    /// Decision 1337: `station`'s studio building with its platform side
    /// (the model's +y end) on x `back`, towards −x, and round it what the
    /// kit's recipe had besides the building: the forecourt's palm, trees,
    /// planters and monument, the fence and pots before the platforms,
    /// the name boards. Each is placed by the studio model's own walls and
    /// eaves (model coordinates: x along the platforms, +y towards them,
    /// z up), standing on the ground, clear of its posts and eaves.
    mutating func classicStation(_ station: Map3DStudioStation, back: Float) {
        guard let model = station.model() else { return }
        studioStation(station, back: back)
        let line = model.maximum.y, ground: Float = 0.25
        // The kit's x across the platforms for the model's y, its z for the model's x.
        func x(_ y: Float) -> Float { back + line - y }
        func z(_ x: Float) -> Float { -x }
        switch station {
        case .zhuifen: zhuifenGrounds(x: x, z: z, ground: ground)
        case .baoan: baoanGrounds(x: x, z: z, ground: ground)
        case .jiji: jijiGrounds(x: x, z: z, ground: ground)
        default: break
        }
    }

    /// Zhuifen: the name boards in the high band between the front's upper
    /// windows and either side of the round window on the platform side's
    /// gable; clipped trees between the building and the platforms; hedges
    /// in brick planters either side of the way in at the front.
    private mutating func zhuifenGrounds(x: (Float) -> Float, z: (Float) -> Float, ground: Float) {
        let name = Self.boardName(real: "追分", game: gameName)
        // The front's band: between the window frames (x −8.86…−6.74,
        // −4.96…−2.84, −1.06…1.06, 2.18…4.30, 7.14…9.26), its wall at y −4.60,
        // above the lean-to (3.21) and under the upper frames' head (4.24).
        let slots: [Float] = [-5.85, -1.95, 1.62, 5.0, 6.45]
        for (character, along) in zip("〇" + name, slots) {
            nameBoards(String(character), x: x(-4.70), y: ground + 3.35, z: z(along), facing: 1, size: 0.8, pitch: 0.8,
                       board: Self.white, ink: Map3DPalette.canopy)
        }
        // The cross gable's wall at y 3.16, its round window at x −5.25,
        // z 5.35…6.31; the verges above stay clear.
        if name.count == 4, name.hasSuffix("車站") {
            nameBoards(String(name.prefix(2)), x: x(3.26), y: ground + 5.0, z: z(-5.25), facing: -1, size: 0.8, pitch: 2.0,
                       board: Self.white, ink: Map3DPalette.canopy)
        }
        // Clipped trees 2.2 m past the back lean-to's edge (y 4.45), clear of the way through (x −5.25).
        for along: Float in [8.0, 4.6, -1.8] {
            let tx = x(6.65), tz = z(along)
            box(tx, ground, tz, 0.26, 0.26, 1.9, Map3DPalette.trunk)
            box(tx, ground + 1.9, tz, 2.3, 2.6, 0.9, Map3DPalette.crown)
            box(tx, ground + 2.8, tz, 1.5, 1.8, 0.35, Map3DPalette.crown)
        }
        // Hedges in brick planters 1.6 m before the front lean-to's edge
        // (y −7.06), either side of the way in (x 5.25).
        for (along, width) in [(Float(-2.0), Float(8.5)), (8.6, 2.6)] {
            box(x(-8.66), ground, z(along), 1.5, width, 0.5, Map3DPalette.brick)
            box(x(-8.66), ground + 0.5, z(along), 1.3, width - 0.2, 0.8, Map3DPalette.crown)
        }
    }

    /// Bao'an: the railway's mark and the name on white boards standing on
    /// the skirt roof's edge over the platform side, the name on the
    /// porch's timber board, the fence and potted flowers before the
    /// platforms, and on the forecourt the tall palm, shrubs in white pots
    /// and the notice board under its little roof.
    private mutating func baoanGrounds(x: (Float) -> Float, z: (Float) -> Float, ground: Float) {
        let wall = Map3DPalette.houseWalls[0].color, name = Self.boardName(real: "保安", game: gameName)
        // The skirt roof's outer edge at y 4.16, its top at z 2.74 rising
        // 25.9° inward: the boards' feet a few centimetres into it.
        nameBoards("〇" + name, x: x(4.11), y: ground + 2.74, z: z(0), facing: -1, size: 1.15, pitch: 1.55,
                   board: Self.white, ink: Map3DPalette.canopy)
        // The porch's pediment at y −4.53, on its beam (z 3.24), under the verges.
        nameBoards(name, x: x(-4.63), y: ground + 3.24, z: z(0), facing: 1, size: 0.5, pitch: 0.5,
                   board: Self.timber, ink: Map3DPalette.templeRoof)
        // The fence 0.9 m past the skirt roof's edge, the length of it; the pots between.
        let from: Float = -10.21, to: Float = 10.89, middle = z((from + to) / 2), length = to - from, fence = x(5.06)
        for h: Float in [0.5, 1.0] { box(fence, ground + h, middle, 0.07, length, 0.07, wall) }
        for i in 0...8 { box(fence, ground, z(from + length * Float(i) / 8), 0.1, 0.1, 1.05, wall) }
        for (i, along) in stride(from: Float(-9.0), through: 9.5, by: 2.05).enumerated() {
            box(x(4.56), ground, z(along), 0.5, 0.9, 0.4, Map3DPalette.gymGreen)
            box(x(4.56), ground + 0.4, z(along), 0.55, 0.95, 0.45, i % 3 == 1 ? Map3DPalette.lantern : Map3DPalette.crown)
        }
        // The forecourt: the palm 2.1 m before the front skirt's edge
        // (y −3.88), left of the porch (x ±2.14); shrubs in white pots
        // beyond it; the notice board right of the porch.
        palm(x(-6.0), ground, z(-2.72), height: 10)
        for along: Float in [-3.8, -5.8, -7.8, -9.6] {
            let px = x(-5.2), pz = z(along)
            box(px, ground, pz, 0.6, 0.6, 0.6, wall)
            box(px, ground + 0.6, pz, 0.95, 0.95, 0.7, Map3DPalette.crown)
            box(px, ground + 1.3, pz, 0.65, 0.65, 0.5, Map3DPalette.crown)
            box(px, ground + 1.8, pz, 0.35, 0.35, 0.35, Map3DPalette.crown)
        }
        let nx = x(-4.98), nz = z(3.9)
        for s: Float in [-1, 1] { box(nx, ground, nz + s * 1.1, 0.16, 0.16, 2.46, Self.timber) }
        box(nx, ground + 0.9, nz, 0.1, 2.2, 1.2, Self.timber)
        leanTo(from: nx - 0.5, to: nx + 0.7, high: ground + 2.7, low: ground + 2.35, z: nz, width: 2.9, color: Self.timber)
    }

    /// Jiji: the name boards stepping up the small gable over the way in,
    /// red lanterns hung under the veranda's eaves at the front and both
    /// ends, and on the forecourt the steam engine on its plinth, a
    /// flower bed and a tree.
    private mutating func jijiGrounds(x: (Float) -> Float, z: (Float) -> Float, ground: Float) {
        // The small gable's verge at y −8.57, from its eaves (x −3.28 and
        // 1.78, z 2.85) up to its ridge (x −0.75, z 3.54): each board's
        // back on it, its foot a little under the verge's foot there.
        let name = Self.boardName(real: "集集", game: gameName), pitch: Float = 1.24
        let lifts = (0..<name.count).map { n in -0.273 * abs((Float(n) - Float(name.count - 1) / 2) * pitch) }
        nameBoards(name, x: x(-8.67), y: ground + 3.49, z: z(-0.75), facing: 1, size: 0.9, pitch: pitch, lifts: lifts,
                   board: Self.white, ink: Self.ink)
        // Lanterns from the eaves' underside (z 2.70), half out past them,
        // between the posts (front: x −9.26, −5.95, −2.96, 1.46, 4.84, 8.32;
        // ends: y −5.05, −2.1, 0.85 and −4.96, −0.06), clear of the annex.
        let hung = ground + 2.72
        for along: Float in [-7.6, -4.45, 3.15, 6.58] { lantern(x(-8.55), hung, z(along)) }
        for across: Float in [-6.6, -3.6, -0.6] { lantern(x(across), hung, z(-10.33)) }
        for across: Float in [-6.5, -2.5] { lantern(x(across), hung, z(9.3)) }
        // The forecourt, before the veranda's front (y −8.63).
        steamMonument(x(-12.23), ground, z(3.85))
        tree(x(-13.63), ground, z(13.05), size: 1.25)
        box(x(-11.43), ground, z(9.25), 2.4, 3.6, 0.45, Map3DPalette.brick)
        box(x(-11.43), ground + 0.45, z(9.25), 2.1, 3.3, 0.55, Map3DPalette.crown)
    }
}
