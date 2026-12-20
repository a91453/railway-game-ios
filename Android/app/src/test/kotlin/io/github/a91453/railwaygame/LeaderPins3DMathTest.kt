package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1703: the Android port of iOS decision 1657's leader-line pin
 * layout ([LeaderLinePinLayout], [LeaderLineDistanceStyle]); the cases mirror
 * `Tests/GamePresentationTests/Map3DLeaderLinePinLayoutTests.swift` with the
 * same numbers, plus the orbit camera's projection, the interchange rule and
 * the HUD room the pins and the OpenStreetMap credit keep.
 */
class LeaderPins3DMathTest {
    private val phoneViewport = LeaderPinSize(390.0, 844.0)
    private val phoneSafeInsets = LeaderPinInsets(top = 88.0, left = 16.0, bottom = 96.0, right = 16.0)
    private val defaults = LeaderLinePinLayoutConfig()

    private fun pin(
        id: String,
        kind: LeaderLinePinKind,
        x: Double,
        y: Double,
        distance: Double,
        width: Double,
        height: Double,
        priority: Double = 0.0,
        isSelected: Boolean = false,
        isPinned: Boolean = false,
    ) = LeaderLinePinCandidate(id, kind, x, y, distance, width, height, priority, isSelected, isPinned)

    private fun layout(
        candidates: List<LeaderLinePinCandidate>,
        config: LeaderLinePinLayoutConfig = defaults,
        previous: Set<String> = emptySet(),
        viewport: LeaderPinSize = phoneViewport,
        insets: LeaderPinInsets = phoneSafeInsets,
    ) = LeaderLinePinLayout.layout(candidates, viewport, insets, config, previous)

    private fun culled(id: String, kind: LeaderLinePinKind, reason: LeaderLinePinCullReason) =
        CulledLeaderLinePin(id, kind, reason)

    // Dense metro area (Taipei station cluster).

    @Test
    fun denseTaipeiCluster_preventsOverlap_andKeepsHubAndSelected() {
        val candidates = listOf(
            pin("sta.beimen", LeaderLinePinKind.STATION, 168.0, 416.0, 520.0, 68.0, 24.0, priority = 2.0),
            pin("sta.taipei_main", LeaderLinePinKind.MAJOR_HUB, 196.0, 420.0, 560.0, 88.0, 24.0, priority = 5.0),
            pin("sta.zhongshan", LeaderLinePinKind.STATION, 202.0, 378.0, 540.0, 68.0, 24.0, priority = 2.0),
            pin("sta.shandao", LeaderLinePinKind.STATION, 248.0, 424.0, 530.0, 78.0, 24.0, priority = 1.0),
            pin("sta.ximen", LeaderLinePinKind.STATION, 146.0, 462.0, 510.0, 68.0, 24.0, priority = 2.0, isSelected = true),
            pin("sta.ntu_hospital", LeaderLinePinKind.STATION, 194.0, 466.0, 500.0, 82.0, 24.0, priority = 1.0),
            pin("sta.songjiang_nanjing", LeaderLinePinKind.STATION, 294.0, 382.0, 610.0, 88.0, 24.0, priority = 2.0),
            pin("sta.zhongxiao_xinsheng", LeaderLinePinKind.STATION, 296.0, 432.0, 590.0, 88.0, 24.0, priority = 2.0),
            pin("sta.xiaonanmen", LeaderLinePinKind.STATION, 152.0, 504.0, 575.0, 74.0, 24.0, priority = 1.0),
            pin("lmk.north_gate", LeaderLinePinKind.LANDMARK, 162.0, 426.0, 550.0, 74.0, 24.0, priority = 1.0),
            pin("lmk.presidential_office", LeaderLinePinKind.LANDMARK, 186.0, 492.0, 580.0, 80.0, 24.0, priority = 2.0),
            pin("badge.bl_line", LeaderLinePinKind.LINE_BADGE, 218.0, 422.0, 480.0, 52.0, 22.0, priority = 0.0),
        )
        val result = layout(candidates)

        assertEquals(candidates.size, result.placed.size + result.culled.size)
        assertTrue(result.placed.size >= 3)
        assertTrue("dense cluster thins overlaps", result.culled.any { it.reason == LeaderLinePinCullReason.OVERLAPPED })

        val ids = result.placed.map { it.id }
        assertEquals("selected station ranks first", "sta.ximen", ids.first())
        assertTrue("major hub kept", "sta.taipei_main" in ids)
        assertTrue(ids.indexOf("sta.ximen") < ids.indexOf("sta.taipei_main"))

        assertNoCollisionsOrCrossings(result.placed, defaults)
        val safe = LeaderLinePinLayout.safeViewportRect(phoneViewport, phoneSafeInsets)
        assertNotNull(safe)
        for (p in result.placed) {
            assertInside(p.capsuleFrame, safe!!)
            assertTrue(p.anchor.x >= safe.x && p.anchor.x <= safe.x + safe.width)
            assertTrue(p.anchor.y >= safe.y && p.anchor.y <= safe.y + safe.height)
        }

        // Whatever order the candidates come in, the result is the same.
        assertEquals(result, layout(candidates.reversed()))
        assertEquals(result, layout(candidates.shuffled(java.util.Random(1703))))
    }

