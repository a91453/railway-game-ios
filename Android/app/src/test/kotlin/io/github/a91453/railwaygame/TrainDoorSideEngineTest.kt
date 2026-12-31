package io.github.a91453.railwaygame

import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

/**
 * Decision 2495: Android 1:1 verification and cross-platform parity suite for
 * [TrainDoorSideEngine], matching Swift's `TrainDoorSideEngine.swift` (extracted from decision
 * 1325's `Map3DTrainDoors.sides`).
 *
 * Covers:
 * 1. Raw and stripped SHA-256 source lock + constant parity against `TrainDoorSideEngine.swift`.
 * 2. Spanish-solution dual platforms, multi-storey stacked platform exclusion, and all boundary
 *    & defensive guards (empty guides, lateral bounds, horizontal distance, crossing angles,
 *    degenerate segments, malformed transforms, non-finite inputs).
 * 3. Android Filament 3D coordinate-system audit proving `-col2` (`(-t[8], -t[9], -t[10])`) from
 *    [writeCarPoseTransform] and [UnboughtRealTrainsBridge.buildFilamentCarMatrix] matches Swift's
 *    Metal `col1` (`(t[4], t[5], t[6])`) across headings, grades, 180° flips, and curved cant.
 * 4. Bit-for-bit parity on the exact same 18 named golden cases and 64-case SplitMix64 fixed-seed
 *    sweep run in Swift's `Map3DTrainDoorsTests.testCrossPlatformFixedSeedGoldenTableAndSweep`.
 * 5. Pure-Kotlin isolation (zero `android.*`/`androidx.*` imports, zero `!!`) and live delegation
 *    check against `Map3DTrainDoors`.
 */
