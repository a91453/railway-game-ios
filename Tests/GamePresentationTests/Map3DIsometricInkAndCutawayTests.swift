import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1589: the photo mode's isometric ink style and the cutaway
/// buildings with their live cards.
final class Map3DIsometricInkAndCutawayTests: XCTestCase {
    // MARK: - The ink style

    func testTheInkStyleDefaultsToATrueIsometricView() {
        let style = Map3DIsometricInkConfig()
        XCTAssertEqual(style, .standard)
        XCTAssertEqual(style.elevationDegrees, 35.264, accuracy: 0.0005)
        XCTAssertEqual(style.elevationDegrees, atanf(1 / 2.0.squareRoot().floatValue) * 180 / .pi, accuracy: 0.001)
        XCTAssertEqual(style.azimuthStepDegrees, 45)
        XCTAssertEqual(style.telephotoLensMM, 135)
        XCTAssertEqual(style.outlineThicknessPx, 1.5)
        XCTAssertEqual(style.celBands, 3)
        XCTAssertEqual(style.inkColorRGB, 0x2B2F36)
        XCTAssertEqual(style.inkVertexColor, Map3DPalette.dark, "the ink is the palette's dark")
        XCTAssertLessThan(style.verticalFieldOfViewDegrees, 11, "a long lens, nearly orthographic")
        XCTAssertGreaterThan(style.verticalFieldOfViewDegrees, 9)
    }

    func testTheInkStyleKeepsItsNumbersInRange() {
        let thin = Map3DIsometricInkConfig(outlineThicknessPx: 0.2, celBands: 1, warmShadowLift: -1)
        XCTAssertEqual(thin.outlineThicknessPx, 1.0)
        XCTAssertEqual(thin.celBands, 2)
        XCTAssertEqual(thin.warmShadowLift, 0)
        let thick = Map3DIsometricInkConfig(outlineThicknessPx: 9, depthEdgeThreshold: .nan, celBands: 40)
        XCTAssertEqual(thick.outlineThicknessPx, 2.5)
        XCTAssertEqual(thick.depthEdgeThreshold, Map3DIsometricInkConfig().depthEdgeThreshold)
        XCTAssertEqual(thick.celBands, 6)
    }