    // Distance-stratified fade and height curve.

    @Test
    fun distanceCurve_bands_monotonicity_andKindStratification() {
        val style = LeaderLineDistanceStyle()

        val near = style.evaluate(100.0, LeaderLinePinKind.STATION)
        assertEquals(LeaderLineDistanceBand.NEAR, near.band)
        assertEquals(1.0, near.opacity, 1e-9)
        assertEquals(style.nearLeaderHeight, near.leaderHeight, 1e-9)
        assertTrue(near.leaderHeight < style.mediumLeaderHeight)

        val medium = style.evaluate(600.0, LeaderLinePinKind.STATION)
        assertEquals(LeaderLineDistanceBand.MEDIUM, medium.band)
        assertEquals(1.0, medium.opacity, 1e-9)
        assertTrue(medium.leaderHeight in 24.0..44.0)

        val range = style.fadeRange(LeaderLinePinKind.STATION)
        val mid = (range.fadeStartMeters + range.maxDistanceMeters) * 0.5
        val farMid = style.evaluate(mid, LeaderLinePinKind.STATION)
        assertEquals(LeaderLineDistanceBand.FAR, farMid.band)
        assertEquals(0.5, farMid.opacity, 1e-9)

        assertEquals(LeaderLinePinAppearance.CULLED, style.evaluate(range.maxDistanceMeters, LeaderLinePinKind.STATION))
        assertEquals(LeaderLinePinAppearance.CULLED, style.evaluate(range.maxDistanceMeters + 500.0, LeaderLinePinKind.STATION))

        for (kind in LeaderLinePinKind.values()) {
            var previousOpacity = 1.0
            var previousHeight = 0.0
            var d = 0.0
            while (d <= 6_000.0) {
                val e = style.evaluate(d, kind)
                assertTrue(e.opacity in 0.0..1.0)
                assertTrue("opacity non-increasing for $kind at $d", e.opacity <= previousOpacity + 1e-12)
                if (e.band != LeaderLineDistanceBand.CULLED) {
                    assertTrue("stem non-decreasing for $kind at $d", e.leaderHeight >= previousHeight - 1e-12)
                    previousHeight = e.leaderHeight
                }
                previousOpacity = e.opacity
                d += 25.0
            }
        }

        var d = 0.0
        while (d <= 5_500.0) {
            val hub = style.evaluate(d, LeaderLinePinKind.MAJOR_HUB).opacity
            val lmk = style.evaluate(d, LeaderLinePinKind.LANDMARK).opacity
            val sta = style.evaluate(d, LeaderLinePinKind.STATION).opacity
            val bdg = style.evaluate(d, LeaderLinePinKind.LINE_BADGE).opacity
            assertTrue("at $d", hub >= lmk - 1e-12)
            assertTrue("at $d", lmk >= sta - 1e-12)
            assertTrue("at $d", sta >= bdg - 1e-12)
            d += 100.0
        }

        assertEquals(LeaderLineDistanceBand.CULLED, style.evaluate(2_500.0, LeaderLinePinKind.STATION).band)
        assertEquals(1.0, style.evaluate(2_500.0, LeaderLinePinKind.MAJOR_HUB).opacity, 1e-9)
        assertEquals(LeaderLineDistanceBand.FAR, style.evaluate(2_500.0, LeaderLinePinKind.LANDMARK).band)
        assertTrue(style.evaluate(2_500.0, LeaderLinePinKind.LANDMARK).opacity > 0.8)
        // Each kind's fade starts and ends where decision 1657 sets it.
        assertEquals(LeaderLineKindFadeRange(900.0, 1_800.0), style.fadeRange(LeaderLinePinKind.LINE_BADGE))
        assertEquals(LeaderLineKindFadeRange(1_100.0, 2_200.0), style.fadeRange(LeaderLinePinKind.STATION))
        assertEquals(LeaderLineKindFadeRange(2_200.0, 4_200.0), style.fadeRange(LeaderLinePinKind.LANDMARK))
        assertEquals(LeaderLineKindFadeRange(2_600.0, 5_000.0), style.fadeRange(LeaderLinePinKind.MAJOR_HUB))
        assertTrue(LeaderLinePinKind.LINE_BADGE < LeaderLinePinKind.STATION)
        assertTrue(LeaderLinePinKind.STATION < LeaderLinePinKind.LANDMARK)
        assertTrue(LeaderLinePinKind.LANDMARK < LeaderLinePinKind.MAJOR_HUB)
    }

