@testable import GamePresentation
import XCTest

final class Map3DQuadAcceptanceHarnessTests: XCTestCase {
    private typealias Ledger = QuadPassDrawLedger
    private typealias Image = QuadFrameImageComparator
    private typealias Controls = QuadNegativeControlChecks
    private typealias Slice = QuadSliceAcceptanceReport

    private let image = Image.Frame(width: 2, height: 1, rgba8: [0, 1, 2, 255, 9, 8, 7, 6])
    private let mesh = Ledger.Command(batch: "mesh", kind: .indexed, oldLineIndices: 6, oldLineInstances: 1)
    private let boxes = Ledger.Command(batch: "boxes", kind: .instanced, oldLineIndices: 36, oldLineInstances: 4)

    private func pass(_ frame: Int, _ name: String = "chunks", device: String = "gpu", scene: String = "大阪") -> Ledger {
        Ledger(key: .init(device: device, scene: scene, frameIndex: frame, pass: name),
               commands: [mesh], triangles: 2, uploadedBytes: 32, visible: ["0,0"])
    }

    func testBaselineReplayMatchesByKeyAndCountsEachCommandOnce() throws {
        var row = pass(0)
        row.commands += [
            boxes,
            .init(batch: "signs", kind: .nonIndexed, oldLineIndices: 0, oldLineInstances: 1),
            .init(batch: "far", kind: .indirect, oldLineIndices: 9, oldLineInstances: 2),
        ]
        XCTAssertEqual([row.indexed, row.nonIndexed, row.instanced, row.indirect], [1, 1, 1, 1])
        XCTAssertEqual(row.draws, 4)
        XCTAssertEqual(row.oldLineIndices, 51)
        XCTAssertEqual(row.oldLineInstances, 8)
        let capture = [row, pass(0, "shadows"), pass(1), pass(0, device: "second"), pass(0, scene: "新大阪")]
        XCTAssertEqual(Ledger.compare(before: capture, after: Array(capture.reversed())), [])
        let replay = try Image.compare(before: image, after: image)
        XCTAssertEqual(replay, .init(changedPixels: 0, maxChannelDelta: 0, allowedChangedPixels: 0))
        XCTAssertTrue(replay.passed)
    }

    func testFourNegativeControlsMustEachDetectTheInjectedFault() throws {
        var changed = image
        changed.rgba8[5] += 1
        let pixel = try Image.compare(before: image, after: changed)
        XCTAssertFalse(pixel.passed)
        XCTAssertEqual(pixel.changedPixels, 1)
        XCTAssertEqual(pixel.maxChannelDelta, 1)

        let row = pass(8)
        var more = row
        more.commands.append(boxes)
        let draws = Ledger.compare(before: [row], after: [more])
        XCTAssertEqual(draws, [.command(row.key, index: 1, before: nil, after: boxes, drawDelta: 1)])

        let owners = ["A": "jrwest:A", "O": "jrwest:O"]
        let a = Controls.FaceBinding(faceID: "osaka-a", lineID: "jrwest:A", groupID: "A")
        var loop = Controls.FaceBinding(faceID: "osaka-o", lineID: "jrwest:O", groupID: "O")
        XCTAssertNil(Controls.firstForeignFace([a, loop], lineByGroup: owners))
        loop.groupID = "A"
        let foreign = Controls.firstForeignFace([a, loop], lineByGroup: owners)
        XCTAssertEqual(foreign, loop)

        let lower = Controls.Support(id: "lower", x: 16, y: 32, level: 0)
        var upper = Controls.Support(id: "upper", x: 16, y: 32, level: 1)
        XCTAssertNil(Controls.firstDuplicateSupport([lower, upper]))
        upper.id = lower.id
        let duplicate = Controls.firstDuplicateSupport([lower, upper])
        XCTAssertEqual(duplicate, upper)
        XCTAssertTrue(Controls(pixel: pixel, draws: draws, foreignFace: foreign, duplicateSupport: duplicate).allDetected)
        XCTAssertFalse(Controls(pixel: pixel, draws: [.missingPass(row.key, first: mesh)],
                                foreignFace: foreign, duplicateSupport: duplicate).allDetected)
    }

