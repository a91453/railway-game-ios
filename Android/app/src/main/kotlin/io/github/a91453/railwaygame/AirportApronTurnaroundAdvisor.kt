package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailAirportApronRegistry as Registry
import io.github.a91453.railwaygame.RailAirportApronTurnaroundEngine as Engine

/**
 * Decision 1630: the air routes page's card of aircraft stands and
 * turnarounds, a port of iOS
 * `Sources/GamePresentation/AirportApronTurnaroundAdvisor.swift` on the
 * decision 1568 engine ([RailAirportApronTurnaroundEngine]). For each
 * airport of the map (both Taoyuan terminals as one apron) it estimates,
 * from the largest aircraft serving it, the least time from landing to
 * pushback, what the adjacent stand may still take, and how many mapped
 * stands are left overnight for the company's home fleet.
 *
 * Pure Kotlin: the caller hands in a snapshot of the world's airports and
 * air routes ([ApronAirport], [ApronAirRoute]), the map's region (iOS
 * `RailDiscoveryRegion.detect`; `null` outside every region) and the mapped
 * stand counts ([standCounts]); nothing here reads or changes GameCore.
 * iOS's cancellation checks are dropped: the card is computed in one call.
 */

/**
 * GameCore's `AircraftSize`: the seats it holds one way and the shortest
 * runway it lands on and takes off from (decision 1277).
 */
enum class ApronAircraftSize(val raw: String, val seats: Long, val minimumRunwayMetres: Long) {
    /** Nineteen seats, the islands' small propeller aircraft. */
    COMMUTER("commuter", 19, 0),

    /** Seventy seats, a regional turboprop. */
    REGIONAL("regional", 70, 1_200),

    /** A narrow-body jet. */
    NARROW_BODY("narrowBody", 186, 1_800),

    /** A wide-body jet. */
    WIDE_BODY("wideBody", 440, 2_500),
    ;

    /** iOS `AircraftSize.name(in:)`, with the Japanese of the translation table. */
    fun name(language: AdvisorLanguage): String = when (this) {
        COMMUTER -> language.pick("19-seat commuter", "十九座小飛機", "19席のコミューター機")
        REGIONAL -> language.pick("70-seat turboprop", "七十座螺旋槳", "70席のターボプロップ機")
        NARROW_BODY -> language.pick("Narrow-body jet", "窄體客機", "ナローボディ機")
        WIDE_BODY -> language.pick("Wide-body jet", "廣體客機", "ワイドボディ機")
    }
}

/**
 * The fields of a GameCore `Airport` the advisor reads.
 *
 * @property name the airport's Chinese name (`Airport.name`).
 * @property englishName `Airport.englishName`.
 * @property japaneseName the Japanese iOS shows for [englishName] (its
 *   translation table's entry, or [englishName] itself when it has none).
 * @property catalogKey the key of the airport catalogue's place named [name]
 *   (iOS `AirportCatalog.place(named:)?.key`, such as "tpe1", "tsa"), or
 *   `null` when the catalogue has no place of that name.
 * @property longestRunwayMetres `null` when unknown: then every size lands.
 */
data class ApronAirport(
    val id: Int,
    val name: String,
    val englishName: String,
    val japaneseName: String = englishName,
    val catalogKey: String? = null,
    val firstHour: Int = 0,
    val lastHour: Int = 24,
    val longestRunwayMetres: Long? = null,
) {
    /** GameCore's `Airport.takes(_:)`: whether its runway is long enough for [size]. */
    fun takes(size: ApronAircraftSize): Boolean = longestRunwayMetres?.let { it >= size.minimumRunwayMetres } ?: true
}

/** The fields of a GameCore `AirRoute` the advisor reads. */
data class ApronAirRoute(
    /** The id of the airport it flies from. */
    val airport: Int,
    /** The id of the map's airport at its far end, if it has one. */
    val farAirport: Int?,
    val aircraft: Int,
    val size: ApronAircraftSize,
)

/** One airfield of the mapped airfields (iOS `RealAirfields`' field): its IATA code and how many stands it maps. */
data class ApronAirfieldStands(val iata: String, val standCount: Int)

