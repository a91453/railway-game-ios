import Foundation
import Map3DMeshData

// Decision 457: central Taipei's palace-style halls and its old city
// gates in the model look, where they stand. Plans from OpenStreetMap (ODbL;
// the ways in decision 457's table), heights from OSM where it has them and
// otherwise from the owner's reference models (`blender-buildings-v1`) and
// the official figures they cite. The way the roofs are built (eaves out,
// concave slopes, corners turned up, a double eave's skirt, the hip-and-gable)
// follows the owner's `Taipei_Central_3D_Clean/js/landmarks.js` (slop-taipei,
// MIT, Copyright (c) 2026 Mr.doob), rebuilt here with the game's own parts
// and colours; the roof itself is `Map3DChineseRoof.swift`.

// Decision 1900: the Memorial Hall, Liberty Square's gate, the Presidential
// Office Building, the Red House, the Grand Hotel and Taipei Main Station
// are the local studio's models (``Map3DTaipeiStudioModel``), no longer
// built here; since decision 1902 so are the National Theater, the
// National Concert Hall and Kaohsiung 85 Sky Tower.

/// Decision 1900: a landmark of Taipei's or Kaohsiung's the local studio modelled on
/// OpenStreetMap's outline (ODbL) and photographs, written into the game by
/// `tools/landmarks/glb_to_swift.py --turn 0`.
struct Map3DTaipeiStudioModel {
    /// The studio's name of the model; its far one's ends in `-far`.
    let name: String
    let encoded: [String: String]
    /// The colour of each of the mesh's materials, in its file's order: all
    /// existing ``Map3DPalette`` slots.
    let palette: [UInt32]
    /// Its windows, by their place in ``palette``: panes that light up after
    /// dark.
    var glass: Set<Int> = []
    /// How high up (metres) its white stone is floodlit after dark, if it is.
    var floodlitFrom: Float?
    /// Its other lights after dark (its faces' layers alone), if any.
    var light: ((inout LandmarkMesh) -> Void)?
}

