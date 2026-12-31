import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2064: ``Map3DPassengerWindowSeatRegistry`` and
/// ``Map3DPassengerWindowSeatEngine``: the registry, three car seat layouts,
/// deterministic occupancy with 90% cap and guaranteed per-side vacant window
/// seat, scenic ocean/sunset & forward/backward hints, curved `carSegments` and
/// straight-line world coordinates, `Map3DFollow.Pose.Window` parity, NaN /
/// extreme boundary sanitizers, and the sixteen worked cases against both the
/// registry and `docs/decisions/2064.md`.
final class Map3DPassengerWindowSeatTests: XCTestCase {
    private typealias Spec = Map3DPassengerWindowSeatRegistry
    private typealias Engine = Map3DPassengerWindowSeatEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func poseInput(
        trainSeed: UInt64 = 2_064,
        stopSequenceIndex: Int = 0,
        carCount: Int = 4,
        layout: Map3DPassengerSeatLayout = .expressReserved,
        carLengthMm: Int = 20_000,
        carWidthMm: Int = 2_900,
        carGapMm: Int = 600,
        loadPermille: Int = 500,
        isReversed: Bool = false,
        seatsAlignedToTravel: Bool = true,
        leftWaterSharePermille: Int = 0,
        rightWaterSharePermille: Int = 0,
        sunElevationDecideg: Int? = nil,
        sunRelativeBearingDecideg: Int? = nil,
        selection: Map3DPassengerWindowSeatSelection = .init(carIndex: 0, bayIndex: 0, side: .left),
        carSegments: [Map3DCarSegmentMm] = [],
        fallbackTrainMiddleMm: Map3DPointMm = .init(xMm: 0, yMm: 0, zMm: 0),
        fallbackHeadingDecideg: Int = 0,
        fallbackInTunnel: Bool = false
    ) -> Map3DPassengerWindowSeatInput {
        Map3DPassengerWindowSeatInput(
            trainSeed: trainSeed,
            stopSequenceIndex: stopSequenceIndex,
            carCount: carCount,
            layout: layout,
            carLengthMm: carLengthMm,
            carWidthMm: carWidthMm,
            carGapMm: carGapMm,
            loadPermille: loadPermille,
            isReversed: isReversed,
            seatsAlignedToTravel: seatsAlignedToTravel,
            leftWaterSharePermille: leftWaterSharePermille,
            rightWaterSharePermille: rightWaterSharePermille,
            sunElevationDecideg: sunElevationDecideg,
            sunRelativeBearingDecideg: sunRelativeBearingDecideg,
            selection: selection,
            carSegments: carSegments,
            fallbackTrainMiddleMm: fallbackTrainMiddleMm,
            fallbackHeadingDecideg: fallbackHeadingDecideg,
            fallbackInTunnel: fallbackInTunnel
        )
    }

    // MARK: - The registry & Map3DFollow / Map3DTrains alignment

    func testRegistryHoldsTogether() {
        XCTAssertEqual(Spec.problems(), [])
        XCTAssertEqual(Spec.constants.count, 57)
        XCTAssertEqual(Spec.scenarios.count, 12)
        XCTAssertEqual(Spec.cases.count, 16)
        XCTAssertEqual(Spec.cases.map(\.id), (1 ... 16).map { String(format: "V%02d", $0) })
        XCTAssertEqual(Spec.scenarios.map(\.id), (1 ... 12).map { String(format: "S%02d", $0) })
        XCTAssertEqual(Set(Spec.scenarios.map(\.region)), Set(Map3DSeatScenarioRegion.allCases))
        XCTAssertEqual(Set(Spec.scenarios.map(\.focus)), Set(Map3DSeatCaseFocus.allCases))
        XCTAssertEqual(Set(Spec.scenarios.map(\.layout)), Set(Map3DPassengerSeatLayout.allCases))
        XCTAssertEqual(Set(Spec.scenarios.flatMap(\.caseIDs)), Set(Spec.cases.map(\.id)))
    }