class AirportApronTurnaroundAdvisor private constructor(
    private val airports: List<ApronAirport>,
    private val routes: List<ApronAirRoute>,
    private val region: AdvisorRailRegion?,
    private val language: AdvisorLanguage,
) {
    data class Card(
        val title: String,
        val rows: List<Row>,
        val more: String,
        val note: String,
    )

    data class Row(
        val id: Int,
        val name: String,
        val turnaround: String,
        val adjacent: String,
        val capacity: String,
        val profile: String,
        val size: ApronAircraftSize,
        val code: RailAirportApronCode?,
        val lock: RailAirportApronLock?,
        val minimumSec: Long,
        val basedAircraft: Int,
        val overnightMargin: Int?,
    ) {
        val blocked: Boolean get() = lock == RailAirportApronLock.Blocked
        val shortfall: Boolean get() = (overnightMargin ?: 0) < 0
    }

    companion object {
        /** The advisor for the world's airports, or `null` when the world has none (an old route alone shows nothing). */
        fun create(
            airports: List<ApronAirport>,
            routes: List<ApronAirRoute>,
            region: AdvisorRailRegion?,
            language: AdvisorLanguage,
        ): AirportApronTurnaroundAdvisor? {
            if (airports.isEmpty()) return null
            return AirportApronTurnaroundAdvisor(airports.toList(), routes.toList(), region, language)
        }

        /**
         * A mapped parking position is a nominal stand, not a live vacancy.
         * Empty or missing geometry says nothing about an airport's capacity:
         * an airfield with no stand is left out; a later field of the same
         * code replaces an earlier one, as iOS's dictionary does.
         */
        fun standCounts(fields: List<ApronAirfieldStands>?): Map<String, Int> {
            val counts = LinkedHashMap<String, Int>()
            for (field in fields.orEmpty()) {
                if (field.standCount > 0) counts[field.iata] = field.standCount
            }
            return counts
        }

        private fun airportKey(airport: ApronAirport): String {
            val key = airport.catalogKey
            if (key != null) return if (key.startsWith("tpe")) "TPE" else key.uppercase()
            val match = Registry.airports.firstOrNull {
                it.title == airport.name || it.code == airport.name || it.code == airport.englishName
            }
            if (match != null) return match.code
            return "#${airport.id}"
        }

        /** The registry airport an airport outside the registry borrows its times from. */
        fun reference(region: AdvisorRailRegion?, airport: ApronAirport): String = when (region) {
            AdvisorRailRegion.HONG_KONG -> "HKG"
            AdvisorRailRegion.KANSAI -> "KIX"
            AdvisorRailRegion.KYUSHU -> "FUK"
            AdvisorRailRegion.TAIWAN, AdvisorRailRegion.ROVANIEMI, null ->
                if (airport.firstHour == 0 && airport.lastHour == 24) "TPE" else "TSA"
        }

        /**
         * The same representative spans as iOS's Map3DAircraftStudies, in mm.
         * The commuter falls below the lower bound of decision 1568.
         */
        private fun wingspan(size: ApronAircraftSize): Long? = when (size) {
            ApronAircraftSize.COMMUTER -> 16_970
            ApronAircraftSize.REGIONAL -> 27_050
            ApronAircraftSize.NARROW_BODY -> Registry.aircraftType("A20N")?.wingspanMm
            ApronAircraftSize.WIDE_BODY -> Registry.aircraftType("A359")?.wingspanMm
        }

        /**
         * Sample adjacent pairs from 1568 (C01, C02, C04 and C03's C6).
         * Airports without a pair use the same compact layout as C6.
         */
        private fun neighbor(profile: String): Pair<Long, RailAirportApronCode> = when (profile) {
            "HKG" -> 62L to RailAirportApronCode.CODE_E
            "KIX" -> 60L to RailAirportApronCode.CODE_E
            "NGO" -> 56L to RailAirportApronCode.CODE_E
            else -> 45L to RailAirportApronCode.CODE_C
        }
    }

    fun card(standCounts: Map<String, Int>): Card {
        // Both Taoyuan terminals share one apron. Keep distinct scenario
        // airports separate even when they use the same regional profile.
        val groups = airports.groupBy { airportKey(it) }
        val active = mutableListOf<Row>()
        val previews = mutableListOf<Row>()
        for (airport in airports) {
            val key = airportKey(airport)
            val terminals = groups[key] ?: continue
            if (terminals.firstOrNull()?.id != airport.id) continue
            val ids = terminals.map { it.id }.toSet()
            val serving = routes.filter { it.airport in ids || (it.farAirport?.let { far -> far in ids } == true) }
            val based = serving.fold(0) { sum, route -> sum + if (route.airport in ids) route.aircraft else 0 }
            val largest = serving.map { it.size }.maxByOrNull { it.seats }
            val size = largest
                ?: listOf(ApronAircraftSize.NARROW_BODY, ApronAircraftSize.REGIONAL).firstOrNull { airport.takes(it) }
                ?: ApronAircraftSize.COMMUTER
            val profile = Registry.airport(key) ?: Registry.airport(reference(region, airport))
            val span = wingspan(size)
            if (profile == null || span == null) continue
            val name = when (key) {
                "TPE" -> language.pick("Taoyuan Airport", "桃園機場", "桃園空港")
                "NGO" -> language.pick("Chubu Centrair International Airport", "中部國際機場", "中部国際空港")
                else -> if (airport.englishName.isEmpty()) {
                    airport.name
                } else {
                    language.pick(airport.englishName, airport.name, airport.japaneseName)
                }
            }
            val row = makeRow(
                id = airport.id, name = name, profile = profile, size = size, span = span,
                preview = largest == null, stands = standCounts[key], based = based,
            )
            if (largest == null) previews.add(row) else active.add(row)
        }
        return Card(
            title = language.pick("Aircraft stands and turnaround", "停機位與航機折返整備", "駐機スポットと折り返し整備"),
            rows = active + previews,
            more = language.pick("Other airports", "其他機場", "その他の空港"),
            note = language.pick(
                "Estimates use the largest aircraft serving each airport. Overnight parking assumes your fleet returns to its home airport.",
                "依各機場最大機型試算。過夜裕度假設你的機隊全數回到出發機場停放。",
                "各空港に就航する最大の機材で試算します。夜間は自社の全機が出発空港に戻って駐機する想定です。",
            ),
        )
    }

    private fun makeRow(
        id: Int,
        name: String,
        profile: RailAirportApronAirport,
        size: ApronAircraftSize,
        span: Long,
        preview: Boolean,
        stands: Int?,
        based: Int,
    ): Row {
        val code = Engine.code(span)
        val (metres, envelope) = neighbor(profile.code)
        val lock = code?.let { Engine.lock(metres * 1_000, span, envelope) }
        val seconds = profile.taxiInSec + Engine.groundSec(profile, Engine.body(span))
        val minutes = Engine.ceilDiv(seconds, Registry.SECONDS_PER_MINUTE)
        val aircraft = size.name(language)
        val label = if (preview) language.pick("Example · $aircraft", "範例 · $aircraft", "例 · $aircraft") else aircraft
        val grade = code?.let { "ICAO " + it.raw.takeLast(1) } ?: language.pick("Below ICAO C", "低於 ICAO C 級", "ICAOコードC未満")
        val time = language.pick(
            "At least $minutes min from landing to pushback (based on ${profile.code})",
            "落地至後推至少 $minutes 分鐘（參考 ${profile.code}）",
            "着陸からプッシュバックまで最短${minutes}分（${profile.code}を参考）",
        )
        val margin = stands?.let { it - based }
        return Row(
            id = id, name = name, turnaround = "$label · $grade\n$time",
            adjacent = adjacentText(lock, metres), capacity = capacityText(stands, based, margin),
            profile = profile.code, size = size, code = code, lock = lock, minimumSec = seconds,
            basedAircraft = based, overnightMargin = margin,
        )
    }

    private fun adjacentText(lock: RailAirportApronLock?, metres: Long): String = when (lock) {
        RailAirportApronLock.Clear -> language.pick(
            "At $metres m the adjacent stand is unrestricted.",
            "相距 $metres 公尺，鄰位可照常使用。",
            "間隔が$metres mなら、隣のスポットに制限はありません。",
        )
        is RailAirportApronLock.Cap -> {
            val mm = lock.mm
            val limit = "${mm / 1_000}." + (1_000 + mm % 1_000).toString().drop(1)
            language.pick(
                "At $metres m the adjacent stand takes wingspans up to $limit m.",
                "相距 $metres 公尺，鄰位限翼展 $limit 公尺以內。",
                "間隔が$metres mなら、隣のスポットは翼幅$limit m以下の機材に限ります。",
            )
        }
        RailAirportApronLock.Blocked -> language.pick(
            "At $metres m the adjacent stand must stay empty.",
            "相距 $metres 公尺，鄰位須留空。",
            "間隔が$metres mなら、隣のスポットは空けておく必要があります。",
        )
        null -> language.pick(
            "No adjacent stand estimate for this size.",
            "此機型沒有鄰位限制試算。",
            "この機材では隣のスポットの制限を試算できません。",
        )
    }

    private fun capacityText(stands: Int?, based: Int, margin: Int?): String {
        if (stands == null || margin == null) {
            return language.pick(
                "Home fleet $based · Stand capacity unknown",
                "駐場 $based 架 · 機位容量不詳",
                "配備機材${based}機 · スポット数不明",
            )
        }
        val total = language.pick(
            "Mapped stands $stands · Home fleet $based",
            "圖上機位 $stands 個 · 駐場 $based 架",
            "地図上のスポット数$stands · 配備機材${based}機",
        )
        val overnight = if (margin < 0) {
            language.pick("Overnight stand shortage · ${-margin}", "過夜缺 ${-margin} 個機位", "夜間駐機は${-margin}機分不足")
        } else {
            language.pick("Overnight stands left · $margin", "過夜剩 $margin 個機位", "夜間駐機の空きは${margin}機分")
        }
        return "$total\n$overnight"
    }
}