class TrainDoorSideEngineTest {
    private fun swiftPresentation(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText()

    private fun sha256(text: String): String = MessageDigest.getInstance("SHA-256")
        .digest(text.encodeToByteArray())
        .joinToString("") { "%02x".format(it) }

    private fun stripCommentsAndWhitespace(source: String): String =
        source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    /** Change `TrainDoorSideEngine.swift` first, port here, then update these two SHA-256 digests. */
    @Test
    fun swiftSourceLockAndConstantsMatchTrainDoorSideEngine() {
        val source = swiftPresentation("TrainDoorSideEngine.swift")
        assertEquals(
            "TrainDoorSideEngine.swift raw SHA-256 drifted: port Swift changes to TrainDoorSideEngine.kt first",
            "c58d7a5d46cd9f8bc2f55fa93df267f28007a67144514c89d833fe6d7eeba29d",
            sha256(source),
        )
        assertEquals(
            "TrainDoorSideEngine.swift stripped SHA-256 drifted: port Swift changes to TrainDoorSideEngine.kt first",
            "6206c1c4dfae51c4cdf57c159ffb0b86112ef15428971ba7db09775b4461acfa",
            sha256(stripCommentsAndWhitespace(source)),
        )
        for ((swiftName, value) in listOf(
            "maxHorizontalDistanceMetres" to TrainDoorSideEngine.MAX_HORIZONTAL_DISTANCE_METRES,
            "maxVerticalDifferenceMetres" to TrainDoorSideEngine.MAX_VERTICAL_DIFFERENCE_METRES,
            "minAcrossDotLeft" to TrainDoorSideEngine.MIN_ACROSS_DOT_LEFT,
            "minLateralMetres" to TrainDoorSideEngine.MIN_LATERAL_METRES,
            "maxLateralMetres" to TrainDoorSideEngine.MAX_LATERAL_METRES,
        )) {
            assertTrue(
                "Missing or mismatched Swift constant $swiftName = $value",
                source.contains("public static let $swiftName: Float = $value"),
            )
        }
    }

    private fun swiftCarTransform(left: ScenePoint3D, origin: ScenePoint3D = ScenePoint3D.ZERO): FloatArray =
        floatArrayOf(
            1f, 0f, 0f, 0f,
            left.x, left.y, left.z, 0f,
            0f, 1f, 0f, 0f,
            origin.x, origin.y, origin.z, 1f,
        )

    private fun filamentCarTransform(left: ScenePoint3D, origin: ScenePoint3D = ScenePoint3D.ZERO): FloatArray =
        floatArrayOf(
            1f, 0f, 0f, 0f,
            0f, 1f, 0f, 0f,
            -left.x, -left.y, -left.z, 0f,
            origin.x, origin.y, origin.z, 1f,
        )

    @Test
    fun spanishDualPlatformsAndStackedStoreysExclusion() {
        val eastLeft = TrainDoorSideEngine.leftVectorFromEndpoints(
            back = ScenePoint3D(-10f, 0f, 0f),
            front = ScenePoint3D(10f, 0f, 0f),
        )
        val westLeft = TrainDoorSideEngine.leftVectorFromEndpoints(
            back = ScenePoint3D(10f, 0f, 0f),
            front = ScenePoint3D(-10f, 0f, 0f),
        )
        val eastTransform = swiftCarTransform(eastLeft)
        val westTransform = swiftCarTransform(westLeft)

        // Same-level, same-direction Spanish-solution dual guides.
        val sameDirDual = listOf(
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 0f, 0f), ScenePoint3D(120f, 0f, 0f)), -2.0f),
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 0f, 0f), ScenePoint3D(120f, 0f, 0f)), 2.0f),
        )
        assertEquals(TrainDoorSides.BOTH, TrainDoorSideEngine.sides(ScenePoint3D.ZERO, eastTransform, sameDirDual))
        assertEquals(TrainDoorSides.BOTH, TrainDoorSideEngine.sides(ScenePoint3D.ZERO, westTransform, sameDirDual))

        // Opposite-direction polylines representing the two faces of a Spanish station.
        val oppositeDirDual = listOf(
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 0f, 0f), ScenePoint3D(120f, 0f, 0f)), -2.0f),
            PlatformGuideGeometry(listOf(ScenePoint3D(120f, 0f, 0f), ScenePoint3D(-120f, 0f, 0f)), -2.0f),
        )
        assertEquals(TrainDoorSides.BOTH, TrainDoorSideEngine.sides(ScenePoint3D.ZERO, eastTransform, oppositeDirDual))
        assertEquals(TrainDoorSides.BOTH, TrainDoorSideEngine.sides(ScenePoint3D.ZERO, westTransform, oppositeDirDual))

        // Stacked storeys (Δy = ±5.0 m and exact ±1.5 m boundary) must be excluded.
        val stackedOnly = listOf(
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 5.0f, 0f), ScenePoint3D(120f, 5.0f, 0f)), -2.0f),
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, -5.0f, 0f), ScenePoint3D(120f, -5.0f, 0f)), 2.0f),
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 1.5f, 0f), ScenePoint3D(120f, 1.5f, 0f)), -2.0f),
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, -1.5f, 0f), ScenePoint3D(120f, -1.5f, 0f)), 2.0f),
        )
        assertEquals(TrainDoorSides.NONE, TrainDoorSideEngine.sides(ScenePoint3D.ZERO, eastTransform, stackedOnly))

        // Stacked upper/lower platforms alongside one same-level platform open only the same-level side.
        val mixedStoreys = listOf(
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 5.0f, 0f), ScenePoint3D(120f, 5.0f, 0f)), 2.0f),
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, -5.0f, 0f), ScenePoint3D(120f, -5.0f, 0f)), 2.0f),
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 0.75f, 0f), ScenePoint3D(120f, 0.75f, 0f)), -2.0f),
        )
        assertEquals(TrainDoorSides.LEFT, TrainDoorSideEngine.sides(ScenePoint3D.ZERO, eastTransform, mixedStoreys))

        // Vertical difference strictly below 1.5 m (Δy = ±1.49 m) is accepted.
        val insideVertical = listOf(
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 1.49f, 0f), ScenePoint3D(120f, 1.49f, 0f)), -2.0f),
            PlatformGuideGeometry(listOf(ScenePoint3D(-120f, -1.49f, 0f), ScenePoint3D(120f, -1.49f, 0f)), 2.0f),
        )
        assertEquals(TrainDoorSides.BOTH, TrainDoorSideEngine.sides(ScenePoint3D.ZERO, eastTransform, insideVertical))
    }

    @Test
    fun boundaryConditionsAndDefensiveGuards() {
        val eastLeft = ScenePoint3D(0f, 0f, -1f)
        val lineEW = listOf(ScenePoint3D(-100f, 0f, 0f), ScenePoint3D(100f, 0f, 0f))

        fun eval(
            guides: List<PlatformGuideGeometry>,
            base: ScenePoint3D = ScenePoint3D.ZERO,
            left: ScenePoint3D = eastLeft,
        ): TrainDoorSides = TrainDoorSideEngine.sides(base = base, left = left, guides = guides)

        // Empty guides.
        assertEquals(TrainDoorSides.NONE, eval(emptyList()))
        assertEquals(TrainDoorSides.NONE, TrainDoorSideEngine.sides(ScenePoint3D.ZERO, swiftCarTransform(eastLeft), emptyList()))

        // Lateral distance bounds: strictly 0.3 < |lateral| < 8.0.
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(lineEW, 0.0f))))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(lineEW, 0.3f))))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(lineEW, -0.3f))))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(lineEW, 8.0f))))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(lineEW, -8.0f))))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(lineEW, 12.0f))))
        assertEquals(TrainDoorSides.LEFT, eval(listOf(PlatformGuideGeometry(lineEW, -0.31f))))
        assertEquals(TrainDoorSides.RIGHT, eval(listOf(PlatformGuideGeometry(lineEW, 0.31f))))
        assertEquals(TrainDoorSides.LEFT, eval(listOf(PlatformGuideGeometry(lineEW, -7.99f))))
        assertEquals(TrainDoorSides.RIGHT, eval(listOf(PlatformGuideGeometry(lineEW, 7.99f))))

        // Horizontal distance to guide centreline: strictly < 2.5 m.
        assertEquals(
            TrainDoorSides.NONE,
            eval(listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-100f, 0f, 2.5f), ScenePoint3D(100f, 0f, 2.5f)), 2.0f))),
        )
        assertEquals(
            TrainDoorSides.NONE,
            eval(listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-100f, 0f, -2.5f), ScenePoint3D(100f, 0f, -2.5f)), -2.0f))),
        )
        assertEquals(
            TrainDoorSides.LEFT,
            eval(listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-100f, 0f, -2.49f), ScenePoint3D(100f, 0f, -2.49f)), -2.0f))),
        )

        // Crossing angle alignment: strictly abs(across · left) > 0.8.
        val perpNS = listOf(ScenePoint3D(0f, 0f, -100f), ScenePoint3D(0f, 0f, 100f))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(perpNS, -2.0f))))
        val diag45 = listOf(ScenePoint3D(-100f, 0f, -100f), ScenePoint3D(100f, 0f, 100f))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(diag45, -2.0f))))
        // Exact 3-4-5 skew gives |across · left| = 4/5 = 0.8 (not strictly > 0.8).
        val exact08 = listOf(ScenePoint3D(-40f, 0f, -30f), ScenePoint3D(40f, 0f, 30f))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(exact08, -2.0f))))
        // Gentler skew (~26.57°, cos = 2/sqrt(5) ≈ 0.8944 > 0.8) is accepted.
        val gentleSkew = listOf(ScenePoint3D(-100f, 0f, -50f), ScenePoint3D(100f, 0f, 50f))
        assertEquals(TrainDoorSides.LEFT, eval(listOf(PlatformGuideGeometry(gentleSkew, -2.0f))))

        // Degenerate polylines and zero-length / vertical-only segments.
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(emptyList(), -2.0f))))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(listOf(ScenePoint3D.ZERO), -2.0f))))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(listOf(ScenePoint3D.ZERO, ScenePoint3D.ZERO), -2.0f))))
        assertEquals(
            TrainDoorSides.NONE,
            eval(listOf(PlatformGuideGeometry(listOf(ScenePoint3D(0f, 0f, 0f), ScenePoint3D(0f, 10f, 0f)), -2.0f))),
        )
        assertEquals(
            TrainDoorSides.LEFT,
            eval(listOf(PlatformGuideGeometry(listOf(ScenePoint3D.ZERO, ScenePoint3D.ZERO, ScenePoint3D(100f, 0f, 0f)), -2.0f))),
        )

        // Malformed transforms and zero/non-finite vectors must never throw.
        val validGuide = listOf(PlatformGuideGeometry(lineEW, -2.0f))
        assertNull(TrainDoorSideEngine.leftVectorFromSwiftTransform(FloatArray(0)))
        assertNull(TrainDoorSideEngine.leftVectorFromSwiftTransform(FloatArray(6)))
        assertNull(TrainDoorSideEngine.leftVectorFromFilamentTransform(FloatArray(10)))
        assertEquals(TrainDoorSides.NONE, TrainDoorSideEngine.sides(ScenePoint3D.ZERO, FloatArray(6), validGuide))
        assertEquals(TrainDoorSides.NONE, TrainDoorSideEngine.sidesFromFilamentTransform(ScenePoint3D.ZERO, FloatArray(10), validGuide))
        assertEquals(TrainDoorSides.NONE, eval(validGuide, left = ScenePoint3D.ZERO))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(lineEW, Float.NaN))))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(lineEW, Float.POSITIVE_INFINITY))))
        assertEquals(TrainDoorSides.NONE, eval(validGuide, base = ScenePoint3D(Float.NaN, 0f, 0f)))
        assertEquals(TrainDoorSides.NONE, eval(validGuide, left = ScenePoint3D(0f, 0f, Float.POSITIVE_INFINITY)))
        // Huge segment coordinates whose horizontal squared length overflows Float32 are safely skipped.
        val hugeLine = listOf(ScenePoint3D(-1e38f, 0f, 0f), ScenePoint3D(1e38f, 0f, 0f))
        assertEquals(TrainDoorSides.NONE, eval(listOf(PlatformGuideGeometry(hugeLine, -2.0f))))
        // Non-finite vertex on one segment does not prevent a later valid segment on the same guide.
        val mixedNaN = listOf(ScenePoint3D(Float.NaN, 0f, 0f), ScenePoint3D(-100f, 0f, 0f), ScenePoint3D(100f, 0f, 0f))
        assertEquals(TrainDoorSides.LEFT, eval(listOf(PlatformGuideGeometry(mixedNaN, -2.0f))))
    }

    /**
     * Audits Android's Filament car transform matrices ([writeCarPoseTransform] and
     * [UnboughtRealTrainsBridge.buildFilamentCarMatrix]) against Swift's `Map3DTrains.instance`
     * left-vector convention across headings, grades, 180° flips, and curved-track cant.
     */
    @Test
    fun androidFilamentCoordinateSystemMatchesSwiftLeftVectorIncludingFlipAndCant() {
        val headings = listOf(
            Pair(10f, 0f),
            Pair(-10f, 0f),
            Pair(0f, 10f),
            Pair(0f, -10f),
            Pair(6f, 8f),
            Pair(-5f, 12f),
            Pair(8f, -6f),
            Pair(-12f, -5f),
        )
        val grades = listOf(0f, 0.3f, -0.3f)
        val cantFlags = listOf(
            0, // level track
            (1 shl CarPose3DV1.CANT_SPAN_SHIFT) or ((105 * 4) shl CarPose3DV1.CANT_SHIFT), // +105 mm TRA left cant
            (2 shl CarPose3DV1.CANT_SPAN_SHIFT) or (((-150 * 4) and 0x7FF) shl CarPose3DV1.CANT_SHIFT), // -150 mm metro right cant
        )

        val matrix = FloatArray(16)
        for ((dx, dz) in headings) {
            for (dy in grades) {
                for (cantFlag in cantFlags) {
                    for (flipped in listOf(false, true)) {
                        val pose = CarPose3DV1(
                            trainId = 1,
                            carIndex = 0,
                            carRoleRaw = CarRole.CAB_FRONT.rawValue,
                            tunnelVisibilityRaw = TunnelVisibility.VISIBLE.rawValue,
                            modelClass = 1,
                            flags = cantFlag or (if (flipped) CarPose3DV1.FLAG_MODEL_FLIPPED else 0),
                            frontX = dx,
                            frontY = dy,
                            frontZ = dz,
                            backX = -dx,
                            backY = -dy,
                            backZ = -dz,
                        )
                        writeCarPoseTransform(pose, flipped, matrix)
                        val androidLeft = TrainDoorSideEngine.leftVectorFromFilamentTransform(matrix)
                        assertNotNull(androidLeft)

                        // Compute Swift's exact `Map3DTrains.instance` column 1 (`left`) for the same pose.
                        val swiftBack = if (flipped) ScenePoint3D(dx, dy, dz) else ScenePoint3D(-dx, -dy, -dz)
                        val swiftFront = if (flipped) ScenePoint3D(-dx, -dy, -dz) else ScenePoint3D(dx, dy, dz)
                        val swiftForward = (swiftFront - swiftBack).normalized ?: ScenePoint3D(0f, 0f, -1f)
                        var swiftLeft = ScenePoint3D(swiftForward.z, 0f, -swiftForward.x).normalized ?: ScenePoint3D(-1f, 0f, 0f)
                        val swiftUp = swiftForward.cross(swiftLeft)
                        val lean = pose.lean
                        if (lean != null) {
                            val cosine = lean.up.height.toFloat()
                            val sine = (if (flipped) lean.up.lateral else -lean.up.lateral).toFloat()
                            swiftLeft = swiftLeft * cosine - swiftUp * sine
                        }

                        assertEquals(swiftLeft.x, androidLeft?.x ?: Float.NaN, 1e-5f)
                        assertEquals(swiftLeft.y, androidLeft?.y ?: Float.NaN, 1e-5f)
                        assertEquals(swiftLeft.z, androidLeft?.z ?: Float.NaN, 1e-5f)

                        // Verify door-side resolution agrees 100% between Filament matrix and Swift left vector.
                        val base = ScenePoint3D(pose.centerX, pose.centerY, pose.centerZ)
                        val line = listOf(ScenePoint3D(-dx * 6f, -dy * 6f, -dz * 6f), ScenePoint3D(dx * 6f, dy * 6f, dz * 6f))
                        val leftGuide = listOf(PlatformGuideGeometry(line, -2.0f))
                        val rightGuide = listOf(PlatformGuideGeometry(line, 2.0f))
                        val spanishGuides = leftGuide + rightGuide

                        val expectedLeft = if (flipped) TrainDoorSides.RIGHT else TrainDoorSides.LEFT
                        val expectedRight = if (flipped) TrainDoorSides.LEFT else TrainDoorSides.RIGHT

                        assertEquals(expectedLeft, TrainDoorSideEngine.sidesFromFilamentTransform(base, matrix, leftGuide))
                        assertEquals(expectedRight, TrainDoorSideEngine.sidesFromFilamentTransform(base, matrix, rightGuide))
                        assertEquals(TrainDoorSides.BOTH, TrainDoorSideEngine.sidesFromFilamentTransform(base, matrix, spanishGuides))
                        assertEquals(
                            TrainDoorSideEngine.sides(base, swiftLeft, leftGuide),
                            TrainDoorSideEngine.sidesFromFilamentTransform(base, matrix, leftGuide),
                        )

                        // Also check UnboughtRealTrainsBridge.buildFilamentCarMatrix on level/graded track.
                        if (cantFlag == 0) {
                            val unboughtMatrix = UnboughtRealTrainsBridge.buildFilamentCarMatrix(
                                frontX = dx,
                                frontY = dy,
                                frontZ = dz,
                                backX = -dx,
                                backY = -dy,
                                backZ = -dz,
                                flipped = flipped,
                            )
                            assertNotNull(unboughtMatrix)
                            assertEquals(
                                expectedLeft,
                                TrainDoorSideEngine.sidesFromFilamentTransform(base, unboughtMatrix ?: FloatArray(0), leftGuide),
                            )
                            assertEquals(
                                expectedRight,
                                TrainDoorSideEngine.sidesFromFilamentTransform(base, unboughtMatrix ?: FloatArray(0), rightGuide),
                            )
                            // Guard proof: passing a Filament matrix directly into Swift's col1 reader
                            // reads UP instead of LEFT and wrongly produces NONE (proving why -col2 is essential).
                            assertEquals(
                                TrainDoorSides.NONE,
                                TrainDoorSideEngine.sides(base, unboughtMatrix ?: FloatArray(0), leftGuide),
                            )
                        }
                    }
                }
            }
        }
    }

    /**
     * Exact same 18 named golden cases and 64-case SplitMix64 fixed-seed sweep as Swift's
     * `Map3DTrainDoorsTests.testCrossPlatformFixedSeedGoldenTableAndSweep`.
     */
    @Test
    fun crossPlatformFixedSeedGoldenTableAndSweepMatchesSwiftBitForBit() {
        data class GoldenCase(
            val id: String,
            val base: ScenePoint3D,
            val left: ScenePoint3D,
            val guides: List<PlatformGuideGeometry>,
            val expected: TrainDoorSides,
        )

        val leftEast = TrainDoorSideEngine.leftVectorFromEndpoints(ScenePoint3D(-10f, 0f, 0f), ScenePoint3D(10f, 0f, 0f))
        val leftWest = TrainDoorSideEngine.leftVectorFromEndpoints(ScenePoint3D(10f, 0f, 0f), ScenePoint3D(-10f, 0f, 0f))
        val leftSouth = TrainDoorSideEngine.leftVectorFromEndpoints(ScenePoint3D(0f, 0f, -10f), ScenePoint3D(0f, 0f, 10f))
        val leftDiag345 = TrainDoorSideEngine.leftVectorFromEndpoints(ScenePoint3D(0f, 0f, 0f), ScenePoint3D(30f, 0f, 40f))
        val leftDiag51213 = TrainDoorSideEngine.leftVectorFromEndpoints(ScenePoint3D(0f, 0f, 0f), ScenePoint3D(-50f, 0f, 120f))
        val leftCanted8Deg = ScenePoint3D(0f, 0.1391731f, -0.99026805f)

        val cases = listOf(
            GoldenCase(
                id = "01_east_left_platform",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftEast,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 0f, 0f), ScenePoint3D(120f, 0f, 0f)), -2.0f)),
                expected = TrainDoorSides.LEFT,
            ),
            GoldenCase(
                id = "02_east_right_platform",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftEast,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 0f, 0f), ScenePoint3D(120f, 0f, 0f)), 2.0f)),
                expected = TrainDoorSides.RIGHT,
            ),
            GoldenCase(
                id = "03_west_reversed_north_platform_is_right",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftWest,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 0f, 0f), ScenePoint3D(120f, 0f, 0f)), -2.0f)),
                expected = TrainDoorSides.RIGHT,
            ),
            GoldenCase(
                id = "04_west_reversed_south_platform_is_left",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftWest,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 0f, 0f), ScenePoint3D(120f, 0f, 0f)), 2.0f)),
                expected = TrainDoorSides.LEFT,
            ),
            GoldenCase(
                id = "05_spanish_dual_same_level_same_dir",
                base = ScenePoint3D(12f, 0f, 0f),
                left = leftEast,
                guides = listOf(
                    PlatformGuideGeometry(listOf(ScenePoint3D(-100f, 0f, 0f), ScenePoint3D(100f, 0f, 0f)), -1.8f),
                    PlatformGuideGeometry(listOf(ScenePoint3D(-100f, 0f, 0f), ScenePoint3D(100f, 0f, 0f)), 1.8f),
                ),
                expected = TrainDoorSides.BOTH,
            ),
            GoldenCase(
                id = "06_spanish_dual_opposite_guide_dirs",
                base = ScenePoint3D(-20f, 0f, 0f),
                left = leftEast,
                guides = listOf(
                    PlatformGuideGeometry(listOf(ScenePoint3D(-100f, 0f, 0f), ScenePoint3D(100f, 0f, 0f)), -2.0f),
                    PlatformGuideGeometry(listOf(ScenePoint3D(100f, 0f, 0f), ScenePoint3D(-100f, 0f, 0f)), -2.0f),
                ),
                expected = TrainDoorSides.BOTH,
            ),
            GoldenCase(
                id = "07_stacked_upper_storey_excluded",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftEast,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 5.0f, 0f), ScenePoint3D(120f, 5.0f, 0f)), -2.0f)),
                expected = TrainDoorSides.NONE,
            ),
            GoldenCase(
                id = "08_stacked_mixed_only_same_level_opens",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftEast,
                guides = listOf(
                    PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 5.0f, 0f), ScenePoint3D(120f, 5.0f, 0f)), 2.0f),
                    PlatformGuideGeometry(listOf(ScenePoint3D(-120f, -5.0f, 0f), ScenePoint3D(120f, -5.0f, 0f)), 2.0f),
                    PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 0.75f, 0f), ScenePoint3D(120f, 0.75f, 0f)), -2.0f),
                ),
                expected = TrainDoorSides.LEFT,
            ),
            GoldenCase(
                id = "09_parallel_adjacent_track_rejected",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftEast,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-120f, 0f, 3.8f), ScenePoint3D(120f, 0f, 3.8f)), -2.0f)),
                expected = TrainDoorSides.NONE,
            ),
            GoldenCase(
                id = "10_southbound_east_platform_is_left",
                base = ScenePoint3D(0f, 4.0f, 15f),
                left = leftSouth,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(0f, 4.0f, -80f), ScenePoint3D(0f, 4.0f, 80f)), -2.1f)),
                expected = TrainDoorSides.LEFT,
            ),
            GoldenCase(
                id = "11_diagonal_3_4_5_right_island",
                base = ScenePoint3D(30f, 8.5f, 40f),
                left = leftDiag345,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(0f, 8.5f, 0f), ScenePoint3D(60f, 8.5f, 80f)), 1.9f)),
                expected = TrainDoorSides.RIGHT,
            ),
            GoldenCase(
                id = "12_diagonal_5_12_13_spanish_polyline",
                base = ScenePoint3D(-25f, 12.0f, 60f),
                left = leftDiag51213,
                guides = listOf(
                    PlatformGuideGeometry(
                        listOf(ScenePoint3D(0f, 12.0f, 0f), ScenePoint3D(-25f, 12.0f, 60f), ScenePoint3D(-55f, 12.0f, 120f)),
                        -1.65f,
                    ),
                    PlatformGuideGeometry(
                        listOf(ScenePoint3D(0f, 12.0f, 0f), ScenePoint3D(-25f, 12.0f, 60f), ScenePoint3D(-55f, 12.0f, 120f)),
                        1.65f,
                    ),
                ),
                expected = TrainDoorSides.BOTH,
            ),
            GoldenCase(
                id = "13_crossing_45deg_rejected",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftEast,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-100f, 0f, -100f), ScenePoint3D(100f, 0f, 100f)), -2.0f)),
                expected = TrainDoorSides.NONE,
            ),
            GoldenCase(
                id = "14_crossing_90deg_rejected",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftEast,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(0f, 0f, -100f), ScenePoint3D(0f, 0f, 100f)), 2.0f)),
                expected = TrainDoorSides.NONE,
            ),
            GoldenCase(
                id = "15_slight_skew_26deg_accepted",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftEast,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-100f, 0f, -50f), ScenePoint3D(100f, 0f, 50f)), -2.2f)),
                expected = TrainDoorSides.LEFT,
            ),
            GoldenCase(
                id = "16_lateral_bounds_0_3_and_8_0_rejected",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftEast,
                guides = listOf(
                    PlatformGuideGeometry(listOf(ScenePoint3D(-100f, 0f, 0f), ScenePoint3D(100f, 0f, 0f)), -0.3f),
                    PlatformGuideGeometry(listOf(ScenePoint3D(-100f, 0f, 0f), ScenePoint3D(100f, 0f, 0f)), 8.0f),
                ),
                expected = TrainDoorSides.NONE,
            ),
            GoldenCase(
                id = "17_sloped_viaduct_and_degenerate_prefix",
                base = ScenePoint3D(50f, 11.2f, 0.5f),
                left = leftEast,
                guides = listOf(
                    PlatformGuideGeometry(
                        listOf(ScenePoint3D(0f, 10f, 0f), ScenePoint3D(0f, 10f, 0f), ScenePoint3D(100f, 12f, 0f)),
                        -2.0f,
                    ),
                ),
                expected = TrainDoorSides.LEFT,
            ),
            GoldenCase(
                id = "18_canted_8deg_opens_left",
                base = ScenePoint3D(0f, 0f, 0f),
                left = leftCanted8Deg,
                guides = listOf(PlatformGuideGeometry(listOf(ScenePoint3D(-50f, 0f, 0f), ScenePoint3D(50f, 0f, 0f)), -2.0f)),
                expected = TrainDoorSides.LEFT,
            ),
        )

        var fnv = 0xcbf29ce484222325uL
        fun feed(byte: Int) {
            fnv = (fnv xor (byte.toULong() and 0xffuL)) * 0x100000001b3uL
        }

        for (item in cases) {
            val swiftT = swiftCarTransform(item.left, item.base)
            val filamentT = filamentCarTransform(item.left, item.base)
            val viaLeft = TrainDoorSideEngine.sides(item.base, item.left, item.guides)
            val viaSwift = TrainDoorSideEngine.sides(item.base, swiftT, item.guides)
            val viaFilament = TrainDoorSideEngine.sidesFromFilamentTransform(item.base, filamentT, item.guides)
            assertEquals(item.id, item.expected, viaLeft)
            assertEquals(item.id, item.expected, viaSwift)
            assertEquals(item.id, item.expected, viaFilament)
            feed(viaLeft.rawValue)
        }

        // Fixed-seed SplitMix64 sweep (64 cases) over quantized Float32 geometry.
        var state = 0x2495_D001_51DE_CAFEuL
        fun nextU64(): ULong {
            state += 0x9e3779b97f4a7c15uL
            var z = state
            z = (z xor (z shr 30)) * 0xbf58476d1ce4e5b9uL
            z = (z xor (z shr 27)) * 0x94d049bb133111ebuL
            return z xor (z shr 31)
        }
        fun q(range: Int, shift: Int = 0): Float {
            val raw = (nextU64() % range.toULong()).toInt() - shift
            return raw.toFloat() * 0.0625f
        }

        val headingPairs = listOf(
            Pair(10f, 0f), Pair(-10f, 0f), Pair(0f, 10f), Pair(0f, -10f),
            Pair(6f, 8f), Pair(-6f, 8f), Pair(8f, -6f), Pair(-5f, 12f),
        )
        val sweepRaw = ArrayList<Int>(64)
        repeat(64) {
            val h = headingPairs[(nextU64() % headingPairs.size.toULong()).toInt()]
            val base = ScenePoint3D(q(128, shift = 64), q(64, shift = 32), q(128, shift = 64))
            val left = TrainDoorSideEngine.leftVectorFromEndpoints(ScenePoint3D.ZERO, ScenePoint3D(h.first, 0f, h.second))
            val guideCount = (nextU64() % 4uL).toInt()
            val guides = ArrayList<PlatformGuideGeometry>(guideCount)
            repeat(guideCount) {
                val gh = headingPairs[(nextU64() % headingPairs.size.toULong()).toInt()]
                val dx = q(96, shift = 48)
                val dy = q(96, shift = 48)
                val dz = q(96, shift = 48)
                val mid = ScenePoint3D(base.x + dx, base.y + dy, base.z + dz)
                val a = ScenePoint3D(mid.x - gh.first * 6f, mid.y, mid.z - gh.second * 6f)
                val b = ScenePoint3D(mid.x + gh.first * 6f, mid.y, mid.z + gh.second * 6f)
                val offset = q(288, shift = 144)
                guides.add(PlatformGuideGeometry(listOf(a, b), offset))
            }
            val result = TrainDoorSideEngine.sides(base, left, guides)
            sweepRaw.add(result.rawValue)
            feed(result.rawValue)
        }
        assertEquals(setOf(0, 1, 2, 3), sweepRaw.toSet())
        assertEquals("95f0891e400ada68", fnv.toString(16))
    }

    @Test
    fun pureKotlinIsolationValueSemanticsAndMap3DTrainDoorsDelegation() {
        val ktSource = StringsAndWiringTestSources.source("TrainDoorSideEngine.kt")
        assertFalse("TrainDoorSideEngine.kt must not import android.*", Regex("""(?m)^\s*import\s+android\.""").containsMatchIn(ktSource))
        assertFalse("TrainDoorSideEngine.kt must not import androidx.*", Regex("""(?m)^\s*import\s+androidx\.""").containsMatchIn(ktSource))
        assertFalse("TrainDoorSideEngine.kt must contain zero non-null assertions (!!)", ktSource.contains("!!"))

        // Verify Map3DTrainDoors delegates directly to TrainDoorSideEngine and keeps identical Sides bits.
        val doorsSource = swiftPresentation("Map3DTrainDoors.swift")
        assertTrue(
            "Map3DTrainDoors.sides must delegate to TrainDoorSideEngine.sides",
            doorsSource.contains("TrainDoorSideEngine.sides(at: base, transform: t, guides: guides)"),
        )
        assertTrue("Map3DTrainDoors.Sides.left must keep rawValue 1", doorsSource.contains("public static let left = Self(rawValue: 1)"))
        assertTrue("Map3DTrainDoors.Sides.right must keep rawValue 2", doorsSource.contains("public static let right = Self(rawValue: 2)"))

        // Value semantics of TrainDoorSides and ScenePoint3D.
        assertTrue(TrainDoorSides.NONE.isEmpty)
        assertFalse(TrainDoorSides.NONE.hasLeft)
        assertFalse(TrainDoorSides.NONE.hasRight)
        assertFalse(TrainDoorSides.NONE.isBoth)
        assertEquals(emptySet<TrainDoorSide>(), TrainDoorSides.NONE.toSet())

        assertEquals(TrainDoorSides.LEFT, TrainDoorSides.of(TrainDoorSide.LEFT))
        assertEquals(TrainDoorSides.RIGHT, TrainDoorSides.of(TrainDoorSide.RIGHT))
        assertEquals(TrainDoorSides.BOTH, TrainDoorSides.of(TrainDoorSide.LEFT, TrainDoorSide.RIGHT))
        assertEquals(TrainDoorSides.BOTH, TrainDoorSides.of(listOf(TrainDoorSide.RIGHT, TrainDoorSide.LEFT)))
        assertEquals(TrainDoorSides.BOTH, TrainDoorSides.LEFT.union(TrainDoorSides.RIGHT))
        assertEquals(TrainDoorSides.BOTH, TrainDoorSides.LEFT.with(TrainDoorSide.RIGHT))
        assertTrue(TrainDoorSide.LEFT in TrainDoorSides.BOTH)
        assertTrue(TrainDoorSide.RIGHT in TrainDoorSides.BOTH)
        assertTrue(TrainDoorSides.BOTH.isBoth)
        assertEquals(setOf(TrainDoorSide.LEFT, TrainDoorSide.RIGHT), TrainDoorSides.BOTH.toSet())

        val up = ScenePoint3D(1f, 0f, 0f).cross(ScenePoint3D(0f, 0f, -1f))
        assertEquals(0f, abs(up.x), 1e-6f)
        assertEquals(1f, up.y, 1e-6f)
        assertEquals(0f, abs(up.z), 1e-6f)
        assertNull(ScenePoint3D.ZERO.normalized)
    }
}