    func testTheInkStyleDecodesWithinRange() throws {
        let style = Map3DIsometricInkConfig(outlineThicknessPx: 2, celBands: 4)
        let data = try JSONEncoder().encode(style)
        XCTAssertEqual(try JSONDecoder().decode(Map3DIsometricInkConfig.self, from: data), style)
        let wild = Data(#"{"outlineThicknessPx": 12, "celBands": 0}"#.utf8)
        let decoded = try JSONDecoder().decode(Map3DIsometricInkConfig.self, from: wild)
        XCTAssertEqual(decoded.outlineThicknessPx, 2.5)
        XCTAssertEqual(decoded.celBands, 2)
        XCTAssertEqual(decoded.telephotoLensMM, 135, "a missing number is its default")
    }

    func testFlatColourNeverDarkensAsTheLightGrows() {
        for bands in 2...6 {
            let style = Map3DIsometricInkConfig(celBands: bands)
            var previous = -Float.infinity
            var levels = Set<Float>()
            for step in 0...1_000 {
                let value = style.quantizeLuminance(Float(step) / 1_000)
                XCTAssertGreaterThanOrEqual(value, previous, "bands \(bands), step \(step)")
                previous = value
                levels.insert(value)
            }
            XCTAssertEqual(levels.count, bands)
        }
        let style = Map3DIsometricInkConfig()
        XCTAssertEqual(style.quantizeLuminance(0), style.warmShadowLift, "the darkest band is lifted")
        XCTAssertEqual(style.quantizeLuminance(1), 1)
        XCTAssertEqual(style.quantizeLuminance(0.5), style.warmShadowLift + (1 - style.warmShadowLift) / 2, accuracy: 1e-6)
        XCTAssertEqual(style.quantizeLuminance(-3), style.quantizeLuminance(0))
        XCTAssertEqual(style.quantizeLuminance(7), 1)
        XCTAssertEqual(style.quantizeLuminance(.nan), style.quantizeLuminance(0))
    }

    func testOutlinesStartAtTheirThresholds() {
        let style = Map3DIsometricInkConfig()
        XCTAssertEqual(style.edgeStrength(depthDelta: 0, normalDot: 1), 0, "a flat face draws no line")
        XCTAssertEqual(style.edgeStrength(depthDelta: style.depthEdgeThreshold * 0.99, normalDot: 1), 0)
        XCTAssertEqual(style.edgeStrength(depthDelta: style.depthEdgeThreshold * 2, normalDot: 1), 1)
        XCTAssertEqual(style.edgeStrength(depthDelta: -style.depthEdgeThreshold * 3, normalDot: 1), 1, "a step either way")
        XCTAssertEqual(style.edgeStrength(depthDelta: 0, normalDot: style.normalEdgeThreshold + 0.01), 0)
        XCTAssertEqual(style.edgeStrength(depthDelta: 0, normalDot: 0), 1, "a right-angled corner")
        let half = style.edgeStrength(depthDelta: style.depthEdgeThreshold * 1.5, normalDot: 1)
        XCTAssertGreaterThan(half, 0)
        XCTAssertLessThan(half, 1)
        XCTAssertEqual(style.edgeStrength(depthDelta: .nan, normalDot: .nan), 0)
        var previous: Float = 0
        for step in 0...100 {
            let value = style.edgeStrength(depthDelta: style.depthEdgeThreshold * Float(step) / 40, normalDot: 1)
            XCTAssertGreaterThanOrEqual(value, previous)
            previous = value
        }
    }

    func testTheInkStylePacksAsTheShaderReadsIt() {
        let style = Map3DIsometricInkConfig(outlineThicknessPx: 2, celBands: 4)
        XCTAssertEqual(style.uniformRow(), SIMD4<Float>(2, style.depthEdgeThreshold, style.normalEdgeThreshold, 4))
        let ink = style.inkUniformRow()
        XCTAssertEqual(ink.x, Float(0x2B) / 255, accuracy: 1e-6)
        XCTAssertEqual(ink.y, Float(0x2F) / 255, accuracy: 1e-6)
        XCTAssertEqual(ink.z, Float(0x36) / 255, accuracy: 1e-6)
        XCTAssertEqual(ink.w, style.warmShadowLift)
    }

    func testTheIsometricViewLooksDownAtEveryTurn() {
        let style = Map3DIsometricInkConfig()
        for step in 0..<8 {
            let direction = style.viewDirection(step: step)
            XCTAssertEqual(direction.length, 1, accuracy: 1e-5)
            XCTAssertEqual(asinf(-direction.y) * 180 / .pi, 35.264, accuracy: 0.01)
        }
        let a = style.viewDirection(step: 1), b = style.viewDirection(step: 9)
        XCTAssertEqual(a.x, b.x, accuracy: 1e-5)
        XCTAssertEqual(a.z, b.z, accuracy: 1e-5)
    }

    func testTheRenderStylesAreNamedInEveryLanguage() {
        XCTAssertEqual(Map3DPhotoRenderStyle.allCases, [.standard, .isometricInk])
        XCTAssertEqual(Map3DPhotoRenderStyle.isometricInk.title(in: .english), "Isometric Ink")
        XCTAssertEqual(Map3DPhotoRenderStyle.isometricInk.title(in: .traditionalChinese), "等角描線插畫")
        XCTAssertEqual(Map3DPhotoRenderStyle.isometricInk.title(in: .japanese), "アイソメ線画")
        XCTAssertEqual(Map3DPhotoRenderStyle.standard.title(in: .traditionalChinese), "標準")
    }

    // MARK: - The cutaway buildings

    func testEveryCutawayHasItsThreePartsWithinBudget() {
        for facility in Map3DCutawayFacilityKind.allCases {
            let assembly = Map3DCutawayMeshBuilder.assembly(for: facility)
            XCTAssertEqual(assembly.facility, facility)
            XCTAssertFalse(assembly.shell.isEmpty, "\(facility) shell")
            XCTAssertFalse(assembly.roof.isEmpty, "\(facility) roof")
            XCTAssertFalse(assembly.interior.isEmpty, "\(facility) interior")
            XCTAssertLessThanOrEqual(assembly.triangleCount, Map3DCutawayAssembly.triangleBudget, "\(facility)")
            XCTAssertGreaterThan(assembly.roofLift, 0)
            for (part, mesh) in [("shell", assembly.shell), ("roof", assembly.roof), ("interior", assembly.interior)] {
                XCTAssertTrue(mesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }, "\(facility) \(part)")
                XCTAssertTrue(mesh.vertices.allSatisfy { Map3DPoint($0.nx, $0.ny, $0.nz).length > 0.5 }, "\(facility) \(part) normals")
                for t in stride(from: 0, to: mesh.indices.count, by: 3) {
                    let a = mesh.vertices[Int(mesh.indices[t])].position
                    let b = mesh.vertices[Int(mesh.indices[t + 1])].position
                    let c = mesh.vertices[Int(mesh.indices[t + 2])].position
                    XCTAssertGreaterThan((b - a).cross(c - a).length, 1e-6, "\(facility) \(part) triangle \(t / 3) is degenerate")
                }
                XCTAssertGreaterThanOrEqual(mesh.bounds?.min.y ?? -1, -0.01, "\(facility) \(part) stays on or above the ground")
            }
            // The roof sits over the shell's walls.
            let shellTop = assembly.shell.bounds?.max.y ?? 0, roofBottom = assembly.roof.bounds?.min.y ?? 0
            XCTAssertGreaterThanOrEqual(roofBottom, shellTop - 1.5, "\(facility)")
        }
    }

