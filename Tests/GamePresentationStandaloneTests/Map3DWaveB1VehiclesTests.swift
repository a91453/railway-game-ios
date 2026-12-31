import Foundation
@testable import GameCore
@testable import GamePresentation
import Map3DMeshData
import XCTest

/// Decision 1666: Wave B1 special, logistics, heavy and far-LOD passenger
/// street vehicles (9 archetypes, 16 encoded GLBs) wired via dedicated
/// lazy GPU prototypes without touching `Map3DModelPack.standard`.
final class Map3DWaveB1VehiclesTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let expectedTriangles: [String: Int] = [
        "veh-fire-truck": 948,
        "veh-fire-truck-far": 420,
        "veh-ambulance": 816,
        "veh-ambulance-far": 404,
        "veh-logistics-van": 592,
        "veh-logistics-van-far": 220,
        "veh-box-truck": 716,
        "veh-box-truck-far": 332,
        "veh-semi-flatbed": 1_176,
        "veh-semi-flatbed-far": 492,
        "veh-tow-truck": 644,
        "veh-tow-truck-far": 292,
        "veh-dump-truck": 684,
        "veh-dump-truck-far": 300,
        "car-sedan-far": 100,
        "car-compact-far": 100,
    ]

    /// All 16 GLB meshes decode with exact triangle/vertex counts, zero dropped
    /// faces, finite coordinates, closed outward CCW winding, grounded `Z = 0`,
    /// horizontal centring, and exact bounding dimensions.
    func testAllSixteenMeshesDecodeWithExactCountsBoundsAndWinding() throws {
        // Decision 2336: the regions' own come after them.
        XCTAssertEqual(Map3DStreetVehiclesWaveB1.encodedPrototypes.count, 16)
        XCTAssertEqual(Array(Map3DStreetVehiclesWaveB1.prototypes.prefix(16)), Map3DStreetVehiclesWaveB1.encodedPrototypes)
        XCTAssertEqual(Map3DStreetVehiclesWaveB1Mesh.encoded.count, 16)
        XCTAssertEqual(
            Set(Map3DStreetVehiclesWaveB1.encodedPrototypes.map(\.meshKey)),
            Set(Self.expectedTriangles.keys)
        )

        var totalTriangles = 0
        for (index, entry) in Map3DStreetVehiclesWaveB1.encodedPrototypes.enumerated() {
            XCTAssertEqual(
                Map3DStreetVehiclesWaveB1.prototypeIndex(for: entry.kind, far: entry.far),
                index,
                "\(entry.meshKey) prototype index"
            )
            let mesh = try XCTUnwrap(Map3DStreetVehiclesWaveB1.prototypeModel(at: index), entry.meshKey)
            let direct = Map3DStreetVehiclesWaveB1.model(entry.kind, far: entry.far)
            XCTAssertEqual(mesh.name, entry.meshKey)
            XCTAssertEqual(direct.vertices.count, mesh.vertices.count, entry.meshKey)

            let expectedTris = try XCTUnwrap(Self.expectedTriangles[entry.meshKey], entry.meshKey)
            XCTAssertEqual(mesh.triangleCount, expectedTris, "\(entry.meshKey) exact triangle count (0 dropped)")
            XCTAssertEqual(mesh.vertexCount, expectedTris * 3, "\(entry.meshKey) vertex count")
            totalTriangles += mesh.triangleCount

            // Every coordinate & normal is finite (no Int16 overflow / NaN).
            XCTAssertTrue(
                mesh.vertices.allSatisfy {
                    $0.x.isFinite && $0.y.isFinite && $0.z.isFinite
                        && $0.nx.isFinite && $0.ny.isFinite && $0.nz.isFinite
                },
                "\(entry.meshKey) finite vertices"
            )

            // Exact physical dimensions, centred horizontally, wheels grounded at Z = 0.
            let size = entry.kind.size(far: entry.far)
            XCTAssertEqual(mesh.maximum.x - mesh.minimum.x, size.length, accuracy: 0.01, "\(entry.meshKey) length")
            XCTAssertEqual(mesh.maximum.y - mesh.minimum.y, size.width, accuracy: 0.01, "\(entry.meshKey) width")
            XCTAssertEqual(mesh.maximum.z - mesh.minimum.z, size.height, accuracy: 0.01, "\(entry.meshKey) height")
            XCTAssertEqual(mesh.minimum.z, 0, accuracy: 0.005, "\(entry.meshKey) grounded at z = 0")
            XCTAssertEqual(mesh.minimum.x + mesh.maximum.x, 0, accuracy: 0.01, "\(entry.meshKey) centred on x")
            XCTAssertEqual(mesh.minimum.y + mesh.maximum.y, 0, accuracy: 0.01, "\(entry.meshKey) centred on y")

            // Verified closed outward CCW solid so Metal `.back` culling is safe.
            let report = Map3DClosedMeshAudit.audit(mesh)
            XCTAssertTrue(
                report.isClosedOutwardCCW,
                "\(entry.meshKey) must be closed outward CCW: \(report)"
            )
        }
        XCTAssertEqual(totalTriangles, 8_236, "total Wave B1 triangles across all 16 GLBs")
        XCTAssertNil(Map3DStreetVehiclesWaveB1.prototypeModel(at: -1))
        XCTAssertNil(Map3DStreetVehiclesWaveB1.prototypeModel(at: Map3DStreetVehiclesWaveB1.prototypes.count))
    }

    /// Every dual-LOD vehicle's far mesh stays strictly under 50% of its near
    /// triangle count with near-identical bounds, and both far passenger cars
    /// match their near counterparts (`tw-sedan`, `jp-kei-wagon`) at <= 15% triangles.
    func testFarLODRatiosAndPassengerLODSizeParity() {
        for kind in Map3DStreetVehiclesWaveB1.Kind.specialKinds {
            let near = Map3DStreetVehiclesWaveB1.model(kind, far: false)
            let far = Map3DStreetVehiclesWaveB1.model(kind, far: true)
            XCTAssertLessThan(
                Double(far.triangleCount) / Double(near.triangleCount),
                0.50,
                "\(kind) far/near triangle ratio must be < 50%"
            )
            XCTAssertEqual(far.maximum.x - far.minimum.x, near.maximum.x - near.minimum.x, accuracy: 0.05, "\(kind) length parity")
            XCTAssertEqual(far.maximum.y - far.minimum.y, near.maximum.y - near.minimum.y, accuracy: 0.06, "\(kind) width parity")
            XCTAssertEqual(far.maximum.z, near.maximum.z, accuracy: 0.05, "\(kind) height parity")
        }

        let sedanNear = Map3DTaiwanCars.model(.car)
        let sedanFar = Map3DStreetVehiclesWaveB1.model(.sedanFar, far: true)
        XCTAssertEqual(sedanFar.triangleCount, 100)
        XCTAssertLessThan(Double(sedanFar.triangleCount) / Double(sedanNear.triangleCount), 0.15)
        XCTAssertEqual(sedanFar.maximum.x - sedanFar.minimum.x, Map3DTaiwanCars.size(.car).length, accuracy: 0.02)
        XCTAssertEqual(sedanFar.maximum.y - sedanFar.minimum.y, Map3DTaiwanCars.size(.car).width, accuracy: 0.02)
        XCTAssertEqual(sedanFar.maximum.z, Map3DTaiwanCars.size(.car).height, accuracy: 0.02)

        let compactNear = Map3DJapanCars.model(.keiWagon)
        let compactFar = Map3DStreetVehiclesWaveB1.model(.compactFar, far: true)
        XCTAssertEqual(compactFar.triangleCount, 100)
        XCTAssertLessThan(Double(compactFar.triangleCount) / Double(compactNear.triangleCount), 0.15)
        XCTAssertEqual(compactFar.maximum.x - compactFar.minimum.x, Map3DJapanCars.size(.keiWagon).length, accuracy: 0.02)
        XCTAssertEqual(compactFar.maximum.y - compactFar.minimum.y, Map3DJapanCars.size(.keiWagon).width, accuracy: 0.02)
        XCTAssertEqual(compactFar.maximum.z, Map3DJapanCars.size(.keiWagon).height, accuracy: 0.02)
    }

    /// 100% existing `Map3DPalette` colours (zero custom colours, zero bare
    /// hex literals in source), strict night-glow lamp slots `[10, 11, 12]`,
    /// and exact instance body-tint slot placement.
    func testPaletteGuardLampsAndInstanceTintInvariants() throws {
        XCTAssertEqual(Map3DStreetVehiclesWaveB1.meshPalette.count, 13)
        XCTAssertEqual(Map3DStreetVehiclesWaveB1.lampIndices, [10, 11, 12])

        // Verify zero bare rgb(0x...) literals in Map3DStreetVehiclesWaveB1.swift.
        let sourceURL = Self.root.appendingPathComponent("Sources/GamePresentation/Map3DStreetVehiclesWaveB1.swift")
        let sourceText = try String(contentsOf: sourceURL, encoding: .utf8)
        let bareHexRegex = try NSRegularExpression(pattern: #"\brgb(?:Color)?\(0x[0-9A-Fa-f]{6}\)"#)
        XCTAssertEqual(
            bareHexRegex.numberOfMatches(in: sourceText, range: NSRange(sourceText.startIndex..., in: sourceText)),
            0,
            "Map3DStreetVehiclesWaveB1.swift must use Map3DPalette constants with zero bare rgb(0x...) literals"
        )

        // Verify all 13 palette slots match exact Map3DPalette constants.
        let expectedOpaquePalette: [UInt32] = [
            Map3DPalette.mtrCharcoal,
            Map3DPalette.slateRoofTile,
            Map3DPalette.steel,
            Map3DPalette.paneSky,
            Map3DPalette.tileWhite,
            Map3DPalette.tileWhite,
            Map3DPalette.containers[0],
            Map3DPalette.canopy,
            Map3DPalette.slatGold,
            Map3DPalette.ballast,
            Map3DPalette.tunnelLamp,
            Map3DPalette.taipeiTempleColumnDeep,
            Map3DPalette.taipeiTempleRidgeGold,
        ]
        for (slot, expected) in expectedOpaquePalette.enumerated() {
            let actual = Map3DStreetVehiclesWaveB1.meshPalette[slot]
            XCTAssertEqual(actual | 0xFF00_0000, expected, "palette slot \(slot)")
            if slot == 4 {
                XCTAssertEqual(actual >> 24, 0, "slot 4 (bodyTint) must have alpha 0")
            } else {
                XCTAssertEqual(actual >> 24, 0xFF, "slot \(slot) must be opaque")
            }
        }

        let allowedColours = Set(Map3DStreetVehiclesWaveB1.meshPalette)
        let allowedLampColours: Set<UInt32> = [
            Map3DPalette.tunnelLamp,
            Map3DPalette.taipeiTempleColumnDeep,
            Map3DPalette.taipeiTempleRidgeGold,
        ]

        for entry in Map3DStreetVehiclesWaveB1.encodedPrototypes {
            let mesh = Map3DStreetVehiclesWaveB1.model(entry.kind, far: entry.far)
            XCTAssertTrue(mesh.vertices.allSatisfy { allowedColours.contains($0.color) }, "\(entry.meshKey) palette-only vertices")

            // Instance body-tint check.
            let tinted = mesh.vertices.filter { $0.color >> 24 == 0 }
            if entry.kind.usesInstanceBodyTint {
                XCTAssertGreaterThan(tinted.count, 0, "\(entry.meshKey) must expose bodyTint vertices")
            } else {
                XCTAssertTrue(tinted.isEmpty, "\(entry.meshKey) fixed-livery vehicle must have 0 bodyTint vertices")
            }

            // Night-glowing lamps check.
            let glowing = mesh.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(glowing.isEmpty, "\(entry.meshKey) must have glowing head/tail lamps")
            XCTAssertTrue(glowing.allSatisfy { allowedLampColours.contains($0.color) }, "\(entry.meshKey) only lamp slots glow")
            XCTAssertTrue(glowing.contains { $0.color == Map3DPalette.tunnelLamp }, "\(entry.meshKey) front headlamps")
            XCTAssertTrue(glowing.contains { $0.color == Map3DPalette.taipeiTempleColumnDeep }, "\(entry.meshKey) rear tail lamps")
            let hasBeacon = glowing.contains { $0.color == Map3DPalette.taipeiTempleRidgeGold }
            XCTAssertEqual(hasBeacon, entry.kind.hasRoofBeacon, "\(entry.meshKey) roof beacon presence")
        }

        // Ambulance carries warm-white body with red & blue stripes (no custom colours).
        let ambulance = Map3DStreetVehiclesWaveB1.model(.ambulance, far: false)
        XCTAssertTrue(ambulance.vertices.contains { $0.color == Map3DPalette.tileWhite })
        XCTAssertTrue(ambulance.vertices.contains { $0.color == Map3DPalette.containers[0] })
        XCTAssertTrue(ambulance.vertices.contains { $0.color == Map3DPalette.canopy })
    }

    /// Locks model-space `+X` forward / `Z = 0` ground AND world-space
    /// `Map3DInstance.prop` transform (`forward` heading, `Y = 0` ground).
    func testForwardOrientationAndWorldGroundTransformForAllSixteenMeshes() {
        for (slot, entry) in Map3DStreetVehiclesWaveB1.encodedPrototypes.enumerated() {
            let mesh = Map3DStreetVehiclesWaveB1.model(entry.kind, far: entry.far)
            let halfLength = entry.kind.size(far: entry.far).length / 2

            // Model space: headlights at +X, taillights at -X.
            let frontVerts = mesh.vertices.filter { $0.color == Map3DPalette.tunnelLamp }
            let rearVerts = mesh.vertices.filter { $0.color == Map3DPalette.taipeiTempleColumnDeep }
            XCTAssertFalse(frontVerts.isEmpty, entry.meshKey)
            XCTAssertFalse(rearVerts.isEmpty, entry.meshKey)
            let meanFrontX = frontVerts.map(\.x).reduce(0, +) / Float(frontVerts.count)
            let meanRearX = rearVerts.map(\.x).reduce(0, +) / Float(rearVerts.count)
            XCTAssertGreaterThan(meanFrontX, halfLength * 0.70, "\(entry.meshKey) headlights must face +X")
            XCTAssertLessThan(meanRearX, -halfLength * 0.70, "\(entry.meshKey) taillights must face -X")

            // World space via Map3DInstance.prop heading south (+Z) and west (-X).
            let southProp = Map3DInstance.prop(slot, at: .zero, forward: Map3DPoint(0, 0, 1), scale: 1, tint: Map3DPalette.tileWhite)
            let westProp = Map3DInstance.prop(slot, at: .zero, forward: Map3DPoint(-1, 0, 0), scale: 1, tint: Map3DPalette.tileWhite)

            func transform(_ p: Map3DPoint, by t: [Float]) -> Map3DPoint {
                Map3DPoint(
                    t[0] * p.x + t[4] * p.y + t[8] * p.z + t[12],
                    t[1] * p.x + t[5] * p.y + t[9] * p.z + t[13],
                    t[2] * p.x + t[6] * p.y + t[10] * p.z + t[14]
                )
            }

            let southWorld = mesh.vertices.map { transform($0.position, by: southProp.transform) }
            let minY = southWorld.map(\.y).min() ?? .infinity
            let maxY = southWorld.map(\.y).max() ?? -.infinity
            XCTAssertEqual(minY, 0, accuracy: 0.005, "\(entry.meshKey) world ground y = 0")
            XCTAssertEqual(maxY, entry.kind.size(far: entry.far).height, accuracy: 0.01, "\(entry.meshKey) world height")

            let southFrontZ = frontVerts.map { transform($0.position, by: southProp.transform).z }.reduce(0, +) / Float(frontVerts.count)
            let southRearZ = rearVerts.map { transform($0.position, by: southProp.transform).z }.reduce(0, +) / Float(rearVerts.count)
            XCTAssertGreaterThan(southFrontZ, halfLength * 0.70, "\(entry.meshKey) heading +Z puts headlights at +Z")
            XCTAssertLessThan(southRearZ, -halfLength * 0.70, "\(entry.meshKey) heading +Z puts taillights at -Z")

            let westFrontX = frontVerts.map { transform($0.position, by: westProp.transform).x }.reduce(0, +) / Float(frontVerts.count)
            XCTAssertLessThan(westFrontX, -halfLength * 0.70, "\(entry.meshKey) heading -X puts headlights at -X")
        }
    }

    /// Wave B1 special/logistics/heavy vehicles appear naturally in
    /// `Map3DStreetLife` frames on wide arterials/motorways, respect road
    /// class filtering, switch near/far LOD by distance, keep their lane side,
    /// obey `detail == .off` and Reduce Motion, and stay clear of neighbouring
    /// vehicles.
    func testStreetLifeSpecialPoolRoadFilteringLODAndNonOverlap() throws {
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(2_000, 0, 0)]))
        var seenKinds: Set<Map3DStreetVehiclesWaveB1.Kind> = []
        var nearSlotsSeen = 0
        var farSlotsSeen = 0

        // Decision 2336: a fire truck is one of Taiwan's few lorries, so
        // more roads are looked at than the 24 before.
        for seed: Int32 in 0..<160 {
            var life = Map3DStreetLife()
            life.region = .taiwan
            // Motorway-class wide lane (`half: 6.5`, `scooters: false`, unsignalled): all 7 kinds eligible.
            let motorway = Map3DStreetLife.Lane(
                path: path, half: 6.5, twoWay: true, speed: 15, perHundred: 4,
                scooters: false, seed: (seed &* 1_009, seed &* 9_173 &+ 11)
            )
            life.lanes = [motorway]

            let nearFrame = life.frame(
                target: Map3DPoint(1_000, 0, 0), distance: 120, time: 45, detail: .full, activity: .init(),
                limits: Map3DStreetLimits(people: 0, vehicles: 500, buses: 30)
            )
            let farFrame = life.frame(
                target: Map3DPoint(1_000, 0, 0), distance: 420, time: 45, detail: .full, activity: .init(),
                limits: Map3DStreetLimits(people: 0, vehicles: 500, buses: 30)
            )

            // Determinism check.
            let nearAgain = life.frame(
                target: Map3DPoint(1_000, 0, 0), distance: 120, time: 45, detail: .full, activity: .init(),
                limits: Map3DStreetLimits(people: 0, vehicles: 500, buses: 30)
            )
            XCTAssertEqual(nearFrame.waveB1Vehicles.map(\.model), nearAgain.waveB1Vehicles.map(\.model))
            XCTAssertEqual(nearFrame.waveB1Vehicles.map(\.floats), nearAgain.waveB1Vehicles.map(\.floats))

            for instance in nearFrame.waveB1Vehicles {
                let proto = Map3DStreetVehiclesWaveB1.prototypes[instance.model]
                seenKinds.insert(proto.kind)
                if proto.far { farSlotsSeen += 1 } else { nearSlotsSeen += 1 }
                // Taiwan keeps right: eastbound (+x) at +z, westbound (-x) at -z.
                let heading = instance.transform[0]
                let z = instance.transform[14]
                if heading > 0.1 { XCTAssertGreaterThan(z, 0.5) }
                if heading < -0.1 { XCTAssertLessThan(z, -0.5) }
            }
            for instance in farFrame.waveB1Vehicles {
                let proto = Map3DStreetVehiclesWaveB1.prototypes[instance.model]
                XCTAssertTrue(proto.far, "distance 420 m must draw far LOD prototype for \(proto.kind)")
            }

            // Combined non-overlap check (standard + Wave B1) per travel direction.
            for direction: Float in [1, -1] {
                var spans: [(x: Float, half: Float)] = []
                for inst in nearFrame.instances where inst.transform[0] * direction > 0.5 {
                    let half = Map3DModelPack.standard.models[inst.model].length / 2
                    spans.append((inst.transform[12], half))
                }
                for inst in nearFrame.waveB1Vehicles where inst.transform[0] * direction > 0.5 {
                    let proto = Map3DStreetVehiclesWaveB1.prototypes[inst.model]
                    spans.append((inst.transform[12], proto.kind.halfLength))
                }
                spans.sort { $0.x < $1.x }
                for (a, b) in zip(spans, spans.dropFirst()) {
                    XCTAssertGreaterThan(b.x - a.x, a.half + b.half, "Wave B1 vehicle must not overlap neighbour")
                }
            }
        }

        XCTAssertEqual(
            seenKinds,
            Set(Map3DStreetVehiclesWaveB1.Kind.specialKinds + [.heavyTruckTaiwan]),
            "all 7 special/logistics/heavy Wave B1 vehicles must be reachable on wide lanes"
        )
        XCTAssertGreaterThan(nearSlotsSeen, 0, "close camera must draw near Wave B1 LODs")
        XCTAssertGreaterThan(farSlotsSeen, 0, "outer reach vehicles must switch to far Wave B1 LODs")

        // Narrow minor lane (`half: 2.5`) excludes heavy/oversized vehicles.
        var minorKinds: Set<Map3DStreetVehiclesWaveB1.Kind> = []
        for seed: Int32 in 0..<24 {
            var life = Map3DStreetLife()
            life.lanes = [Map3DStreetLife.Lane(path: path, half: 2.5, twoWay: true, speed: 7, perHundred: 4, scooters: false, seed: (seed &* 733, 19))]
            let frame = life.frame(target: Map3DPoint(1_000, 0, 0), distance: 150, time: 12, detail: .full, activity: .init())
            for inst in frame.waveB1Vehicles {
                minorKinds.insert(Map3DStreetVehiclesWaveB1.prototypes[inst.model].kind)
            }
        }
        XCTAssertTrue(minorKinds.isSubset(of: [.logisticsVan, .ambulance]), "minor streets only allow compact delivery & ambulance: \(minorKinds)")
        XCTAssertFalse(minorKinds.isEmpty)

        // Signalled wide lane excludes 13.2 m semi-flatbed so stop-line queues never overlap.
        var signalledKinds: Set<Map3DStreetVehiclesWaveB1.Kind> = []
        for seed: Int32 in 0..<24 {
            var lane = Map3DStreetLife.Lane(path: path, half: 6.5, twoWay: true, speed: 12, perHundred: 4, scooters: false, seed: (seed &* 1_009, 29))
            lane.stops = [Map3DStreetLife.Stop(at: 1_000, direction: 1, road: .main, group: 0, kind: .primary)]
            for index in 0..<80 {
                if let pick = Map3DStreetVehiclesWaveB1.streetSelection(
                    index: index, count: 80, lane: lane, direction: 1, spacing: 25, baseModel: .van, heavyTruck: true
                ) {
                    signalledKinds.insert(pick.kind)
                }
            }
        }
        XCTAssertEqual(signalledKinds, [.boxTruck, .dumpTruck, .towTruck, .fireTruck])
        XCTAssertFalse(signalledKinds.contains(.semiFlatbed), "signalled lanes must not spawn semi-flatbed")

        // `detail == .off` and out-of-range camera emit zero Wave B1 vehicles.
        var life = Map3DStreetLife()
        life.lanes = [Map3DStreetLife.Lane(path: path, half: 6.5, twoWay: true, speed: 15, perHundred: 4, scooters: false, seed: (7, 13))]
        XCTAssertTrue(life.frame(target: Map3DPoint(1_000, 0, 0), distance: 150, time: 10, detail: .off, activity: .init()).waveB1Vehicles.isEmpty)
        XCTAssertTrue(life.frame(target: Map3DPoint(1_000, 0, 0), distance: 2_000, time: 10, detail: .full, activity: .init()).waveB1Vehicles.isEmpty)

        // Reduce Motion freezes Wave B1 vehicles identically across timestamps.
        let stillA = life.frame(target: Map3DPoint(1_000, 0, 0), distance: 150, time: 10, still: true, detail: .full, activity: .init())
        let stillB = life.frame(target: Map3DPoint(1_000, 0, 0), distance: 150, time: 500, still: true, detail: .full, activity: .init())
        XCTAssertEqual(stillA.waveB1Vehicles.map(\.floats), stillB.waveB1Vehicles.map(\.floats))
    }

    /// Far-LOD passenger car switching (`useFarPassengerLOD: true`) swaps `.car`
    /// to `car-sedan-far` and `.keiWagon` to `car-compact-far` beyond
    /// `passengerFarReach` while preserving vehicle tint and near-distance detail.
    func testFarPassengerLODSwitchingForSedanAndCompactKei() throws {
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(2_000, 0, 0)]))
        let sedanIndex = try XCTUnwrap(Map3DStreetLife.models[.car])
        let keiIndex = try XCTUnwrap(Map3DStreetLife.models[.keiWagon])
        let sedanFarProto = Map3DStreetVehiclesWaveB1.prototypeIndex(for: .sedanFar, far: true)
        let compactFarProto = Map3DStreetVehiclesWaveB1.prototypeIndex(for: .compactFar, far: true)

        var life = Map3DStreetLife()
        life.region = .japan
        life.lanes = [Map3DStreetLife.Lane(path: path, half: 5.5, twoWay: true, speed: 12, perHundred: 5, scooters: false, seed: (42, 7))]

        // Close up (`distance = 100`, target at 1000): vehicles near target stay full near models.
        let near = life.frame(
            target: Map3DPoint(1_000, 0, 0), distance: 100, time: 20, detail: .full, activity: .init(),
            limits: Map3DStreetLimits(people: 0, vehicles: 500, buses: 30),
            useFarPassengerLOD: true
        )
        XCTAssertTrue(near.instances.contains { $0.model == sedanIndex }, "near view keeps full sedan")
        XCTAssertTrue(near.instances.contains { $0.model == keiIndex }, "near view keeps full kei wagon")

        // Far (`distance = 400`, every vehicle >= 400 m > 260 m from eye): sedans & kei wagons switch to 100-tri far LODs.
        let far = life.frame(
            target: Map3DPoint(1_000, 0, 0), distance: 400, time: 20, detail: .full, activity: .init(),
            limits: Map3DStreetLimits(people: 0, vehicles: 500, buses: 30),
            useFarPassengerLOD: true
        )
        XCTAssertFalse(far.instances.contains { $0.model == sedanIndex }, "far view replaces near sedans")
        XCTAssertFalse(far.instances.contains { $0.model == keiIndex }, "far view replaces near kei wagons")
        XCTAssertTrue(far.waveB1Vehicles.contains { $0.model == sedanFarProto }, "far view emits car-sedan-far")
        XCTAssertTrue(far.waveB1Vehicles.contains { $0.model == compactFarProto }, "far view emits car-compact-far")

        // Japan left-hand traffic preserved on far passenger LODs.
        for inst in far.waveB1Vehicles where inst.model == sedanFarProto || inst.model == compactFarProto {
            let heading = inst.transform[0]
            let z = inst.transform[14]
            if heading > 0.1 { XCTAssertLessThan(z, -0.5, "Japan eastbound keeps left (-z)") }
            if heading < -0.1 { XCTAssertGreaterThan(z, 0.5, "Japan westbound keeps left (+z)") }
        }
    }

    /// Confirms `Map3DModelPack.standard` is completely untouched by Wave B1
    /// and that `Map3DMetalView` + `Map3DTrainFeed` wire the lazy prototype pool.
    func testStandardPackUntouchedAndMetalHookupWired() throws {
        let standardNames = Set(Map3DModelPack.standard.models.map(\.name))
        for entry in Map3DStreetVehiclesWaveB1.prototypes {
            XCTAssertFalse(standardNames.contains(entry.meshKey), "\(entry.meshKey) must not alter Map3DModelPack.standard")
        }

        let metalView = try String(
            contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DMetalView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(metalView.contains("waveB1VehiclePrototypes"))
        XCTAssertTrue(metalView.contains("Map3DStreetVehiclesWaveB1.prototypeModel(at:"))
        XCTAssertTrue(metalView.contains("fill(.waveB1Vehicles,"))

        let trainFeed = try String(
            contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DTrainFeed.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(trainFeed.contains("useFarPassengerLOD: true"))
    }
}