extension Map3DTaipeiLandmark {
    /// The studio's model of this landmark, or `nil` for one built from the
    /// game's own parts.
    var studio: Map3DTaipeiStudioModel? {
        switch self {
        case .chiangKaiShekMemorialHall:
            // To Liberty Square's gate's ten: stairTread, stairRiser,
            // archDark, archShade, finialClay, finialGold.
            Map3DTaipeiStudioModel(name: "tw-landmark-cks-memorial-hall", encoded: Map3DChiangKaiShekMemorialHallMesh.encoded,
                                   palette: Self.libertySquarePalette + [
                                       Map3DPalette.arcade, Map3DPalette.slateRoofTile, Map3DPalette.tymetroDark,
                                       Map3DPalette.signBracket, Map3DPalette.terracottaTile, Map3DPalette.slatGold,
                                   ])
        case .libertySquareGate:
            Map3DTaipeiStudioModel(name: "tw-landmark-liberty-square-gate", encoded: Map3DLibertySquareGateMesh.encoded,
                                   palette: Self.libertySquarePalette)
        case .taipeiMainStation:
            // roofTile, roofRib, roofRidge, crownFrame, crownPane,
            // crownTrim, stoneWarm, stonePanel, fairConcrete, soffitShade,
            // windowSlate (the tall windows between the columns),
            // latticeDeep, doorDark.
            Map3DTaipeiStudioModel(name: "tw-taipei-main-station", encoded: Map3DTaipeiMainStationMesh.encoded, palette: [
                Map3DPalette.terracottaTile, Map3DPalette.redBrick, Map3DPalette.heritageBrick, Map3DPalette.officeWalls[2],
                Map3DPalette.commPanelGlass, Map3DPalette.tymetroSilver, Map3DPalette.limestoneWarm, Map3DPalette.platform,
                Map3DPalette.concrete, Map3DPalette.arcade, Map3DPalette.slateRoofTile, Map3DPalette.tymetroHardware,
                Map3DPalette.tymetroDark,
            ], glass: [10])
        case .presidentialOffice:
            // The materials have their slots' names; the windows are
            // tymetroDark and, the large ones, paneSky. The tower's white
            // top is floodlit.
            Map3DTaipeiStudioModel(name: "tw-landmark-presidential-office", encoded: Map3DPresidentialOfficeMesh.encoded, palette: [
                Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.tileWhite, Map3DPalette.tankWhite,
                Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.patinaGreen,
                Map3DPalette.slateRoofTile, Map3DPalette.tymetroRoof, Map3DPalette.tymetroDark, Map3DPalette.tymetroHardware,
                Map3DPalette.arcade, Map3DPalette.paneSky,
            ], glass: [10, 13], floodlitFrom: 45)
        case .ximenRedHouse:
            // The materials have their slots' names.
            Map3DTaipeiStudioModel(name: "tw-landmark-ximen-red-house", encoded: Map3DXimenRedHouseMesh.encoded, palette: [
                Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.tileWhite, Map3DPalette.concrete,
                Map3DPalette.slateRoofTile, Map3DPalette.tymetroRoof, Map3DPalette.cityRoof, Map3DPalette.tymetroDark,
                Map3DPalette.tymetroHardware, Map3DPalette.paneSky,
            ], glass: [9])
        case .grandHotel:
            // tileGold, ridgeGold, columnRed, eaveRed, gableField,
            // beamGreen, bracketGreen, marbleWhite, bandWhite, deckStone,
            // plinthStone, baseStone, balconyFloor, wallShade, wallDark,
            // windowPane.
            Map3DTaipeiStudioModel(name: "tw-landmark-grand-hotel-taipei", encoded: Map3DGrandHotelMesh.encoded, palette: [
                Map3DPalette.slatGold, Map3DPalette.hallWalls[4], Map3DPalette.hallWalls[3], Map3DPalette.heritageBrick,
                Map3DPalette.playerRim, Map3DPalette.hallRoofs[1], Map3DPalette.patinaGreen, Map3DPalette.tileWhite,
                Map3DPalette.tankWhite, Map3DPalette.terrazzo, Map3DPalette.limestoneWarm, Map3DPalette.concrete,
                Map3DPalette.arcade, Map3DPalette.tymetroHardware, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
            ], glass: [15])
        case .nationalTheater:
            // Their doors and dark openings (doorDark) are lit after dark
            // with the panes beside them, as the halls were before.
            Map3DTaipeiStudioModel(name: "tw-landmark-national-theater", encoded: Map3DNationalTheaterMesh.encoded,
                                   palette: Self.performingArtsPalette, glass: [14, 15], light: Self.performingArtsLight)
        case .nationalConcertHall:
            // To the theater's sixteen: gableBlue, gableDeep.
            Map3DTaipeiStudioModel(name: "tw-landmark-national-concert-hall", encoded: Map3DNationalConcertHallMesh.encoded,
                                   palette: Self.performingArtsPalette + [Map3DPalette.hallRoofs[0], Map3DPalette.waterTankShades[0]],
                                   glass: [14, 15], light: Self.performingArtsLight)
        case .kaohsiung85SkyTower:
            Map3DTaipeiStudioModel(name: "tw-landmark-kaohsiung-85-tower", encoded: Map3DKaohsiung85TowerMesh.encoded,
                                   palette: Map3DKaohsiung85Tower.palette, glass: Map3DKaohsiung85Tower.glass,
                                   light: Map3DKaohsiung85Tower.light)
        default: nil
        }
    }

    /// Under the two halls' terraces, 3.9 m up (metres).
    private static let underTheTerrace: Float = 3.5

    /// Decision 1902: the two halls after dark. The walls behind the
    /// columns are floodlit (they were lit all along before), and the
    /// passages through the podium, for the drives and paths under the
    /// halls, are openings and not windows: no light.
    private static func performingArtsLight(_ mesh: inout LandmarkMesh) {
        for start in stride(from: 0, to: mesh.vertices.count, by: 3) {
            let corners = start..<start + 3, first = mesh.vertices[start]
            if first.color == performingArtsPalette[7], abs(first.nz) < 0.7 {
                for at in corners { mesh.vertices[at].layer = Map3DVertex.floodlit }
            } else if first.layer == Map3DVertex.curtainGlass, mesh.vertices[corners].allSatisfy({ $0.z < underTheTerrace }) {
                for at in corners {
                    mesh.vertices[at].layer = Map3DVertex.plain
                    mesh.vertices[at].u = 0
                    mesh.vertices[at].v = 0
                }
            }
        }
    }

