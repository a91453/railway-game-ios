package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.SpecialKind
import kotlin.math.sqrt

/**
 * Decision 2343: what drives on each place's streets, in one table, a 1:1 port
 * of iOS's `Map3DTrafficMix` (decision 2336). [Map3DStreetLifeEngine] draws each
 * vehicle by it.
 */
internal object Map3DTrafficMixEngine {
    /** A kind of street vehicle, as the table counts it. */
    enum class TrafficKind(val swiftName: String) {
        SCOOTER("scooter"),
        TAXI("taxi"),
        SALOON("saloon"),

        /** Japan's tall-box kei wagon, one of its cars. */
        KEI_WAGON("keiWagon"),
        SUV("suv"),
        VAN("van"),

        /** Japan's kei truck, one of its light goods vehicles. */
        KEI_TRUCK("keiTruck"),

        /** Hong Kong's minibus. */
        MINIBUS("minibus"),

        /** A lorry (大型貨車). */
        HEAVY_TRUCK("heavyTruck"),
        BUS("bus"),
    }

    /** Whose traffic a street has: its [region]'s side of the road and paints, its own lorry and its [mix]. */
    enum class TrafficArea(val region: StreetRegion, val heavyTruck: SpecialKind, val mix: TrafficMix) {
        TAIPEI(
            StreetRegion.TAIWAN, SpecialKind.HEAVY_TRUCK_TAIWAN,
            TrafficMix(
                TrafficKind.SCOOTER to 46f, TrafficKind.TAXI to 7f, TrafficKind.SALOON to 21f, TrafficKind.SUV to 14f, TrafficKind.VAN to 7f,
                TrafficKind.HEAVY_TRUCK to 2f, TrafficKind.BUS to 3f,
            ),
        ),

        /** The rest of Taiwan. */
        TAIWAN(
            StreetRegion.TAIWAN, SpecialKind.HEAVY_TRUCK_TAIWAN,
            TrafficMix(
                TrafficKind.SCOOTER to 57f, TrafficKind.TAXI to 2f, TrafficKind.SALOON to 17f, TrafficKind.SUV to 13f, TrafficKind.VAN to 7f,
                TrafficKind.HEAVY_TRUCK to 2f, TrafficKind.BUS to 2f,
            ),
        ),

        /** Osaka, Kyoto and Kobe: cars 44, the kei wagons 15 of them; vans and light trucks 18, the kei trucks 10 of them. */
        KANSAI(
            StreetRegion.JAPAN, SpecialKind.HEAVY_TRUCK_JAPAN,
            TrafficMix(
                TrafficKind.SCOOTER to 3f, TrafficKind.TAXI to 6f, TrafficKind.SALOON to 29f, TrafficKind.KEI_WAGON to 15f, TrafficKind.SUV to 14f,
                TrafficKind.VAN to 8f, TrafficKind.KEI_TRUCK to 10f, TrafficKind.HEAVY_TRUCK to 12f, TrafficKind.BUS to 3f,
            ),
        ),

        /** Cars 46, the kei wagons 22 of them; vans and light trucks 19, the kei trucks 12 of them. */
        KYUSHU(
            StreetRegion.JAPAN, SpecialKind.HEAVY_TRUCK_JAPAN,
            TrafficMix(
                TrafficKind.SCOOTER to 3f, TrafficKind.TAXI to 3f, TrafficKind.SALOON to 24f, TrafficKind.KEI_WAGON to 22f, TrafficKind.SUV to 14f,
                TrafficKind.VAN to 7f, TrafficKind.KEI_TRUCK to 12f, TrafficKind.HEAVY_TRUCK to 13f, TrafficKind.BUS to 2f,
            ),
        ),

        /** Vans, light trucks and minibuses 17, the minibuses 1.5 of them. */
        HONG_KONG(
            StreetRegion.HONG_KONG, SpecialKind.HEAVY_TRUCK_HONG_KONG,
            TrafficMix(
                TrafficKind.SCOOTER to 4f, TrafficKind.TAXI to 17f, TrafficKind.SALOON to 38f, TrafficKind.SUV to 15f, TrafficKind.VAN to 15.5f,
                TrafficKind.MINIBUS to 1.5f, TrafficKind.HEAVY_TRUCK to 3f, TrafficKind.BUS to 6f,
            ),
        ),