    func testTheWorkshopStandsOnTheDepotKitsTracks() {
        let part = Map3DCutawayMeshBuilder.workshopPart
        XCTAssertEqual(part.trackCentres, Map3DDepotYardKit.part(.shedMiddle, system: .taiwanRail, tracks: 2).trackCentres)
        let assembly = Map3DCutawayMeshBuilder.assembly(for: .depotWorkshop)
        let colours = Set(assembly.interior.vertices.map(\.color))
        XCTAssertTrue(colours.contains(Map3DPalette.warningYellow), "the crane's yellow")
        let bounds = assembly.shell.bounds
        let wide = (bounds?.max.z ?? 0) - (bounds?.min.z ?? 0)
        XCTAssertGreaterThanOrEqual(wide, part.width, "the kit's width")
        XCTAssertLessThanOrEqual(wide, part.width + 0.5, "with the head's piers and the windows")
    }

    func testTheControlCentreWallLightsItsLines() {
        let quiet = Map3DCutawayMeshBuilder.assembly(for: .operationsControlCenter)
        let lit = Map3DCutawayMeshBuilder.assembly(for: .operationsControlCenter, wallBands: [.nominal, .watch, .congested])
        XCTAssertEqual(quiet.triangleCount, lit.triangleCount)
        let colours = Set(lit.interior.vertices.map(\.color))
        for status in Map3DCutawayStatus.allCases { XCTAssertTrue(colours.contains(status.lampColor), "\(status)") }
        XCTAssertFalse(Set(quiet.interior.vertices.map(\.color)).contains(Map3DCutawayStatus.congested.lampColor))
    }

    func testTheRoofLiftsAndFades() {
        let assembly = Map3DCutawayMeshBuilder.assembly(for: .depotWorkshop)
        let closed = assembly.roofTransform(progress: 0), open = assembly.roofTransform(progress: 1)
        XCTAssertEqual(closed.lift, 0)
        XCTAssertEqual(closed.opacity, 1)
        XCTAssertTrue(closed.isVisible)
        XCTAssertEqual(open.lift, assembly.roofLift)
        XCTAssertEqual(open.opacity, 0)
        XCTAssertFalse(open.isVisible)
        XCTAssertEqual(assembly.roofTransform(progress: 0.5).lift, assembly.roofLift / 2, accuracy: 1e-5)
        XCTAssertEqual(assembly.roofTransform(progress: -2), closed)
        XCTAssertEqual(assembly.roofTransform(progress: 5), open)
        XCTAssertEqual(assembly.roofTransform(progress: .nan), closed)
        var previous = closed
        for step in 1...20 {
            let now = assembly.roofTransform(progress: Float(step) / 20)
            XCTAssertGreaterThanOrEqual(now.lift, previous.lift)
            XCTAssertLessThanOrEqual(now.opacity, previous.opacity)
            previous = now
        }
    }

    func testEveryBuildingHasThreeOrFourSpots() {
        for facility in Map3DCutawayFacilityKind.allCases {
            XCTAssertTrue((3...4).contains(facility.hotspotKinds.count), "\(facility)")
            XCTAssertTrue(facility.hotspotKinds.allSatisfy { $0.facility == facility })
        }
        XCTAssertEqual(Map3DCutawayFacilityKind.depotWorkshop.hotspotKinds, [.inspectionPit, .overheadCrane, .bogieBay])
    }

    func testTheFacilitiesAndSpotsAreNamedInEveryLanguage() {
        for language in DisplayLanguage.allCases {
            let names = Map3DCutawayFacilityKind.allCases.map { $0.title(in: language) }
                + Map3DCutawayHotspotKind.allCases.map { $0.title(in: language) }
                + Map3DCutawayStatus.allCases.map { $0.title(in: language) }
            XCTAssertEqual(Set(names).count, names.count, "\(language)")
            XCTAssertTrue(names.allSatisfy { !$0.isEmpty })
        }
        XCTAssertEqual(Map3DCutawayFacilityKind.operationsControlCenter.title(in: .traditionalChinese), "行控中心")
        XCTAssertNotEqual(Map3DCutawayFacilityKind.operationsControlCenter.title(in: .japanese), "Operations Control Centre")
        XCTAssertNotEqual(Map3DCutawayHotspotKind.overheadCrane.title(in: .japanese), "Overhead Crane")
    }

    // MARK: - The live numbers

    private func runningDemo() throws -> GameWorld {
        var world = DemoWorld.make(in: .traditionalChinese)
        try world.advance(ticks: 480)
        return world
    }