    // Two-tier vertical stagger and leader-line crossing guard.

    @Test
    fun twoTierStagger_liftsNeighbour_andCullsThirdBeyondCap() {
        val a = pin("sta.a", LeaderLinePinKind.MAJOR_HUB, 160.0, 420.0, 500.0, 80.0, 24.0)
        val b = pin("sta.b", LeaderLinePinKind.STATION, 212.0, 420.0, 520.0, 80.0, 24.0)
        val c = pin("sta.c", LeaderLinePinKind.STATION, 216.0, 420.0, 540.0, 80.0, 24.0)
        val result = layout(listOf(a, b, c))

        assertEquals(listOf("sta.a", "sta.b"), result.placed.map { it.id })
        assertEquals(0, result.placed[0].staggerTier)
        assertEquals(1, result.placed[1].staggerTier)
        assertTrue(result.placed[1].leaderHeight > result.placed[0].leaderHeight)
        assertEquals(listOf(culled("sta.c", LeaderLinePinKind.STATION, LeaderLinePinCullReason.OVERLAPPED)), result.culled)
        assertNoCollisionsOrCrossings(result.placed, defaults)
    }

    @Test
    fun crossingGuard_keepsAStemFromSlicingThroughAPlacedCapsule() {
        val a = pin("sta.a", LeaderLinePinKind.MAJOR_HUB, 160.0, 420.0, 500.0, 80.0, 24.0)
        val b = pin("sta.b", LeaderLinePinKind.STATION, 180.0, 424.0, 520.0, 80.0, 24.0)

        val guarded = layout(listOf(a, b), defaults.copy(avoidLeaderLineCrossings = true))
        assertEquals(listOf("sta.a"), guarded.placed.map { it.id })
        assertEquals(listOf(culled("sta.b", LeaderLinePinKind.STATION, LeaderLinePinCullReason.OVERLAPPED)), guarded.culled)

        val unguarded = layout(listOf(a, b), defaults.copy(avoidLeaderLineCrossings = false))
        assertEquals(listOf("sta.a", "sta.b"), unguarded.placed.map { it.id })
        assertEquals(1, unguarded.placed[1].staggerTier)

        // Both directions: a new capsule over a placed stem is refused as well.
        val stem = LeaderLinePinLayout.leaderLineCrossesCapsule(
            anchorX = 200.0, leaderTopY = 380.0, anchorY = 420.0,
            capsule = LeaderPinFrame(170.0, 390.0, 80.0, 24.0), clearance = 2.0,
        )
        assertTrue(stem)
        assertFalse(
            LeaderLinePinLayout.leaderLineCrossesCapsule(
                anchorX = 300.0, leaderTopY = 380.0, anchorY = 420.0,
                capsule = LeaderPinFrame(170.0, 390.0, 80.0, 24.0), clearance = 2.0,
            ),
        )
    }

    // Cross-frame hysteresis.

    @Test
    fun hysteresis_preventsFlickerOnSmallDrift_andReleasesOnLargeMove() {
        fun a(d: Double, selected: Boolean = false) = pin("sta.a", LeaderLinePinKind.STATION, 200.0, 420.0, d, 80.0, 24.0, isSelected = selected)
        fun b(d: Double, selected: Boolean = false) = pin("sta.b", LeaderLinePinKind.STATION, 204.0, 420.0, d, 80.0, 24.0, isSelected = selected)

        val frame1 = layout(listOf(a(500.0), b(510.0)))
        assertEquals(listOf("sta.a"), frame1.placed.map { it.id })

        val frame2Stable = layout(listOf(a(510.0), b(494.0)), previous = frame1.visibleIds)
        assertEquals("hysteresis keeps sta.a on a small drift", listOf("sta.a"), frame2Stable.placed.map { it.id })
        val frame2Stateless = layout(listOf(a(510.0), b(494.0)))
        assertEquals("without it the closer sta.b flips in", listOf("sta.b"), frame2Stateless.placed.map { it.id })

        val frame3 = layout(listOf(a(580.0), b(490.0)), previous = frame2Stable.visibleIds)
        assertEquals("a decisive move lets sta.b take over", listOf("sta.b"), frame3.placed.map { it.id })

        val selectedOverride = layout(listOf(a(500.0), b(520.0, selected = true)), previous = setOf("sta.a"))
        assertEquals(listOf("sta.b"), selectedOverride.placed.map { it.id })
    }