    func testConstantsMatchMap3DFollowAndMap3DTrains() {
        XCTAssertEqual(Spec.defaultWindowEyeAcrossMm, Spec.defaultCarWidthMm / 2 + Spec.windowBodyClearanceMm)
        XCTAssertEqual(Spec.defaultWindowEyeAcrossMm, 1_590)
        XCTAssertEqual(Float(Spec.defaultCarWidthMm) / 1_000, Map3DTrains.carWidth, accuracy: 0.0001)
        XCTAssertEqual(Float(Spec.defaultCarGapMm) / 1_000, Map3DTrains.carGap, accuracy: 0.0001)
        XCTAssertEqual(Float(Spec.defaultWindowEyeAcrossMm) / 1_000, Map3DFollow.windowEyeAcross, accuracy: 0.0001)
        XCTAssertEqual(Float(Spec.defaultWindowEyeHeightMm) / 1_000, Map3DFollow.windowEyeHeight, accuracy: 0.0001)
        XCTAssertEqual(Float(Spec.defaultWindowLookDownDecideg) * .pi / 1_800, Map3DFollow.windowLookDown, accuracy: 0.0001)

        let resolved = Engine.resolve(poseInput(
            carCount: 4, layout: .expressReserved, selection: .init(carIndex: 0, bayIndex: 0, side: .left)
        ))
        let params = Engine.windowPoseFloatParams(from: resolved.pose)
        let followWindow = Map3DFollow.Pose.Window(
            across: Float(params.acrossMetres),
            height: Float(params.heightMetres),
            lookDown: Float(params.lookDownRadians),
            ahead: Float(params.aheadOfTrainMiddleMetres)
        )
        XCTAssertEqual(followWindow.across, Map3DFollow.windowEyeAcross, accuracy: 0.0001)
        XCTAssertEqual(followWindow.height, Map3DFollow.windowEyeHeight, accuracy: 0.0001)
        XCTAssertEqual(followWindow.lookDown, Map3DFollow.windowLookDown, accuracy: 0.0001)
        XCTAssertEqual(followWindow.ahead, Float(resolved.pose.aheadOfTrainMiddleMm) / 1_000, accuracy: 0.0001)
        XCTAssertTrue(params.isLeftWindow)
    }

    func testConstantTableListsEveryValueWithItsProvenance() {
        let names = Spec.constants.map(\.name)
        XCTAssertEqual(names.count, Set(names).count)
        let exact = Set(Spec.constants.filter { $0.provenance == .exactMath }.map(\.name))
        XCTAssertEqual(exact, [
            "minCarCount", "minCarGapMm", "defaultWindowEyeAcrossMm", "minVacantSeatsPerSide",
            "sunsetMinElevationDecideg", "backwardFacingBonusScore", "permilleScale", "mmPerMetre",
            "fixedUnitScale", "fullCircleDecideg", "halfCircleDecideg", "quarterCircleDecideg",
        ])
        XCTAssertEqual(Spec.pendingConstants.count, Spec.constants.count - exact.count)
        XCTAssertTrue(Spec.pendingConstants.allSatisfy { $0.provenance == .gameDefault })
    }

    // MARK: - Rule 1, three seat layouts & consist clamping

    func testThreeLayoutsDeriveExpectedRowFormatsAndSeatCodes() {
        let commuter = Engine.layoutProfile(.init(
            layout: .commuterLongitudinal, carCount: 6, carLengthMm: 20_000, carWidthMm: 2_900,
            carGapMm: 600, isReversed: false, seatsAlignedToTravel: false
        ))
        XCTAssertEqual(commuter.rowFormat, .longitudinalBench)
        XCTAssertEqual(commuter.baysPerSide, 4)
        XCTAssertEqual(commuter.seatsPerCar, 8)
        XCTAssertEqual(commuter.totalWindowSeats, 48)
        XCTAssertEqual(Engine.seatCode(rowFormat: commuter.rowFormat, bayIndex: 0, side: .left), "L1")
        XCTAssertEqual(Engine.seatCode(rowFormat: commuter.rowFormat, bayIndex: 3, side: .right), "R4")

        let regional = Engine.layoutProfile(.init(
            layout: .regionalTransverse, carCount: 4, carLengthMm: 20_000, carWidthMm: 2_900,
            carGapMm: 600, isReversed: false, seatsAlignedToTravel: false
        ))
        XCTAssertEqual(regional.rowFormat, .transverse2x2)
        XCTAssertEqual(regional.baysPerSide, 10)
        XCTAssertEqual(Engine.seatCode(rowFormat: regional.rowFormat, bayIndex: 0, side: .left), "1A")
        XCTAssertEqual(Engine.seatCode(rowFormat: regional.rowFormat, bayIndex: 9, side: .right), "10D")

        let express2x2 = Engine.layoutProfile(.init(
            layout: .expressReserved, carCount: 12, carLengthMm: 20_000, carWidthMm: 3_199,
            carGapMm: 600, isReversed: false, seatsAlignedToTravel: true
        ))
        XCTAssertEqual(express2x2.rowFormat, .reserved2x2)
        XCTAssertEqual(express2x2.baysPerSide, 14)
        XCTAssertEqual(Engine.seatCode(rowFormat: express2x2.rowFormat, bayIndex: 13, side: .right), "14D")

        let express3x2 = Engine.layoutProfile(.init(
            layout: .expressReserved, carCount: 16, carLengthMm: 25_000, carWidthMm: 3_200,
            carGapMm: 600, isReversed: false, seatsAlignedToTravel: true
        ))
        XCTAssertEqual(express3x2.rowFormat, .reserved3x2)
        XCTAssertEqual(express3x2.baysPerSide, 16)
        XCTAssertEqual(Engine.seatCode(rowFormat: express3x2.rowFormat, bayIndex: 15, side: .right), "16E")
        XCTAssertFalse(express3x2.wasInputClamped)
    }

