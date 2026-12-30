package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.NatureTreeSpecies
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DRealGroundEngine.swiftMax
import io.github.a91453.railwaygame.Map3DRealGroundEngine.swiftMin
import kotlin.math.abs

/**
 * Decision 2429: exact port of `Sources/GamePresentation/Map3DBiomeTrees.swift`: which trees grow where, by
 * latitude and elevation, and one species for a whole stretch of avenue.
 *
 * Pure rules: nothing but + − × ÷, `floor` and comparisons, so both platforms give the same bits. Change Swift
 * first: `Map3DBiomeTreesEngineTest` locks the Swift source and pins the hash `Map3DBiomeTreesTests` pins.
 */
internal object Map3DBiomeTreesEngine {
    // region Warmth

    /** The latitude a map with no place on the Earth is planted as. */
    fun defaultLatitude(region: StreetRegion): Double = when (region) {
        StreetRegion.HONG_KONG -> 22.3
        StreetRegion.TAIWAN -> 24.0
        StreetRegion.JAPAN -> 34.0
        StreetRegion.FINLAND -> 66.5
    }

    /** Metres of climb as cold as one degree toward the pole. */
    const val METRES_PER_DEGREE: Double = 145.0

    /** The latitude at sea level as cold as [latitude] at [elevation] metres. */
    fun effectiveLatitude(latitude: Double, elevation: Float): Double =
        abs(latitude) + swiftMax(0.0, elevation.toDouble()) / METRES_PER_DEGREE

    // endregion

    // region The alpine timberline

    /** Where the woods begin to thin out, metres. */
    fun timberlineStart(latitude: Double): Float {
        val start = 3_200.0 - swiftMax(0.0, abs(latitude) - 24.0) * 62.0
        return swiftMin(swiftMax(start, 420.0), 3_400.0).toFloat()
    }

    /** How many of a wood's trees still stand at [elevation]: 0.15 of them from 450 m above the timberline. */
    fun timberlineDensity(latitude: Double, elevation: Float): Float {
        val above = elevation.toDouble() - timberlineStart(latitude).toDouble()
        if (!(above > 0.0)) return 1f
        return (1.0 - 0.85 * swiftMin(above / 450.0, 1.0)).toFloat()
    }

    /** How tall they stand against the lowland's: 0.62 from 400 m above the timberline. */
    fun timberlineScale(latitude: Double, elevation: Float): Float {
        val above = elevation.toDouble() - (timberlineStart(latitude).toDouble() - 200.0)
        if (!(above > 0.0)) return 1f
        val t = swiftMin(above / 600.0, 1.0)
        return (1.0 - 0.38 * (t * t * (3.0 - 2.0 * t))).toFloat()
    }

    // endregion

    // region The woods

    /** The share of a wood's trees that are conifers, by warmth. */
    fun coniferShare(latitude: Double, elevation: Float): Float {
        val eff = effectiveLatitude(latitude, elevation)
        fun ramp(from: Double, to: Double, low: Double, high: Double): Float =
            (low + (high - low) * ((eff - from) / (to - from))).toFloat()
        return when {
            eff <= 24.5 -> 0.05f
            eff <= 32.0 -> ramp(24.5, 32.0, 0.05, 0.30)
            eff <= 42.0 -> ramp(32.0, 42.0, 0.30, 0.78)
            eff <= 56.0 -> ramp(42.0, 56.0, 0.78, 0.82)
            else -> 0.82f
        }
    }

