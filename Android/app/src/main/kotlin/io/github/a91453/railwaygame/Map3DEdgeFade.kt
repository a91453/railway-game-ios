package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.max

/**
 * Decision 1918: the edge of the land the 3D map has built dissolves into the
 * sky, as iOS's `Map3DGrade.edgeFade` (decision 1909). Decision 1702's
 * `horizonFade` acts only on rays close to level; from high up the edge is seen
 * well below them and was a hard line.
 *
 * iOS builds a circle round the point looked at. GameCoreC builds a square
 * round the point last asked for, up to 2.5 km from it, so distances here are
 * the larger of east-west and north-south from that square's middle.
 *
 * [amount] is the sum `Android/materials/map3d_vertex.mat` works out for each
 * pixel; change both together (`Map3DEdgeFadeTest` compares the numbers).
 */
internal object Map3DEdgeFade {
    /**
     * How far each way from the middle the land is surely built, in metres:
     * `Scene3DBuilder.addTerrain`'s 42 cells of 120 m, less the half cell its
     * grid may be moved to lie on whole cells.
     */
    const val BUILT_REACH = TerrainHeights3D.HALF_CELLS * TerrainHeights3D.CELL_METRES - TerrainHeights3D.CELL_METRES / 2

    /** The share of the reach where the land starts to dissolve (iOS `edgeStartShare`). */
    const val START_SHARE = 0.80f

    /** Nothing nearer the eye than the first fades; past the second it may fade whole (iOS's 800 m and 900 m more). */
    const val EYE_NEAR = 800f
    const val EYE_FAR = 1700f

    /**
     * How steeply down a ray may look (`|ray.y|`): whole to 46°, none from 59°,
     * so a view straight down keeps its land. Wider than iOS's 25° and 33°: this
     * camera goes to 5.2 km, over an edge that may be 2.5 km from what it looks at.
     */
    const val SLOPE_WHOLE = 0.72f
    const val SLOPE_NONE = 0.86f

    /** Land this near the point looked at (each way) is never past the start, even while the next land is on its way. */
    const val CLEAR_ROUND_TARGET = 1484f

    /**
     * What the material reads as its reach for a camera looking [offset] metres
     * (the larger way) from the middle of the built land: [BUILT_REACH], and
     * more only while the camera has run on ahead of the land.
     */
    fun reach(offset: Float): Float =
        if (offset.isFinite()) max(BUILT_REACH, (abs(offset) + CLEAR_ROUND_TARGET) / START_SHARE) else 0f

    /**
     * How much of a point (0–1) is the sky's: [fromMiddle] metres (the larger
     * way) from the middle of the built land, [fromEye] metres from the eye,
     * along a ray of slope [rayY].
     */
    fun amount(fromMiddle: Float, reach: Float, fromEye: Float, rayY: Float): Float {
        if (!fromMiddle.isFinite() || !reach.isFinite() || !fromEye.isFinite() || !rayY.isFinite() || reach <= 0f) return 0f
        return smoothstep(reach * START_SHARE, reach, fromMiddle) *
            smoothstep(EYE_NEAR, EYE_FAR, fromEye) *
            (1f - smoothstep(SLOPE_WHOLE, SLOPE_NONE, abs(rayY)))
    }

    /**
     * How brightly the sky shows its colours (1: as they are) with its texels
     * scaled by [linearScale] ([SkyboxGradientBuilder.fitLinearScale]) under a
     * light of [skyLuminance]: Filament draws a sky texel times that light.
     */
    fun skyShown(linearScale: Float, skyLuminance: Float): Float {
        val shown = linearScale * skyLuminance
        return if (shown.isFinite()) shown.coerceIn(0f, 1f) else 1f
    }

    /**
     * What to multiply the fog's colour by so far land turns the colour the sky
     * shows: Filament draws the fog's colour times [skyLuminance] too, which
     * left the haze darker than the sky, at night nearly black.
     */
    fun fogScale(skyShown: Float, skyLuminance: Float): Float {
        val scale = skyShown / skyLuminance
        return if (scale.isFinite() && scale > 0f) scale else 1f
    }

    private fun smoothstep(lo: Float, hi: Float, x: Float): Float {
        val t = ((x - lo) / (hi - lo)).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }
}