    func testInvalidConsistIsSafelyClampedAndBaysStayInsideEndGuard() {
        let low = Engine.layoutProfile(.init(
            layout: .expressReserved, carCount: -10, carLengthMm: -500, carWidthMm: 0,
            carGapMm: -100, isReversed: false, seatsAlignedToTravel: true
        ))
        XCTAssertTrue(low.wasInputClamped)
        XCTAssertEqual(low.clampedCarCount, Spec.minCarCount)
        XCTAssertEqual(low.clampedCarLengthMm, Spec.minCarLengthMm)
        XCTAssertEqual(low.clampedCarWidthMm, Spec.minCarWidthMm)
        XCTAssertEqual(low.clampedCarGapMm, Spec.minCarGapMm)
        XCTAssertEqual(Spec.endClearanceGuardMm, 1_500)
        XCTAssertEqual(
            Engine.bayLocalLongitudinalMm(layout: low.layout, carLengthMm: low.clampedCarLengthMm, bayCount: low.baysPerSide, bayIndex: 0),
            2_500
        )
        let usableHalf = low.clampedCarLengthMm / 2 - Spec.endClearanceGuardMm
        for bay in 0 ..< low.baysPerSide {
            let offset = Engine.bayLocalLongitudinalMm(
                layout: low.layout, carLengthMm: low.clampedCarLengthMm, bayCount: low.baysPerSide, bayIndex: bay
            )
            let mirror = Engine.bayLocalLongitudinalMm(
                layout: low.layout, carLengthMm: low.clampedCarLengthMm, bayCount: low.baysPerSide, bayIndex: low.baysPerSide - 1 - bay
            )
            XCTAssertLessThanOrEqual(abs(offset), usableHalf)
            XCTAssertEqual(offset, -mirror)
        }

        let high = Engine.layoutProfile(.init(
            layout: .commuterLongitudinal, carCount: 99, carLengthMm: 100_000, carWidthMm: 9_999,
            carGapMm: 50_000, isReversed: false, seatsAlignedToTravel: false
        ))
        XCTAssertTrue(high.wasInputClamped)
        XCTAssertEqual(high.clampedCarCount, Spec.maxCarCount)
        XCTAssertEqual(high.clampedCarLengthMm, Spec.maxCarLengthMm)
        XCTAssertEqual(high.clampedCarWidthMm, Spec.maxCarWidthMm)
        XCTAssertEqual(high.clampedCarGapMm, Spec.maxCarGapMm)
    }

    // MARK: - Rule 2, deterministic occupancy, 90% cap & guaranteed vacant seat per side

