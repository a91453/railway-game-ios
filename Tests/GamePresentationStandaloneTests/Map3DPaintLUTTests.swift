import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1214 (PR 2A): instance-level GPU Paint LUT (`map3dInstancedVertex`
/// `buffer(3)`) + pedestrian skin/hair/shoe part protection mask (`flags` bits).
final class Map3DPaintLUTTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let shadersURL = root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DShaders.metal")
    private static let identityTransform: [Float] = [
        1, 0, 0, 0,
        0, 1, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1,
    ]

    // MARK: - 1. 56-byte Map3DPackedInstance Flags & Swap Memory Layout

    func testPackedInstanceLayoutAndFlagsBitPacking() {
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.stride, 56)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.size, 56)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.offset(of: \.flags), 52)

        let zero = Map3DPackedInstance.encodeFlags()
        XCTAssertEqual(zero, 0)
        XCTAssertEqual(Map3DPackedInstance.paintTableOffset(from: zero), 0)
        XCTAssertEqual(Map3DPackedInstance.paintSwapCount(from: zero), 0)
        XCTAssertEqual(Map3DPackedInstance.materialFlags(from: zero), [])

        let packed = Map3DPackedInstance.encodeFlags(
            paintTableOffset: 4095,
            paintSwapCount: 15,
            materialFlags: [.protectSkinHair, .forcePlainSteel]
        )
        XCTAssertEqual(Map3DPackedInstance.paintTableOffset(from: packed), 4095)
        XCTAssertEqual(Map3DPackedInstance.paintSwapCount(from: packed), 15)
        XCTAssertEqual(Map3DPackedInstance.materialFlags(from: packed), [.protectSkinHair, .forcePlainSteel])
        XCTAssertEqual(packed & 0xFFF0_0000, 0, "bits 20..31 must stay reserved zero")
        XCTAssertEqual(packed & (1 << 16), 1 << 16, "protectSkinHair maps to bit 16")
        XCTAssertEqual(packed & (1 << 17), 1 << 17, "forcePlainSteel maps to bit 17")

        // Out-of-range inputs saturate cleanly without bleeding into neighbouring bitfields.
        let saturated = Map3DPackedInstance.encodeFlags(
            paintTableOffset: 99_999,
            paintSwapCount: 99,
            materialFlags: Map3DPackedInstance.MaterialFlags(rawValue: 0xFF)
        )
        XCTAssertEqual(Map3DPackedInstance.paintTableOffset(from: saturated), 4095)
        XCTAssertEqual(Map3DPackedInstance.paintSwapCount(from: saturated), 15)
        XCTAssertEqual(Map3DPackedInstance.materialFlags(from: saturated).rawValue, 0x0F)
        XCTAssertEqual(saturated & 0xFFF0_0000, 0)

        let negative = Map3DPackedInstance.encodeFlags(paintTableOffset: -4, paintSwapCount: -2)
        XCTAssertEqual(negative, 0)

        let defaultInstance = Map3DInstance(model: 3, transform: Self.identityTransform, stripe: (0.2, 0.4, 0.8))
        let defaultPacked = Map3DPackedInstance.pack([defaultInstance])
        XCTAssertEqual(defaultPacked.count, 1)
        XCTAssertEqual(defaultPacked[0].flags, 0)
    }

    func testPaintSwapGPULayoutMatchesMetalContract() {
        XCTAssertEqual(MemoryLayout<Map3DPaintSwap>.stride, 32)
        XCTAssertEqual(MemoryLayout<Map3DPaintSwap>.size, 32)
        XCTAssertEqual(MemoryLayout<Map3DPaintSwap>.offset(of: \.fromRGBMinZ), 0)
        XCTAssertEqual(MemoryLayout<Map3DPaintSwap>.offset(of: \.toRGBMaxZ), 16)

        let lut = Map3DPaintLUT.standard
        XCTAssertGreaterThan(lut.swaps.count, 0)
        XCTAssertLessThanOrEqual(lut.swaps.count, Map3DPackedInstance.maxPaintTableOffset + 1)

        for (familyIndex, family) in TrainPaintFamily.all.enumerated() {
            for slot in 0...family.paints.count {
                let entry = lut.entry(familyIndex: familyIndex, slot: UInt8(slot))
                if slot == 0 {
                    XCTAssertEqual(entry, .empty)
                } else {
                    let expectedCount = family.paints[slot - 1].swaps.count
                    XCTAssertEqual(entry.count, expectedCount)
                    XCTAssertLessThanOrEqual(entry.count, Map3DPackedInstance.maxPaintSwapCount)
                    XCTAssertLessThanOrEqual(entry.offset + entry.count, lut.swaps.count)
                    XCTAssertLessThanOrEqual(entry.offset, Map3DPackedInstance.maxPaintTableOffset)
                }
            }
        }

        let unbounded = Map3DPaintSwap(TrainPaint.Swap(from: Map3DPalette.chuKuangOrange, to: Map3DPalette.chuKuangNavy))
        XCTAssertEqual(unbounded.fromRGBMinZ.w, -Float.greatestFiniteMagnitude)
        XCTAssertEqual(unbounded.toRGBMaxZ.w, Float.greatestFiniteMagnitude)

        let bounded = Map3DPaintSwap(TrainPaint.Swap(from: Map3DPalette.chuKuangOrange, to: Map3DPalette.chuKuangNavy, heights: 0.9...2.1))
        XCTAssertEqual(bounded.fromRGBMinZ.w, Float(0.9), accuracy: 1e-6)
        XCTAssertEqual(bounded.toRGBMaxZ.w, Float(2.1), accuracy: 1e-6)
    }

    // MARK: - 2. Full TrainPaintFamily Parity (Vertex-by-Vertex)

    func testTrainPaintFamiliesAllModelsMatchPaintedWithinOnePerChannel() throws {
        let pack = Map3DModelPack.standard
        let lut = Map3DPaintLUT.standard
        let channelTolerance: Float = 1.0 / 255.0 + 1e-5
        var verifiedModelPaints = 0
        var verifiedSwappedVertices = 0

        for modelIndex in 0..<pack.models.count {
            guard let family = pack.paintFamily(of: modelIndex) else { continue }
            let vertices = pack.models[modelIndex].vertices
            XCTAssertFalse(vertices.isEmpty)

            for slot in 0...family.paints.count {
                let paintByte = UInt8(slot)
                let flags = lut.flags(forModel: modelIndex, paint: paintByte, in: pack)
                let gpuVertices = lut.apply(to: vertices, flags: flags)

                if slot == 0 {
                    XCTAssertEqual(flags, 0)
                    XCTAssertEqual(gpuVertices, vertices, "\(pack.models[modelIndex].name) slot 0 must stay untouched")
                    continue
                }

                let paint = try XCTUnwrap(family.paint(slot: paintByte))
                let cpuVertices = paint.painted(vertices)
                XCTAssertEqual(gpuVertices.count, cpuVertices.count)
                verifiedModelPaints += 1

                for (vertex, (cpu, gpu)) in zip(vertices, zip(cpuVertices, gpuVertices)) {
                    let evaluated = lut.evaluateVertex(vertex, flags: flags)
                    let cpuR = Float(cpu.color & 0xFF) / 255
                    let cpuG = Float((cpu.color >> 8) & 0xFF) / 255
                    let cpuB = Float((cpu.color >> 16) & 0xFF) / 255

                    XCTAssertEqual(evaluated.rgb.x, cpuR, accuracy: channelTolerance, "\(pack.models[modelIndex].name) \(paint.id)")
                    XCTAssertEqual(evaluated.rgb.y, cpuG, accuracy: channelTolerance, "\(pack.models[modelIndex].name) \(paint.id)")
                    XCTAssertEqual(evaluated.rgb.z, cpuB, accuracy: channelTolerance, "\(pack.models[modelIndex].name) \(paint.id)")
                    XCTAssertEqual(gpu.color, cpu.color, "\(pack.models[modelIndex].name) \(paint.id) RGBA mismatch")
                    XCTAssertEqual(gpu.layer, cpu.layer, "\(pack.models[modelIndex].name) \(paint.id) layer mismatch")
                    XCTAssertEqual(evaluated.layer, cpu.layer, "\(pack.models[modelIndex].name) \(paint.id) eval layer mismatch")
                    XCTAssertEqual(gpu.u, cpu.u, "\(pack.models[modelIndex].name) \(paint.id) u mismatch")

                    if cpu.color != vertex.color {
                        verifiedSwappedVertices += 1
                    }
                }
            }
        }

        XCTAssertGreaterThan(verifiedModelPaints, 10, "expected all custom-painted train models to be tested")
        XCTAssertGreaterThan(verifiedSwappedVertices, 100, "expected vertex-level paint swaps across train models")
    }

    func testHeightGuardedSwapsAndStainlessSteelTransition() throws {
        let steelBase = Map3DPalette.tankSteel
        let targetColour = Map3DPalette.taiwanGameTeal
        let swap = TrainPaint.Swap(from: steelBase, to: targetColour, heights: 0.9...2.1)
        let paint = TrainPaint(id: "steel_height_probe", english: "Probe", chinese: "探針", swatch: targetColour, swaps: [swap])
        let family = TrainPaintFamily(id: "probe_family", sets: [], english: "Probe", chinese: "探針",
                                      ownEnglish: "Steel", ownChinese: "鋼", ownSwatch: steelBase, paints: [paint])
        let lut = Map3DPaintLUT(families: [family], pedestrianOutfits: [])
        let entry = lut.entry(familyIndex: 0, slot: 1)
        XCTAssertEqual(entry.count, 1)
        let flags = Map3DPackedInstance.encodeFlags(paintTableOffset: entry.offset, paintSwapCount: entry.count)

        let vertices: [Map3DVertex] = [
            Map3DVertex(Map3DPoint(0, 0, 0.4), normal: Map3DPoint(0, 0, 1), color: steelBase, u: 0.35, v: 0, layer: Map3DVertex.trainSteel),
            Map3DVertex(Map3DPoint(0, 0, 0.9), normal: Map3DPoint(0, 0, 1), color: steelBase, u: 0.35, v: 0, layer: Map3DVertex.trainSteel),
            Map3DVertex(Map3DPoint(0, 0, 1.5), normal: Map3DPoint(0, 0, 1), color: steelBase, u: 0.50, v: 0, layer: Map3DVertex.trainSteel),
            Map3DVertex(Map3DPoint(0, 0, 2.1), normal: Map3DPoint(0, 0, 1), color: steelBase, u: 0.65, v: 0, layer: Map3DVertex.trainSteel),
            Map3DVertex(Map3DPoint(0, 0, 2.6), normal: Map3DPoint(0, 0, 1), color: steelBase, u: 0.65, v: 0, layer: Map3DVertex.trainSteel),
        ]

        let cpu = paint.painted(vertices)
        let gpu = lut.apply(to: vertices, flags: flags)
        XCTAssertEqual(gpu, cpu)

        // Outside [0.9, 2.1] stays trainSteel + original u; inside turns to plain (-1.0) + u = 0.
        XCTAssertEqual(gpu[0].layer, Map3DVertex.trainSteel)
        XCTAssertEqual(gpu[0].u, 0.35, accuracy: 1e-6)
        XCTAssertEqual(gpu[1].layer, Map3DVertex.plain)
        XCTAssertEqual(gpu[1].u, 0)
        XCTAssertEqual(gpu[2].layer, Map3DVertex.plain)
        XCTAssertEqual(gpu[2].u, 0)
        XCTAssertEqual(gpu[3].layer, Map3DVertex.plain)
        XCTAssertEqual(gpu[3].u, 0)
        XCTAssertEqual(gpu[4].layer, Map3DVertex.trainSteel)
        XCTAssertEqual(gpu[4].u, 0.65, accuracy: 1e-6)

        for (v, expected) in zip(vertices, cpu) {
            let evaluated = lut.evaluateVertex(v, flags: flags)
            XCTAssertEqual(evaluated.layer, expected.layer)
            XCTAssertEqual(evaluated.u, expected.u, accuracy: 1e-6)
        }

        // forcePlainSteel converts trainSteel even when paintSwapCount == 0.
        let forceFlags = Map3DPackedInstance.encodeFlags(materialFlags: [.forcePlainSteel])
        let forced = lut.apply(to: [vertices[0]], flags: forceFlags)
        XCTAssertEqual(forced[0].layer, Map3DVertex.plain)
        XCTAssertEqual(forced[0].u, 0)
        XCTAssertEqual(forced[0].color, steelBase)
    }

    // MARK: - 3. Christmas Livery + Custom Paint Independence

    func testChristmasLiveryAndCustomPaintZeroOverlapAndCombinedApply() throws {
        let lut = Map3DPaintLUT.standard
        let decorColours: [(String, UInt32, Float)] = [
            ("snow", Map3DWinterDecor.Material.ornamentWhite.colour, Map3DVertex.plain),
            ("bulb", Map3DWinterDecor.Material.bulbWarm.colour, Map3DVertex.glowing),
            ("redBulb", Map3DWinterDecor.Material.bulbRed.colour, Map3DVertex.glowing),
            ("firGreen", Map3DWinterDecor.Material.firGreen.colour, Map3DVertex.plain),
            ("ornamentRed", Map3DWinterDecor.Material.ornamentRed.colour, Map3DVertex.plain),
            ("ornamentGold", Map3DWinterDecor.Material.ornamentGold.colour, Map3DVertex.plain),
            ("starGold", Map3DWinterDecor.Material.starGold.colour, Map3DVertex.plain),
        ]
        let shades: [Float] = [0.50, 0.70, 0.85, 1.00]
        let heights: [Float] = [0.5, 1.5, 2.5, 3.8]

        for (familyIndex, family) in TrainPaintFamily.all.enumerated() {
            for slot in 1...family.paints.count {
                let entry = lut.entry(familyIndex: familyIndex, slot: UInt8(slot))
                let flags = Map3DPackedInstance.encodeFlags(paintTableOffset: entry.offset, paintSwapCount: entry.count)
                let paintId = family.paint(slot: UInt8(slot))?.id ?? "\(slot)"
                for (name, baseColour, layer) in decorColours {
                    for shade in shades {
                        let shaded = Map3DColor.shaded(baseColour, shade)
                        for z in heights {
                            let vertex = Map3DVertex(Map3DPoint(0, 0, z), normal: Map3DPoint(0, 0, 1), color: shaded, layer: layer)
                            let out = lut.apply(to: [vertex], flags: flags)
                            XCTAssertEqual(
                                out[0].color, shaded,
                                "Christmas \(name) must never overlap \(paintId) at shade \(shade), z \(z)"
                            )
                            XCTAssertEqual(out[0].layer, layer)
                        }
                    }
                }
            }
        }

        // Verify real Christmas-dressed train models keep decoration & roof snow untouched when painted by GPU LUT.
        let pack = Map3DModelPack.standard
        var verifiedChristmasPainted = 0
        var verifiedAppendedDecorModels = 0
        for modelIndex in 0..<pack.models.count {
            guard let wear = pack.christmas[modelIndex],
                  let family = pack.paintFamily(of: modelIndex) else { continue }
            let model = pack.models[modelIndex]
            let christmasMesh = Map3DChristmasLivery.dressed(model.vertices, minimum: model.minimum, maximum: model.maximum, wear: wear)
            XCTAssertGreaterThanOrEqual(christmasMesh.count, model.vertexCount)
            if christmasMesh.count > model.vertexCount {
                verifiedAppendedDecorModels += 1
            }

            for slot in 1...family.paints.count {
                let flags = lut.flags(forModel: modelIndex, paint: UInt8(slot), in: pack)
                let gpuChristmasPainted = lut.apply(to: christmasMesh, flags: flags)
                XCTAssertEqual(gpuChristmasPainted.count, christmasMesh.count)

                if christmasMesh.count > model.vertexCount {
                    // Appended snow cap / garland / bulbs after base triangles stay identical.
                    XCTAssertEqual(
                        Array(gpuChristmasPainted[model.vertexCount...]),
                        Array(christmasMesh[model.vertexCount...]),
                        "\(model.name) slot \(slot) must preserve Christmas snow & garland vertices"
                    )
                }

                // Compare base car triangles (after roof snow) directly against CPU painted(christmasBase).
                let paint = try XCTUnwrap(family.paint(slot: UInt8(slot)))
                let cpuChristmasThenPainted = paint.painted(Array(christmasMesh[..<model.vertexCount]))
                XCTAssertEqual(Array(gpuChristmasPainted[..<model.vertexCount]), cpuChristmasThenPainted)
                verifiedChristmasPainted += 1
            }
        }
        XCTAssertGreaterThan(verifiedChristmasPainted, 0)
        XCTAssertGreaterThan(verifiedAppendedDecorModels, 0)
    }

    // MARK: - 4. Pedestrian Outfit Swaps + Skin/Hair/Shoe Protection Mask

    func testPedestrianOutfitMaskProtectsSkinHairShoesAndReplacesClothes() throws {
        let pack = Map3DModelPack.standard
        let lut = Map3DPaintLUT.standard

        XCTAssertLessThanOrEqual(Map3DPedestrian.outfitSwaps.count, Map3DPackedInstance.maxPaintSwapCount)
        XCTAssertEqual(lut.entry(forPedestrianSlot: 0), .empty)

        for name in Map3DPaintLUT.pedestrianModelNames {
            let modelIndex = try XCTUnwrap(pack.index(of: name), "missing pedestrian model \(name)")
            XCTAssertTrue(pack.isPedestrianModel(modelIndex), "\(name) must be indexed as a pedestrian model")
        }

        let protectedShades: [Float] = [0.58, 0.75, 0.90, 1.00]
        var verifiedClothingChanged = 0

        for modelIndex in pack.pedestrianModels.sorted() {
            let vertices = pack.models[modelIndex].vertices
            XCTAssertFalse(vertices.isEmpty)

            for slot in 0...Map3DPedestrian.outfitSwaps.count {
                let slotByte = UInt8(slot)
                let flags = lut.flags(forModel: modelIndex, paint: slotByte, in: pack)
                let mFlags = Map3DPackedInstance.materialFlags(from: flags)
                XCTAssertTrue(mFlags.contains(.protectSkinHair), "pedestrian must always enable protectSkinHair")

                let out = lut.apply(to: vertices, flags: flags)
                XCTAssertEqual(out.count, vertices.count)

                for (source, result) in zip(vertices, out) {
                    if source.color >> 24 != 0xFF {
                        // Shirt / stripe vertices (alpha == 0) are untouched by paintLUT and follow instance stripeRGBA.
                        XCTAssertEqual(result.color, source.color)
                        let evaluated = lut.evaluateVertex(source, flags: flags, stripe: (0.2, 0.6, 0.9))
                        XCTAssertEqual(evaluated.rgb.x, 0.2, accuracy: 1e-4)
                        XCTAssertEqual(evaluated.rgb.y, 0.6, accuracy: 1e-4)
                        XCTAssertEqual(evaluated.rgb.z, 0.9, accuracy: 1e-4)
                    } else if Map3DPaintLUT.isProtectedPedestrianColour(source.color) {
                        XCTAssertEqual(result.color, source.color, "protected part must never change on slot \(slot)")
                    } else if slot > 0 && result.color != source.color {
                        verifiedClothingChanged += 1
                    }
                }
            }

            // Synthetic protected vertices at multiple occlusion shades must survive even under active swap flags.
            let activeFlags = lut.flags(forModel: modelIndex, paint: 1, in: pack)
            for baseProtected in Map3DPaintLUT.protectedPedestrianColours {
                for shade in protectedShades {
                    let shaded = Map3DColor.shaded(baseProtected, shade)
                    let v = Map3DVertex(Map3DPoint(0, 0, 1.4), normal: Map3DPoint(0, 1, 0), color: shaded)
                    XCTAssertEqual(lut.apply(to: [v], flags: activeFlags)[0].color, shaded)
                }
            }
        }
        XCTAssertGreaterThan(verifiedClothingChanged, 0, "expected opaque trouser/garment vertices to recolour on pedestrian slots 1...N")

        // Adversarial LUT targeting protected colours must still be blocked by protectSkinHair.
        let adversary = Map3DPaintLUT(
            families: [],
            pedestrianOutfits: [
                [
                    TrainPaint.Swap(from: Map3DStreetModel.skin, to: Map3DPalette.patinaGreen),
                    TrainPaint.Swap(from: Map3DStreetModel.hair, to: Map3DPalette.player),
                    TrainPaint.Swap(from: Map3DPalette.tankSteel, to: Map3DPalette.heritageBrick),
                    TrainPaint.Swap(from: Map3DStreetModel.tyre, to: Map3DPalette.terrazzo),
                    TrainPaint.Swap(from: Map3DStreetModel.trousers, to: Map3DPalette.slateRoofTile),
                ],
            ]
        )
        let entry = adversary.entry(forPedestrianSlot: 1)
        let maskedFlags = Map3DPackedInstance.encodeFlags(
            paintTableOffset: entry.offset,
            paintSwapCount: entry.count,
            materialFlags: [.protectSkinHair]
        )
        for protected in Map3DPaintLUT.protectedPedestrianColours {
            let v = Map3DVertex(Map3DPoint(0, 0, 1.5), normal: Map3DPoint(0, 0, 1), color: protected)
            XCTAssertEqual(adversary.apply(to: [v], flags: maskedFlags)[0].color, protected)
        }
        let trousersVertex = Map3DVertex(Map3DPoint(0, 0, 0.6), normal: Map3DPoint(0, 0, 1), color: Map3DStreetModel.trousers)
        XCTAssertEqual(adversary.apply(to: [trousersVertex], flags: maskedFlags)[0].color, Map3DPalette.slateRoofTile)
    }

    func testStreetLifePedestrianInstancesCarryProtectSkinHairAndDeterministicOutfits() throws {
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(120, 0, 0)]))
        var life = Map3DStreetLife()
        life.spots = [Map3DStreetLife.Spot(kind: .shops, path: path, width: 3, people: 40, station: nil, seed: (19, 43))]

        let activity = Map3DStreetLife.Activity()
        let frameA = life.frame(target: Map3DPoint(60, 0, 0), distance: 80, time: 12, detail: .full, activity: activity)
        let frameB = life.frame(target: Map3DPoint(60, 0, 0), distance: 80, time: 12, detail: .full, activity: activity)
        XCTAssertGreaterThan(frameA.instances.count, 10)

        let pack = Map3DModelPack.standard
        let lut = Map3DPaintLUT.standard
        let peds = frameA.instances.filter { pack.isPedestrianModel($0.model) }
        XCTAssertEqual(peds.count, frameA.instances.count)
        XCTAssertEqual(peds.map(\.paint), frameB.instances.map(\.paint))
        XCTAssertEqual(peds.map(\.materialFlags), frameB.instances.map(\.materialFlags))
        XCTAssertTrue(peds.allSatisfy { $0.materialFlags.contains(.protectSkinHair) })

        let distinctOutfits = Set(peds.map(\.paint))
        XCTAssertGreaterThan(distinctOutfits.count, 1, "expected multiple deterministic pedestrian outfit slots")

        let packed = Map3DPackedInstance.pack(peds, paintLUT: lut, in: pack)
        XCTAssertTrue(packed.allSatisfy { $0.materialFlags.contains(.protectSkinHair) })
        XCTAssertTrue(packed.contains { $0.paintSwapCount > 0 && $0.paintTableOffset > 0 })
    }

    // MARK: - 5. Draw Call Batch Merging & Metal Shader Parity

    func testDrawCallBatchingMergesPaintsByModelAndLiveryOnly() {
        let pack = Map3DModelPack.standard
        let lut = Map3DPaintLUT.standard
        let targetModel = pack.models.indices.first { pack.paintFamily(of: $0) != nil } ?? 0
        let family = pack.paintFamily(of: targetModel)
        let slotCount = (family?.paints.count ?? 1) + 1

        var instances: [Map3DInstance] = []
        for slot in 0..<5 {
            for livery in [Map3DCarLivery.opening, .own, .christmas] {
                var instance = Map3DInstance(model: targetModel, transform: Self.identityTransform, stripe: (0, 0, 0), paint: UInt8(slot % slotCount))
                instance.livery = livery
                instances.append(instance)
            }
        }

        let sorted = Map3DInstance.sortedByModelAndLivery(instances)
        let batches = Map3DInstance.carDrawBatches(inSorted: sorted)
        XCTAssertEqual(batches, [
            Map3DInstanceBatch(model: targetModel, livery: .own, first: 0, count: 5),
            Map3DInstanceBatch(model: targetModel, livery: .christmas, first: 5, count: 5),
            Map3DInstanceBatch(model: targetModel, livery: .opening, first: 10, count: 5),
        ], "5 paints × 3 liveries merge to one batch for each (model, livery)")

        // Individual packed instances inside one draw batch retain distinct per-instance LUT pointers.
        let packed = Map3DPackedInstance.pack(sorted, paintLUT: lut, in: pack)
        XCTAssertEqual(packed.count, 15)
        if let family, !family.paints.isEmpty {
            let firstNonDefault = sorted.firstIndex { $0.paint > 0 }.map { packed[$0] }
            XCTAssertGreaterThan(firstNonDefault?.paintSwapCount ?? 0, 0)
            XCTAssertGreaterThan(firstNonDefault?.paintTableOffset ?? 0, 0)
        }
    }

    func testMetalShaderContainsPaintLUTAndProtectedConstants() throws {
        let source = try String(contentsOf: Self.shadersURL, encoding: .utf8)
        XCTAssertTrue(source.contains("struct Map3DPaintSwap"))
        XCTAssertTrue(source.contains("static_assert(sizeof(Map3DPaintSwap) == 32"))
        XCTAssertTrue(source.contains("const device Map3DPaintSwap *paintLUT [[buffer(3)]]"))
        XCTAssertTrue(source.contains("map3dIsProtectedPedestrianPart"))
        XCTAssertTrue(source.contains("float3(237.0, 196.0, 160.0)"))
        XCTAssertTrue(source.contains("float3(44.0, 42.0, 48.0)"))
        XCTAssertTrue(source.contains("float3(200.0, 205.0, 210.0)"))
        XCTAssertTrue(source.contains("float3(43.0, 46.0, 52.0)"))
    }
}