    func testTheCardsReadTheWorldAsItIs() throws {
        let world = try runningDemo()
        let before = world
        let running = world.trains.filter { $0.position != nil }
        let late = running.filter { (world.lateness(of: $0.id) ?? 0) > CompanyFigures.onTimeSeconds }
        for facility in Map3DCutawayFacilityKind.allCases {
            let snapshot = Map3DCutawayTelemetryBuilder.snapshot(from: world, facility: facility, language: .traditionalChinese)
            let m = snapshot.metrics
            XCTAssertEqual(m.fleet, world.trains.count)
            XCTAssertEqual(m.running, running.count)
            XCTAssertEqual(m.late, late.count)
            XCTAssertEqual(m.inDepot, world.trains.count - running.count)
            XCTAssertEqual(m.lines, world.lines.count)
            XCTAssertEqual(m.stations, world.stations.count)
            XCTAssertEqual(m.depots, world.stations.filter(\.isDepot).count)
            XCTAssertEqual(m.trackMetres, CompanyFigures(world: world).trackMetres)
            XCTAssertEqual(snapshot.status, m.status)
            XCTAssertEqual(snapshot.hotspots.map(\.kind), facility.hotspotKinds)
            XCTAssertTrue(snapshot.hotspots.allSatisfy { !$0.summary.isEmpty && !$0.title.isEmpty })
        }
        XCTAssertGreaterThan(world.trains.count, 0, "the demo has trains")
        XCTAssertGreaterThan(world.lines.count, 0, "the demo has lines")
        XCTAssertEqual(world, before, "reading changes nothing")
        let desks = Map3DCutawayTelemetryBuilder.snapshot(from: world, facility: .operationsControlCenter, language: .traditionalChinese)
            .hotspots.first { $0.kind == .dispatchDesks }
        XCTAssertEqual(desks?.summary, "運行中列車：\(running.count) 列 · 誤點：\(late.count) 列")
        let english = Map3DCutawayTelemetryBuilder.snapshot(from: world, facility: .depotWorkshop, language: .english)
        XCTAssertEqual(english.hotspots.first?.summary, "Trains in the depot: \(world.trains.count - running.count) of \(world.trains.count)")
    }

    func testTheWallShowsEachLinesStatus() throws {
        let world = try runningDemo()
        let snapshot = Map3DCutawayTelemetryBuilder.snapshot(from: world, facility: .operationsControlCenter, language: .english)
        XCTAssertFalse(world.lines.isEmpty)
        XCTAssertEqual(Map3DCutawayTelemetryBuilder.wallBands(for: world), snapshot.occWallStatusBands)
        XCTAssertEqual(snapshot.occWallStatusBands.count, min(world.lines.count, Map3DCutawayMeshBuilder.wallBandCount))
        for (line, band) in zip(world.lines, snapshot.occWallStatusBands) {
            let running = line.trains.filter { world.train(id: $0)?.position != nil }
            let late = running.filter { (world.lateness(of: $0) ?? 0) > CompanyFigures.onTimeSeconds }
            XCTAssertEqual(band, .of(running: running.count, late: late.count), "\(line.name)")
        }
        let wall = snapshot.hotspots.first { $0.kind == .occNetworkWall }
        XCTAssertTrue(wall?.summary.hasPrefix(snapshot.status.title(in: .english)) ?? false)
        XCTAssertTrue(wall?.summary.contains("Lines: \(world.lines.count)") ?? false)
        let noLines = GameWorld.newGame()
        let empty = Map3DCutawayTelemetryBuilder.snapshot(from: noLines, facility: .operationsControlCenter, language: .english)
        XCTAssertTrue(noLines.lines.isEmpty)
        XCTAssertEqual(Map3DCutawayTelemetryBuilder.wallBands(for: noLines), empty.occWallStatusBands)
        XCTAssertEqual(empty.occWallStatusBands, [.nominal], "no line: the network's own lamp")
        XCTAssertNil(empty.metrics.punctualityPermille)
        XCTAssertTrue(empty.hotspots.first { $0.kind == .occNetworkWall }?.summary.hasSuffix("On time: —") ?? false)
    }

    func testTheStatusFollowsTheShareLate() {
        XCTAssertEqual(Map3DCutawayStatus.of(running: 0, late: 0), .nominal)
        XCTAssertEqual(Map3DCutawayStatus.of(running: 20, late: 1), .nominal)
        XCTAssertEqual(Map3DCutawayStatus.of(running: 20, late: 2), .watch)
        XCTAssertEqual(Map3DCutawayStatus.of(running: 20, late: 3), .watch)
        XCTAssertEqual(Map3DCutawayStatus.of(running: 20, late: 4), .congested)
        XCTAssertEqual(Map3DCutawayStatus.of(running: 3, late: 9), .congested, "no more late than running")
        XCTAssertEqual(Map3DCutawayTelemetryBuilder.percentText(955), "96%")
        XCTAssertEqual(Map3DCutawayTelemetryBuilder.percentText(nil), "—")
        XCTAssertEqual(Map3DCutawayTelemetryBuilder.kilometresText(12_345), "12.3")
        XCTAssertEqual(Map3DCutawayTelemetryBuilder.kilometresText(0), "0.0")
    }

    // MARK: - Tapping a spot

    func testATapPicksTheSpotItLandsOn() throws {
        let world = try runningDemo()
        for facility in Map3DCutawayFacilityKind.allCases {
            let spots = Map3DCutawayTelemetryBuilder.snapshot(from: world, facility: facility, language: .english).hotspots
            for spot in spots {
                XCTAssertEqual(Map3DCutawayHitTest.pick(point: spot.position, in: spots), spot, "\(spot.kind) at its anchor")
                let nudge = spot.position + Map3DPoint(0, spot.radius * 0.3, 0)
                XCTAssertEqual(Map3DCutawayHitTest.pick(point: nudge, in: spots)?.kind, spot.kind, "\(spot.kind) nearby")
                let past = spot.position + Map3DPoint(0, spot.radius + 0.01, 0)
                XCTAssertNotEqual(Map3DCutawayHitTest.pick(point: past, in: spots)?.kind, spot.kind, "\(spot.kind) out of reach")
            }
            XCTAssertNil(Map3DCutawayHitTest.pick(point: Map3DPoint(0, 60, 0), in: spots), "\(facility) far above")
            XCTAssertNil(Map3DCutawayHitTest.pick(point: Map3DPoint(.nan, 0, 0), in: spots))
            XCTAssertNil(Map3DCutawayHitTest.pick(point: .zero, in: []))
        }
    }