    func testOccupancyRespectsNinetyPercentCapAndPerSideVacancyFloorAcrossSeeds() {
        for layout in Map3DPassengerSeatLayout.allCases {
            let length = layout == .expressReserved ? 25_000 : 20_000
            let width = layout == .expressReserved ? 3_380 : 2_900
            for seed: UInt64 in 1 ... 120 {
                let map = Engine.evaluateOccupancy(.init(
                    trainSeed: seed &* 1_000_003,
                    stopSequenceIndex: Int(seed % 7),
                    layout: layout,
                    carCount: 8,
                    carIndex: Int(seed % 8),
                    carLengthMm: length,
                    carWidthMm: width,
                    loadPermille: 1_000,
                    isReversed: seed % 2 == 0,
                    seatsAlignedToTravel: true
                ))
                XCTAssertEqual(map.effectiveLoadPermille, Spec.maxOccupancyPermille)
                XCTAssertGreaterThanOrEqual(map.leftVacantCount, Spec.minVacantSeatsPerSide)
                XCTAssertGreaterThanOrEqual(map.rightVacantCount, Spec.minVacantSeatsPerSide)
                XCTAssertLessThanOrEqual(map.leftOccupiedCount * Spec.permilleScale, map.baysPerSide * Spec.maxOccupancyPermille)
                XCTAssertLessThanOrEqual(map.rightOccupiedCount * Spec.permilleScale, map.baysPerSide * Spec.maxOccupancyPermille)
                XCTAssertFalse(map.recommendedVacant.isOccupied)
            }
        }
    }

    func testOccupancyIsMonotonicWithLoadAndStableWithinStop() {
        for side in Map3DWindowSide.allCases {
            var prev = Array(repeating: false, count: 16)
            for load in stride(from: 0, through: 1_000, by: 25) {
                let cur = Engine.sideOccupancyFlags(
                    trainSeed: 42_064, stopSequenceIndex: 3, carIndex: 2, bayCount: 16, side: side, loadPermille: load
                )
                for index in 0 ..< 16 where prev[index] {
                    XCTAssertTrue(cur[index], "occupied seat dropped when load increased to \(load)")
                }
                prev = cur
            }
        }
        let s0 = Engine.sideOccupancyFlags(trainSeed: 42_064, stopSequenceIndex: 3, carIndex: 2, bayCount: 14, side: .left, loadPermille: 600)
        let s1 = Engine.sideOccupancyFlags(trainSeed: 42_064, stopSequenceIndex: 3, carIndex: 2, bayCount: 14, side: .left, loadPermille: 600)
        let nextStop = Engine.sideOccupancyFlags(trainSeed: 42_064, stopSequenceIndex: 4, carIndex: 2, bayCount: 14, side: .left, loadPermille: 600)
        XCTAssertEqual(s0, s1)
        XCTAssertNotEqual(s0, nextStop)

        // Exact roll boundary: roll == effLoad stays vacant, roll + 1 becomes occupied.
        let h0 = Engine.seatOccupancyHash(trainSeed: 42_064, stopSequenceIndex: 3, carIndex: 2, bayIndex: 0, side: .left)
        let exactRoll = Int(h0 % UInt64(Spec.permilleScale))
        if exactRoll > 0 && exactRoll < Spec.maxOccupancyPermille {
            XCTAssertFalse(Engine.sideOccupancyFlags(
                trainSeed: 42_064, stopSequenceIndex: 3, carIndex: 2, bayCount: 14, side: .left, loadPermille: exactRoll
            )[0])
            XCTAssertTrue(Engine.sideOccupancyFlags(
                trainSeed: 42_064, stopSequenceIndex: 3, carIndex: 2, bayCount: 14, side: .left, loadPermille: exactRoll + 1
            )[0])
        } else {
            let h1 = Engine.seatOccupancyHash(trainSeed: 99, stopSequenceIndex: 0, carIndex: 0, bayIndex: 0, side: .left)
            let r1 = Int(h1 % UInt64(Spec.permilleScale))
            XCTAssertTrue(r1 > 0 && r1 < Spec.maxOccupancyPermille)
            XCTAssertFalse(Engine.sideOccupancyFlags(
                trainSeed: 99, stopSequenceIndex: 0, carIndex: 0, bayCount: 14, side: .left, loadPermille: r1
            )[0])
            XCTAssertTrue(Engine.sideOccupancyFlags(
                trainSeed: 99, stopSequenceIndex: 0, carIndex: 0, bayCount: 14, side: .left, loadPermille: r1 + 1
            )[0])
        }
    }

    func testEffectiveLoadFromCountsHandlesZeroAndIntMaxWithoutOverflow() {
        XCTAssertEqual(Engine.effectiveLoadPermille(onboardPassengers: -5, ratedCapacity: 100), 0)
        XCTAssertEqual(Engine.effectiveLoadPermille(onboardPassengers: 0, ratedCapacity: 100), 0)
        XCTAssertEqual(Engine.effectiveLoadPermille(onboardPassengers: 50, ratedCapacity: 0), 900)
        XCTAssertEqual(Engine.effectiveLoadPermille(onboardPassengers: 450, ratedCapacity: 1_000), 450)
        XCTAssertEqual(Engine.effectiveLoadPermille(onboardPassengers: 950, ratedCapacity: 1_000), 900)
        XCTAssertEqual(Engine.effectiveLoadPermille(onboardPassengers: Int.max - 1, ratedCapacity: Int.max), 900)
        XCTAssertEqual(Engine.effectiveLoadPermille(onboardPassengers: Int.max / 2, ratedCapacity: Int.max), 499)
    }