    @Test
    fun farFadeBoundary_hysteresisStillEnforcesMaxDistance() {
        val range = defaults.distanceStyle.fadeRange(LeaderLinePinKind.STATION)
        val boundary = range.fadeStartMeters + 0.90 * (range.maxDistanceMeters - range.fadeStartMeters)
        val opacity = defaults.distanceStyle.evaluate(boundary, LeaderLinePinKind.STATION).opacity
        assertTrue(opacity > defaults.distanceStyle.minimumVisibleOpacity * defaults.hysteresisExitOpacityRatio)
        assertTrue(opacity < defaults.distanceStyle.minimumVisibleOpacity)

        val edge = pin("sta.edge", LeaderLinePinKind.STATION, 200.0, 420.0, boundary, 72.0, 24.0)
        assertTrue("a new pin waits for the entry threshold", layout(listOf(edge)).placed.isEmpty())
        assertEquals(listOf("sta.edge"), layout(listOf(edge), previous = setOf("sta.edge")).placed.map { it.id })

        val pastMax = pin("sta.edge", LeaderLinePinKind.STATION, 200.0, 420.0, range.maxDistanceMeters, 72.0, 24.0)
        val result = layout(listOf(pastMax), previous = setOf("sta.edge"))
        assertTrue(result.placed.isEmpty())
        assertEquals(listOf(culled("sta.edge", LeaderLinePinKind.STATION, LeaderLinePinCullReason.BEYOND_MAX_DISTANCE)), result.culled)
    }

    // Safe area and defensive guards.

    @Test
    fun safeAreaInsets_cullPinsIntrudingIntoHudMargins() {
        val candidates = listOf(
            pin("center", LeaderLinePinKind.STATION, 195.0, 420.0, 500.0, 80.0, 24.0),
            pin("top_hud_overlap", LeaderLinePinKind.STATION, 195.0, 110.0, 500.0, 80.0, 24.0),
            pin("bottom_hud", LeaderLinePinKind.STATION, 195.0, 780.0, 500.0, 80.0, 24.0),
            pin("leading_clip", LeaderLinePinKind.STATION, 30.0, 420.0, 500.0, 80.0, 24.0),
            pin("trailing_clip", LeaderLinePinKind.STATION, 360.0, 420.0, 500.0, 80.0, 24.0),
        )
        val result = layout(candidates)
        assertEquals(listOf("center"), result.placed.map { it.id })
        assertEquals(4, result.culled.size)
        assertTrue(result.culled.all { it.reason == LeaderLinePinCullReason.OUTSIDE_SAFE_VIEWPORT })
    }