    func testTheSpotsStandInsideTheirBuilding() {
        for facility in Map3DCutawayFacilityKind.allCases {
            guard let bounds = Map3DCutawayMeshBuilder.assembly(for: facility).shell.bounds else { return XCTFail("\(facility)") }
            for kind in facility.hotspotKinds {
                let p = kind.anchor
                XCTAssertTrue((bounds.min.x...bounds.max.x).contains(p.x) && (bounds.min.z...bounds.max.z).contains(p.z)
                              && (0...bounds.max.y).contains(p.y), "\(kind)")
            }
        }
    }
}

private extension Double {
    var floatValue: Float { Float(self) }
}

/// Decision 1615: the cutaway buildings stood beside the depots in the 3D
/// map (``Map3DCutawayPlacement``), the taps on their spots, and the scene
/// that records them.
@MainActor
final class Map3DCutawayPlacementTests: XCTestCase {
    private static let forwards = [Map3DPoint(1, 0, 0), Map3DPoint(0, 0, -1), Map3DPoint(0.6, 0.2, 0.8), Map3DPoint(-3, 0, 1)]

    private func assertNear(_ a: Map3DPoint, _ b: Map3DPoint, _ within: Float = 1e-3, _ message: String = "",
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan((a - b).length, within, "\(a) vs \(b) \(message)", file: file, line: line)
    }

    // MARK: Its own metres and the scene's

    func testItsOwnPointsGoIntoTheSceneAndBack() {
        let locals = [Map3DPoint.zero, Map3DPoint(10, 0, 0), Map3DPoint(0, 4, 0), Map3DPoint(0, 0, 6), Map3DPoint(-7.5, 2.25, 3.1)]
        for forward in Self.forwards {
            let placement = Map3DCutawayPlacement(facility: .operationsControlCenter, origin: Map3DPoint(120, 4, -70), forward: forward)
            XCTAssertEqual(placement.forward.y, 0, "laid level")
            XCTAssertEqual(placement.forward.length, 1, accuracy: 1e-5)
            assertNear(placement.right, placement.forward.cross(.up))
            for local in locals {
                let world = placement.worldPoint(fromLocal: local)
                assertNear(placement.localPoint(fromWorld: world), local, 1e-3, "\(forward)")
                XCTAssertEqual(world.y - placement.origin.y, local.y, accuracy: 1e-5, "up stays up")
            }
            // +x along forward, +z to its right seen from above.
            assertNear(placement.worldPoint(fromLocal: Map3DPoint(1, 0, 0)) - placement.origin, placement.forward)
        }
        // No level part: +x.
        XCTAssertEqual(Map3DCutawayPlacement(facility: .depotWorkshop, origin: .zero, forward: Map3DPoint(0, 1, 0)).forward, Map3DPoint(1, 0, 0))
        // A base over the floor, or not a number, is the floor's.
        XCTAssertEqual(Map3DCutawayPlacement(facility: .depotWorkshop, origin: Map3DPoint(0, 3, 0), forward: Map3DPoint(1, 0, 0), baseY: 9).baseY, 3)
        XCTAssertEqual(Map3DCutawayPlacement(facility: .depotWorkshop, origin: Map3DPoint(0, 3, 0), forward: Map3DPoint(1, 0, 0), baseY: .nan).baseY, 3)
        XCTAssertFalse(Map3DCutawayPlacement(facility: .depotWorkshop, origin: Map3DPoint(0, 3, 0), forward: Map3DPoint(1, 0, 0)).hasBase)
        XCTAssertTrue(Map3DCutawayPlacement(facility: .depotWorkshop, origin: Map3DPoint(0, 3, 0), forward: Map3DPoint(1, 0, 0), baseY: 1).hasBase)
    }

    /// The same turn as the mesh's own `append(_:at:forward:)`, which the
    /// frame stands the buildings with.
    func testItTurnsAsTheMeshAppendDoes() {
        var local = Map3DMesh()
        local.addBox(base: Map3DPoint(3, 1, -2), forward: Map3DPoint(1, 0, 0), length: 2, width: 1.5, height: 1, top: 0xFFFFFF, side: 0xFFFFFF)
        local.addBox(base: Map3DPoint(-6, 0, 4), forward: Map3DPoint(0, 0, 1), length: 1, width: 3, height: 2, top: 0xFFFFFF, side: 0xFFFFFF)
        for forward in Self.forwards {
            let placement = Map3DCutawayPlacement(facility: .signalAndPowerRoom, origin: Map3DPoint(-40, 7, 15), forward: forward)
            var placed = Map3DMesh()
            placed.append(local, at: placement.origin, forward: forward)
            XCTAssertEqual(placed.vertices.count, local.vertices.count)
            for (before, after) in zip(local.vertices, placed.vertices) {
                assertNear(placement.worldPoint(fromLocal: before.position), after.position, 1e-3, "\(forward)")
                assertNear(placement.localPoint(fromWorld: after.position), before.position, 1e-3, "\(forward)")
            }
        }
    }

