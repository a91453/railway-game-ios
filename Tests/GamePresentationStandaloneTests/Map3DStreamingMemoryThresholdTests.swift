import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1690: the 3D map's streaming steps down at headroom scaled to
/// the most the system lets the app use, read anew each time, rather than
/// at a fixed 1,000 / 500 MiB, which on a 4 GB iPhone warned with half of
/// all it may use still free.
final class Map3DStreamingMemoryThresholdTests: XCTestCase {
    private typealias Pressure = Map3DStreaming.MemoryPressure
    private let mib: UInt64 = 1 << 20

    /// The most the system lets the app use on each class of device (some
    /// half of what it has, more on the larger ones), and its tier.
    private var devices: [(name: String, limit: UInt64, tier: DeviceMemoryTier)] {
        [("4 GB", 2_048 * mib, .tight), ("6 GB", 3_072 * mib, .roomy), ("8 GB", 5_120 * mib, .ample), ("12 GB", 6_144 * mib, .ample)]
    }

    func testNoLimitKnownKeepsTheFixedThresholds() {
        for limit: UInt64? in [nil, 0] {
            let thresholds = Pressure.thresholds(limit: limit)
            XCTAssertEqual(thresholds.warning, 1_000 * mib)
            XCTAssertEqual(thresholds.critical, 500 * mib)
        }
        XCTAssertEqual(Pressure.defaultWarning, 1_000 * mib)
        XCTAssertEqual(Pressure.defaultCritical, 500 * mib)
        // As before for every headroom and level.
        for available: UInt64 in [0, 1, 300 * mib, 499 * mib, 500 * mib, 624 * mib, 999 * mib, 1_000 * mib, 1_300 * mib, 4 << 30] {
            for was in [Pressure.normal, .warning, .critical] {
                XCTAssertEqual(Pressure(available: available, was: was, limit: nil), Pressure(available: available, was: was))
            }
        }
    }

    func testEachClassOfDeviceGetsItsOwnThresholds() {
        let expected: [String: (warning: UInt64, critical: UInt64)] = [
            // 22 % and 12 % of 2 GiB: 450.56 MiB, and 245.76 MiB raised to the least.
            "4 GB": ((2_048 * mib) / 100 * 22, 250 * mib),
            // 675.84 MiB and 368.64 MiB.
            "6 GB": ((3_072 * mib) / 100 * 22, (3_072 * mib) / 100 * 12),
            // Past the fixed thresholds: those.
            "8 GB": (1_000 * mib, 500 * mib),
            "12 GB": (1_000 * mib, 500 * mib),
        ]
        for device in devices {
            XCTAssertEqual(DeviceMemoryTier.forLimit(device.limit), device.tier, device.name)
            let thresholds = Pressure.thresholds(limit: device.limit)
            let want = try! XCTUnwrap(expected[device.name])
            XCTAssertEqual(thresholds.warning, want.warning, device.name)
            XCTAssertEqual(thresholds.critical, want.critical, device.name)
        }
        let fourGB = Pressure.thresholds(limit: 2_048 * mib)
        XCTAssertTrue((450 * mib..<451 * mib).contains(fourGB.warning))
        let sixGB = Pressure.thresholds(limit: 3_072 * mib)
        XCTAssertTrue((675 * mib..<676 * mib).contains(sixGB.warning))
        XCTAssertTrue((368 * mib..<369 * mib).contains(sixGB.critical))
    }

    func testThresholdsStayWithinTheirBoundsAndInOrder() {
        var previous = Pressure.thresholds(limit: 1)
        for gib in stride(from: 0.5, through: 24, by: 0.25) {
            let limit = UInt64(gib * Double(1 << 30))
            let thresholds = Pressure.thresholds(limit: limit)
            XCTAssertTrue((Pressure.leastWarning...Pressure.defaultWarning).contains(thresholds.warning), "\(gib) GiB")
            XCTAssertTrue((Pressure.leastCritical...Pressure.defaultCritical).contains(thresholds.critical), "\(gib) GiB")
            XCTAssertLessThan(thresholds.critical, thresholds.warning, "\(gib) GiB")
            XCTAssertGreaterThanOrEqual(thresholds.warning, previous.warning, "more memory never warns sooner")
            XCTAssertGreaterThanOrEqual(thresholds.critical, previous.critical)
            previous = thresholds
        }
    }

    func testAFourGigabytePhoneIsNoLongerWarnedWithHalfItsRoomFree() {
        let limit = 2_048 * mib
        XCTAssertEqual(Pressure(available: 800 * mib), .warning, "the fixed threshold")
        XCTAssertEqual(Pressure(available: 800 * mib, limit: limit), .normal)
        XCTAssertEqual(Pressure(available: 451 * mib, limit: limit), .normal)
        XCTAssertEqual(Pressure(available: 450 * mib, limit: limit), .warning)
        XCTAssertEqual(Pressure(available: 250 * mib, limit: limit), .warning)
        XCTAssertEqual(Pressure(available: 250 * mib - 1, limit: limit), .critical)
        XCTAssertEqual(Pressure(available: 0, limit: limit), .normal, "unknown headroom limits nothing")
        // The watch's cooldown holds whatever the limit.
        XCTAssertEqual(Pressure(available: 2_000 * mib, at: 5, lastWarning: 4, limit: limit), .warning)
    }

    func testALevelIsLeftWithAQuarterMoreOfItsScaledThreshold() {
        let limit = 3_072 * mib
        let (warning, critical) = Pressure.thresholds(limit: limit)
        let leaveWarning = warning + warning / Pressure.recoveryDivisor
        let leaveCritical = critical + critical / Pressure.recoveryDivisor
        XCTAssertEqual(Pressure(available: critical - 1, was: .normal, limit: limit), .critical)
        XCTAssertEqual(Pressure(available: leaveCritical - 1, was: .critical, limit: limit), .critical)
        XCTAssertEqual(Pressure(available: leaveCritical, was: .critical, limit: limit), .warning)
        XCTAssertEqual(Pressure(available: warning, was: .normal, limit: limit), .normal)
        XCTAssertEqual(Pressure(available: warning - 1, was: .normal, limit: limit), .warning)
        XCTAssertEqual(Pressure(available: leaveWarning - 1, was: .warning, limit: limit), .warning)
        XCTAssertEqual(Pressure(available: leaveWarning, was: .warning, limit: limit), .normal)
    }

    func testTheLimitIsWhatIsUsedAndWhatIsLeft() {
        XCTAssertEqual(DeviceMemoryTier.limit(footprint: 700 * mib, available: 1_348 * mib), 2_048 * mib)
        XCTAssertNil(DeviceMemoryTier.limit(footprint: 700 * mib, available: 0), "the Simulator tells nothing left")
        XCTAssertNil(DeviceMemoryTier.limit(footprint: nil, available: 1_000 * mib))
        // iPadOS giving the app more as it runs moves the thresholds with it.
        let before = Pressure.thresholds(limit: DeviceMemoryTier.limit(footprint: 900 * mib, available: 1_148 * mib))
        let after = Pressure.thresholds(limit: DeviceMemoryTier.limit(footprint: 900 * mib, available: 2_172 * mib))
        XCTAssertLessThan(before.warning, after.warning)
    }
}
