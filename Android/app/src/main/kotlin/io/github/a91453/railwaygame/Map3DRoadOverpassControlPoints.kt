package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRoadBedEngine.BaseMapInput
import io.github.a91453.railwaygame.Map3DRoadBedEngine.SwiftMath
import io.github.a91453.railwaygame.Map3DRoadBedEngine.WorldPoint2D
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame
import java.util.Base64
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Point as ScenePoint

/**
 * Decision 2338 (Android 1:1 port of `Sources/GamePresentation/Map3DRoadOverpassControlPoints.swift`,
 * decision 2256): the reference deck heights of elevated roads, points on viaducts within 8 km of a railway
 * station, one a square of some 44 m, each with how far its deck stands over the ground. Taiwan has 12,391;
 * decision 2359 adds Kansai, Kyushu and Yamaguchi, Hong Kong and Rovaniemi, a file each beside this one.
 *
 * The heights are a road model's, not a survey's: its decks stand on storeys of 5 m and run straight
 * between them. So they say where a road is up on a viaduct, and [Map3DRoadBridgeBuilderEngine] holds a
 * deck up by them no higher than its own level's height ([Map3DRoadBridgeBuilderEngine.rise]).
 *
 * Overseas a point says only which level of OpenStreetMap's a bridge is. Change iOS first: the tests read the
 * Swift sources and compare the tables with them.
 */
internal object Map3DRoadOverpassControlPoints {
    /** A square's rows reach this far from its region's corner, as in Swift; a column is one byte. */
    private const val LAST_ROW = 400
    private const val LAST_COLUMN = 255

    /** A place on the Earth and [rise], its deck over the ground, metres. */
    data class Point(val latitude: Double, val longitude: Double, val rise: Float)

    /**
     * A table by squares of 0.01° from its south-west corner (hundredths of a degree): each square's row
     * (2 bytes, little-endian), column and count, then 3 bytes a point: the height (5 bits, metres) and
     * how far east and north in the square (9 bits each, 1/50,000 of a degree).
     */
    class Region(val cornerLatitude: Int, val cornerLongitude: Int, encoded: String) {
        private data class Square(val start: Int, val count: Int)

        // The MIME decoder skips line ends and spaces, as Swift's `.ignoreUnknownCharacters`.
        private val bytes: ByteArray = try {
            Base64.getMimeDecoder().decode(encoded)
        } catch (_: IllegalArgumentException) {
            ByteArray(0)
        }

        /** Where each square's points start, and how many. */
        private val squares: Map<Int, Square> = buildMap {
            var at = 0
            while (at + 4 <= bytes.size) {
                val count = byte(at + 3)
                if (at + 4 + count * 3 > bytes.size) break
                put(((byte(at) or (byte(at + 1) shl 8)) shl 8) or byte(at + 2), Square(at + 4, count))
                at += 4 + count * 3
            }
        }

        private fun byte(at: Int): Int = bytes[at].toInt() and 0xFF

        /** How many points it has. */
        val count: Int get() = squares.values.sumOf { it.count }

        /** How many squares have points. */
        val squareCount: Int get() = squares.size

        /** The points of the square [row] and [column] from the corner. */
        fun points(row: Int, column: Int): List<Point> {
            if (row < 0 || column !in 0..LAST_COLUMN) return emptyList()
            val square = squares[(row shl 8) or column] ?: return emptyList()
            return List(square.count) { index ->
                val at = square.start + index * 3
                val packed = byte(at) or (byte(at + 1) shl 8) or (byte(at + 2) shl 16)
                Point(
                    latitude = ((cornerLatitude + row) * 1_000 + (packed shr 14) * 2).toDouble() / 100_000.0,
                    longitude = ((cornerLongitude + column) * 1_000 + ((packed shr 5) and 511) * 2).toDouble() / 100_000.0,
                    rise = (packed and 31).toFloat(),
                )
            }
        }
    }