    // MARK: - Rule 3, scenic hints & seat facing

    func testScenicOceanAndSunsetBoundaries() {
        // Ocean threshold: >= 600 and opposite <= 399.
        let edgeOcean = Engine.evaluateScenicHints(.init(
            leftWaterSharePermille: 600, rightWaterSharePermille: 399,
            sunElevationDecideg: nil, sunRelativeBearingDecideg: nil, isReversed: false
        ))
        XCTAssertEqual(edgeOcean.travelLeft, .ocean)
        XCTAssertEqual(edgeOcean.travelRight, .none)

        let justBelowOcean = Engine.evaluateScenicHints(.init(
            leftWaterSharePermille: 599, rightWaterSharePermille: 0,
            sunElevationDecideg: nil, sunRelativeBearingDecideg: nil, isReversed: false
        ))
        XCTAssertEqual(justBelowOcean.travelLeft, .none)

        let bridgeBothWater = Engine.evaluateScenicHints(.init(
            leftWaterSharePermille: 900, rightWaterSharePermille: 400,
            sunElevationDecideg: nil, sunRelativeBearingDecideg: nil, isReversed: false
        ))
        XCTAssertEqual(bridgeBothWater.travelLeft, .none)

        // Sunset elevation: 0...180 decideg; bearing: ±450...±1350 decideg.
        let lowElev = Engine.evaluateScenicHints(.init(
            leftWaterSharePermille: 0, rightWaterSharePermille: 0,
            sunElevationDecideg: 0, sunRelativeBearingDecideg: -450, isReversed: false
        ))
        XCTAssertEqual(lowElev.travelLeft, .sunset)
        let highElev = Engine.evaluateScenicHints(.init(
            leftWaterSharePermille: 0, rightWaterSharePermille: 0,
            sunElevationDecideg: 180, sunRelativeBearingDecideg: 1_350, isReversed: false
        ))
        XCTAssertEqual(highElev.travelRight, .sunset)
        let tooHighElev = Engine.evaluateScenicHints(.init(
            leftWaterSharePermille: 0, rightWaterSharePermille: 0,
            sunElevationDecideg: 181, sunRelativeBearingDecideg: 900, isReversed: false
        ))
        XCTAssertEqual(tooHighElev.travelRight, .none)
        let belowHorizon = Engine.evaluateScenicHints(.init(
            leftWaterSharePermille: 0, rightWaterSharePermille: 0,
            sunElevationDecideg: -1, sunRelativeBearingDecideg: 900, isReversed: false
        ))
        XCTAssertEqual(belowHorizon.travelRight, .none)
        let aheadSun = Engine.evaluateScenicHints(.init(
            leftWaterSharePermille: 0, rightWaterSharePermille: 0,
            sunElevationDecideg: 100, sunRelativeBearingDecideg: 449, isReversed: false
        ))
        XCTAssertEqual(aheadSun.travelRight, .none)
        let behindSun = Engine.evaluateScenicHints(.init(
            leftWaterSharePermille: 0, rightWaterSharePermille: 0,
            sunElevationDecideg: 100, sunRelativeBearingDecideg: -1_351, isReversed: false
        ))
        XCTAssertEqual(behindSun.travelLeft, .none)

        // Reversed train swaps travel sides onto physical car sides.
        let reversed = Engine.evaluateScenicHints(.init(
            leftWaterSharePermille: 800, rightWaterSharePermille: 50,
            sunElevationDecideg: 100, sunRelativeBearingDecideg: -900 + 3_600, isReversed: true
        ))
        XCTAssertEqual(reversed.travelLeft, .oceanAndSunset)
        XCTAssertEqual(reversed.carRight, .oceanAndSunset)
        XCTAssertEqual(reversed.carLeft, .none)
    }