    func testTheBoxesHoldEachBuilding() {
        for facility in Map3DCutawayFacilityKind.allCases {
            let assembly = Map3DCutawayMeshBuilder.assembly(for: facility)
            let placement = Map3DCutawayPlacement(facility: facility, origin: .zero, forward: Map3DPoint(1, 0, 0))
            let box = placement.localBounds
            XCTAssertEqual(box, Map3DCutawayPlacement.bounds(of: facility))
            for mesh in [assembly.shell, assembly.roof, assembly.interior] {
                for vertex in mesh.vertices { XCTAssertTrue(box.contains(vertex.position, margin: 1e-4), "\(facility) \(vertex.position)") }
            }
            XCTAssertEqual(box.min.y, 0, accuracy: 1e-4, "\(facility) stands on its floor")
            let corners = placement.footprint
            XCTAssertEqual(corners.count, 4)
            XCTAssertEqual((corners[0] - corners[3]).length, box.size.x, accuracy: 1e-3)
            XCTAssertEqual((corners[1] - corners[0]).length, box.size.z, accuracy: 1e-3)
            for kind in facility.hotspotKinds { XCTAssertTrue(box.contains(kind.anchor), "\(kind)") }
        }
        let centre = Map3DCutawayPlacement.bounds(of: .operationsControlCenter).size
        XCTAssertGreaterThanOrEqual(centre.x, Map3DCutawayMeshBuilder.centreLength)
        XCTAssertGreaterThanOrEqual(centre.z, Map3DCutawayMeshBuilder.centreWidth)
        let room = Map3DCutawayPlacement.bounds(of: .signalAndPowerRoom).size
        XCTAssertGreaterThanOrEqual(room.x, Map3DCutawayMeshBuilder.roomLength)
        XCTAssertGreaterThanOrEqual(room.z, Map3DCutawayMeshBuilder.roomWidth)
        XCTAssertGreaterThanOrEqual(Map3DCutawayPlacement.bounds(of: .depotWorkshop).size.x, Map3DCutawayMeshBuilder.workshopLength)
    }

    // MARK: Drawn

    func testTheRoofLiftsAndIsLeftOutOnceFaded() throws {
        let assembly = Map3DCutawayMeshBuilder.assembly(for: .depotWorkshop)
        let placement = Map3DCutawayPlacement(facility: .depotWorkshop, origin: Map3DPoint(5, 6, 5), forward: Map3DPoint(0, 0, 1), baseY: 2)
        var body = Map3DMesh()
        placement.addBody(of: assembly, to: &body)
        XCTAssertGreaterThan(body.vertices.count, assembly.shell.vertices.count + assembly.interior.vertices.count, "and its base")
        let lowest = try XCTUnwrap(body.bounds).min.y
        XCTAssertEqual(lowest, 2, accuracy: 1e-4, "the base reaches down to baseY")
        var closed = Map3DMesh(), half = Map3DMesh(), open = Map3DMesh()
        XCTAssertTrue(placement.addRoof(of: assembly, progress: 0, to: &closed))
        XCTAssertTrue(placement.addRoof(of: assembly, progress: 0.5, to: &half))
        XCTAssertFalse(placement.addRoof(of: assembly, progress: 1, to: &open))
        XCTAssertTrue(open.vertices.isEmpty)
        let rise = try XCTUnwrap(half.bounds).min.y - XCTUnwrap(closed.bounds).min.y
        XCTAssertEqual(rise, assembly.roofTransform(progress: 0.5).lift, accuracy: 1e-3)
        // Just under the fade's threshold it is still drawn; past it, not.
        var nearlyOpen = Map3DMesh()
        XCTAssertFalse(placement.addRoof(of: assembly, progress: 0.97, to: &nearlyOpen), "opacity under the threshold")
        XCTAssertLessThan(assembly.roofTransform(progress: 0.97).opacity, Map3DCutawayPlacement.roofShownOpacity)
        XCTAssertTrue(placement.isNear(Map3DPoint(5, 6, 5 + Map3DCutawayPlacement.drawRange - 1)))
        XCTAssertFalse(placement.isNear(Map3DPoint(5, 6, 5 + Map3DCutawayPlacement.drawRange + 1)))
    }

    // MARK: Taps