    /** The latitudes and longitudes some lines reach over, degrees. */
    data class Reach(val latitudes: ClosedRange<Double>, val longitudes: ClosedRange<Double>)

    /**
     * Every table there is, none over another: a place lies in one at most. Kyushu is wider than a table's 256
     * columns, so it is two, side by side at 131.10° E, which is the east one's.
     */
    val regions: List<Region> = listOf(
        Region(cornerLatitude = 2_180, cornerLongitude = 11_990, encoded = TAIWAN),
        region(3_330, 13_410, Map3DRoadOverpassControlPointsKansai.KANSAI),
        region(3_090, 12_940, Map3DRoadOverpassControlPointsKyushu.KYUSHU_WEST),
        region(3_090, 13_110, Map3DRoadOverpassControlPointsKyushu.KYUSHU_EAST_YAMAGUCHI),
        region(2_210, 11_380, Map3DRoadOverpassControlPointsHongKong.HONG_KONG),
        region(6_630, 2_540, Map3DRoadOverpassControlPointsRovaniemi.ROVANIEMI),
    )

    /** A table too long for one string of a class file comes in [pieces]. */
    private fun region(latitude: Int, longitude: Int, pieces: List<String>): Region =
        Region(cornerLatitude = latitude, cornerLongitude = longitude, encoded = pieces.joinToString(""))

    /**
     * The points between [latitudes] and [longitudes], and round them to the squares' edges, in one order:
     * region by region, south to north, west to east.
     *
     * A region the range does not touch gives none, whatever its edge squares hold; Swift too since
     * decision 2346.
     */
    fun points(
        latitudes: ClosedRange<Double>,
        longitudes: ClosedRange<Double>,
        regions: List<Region> = this.regions,
    ): List<Point> {
        fun square(degrees: Double): Int = SwiftMath.floorInt(degrees * 100.0)
        val rows = square(latitudes.start)..square(latitudes.endInclusive)
        val columns = square(longitudes.start)..square(longitudes.endInclusive)
        val found = mutableListOf<Point>()
        for (region in regions) {
            val south = maxOf(rows.first - region.cornerLatitude, 0)
            val north = minOf(rows.last - region.cornerLatitude, LAST_ROW)
            val west = maxOf(columns.first - region.cornerLongitude, 0)
            val east = minOf(columns.last - region.cornerLongitude, LAST_COLUMN)
            for (row in south..north) for (column in west..east) found.addAll(region.points(row, column))
        }
        return found
    }

    // region Into a scene (Map3DRoadBridgeBuilder.swift's `coordinates(of:frame:originX:originY:)` and `bridgeDecks(of:frame:)`)

    /**
     * The latitudes and longitudes [lines] of a scene reach over, `null` with no points. The scene is in
     * metres from the world point ([originX], [originY]) of [frame], in world units.
     */
    fun reach(lines: List<List<ScenePoint>>, frame: WorldFrame, originX: Double, originY: Double): Reach? {
        val points = lines.flatten()
        val first = points.firstOrNull() ?: return null
        var low = first
        var high = first
        for (p in points) {
            low = ScenePoint(SwiftMath.min(low.x, p.x), SwiftMath.min(low.z, p.z))
            high = ScenePoint(SwiftMath.max(high.x, p.x), SwiftMath.max(high.z, p.z))
        }
        val corners = listOf(low.x to low.z, low.x to high.z, high.x to low.z, high.x to high.z).map { (x, z) ->
            frame.coordinate(worldX = originX + x * Map3DRoadBedEngine.METRE, worldY = originY + z * Map3DRoadBedEngine.METRE)
        }
        return Reach(
            latitudes = corners.minOf { it.latitude }..corners.maxOf { it.latitude },
            longitudes = corners.minOf { it.longitude }..corners.maxOf { it.longitude },
        )
    }

