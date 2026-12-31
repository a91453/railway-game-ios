package io.github.a91453.railwaygame

import kotlin.math.abs

/**
 * The Kyushu Shinkansen's real unreserved fares (`KyushuShinkansenFares.swift`): JR Kyushu's base
 * fare and express charge of 2025-04-01, at 1 TWD = 4.8 JPY.
 */
internal object KyushuShinkansenFaresEngine {
    /** Hakata to Kagoshima-Chuo, with tenths of an operating kilometre from Hakata. */
    private data class Station(val chinese: String, val english: String, val tenths: Int)

    private val stations = listOf(
        Station("博多", "Hakata", 0), Station("新鳥栖", "Shin-Tosu", 286), Station("久留米", "Kurume", 357),
        Station("筑後船小屋", "Chikugo-Funagoya", 515), Station("新大牟田", "Shin-Omuta", 693), Station("新玉名", "Shin-Tamana", 904),
        Station("熊本", "Kumamoto", 1184), Station("新八代", "Shin-Yatsushiro", 1513), Station("新水俁", "Shin-Minamata", 1941),
        Station("出水", "Izumi", 2101), Station("川內", "Sendai", 2428), Station("鹿兒島中央", "Kagoshima-Chuo", 2889),
    )

    /** The most kilometres each base fare goes for, and the yen. */
    private val base = listOf(
        3 to 200L, 10 to 250L, 15 to 340L, 20 to 460L, 25 to 560L, 30 to 660L, 35 to 760L, 40 to 870L, 45 to 970L, 50 to 1090L,
        60 to 1300L, 70 to 1510L, 80 to 1730L, 90 to 1940L, 100 to 2130L, 120 to 2420L, 140 to 2860L, 160 to 3300L, 180 to 3740L,
        200 to 4180L, 220 to 4510L, 240 to 4950L, 260 to 5390L, 280 to 5830L,
    )
    private val express = listOf(50 to 1390L, 100 to 2010L, 150 to 2890L, 200 to 3700L, 250 to 4430L)

    private fun kilometres(a: Int, b: Int) = (abs(stations[b].tenths - stations[a].tenths) + 9) / 10

    fun yen(a: Int, b: Int): Long {
        if (a == b) return 0
        val km = kilometres(a, b)
        val charge = when (minOf(a, b) to maxOf(a, b)) {
            0 to 1, 0 to 2, 6 to 7, 10 to 11 -> 870L
            0 to 3 -> 1390L
            0 to 7 -> 2890L
            else -> express.firstOrNull { km <= it.first }?.second ?: 5150L
        }
        return (base.firstOrNull { km <= it.first }?.second ?: 6270L) + charge
    }

    fun money(yen: Long) = Money(maxOf(1L, (yen * 5 + 12) / 24) * 100)

    /** A fare by the stations' names, Chinese or English; `null` where one is not the Kyushu Shinkansen's. */
    fun fare(a: String, b: String): Money? {
        val from = index(a) ?: return null
        val to = index(b) ?: return null
        return if (from == to) null else money(yen(from, to))
    }

    private fun index(name: String) = stations.indexOfFirst { it.chinese == name || it.english == name }.takeIf { it >= 0 }

    /** The fares of the pairs of its stations [world] has, over those the table held for them. */
    fun apply(world: GameWorldEngine.GameWorld): GameErrorOutcome<Unit> {
        val present = sortedMapOf<Int, Long>()
        for (station in world.stations) if (!station.isDepot) index(station.name)?.let { present.putIfAbsent(it, station.id.rawValue) }
        if (present.size < 2) return GameErrorOutcome.Done(Unit)
        val fares = world.accounts.highSpeedFares.associateBy { it.key }.toMutableMap()
        val pairs = present.entries.toList()
        for ((i, a) in pairs.withIndex()) for (b in pairs.drop(i + 1)) {
            val key = HighSpeedFare.Key.of(a.value, b.value)
            fares[key] = HighSpeedFare(key.from, key.to, money(yen(a.key, b.key)))
        }
        val table = fares.values.sortedBy { it.key }
        if (!HighSpeedFare.isTable(table)) return GameErrorOutcome.Refused(GameError.InvalidFareRules)
        world.accounts = world.accounts.copy(highSpeedFares = table)
        return GameErrorOutcome.Done(Unit)
    }
}
