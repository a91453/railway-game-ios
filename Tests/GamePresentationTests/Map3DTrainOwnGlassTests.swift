import Foundation
import Map3DMeshData
import XCTest
@testable import GamePresentation

/// Decision 450's later note: the studio's meshes mark their glass face by
/// face, and only those faces are glass. The Hong Kong trains' dark greys
/// (the doors' and window bays' charcoal #464B51, the front's mask, the
/// hardware and the under-frame's dark) are close to the glass in colour;
/// guessed by colour they were lit at night as windows.
final class Map3DTrainOwnGlassTests: XCTestCase {
    /// Every studio Hong Kong car, near and far, by name.
    var studioCars: [Map3DModelPack.Model] {
        get throws {
            var cars: [Map3DModelPack.Model] = []
            // One train a line in `Map3DTrainOwnGlassList.studioCars`.
            for far in [false, true] {
                for train in Map3DTrainOwnGlassList.studioCars {
                    for car in train(far) { cars.append(try XCTUnwrap(car)) }
                }
            }
            return cars
        }
    }

    /// The dark greys that the colour test takes for glass.
    let darkGreys: Set<UInt32> = [Map3DPalette.mtrCharcoal, Map3DColor.rgb(0x1D2125), Map3DColor.rgb(0x4B535C), Map3DColor.rgb(0x30363D)]

    func testTheDarkGreysLookLikeGlassByColour() {
        // Why the colour cannot be trusted for these trains.
        for colour in darkGreys { XCTAssertTrue(Map3DTrainLights.isGlass(colour), String(colour, radix: 16)) }
    }