    /**
     * The points round the bridges of [map], in the scene's own metres and the table's order: what
     * [Map3DRoadBridgeBuilderEngine.Builder.bridgeDecks] takes as its `references`.
     */
    fun references(
        map: BaseMapInput,
        frame: WorldFrame,
        originX: Double,
        originY: Double,
        regions: List<Region> = this.regions,
    ): List<Map3DRoadBridgeBuilderEngine.Lift> {
        val lines = map.bridges.map { it.points }.filter { it.size >= 2 }
        val around = reach(lines, frame, originX, originY) ?: return emptyList()
        return points(around.latitudes, around.longitudes, regions).map { control ->
            val world = frame.worldPosition(latitude = control.latitude, longitude = control.longitude)
            Map3DRoadBridgeBuilderEngine.Lift(
                point = ScenePoint((world.x - originX) / Map3DRoadBedEngine.METRE, (world.y - originY) / Map3DRoadBedEngine.METRE),
                rise = control.rise,
            )
        }
    }

    /**
     * The decks of [map]'s bridges with the reference points of where [frame] lays them, as Swift's
     * `bridgeDecks(of:frame:)`; with no frame (a blank map) there are none.
     */
    fun bridgeDecks(
        builder: Map3DRoadBridgeBuilderEngine.Builder,
        map: BaseMapInput,
        frame: WorldFrame?,
    ): Map3DRoadBridgeBuilderEngine.RoadBridges {
        if (frame == null) return builder.bridgeDecks(map)
        return builder.bridgeDecks(
            map = map,
            worldPositionOfLatLon = { latitude, longitude ->
                val world = frame.worldPosition(latitude = latitude, longitude = longitude)
                WorldPoint2D(world.x, world.y)
            },
            references = references(map, frame, builder.originX, builder.originY),
        )
    }

    // endregion