    /// Decision 1902: tileGold, ridgeGold, beastGold, columnRed,
    /// columnShade, bracketGreen, beamTeal, wallStone, marbleWhite,
    /// bandWhite, deckStone, paleStone, graniteDark, soffitShade,
    /// doorDark, windowPane.
    private static let performingArtsPalette: [UInt32] = [
        Map3DPalette.slatGold, Map3DPalette.hallWalls[4], Map3DPalette.playerRoof, Map3DPalette.hallWalls[3],
        Map3DPalette.heritageBrick, Map3DPalette.hallRoofs[1], Map3DPalette.patinaGreen, Map3DPalette.limestoneWarm,
        Map3DPalette.tileWhite, Map3DPalette.tankWhite, Map3DPalette.terrazzo, Map3DPalette.concrete,
        Map3DPalette.arcade, Map3DPalette.tymetroHardware, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]

    /// roofBlue, roofBlueLow, ridgeBlue, eaveShade, wallWhite, stoneWhite,
    /// railWhite, deckStone, trimStone, baseStone.
    private static let libertySquarePalette: [UInt32] = [
        Map3DPalette.hallRoofs[0], Map3DPalette.waterTankShades[1], Map3DPalette.waterTankShades[0], Map3DPalette.playerRim,
        Map3DPalette.tileWhite, Map3DPalette.tankWhite, Map3DPalette.paved, Map3DPalette.terrazzo, Map3DPalette.limestoneWarm,
        Map3DPalette.concrete,
    ]

    /// The studio's model in full close by, or its far model; empty if it
    /// does not decode (`Map3DRoundhouseStockTests` keeps that from
    /// happening). The studio's points lie as the building does, +x east
    /// and +y north; the landmarks are kept along their own axes, as their
    /// ``body`` and ``clearing`` are measured, and turned by ``rotation``
    /// where they stand (decision 1884). So the points are turned back by
    /// it here: standing, they are the studio's again.
    func studioModel(full: Bool) -> LandmarkMesh {
        guard let studio, let text = studio.encoded[full ? studio.name : studio.name + "-far"],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              var mesh = LandmarkMesh.decodedLandmark(Array(data), full: full, palette: studio.palette, glass: studio.glass)
        else { return LandmarkMesh(full: full) }
        if let from = studio.floodlitFrom {
            for face in stride(from: 0, to: mesh.vertices.count, by: 3)
            where mesh.vertices[face].color == Map3DPalette.tileWhite && mesh.vertices[face ..< face + 3].allSatisfy({ $0.z >= from }) {
                for at in face ..< face + 3 { mesh.vertices[at].layer = Map3DVertex.floodlit }
            }
        }
        studio.light?(&mesh)
        return mesh.turned(-rotation)
    }
}

extension LandmarkMesh {
    /// Square columns `size` thick every `step` round a rectangle of half
    /// sides `hx`, `hy`, from `z0` to `z1`; close by only.
    mutating func colonnade(_ hx: Float, _ hy: Float, _ z0: Float, _ z1: Float, step: Float, size: Float, _ color: UInt32) {
        guard full else { return }
        let corners: [P2] = [(-hx, -hy), (hx, -hy), (hx, hy), (-hx, hy)]
        let w = size / 2
        for c in 0..<4 {
            let a = corners[c], b = corners[(c + 1) % 4]
            let n = max(1, Int((Self.distance(a, b) / step).rounded()))
            for s in 0..<n {
                let t = Float(s) / Float(n)
                let x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
                let ring: [P2] = [(x - w, y - w), (x + w, y - w), (x + w, y + w), (x - w, y + w)]
                wallBand(ring, z0, ring, z1, color, Self.plain)
            }
        }
    }

