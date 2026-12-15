import Foundation
import GameCore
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
        XCTAssertEqual(snapshot.occWallStatusBands.count, min(world.lines.count, Map3DCutawayMeshBuilder.wallBandCount))
        for (line, band) in zip(world.lines, snapshot.occWallStatusBands) {
            let running = line.trains.filter { world.train(id: $0)?.position != nil }
            let late = running.filter { (world.lateness(of: $0) ?? 0) > CompanyFigures.onTimeSeconds }
            XCTAssertEqual(band, .of(running: running.count, late: late.count), "\(line.name)")
        }
        let wall = snapshot.hotspots.first { $0.kind == .occNetworkWall }
        XCTAssertTrue(wall?.summary.hasPrefix(snapshot.status.title(in: .english)) ?? false)
        XCTAssertTrue(wall?.summary.contains("Lines: \(world.lines.count)") ?? false)
        let empty = Map3DCutawayTelemetryBuilder.snapshot(from: GameWorld.newGame(), facility: .operationsControlCenter, language: .english)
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
