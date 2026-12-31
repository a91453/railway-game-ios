package io.github.a91453.railwaygame

/*
 * Decision 2187 (iOS decisions 162, 1003, 1004 and 1013): the weather, the
 * typhoons, the fuel price, the roadwork and the car-free days, a 1:1 port of
 * GameCore's `Passenger/Weather.swift`. Every draw names its day, year or
 * month, so any day is worked out from the seed alone and nothing is stored.
 *
 * iOS's `Disruptions` is decision 2149's [HolidayDisruptions]; everything here
 * is nested in [WeatherEngine], so the package gains one name. The calendar is
 * [GameCalendar] and the draws are [SeedDraw]: no date, locale or time zone of
 * the platform is asked.
 *
 * Pure values, whole numbers only. GameCore stays the one authority for a
 * world, and nothing in the app reads this yet. IDs are their raw values. Where
 * Swift traps on overflow this throws an [ArithmeticException]. Change iOS
 * first: the tests read the Swift source and compare every table with it.
 */

/** The rules of the weather and of the other disruptions drawn from a seed. */
internal object WeatherEngine {
    /** A day's weather (iOS `Weather`), with what it takes off the network's demand at the standard level, in thousandths. */
    enum class Weather(override val rawValue: String, val drop: Long) : MultiRegionRawValue {
        CLEAR("clear", 0L),
        RAIN("rain", 100L),
        THUNDERSTORM("thunderstorm", 200L),
    }

