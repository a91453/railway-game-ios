package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.METRE
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.most
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight

/**
 * Decision 2323: where the 49 postcards' landmarks stand and how large they are, as iOS's 3D map draws
 * them (decision 2322, `RailPassportPhotoEvaluator.places`). iOS reads them out of its own models;
 * these numbers are what its code gave, each written so that it is the same `Float`. The tests lock
 * the table: after a landmark's model changes on iOS, ask it again and replace its row.
 */
internal object RailPassportLandmarks {
    /** A postcard's landmark on the globe, metres. */
    data class Place(
        val id: String,
        val latitude: Double,
        val longitude: Double,
        /** Over the ground it is set on, and the longer of its two sides. */
        val height: Float,
        val width: Float,
        /** The middle of what is drawn, east and north of that place. */
        val east: Float = 0f,
        val north: Float = 0f,
        val baseHeight: Float = 0f,
        /** How much of the model is under the ground. */
        val sink: Float = 0f,
    )

    /** In the catalogue's order. */
    val places: List<Place> = listOf(
        Place("taipei-101", 25.033946307135494, 121.56455513294843, 508f, 146.8f),
        Place("tw-landmark-taipei-dome", 25.0423882, 121.5595823, 64.25f, 225.71f),
        Place("tw-miramar-wheel", 25.082807, 121.5577156, 84.23f, 79.94f, baseHeight = 9.8f, sink = 1.5f),
        Place("tw-landmark-taipei-performing-arts-center", 25.0851035, 121.5242342, 63.9f, 125.74f, sink = 2f),
        Place("tw-guandu-bridge", 25.1255488, 121.4572397, 36.1f, 466.22f, sink = 1f),
        Place("tw-station-tra-taichung", 24.13732601, 120.68671829, 37.45f, 326.37f, east = 12.585f, north = -21.665f, sink = 3.2f),
        Place("tw-landmark-taichung-intercontinental-baseball", 24.1997346, 120.6847069, 57.61f, 222.23f, sink = 3.5f),
        Place("tw-wenwu-temple", 23.8699132, 120.9275982, 18.8f, 122.63f, baseHeight = 822f, sink = 25.55f),
        Place("tw-station-hsr-tainan", 22.92464555, 120.28626105, 21.14f, 323.68f, east = -9.75f, north = 28.27f, baseHeight = 24f, sink = 1.2f),
        Place("kaohsiung-85-sky-tower", 22.611616109117193, 120.3001601108381, 378f, 143.4f),
        Place("kansai-abeno-harukas", 34.6457438, 135.5144182, 300f, 269.27f, sink = 3f),
        Place("kansai-umeda-sky", 34.705295, 135.4901388, 173f, 112.3f, sink = 1.5f),
        Place("kansai-kyoto-tower", 34.9875208, 135.7593251, 131f, 53f, sink = 1.5f),
        Place("kansai-tsutenkaku", 34.6525393, 135.5063099, 108f, 31.52f, sink = 1.5f),
        Place("kansai-kobe-port-tower", 34.6826279, 135.1867241, 108f, 26.1f, sink = 1.5f),
        Place("kansai-osaka-castle-keep", 34.6873729, 135.5258584, 52.7f, 44.78f, sink = 4f),
        Place("kansai-kyoto-toji-pagoda", 34.9798715, 135.7487227, 55f, 20.4f, sink = 0.5f),
        Place("kansai-kiyomizu-dera", 34.9950009, 135.7844481, 27.479998f, 226.55f, sink = 17.12f),
        Place("kansai-fushimi-inari", 34.9669497, 135.7734036, 23.140001f, 412.04f, sink = 15.26f),
        Place("jp-station-kyoto", 34.9853914, 135.7586214, 67.88f, 509.63f),
        Place("fukuoka-tower", 33.5933009, 130.351582, 234f, 44.35f),
        Place("fukuoka-dome", 33.5951002, 130.3621342, 84.25f, 309.37f, sink = 2.65f),
        Place("hakata-station", 33.5895973, 130.4203736, 61f, 467.95f, east = 5.81f, north = 30.2f, sink = 2.5f),
        Place("kumamoto-castle-keep", 32.8061654, 130.7058497, 39.100002f, 64.56f, sink = 6.1f),
        Place("jp-landmark-huis-ten-bosch", 33.0847081, 129.7859099, 107.15f, 137.4f, sink = 3f),
        Place("oita-beppu-tower", 33.2817106, 131.5059243, 100f, 24f, sink = 2f),
        Place("jp-station-kagoshima-chuo", 31.5841424, 130.5417289, 91f, 355.16f),
        Place("yamaguchi-kaikyo-yume-tower", 33.9498014, 130.9297391, 153f, 29.19f, sink = 1.5f),
        Place("jp-castles-kokura", 33.8844951, 130.8741605, 32.85f, 57.55f),
        Place("nagasaki-oura-church", 32.7341462, 129.8701396, 21.55f, 31.8f, sink = 4.2f),
        Place("hk-peak-tower", 22.2712286, 114.1499858, 28.5f, 71.02f, sink = 14.5f),
        Place("hk-m-plus", 22.300831, 114.159151, 66f, 140.44f),
        Place("hk-observation-wheel", 22.2852905, 114.1617702, 63.15f, 58.12f, sink = 2.5f),
        Place("hk-tiantan-buddha", 22.2543115, 113.9053546, 42.940002f, 130.45f, sink = 24.18f),
        Place("hk-palace-museum", 22.301573, 114.155048, 45f, 96.8f),
        Place("hk-wong-tai-sin", 22.3428742, 114.1936438, 17.99f, 143.2f, sink = 5.25f),
        Place("hk-chi-lin-nunnery", 22.3400245, 114.2047979, 28.980001f, 218.14f, sink = 5.92f),
        Place("hk-che-kung-temple", 22.3734256, 114.1829102, 10.249999f, 83.87f, baseHeight = 15f, sink = 14.8f),
        Place("hk-kai-tak-stadium", 22.3222132, 114.1973556, 55f, 280.8f),
        Place("hk-west-kowloon-station", 22.3040822, 114.1656011, 27f, 203.06f),
        Place("rovaniemi-candle-bridge", 66.5029052, 25.7422479, 54.5f, 301.76f),
        Place("rovaniemi-church", 66.4946115, 25.7287903, 53.7f, 56.83f),
        Place("fi-landmark-rovaniemi-ounasvaara-ski-jump", 66.50567051, 25.78116496, 52.399998f, 129.62f, sink = 15.7f),
        Place("rovaniemi-arctic-village", 66.54364535, 25.84697142, 29f, 164.29f, baseHeight = 163.26f, sink = 4f),
        Place("fi-landmark-rovaniemi-pilke", 66.50752451, 25.72468488, 18.87f, 81.09f, sink = 9f),
        Place("fi-landmark-rovaniemi-aalto-center", 66.49671602, 25.72284222, 20.27f, 295.96f, sink = 2.35f),
        Place("rovaniemi-glass-gallery", 66.50806417, 25.72682106, 17.720001f, 180.6f, sink = 3.9f),
        Place("fi-landmark-rovaniemi-korundi", 66.5010079, 25.71855171, 13.8f, 122.02f, sink = 1.05f),
        Place("fi-landmark-kemijarvi-church", 66.71543389, 27.43970889, 53.06f, 141.36f, sink = 4.35f),
    )

    fun place(landmarkID: String): Place? = places.firstOrNull { it.id == landmarkID }

    /**
     * The postcards' landmarks on the map [bounds] laid on the Earth by [frame], in the scene of
     * [space], on its [ground].
     */
    fun landmarks(
        frame: RealTrainMotionEngine.WorldFrame,
        bounds: CatalogWorldBounds,
        space: Map3DFollowEngine.Space,
        ground: Map3DBuildingInspectionEngine.Ground,
    ): List<Sight.Landmark> {
        val region = RealTrainMotionEngine.WorldRegion.ofBounds(bounds)
        return places.mapNotNull { place ->
            val at = frame.worldPosition(place.latitude, place.longitude)
            if (at.x !in region.minX..region.maxX || at.y !in region.minY..region.maxY) return@mapNotNull null
            val x = ((at.x - space.originX) / METRE).toFloat() + place.east
            val z = ((at.y - space.originY) / METRE).toFloat() - place.north
            Sight.Landmark.of(place.id, Point(x, most(ground.height(x, z), place.baseHeight), z), place.height, place.width)
        }
    }
}
