package io.github.a91453.railwaygame

/**
 * Decision 2359: the reference points of the elevated roads of Rovaniemi, the same text as
 * `Map3DRoadOverpassControlPoints+Rovaniemi.swift`. Made by `tools/road-overpass/extract.py` out of the
 * game's base map (© OpenStreetMap contributors, ODbL 1.0): change it there.
 */
internal object Map3DRoadOverpassControlPointsRovaniemi {
    /** 44 points, in pieces a class file can hold. */
    val ROVANIEMI: List<String> = listOf(
        """
        EwAhBymYR6ldSEljScloSonrSgmxS0k5TRMAIgFJwE0UACEOqXcrqXgsKZJm6c9nCVRoaddrqVRtCZltaVxxT9t0D512r154yWR6L+J7FAAiCkmiHKlfHSmjHYlaH8kS
        IkkQI4nIJYnJJmmDJ8mAKBUAJgzpxhBpyBLpiRRJixbJjBipTxwpFCIJ1yXp2SlpmyvpnC1Jni8=
        """,
    )
}