    func testATapOnASpotOpensItsCard() throws {
        let world = DemoWorld.make(in: .english)
        for facility in Map3DCutawayFacilityKind.allCases {
            for forward in Self.forwards {
                let placement = Map3DCutawayPlacement(facility: facility, origin: Map3DPoint(200, 12, -90), forward: forward, baseY: 10)
                for kind in facility.hotspotKinds {
                    let spot = placement.worldPoint(fromLocal: kind.anchor)
                    for from in [Map3DPoint(0, 80, 0), Map3DPoint(30, 45, -25), Map3DPoint(-20, 60, 35)] {
                        let ray = Map3DRay(origin: spot + from, direction: -from)
                        XCTAssertNotNil(placement.intersect(ray: ray))
                        let pick = try XCTUnwrap(Map3DCutawayPlacement.pickHotspot(ray: ray, placements: [placement], world: world, language: .english),
                                                 "\(kind) from \(from)")
                        XCTAssertEqual(pick.hotspot.kind, kind, "\(forward) from \(from)")
                        XCTAssertEqual(pick.placement, placement)
                        XCTAssertEqual(pick.facility, facility)
                        XCTAssertEqual(pick.snapshot, Map3DCutawayTelemetryBuilder.snapshot(from: world, facility: facility, language: .english))
                        XCTAssertEqual(pick.hotspot, pick.snapshot.hotspots.first { $0.kind == kind })
                        XCTAssertFalse(pick.hotspot.summary.isEmpty)
                    }
                }
            }
        }
    }

    func testATapAwayFromTheSpotsOpensNoCard() {
        let world = DemoWorld.make(in: .english)
        let placement = Map3DCutawayPlacement(facility: .operationsControlCenter, origin: Map3DPoint(50, 0, 50), forward: Map3DPoint(0, 0, 1))
        // Past the building, beside it.
        let beside = Map3DRay(origin: Map3DPoint(150, 40, 50), direction: Map3DPoint(0, -1, 0))
        XCTAssertNil(placement.intersect(ray: beside))
        XCTAssertNil(Map3DCutawayPlacement.pickHotspot(ray: beside, placements: [placement], world: world, language: .english))
        // Looking away from it.
        let away = Map3DRay(origin: Map3DPoint(50, 40, 50), direction: Map3DPoint(0, 1, 0))
        XCTAssertNil(placement.intersect(ray: away))
        XCTAssertNil(Map3DCutawayPlacement.pickHotspot(ray: away, placements: [placement], world: world, language: .english))
        // Into its corner, far from every spot.
        let corner = Map3DRay(origin: placement.worldPoint(fromLocal: Map3DPoint(10, 40, 7)), direction: Map3DPoint(0, -1, 0))
        XCTAssertNotNil(placement.intersect(ray: corner))
        XCTAssertNil(Map3DCutawayPlacement.pickHotspot(ray: corner, placements: [placement], world: world, language: .english))
        XCTAssertNil(Map3DCutawayPlacement.pickHotspot(ray: corner, placements: [], world: world, language: .english))
        // A ray that is not a number meets nothing.
        XCTAssertNil(placement.intersect(ray: Map3DRay(origin: Map3DPoint(.nan, 0, 0), direction: Map3DPoint(0, -1, 0))))
    }

    func testTheNearerBuildingAlongTheRayTakesTheTap() throws {
        let world = DemoWorld.make(in: .english)
        let near = Map3DCutawayPlacement(facility: .signalAndPowerRoom, origin: Map3DPoint(0, 0, 0), forward: Map3DPoint(1, 0, 0))
        let far = Map3DCutawayPlacement(facility: .signalAndPowerRoom, origin: Map3DPoint(40, 0, 0), forward: Map3DPoint(1, 0, 0))
        let anchor = Map3DCutawayHotspotKind.signalInterlocking.anchor
        let ray = Map3DRay(origin: Map3DPoint(-100, anchor.y, anchor.z), direction: Map3DPoint(1, 0, 0))
        let pick = try XCTUnwrap(Map3DCutawayPlacement.pickHotspot(ray: ray, placements: [far, near], world: world, language: .english))
        XCTAssertEqual(pick.placement, near)
        XCTAssertEqual(pick.hotspot.kind, .signalInterlocking)
        let back = Map3DRay(origin: Map3DPoint(200, anchor.y, anchor.z), direction: Map3DPoint(-1, 0, 0))
        XCTAssertEqual(try XCTUnwrap(Map3DCutawayPlacement.pickHotspot(ray: back, placements: [near, far], world: world, language: .english)).placement, far)
    }

    // MARK: Beside the depots