    /** A typhoon: announced days before it comes, it cuts the demand of every station within its radius while it lasts. */
    data class Typhoon(
        /** The day it is announced, the first day it blows and the day after its last. */
        val announced: Long,
        val start: Long,
        val end: Long,
        val centre: CatalogPlanPoint,
        /** How far from [centre] a station is hit, in world units. */
        val radius: Long,
        /** What it takes off a station's demand, in thousandths, at the world's level. */
        val drop: Long,
    ) {
        fun isActive(day: Long): Boolean = day in start..<end

        fun covers(point: CatalogPlanPoint): Boolean {
            val dx = Math.subtractExact(point.x, centre.x)
            val dy = Math.subtractExact(point.y, centre.y)
            return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy)) <= Math.multiplyExact(radius, radius)
        }
    }

    /** A spell of dearer or cheaper fuel: up to the day before [end], a day's energy costs [index] thousandths of its own. */
    data class FuelSpell(val start: Long, val end: Long, val index: Long) {
        fun isActive(day: Long): Boolean = day in start..<end
    }

    /** A spell of roadwork, which sends road commuters to the rails. */
    data class RoadCongestionSpell(
        val announced: Long,
        val start: Long,
        val end: Long,
        /** Extra rail demand pushed off the roads, in thousandths. */
        val railBoost: Long,
        /** Extra bus operating cost, in thousandths. */
        val busCostBump: Long,
    ) {
        fun isActive(day: Long): Boolean = day in start..<end
    }

    /** A car-free, public-transit day or two. */
    data class CarFreeDaySpell(
        val announced: Long,
        val start: Long,
        val end: Long,
        /** Extra public-transit demand across the network, in thousandths. */
        val demandBoost: Long,
        /** Percentage points added to qualifying bus operating subsidies. */
        val subsidyBonusPercent: Long,
    ) {
        fun isActive(day: Long): Boolean = day in start..<end
    }

    /** A month's chance of rain and of a thunderstorm on a day, in thousandths. */
    data class MonthChance(val rain: Long, val storm: Long)

    /** A weather station: where it is, in ten-millionths of a degree, and its twelve months. */
    data class WeatherStation(val name: String, val latitude: Long, val longitude: Long, val months: List<MonthChance>)

    /** No weather, typhoon or fuel spell in a game's first days. */
    const val CALM_DAYS: Long = 30L

    /** The fuel price stays as it is for the first six weeks. */
    const val FUEL_CALM_DAYS: Long = 42L

    /** The typhoon season: days of the year, from 30 June to 27 October. */
    val TYPHOON_SEASON: LongRange = 180L..299L

    /** A year has up to this many typhoons, each one [typhoonChance] likely. */
    const val TYPHOON_SLOTS: Int = 3

    /** The countries typhoons reach. */
    val TYPHOON_COUNTRIES: Set<String> = setOf("TW", "CN", "HK", "JP", "KR", "VN")

    /** Metres in a degree of latitude. */
    const val METRES_PER_DEGREE: Long = 111_320L

    // region Tables

    private fun months(vararg chances: Pair<Int, Int>): List<MonthChance> =
        chances.map { (rain, storm) -> MonthChance(rain.toLong(), storm.toLong()) }

    private fun station(name: String, latitude: Long, longitude: Long, vararg chances: Pair<Int, Int>) =
        WeatherStation(name, latitude, longitude, months(*chances))

    /** January to December of a map with no table of its own: a Taiwanese year. */
    val MONTHLY_RAIN: List<MonthChance> = months(
        250 to 0, 300 to 0, 300 to 20, 300 to 50, 450 to 80, 450 to 120,
        200 to 250, 200 to 250, 200 to 150, 200 to 30, 200 to 0, 200 to 0,
    )

    /** The months of the countries whose maps the game has outside Taiwan, from their weather offices' figures. */
    val COUNTRY_RAIN: Map<String, List<MonthChance>> = mapOf(
        "HK" to months(
            99 to 7, 132 to 21, 151 to 44, 154 to 104, 189 to 189, 270 to 271,
            253 to 257, 199 to 287, 213 to 169, 135 to 27, 106 to 6, 109 to 0,
        ),
        "JP" to months(
            271 to 29, 280 to 32, 274 to 52, 273 to 50, 235 to 42, 320 to 67,
            184 to 171, 126 to 190, 230 to 93, 193 to 26, 233 to 50, 242 to 32,
        ),
        "FI" to months(
            384 to 0, 365 to 0, 245 to 0, 260 to 0, 278 to 6, 257 to 63,
            232 to 123, 248 to 65, 306 to 17, 329 to 0, 420 to 0, 400 to 0,
        ),
    )

    /** The weather stations of each country whose weather differs from place to place: a place takes the nearest's months. */
    val WEATHER_STATIONS: Map<String, List<WeatherStation>> = mapOf(
        "TW" to listOf(
            station(
                "淡水", 251_670_000L, 1_214_330_000L,
                253 to 10, 288 to 11, 255 to 42, 248 to 63, 145 to 158, 0 to 340,
                0 to 306, 0 to 301, 109 to 210, 341 to 32, 323 to 3, 373 to 0,
            ),
            station(
                "臺北", 250_330_000L, 1_215_170_000L,
                248 to 10, 257 to 11, 284 to 42, 259 to 63, 197 to 158, 86 to 340,
                74 to 306, 90 to 301, 171 to 210, 334 to 32, 260 to 3, 323 to 0,
            ),
            station(
                "基隆", 251_500_000L, 1_218_000_000L,
                541 to 4, 531 to 20, 370 to 67, 287 to 124, 400 to 52, 244 to 130,
                136 to 111, 155 to 96, 270 to 111, 556 to 7, 577 to 4, 612 to 8,
            ),
            station(
                "花蓮", 239_830_000L, 1_216_000_000L,
                358 to 0, 350 to 8, 278 to 37, 286 to 58, 396 to 63, 258 to 86,
                166 to 85, 151 to 111, 227 to 69, 349 to 45, 363 to 0, 283 to 4,
            ),
            station(
                "蘇澳", 246_000_000L, 1_218_500_000L,
                508 to 5, 550 to 5, 419 to 22, 336 to 23, 384 to 71, 272 to 91,
                208 to 54, 140 to 89, 231 to 121, 585 to 53, 672 to 0, 663 to 0,
            ),
            station(
                "宜蘭", 247_500_000L, 1_217_830_000L,
                372 to 8, 385 to 28, 246 to 85, 230 to 100, 271 to 166, 141 to 240,
                57 to 197, 36 to 222, 153 to 203, 511 to 37, 551 to 12, 548 to 4,
            ),
            station(
                "澎湖", 235_000_000L, 1_195_000_000L,
                82 to 0, 78 to 28, 74 to 66, 44 to 104, 134 to 63, 177 to 82,
                142 to 48, 210 to 52, 39 to 50, 39 to 0, 74 to 0, 65 to 0,
            ),
            station(
                "臺南", 230_000_000L, 1_202_170_000L,
                54 to 7, 55 to 0, 68 to 29, 22 to 78, 36 to 154, 40 to 367,
                0 to 473, 0 to 473, 0 to 281, 18 to 39, 52 to 4, 65 to 0,
            ),
            station(
                "高雄", 226_330_000L, 1_202_830_000L,
                59 to 6, 71 to 0, 56 to 16, 36 to 60, 84 to 132, 121 to 290,
                5 to 400, 58 to 465, 0 to 273, 44 to 71, 52 to 7, 51 to 3,
            ),
            station(
                "嘉義", 235_000_000L, 1_204_500_000L,
                103 to 8, 67 to 20, 92 to 55, 67 to 77, 73 to 174, 171 to 299,
                55 to 486, 0 to 538, 0 to 350, 41 to 41, 52 to 0, 82 to 0,
            ),
            station(
                "臺中", 241_500_000L, 1_206_830_000L,
                108 to 10, 138 to 0, 138 to 52, 104 to 107, 130 to 142, 124 to 280,
                75 to 323, 118 to 319, 70 to 163, 58 to 10, 59 to 0, 90 to 3,
            ),
            station(
                "阿里山", 235_170_000L, 1_208_000_000L,
                199 to 5, 131 to 30, 182 to 58, 211 to 93, 437 to 140, 478 to 200,
                412 to 262, 516 to 226, 389 to 85, 224 to 27, 170 to 0, 171 to 5,
            ),
            station(
                "大武", 223_500_000L, 1_209_000_000L,
                262 to 0, 219 to 9, 217 to 20, 203 to 41, 226 to 71, 253 to 84,
                336 to 48, 394 to 79, 365 to 42, 333 to 8, 244 to 8, 208 to 0,
            ),
            station(
                "新竹", 248_180_000L, 1_209_390_000L,
                170 to 6, 209 to 35, 146 to 123, 139 to 131, 186 to 122, 124 to 157,
                1 to 196, 3 to 241, 102 to 142, 163 to 2, 148 to 4, 166 to 6,
            ),
            station(
                "恆春", 220_000_000L, 1_207_500_000L,
                111 to 4, 102 to 4, 43 to 11, 52 to 15, 206 to 56, 407 to 67,
                427 to 78, 517 to 89, 338 to 62, 239 to 19, 107 to 4, 72 to 0,
            ),
            station(
                "成功", 231_000_000L, 1_213_670_000L,
                337 to 4, 361 to 9, 341 to 17, 298 to 39, 399 to 67, 218 to 93,
                101 to 168, 201 to 118, 201 to 132, 401 to 43, 363 to 0, 369 to 0,
            ),
            station(
                "日月潭", 238_830_000L, 1_208_500_000L,
                154 to 18, 134 to 23, 146 to 80, 154 to 127, 126 to 340, 88 to 571,
                0 to 612, 69 to 522, 19 to 288, 33 to 82, 102 to 9, 151 to 0,
            ),
            station(
                "臺東", 227_500_000L, 1_211_500_000L,
                193 to 4, 177 to 4, 154 to 4, 175 to 58, 255 to 129, 150 to 150,
                202 to 85, 174 to 141, 157 to 121, 204 to 36, 185 to 4, 140 to 0,
            ),
            station(
                "梧棲", 242_500_000L, 1_205_170_000L,
                55 to 10, 82 to 0, 64 to 52, 93 to 107, 52 to 142, 0 to 280,
                0 to 323, 0 to 319, 29 to 163, 63 to 10, 50 to 0, 53 to 3,
            ),
        ),
        "JP" to listOf(
            station(
                "福岡", 335_830_000L, 1_303_830_000L,
                271 to 29, 280 to 32, 274 to 52, 273 to 50, 235 to 42, 320 to 67,
                184 to 171, 126 to 190, 230 to 93, 193 to 26, 233 to 50, 242 to 32,
            ),
            station(
                "佐賀", 332_670_000L, 1_303_000_000L,
                229 to 6, 252 to 21, 281 to 32, 263 to 47, 239 to 35, 360 to 60,
                216 to 171, 103 to 223, 203 to 97, 165 to 19, 210 to 37, 200 to 10,
            ),
            station(
                "長崎", 327_330_000L, 1_298_670_000L,
                271 to 19, 283 to 25, 284 to 42, 254 to 53, 259 to 35, 376 to 57,
                229 to 116, 164 to 155, 213 to 87, 152 to 35, 220 to 53, 233 to 32,
            ),
            station(
                "熊本", 328_170_000L, 1_307_000_000L,
                200 to 10, 251 to 25, 296 to 39, 260 to 53, 262 to 35, 377 to 93,
                181 to 216, 106 to 223, 207 to 103, 184 to 26, 210 to 33, 210 to 13,
            ),
        ),
    )

    /** [country]'s months: its own, or [MONTHLY_RAIN]. */
    fun monthlyRain(country: String): List<MonthChance> = COUNTRY_RAIN[country] ?: MONTHLY_RAIN

    // endregion

    // region What a seed draws (iOS `Disruptions`)

    /** How likely each of a year's typhoons is, in thousandths. */
    fun typhoonChance(level: HolidayDisruptionLevel): Long = if (level == HolidayDisruptionLevel.STANDARD) 500L else 250L

    /** The weather of game day [day] under the country's months: clear without a seed or in the first [CALM_DAYS]. */
    fun weather(disruptions: HolidayDisruptions, day: Long): Weather = weather(disruptions, day, monthlyRain(disruptions.country))

    /**
     * The weather of game day [day] under [months]' chances. The day's draw is
     * the same for every place on the map, so a wet day falls on the wettest
     * places first.
     */
    fun weather(disruptions: HolidayDisruptions, day: Long, months: List<MonthChance>): Weather {
        val seed = disruptions.seed
        if (seed == null || day < CALM_DAYS) return Weather.CLEAR
        val chances = months[GameCalendar.date(day).month - 1]
        val roll = SeedDraw(seed).roll("weather.$day", 0L..999L)
        return when {
            roll < chances.storm -> Weather.THUNDERSTORM
            roll < Math.addExact(chances.storm, chances.rain) -> Weather.RAIN
            else -> Weather.CLEAR
        }
    }

    /**
     * The typhoons of game year [year] in a world of [bounds], by start: none
     * without a seed or outside [TYPHOON_COUNTRIES], and none starting in the
     * first [CALM_DAYS].
     */
    fun typhoonsOfYear(disruptions: HolidayDisruptions, year: Long, bounds: CatalogWorldBounds): List<Typhoon> {
        val seed = disruptions.seed
        if (seed == null || disruptions.country !in TYPHOON_COUNTRIES) return emptyList()
        val draw = SeedDraw(seed)
        val first = GameCalendar.firstDay(year)
        val side = maxOf(bounds.width, bounds.height)
        return (0 until TYPHOON_SLOTS).mapNotNull { slot ->
            val key = "typhoon.$year.$slot"
            if (draw.roll("$key.comes", 0L..999L) >= typhoonChance(disruptions.level)) return@mapNotNull null
            val start = Math.addExact(first, draw.roll("$key.start", TYPHOON_SEASON))
            if (start < CALM_DAYS) return@mapNotNull null
            Typhoon(
                announced = Math.subtractExact(start, draw.roll("$key.notice", 1L..3L)),
                start = start,
                end = Math.addExact(start, draw.roll("$key.days", 1L..2L)),
                centre = CatalogPlanPoint(draw.roll("$key.x", 0L..bounds.width), draw.roll("$key.y", 0L..bounds.height)),
                radius = Math.multiplyExact(side, draw.roll("$key.radius", 300L..600L)) / 1_000L,
                drop = disruptions.level.scaled(800L),
            )
        }.sortedBy { it.start }
    }

    /**
     * The fuel spell of game day [day], or `null`: each 30 days after the first
     * six weeks may have one, 7 to 14 days long, dearer three times in five and
     * cheaper otherwise, half as far from 1 at the light level.
     */
    fun fuelSpell(disruptions: HolidayDisruptions, day: Long): FuelSpell? {
        val draw = SeedDraw(disruptions.seed ?: return null)
        val monthDays = 30L
        val month = CompanyAccounts.floorDivide(day, monthDays)
        val key = "fuel.$month"
        if (draw.roll("$key.comes", 0L..999L) >= 300L) return null
        val start = Math.addExact(Math.multiplyExact(month, monthDays), draw.roll("$key.start", 0L..15L))
        val end = Math.addExact(start, draw.roll("$key.days", 7L..14L))
        val index = draw.roll("$key.index", if (draw.roll("$key.up", 0L..4L) < 3L) 1_120L..1_320L else 880L..960L)
        val spell = FuelSpell(start, end, 1_000L + disruptions.level.scaled(index - 1_000L))
        return spell.takeIf { start >= FUEL_CALM_DAYS && it.isActive(day) }
    }

    /**
     * The roadwork of game day [day], or `null`: each 30 days after the first
     * [CALM_DAYS] have a 35 % chance of 2 to 4 days of it, announced 2 days ahead.
     */
    fun roadCongestion(disruptions: HolidayDisruptions, day: Long): RoadCongestionSpell? {
        val draw = SeedDraw(disruptions.seed ?: return null)
        val period = 30L
        val window = CompanyAccounts.floorDivide(day, period)
        val key = "roadwork.$window"
        if (draw.roll("$key.comes", 0L..999L) >= 350L) return null
        val start = Math.addExact(Math.multiplyExact(window, period), draw.roll("$key.start", 3L..24L))
        if (start < CALM_DAYS) return null
        return RoadCongestionSpell(
            announced = start - 2L,
            start = start,
            end = Math.addExact(start, draw.roll("$key.days", 2L..4L)),
            railBoost = disruptions.level.scaled(120L),
            busCostBump = disruptions.level.scaled(100L),
        ).takeIf { it.isActive(day) }
    }

    /**
     * The car-free days of game day [day], or `null`: each 45 days after the
     * first [CALM_DAYS] have a 30 % chance of 1 or 2, announced 3 days ahead.
     */
    fun carFreeDay(disruptions: HolidayDisruptions, day: Long): CarFreeDaySpell? {
        val draw = SeedDraw(disruptions.seed ?: return null)
        val period = 45L
        val window = CompanyAccounts.floorDivide(day, period)
        val key = "carfree.$window"
        if (draw.roll("$key.comes", 0L..999L) >= 300L) return null
        val start = Math.addExact(Math.multiplyExact(window, period), draw.roll("$key.start", 4L..38L))
        if (start < CALM_DAYS) return null
        return CarFreeDaySpell(
            announced = start - 3L,
            start = start,
            end = Math.addExact(start, draw.roll("$key.days", 1L..2L)),
            demandBoost = disruptions.level.scaled(180L),
            subsidyBonusPercent = maxOf(10L, disruptions.level.scaled(250L) / 10L),
        ).takeIf { it.isActive(day) }
    }

    // endregion

    // region The world's weather (iOS `GameWorld`)

    data class Station(val id: Long, val point: CatalogPlanPoint)

    /** The part of a `GameWorld` the weather reads. */
    data class World(
        /** `null` while the world has no disruptions. */
        val disruptions: HolidayDisruptions? = null,
        val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
        /** Where on the Earth the middle of [geoAnchorBounds], or of [bounds], is. */
        val geoAnchor: GeoAnchor? = null,
        val geoAnchorBounds: CatalogWorldBounds? = null,
        val stations: List<Station> = emptyList(),
        val now: GameTime = GameTime.ZERO,
        val transitDisruptions: Boolean = false,
    ) {
        internal val today: Long get() = OperationsEngine.dayIndex(now)
    }

    /** The world after a command, and whether its passenger plan has to be worked out again. */
    data class Change(val world: World, val invalidatesPassengerPlan: Boolean)

    /** Turns the roadwork and the car-free days on or off. Free. */
    fun setTransitDisruptions(world: World, enabled: Boolean): Change =
        if (enabled == world.transitDisruptions) Change(world, false) else Change(world.copy(transitDisruptions = enabled), true)

    /** The weather of game day [day]: the map's, at its anchor. */
    fun weather(world: World, day: Long): Weather = weather(world, day, weatherAnchorPoint(world))

    /**
     * The weather of game day [day] at [point]: under the months of the weather
     * station nearest it when the map's country has several, else the country's.
     */
    fun weather(world: World, day: Long, point: CatalogPlanPoint): Weather {
        val disruptions = world.disruptions ?: return Weather.CLEAR
        return weather(disruptions, day, weatherStation(world, point)?.months ?: monthlyRain(disruptions.country))
    }

    fun roadCongestion(world: World, day: Long): RoadCongestionSpell? =
        world.disruptions?.takeIf { world.transitDisruptions }?.let { roadCongestion(it, day) }

    fun carFreeDay(world: World, day: Long): CarFreeDaySpell? =
        world.disruptions?.takeIf { world.transitDisruptions }?.let { carFreeDay(it, day) }

    /** What the roadwork and the car-free days of [day] add to the rails' demand, in thousandths. */
    fun transitDisruptionDemandBoost(world: World, day: Long): Long =
        Math.addExact(roadCongestion(world, day)?.railBoost ?: 0L, carFreeDay(world, day)?.demandBoost ?: 0L)

    /** Whether the weather differs from place to place: a map of a real place in a country with several weather stations. */
    fun hasRegionalWeather(world: World): Boolean = world.geoAnchor != null && world.disruptions?.country in WEATHER_STATIONS

    /** The point the anchor is at. */
    fun weatherAnchorPoint(world: World): CatalogPlanPoint {
        val frame = world.geoAnchorBounds ?: world.bounds
        return CatalogPlanPoint(frame.width / 2L, frame.height / 2L)
    }

    /**
     * The weather station nearest [point], or `null` when the weather is the
     * same all over the map. Distances are in metres on the map's own scale
     * (true east–west at the anchor's latitude), compared squared; the first of
     * equally near ones.
     */
    fun weatherStation(world: World, point: CatalogPlanPoint): WeatherStation? {
        val anchor = world.geoAnchor ?: return null
        val stations = WEATHER_STATIONS[world.disruptions?.country] ?: return null
        val middle = weatherAnchorPoint(world)
        val east = Math.subtractExact(point.x, middle.x) / WorldCoordinate.UNITS_PER_METRE
        val north = Math.subtractExact(middle.y, point.y) / WorldCoordinate.UNITS_PER_METRE
        val cosine = cosineThousandths(anchor.latitude)
        return stations.minByOrNull { station ->
            val dy = Math.subtractExact(metres(station.latitude, anchor.latitude), north)
            val dx = Math.subtractExact(metres(station.longitude, anchor.longitude) * cosine / 1_000L, east)
            Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
        }
    }

    /** The metres from [anchor] to [place], both in ten-millionths of a degree, along a meridian. */
    private fun metres(place: Long, anchor: Long): Long =
        Math.multiplyExact(Math.subtractExact(place, anchor), METRES_PER_DEGREE) / 10_000_000L

    /** The cosine of [latitude] (ten-millionths of a degree) in thousandths, by Bhaskara's rule. */
    fun cosineThousandths(latitude: Long): Long {
        val hundredths = latitude / 100_000L
        val square = Math.multiplyExact(hundredths, hundredths)
        return Math.multiplyExact(1_000L, Math.subtractExact(324_000_000L, Math.multiplyExact(4L, square))) / Math.addExact(324_000_000L, square)
    }

    /** The typhoons announced and not yet over on game day [day], by start. */
    fun typhoons(world: World, day: Long): List<Typhoon> = typhoons(world.disruptions, world.bounds, day)

    /** The same, in a world of [bounds] with [disruptions]. */
    fun typhoons(disruptions: HolidayDisruptions?, bounds: CatalogWorldBounds, day: Long): List<Typhoon> {
        if (disruptions == null) return emptyList()
        // The season is inside the year, notice and all.
        return typhoonsOfYear(disruptions, GameCalendar.year(day), bounds).filter { day in it.announced..<it.end }
    }

    /** Whether a typhoon blows over [point] on game day [day]. */
    fun typhoonBlows(disruptions: HolidayDisruptions?, bounds: CatalogWorldBounds, day: Long, point: CatalogPlanPoint): Boolean =
        typhoons(disruptions, bounds, day).any { it.isActive(day) && it.covers(point) }

    /** The fuel spell of game day [day], or `null`. */
    fun fuelSpell(world: World, day: Long): FuelSpell? = world.disruptions?.let { fuelSpell(it, day) }

    /** What game day [day]'s weather takes off the whole network's demand, in thousandths, at the world's level. */
    fun weatherDrop(world: World, day: Long): Long = world.disruptions?.level?.scaled(weather(world, day).drop) ?: 0L

    /** The same of the trips that start at [station]; the map's for a station that is not there. */
    fun weatherDrop(world: World, day: Long, station: Long): Long {
        val disruptions = world.disruptions ?: return 0L
        val point = world.stations.firstOrNull { it.id == station }?.point
        if (!hasRegionalWeather(world) || point == null) return weatherDrop(world, day)
        return disruptions.level.scaled(weather(world, day, point).drop)
    }

    /** How much today's weather leaves of the whole network's demand, in thousandths: 1000 on a clear day. */
    fun weatherMultiplier(world: World): Long = 1_000L - weatherDrop(world, world.today)

    /** How much today's typhoons leave of [station]'s demand, in thousandths: 1000 where none blows. */
    fun typhoonMultiplier(world: World, station: Long): Long = typhoonMultipliers(world)[station] ?: 1_000L

    /** The same of each station they blow over; empty where none blows. */
    fun typhoonMultipliers(world: World): Map<Long, Long> {
        if (world.disruptions?.seed == null) return emptyMap()
        val blowing = typhoons(world, world.today).filter { it.isActive(world.today) }
        val multipliers = LinkedHashMap<Long, Long>()
        if (blowing.isEmpty()) return multipliers
        for (station in world.stations) {
            val drop = blowing.filter { it.covers(station.point) }.maxOfOrNull { it.drop } ?: 0L
            if (drop > 0L) multipliers[station.id] = 1_000L - drop
        }
        return multipliers
    }

    /**
     * [trips] from [origin] to [destination] as today's typhoons leave them:
     * times the smaller of the two ends' [multipliers], rounded half up.
     */
    fun typhoonTrips(trips: Long, origin: Long, destination: Long, multipliers: Map<Long, Long>): Long {
        val left = minOf(multipliers[origin] ?: 1_000L, multipliers[destination] ?: 1_000L)
        return if (left == 1_000L) trips else Math.addExact(Math.multiplyExact(trips, left), 500L) / 1_000L
    }

    // endregion
}