    func testSeatFacingCoversAllThreeLayoutsAndReversal() {
        XCTAssertEqual(Engine.seatFacing(layout: .commuterLongitudinal, bayIndex: 0, isReversed: false, seatsAlignedToTravel: true), .sideFacing)
        XCTAssertEqual(Engine.seatFacing(layout: .commuterLongitudinal, bayIndex: 1, isReversed: true, seatsAlignedToTravel: false), .sideFacing)

        XCTAssertEqual(Engine.seatFacing(layout: .regionalTransverse, bayIndex: 0, isReversed: false, seatsAlignedToTravel: false), .forwardFacing)
        XCTAssertEqual(Engine.seatFacing(layout: .regionalTransverse, bayIndex: 1, isReversed: false, seatsAlignedToTravel: false), .backwardFacing)
        XCTAssertEqual(Engine.seatFacing(layout: .regionalTransverse, bayIndex: 0, isReversed: true, seatsAlignedToTravel: false), .backwardFacing)
        XCTAssertEqual(Engine.seatFacing(layout: .regionalTransverse, bayIndex: 1, isReversed: true, seatsAlignedToTravel: false), .forwardFacing)
        XCTAssertEqual(Engine.seatFacing(layout: .regionalTransverse, bayIndex: 1, isReversed: true, seatsAlignedToTravel: true), .forwardFacing)

        XCTAssertEqual(Engine.seatFacing(layout: .expressReserved, bayIndex: 4, isReversed: true, seatsAlignedToTravel: true), .forwardFacing)
        XCTAssertEqual(Engine.seatFacing(layout: .expressReserved, bayIndex: 4, isReversed: true, seatsAlignedToTravel: false), .backwardFacing)
        XCTAssertEqual(Engine.seatFacing(layout: .expressReserved, bayIndex: 4, isReversed: false, seatsAlignedToTravel: false), .forwardFacing)
    }

    // MARK: - Rule 4, pure-integer trig, curved carSegments & extreme defense

    func testIntegerTrigRoundTripsAcrossEntireCircleAndHandlesExtremes() {
        for heading in 0 ..< Spec.fullCircleDecideg {
            let trig = Engine.sinCosMillionths(heading)
            let recovered = Engine.atan2HeadingDecideg(dx: trig.sin, dz: -trig.cos)
            XCTAssertEqual(recovered, heading, "round-trip failed at heading \(heading)")
        }
        XCTAssertEqual(Engine.sinCosMillionths(300).sin, 500_000)
        XCTAssertEqual(Engine.sinCosMillionths(300).cos, 866_025)
        XCTAssertEqual(Spec.tanMillionths[30], 577_350)
        XCTAssertEqual(Engine.atan2HeadingDecideg(dx: 577_350, dz: -1_000_000), 300)
        XCTAssertEqual(Engine.isqrt64(-10), 0)
        XCTAssertEqual(Engine.isqrt64(0), 0)
        XCTAssertEqual(Engine.isqrt64(1), 1)
        XCTAssertEqual(Engine.isqrt64(3), 1)
        XCTAssertEqual(Engine.isqrt64(4), 2)
        XCTAssertEqual(Engine.isqrt64(Int.max), 3_037_000_499)
        XCTAssertEqual(Engine.normalizeHeading(Int.min), 1_792)
        XCTAssertEqual(Engine.normalizeSignedBearing(Int.min), 1_792)
        XCTAssertEqual(Engine.atan2HeadingDecideg(dx: Int.min, dz: 0), 2_700)
        XCTAssertEqual(Engine.atan2HeadingDecideg(dx: Int.max, dz: 0), 900)
        XCTAssertEqual(Engine.atan2HeadingDecideg(dx: 0, dz: Int.min), 0)
        XCTAssertEqual(Engine.atan2HeadingDecideg(dx: 0, dz: Int.max), 1_800)
    }