    func testOppositeDrawDeltasNeverCancelAcrossFramesOrPasses() {
        let first = pass(7)
        var more = first
        more.commands.append(boxes)
        for fewer in [pass(8), pass(7, "shadows")] {
            var second = fewer
            second.commands.append(boxes)
            XCTAssertEqual(first.draws + second.draws, more.draws + fewer.draws)
            XCTAssertEqual(Ledger.compare(before: [second, first], after: [more, fewer]), [
                .command(first.key, index: 1, before: nil, after: boxes, drawDelta: 1),
                .command(second.key, index: 1, before: boxes, after: nil, drawDelta: -1),
            ])
        }
    }

    func testPerDrawWorkCannotMoveToAnotherBatchEvenWhenTotalsMatch() {
        var row = pass(0)
        row.commands.append(boxes)
        var indices = row
        indices.commands[0].oldLineIndices -= 3
        indices.commands[1].oldLineIndices += 3
        XCTAssertEqual(indices.oldLineIndices, row.oldLineIndices)
        XCTAssertEqual(Ledger.compare(before: [row], after: [indices]), [
            .command(row.key, index: 0, before: mesh, after: indices.commands[0], drawDelta: 0),
        ])
        var instances = row
        instances.commands[0].oldLineInstances += 1
        instances.commands[1].oldLineInstances -= 1
        XCTAssertEqual(instances.oldLineInstances, row.oldLineInstances)
        XCTAssertEqual(Ledger.compare(before: [row], after: [instances]), [
            .command(row.key, index: 1, before: boxes, after: instances.commands[1], drawDelta: 0),
        ])
        var swapped = row
        swapped.commands.swapAt(0, 1)
        XCTAssertEqual(Ledger.compare(before: [row], after: [swapped]), [
            .command(row.key, index: 0, before: mesh, after: boxes, drawDelta: 0),
        ])
        var differentKind = row
        differentKind.commands[0].kind = .indirect
        XCTAssertFalse(Ledger.compare(before: [row], after: [differentKind]).isEmpty)
    }

    func testMissingDuplicateAndExtraEmptyPassesFailClosed() {
        let row = pass(0)
        XCTAssertEqual(Ledger.compare(before: [], after: []), [.noCapture])
        XCTAssertEqual(Ledger.compare(before: [row], after: []), [.missingPass(row.key, first: mesh)])
        XCTAssertEqual(Ledger.compare(before: [row, row], after: [row, row]), [.duplicate(row.key)])
        var empty = pass(0, "quadDeck")
        empty.commands = []
        empty.triangles = 0
        empty.uploadedBytes = 0
        XCTAssertEqual(Ledger.compare(before: [row], after: [row, empty]), [.addedPass(empty.key, first: nil)])
        var extra = row
        extra.extraEmptyPasses = 1
        XCTAssertEqual(Ledger.compare(before: [row], after: [extra]), [.emptyPasses(row.key)])
    }

    func testUnchangedDrawCountCannotHideSceneChanges() {
        let row = pass(3)
        var changed = row
        changed.triangles += 1
        XCTAssertEqual(Ledger.compare(before: [row], after: [changed]), [.triangles(row.key)])
        changed = row
        changed.uploadedBytes -= 1
        XCTAssertEqual(Ledger.compare(before: [row], after: [changed]), [.uploadedBytes(row.key)])
        changed = row
        changed.visible = ["1,0"]
        XCTAssertEqual(Ledger.compare(before: [row], after: [changed]), [.visible(row.key)])
    }