    /// Map3DDepotFacilitiesTests' depot yard at the east end of a line.
    private func depotWorld() throws -> (withDepot: GameWorld, plain: GameWorld) {
        var world = GameWorld(
            bounds: try WorldBounds(width: 65_536, height: 16_384), economy: GameEconomy(balance: 10_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 600), speed: .paused)
        )
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 16_384, y: 8_192))
        let edge = try world.buildTrackEdge(from: a, to: b)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 3_072, y: 8_704)).id
        try world.addTrackPlatform(west, on: edge, from: 1_024, to: 5_120)
        let session = GameSession(world: world)
        session.selectTool(.network)
        session.setNetworkMode(.depot)
        session.tapNetwork(at: PlanPoint(x: 16_400, y: 8_200), reach: 64)
        session.addDepotYard()
        let withDepot = session.world
        let depot = try XCTUnwrap(withDepot.stations.first(where: \.isDepot))
        var plain = withDepot
        try plain.setStationDepot(depot.id, to: false)
        return (withDepot, plain)
    }

    private func built(_ world: GameWorld) -> Map3DScene.Builder {
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        _ = builder.addStations(snapshot, frame: nil)
        return builder
    }

    func testADepotStandsItsCutawaysClearOfTheTrack() throws {
        let (withDepot, plain) = try depotWorld()
        let builder = built(withDepot)
        let placed = builder.state.stations.cutawayFacilities
        XCTAssertEqual(placed.map(\.facility), [.operationsControlCenter, .signalAndPowerRoom, .depotWorkshop])
        XCTAssertTrue(built(plain).state.stations.cutawayFacilities.isEmpty, "none without a depot")
        let track = builder.state.track.trackLines.flatMap(\.points)
        for (index, placement) in placed.enumerated() {
            XCTAssertLessThanOrEqual(placement.baseY, placement.origin.y)
            XCTAssertTrue(placement.origin.y.isFinite)
            // No track within 4 m of its footprint.
            let corners = placement.footprint
            let middle = corners.reduce(Map3DPoint.zero) { $0 + $1 } * 0.25
            let along = try XCTUnwrap((corners[0] - corners[3]).normalized), across = try XCTUnwrap((corners[1] - corners[0]).normalized)
            let halfAlong = (corners[0] - corners[3]).length / 2, halfAcross = (corners[1] - corners[0]).length / 2
            let inside = track.filter { p in
                let d = p - middle
                return abs(d.dot(along)) < halfAlong + 3.9 && abs(d.dot(across)) < halfAcross + 3.9
            }
            XCTAssertTrue(inside.isEmpty, "\(placement.facility): \(inside.prefix(3))")
            // Nor any piece of track between its points.
            var crossing: [(Map3DPoint, Map3DPoint)] = []
            for line in builder.state.track.trackLines {
                for (a, b) in zip(line.points, line.points.dropFirst()) {
                    let over = (0...200).contains { (step: Int) -> Bool in
                        let d = a + (b - a) * (Float(step) / 200) - middle
                        return abs(d.dot(along)) < halfAlong + 3.9 && abs(d.dot(across)) < halfAcross + 3.9
                    }
                    if over { crossing.append((a, b)) }
                }
            }
            XCTAssertTrue(crossing.isEmpty, "\(placement.facility) over the track: \(crossing.prefix(2))")
            XCTAssertTrue(builder.isClearOfTrackSpans(corners))
            // On no station building, the shed, nor another cutaway.
            XCTAssertFalse(Map3DScene.Builder.overlaps(corners, builder.state.stations.houseFootprints), "\(placement.facility)")
            let others = placed.enumerated().filter { $0.offset != index }.map(\.element.footprint)
            XCTAssertFalse(Map3DScene.Builder.overlaps(corners, others), "\(placement.facility)")
        }
    }

    func testTheSceneKeepsItsCutawaysAsItIsBuiltAgain() throws {
        let (withDepot, plain) = try depotWorld()
        let old = Map3DScene(world: withDepot)
        XCTAssertEqual(old.cutawayFacilities.map(\.facility), [.operationsControlCenter, .signalAndPowerRoom, .depotWorkshop])
        let grid = Map3DStreaming(scene: old, map: WorldRegion(bounds: withDepot.bounds))
        let cutawayKeys = Set(old.cutawayFacilities.map { grid.key(of: $0.origin) })
        // Nothing built again: the same.
        XCTAssertEqual(Map3DScene(rebuilding: [], of: old, world: withDepot).cutawayFacilities, old.cutawayFacilities)
        // Built again away from them: kept as they were.
        let all = Set(old.chunks.map { Map3DStreaming.Key(column: $0.column, row: $0.row) })
        if let elsewhere = all.subtracting(cutawayKeys).min(by: { ($0.row, $0.column) < ($1.row, $1.column) }) {
            let kept = Map3DScene(rebuilding: [elsewhere], of: old, world: withDepot)
            XCTAssertEqual(Set(kept.cutawayFacilities), Set(old.cutawayFacilities))
        }
        // Built again where they stand: stood again the same.
        let again = Map3DScene(rebuilding: cutawayKeys, of: old, world: withDepot)
        XCTAssertEqual(again.cutawayFacilities.count, old.cutawayFacilities.count)
        for placement in old.cutawayFacilities {
            let match = again.cutawayFacilities.first { $0.facility == placement.facility }
            XCTAssertNotNil(match, "\(placement.facility)")
            if let match {
                XCTAssertLessThan((match.origin - placement.origin).length, 0.01, "\(placement.facility)")
                XCTAssertEqual(match.forward, placement.forward)
            }
        }
        // The depot made a plain station: they go with it.
        XCTAssertTrue(Map3DScene(rebuilding: cutawayKeys, of: old, world: plain).cutawayFacilities.isEmpty)
    }
}