    /// Decision 1441. The Kintetsu cars use the same colour for dark
    /// details and passenger windows. Read the material byte after each
    /// triangle's three UInt16 indices to distinguish the two.
    private func passengerGlass(in model: Map3DModelPack.Model) throws -> [Bool]? {
        let text: String
        let slot: UInt8
        if let mesh = Map3DKintetsu5200.encoded[model.name] {
            text = mesh
            slot = 8 // Slot 7 includes the dark edges and dividers of the end windows.
        } else if let mesh = Map3DKintetsu5820.encoded[model.name] {
            text = mesh
            slot = 9
        } else if let mesh = Map3DKintetsu8A.encoded[model.name] {
            text = mesh
            slot = 8
        } else if let mesh = Map3DHankyu1000.encoded[model.name] {
            // Decision 1450: the Hankyu 1000's cab glass (slot 7) is the
            // saloon glass's colour; only slot 8 is lit.
            text = mesh
            slot = UInt8(Map3DHankyu1000.glassIndex)
        } else if let mesh = Map3DKyotoSubway20.encoded[model.name] {
            // Decision 1453: the Kyoto Subway 20's cab glass (slot 5) is
            // the mask's dark; only slot 6 is lit.
            text = mesh
            slot = UInt8(Map3DKyotoSubway20.glassIndex)
        } else if let mesh = Map3DKitaOsaka9000.encoded[model.name] {
            // Decision 1455: the Kita-Osaka 9000's cab glass (slot 6) is
            // the mask's dark; only slot 8 is lit.
            text = mesh
            slot = UInt8(Map3DKitaOsaka9000.glassIndex)
        } else if let mesh = Map3DHanshin5700.encoded[model.name] {
            // Decision 1457: the Hanshin 5700's cab glass (slot 5) is the
            // mask's dark; only slot 6 is lit.
            text = mesh
            slot = UInt8(Map3DHanshin5700.glassIndex)
        } else if let mesh = Map3DNankai8300.encoded[model.name] {
            // Decision 1461: the Nankai 8300's cab glass (slot 6) is the
            // mask's dark; only slot 7 is lit.
            text = mesh
            slot = UInt8(Map3DNankai8300.glassIndex)
        } else if let mesh = Map3DOsakaMetro22.encoded[model.name] {
            // Decision 1464: the Osaka Metro 22's cab glass (slot 7) is
            // dark; only slot 8 is lit.
            text = mesh
            slot = UInt8(Map3DOsakaMetro22.glassIndex)
        } else if let mesh = Map3DOsakaMetro23.encoded[model.name] {
            // Decision 1464: the Osaka Metro 23's cab glass (slot 7) is
            // dark; only slot 8 is lit.
            text = mesh
            slot = UInt8(Map3DOsakaMetro23.glassIndex)
        } else if let mesh = Map3DHankyu8000.encoded[model.name] {
            // Decision 1465: the Hankyu 8000's cab glass (slot 7) is the
            // saloon glass's colour; only slot 8 is lit.
            text = mesh
            slot = UInt8(Map3DHankyu8000.glassIndex)
        } else if let mesh = Map3DHankyu9000.encoded[model.name] {
            // Decision 1466: the Hankyu 9000's cab glass (slot 7) stays dark
            // at night and only saloon glass (slot 8) lights.
            text = mesh
            slot = UInt8(Map3DHankyu9000.glassIndex)
        } else if let mesh = Map3DKitaOsaka8000.encoded[model.name] {
            // Decision 1467: the Kita-Osaka 8000's cab glass (slot 6)
            // stays dark at night and only saloon glass (slot 8) lights.
            text = mesh
            slot = UInt8(Map3DKitaOsaka8000.glassIndex)
        } else if let mesh = Map3DOsakaMetro30000A.encoded[model.name] {
            // Decision 1474: the Osaka Metro 30000A's cab glass (slot 9)
            // stays dark at night and only saloon glass (slot 10) lights.
            text = mesh
            slot = UInt8(Map3DOsakaMetro30000A.glassIndex)
        } else if let mesh = Map3DNagoya2000.encoded[model.name] {
            // Decision 1552: slot 10 has the same colour but belongs to the cab.
            text = mesh
            slot = 11
        } else if let mesh = Map3DHankyu1300.encoded[model.name] {
            // Decision 1468: the Hankyu 1300's cab glass (slot 7) stays dark
            // at night and only saloon glass (slot 8) lights.
            text = mesh
            slot = UInt8(Map3DHankyu1300.glassIndex)
        } else if let mesh = Map3DOsakaMetro25.encoded[model.name] {
            // Decision 1469: the Osaka Metro 25's cab glass (slot 7) stays
            // dark at night and only saloon glass (slot 8) lights.
            text = mesh
            slot = UInt8(Map3DOsakaMetro25.glassIndex)
        } else if let mesh = Map3DKintetsu9020.encoded[model.name] {
            // Decision 1470: the Kintetsu 9020's cab glass (slot 8) shares
            // the saloon glass colour; only slot 9 is lit.
            text = mesh
            slot = UInt8(Map3DKintetsu9020.glassIndex)
        } else if let mesh = Map3DHanshin8000.encoded[model.name] {
            // Decision 1473: the Hanshin 8000's cab glass (slot 7) stays dark
            // at night and only saloon glass (slot 8) lights.
            text = mesh
            slot = UInt8(Map3DHanshin8000.glassIndex)
        } else if let mesh = Map3DOsakaMetro20.encoded[model.name] {
            // Decision 1475: the Osaka Metro 20's cab glass (slot 8) stays dark
            // at night and only saloon glass (slot 9) lights.
            text = mesh
            slot = UInt8(Map3DOsakaMetro20.glassIndex)
        } else if let mesh = Map3DJRCentral313.encoded[model.name] {
            // Decision 1567: only passenger glass lights, including on the coupled cabs.
            text = mesh
            slot = UInt8(Map3DJRCentral313.glassIndex)
        } else if let mesh = Map3DMeitetsu3500.encoded[model.name] {
            // Decision 1600: cab glass (9) and passenger glass (10) have the same colour.
            text = mesh
            slot = UInt8(Map3DMeitetsu3500.glassIndex)
        } else if let mesh = Map3DMeitetsu2000.encoded[model.name] {
            // Decision 1555: cab glass (8) and passenger glass (9) have the same colour.
            text = mesh
            slot = UInt8(Map3DMeitetsu2000.glassIndex)
        } else if let mesh = Map3DAonami1000.encoded[model.name] {
            // Decision 1553. Cab and saloon glass share a colour, only slot 11 lights.
            text = mesh
            slot = UInt8(Map3DAonami1000.glassIndex)
        } else if let mesh = Map3DJRCentral315.encoded[model.name] {
            // Decision 1550: cab glass shares the passenger glass colour.
            text = mesh
            slot = UInt8(Map3DJRCentral315.glassIndex)
        } else if let mesh = Map3DNagoyaN1000.encoded[model.name] {
            // Decision 1551: the same colour also serves the cab and side displays.
            text = mesh
            slot = UInt8(Map3DNagoyaN1000.glassIndex)
        } else if let mesh = Map3DNagoya5050.encoded[model.name] {
            // Decision 1587: cab glass (slot 10) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DNagoya5050.glassIndex)
        } else if let mesh = Map3DKintetsu2610.encoded[model.name] {
            // Decision 1588: cab glass (slot 8) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DKintetsu2610.glassIndex)
        } else if let mesh = Map3DMeitetsu2200.encoded[model.name] {
            // Decision 1602: cab glass (slot 9) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DMeitetsu2200.glassIndex)
        } else if let mesh = Map3DJREastE2331000.encoded[model.name] {
            // Decision 1695: cab glass (slot 9) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DJREastE2331000.glassIndex)
        } else if let mesh = Map3DJREastE2330.encoded[model.name] {
            // Decision 1696: cab glass (slot 9) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DJREastE2330.glassIndex)
        } else if let mesh = Map3DKyushuYufuinNoMori.encoded[model.name] {
            // Decision 1689: cab glass (slot 8) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DKyushuYufuinNoMori.glassIndex)
        } else if let mesh = Map3DJREastE235.encoded[model.name] {
            // Decision 1691: cab glass (slot 10) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DJREastE235.glassIndex)
        } else if let mesh = Map3DJREastE2333000.encoded[model.name] {
            // Decision 1697: cab glass (slot 10) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DJREastE2333000.glassIndex)
        } else if let mesh = Map3DTokyoMetro1000.encoded[model.name] {
            // Decision 1710: cab glass (slot 11) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DTokyoMetro1000.glassIndex)
        } else if let mesh = Map3DTokyoMetro2000.encoded[model.name] {
            // Decision 1718: cab glass (slot 9) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DTokyoMetro2000.glassIndex)
        } else if let mesh = Map3DKeio5000.encoded[model.name] {
            // Decision 1726: cab glass (slot 11) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DKeio5000.glassIndex)
        } else if let mesh = Map3DKeikyu2100.encoded[model.name] {
            // Decision 1733: cab glass (slot 10) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DKeikyu2100.glassIndex)
        } else if let mesh = Map3DOdakyu5000.encoded[model.name] {
            // Decision 1742: cab glass (slot 13) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DOdakyu5000.glassIndex)
        } else if let mesh = Map3DTokyu2020.encoded[model.name] {
            // Decision 1757: cab glass (slot 11) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DTokyu2020.glassIndex)
        } else if let mesh = Map3DKyushuKawasemiYamasemi.encoded[model.name] {
            // Decision 1773: cab glass (slot 10) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DKyushuKawasemiYamasemi.glassIndex)
        } else if let mesh = Map3DKyushu783.encoded[model.name] {
            // Decision 1793: cab glass (slot 11) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DKyushu783.glassIndex)
        } else if let mesh = Map3DKeihan3000.encoded[model.name] {
            // Decision 1810: cab glass (slot 10) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DKeihan3000.glassIndex)
        } else if let mesh = Map3DKeihan13000.encoded[model.name] {
            // Decision 1813: cab glass (slot 10) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DKeihan13000.glassIndex)
        } else if let mesh = Map3DNankai12000.encoded[model.name] {
            // Decision 1817: cab glass (slot 9) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DNankai12000.glassIndex)
        } else if let mesh = Map3DN700A.encoded[model.name] {
            // Decision 1843: N700A cab_glass (slot 9) stays dark; only glass (slot 10) lights.
            text = mesh
            slot = UInt8(Map3DN700A.glassIndex)
        } else if let mesh = Map3DKagoshimaTram9500.encoded[model.name] {
            // Decision 1843: Kagoshima 9500 cab_glass (slot 9) stays dark; only glass (slot 10) lights.
            text = mesh
            slot = UInt8(Map3DKagoshimaTram9500.glassIndex)
        } else if let mesh = Map3DKumamotoTram1200.encoded[model.name] {
            // Decision 1843: Kumamoto 1200 cab_glass (slot 8) stays dark; only glass (slot 9) lights.
            text = mesh
            slot = UInt8(Map3DKumamotoTram1200.glassIndex)
        } else if let mesh = Map3DNagasakiTram300.encoded[model.name] {
            // Decision 1843: Nagasaki 300 cab_glass (slot 9) stays dark; only glass (slot 10) lights.
            text = mesh
            slot = UInt8(Map3DNagasakiTram300.glassIndex)
        } else if let mesh = Map3DKyushu305.encoded[model.name] {
            // Decision 1843: JR Kyushu 305 cab_glass (slot 9) stays dark; only glass (slot 10) lights.
            text = mesh
            slot = UInt8(Map3DKyushu305.glassIndex)
        } else if let mesh = Map3DAlishanEviMesh.encoded[model.name] {
            // Decision 2450: Evi's cabGlass (slot 12) shares the colour and stays dark.
            text = mesh
            slot = UInt8(Map3DAlishanEvi.glassIndex)
        } else {
            return nil
        }
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        guard data.count == faces + model.triangleCount * 7 else {
            XCTFail("Decoded triangle count differs from the mesh for \(model.name)")
            return nil
        }
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] == slot }
    }

    /// The glass faces are the glass material's, every one of them that
    /// does not look down, and nothing else.
    func testOnlyTheGlassMaterialIsGlass() throws {
        for model in try studioCars {
            XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(model), model.name)
            let passenger = try passengerGlass(in: model)
            for start in stride(from: 0, to: model.vertices.count, by: 3) {
                let face = model.vertices[start]
                // A face looking down is not glass, as the pack marks it.
                let isWindow = passenger?[start / 3] ?? (face.color == Map3DTrainStyle.glass)
                let glass = isWindow && face.nz >= Map3DTrainMaterial.lowestNormal
                if glass { XCTAssertEqual(face.color, Map3DTrainStyle.glass, model.name) }
                XCTAssertEqual(face.layer == Map3DVertex.trainGlass, glass, model.name)
            }
        }
    }

    /// Marking the pack keeps them so: no dark grey face becomes glass.
    func testMarkingLeavesTheDarkGreysPlain() throws {
        for model in try studioCars {
            let marked = Map3DTrainMaterial.marked(model)
            for start in stride(from: 0, to: marked.vertices.count, by: 3) where darkGreys.contains(marked.vertices[start].color) {
                XCTAssertFalse(marked.vertices[start].isTrainMaterial, model.name)
            }
            XCTAssertEqual(marked.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count,
                           model.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count, model.name)
        }
    }

    /// At night only the windows are lit: each lit pane stands over a
    /// glass face, none over a door or a window's frame; guessed by colour
    /// the same car lit more.
    func testOnlyTheWindowsLightAtNight() throws {
        var checked = 0
        for model in try studioCars {
            guard let panes = Map3DTrainLights.windowModel(of: model) else { continue }
            checked += 1
            func key(_ v: Map3DVertex) -> [Int] { [v.x, v.y, v.z].map { Int(($0 * 1000).rounded()) } }
            var glass = Set<[[Int]]>()
            for start in stride(from: 0, to: model.vertices.count, by: 3) where model.vertices[start].layer == Map3DVertex.trainGlass {
                glass.insert(model.vertices[start ..< start + 3].map(key))
            }
            for start in stride(from: 0, to: panes.vertices.count, by: 3) {
                let under = panes.vertices[start ..< start + 3].map { pane -> [Int] in
                    var v = pane
                    v.x -= v.nx * Map3DTrainLights.paneProud
                    v.y -= v.ny * Map3DTrainLights.paneProud
                    v.z -= v.nz * Map3DTrainLights.paneProud
                    return key(v)
                }
                XCTAssertTrue(glass.contains(under), "\(model.name): a lit pane not over glass")
            }
            // The same car with its marks taken off, its glass guessed by colour.
            let guessed = Map3DModelPack.Model(name: model.name, vertices: model.vertices.map { var v = $0; v.layer = Map3DVertex.plain; return v },
                                               minimum: model.minimum, maximum: model.maximum)
            let byColour = try XCTUnwrap(Map3DTrainLights.windowModel(of: guessed), model.name)
            XCTAssertLessThanOrEqual(panes.triangleCount, byColour.triangleCount, model.name)
            // The urban line's and the airport lines' doors and window bays
            // are charcoal and their window bands dark: those lit no
            // longer. The cars of `Map3DTrainOwnGlassList.darkNeverGlass`
            // had no dark taken for glass.
            if Map3DTrainOwnGlassList.darkNeverGlassExact.contains(model.name) {
                XCTAssertEqual(panes.triangleCount, byColour.triangleCount, model.name)
            } else if !Map3DTrainOwnGlassList.darkNeverGlass.contains(where: model.name.hasPrefix) {
                XCTAssertLessThan(panes.triangleCount, byColour.triangleCount, "\(model.name): the dark greys no longer lit")
            }
        }
        XCTAssertGreaterThan(checked, 10, "the cars with windows")
    }

    /// A recipe that does not mark its glass is guessed by colour as before.
    func testOtherTrainsAreGuessedByColourAsBefore() throws {
        let cab = Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true).model(named: "commuter")
        XCTAssertFalse(Map3DTrainMaterial.marksOwnGlass(cab))
        XCTAssertTrue(Map3DTrainMaterial.marked(cab).vertices.contains { $0.layer == Map3DVertex.trainGlass })
    }
}