    @Test
    fun emptyInput_negativeDistances_nonFiniteGeometry_duplicateIds_andDegenerateViewports() {
        assertEquals(LeaderLinePinLayoutResult.EMPTY, layout(emptyList()))

        val mixed = listOf(
            pin("bad.nan_x", LeaderLinePinKind.STATION, Double.NaN, 400.0, 500.0, 70.0, 24.0),
            pin("bad.inf_y", LeaderLinePinKind.STATION, 200.0, Double.POSITIVE_INFINITY, 500.0, 70.0, 24.0),
            pin("bad.neg_dist", LeaderLinePinKind.STATION, 200.0, 400.0, -5.0, 70.0, 24.0),
            pin("bad.nan_dist", LeaderLinePinKind.STATION, 200.0, 400.0, Double.NaN, 70.0, 24.0),
            pin("bad.zero_w", LeaderLinePinKind.STATION, 200.0, 400.0, 500.0, 0.0, 24.0),
            pin("bad.neg_h", LeaderLinePinKind.STATION, 200.0, 400.0, 500.0, 70.0, -10.0),
            pin("bad.inf_prio", LeaderLinePinKind.STATION, 200.0, 400.0, 500.0, 70.0, 24.0, priority = Double.POSITIVE_INFINITY),
            pin("ok.pin", LeaderLinePinKind.MAJOR_HUB, 200.0, 420.0, 450.0, 80.0, 24.0),
            pin("ok.pin", LeaderLinePinKind.STATION, 260.0, 420.0, 600.0, 70.0, 24.0),
        )
        val result = layout(mixed)
        assertEquals(listOf("ok.pin"), result.placed.map { it.id })
        assertEquals(LeaderLinePinKind.MAJOR_HUB, result.placed.first().kind)
        assertEquals(
            setOf("bad.nan_x", "bad.inf_y", "bad.neg_dist", "bad.nan_dist", "bad.zero_w", "bad.neg_h", "bad.inf_prio"),
            result.culled.filter { it.reason == LeaderLinePinCullReason.INVALID_GEOMETRY }.map { it.id }.toSet(),
        )
        assertEquals(
            listOf(culled("ok.pin", LeaderLinePinKind.STATION, LeaderLinePinCullReason.DUPLICATE_ID)),
            result.culled.filter { it.reason == LeaderLinePinCullReason.DUPLICATE_ID },
        )
        // Invalid candidates come last, sorted by id.
        assertEquals(
            listOf("bad.inf_prio", "bad.inf_y", "bad.nan_dist", "bad.nan_x", "bad.neg_dist", "bad.neg_h", "bad.zero_w"),
            result.culled.filter { it.reason == LeaderLinePinCullReason.INVALID_GEOMETRY }.map { it.id },
        )

        val style = LeaderLineDistanceStyle()
        for (d in listOf(-0.01, Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)) {
            assertEquals(LeaderLinePinAppearance.CULLED, style.evaluate(d, LeaderLinePinKind.MAJOR_HUB))
        }

        val valid = listOf(pin("ok", LeaderLinePinKind.MAJOR_HUB, 100.0, 100.0, 400.0, 60.0, 24.0))
        assertTrue(layout(valid, viewport = LeaderPinSize(0.0, 844.0), insets = LeaderPinInsets()).placed.isEmpty())
        assertTrue(layout(valid, viewport = LeaderPinSize(Double.NaN, 844.0), insets = LeaderPinInsets()).placed.isEmpty())
        assertTrue(layout(valid, insets = LeaderPinInsets(top = 500.0, left = 20.0, bottom = 500.0, right = 20.0)).placed.isEmpty())
        assertTrue(layout(valid, insets = LeaderPinInsets(top = Double.NaN)).placed.isEmpty())
        assertNull(LeaderLinePinLayout.safeViewportRect(phoneViewport, LeaderPinInsets(top = 500.0, bottom = 500.0)))
    }

    @Test
    fun capacityLimit_andPriorityOrdering() {
        val candidates = listOf(
            pin("line.1", LeaderLinePinKind.LINE_BADGE, 100.0, 300.0, 400.0, 50.0, 22.0),
            pin("sta.1", LeaderLinePinKind.STATION, 200.0, 300.0, 450.0, 70.0, 24.0),
            pin("lmk.1", LeaderLinePinKind.LANDMARK, 300.0, 300.0, 500.0, 76.0, 24.0),
            pin("hub.1", LeaderLinePinKind.MAJOR_HUB, 150.0, 500.0, 600.0, 84.0, 24.0),
            pin("pin.1", LeaderLinePinKind.STATION, 280.0, 500.0, 700.0, 70.0, 24.0, isPinned = true),
        )
        val result = layout(candidates, defaults.copy(maxVisibleCount = 3))
        assertEquals(listOf("pin.1", "hub.1", "lmk.1"), result.placed.map { it.id })
        assertEquals(listOf(0, 1, 2), result.placed.map { it.priorityRank })
        assertEquals(listOf("sta.1", "line.1"), result.culled.map { it.id })
        assertTrue(result.culled.all { it.reason == LeaderLinePinCullReason.CAPACITY_LIMIT })
    }

    // Capsule size estimate and the 3D map's orbit camera.