        /** Rovaniemi, and its months without snow on the roads ([isFinnishSummer]). */
        FINLAND(
            StreetRegion.FINLAND, SpecialKind.HEAVY_TRUCK_FINLAND,
            TrafficMix(
                TrafficKind.TAXI to 3f, TrafficKind.SALOON to 48f, TrafficKind.SUV to 30f, TrafficKind.VAN to 11f, TrafficKind.HEAVY_TRUCK to 6f,
                TrafficKind.BUS to 2f,
            ),
        ),
        FINLAND_SUMMER(
            StreetRegion.FINLAND, SpecialKind.HEAVY_TRUCK_FINLAND,
            TrafficMix(
                TrafficKind.SCOOTER to 2f, TrafficKind.TAXI to 3f, TrafficKind.SALOON to 46f, TrafficKind.SUV to 30f, TrafficKind.VAN to 11f,
                TrafficKind.HEAVY_TRUCK to 6f, TrafficKind.BUS to 2f,
            ),
        ),
        ;

        /** Whether a second scooter rides beside a lone one, and some carry two: Taiwan's. */
        val ridesBeside: Boolean get() = region == StreetRegion.TAIWAN

        companion object {
            /** The area of a map of [region] anchored at [longitudeE7] ten-millionths of a degree, in [isSummer] or not. */
            fun of(region: StreetRegion, isTaipei: Boolean, longitudeE7: Long, isSummer: Boolean): TrafficArea = when (region) {
                StreetRegion.TAIWAN -> if (isTaipei) TAIPEI else TAIWAN
                StreetRegion.JAPAN -> if (longitudeE7 / 10_000_000.0 >= RailDiscoveryEngine.JAPAN_EAST_OF_KYUSHU) KANSAI else KYUSHU
                StreetRegion.HONG_KONG -> HONG_KONG
                StreetRegion.FINLAND -> if (isSummer) FINLAND_SUMMER else FINLAND
            }

            /** May to September: the months motorcycles are out in Lapland. */
            fun isFinnishSummer(month: Int): Boolean = month in 5..9
        }
    }

    /**
     * The drawn vehicles of a main street by kind, in hundredths of them all, the buses and the scooters riding beside
     * another counted. A road no bus or no scooter uses has the others in the same proportions.
     */
    class TrafficMix(vararg val shares: Pair<TrafficKind, Float>) {
        /** A kind, and how far into its share the draw lies, 0 to 1. */
        class Drawn(val kind: TrafficKind, val within: Float)

        fun percent(kind: TrafficKind): Float = shares.firstOrNull { it.first == kind }?.second ?: 0f

        private fun weight(share: Pair<TrafficKind, Float>, scooters: Boolean, beside: Float): Float = when (share.first) {
            TrafficKind.BUS -> 0f
            TrafficKind.SCOOTER -> if (scooters) share.second / (1 + beside) else 0f
            else -> share.second
        }

        /**
         * What a place that is no bus's holds, by a draw [pick] from 0 to 1. A scooter's place draws [beside] more on
         * average, so it is given that many fewer.
         */
        fun vehicle(pick: Float, scooters: Boolean, beside: Float): Drawn {
            var all = 0f
            for (share in shares) all += weight(share, scooters, beside)
            var left = pick * all
            for (share in shares) {
                val weight = weight(share, scooters, beside)
                if (left < weight) return Drawn(share.first, left / weight)
                left -= weight
            }
            return Drawn(TrafficKind.SALOON, 0f)
        }

        /**
         * How low a place's bus draw must be for a bus on a road buses run on, so that, with none right behind another,
         * the buses are their share of the drawn vehicles.
         */
        fun busDraw(scooters: Boolean, beside: Float): Float {
            val riders = if (scooters) percent(TrafficKind.SCOOTER) else 0f
            val all = if (scooters) 100f else 100 - percent(TrafficKind.SCOOTER)
            // The places for every hundred vehicles drawn.
            val places = all - riders * beside / (1 + beside)
            val share = percent(TrafficKind.BUS) / places
            return (1 - sqrt(1 - 4 * share)) / 2
        }
    }
}
