package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineAcquisitionEngine.METRE
import io.github.a91453.railwaygame.RealWorldDemoGroundEngine as Ground

/**
 * Decision 2459: where two real lines cross between their stations, the height one of them keeps
 * there, whichever is bought first (iOS `RealLineCrossingHold`). `RealLineCrossingHoldsTest`
 * compares the two tables.
 */
internal data class RealLineCrossingHold(
    /** The line held ([RealLineAcquisitionEngine.RealBranchLine.id]). */
    val line: String,
    val latitude: Double,
    val longitude: Double,
    /** How far along the line either way it is held, in metres. */
    val reach: Double,
    val height: Height,
    /** Only where the company has this line. */
    val beside: String? = null,
) {
    /** The line's height there, in metres over the ground at the crossing. */
    sealed interface Height {
        /** Level on the ground, for the other to pass over. */
        data object OnGround : Height
        /** At least so far over the ground, on a viaduct. */
        data class Over(val metres: Double) : Height
        /** At least so far under it, in a tunnel. */
        data class Under(val metres: Double) : Height
    }

    /** The level the line keeps there along [path], [ground] and all in world units. */
    fun level(
        path: RealLineAcquisitionGeometry.Path, ground: (CatalogWorldVector) -> Double, frame: CatalogWorldFrame,
    ): Ground.Level {
        val crossing = frame.worldPosition(latitude, longitude)
        val there = path.nearest(crossing).along
        val base = ground(crossing)
        val range = maxOf(0.0, there - reach * METRE)..minOf(path.length, there + reach * METRE)
        return when (height) {
            Height.OnGround -> Ground.Level(range, base)
            is Height.Over -> (base + height.metres * METRE).let { Ground.Level(range, it, it + HIGHEST, firm = true) }
            is Height.Under -> (base - height.metres * METRE).let { Ground.Level(range, it - HIGHEST, it, firm = true) }
        }
    }

    companion object {
        /** iOS `TrackRise.highest`. */
        private const val HIGHEST = 56 * METRE

        /** The clearance of two tracks and the margin the laying keeps over it. */
        const val CLEAR = 10.0

        val all = listOf(
            // Decision 1349: JR passes over Nankai between Izumisano and Hagurazaki.
            RealLineCrossingHold("nankai:NK", 34.40525, 135.30717, 60.0, Height.OnGround),
            // Decision 1349: Haruka over Hanshin's ramp west of Fukushima.
            RealLineCrossingHold("jrwest:HRK", 34.69413, 135.48115, 60.0, Height.Over(12.0), beside = "hanshin:HS"),
            // Decision 1301: the Tokaido Shinkansen over Hankyu by Kami-Shinjo.
            RealLineCrossingHold("tokaidoshinkansen:TK", 34.74688, 135.53262, 120.0, Height.Over(21.0)),
            // Decision 1448: the Hohi Line over Route 57 and the tram in it.
            RealLineCrossingHold("jrkyushu:HH", 32.79394, 130.72638, 40.0, Height.Over(CLEAR)),
            // Decision 2459: Haruka's flyover over the JR Kyoto Line by Senrioka.
            RealLineCrossingHold("jrwest:HRK", 34.80052, 135.55617, 120.0, Height.Over(12.0)),
            // Decision 2459: Hankyu's tunnel under the JR Kyoto Line and Haruka at Oyamazaki, where
            // they are there first.
            RealLineCrossingHold("hankyu:HK", 34.89430, 135.68294, 120.0, Height.Under(CLEAR), beside = "jrwest:A"),
            RealLineCrossingHold("hankyu:HK", 34.89430, 135.68294, 120.0, Height.Under(CLEAR), beside = "jrwest:HRK"),
        )

        /** Those of [line] that hold in a game whose company has bought [bought]. */
        fun of(line: String, bought: Set<String>) =
            all.filter { it.line == line && (it.beside == null || it.beside in bought) }
    }
}