    @Test
    fun capsuleSizeEstimate_andOrbitCameraProjection() {
        val cjk = LeaderLinePinCandidate.estimateCapsuleSize("台北車站")
        val short = LeaderLinePinCandidate.estimateCapsuleSize("BL")
        assertTrue(cjk.width > short.width)
        assertTrue(short.width >= 44.0)
        assertEquals(24.0, cjk.height, 0.0)
        assertEquals(64.0, cjk.width, 0.0) // 4 × 12 + 16
        assertEquals(LeaderPinSize(44.0, 24.0), LeaderLinePinCandidate.estimateCapsuleSize("", fontSize = Double.NaN, height = -1.0))

        // A phone held upright: 1080 × 2340 px at 2.75 px per dp, looking down at 45°.
        val camera = CameraOrbitalState(
            targetX = 0.0, targetY = 0.0, targetZ = 0.0,
            yawDeg = 0.0, pitchDeg = 45.0, distance = 600.0,
            viewportWidth = 1080, viewportHeight = 2340,
        )
        val density = 2.75
        val (eyeX, eyeY, eyeZ) = LeaderLinePinLayout.orbitEye(camera)
        val anchors = listOf(
            LeaderLinePinWorldAnchor("hub.origin", LeaderLinePinKind.MAJOR_HUB, 0.0, 0.0, 0.0, cjk),
            LeaderLinePinWorldAnchor("sta.east", LeaderLinePinKind.STATION, 80.0, 0.0, 0.0, LeaderLinePinCandidate.estimateCapsuleSize("善導寺")),
            LeaderLinePinWorldAnchor("behind.eye", LeaderLinePinKind.STATION, eyeX, eyeY + 400.0, eyeZ, cjk),
            LeaderLinePinWorldAnchor("bad.nan", LeaderLinePinKind.LANDMARK, Double.NaN, 0.0, 0.0, cjk),
        )
        val projected = LeaderLinePinLayout.projectCandidates(anchors, camera, density)
        assertEquals(listOf("hub.origin", "sta.east"), projected.map { it.id })
        assertEquals(600.0, projected[0].distanceMeters, 1e-6)
        // The target sits in the middle of the screen, in dp.
        assertEquals(1080 / 2 / density, projected[0].anchor.x, 1e-3)
        assertEquals(2340 / 2 / density, projected[0].anchor.y, 1e-3)
        // +x is to the right on screen when the camera looks along -z.
        assertTrue(projected[1].anchor.x > projected[0].anchor.x)
        // The projection is the 3D map's own (the one its station taps use).
        val raw = projectWorldPointToScreen(80.0, 0.0, 0.0, camera)!!
        assertEquals(raw.x / density, projected[1].anchor.x, 1e-6)
        assertEquals(raw.y / density, projected[1].anchor.y, 1e-6)

        val placed = layout(projected)
        assertEquals(2, placed.placed.size)
        assertNoCollisionsOrCrossings(placed.placed, defaults)

        // No viewport or no density projects nothing.
        assertTrue(LeaderLinePinLayout.projectCandidates(anchors, camera.copy(viewportWidth = 0), density).isEmpty())
        assertTrue(LeaderLinePinLayout.projectCandidates(anchors, camera, 0.0).isEmpty())
    }

    @Test
    fun deterministicIdTieBreak_andTopEdgeStaggerCeiling() {
        val tieA = pin("sta.alpha", LeaderLinePinKind.STATION, 200.0, 420.0, 500.0, 80.0, 24.0)
        val tieB = pin("sta.beta", LeaderLinePinKind.STATION, 200.0, 420.0, 500.0, 80.0, 24.0)
        val forward = layout(listOf(tieA, tieB))
        assertEquals(listOf("sta.alpha"), forward.placed.map { it.id })
        assertEquals(forward, layout(listOf(tieB, tieA)))

        val topA = pin("top.a", LeaderLinePinKind.MAJOR_HUB, 160.0, 148.0, 500.0, 80.0, 24.0)
        val topB = pin("top.b", LeaderLinePinKind.STATION, 212.0, 148.0, 520.0, 80.0, 24.0)
        val top = layout(listOf(topA, topB))
        assertEquals(listOf("top.a"), top.placed.map { it.id })
        assertEquals(listOf(culled("top.b", LeaderLinePinKind.STATION, LeaderLinePinCullReason.OVERLAPPED)), top.culled)

        val cap = layout(
            listOf(
                pin("cap.a", LeaderLinePinKind.MAJOR_HUB, 160.0, 420.0, 500.0, 80.0, 24.0),
                pin("cap.b", LeaderLinePinKind.STATION, 212.0, 420.0, 520.0, 80.0, 24.0),
            ),
            defaults.copy(maxLeaderHeight = 40.0),
        )
        assertEquals(listOf("cap.a"), cap.placed.map { it.id })
        assertEquals(listOf(culled("cap.b", LeaderLinePinKind.STATION, LeaderLinePinCullReason.OVERLAPPED)), cap.culled)
    }