    func testMixedSceneOnlyExemptsDeclaredPixelsAndCountsAlpha() throws {
        var changed = image
        changed.rgba8[0] = 255
        changed.rgba8[1] = 0
        let mask: [Image.Region] = [.projection, .protected]
        let inside = try Image.compare(before: image, after: changed, mask: mask)
        XCTAssertTrue(inside.passed)
        XCTAssertEqual(inside.allowedChangedPixels, 1)
        changed.rgba8[7] = 0
        let outside = try Image.compare(before: image, after: changed, mask: mask)
        XCTAssertFalse(outside.passed)
        XCTAssertEqual(outside, .init(changedPixels: 1, maxChannelDelta: 6, allowedChangedPixels: 1))
        let isolated = try Image.compare(before: image, after: changed)
        XCTAssertEqual(isolated, .init(changedPixels: 2, maxChannelDelta: 255, allowedChangedPixels: 0))
        XCTAssertTrue(try Image.compare(before: image, after: changed, mask: [.shadow, .occlusion]).passed)
    }

    func testInvalidCapturesCannotProduceAZeroDifference() {
        let transposed = Image.Frame(width: 1, height: 2, rgba8: image.rgba8)
        let truncated = Image.Frame(width: 2, height: 1, rgba8: [0, 0, 0, 0])
        let oversized = Image.Frame(width: Int.max, height: 2, rgba8: [])
        let empty = Image.Frame(width: 0, height: 0, rgba8: [])
        XCTAssertThrowsError(try Image.compare(before: image, after: transposed))
        XCTAssertThrowsError(try Image.compare(before: truncated, after: truncated))
        XCTAssertThrowsError(try Image.compare(before: oversized, after: oversized))
        XCTAssertThrowsError(try Image.compare(before: empty, after: empty))
        XCTAssertThrowsError(try Image.compare(before: image, after: image, mask: [.projection]))
    }

    func testFNV1a64KnownBytesAndCanonicalPassSignature() {
        var hash = QuadFNV1a64()
        XCTAssertEqual(hash.value, 0xcbf2_9ce4_8422_2325)
        hash.add(bytes: "foobar".utf8)
        XCTAssertEqual(hash.value, 0x8594_4171_f739_67e8)
        XCTAssertEqual(image.signature, 0x7af9_2a88_2661_d87d)
        XCTAssertEqual(pass(3).signature, 0xbd31_e845_874e_a338)
        XCTAssertNotEqual(pass(3).signature, pass(4).signature)
        var row = pass(3)
        row.commands.append(boxes)
        let ordered = row.signature
        row.commands.reverse()
        XCTAssertNotEqual(ordered, row.signature)
    }

    func testEveryStationRequiresEveryDimensionIncludingBothDevices() {
        XCTAssertEqual(Slice.Station.allCases.map(\.rawValue), ["高槻", "茨木", "東淀川", "新大阪", "大阪", "塚本", "尼崎"])
        XCTAssertEqual(Slice.Dimension.allCases, [
            .canLay, .canRun, .platformsAndTransfersCorrect, .canSaveLoad, .canRender, .bothPlatformsVerified,
        ])
        var complete = Slice()
        XCTAssertEqual(complete.blockers.count, 42)
        XCTAssertFalse(complete.canShip)
        for station in Slice.Station.allCases {
            for dimension in Slice.Dimension.allCases {
                complete.results[station, default: [:]][dimension] = .verified
            }
        }
        XCTAssertTrue(complete.canShip)
        for station in Slice.Station.allCases {
            var missing = complete
            missing.results[station] = nil
            XCTAssertEqual(missing.blockers.count, 6)
            XCTAssertFalse(missing.canShip)
            for dimension in Slice.Dimension.allCases {
                for status: Slice.Status? in [nil, .unverified, .failed] {
                    var incomplete = complete
                    incomplete.results[station]?[dimension] = status
                    XCTAssertEqual(incomplete.blockers, [
                        .init(station: station, dimension: dimension, status: status ?? .unverified),
                    ])
                    XCTAssertFalse(incomplete.canShip)
                }
            }
        }
    }
}
