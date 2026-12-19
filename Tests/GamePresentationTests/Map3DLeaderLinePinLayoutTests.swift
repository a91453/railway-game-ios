import GamePresentation
import XCTest

final class Map3DLeaderLinePinLayoutTests: XCTestCase {
    private static let phoneViewport = ScreenSize(width: 390, height: 844)
    private static let phoneSafeInsets = ScreenInsets(top: 88, leading: 16, bottom: 96, trailing: 16)

    // MARK: - Dense Metro Area (Taipei Station Cluster)

    func testDenseTaipeiClusterPreventsOverlapAndKeepsHubAndSelected() throws {
        // 12 closely spaced POIs inspired by central Taipei (Taipei Main, Beimen,
        // Zhongshan, Shandao Temple, Ximen, NTU Hospital, Taipei City Hall/Landmarks).
        let candidates: [LeaderLinePinCandidate] = [
            LeaderLinePinCandidate(
                id: "sta.beimen", kind: .station,
                x: 168, y: 416, distanceMeters: 520,
                capsuleWidth: 68, capsuleHeight: 24, priority: 2
            ),
            LeaderLinePinCandidate(
                id: "sta.taipei_main", kind: .majorHub,
                x: 196, y: 420, distanceMeters: 560,
                capsuleWidth: 88, capsuleHeight: 24, priority: 5
            ),
            LeaderLinePinCandidate(
                id: "sta.zhongshan", kind: .station,
                x: 202, y: 378, distanceMeters: 540,
                capsuleWidth: 68, capsuleHeight: 24, priority: 2
            ),
            LeaderLinePinCandidate(
                id: "sta.shandao", kind: .station,
                x: 248, y: 424, distanceMeters: 530,
                capsuleWidth: 78, capsuleHeight: 24, priority: 1
            ),
            LeaderLinePinCandidate(
                id: "sta.ximen", kind: .station,
                x: 146, y: 462, distanceMeters: 510,
                capsuleWidth: 68, capsuleHeight: 24, priority: 2,
                isSelected: true
            ),
            LeaderLinePinCandidate(
                id: "sta.ntu_hospital", kind: .station,
                x: 194, y: 466, distanceMeters: 500,
                capsuleWidth: 82, capsuleHeight: 24, priority: 1
            ),
            LeaderLinePinCandidate(
                id: "sta.songjiang_nanjing", kind: .station,
                x: 294, y: 382, distanceMeters: 610,
                capsuleWidth: 88, capsuleHeight: 24, priority: 2
            ),
            LeaderLinePinCandidate(
                id: "sta.zhongxiao_xinsheng", kind: .station,
                x: 296, y: 432, distanceMeters: 590,
                capsuleWidth: 88, capsuleHeight: 24, priority: 2
            ),
            LeaderLinePinCandidate(
                id: "sta.xiaonanmen", kind: .station,
                x: 152, y: 504, distanceMeters: 575,
                capsuleWidth: 74, capsuleHeight: 24, priority: 1
            ),
            LeaderLinePinCandidate(
                id: "lmk.north_gate", kind: .landmark,
                x: 162, y: 426, distanceMeters: 550,
                capsuleWidth: 74, capsuleHeight: 24, priority: 1
            ),
            LeaderLinePinCandidate(
                id: "lmk.presidential_office", kind: .landmark,
                x: 186, y: 492, distanceMeters: 580,
                capsuleWidth: 80, capsuleHeight: 24, priority: 2
            ),
            LeaderLinePinCandidate(
                id: "badge.bl_line", kind: .lineBadge,
                x: 218, y: 422, distanceMeters: 480,
                capsuleWidth: 52, capsuleHeight: 22, priority: 0
            ),
        ]

        let config = LeaderLinePinLayoutConfig.default
        let result = Map3DLeaderLinePinLayout.layout(
            candidates: candidates,
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config
        )

        // Every candidate must be accounted for in placed or culled.
        XCTAssertEqual(result.placed.count + result.culled.count, candidates.count)
        XCTAssertGreaterThanOrEqual(result.placed.count, 3)
        XCTAssertTrue(result.culled.contains { $0.reason == .overlapped }, "Dense cluster should thin overlapping pins")

        // Selected station and major hub must both survive and rank first.
        let placedIDs = result.placed.map(\.id)
        XCTAssertEqual(placedIDs.first, "sta.ximen", "Selected station must rank #0")
        XCTAssertTrue(placedIDs.contains("sta.taipei_main"), "Major hub must be retained")
        if let selectedRank = placedIDs.firstIndex(of: "sta.ximen"),
           let hubRank = placedIDs.firstIndex(of: "sta.taipei_main") {
            XCTAssertLessThan(selectedRank, hubRank)
        }

        // Strict zero-overlap invariant (with gutters) and zero leader-line crossing invariant.
        assertNoCollisionsOrCrossings(result.placed, config: config)

        // Strict safe-viewport containment invariant.
        let safeRect = try XCTUnwrap(
            Map3DLeaderLinePinLayout.safeViewportRect(viewport: Self.phoneViewport, safeInsets: Self.phoneSafeInsets)
        )
        for pin in result.placed {
            assertInside(pin.capsuleFrame, bounds: safeRect)
            XCTAssertGreaterThanOrEqual(pin.anchor.x, safeRect.x)
            XCTAssertLessThanOrEqual(pin.anchor.x, safeRect.x + safeRect.width)
            XCTAssertGreaterThanOrEqual(pin.anchor.y, safeRect.y)
            XCTAssertLessThanOrEqual(pin.anchor.y, safeRect.y + safeRect.height)
        }

        // Determinism: reversing or permuting input order yields the exact same output.
        let reversed = Map3DLeaderLinePinLayout.layout(
            candidates: candidates.reversed(),
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config
        )
        XCTAssertEqual(result, reversed)
    }