    /// A block from `x0` to `x1` and `y0` to `y1`, from `zSpring` to `zTop`,
    /// with a round arch cut from its foot (a gate's passage over its
    /// piers): its two faces, the arch's underside and its top.
    mutating func archBlock(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, spring zs: Float, top zt: Float, _ color: UInt32) {
        let r = (x1 - x0) / 2, xm = (x0 + x1) / 2
        let n = full ? 8 : 4
        let arch: [P2] = (0...n).map { k in
            let a = Float.pi * (1 - Float(k) / Float(n))
            return (xm + r * cos(a), zs + r * sin(a))
        }
        for k in 0..<n {
            let a = arch[k], b = arch[k + 1]
            // The front face (y0), the back face (y1) and the underside.
            quad((a.x, y0, a.y), (b.x, y0, b.y), (b.x, y0, zt), (a.x, y0, zt), color, Self.plain)
            quad((b.x, y1, b.y), (a.x, y1, a.y), (a.x, y1, zt), (b.x, y1, zt), color, Self.plain)
            quad((a.x, y1, a.y), (b.x, y1, b.y), (b.x, y0, b.y), (a.x, y0, a.y), color, Self.plain)
        }
        cap([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], zt, color, Self.plain)
    }

    /// A gate's base: a stone block of half sides `hx`, `hy`, `height` high,
    /// a passage `width` wide through it along y, its arch springing at
    /// `spring`.
    mutating func gateBase(_ hx: Float, _ hy: Float, height: Float, passage width: Float, spring: Float, _ color: UInt32) {
        let w = width / 2
        box(-hx, -hy, 0, -w, hy, height, color, Self.plain)
        box(w, -hy, 0, hx, hy, height, color, Self.plain)
        archBlock(-w, w, -hy, hy, spring: spring, top: height, color)
    }

    /// Steps up the front (-y) of a platform: `width` wide, from the ground
    /// at `y0` up to `height` at `y1`; close by in stairs, from afar a slope.
    mutating func stairs(width: Float, from y0: Float, to y1: Float, height: Float, _ color: UInt32) {
        let w = width / 2
        if full {
            let n = 10
            for k in 0..<n {
                let ya = y0 + (y1 - y0) * Float(k) / Float(n)
                box(-w, ya, 0, w, y1, height * Float(k + 1) / Float(n), color, Self.plain)
            }
        } else {
            quad((-w, y0, 0), (w, y0, 0), (w, y1, height), (-w, y1, height), color, Self.plain)
            tri((w, y0, 0), (w, y1, 0), (w, y1, height), color, Self.plain)
            tri((-w, y1, 0), (-w, y0, 0), (-w, y1, height), color, Self.plain)
        }
    }

    /// A regular `sides`-gon of circumradius `r` round (`cx`, `cy`),
    /// counter-clockwise, its first corner at `phase`.
    static func polygon(_ sides: Int, _ r: Float, _ cx: Float = 0, _ cy: Float = 0, phase: Float = 0) -> [P2] {
        (0..<sides).map { k in
            let a = phase + 2 * .pi * Float(k) / Float(sides)
            return (cx + r * cos(a), cy + r * sin(a))
        }
    }

    /// Turns the vertices from `start` on a quarter turn about the up axis.
    mutating func turn(from start: Int) {
        for k in start..<vertices.count {
            let v = vertices[k]
            vertices[k] = Map3DVertex(Map3DPoint(-v.y, v.x, v.z), normal: Map3DPoint(-v.ny, v.nx, v.nz),
                                      color: v.color, u: v.u, v: v.v, layer: v.layer)
        }
    }

    // MARK: Sun Yat-sen Memorial Hall