    @Test
    fun nearMediumFar_layoutOutputsConsistentStemAndOpacityProgression() {
        val near = pin("pin.near", LeaderLinePinKind.STATION, 100.0, 400.0, 110.0, 68.0, 24.0)
        val medium = pin("pin.med", LeaderLinePinKind.STATION, 200.0, 400.0, 600.0, 68.0, 24.0)
        val far = pin("pin.far", LeaderLinePinKind.STATION, 300.0, 400.0, 1_650.0, 68.0, 24.0)
        val tooFar = pin("pin.out", LeaderLinePinKind.STATION, 200.0, 550.0, 2_300.0, 68.0, 24.0)
        val result = layout(listOf(tooFar, far, medium, near))

        assertEquals(listOf("pin.near", "pin.med", "pin.far"), result.placed.map { it.id })
        assertEquals(LeaderLineDistanceBand.NEAR, result.placed[0].distanceBand)
        assertEquals(LeaderLineDistanceBand.MEDIUM, result.placed[1].distanceBand)
        assertEquals(LeaderLineDistanceBand.FAR, result.placed[2].distanceBand)
        assertTrue(result.placed[0].leaderHeight < result.placed[1].leaderHeight)
        assertEquals(1.0, result.placed[0].opacity, 1e-9)
        assertEquals(1.0, result.placed[1].opacity, 1e-9)
        assertEquals(0.5, result.placed[2].opacity, 1e-9)
        assertEquals(listOf(culled("pin.out", LeaderLinePinKind.STATION, LeaderLinePinCullReason.BEYOND_MAX_DISTANCE)), result.culled)
        assertNoCollisionsOrCrossings(result.placed, defaults)
    }

    // Which stations are interchanges, and the room the HUD takes.

    @Test
    fun stationClasses_hubByTrackPiecesOrSameNameTwin_depotsLeftOut() {
        val stations = listOf(
            StationPlace("Junction", 121.0, 25.0, isDepot = false, sceneX = 0f, sceneZ = 0f, index = 0),
            StationPlace("Halt", 121.1, 25.0, isDepot = false, sceneX = 2_000f, sceneZ = 0f, index = 1),
            StationPlace("Twin", 121.2, 25.0, isDepot = false, sceneX = 5_000f, sceneZ = 0f, index = 2),
            StationPlace("Twin", 121.2, 25.0, isDepot = false, sceneX = 5_200f, sceneZ = 100f, index = 3),
            StationPlace("Yard", 121.3, 25.0, isDepot = true, sceneX = 0f, sceneZ = 50f, index = 4),
            StationPlace("Lost", 121.4, 25.0, isDepot = false, sceneX = Float.NaN, sceneZ = 0f, index = 5),
        )
        val pieces = listOf(
            doubleArrayOf(-1_000.0, 0.0, 0.0, 0.0), // ends at the junction
            doubleArrayOf(0.0, 0.0, 2_000.0, 0.0), // the junction to the halt (2 km straight, no vertex between)
            doubleArrayOf(0.0, -900.0, 0.0, 30.0, 0.0, 900.0), // a cross line through the junction
            doubleArrayOf(2_000.0, 0.0, 3_000.0, 0.0),
        )
        val classes = classifyStationPins(stations, pieces)
        assertEquals(LeaderLinePinKind.MAJOR_HUB, classes[0]!!.kind)
        assertEquals(3, classes[0]!!.connectedPieces)
        assertEquals(LeaderLinePinKind.STATION, classes[1]!!.kind)
        assertEquals(2, classes[1]!!.connectedPieces)
        assertEquals(LeaderLinePinKind.MAJOR_HUB, classes[2]!!.kind)
        assertEquals(LeaderLinePinKind.MAJOR_HUB, classes[3]!!.kind)
        assertNull(classes[4])
        assertNull(classes[5])

        assertEquals("station.42", stationPinId(42))
        assertEquals(42, stationIndexOfPinId(stationPinId(42)))
        assertNull(stationIndexOfPinId("lmk.42"))
    }