    func testCurvedSegmentTracksCarTangentAndRejectsInvalidSegments() {
        let segs: [Map3DCarSegmentMm] = [
            .init(frontXMm: 0, frontYMm: 0, frontZMm: -10_000, backXMm: 0, backYMm: 0, backZMm: 10_000, inTunnel: false),
            .init(frontXMm: 20_000, frontYMm: 0, frontZMm: 0, backXMm: 0, backYMm: 0, backZMm: 0, inTunnel: true),
        ]
        let car1 = Engine.resolve(poseInput(
            carCount: 2, selection: .init(carIndex: 1, bayIndex: 0, side: .right), carSegments: segs
        ))
        XCTAssertEqual(car1.pose.poseSource, .carSegment)
        XCTAssertTrue(car1.pose.inTunnel)
        XCTAssertEqual(car1.pose.carHeadingDecideg, 900)
        XCTAssertEqual(car1.pose.lookHeadingDecideg, 1_800)
        XCTAssertEqual(car1.pose.worldEyeMm, Map3DPointMm(xMm: 16_825, yMm: 2_000, zMm: 1_590))

        // Over-length segment within world bounds (> 100 m) is rejected to fallback.
        let overLongSegs: [Map3DCarSegmentMm] = [
            .init(frontXMm: 150_000, frontYMm: 0, frontZMm: 0, backXMm: 0, backYMm: 0, backZMm: 0, inTunnel: false),
        ]
        let overLongFallback = Engine.resolve(poseInput(
            carCount: 1,
            selection: .init(carIndex: 0, bayIndex: 0, side: .left),
            carSegments: overLongSegs,
            fallbackTrainMiddleMm: .init(xMm: 0, yMm: 0, zMm: 0),
            fallbackHeadingDecideg: 0,
            fallbackInTunnel: false
        ))
        XCTAssertEqual(overLongFallback.pose.poseSource, .trainMiddleFallback)

        // Out-of-world-bound segments fall back safely without overflow.
        let extremeSegs: [Map3DCarSegmentMm] = [
            .init(frontXMm: Int.max, frontYMm: 0, frontZMm: 0, backXMm: Int.min, backYMm: 0, backZMm: 0, inTunnel: false),
        ]
        let fallback = Engine.resolve(poseInput(
            carCount: 1,
            selection: .init(carIndex: -999, bayIndex: 999, side: .left),
            carSegments: extremeSegs,
            fallbackTrainMiddleMm: .init(xMm: Int.max, yMm: Int.min, zMm: 0),
            fallbackHeadingDecideg: Int.min,
            fallbackInTunnel: true
        ))
        XCTAssertEqual(fallback.pose.poseSource, .trainMiddleFallback)
        XCTAssertTrue(fallback.pose.wasSelectionClamped)
        XCTAssertTrue(fallback.pose.inTunnel)
        XCTAssertEqual(fallback.pose.clampedSelection.carIndex, 0)
        XCTAssertEqual(fallback.pose.clampedSelection.bayIndex, 13)
    }

    func testFloatingPointBoundarySanitizersDefendAgainstNaNAndInfinity() {
        XCTAssertEqual(Engine.sanitizeMetresToMm(.nan, fallbackMm: 2_000, minMm: 0, maxMm: 5_000), 2_000)
        XCTAssertEqual(Engine.sanitizeMetresToMm(.infinity, fallbackMm: 2_000, minMm: 0, maxMm: 5_000), 2_000)
        XCTAssertEqual(Engine.sanitizeMetresToMm(-.infinity, fallbackMm: 2_000, minMm: 0, maxMm: 5_000), 2_000)
        XCTAssertEqual(Engine.sanitizeMetresToMm(1e308, fallbackMm: 0, minMm: Int.min, maxMm: Int.max), Int.max)
        XCTAssertEqual(Engine.sanitizeMetresToMm(-1e308, fallbackMm: 0, minMm: Int.min, maxMm: Int.max), Int.min)
        XCTAssertEqual(Engine.sanitizeMetresToMm(1.5005, fallbackMm: 0), 1_501)
        XCTAssertEqual(Engine.sanitizeMetresToMm(-1.5005, fallbackMm: 0), -1_501)

        XCTAssertEqual(Engine.sanitizeDegreesToDecideg(.nan, fallbackDecideg: 900), 900)
        XCTAssertEqual(Engine.sanitizeDegreesToDecideg(.infinity, fallbackDecideg: 900), 900)
        XCTAssertEqual(Engine.sanitizeDegreesToDecideg(450.25, fallbackDecideg: 0), 903)
        XCTAssertEqual(Engine.sanitizeDegreesToDecideg(-90.05, fallbackDecideg: 0), -901)

        XCTAssertEqual(Engine.sanitizeRatioToPermille(.nan), 0)
        XCTAssertEqual(Engine.sanitizeRatioToPermille(-.infinity), 0)
        XCTAssertEqual(Engine.sanitizeRatioToPermille(.infinity), 0)
        XCTAssertEqual(Engine.sanitizeRatioToPermille(-0.2), 0)
        XCTAssertEqual(Engine.sanitizeRatioToPermille(1.8), 1_000)
        XCTAssertEqual(Engine.sanitizeRatioToPermille(1e308), 1_000)
        XCTAssertEqual(Engine.sanitizeRatioToPermille(-1e308), 0)
        XCTAssertEqual(Engine.sanitizeRatioToPermille(0.7555), 756)

        XCTAssertNil(Engine.sanitizeSegment(
            frontXMetres: .nan, frontYMetres: 0, frontZMetres: -10,
            backXMetres: 0, backYMetres: 0, backZMetres: 10, inTunnel: false
        ))
        XCTAssertNil(Engine.sanitizeSegment(
            frontXMetres: 0, frontYMetres: 0, frontZMetres: 0,
            backXMetres: 0, backYMetres: 0, backZMetres: 0, inTunnel: false
        ))
        let validSeg = Engine.sanitizeSegment(
            frontXMetres: 0, frontYMetres: 12.6, frontZMetres: -10,
            backXMetres: 0, backYMetres: 12.0, backZMetres: 10, inTunnel: true
        )
        XCTAssertEqual(validSeg, Map3DCarSegmentMm(
            frontXMm: 0, frontYMm: 12_600, frontZMm: -10_000,
            backXMm: 0, backYMm: 12_000, backZMm: 10_000, inTunnel: true
        ))
    }