    /// Sun Yat-sen Memorial Hall (OSM way 189788192, 30 m, its roof 10 m):
    /// on a low white platform, grey columns round a glass hall under a
    /// gold roof whose corners sweep high and whose front and back eaves
    /// rise in the middle.
    mutating func sunYatSenMemorialHall() {
        let stone = colour("stone"), gold = colour("goldTile"), goldRidge = colour("goldRidge")
        // OSM's 108.7 m by 112.5 m with the steps front and back.
        let hx: Float = 54.35, hy: Float = 51.25
        box(-hx, -hy, 0, hx, hy, 2, stone, Self.plain, top: colour("plinth"))
        for sign in [Float(-1), 1] {
            let y0 = sign < 0 ? -hy - 5 : hy + 5, y1 = sign < 0 ? -hy + 3 : hy - 3
            if sign < 0 { stairs(width: 40, from: y0, to: y1, height: 2, stone) } else {
                let start = vertices.count
                stairs(width: 40, from: -hy - 5, to: -hy + 3, height: 2, stone)
                turn(from: start)
                turn(from: start)
            }
        }
        let wx = hx - 12, wy = hy - 12
        box(-wx, -wy, 2, wx, wy, 19, colour("hallGlass"), Self.floors)
        colonnade(hx - 7, hy - 7, 2, 19, step: 6.5, size: 1.6, colour("column"))
        let deck: [P2] = [(-(hx - 6), -(hy - 6)), (hx - 6, -(hy - 6)), (hx - 6, hy - 6), (-(hx - 6), hy - 6)]
        wallBand(deck, 18.6, deck, 19.5, colour("bracket"), Self.plain)
        palaceRoof(hx - 6, hy - 6, eaves: 20, over: 6, rise: 10, sweep: 4.5, arch: 4.5, tile: gold, ridge: goldRidge,
                   underside: colour("bracket"))
    }

    // MARK: The city gates

    /// An old city gate on its stone base (北門 closed under a single
    /// slate roof; 東門, 南門, 小南門 an open pavilion of red columns under
    /// gold tile, the first two with a double eave), to `top`.
    mutating func cityGate(_ hx: Float, _ hy: Float, base: Float, top: Float, closed: Bool, double: Bool) {
        let gateStone = colour("gateStone"), red = colour("vermilion"), gold = colour("goldTile"), green = colour("greenRidge")
        let passage = min(5.2, hx * 0.5)
        gateBase(hx, hy, height: base, passage: passage, spring: base * 0.55, gateStone)
        if full {
            box(-hx - 0.25, -hy - 0.25, base - 0.6, hx + 0.25, hy + 0.25, base, colour("plinth"), Self.plain)
        }
        if closed {
            // 北門: a closed house of stone, small dark windows, a slate
            // hip-and-gable.
            let wx = hx - 1.2, wy = hy - 1.2
            box(-wx, -wy, base, wx, wy, top - 4, gateStone, Self.plain)
            if full {
                for x in [-wx * 0.5, 0, wx * 0.5] {
                    box(x - 0.7, -wy - 0.08, base + 1.6, x + 0.7, -wy, base + 3.2, colour("opening"), Self.plain)
                    box(x - 0.7, wy, base + 1.6, x + 0.7, wy + 0.08, base + 3.2, colour("opening"), Self.plain)
                }
            }
            palaceRoof(wx, wy, eaves: top - 4, over: 0.9, rise: 4, sweep: 0.5, kind: .hipGable, tile: colour("slate"),
                       ridge: colour("brickTrim"), gable: gateStone, underside: gateStone)
            return
        }
        let wx = hx - 2.4, wy = hy - 2.4
        let body: Float = double ? 4.6 : 4.2
        box(-(wx - 1.2), -(wy - 1.2), base, wx - 1.2, wy - 1.2, base + body, colour("hallWall"), Self.plain)
        colonnade(wx, wy, base, base + body, step: 2.6, size: 0.6, red)
        let deck: [P2] = [(-wx, -wy), (wx, -wy), (wx, wy), (-wx, wy)]
        wallBand(deck, base + body - 0.6, deck, base + body, colour("bracket"), Self.plain)
        let eave = base + body, step: Float = 2.6
        chineseRoof(wx, wy, eaves: eave, over: 1.8, rise: top - eave - (double ? step : 0), sweep: 1.0, kind: .hipGable,
                    tiers: double ? 2 : 1, tierRise: step, tierInset: 1.4,
                    colours: ChineseRoofColours(tile: gold, ridge: green, underside: colour("bracket"), gable: red, wall: red))
    }
}