    /** The species of a wood's broadleaf spot, or `null` for the classic `prop-tree` (always on a snow map). */
    fun forestBroadleafSpecies(region: StreetRegion, latitude: Double, elevation: Float, snow: Boolean, random: Float): NatureTreeSpecies? {
        if (snow) return null
        val eff = effectiveLatitude(latitude, elevation)
        if (region == StreetRegion.FINLAND || eff >= 55.0) {
            return when {
                random < 0.55f -> null
                random < 0.85f -> NatureTreeSpecies.SPRUCE
                else -> NatureTreeSpecies.BROADLEAF
            }
        }
        if (elevation >= 900f || eff >= 36.0) {
            return when {
                random < 0.40f -> null
                random < 0.72f -> NatureTreeSpecies.BROADLEAF
                random < 0.88f -> NatureTreeSpecies.CYPRESS
                else -> NatureTreeSpecies.SPRUCE
            }
        }
        val warmLowland = eff < 27.5 && elevation < 300f
        return when {
            region == StreetRegion.TAIWAN && warmLowland -> when {
                random < 0.56f -> null
                random < 0.82f -> NatureTreeSpecies.BROADLEAF
                random < 0.90f -> NatureTreeSpecies.PALM
                random < 0.95f -> NatureTreeSpecies.CYPRESS
                else -> NatureTreeSpecies.SAKURA
            }
            region == StreetRegion.HONG_KONG && warmLowland -> when {
                random < 0.50f -> null
                random < 0.86f -> NatureTreeSpecies.BROADLEAF
                random < 0.96f -> NatureTreeSpecies.PALM
                else -> NatureTreeSpecies.CYPRESS
            }
            region == StreetRegion.JAPAN -> when {
                random < 0.24f -> null
                random < 0.58f -> NatureTreeSpecies.BROADLEAF
                random < 0.78f -> NatureTreeSpecies.CYPRESS
                random < 0.90f -> NatureTreeSpecies.SAKURA
                random < 0.95f -> NatureTreeSpecies.ICHO
                else -> NatureTreeSpecies.SPRUCE
            }
            else -> when {
                random < 0.52f -> null
                random < 0.84f -> NatureTreeSpecies.BROADLEAF
                random < 0.94f -> NatureTreeSpecies.CYPRESS
                else -> NatureTreeSpecies.SAKURA
            }
        }
    }

    // endregion

    // region The streets

    /** The species of a street's trees by the avenue's [random], or `null` for the classic `prop-tree` (always on a snow map). */
    fun streetSpecies(region: StreetRegion, latitude: Double, elevation: Float, snow: Boolean, random: Float): NatureTreeSpecies? {
        if (snow) return null
        val north = abs(latitude)
        return when (region) {
            StreetRegion.HONG_KONG -> when {
                random < 0.45f -> null
                random < 0.80f -> NatureTreeSpecies.BROADLEAF
                else -> if (elevation < 250f) NatureTreeSpecies.PALM else NatureTreeSpecies.CYPRESS
            }
            StreetRegion.TAIWAN -> when {
                elevation >= 350f || north >= 27.5 -> when {
                    random < 0.44f -> null
                    random < 0.68f -> NatureTreeSpecies.BROADLEAF
                    random < 0.84f -> NatureTreeSpecies.SAKURA
                    random < 0.94f -> NatureTreeSpecies.CYPRESS
                    else -> NatureTreeSpecies.ICHO
                }
                north < 23.5 -> when {
                    random < 0.42f -> null
                    random < 0.62f -> NatureTreeSpecies.BROADLEAF
                    random < 0.82f -> NatureTreeSpecies.PALM
                    random < 0.90f -> NatureTreeSpecies.SAKURA
                    random < 0.95f -> NatureTreeSpecies.CYPRESS
                    else -> NatureTreeSpecies.ICHO
                }
                else -> when {
                    random < 0.46f -> null
                    random < 0.70f -> NatureTreeSpecies.BROADLEAF
                    random < 0.79f -> NatureTreeSpecies.PALM
                    random < 0.89f -> NatureTreeSpecies.SAKURA
                    random < 0.95f -> NatureTreeSpecies.CYPRESS
                    else -> NatureTreeSpecies.ICHO
                }
            }
            StreetRegion.JAPAN -> when {
                random < 0.28f -> NatureTreeSpecies.BROADLEAF
                random < 0.50f -> NatureTreeSpecies.SAKURA
                random < 0.70f -> NatureTreeSpecies.ICHO
                random < 0.82f -> NatureTreeSpecies.CYPRESS
                random < 0.90f && north < 32.5 && elevation < 100f -> NatureTreeSpecies.PALM
                else -> null
            }
            StreetRegion.FINLAND -> when {
                random < 0.45f -> null
                random < 0.75f -> NatureTreeSpecies.SPRUCE
                random < 0.90f -> NatureTreeSpecies.BROADLEAF
                else -> NatureTreeSpecies.CYPRESS
            }
        }
    }