    func testAccessibilitySummariesAcrossThreeLocales() {
        let result = Engine.resolve(poseInput(
            carCount: 4,
            layout: .expressReserved,
            loadPermille: 0,
            leftWaterSharePermille: 850,
            rightWaterSharePermille: 50,
            sunElevationDecideg: 100,
            sunRelativeBearingDecideg: -900,
            selection: .init(carIndex: 2, bayIndex: 5, side: .left)
        ))
        let slot = result.carMap.seats[5 * 2]
        XCTAssertEqual(Engine.accessibilitySummary(slot: slot, locale: .zhHant), "第 3 節・左窗・6A・順向・靠海夕陽・空位")
        XCTAssertEqual(Engine.accessibilitySummary(slot: slot, locale: .en), "Car 3 · Left Window · 6A · Forward · Ocean & Sunset · Available")
        XCTAssertEqual(Engine.accessibilitySummary(slot: slot, locale: .ja), "3号車・左窓・6A・進行方向・海と夕日・空席")
    }

    // MARK: - The sixteen worked cases & decision lock

    func testWorkedCasesMatchTheRegistryWordForWord() {
        XCTAssertEqual(Engine.mismatches(), [])
        XCTAssertEqual(Engine.allLines(), Spec.cases.map(\.expectedLine))
        for item in Spec.cases {
            XCTAssertTrue(item.expectedLine.hasPrefix(item.id + " "), item.id)
        }
    }

    func testWorkedCasesMatchTheDecisionWordForWord() throws {
        let url = Self.root.appendingPathComponent("docs/decisions/2064.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("### 2064. "))
        var inside = false
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("```") {
                inside.toggle()
                continue
            }
            if inside, line.count > 4, line.hasPrefix("V"), line.dropFirst(3).hasPrefix(" ") {
                lines.append(line)
            }
        }
        XCTAssertEqual(lines, Engine.allLines())
        for constant in Spec.pendingConstants {
            XCTAssertTrue(text.contains("`\(constant.name)`"), "the decision does not list \(constant.name)")
        }
    }

    // MARK: - Determinism & Codable

    func testDeterministicAndCodable() throws {
        XCTAssertEqual(Engine.allLines(), Engine.allLines())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let caseData = try encoder.encode(Spec.cases)
        XCTAssertEqual(try JSONDecoder().decode([Map3DPassengerWindowSeatCase].self, from: caseData), Spec.cases)
        XCTAssertEqual(try encoder.encode(Spec.cases), caseData)
        let scenarios = try JSONDecoder().decode([Map3DSeatScenario].self, from: encoder.encode(Spec.scenarios))
        XCTAssertEqual(scenarios, Spec.scenarios)
        let constants = try JSONDecoder().decode([Map3DSeatContractConstant].self, from: encoder.encode(Spec.constants))
        XCTAssertEqual(constants, Spec.constants)
        let resolved = Engine.resolve(poseInput(carCount: 2, selection: .init(carIndex: 1, bayIndex: 3, side: .right)))
        XCTAssertEqual(try JSONDecoder().decode(Map3DPassengerWindowSeatResult.self, from: encoder.encode(resolved)), resolved)
    }
}