    /** The same text as Swift's `taiwan`. */
    private const val TAIWAN = """
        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
        a19iql1jzaFja19lT6JnKHZr6vdr7rpsc75sEzh5cPZ7tABADGYHY2iGZGwEaE+DaTRBbSVJbcdIbq7GcdBFctRDdomNd07Qe7UANQ2t7ABLKAJIbQVIKAZF
        aAoIayxpcCwrrDCs8DDs6zGuMDbv7DZvMDi1AD8FbrUASvMDJ7IFsT0GEP4KtQBAAjSAALDAC7cANQMlNxBJeRFOfBK3ADYN04ATM0cWU4IWjskWacwXEcMZ
        zoMcbIQfhwUlJh13SJx3zxl6E1h7uAA2FdTXALSQAnaRAnDNBE4MBdJSBa2LBW6YBqiIB60TCulYCkpUDWkUD6ZybKnwbM4tbtMqbxNncO5jccthcgbfcrkA
        OAFPvmG5ADkSKQpU6IdUykpVzc1XbxBYykZYKgZaTMNdThBercJeTgFgTI5gas1h6MtkjoNlqwZmyMhox8lpugA3NXA1RLDxRFC2RZHwR/FvSnG0SjIpS1Fz
        S3LqS5FmTLOrTpLwTjPuT5ClUHKxUDBlUVDzUdMuVLStVJHwVXRtVnRuVvDfXDDeXXOvXtTsXtLwXpQrYFLyYPHbY3EzZjFzZtIcZ1KdaNQjadJfavRjai8t
        axBxa3Dva3NibRSicXRidpOfdtSjdk+qdvAcd7OfePOhePNjee9ZfLKcfBDpfLoAPxAJs2pm6WyOY22Kpm1tNW7vHXHudXGMoHPK4XQPtHaI43avsndvcnhl
        5XhHOXsp+ny6AEMa0dMYElUd81UflJYhNtgmtxgp2NkseZoveZoy7so/jQtAC05AcMdCkIpEGJREEUxFNtJFkQ1Gk09GtFBGZyFQSqNUi+NWLORZbuVdT2Zh
        uwA3CZIlAHDoAJJdAVGgAfHaBNFbBq9eBlBaCTBZCrsAPwfMOwKuPAPF8wWI9gZJeAdsuwgP/gi7AEMHZTkIBnoJK3wOb/4SJXkWx/oYSbwauwBEAiyAHU4C
        ILwAMALpfXpFenu8ADECz8R57AF6vAAzCK7yZGqvZ44zaQitaS1yailvbQkvbqbscLwAlgXFOWPFOGnFuGtleXHFN3e9ADAMr30ETbwFjPsFqXgIpjYKiGAO
        KGAP650RTlsT71oUaCAWTd0XvQAzC0USA4eQBErNBm1KCKbSCK+ICSiRCYkPC6wMDG7KDY4JDr0AOSGPBAluRQrOxgzMyA/KyxLrTRfryhdOAxjqThhJjxlt
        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
        GXPbaFLdaFKdaRTaabBha9Coa1QUbE9ibLCObVGQbbOlba+tbbDsba9tbtGqb7BOcDKQcNQScdMocbRncVDIcTHLcnHLc5NOdLSPdD4BnywvLgmvcgkvLQoP
        sQuvqwwPaw5Pbw4vbg9vaRFvZxMP7BNvqRdvqBhP5BgPIh1PJh1PJR6voiHvniIvoyKPYCZvXydPmydv3ipPnCwv2CwvWzAPVjEvWjEP2DXP0jYP1zZvlTnv
        VDuvkDtvEz4PDUDP0UCv0EHvykQvSkUPjkWPTUcPjEk+AaESynEBrzMF8L0JFPwJ1joKOTkLDz4MuTcNGDcPC/gPtPYVKDgYcjcZEXgbz3ge67oj53woxr0p
        PgGiENQLCJmOCFkQCXiRC1XSDrSSD7GTFG3VGG3VGckXHYgYH2VaIYe9cEj8dYf6dgU4eD4BowOJwG7KQHQJS3w+AagpT14AD+EDT6IEj6UE7yMHL2gIr6UJ
        L2YLLysOz2cOT2kRL2sTL+4TL2wXL20Y7y8Zz3Adz64dT+8f77Ihj/AizzEmr/Qmb3Ysj7Qsz7Qu7zcxL/YxD3c2zzc3b7c4r/g77/s77/k+zzxATzpBjz1B
        bzxFb75Fz7xHD/5KPgGpFq9DT2+ATy9BUG+CUy/FVA8EWc+FWY/DWm/FXk+IYi/GY49GZi+JZ89JaK+IbI8KbW/Jce/Lcu9Mdq+Kd49Ne0+LfD4BsAsvHxZP
        ohbP4xZPJxgPahgP3hlPIRpP5BpvZxuPahxPaxw/AXgQRnQ+qPFACTFCa65ETG1FTixJT2tJD9FrrY9trM5u6gxxD85zJsp0jcx1iQl6Rsd8PwGFBEj+AGy4
        Ayx4Bot3DD8BhhdGAQcFxB0nQiAKgCEJAySoxibHRycHSShGDCuFjSwFlDVGVjYGlDfn1joJ2TuJ1z4KWkBL20CL2kSs20UtXUiunUrPHk0/AYoWbs9PDk9Q
        CQ1Vr0dVxg5XyVFZ6kVcbFJeiEZfztdfjpJjzlJkSRhmZ9hopVhrqQ9tapBtrVFyL9J0zhZ5Z516KJ58PwGZA4c7Qae8QcX5QT8BmhWmnzOInDSpWjXqVzZq
        1jbqVDdqkzfFkDhGbD+JgECJgUAKbkStr0hOsElGMlFJtFTJNFWtt1mveFuKBWWnhmk/AZ4V7w4AclEDk5IEVJMFU1cJMdkKL5oL7qMmbqIrbSItaGIyrqBX
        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
        """
}