    // endregion

    // region One species an avenue

    /** How wide the corridor is that shares a species, and how long the stretch of a road without and with a name, metres. */
    const val CORRIDOR_WIDTH: Double = 48.0
    const val STRETCH_LENGTH: Double = 320.0
    const val NAMED_STRETCH_LENGTH: Double = 512.0

    private const val DIAGONAL: Double = 0.707_106_781_186_547_6

    /** The four axes a road runs along, 0°, 45°, 90° and 135° from the east toward the south. */
    private val AXIS_X = doubleArrayOf(1.0, DIAGONAL, 0.0, -DIAGONAL)
    private val AXIS_Z = doubleArrayOf(0.0, DIAGONAL, 1.0, DIAGONAL)

    /** Which axis a road running ([alongX], [alongZ]) lies nearest, the same for both ways along it. */
    fun bearingBucket(alongX: Double, alongZ: Double): Int {
        val back = alongX < 0.0 || (alongX == 0.0 && alongZ < 0.0)
        val x = if (back) -alongX else alongX
        val z = if (back) -alongZ else alongZ
        var best = 0
        var most = -1.0
        for (index in AXIS_X.indices) {
            val reach = abs(x * AXIS_X[index] + z * AXIS_Z[index])
            if (reach > most) {
                best = index
                most = reach
            }
        }
        return best
    }

    /** The whole number of [size] metres in [metres], rounded down; held to 32 bits, 0 for what is no number. */
    fun step(metres: Double, size: Double): Int {
        val whole = StrictMath.floor(metres / size)
        if (!whole.isFinite()) return 0
        return swiftMin(swiftMax(whole, -2_147_483_648.0), 2_147_483_647.0).toInt()
    }

    /** FNV-1a 64 of [text]'s UTF-8. */
    fun hash(text: String): ULong {
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        return hash
    }

    /**
     * The number, 0 up to 1, that a stretch of avenue draws its species by, in metres of the world (x east, z
     * south): one for every tree of it. Ask at the middle of the road, or of a divided road's median.
     */
    fun streetAvenueRandom(worldX: Double, worldZ: Double, alongX: Double, alongZ: Double, kindRaw: Int, roadName: String?): Float {
        val bucket = bearingBucket(alongX, alongZ)
        val axisX = AXIS_X[bucket]
        val axisZ = AXIS_Z[bucket]
        val along = worldX * axisX + worldZ * axisZ
        val random = if (!roadName.isNullOrEmpty()) {
            val name = hash(roadName)
            Map3DRealGroundEngine.map3DRandom((name xor (name shr 32)).toInt(), step(along, NAMED_STRETCH_LENGTH), salt = 2_429)
        } else {
            val across = worldX * -axisZ + worldZ * axisX
            Map3DRealGroundEngine.map3DRandom(
                step(across, CORRIDOR_WIDTH),
                step(along, STRETCH_LENGTH),
                salt = 2_430 + bucket + kindRaw * 4,
            )
        }
        // The hash's last few values round up to 1 as a Float.
        return swiftMin(random, BELOW_ONE)
    }

    /** Swift's `Float(1).nextDown`. */
    private const val BELOW_ONE: Float = 0.99999994f

    // endregion
}