    @Test
    fun hudInsets_keepPinsClearOfTopHudCreditDockRailAndPanels() {
        // Narrow portrait, one top row: the credit under the 64 dp top HUD, the pins under the credit.
        val credit = resolveOsmAttributionPlacement(HudLayoutMode.NARROW_BOTTOM_SHEET, NarrowTopHudLayout.SINGLE_ROW, false, 600f, 1f)
        assertEquals(OsmAttributionPlacement(12f, 64f), credit)
        val narrow = resolveLeaderPinSafeInsets(
            HudLayoutMode.NARROW_BOTTOM_SHEET, NarrowTopHudLayout.SINGLE_ROW, HudPanel.NONE,
            hudHidden = false, isFollowingTrain = false, maxWidthDp = 600f, fontScale = 1f,
            sidePanelWidthDp = 600f, narrowDrawerMaxHeightDp = 300f, isRtl = false,
        )
        assertEquals(64.0 + OSM_ATTRIBUTION_HEIGHT_DP + 6.0, narrow.top, 1e-6)
        assertEquals(84.0, narrow.bottom, 1e-6)
        // An open drawer and the followed train's card push the bottom up.
        val narrowOpen = resolveLeaderPinSafeInsets(
            HudLayoutMode.NARROW_BOTTOM_SHEET, NarrowTopHudLayout.SINGLE_ROW, HudPanel.STATIONS,
            hudHidden = false, isFollowingTrain = true, maxWidthDp = 600f, fontScale = 1f,
            sidePanelWidthDp = 600f, narrowDrawerMaxHeightDp = 300f, isRtl = false,
        )
        assertEquals(84.0 + 300.0 + 8.0 + 120.0, narrowOpen.bottom, 1e-6)

        // Phone landscape: the rail and its panel on the trailing side, which RTL puts on the left.
        val rail = resolveLeaderPinSafeInsets(
            HudLayoutMode.PHONE_LANDSCAPE_RAIL, NarrowTopHudLayout.SINGLE_ROW, HudPanel.LINES,
            hudHidden = false, isFollowingTrain = false, maxWidthDp = 800f, fontScale = 1f,
            sidePanelWidthDp = 300f, narrowDrawerMaxHeightDp = 0f, isRtl = false,
        )
        assertEquals(76.0 + 300.0 + 12.0, rail.right, 1e-6)
        assertEquals(12.0, rail.left, 1e-6)
        val railRtl = rail.copy(left = rail.right, right = rail.left)
        assertEquals(
            railRtl,
            resolveLeaderPinSafeInsets(
                HudLayoutMode.PHONE_LANDSCAPE_RAIL, NarrowTopHudLayout.SINGLE_ROW, HudPanel.LINES,
                hudHidden = false, isFollowingTrain = false, maxWidthDp = 800f, fontScale = 1f,
                sidePanelWidthDp = 300f, narrowDrawerMaxHeightDp = 0f, isRtl = true,
            ),
        )

        // A wide tablet keeps its 66 dp top row; a narrower one two rows.
        assertEquals(66f, topHudReserveDp(HudLayoutMode.TABLET_FOLDABLE_DOCK, NarrowTopHudLayout.SINGLE_ROW, 1_000f, 1f))
        assertEquals(108f, topHudReserveDp(HudLayoutMode.TABLET_FOLDABLE_DOCK, NarrowTopHudLayout.SINGLE_ROW, 800f, 1f))
        // With the HUD hidden the credit moves to the corner itself.
        assertEquals(
            OsmAttributionPlacement(14f, 12f),
            resolveOsmAttributionPlacement(HudLayoutMode.TABLET_FOLDABLE_DOCK, NarrowTopHudLayout.SINGLE_ROW, true, 1_000f, 1f),
        )
        // Every inset leaves the phone a drawable rectangle.
        assertNotNull(LeaderLinePinLayout.safeViewportRect(phoneViewport, narrow))
    }

    private fun assertNoCollisionsOrCrossings(placed: List<PlacedLeaderLinePin>, config: LeaderLinePinLayoutConfig) {
        for (i in placed.indices) {
            val a = placed[i]
            assertEquals(a.anchor.x, a.leaderTop.x, 1e-9)
            assertEquals(a.leaderHeight, a.anchor.y - a.leaderTop.y, 1e-9)
            assertEquals(a.leaderTop.y, a.capsuleFrame.y + a.capsuleFrame.height, 1e-9)
            for (j in i + 1 until placed.size) {
                val b = placed[j]
                assertFalse(
                    "capsules ${a.id} and ${b.id} overlap",
                    LeaderLinePinLayout.capsulesOverlap(a.capsuleFrame, b.capsuleFrame, config.horizontalGutter, config.verticalGutter),
                )
                if (config.avoidLeaderLineCrossings) {
                    assertFalse(
                        "stem of ${a.id} crosses ${b.id}",
                        LeaderLinePinLayout.leaderLineCrossesCapsule(a.anchor.x, a.leaderTop.y, a.anchor.y, b.capsuleFrame, config.leaderLineClearance),
                    )
                    assertFalse(
                        "stem of ${b.id} crosses ${a.id}",
                        LeaderLinePinLayout.leaderLineCrossesCapsule(b.anchor.x, b.leaderTop.y, b.anchor.y, a.capsuleFrame, config.leaderLineClearance),
                    )
                }
            }
        }
    }

    private fun assertInside(frame: LeaderPinFrame, bounds: LeaderPinFrame) {
        assertTrue(frame.x >= bounds.x - 1e-9)
        assertTrue(frame.y >= bounds.y - 1e-9)
        assertTrue(frame.x + frame.width <= bounds.x + bounds.width + 1e-9)
        assertTrue(frame.y + frame.height <= bounds.y + bounds.height + 1e-9)
    }
}