    // MARK: - Distance-Stratified Fade & Height Curve

    func testDistanceCurveBandsMonotonicityAndKindStratification() {
        let style = LeaderLineDistanceStyle.default

        // Near band: short stem (< medium), full opacity.
        let nearStation = style.evaluate(distanceMeters: 100, kind: .station)
        XCTAssertEqual(nearStation.band, .near)
        XCTAssertEqual(nearStation.opacity, 1.0, accuracy: 1e-9)
        XCTAssertEqual(nearStation.leaderHeight, style.nearLeaderHeight, accuracy: 1e-9)
        XCTAssertLessThan(nearStation.leaderHeight, style.mediumLeaderHeight)

        // Medium band: standard vertical stem within 24...44 pt, full opacity.
        let medStation = style.evaluate(distanceMeters: 600, kind: .station)
        XCTAssertEqual(medStation.band, .medium)
        XCTAssertEqual(medStation.opacity, 1.0, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(medStation.leaderHeight, 24.0)
        XCTAssertLessThanOrEqual(medStation.leaderHeight, 44.0)

        // Far band midpoint: exact 0.5 opacity under symmetric smoothstep.
        let stationRange = style.fadeRange(for: .station)
        let stationMid = (stationRange.fadeStartMeters + stationRange.maxDistanceMeters) * 0.5
        let farMidStation = style.evaluate(distanceMeters: stationMid, kind: .station)
        XCTAssertEqual(farMidStation.band, .far)
        XCTAssertEqual(farMidStation.opacity, 0.5, accuracy: 1e-9)

        // Beyond maxDistanceMeters: strictly culled with zero opacity.
        let atMax = style.evaluate(distanceMeters: stationRange.maxDistanceMeters, kind: .station)
        XCTAssertEqual(atMax, .culled)
        let pastMax = style.evaluate(distanceMeters: stationRange.maxDistanceMeters + 500, kind: .station)
        XCTAssertEqual(pastMax, .culled)

        // Monotonicity across 0...6000 m for every kind.
        for kind in LeaderLinePinKind.allCases {
            var previousOpacity = 1.0
            var previousHeight = 0.0
            for step in stride(from: 0.0, through: 6_000.0, by: 25.0) {
                let evaluated = style.evaluate(distanceMeters: step, kind: kind)
                XCTAssertGreaterThanOrEqual(evaluated.opacity, 0.0)
                XCTAssertLessThanOrEqual(evaluated.opacity, 1.0)
                XCTAssertLessThanOrEqual(
                    evaluated.opacity,
                    previousOpacity + 1e-12,
                    "Opacity must be monotonically non-increasing for \(kind) at \(step)m"
                )
                if evaluated.band != .culled {
                    XCTAssertGreaterThanOrEqual(
                        evaluated.leaderHeight,
                        previousHeight - 1e-12,
                        "Base leader height must be monotonically non-decreasing before culling for \(kind) at \(step)m"
                    )
                    previousHeight = evaluated.leaderHeight
                }
                previousOpacity = evaluated.opacity
            }
        }

        // Kind stratification: majorHub >= landmark >= station >= lineBadge at all distances,
        // and major hubs remain visible well after local stations are culled.
        for step in stride(from: 0.0, through: 5_500.0, by: 100.0) {
            let hubOp = style.evaluate(distanceMeters: step, kind: .majorHub).opacity
            let lmkOp = style.evaluate(distanceMeters: step, kind: .landmark).opacity
            let staOp = style.evaluate(distanceMeters: step, kind: .station).opacity
            let bdgOp = style.evaluate(distanceMeters: step, kind: .lineBadge).opacity
            XCTAssertGreaterThanOrEqual(hubOp, lmkOp - 1e-12, "At \(step)m")
            XCTAssertGreaterThanOrEqual(lmkOp, staOp - 1e-12, "At \(step)m")
            XCTAssertGreaterThanOrEqual(staOp, bdgOp - 1e-12, "At \(step)m")
        }

        // At 2500 m, regular station is culled while majorHub is still at full opacity.
        XCTAssertEqual(style.evaluate(distanceMeters: 2_500, kind: .station).band, .culled)
        XCTAssertEqual(style.evaluate(distanceMeters: 2_500, kind: .majorHub).opacity, 1.0, accuracy: 1e-9)
        XCTAssertEqual(style.evaluate(distanceMeters: 2_500, kind: .landmark).band, .far)
        XCTAssertGreaterThan(style.evaluate(distanceMeters: 2_500, kind: .landmark).opacity, 0.8)
    }

    // MARK: - Two-Tier Vertical Stagger & Leader-Line Crossing Guard

    func testTwoTierStaggerLiftsNeighbourAndCullsThirdBeyondCap() throws {
        // Two horizontally adjacent stations spaced by 52 pt with 80 pt capsules:
        // - Tier 0 capsules overlap horizontally (52 < 80 + 6).
        // - Anchor spacing 52 > halfWidth (40) + lineClearance (2) = 42, so vertical
        //   leader stems do NOT cross each other's capsules!
        // - Station B cleanly elevates to staggerTier 1.
        // - A third station right beside B at x = 256 collides at both tier 0 and tier 1,
        //   so with maxStaggerTiers = 2 it is gracefully culled (.overlapped).
        let a = LeaderLinePinCandidate(
            id: "sta.a", kind: .majorHub,
            x: 160, y: 420, distanceMeters: 500,
            capsuleWidth: 80, capsuleHeight: 24
        )
        let b = LeaderLinePinCandidate(
            id: "sta.b", kind: .station,
            x: 212, y: 420, distanceMeters: 520,
            capsuleWidth: 80, capsuleHeight: 24
        )
        let c = LeaderLinePinCandidate(
            id: "sta.c", kind: .station,
            x: 216, y: 420, distanceMeters: 540,
            capsuleWidth: 80, capsuleHeight: 24
        )

        let config = LeaderLinePinLayoutConfig.default
        let result = Map3DLeaderLinePinLayout.layout(
            candidates: [a, b, c],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config
        )

        XCTAssertEqual(result.placed.map(\.id), ["sta.a", "sta.b"])
        let first = try XCTUnwrap(result.placed.first)
        let second = try XCTUnwrap(result.placed.dropFirst().first)
        XCTAssertEqual(first.staggerTier, 0)
        XCTAssertEqual(second.staggerTier, 1)
        XCTAssertGreaterThan(second.leaderHeight, first.leaderHeight)

        // Third candidate exceeds the 2-tier cap and is thinned.
        XCTAssertEqual(result.culled, [CulledLeaderLinePin(id: "sta.c", kind: .station, reason: .overlapped)])
        assertNoCollisionsOrCrossings(result.placed, config: config)
    }

    func testLeaderLineCrossingGuardPreventsStemSlicingThroughPlacedCapsule() throws {
        // Station B's anchor (x = 180) lies directly inside Station A's horizontal
        // capsule span ([120, 200]). Lifting B to tier 1 avoids capsule-capsule
        // overlap, but B's vertical stem at x = 180 would slice straight through A's capsule.
        let a = LeaderLinePinCandidate(
            id: "sta.a", kind: .majorHub,
            x: 160, y: 420, distanceMeters: 500,
            capsuleWidth: 80, capsuleHeight: 24
        )
        let b = LeaderLinePinCandidate(
            id: "sta.b", kind: .station,
            x: 180, y: 424, distanceMeters: 520,
            capsuleWidth: 80, capsuleHeight: 24
        )

        var guardedConfig = LeaderLinePinLayoutConfig.default
        guardedConfig.avoidLeaderLineCrossings = true
        let guarded = Map3DLeaderLinePinLayout.layout(
            candidates: [a, b],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: guardedConfig
        )
        XCTAssertEqual(guarded.placed.map(\.id), ["sta.a"])
        XCTAssertEqual(guarded.culled, [CulledLeaderLinePin(id: "sta.b", kind: .station, reason: .overlapped)])

        // Turning the crossing guard off confirms tier 1 would otherwise have placed B.
        var unguardedConfig = guardedConfig
        unguardedConfig.avoidLeaderLineCrossings = false
        let unguarded = Map3DLeaderLinePinLayout.layout(
            candidates: [a, b],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: unguardedConfig
        )
        XCTAssertEqual(unguarded.placed.map(\.id), ["sta.a", "sta.b"])
        let unguardedSecond = try XCTUnwrap(unguarded.placed.dropFirst().first)
        XCTAssertEqual(unguardedSecond.staggerTier, 1)
    }

    // MARK: - Cross-Frame Hysteresis Stability

    func testHysteresisPreventsFlickerOnSmallCameraDriftAndReleasesOnLargeMove() {
        let config = LeaderLinePinLayoutConfig.default // hysteresisDistanceMeters = 45 m

        // Frame 1: Station A (500 m) beats overlapping Station B (510 m) at same location.
        let frame1Candidates = [
            LeaderLinePinCandidate(id: "sta.a", kind: .station, x: 200, y: 420, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "sta.b", kind: .station, x: 204, y: 420, distanceMeters: 510, capsuleWidth: 80, capsuleHeight: 24),
        ]
        let frame1 = Map3DLeaderLinePinLayout.layout(
            candidates: frame1Candidates,
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config
        )
        XCTAssertEqual(frame1.placed.map(\.id), ["sta.a"])

        // Frame 2: Camera jitters slightly so B is 16 m closer than A (494 m vs 510 m).
        // Without hysteresis B would pop in; with previouslyVisibleIDs, A stays stable.
        let frame2Candidates = [
            LeaderLinePinCandidate(id: "sta.a", kind: .station, x: 200, y: 420, distanceMeters: 510, capsuleWidth: 80, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "sta.b", kind: .station, x: 204, y: 420, distanceMeters: 494, capsuleWidth: 80, capsuleHeight: 24),
        ]
        let frame2Stable = Map3DLeaderLinePinLayout.layout(
            candidates: frame2Candidates,
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config,
            previouslyVisibleIDs: frame1.visibleIDs
        )
        XCTAssertEqual(frame2Stable.placed.map(\.id), ["sta.a"], "Hysteresis should keep sta.a on tiny camera drift")

        let frame2Stateless = Map3DLeaderLinePinLayout.layout(
            candidates: frame2Candidates,
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config
        )
        XCTAssertEqual(frame2Stateless.placed.map(\.id), ["sta.b"], "Without hysteresis, closer sta.b would immediately flip in")

        // Frame 3: Camera moves decisively so B is 90 m closer than A (> 45 m hysteresis) -> B takes over.
        let frame3Candidates = [
            LeaderLinePinCandidate(id: "sta.a", kind: .station, x: 200, y: 420, distanceMeters: 580, capsuleWidth: 80, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "sta.b", kind: .station, x: 204, y: 420, distanceMeters: 490, capsuleWidth: 80, capsuleHeight: 24),
        ]
        let frame3 = Map3DLeaderLinePinLayout.layout(
            candidates: frame3Candidates,
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config,
            previouslyVisibleIDs: frame2Stable.visibleIDs
        )
        XCTAssertEqual(frame3.placed.map(\.id), ["sta.b"], "Substantial camera move must let sta.b take over")

        // Hysteresis never overrides selection or a higher kind tier.
        let selectedOverride = Map3DLeaderLinePinLayout.layout(
            candidates: [
                LeaderLinePinCandidate(id: "sta.a", kind: .station, x: 200, y: 420, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24),
                LeaderLinePinCandidate(id: "sta.b", kind: .station, x: 204, y: 420, distanceMeters: 520, capsuleWidth: 80, capsuleHeight: 24, isSelected: true),
            ],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config,
            previouslyVisibleIDs: ["sta.a"]
        )
        XCTAssertEqual(selectedOverride.placed.map(\.id), ["sta.b"])
    }

    func testFarFadeBoundaryHysteresisStillEnforcesMaxDistance() {
        let config = LeaderLinePinLayoutConfig.default
        let range = config.distanceStyle.fadeRange(for: .station)
        // Pick a distance where opacity lies between exit threshold (0.02) and enter threshold (0.04).
        // For smoothstep(t) = 0.97 => t ≈ 0.899 => d ≈ 1100 + 0.90 * 1100 = 2090 m (opacity ≈ 0.028).
        let boundaryDist = range.fadeStartMeters + 0.90 * (range.maxDistanceMeters - range.fadeStartMeters)
        let opacity = config.distanceStyle.evaluate(distanceMeters: boundaryDist, kind: .station).opacity
        XCTAssertGreaterThan(opacity, config.distanceStyle.minimumVisibleOpacity * config.hysteresisExitOpacityRatio)
        XCTAssertLessThan(opacity, config.distanceStyle.minimumVisibleOpacity)

        let pin = LeaderLinePinCandidate(
            id: "sta.edge", kind: .station,
            x: 200, y: 420, distanceMeters: boundaryDist,
            capsuleWidth: 72, capsuleHeight: 24
        )
        // Newly entering pin waits until opacity >= enter threshold.
        let entering = Map3DLeaderLinePinLayout.layout(
            candidates: [pin],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config
        )
        XCTAssertTrue(entering.placed.isEmpty)

        // Previously visible pin stays smoothly visible inside the hysteresis margin.
        let staying = Map3DLeaderLinePinLayout.layout(
            candidates: [pin],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config,
            previouslyVisibleIDs: ["sta.edge"]
        )
        XCTAssertEqual(staying.placed.map(\.id), ["sta.edge"])

        // Once at or beyond maxDistanceMeters, even a previously visible pin is strictly culled.
        let pastMax = LeaderLinePinCandidate(
            id: "sta.edge", kind: .station,
            x: 200, y: 420, distanceMeters: range.maxDistanceMeters,
            capsuleWidth: 72, capsuleHeight: 24
        )
        let culledPastMax = Map3DLeaderLinePinLayout.layout(
            candidates: [pastMax],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config,
            previouslyVisibleIDs: ["sta.edge"]
        )
        XCTAssertTrue(culledPastMax.placed.isEmpty)
        XCTAssertEqual(culledPastMax.culled, [CulledLeaderLinePin(id: "sta.edge", kind: .station, reason: .beyondMaxDistance)])
    }

    // MARK: - Safe-Area Insets & Defensive Guards

    func testSafeAreaInsetClippingCullsPinsIntrudingIntoHUDMargins() {
        // Safe rect is x in [16, 374], y in [88, 748].
        let candidates = [
            // Valid center pin
            LeaderLinePinCandidate(id: "center", kind: .station, x: 195, y: 420, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24),
            // Anchor inside safe rect (y = 110), but capsule top = 110 - ~29 - 24 = 57 < 88 (intrudes into top HUD bar!)
            LeaderLinePinCandidate(id: "top_hud_overlap", kind: .station, x: 195, y: 110, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24),
            // Anchor under bottom HUD bar (y = 780 > 748)
            LeaderLinePinCandidate(id: "bottom_hud", kind: .station, x: 195, y: 780, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24),
            // Capsule left edge = 30 - 40 = -10 < 16 (clips leading safe edge)
            LeaderLinePinCandidate(id: "leading_clip", kind: .station, x: 30, y: 420, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24),
            // Capsule right edge = 360 + 40 = 400 > 374 (clips trailing safe edge)
            LeaderLinePinCandidate(id: "trailing_clip", kind: .station, x: 360, y: 420, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24),
        ]

        let result = Map3DLeaderLinePinLayout.layout(
            candidates: candidates,
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets
        )

        XCTAssertEqual(result.placed.map(\.id), ["center"])
        XCTAssertEqual(result.culled.count, 4)
        XCTAssertTrue(result.culled.allSatisfy { $0.reason == .outsideSafeViewport })
    }

    func testEmptyInputNegativeDistancesNonFiniteGeometryAndDegenerateViewports() {
        // 1. Empty input.
        let empty = Map3DLeaderLinePinLayout.layout(
            candidates: [],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets
        )
        XCTAssertEqual(empty, .empty)

        // 2. Mix of malformed inputs alongside one valid pin and a duplicate ID.
        let mixed: [LeaderLinePinCandidate] = [
            LeaderLinePinCandidate(id: "bad.nan_x", kind: .station, x: .nan, y: 400, distanceMeters: 500, capsuleWidth: 70, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "bad.inf_y", kind: .station, x: 200, y: .infinity, distanceMeters: 500, capsuleWidth: 70, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "bad.neg_dist", kind: .station, x: 200, y: 400, distanceMeters: -5, capsuleWidth: 70, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "bad.nan_dist", kind: .station, x: 200, y: 400, distanceMeters: .nan, capsuleWidth: 70, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "bad.zero_w", kind: .station, x: 200, y: 400, distanceMeters: 500, capsuleWidth: 0, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "bad.neg_h", kind: .station, x: 200, y: 400, distanceMeters: 500, capsuleWidth: 70, capsuleHeight: -10),
            LeaderLinePinCandidate(id: "bad.inf_prio", kind: .station, x: 200, y: 400, distanceMeters: 500, capsuleWidth: 70, capsuleHeight: 24, priority: .infinity),
            LeaderLinePinCandidate(id: "ok.pin", kind: .majorHub, x: 200, y: 420, distanceMeters: 450, capsuleWidth: 80, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "ok.pin", kind: .station, x: 260, y: 420, distanceMeters: 600, capsuleWidth: 70, capsuleHeight: 24),
        ]

        let mixedResult = Map3DLeaderLinePinLayout.layout(
            candidates: mixed,
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets
        )
        XCTAssertEqual(mixedResult.placed.map(\.id), ["ok.pin"])
        XCTAssertEqual(mixedResult.placed.first?.kind, .majorHub)

        let invalidIDs = Set(mixedResult.culled.filter { $0.reason == .invalidGeometry }.map(\.id))
        XCTAssertEqual(invalidIDs, ["bad.nan_x", "bad.inf_y", "bad.neg_dist", "bad.nan_dist", "bad.zero_w", "bad.neg_h", "bad.inf_prio"])
        XCTAssertEqual(
            mixedResult.culled.filter { $0.reason == .duplicateID },
            [CulledLeaderLinePin(id: "ok.pin", kind: .station, reason: .duplicateID)]
        )

        // 3. Distance style defensive evaluation on negative and non-finite inputs.
        let style = LeaderLineDistanceStyle.default
        XCTAssertEqual(style.evaluate(distanceMeters: -0.01, kind: .majorHub), .culled)
        XCTAssertEqual(style.evaluate(distanceMeters: .nan, kind: .majorHub), .culled)
        XCTAssertEqual(style.evaluate(distanceMeters: .infinity, kind: .majorHub), .culled)
        XCTAssertEqual(style.evaluate(distanceMeters: -.infinity, kind: .majorHub), .culled)

        // 4. Degenerate viewports / overflowing safeInsets never crash and place nothing.
        let validPin = [
            LeaderLinePinCandidate(id: "ok", kind: .majorHub, x: 100, y: 100, distanceMeters: 400, capsuleWidth: 60, capsuleHeight: 24),
        ]
        XCTAssertTrue(Map3DLeaderLinePinLayout.layout(candidates: validPin, viewport: ScreenSize(width: 0, height: 844)).placed.isEmpty)
        XCTAssertTrue(Map3DLeaderLinePinLayout.layout(candidates: validPin, viewport: ScreenSize(width: .nan, height: 844)).placed.isEmpty)
        XCTAssertTrue(
            Map3DLeaderLinePinLayout.layout(
                candidates: validPin,
                viewport: Self.phoneViewport,
                safeInsets: ScreenInsets(top: 500, leading: 20, bottom: 500, trailing: 20)
            ).placed.isEmpty
        )
        XCTAssertTrue(
            Map3DLeaderLinePinLayout.layout(
                candidates: validPin,
                viewport: Self.phoneViewport,
                safeInsets: ScreenInsets(top: .nan, leading: 0, bottom: 0, trailing: 0)
            ).placed.isEmpty
        )
    }

    func testCapacityLimitAndPriorityOrdering() {
        let candidates = [
            LeaderLinePinCandidate(id: "line.1", kind: .lineBadge, x: 100, y: 300, distanceMeters: 400, capsuleWidth: 50, capsuleHeight: 22),
            LeaderLinePinCandidate(id: "sta.1", kind: .station, x: 200, y: 300, distanceMeters: 450, capsuleWidth: 70, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "lmk.1", kind: .landmark, x: 300, y: 300, distanceMeters: 500, capsuleWidth: 76, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "hub.1", kind: .majorHub, x: 150, y: 500, distanceMeters: 600, capsuleWidth: 84, capsuleHeight: 24),
            LeaderLinePinCandidate(id: "pin.1", kind: .station, x: 280, y: 500, distanceMeters: 700, capsuleWidth: 70, capsuleHeight: 24, isPinned: true),
        ]
        var config = LeaderLinePinLayoutConfig.default
        config.maxVisibleCount = 3

        let result = Map3DLeaderLinePinLayout.layout(
            candidates: candidates,
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: config
        )

        // Expected order: pinned station > majorHub > landmark; remaining 2 hit capacityLimit.
        XCTAssertEqual(result.placed.map(\.id), ["pin.1", "hub.1", "lmk.1"])
        XCTAssertEqual(result.placed.map(\.priorityRank), [0, 1, 2])
        XCTAssertEqual(
            result.culled.map(\.id),
            ["sta.1", "line.1"]
        )
        XCTAssertTrue(result.culled.allSatisfy { $0.reason == .capacityLimit })
    }

    // MARK: - Capsule Size Estimation & 3D Camera Projection

    func testCapsuleSizeEstimationAndCameraProjection() {
        let cjkSize = LeaderLinePinCandidate.estimateCapsuleSize(title: "台北車站")
        let shortSize = LeaderLinePinCandidate.estimateCapsuleSize(title: "BL")
        XCTAssertGreaterThan(cjkSize.width, shortSize.width)
        XCTAssertGreaterThanOrEqual(shortSize.width, 44)
        XCTAssertEqual(cjkSize.height, 24)

        let camera = Map3DCamera(
            target: Map3DPoint(0, 0, 0),
            distance: 600,
            heading: 0,
            viewport: (width: 390, height: 844)
        )
        let anchors = [
            LeaderLinePinWorldAnchor(
                id: "hub.origin",
                kind: .majorHub,
                position: Map3DPoint(0, 0, 0),
                capsuleSize: cjkSize
            ),
            LeaderLinePinWorldAnchor(
                id: "sta.east",
                kind: .station,
                position: Map3DPoint(40, 0, 40),
                capsuleSize: LeaderLinePinCandidate.estimateCapsuleSize(title: "善導寺")
            ),
            LeaderLinePinWorldAnchor(
                id: "behind.eye",
                kind: .station,
                position: camera.eye + Map3DPoint(0, 400, 0),
                capsuleSize: cjkSize
            ),
            LeaderLinePinWorldAnchor(
                id: "bad.nan",
                kind: .landmark,
                position: Map3DPoint(.nan, 0, 0),
                capsuleSize: cjkSize
            ),
        ]

        let projected = Map3DLeaderLinePinLayout.projectCandidates(anchors, camera: camera)
        XCTAssertEqual(projected.map(\.id), ["hub.origin", "sta.east"])
        XCTAssertEqual(projected[0].distanceMeters, 600, accuracy: 2.0)

        let layout = Map3DLeaderLinePinLayout.layout(
            candidates: projected,
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets
        )
        XCTAssertEqual(layout.placed.count, 2)
        assertNoCollisionsOrCrossings(layout.placed, config: .default)
    }

    func testDeterministicIDTieBreakAndTopEdgeStaggerCeiling() {
        // Exact tie in kind, priority and distance -> lexicographically smaller ID wins.
        let tieA = LeaderLinePinCandidate(id: "sta.alpha", kind: .station, x: 200, y: 420, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24)
        let tieB = LeaderLinePinCandidate(id: "sta.beta", kind: .station, x: 200, y: 420, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24)
        let tieForward = Map3DLeaderLinePinLayout.layout(
            candidates: [tieA, tieB],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets
        )
        let tieBackward = Map3DLeaderLinePinLayout.layout(
            candidates: [tieB, tieA],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets
        )
        XCTAssertEqual(tieForward.placed.map(\.id), ["sta.alpha"])
        XCTAssertEqual(tieForward, tieBackward)

        // Two horizontally adjacent stations right below the top HUD safe edge (y = 88):
        // - Tier 0 fits (anchor y = 148, stem ~29, capsule height 24 => top ~95 >= 88).
        // - Tier 1 would push top to ~63 < 88, so neighbour B cannot stagger above HUD and is culled (.overlapped).
        let nearTopA = LeaderLinePinCandidate(id: "top.a", kind: .majorHub, x: 160, y: 148, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24)
        let nearTopB = LeaderLinePinCandidate(id: "top.b", kind: .station, x: 212, y: 148, distanceMeters: 520, capsuleWidth: 80, capsuleHeight: 24)
        let topResult = Map3DLeaderLinePinLayout.layout(
            candidates: [nearTopA, nearTopB],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets
        )
        XCTAssertEqual(topResult.placed.map(\.id), ["top.a"])
        XCTAssertEqual(topResult.culled, [CulledLeaderLinePin(id: "top.b", kind: .station, reason: .overlapped)])

        // maxLeaderHeight cap also prevents tier-1 lift when configured tight.
        var tightCap = LeaderLinePinLayoutConfig.default
        tightCap.maxLeaderHeight = 40
        let capResult = Map3DLeaderLinePinLayout.layout(
            candidates: [
                LeaderLinePinCandidate(id: "cap.a", kind: .majorHub, x: 160, y: 420, distanceMeters: 500, capsuleWidth: 80, capsuleHeight: 24),
                LeaderLinePinCandidate(id: "cap.b", kind: .station, x: 212, y: 420, distanceMeters: 520, capsuleWidth: 80, capsuleHeight: 24),
            ],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets,
            config: tightCap
        )
        XCTAssertEqual(capResult.placed.map(\.id), ["cap.a"])
        XCTAssertEqual(capResult.culled, [CulledLeaderLinePin(id: "cap.b", kind: .station, reason: .overlapped)])
    }

    func testNearMediumFarLayoutOutputsConsistentStemAndOpacityProgression() {
        let near = LeaderLinePinCandidate(id: "pin.near", kind: .station, x: 100, y: 400, distanceMeters: 110, capsuleWidth: 68, capsuleHeight: 24)
        let medium = LeaderLinePinCandidate(id: "pin.med", kind: .station, x: 200, y: 400, distanceMeters: 600, capsuleWidth: 68, capsuleHeight: 24)
        let far = LeaderLinePinCandidate(id: "pin.far", kind: .station, x: 300, y: 400, distanceMeters: 1_650, capsuleWidth: 68, capsuleHeight: 24)
        let tooFar = LeaderLinePinCandidate(id: "pin.out", kind: .station, x: 200, y: 550, distanceMeters: 2_300, capsuleWidth: 68, capsuleHeight: 24)

        let result = Map3DLeaderLinePinLayout.layout(
            candidates: [tooFar, far, medium, near],
            viewport: Self.phoneViewport,
            safeInsets: Self.phoneSafeInsets
        )

        XCTAssertEqual(result.placed.map(\.id), ["pin.near", "pin.med", "pin.far"])
        XCTAssertEqual(result.placed[0].distanceBand, .near)
        XCTAssertEqual(result.placed[1].distanceBand, .medium)
        XCTAssertEqual(result.placed[2].distanceBand, .far)
        XCTAssertLessThan(result.placed[0].leaderHeight, result.placed[1].leaderHeight)
        XCTAssertEqual(result.placed[0].opacity, 1.0, accuracy: 1e-9)
        XCTAssertEqual(result.placed[1].opacity, 1.0, accuracy: 1e-9)
        XCTAssertEqual(result.placed[2].opacity, 0.5, accuracy: 1e-9)
        XCTAssertEqual(result.culled, [CulledLeaderLinePin(id: "pin.out", kind: .station, reason: .beyondMaxDistance)])
        assertNoCollisionsOrCrossings(result.placed, config: .default)
    }

    // MARK: - Helpers

    private func assertNoCollisionsOrCrossings(
        _ placed: [PlacedLeaderLinePin],
        config: LeaderLinePinLayoutConfig,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for i in 0 ..< placed.count {
            let a = placed[i]
            XCTAssertEqual(a.leaderTop.x, a.anchor.x, accuracy: 1e-9, file: file, line: line)
            XCTAssertEqual(a.anchor.y - a.leaderTop.y, a.leaderHeight, accuracy: 1e-9, file: file, line: line)
            XCTAssertEqual(a.capsuleFrame.y + a.capsuleFrame.height, a.leaderTop.y, accuracy: 1e-9, file: file, line: line)

            for j in (i + 1) ..< placed.count {
                let b = placed[j]
                XCTAssertFalse(
                    Map3DLeaderLinePinLayout.capsulesOverlap(
                        a.capsuleFrame,
                        b.capsuleFrame,
                        horizontalGutter: config.horizontalGutter,
                        verticalGutter: config.verticalGutter
                    ),
                    "Capsules \(a.id) \(a.capsuleFrame) and \(b.id) \(b.capsuleFrame) overlap",
                    file: file,
                    line: line
                )
                if config.avoidLeaderLineCrossings {
                    XCTAssertFalse(
                        Map3DLeaderLinePinLayout.leaderLineCrossesCapsule(
                            anchorX: a.anchor.x,
                            leaderTopY: a.leaderTop.y,
                            anchorY: a.anchor.y,
                            capsule: b.capsuleFrame,
                            clearance: config.leaderLineClearance
                        ),
                        "Leader line of \(a.id) crosses capsule of \(b.id)",
                        file: file,
                        line: line
                    )
                    XCTAssertFalse(
                        Map3DLeaderLinePinLayout.leaderLineCrossesCapsule(
                            anchorX: b.anchor.x,
                            leaderTopY: b.leaderTop.y,
                            anchorY: b.anchor.y,
                            capsule: a.capsuleFrame,
                            clearance: config.leaderLineClearance
                        ),
                        "Leader line of \(b.id) crosses capsule of \(a.id)",
                        file: file,
                        line: line
                    )
                }
            }
        }
    }

    private func assertInside(
        _ frame: ScreenFrame,
        bounds: ScreenFrame,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertGreaterThanOrEqual(frame.x, bounds.x - 1e-9, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.y, bounds.y - 1e-9, file: file, line: line)
        XCTAssertLessThanOrEqual(frame.x + frame.width, bounds.x + bounds.width + 1e-9, file: file, line: line)
        XCTAssertLessThanOrEqual(frame.y + frame.height, bounds.y + bounds.height + 1e-9, file: file, line: line)
    }
}
