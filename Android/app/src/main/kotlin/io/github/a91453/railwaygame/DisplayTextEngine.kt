package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/*
 * Decision 2203 (Android 1:1 port of `Sources/GamePresentation/DisplayText.swift`,
 * 1,117 lines, Swift 6.4.4): player-facing formatting and localization rules for
 * GameCore values across English, Traditional Chinese (Taiwan usage) and Japanese
 * (matching `DisplayLanguage` and `TranslationTable.japanese` verbatim).
 *
 * All new types are nested inside [DisplayTextEngine] to guarantee zero top-level
 * symbol collisions with existing engines or parallel branches. Reuses existing
 * GameCore ports on `main` (`GameWorldEngine`, `Station`, `StationID`,
 * `StationStopEngine`, `StationDemandEngine`, `TrackGeometry`, `TrackEdgeID`,
 * `TrackNodeID`, `TrackProfileStructure`, `TrackSectionKind`, `TrackTraversal`,
 * `TrackEdgeDirection`, `Train`, `TrainID`, `TrainType`, `TrainTypeEngine`,
 * `TrainLengthEngine`, `TrainCorePosition`, `TrainCoreMovement`, `GameError`,
 * `GameTime`, `GameClock`, `GameSpeed`, `GameCalendar`, `Money`,
 * `CompanyAccounts`, `ServiceDwellEngine`, `ServiceLineEngine`, `Zoning`,
 * `LandBlocksEngine`, `PlayerMelodyEngine`, `WorldCoordinate`, `CatalogPlanPoint`,
 * `CatalogWorldBounds`, `AdvisorLanguage`) without modifying any existing file.
 *
 * Deterministic across JDK 17+ (no `BreakIterator`, no `java.time`, no `Locale`).
 * Swift remains the sole authoritative source; change iOS first (tests lock the
 * Swift source SHA-256).
 */

internal object DisplayTextEngine {
    // region Constants

    /** How near a station must be for a train to be "near" it: 500 m (`GameWorld.nearStationReach`). */
    const val NEAR_STATION_REACH: Long = 500L * WorldCoordinate.UNITS_PER_METRE

    /** Tenth of a kilometre in world units: 100 m (`WorldBounds.kilometresText`). */
    const val KILOMETRE_TENTH_UNITS: Long = 100L * WorldCoordinate.UNITS_PER_METRE

    /** Standard train car name in English / Chinese / Japanese (`Train.standardCarName`). */
    const val STANDARD_CAR_NAME_EN: String = "General train"
    const val STANDARD_CAR_NAME_ZH: String = "通用列車"
    const val STANDARD_CAR_NAME_JA: String = "汎用列車"

    private val MONTHS_EN: Array<String> = arrayOf(
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    )

    private val WEEKDAYS_EN: Array<String> = arrayOf("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")
    private val WEEKDAYS_ZH: Array<String> = arrayOf("日", "一", "二", "三", "四", "五", "六")

    // endregion

    // region DisplayLanguage & DisplayCurrency

    /**
     * Player-facing display language (`DisplayLanguage`, Stage L1 & decision 1034).
     */
    enum class DisplayLanguage {
        ENGLISH,
        TRADITIONAL_CHINESE,
        JAPANESE,
        ;

        /** The language whose rules Japanese follows outside its table (`DisplayLanguage.base`). */
        val base: DisplayLanguage
            get() = if (this == JAPANESE) ENGLISH else this

        /** Converts to Android's shared [AdvisorLanguage]. */
        fun toAdvisorLanguage(): AdvisorLanguage = when (this) {
            ENGLISH -> AdvisorLanguage.ENGLISH
            TRADITIONAL_CHINESE -> AdvisorLanguage.TRADITIONAL_CHINESE
            JAPANESE -> AdvisorLanguage.JAPANESE
        }

        /** Picks the exact string for this language. */
        fun pick(english: String, chinese: String, japanese: String): String = when (this) {
            ENGLISH -> english
            TRADITIONAL_CHINESE -> chinese
            JAPANESE -> japanese
        }

        companion object {
            /** Parses a localization identifier such as `"zh-Hant"`, `"ja"`, or `"en"` (`DisplayLanguage.init(localization:)`). */
            fun fromLocalization(localization: String): DisplayLanguage {
                val end = localization.indexOfFirst { it == '-' || it == '_' }
                val prefix = (if (end >= 0) localization.substring(0, end) else localization).lowercaseAscii()
                return when (prefix) {
                    "zh" -> TRADITIONAL_CHINESE
                    "ja" -> JAPANESE
                    else -> ENGLISH
                }
            }

            fun fromAdvisorLanguage(language: AdvisorLanguage): DisplayLanguage = when (language) {
                AdvisorLanguage.ENGLISH -> ENGLISH
                AdvisorLanguage.TRADITIONAL_CHINESE -> TRADITIONAL_CHINESE
                AdvisorLanguage.JAPANESE -> JAPANESE
            }
        }
    }

    /**
     * Display currency formatting (`DisplayCurrency`, decision 1079) used by
     * `Money.moneyText`, `Money.centsText` and `Money.shortfallTexts`.
     */
    enum class DisplayCurrency(
        val rawValue: String,
        val symbol: String,
        val rateNumerator: Long,
        val rateDenominator: Long,
    ) {
        TWD("TWD", "NT$", 1L, 1L),
        HKD("HKD", "HK$", 1L, 4L),
        JPY("JPY", "¥", 24L, 5L),
        EUR("EUR", "€", 1L, 35L),
        ;

        val usesDecimalsForSmallAmounts: Boolean
            get() = this == HKD || this == EUR

        val supportsFractionalCents: Boolean
            get() = this != JPY

        /** Converts TWD cents into this currency's minor units, rounded half away from zero without overflow. */
        fun convertedCents(twdCents: Long): Long {
            if (this == TWD) return twdCents
            val num = rateNumerator
            val den = rateDenominator
            val quotient = twdCents / den
            val remainder = twdCents % den
            val scaledQuotient = try {
                Math.multiplyExact(quotient, num)
            } catch (_: ArithmeticException) {
                return if (twdCents < 0L) Long.MIN_VALUE else Long.MAX_VALUE
            }
            val numeratorPart = remainder * num
            val half = den / 2L
            val roundedRemainder = if (numeratorPart >= 0L) {
                (numeratorPart + half) / den
            } else {
                -((-numeratorPart + half) / den)
            }
            return try {
                Math.addExact(scaledQuotient, roundedRemainder)
            } catch (_: ArithmeticException) {
                if (twdCents < 0L) Long.MIN_VALUE else Long.MAX_VALUE
            }
        }

        /** Whole major units for [twdCents] (`DisplayCurrency.wholeUnits(from:)`). */
        fun wholeUnits(twdCents: Long): Long {
            if (this == TWD) {
                val remainder = twdCents % 100L + 50L
                return twdCents / 100L + when {
                    remainder >= 100L -> 1L
                    remainder < 0L -> -1L
                    else -> 0L
                }
            }
            val cents = convertedCents(twdCents)
            val mag = unsignedMagnitude(cents)
            val wholeMag = (mag + 50uL) / 100uL
            if (wholeMag == 0uL) return 0L
            val clamped = minOf(wholeMag, Long.MAX_VALUE.toULong())
            return if (cents < 0L) -clamped.toLong() else clamped.toLong()
        }

        /** Signed numeric portion without symbol (`DisplayCurrency.formattedNumber(from:)`). */
        fun formattedNumber(twdCents: Long): String {
            if (usesDecimalsForSmallAmounts) {
                val cents = convertedCents(twdCents)
                val mag = unsignedMagnitude(cents)
                if (mag > 0uL && mag < SMALL_AMOUNT_LIMIT_CENTS && mag % 100uL != 0uL) {
                    return (if (cents < 0L) "-" else "") + decimalText(mag, places = 2)
                }
            }
            return groupedText(wholeUnits(twdCents))
        }

        /** Formatted amount with symbol (`Money.moneyText(in:)`). */
        fun moneyText(money: Money): String = "$symbol ${formattedNumber(money.amount)}"

        /** Exact amount with two fractional digits for TWD/HKD/EUR, whole yen for JPY (`Money.centsText(in:)`). */
        fun centsText(money: Money): String {
            if (!supportsFractionalCents) {
                return "$symbol ${groupedText(wholeUnits(money.amount))}"
            }
            val converted = convertedCents(money.amount)
            val mag = unsignedMagnitude(converted)
            val cents = mag % 100uL
            val whole = mag / 100uL
            val sign = if (converted < 0L) "-" else ""
            val centStr = if (cents < 10uL) "0$cents" else "$cents"
            return "$symbol $sign${groupedText(whole)}.$centStr"
        }

        /** Shortfall formatting pair (`Money.shortfallTexts(required:available:currency:)`). */
        fun shortfallTexts(required: Money, available: Money): Pair<String, String> =
            if (wholeUnits(required.amount) > wholeUnits(available.amount)) {
                moneyText(required) to moneyText(available)
            } else {
                centsText(required) to centsText(available)
            }

        companion object {
            const val SMALL_AMOUNT_LIMIT_CENTS: ULong = 10_000uL
        }
    }

    // endregion

    // region Rounding, grouping, and length/distance helpers

    /**
     * Exact IEEE-754 half-away-from-zero rounding matching Swift `Double.rounded()`
     * (`.toNearestOrAwayFromZero` / C `round(double)`), avoiding `Math.round`'s
     * half-toward-+infinity bias on negative values and `x + 0.5` loss on `0.5 - ulp`.
     */
    fun swiftRounded(value: Double): Double {
        if (!value.isFinite()) return value
        val a = abs(value)
        if (a >= 4_503_599_627_370_496.0) return value
        val t = floor(a)
        val roundedMag = if (a - t >= 0.5) t + 1.0 else t
        return if (value < 0.0) -roundedMag else roundedMag
    }

    /** Rounds [value] with Swift `.toNearestOrAwayFromZero` and converts to `Long`. */
    fun swiftRoundedToLong(value: Double): Long = swiftRounded(value).toLong()

    /** Unsigned magnitude of a signed 64-bit integer without overflowing `Long.MIN_VALUE`. */
    fun unsignedMagnitude(value: Long): ULong =
        if (value >= 0L) value.toULong() else (-(value + 1L)).toULong() + 1uL

    /** Unsigned integer formatted with ASCII comma thousands separators (`FixedWidthInteger.groupedText`). */
    fun groupedText(value: ULong): String {
        val digits = value.toString()
        val out = StringBuilder(digits.length + digits.length / 3)
        for (index in digits.indices) {
            if (index > 0 && (digits.length - index) % 3 == 0) out.append(',')
            out.append(digits[index])
        }
        return out.toString()
    }

    /** Signed 64-bit integer formatted with ASCII comma thousands separators (`FixedWidthInteger.groupedText`). */
    fun groupedText(value: Long): String {
        val digits = unsignedMagnitude(value).toString()
        val out = StringBuilder(digits.length + digits.length / 3 + 1)
        if (value < 0L) out.append('-')
        for (index in digits.indices) {
            if (index > 0 && (digits.length - index) % 3 == 0) out.append(',')
            out.append(digits[index])
        }
        return out.toString()
    }

    /** Signed 32-bit integer formatted with ASCII comma thousands separators (`FixedWidthInteger.groupedText`). */
    fun groupedText(value: Int): String = groupedText(value.toLong())

    /** Unsigned fixed-decimal formatter (`Money.decimalText(_:places:)`). */
    private fun decimalText(value: ULong, places: Int): String {
        var unit = 1uL
        repeat(places) { unit *= 10uL }
        val whole = groupedText(value / unit)
        val frac = (value % unit).toString().padStart(places, '0').trimEnd('0')
        return if (frac.isEmpty()) whole else "$whole.$frac"
    }

    /** ASCII-only lowercasing without platform `Locale` drift. */
    internal fun String.lowercaseAscii(): String {
        val out = StringBuilder(length)
        for (ch in this) {
            out.append(if (ch in 'A'..'Z') (ch.code + 32).toChar() else ch)
        }
        return out.toString()
    }

    /**
     * Length or height in world units as whole metres, rounded half away from zero
     * (`NetworkBuilding.lengthText(_:in:)`).
     */
    fun lengthText(units: Long, language: DisplayLanguage): String {
        val u = WorldCoordinate.UNITS_PER_METRE
        val metres = (units + (if (units >= 0L) 1L else -1L) * u / 2L) / u
        return language.pick("$metres m", "$metres 公尺", "$metres m")
    }

    /**
     * Distance in world units: metres under 1 km, tenths of a kilometre from 1 km
     * (`NetworkBuilding.distanceText(_:in:)` in `TracePreviewBuild.swift`).
     */
    fun distanceText(units: Long, language: DisplayLanguage): String {
        val metres = units.toDouble() / WorldCoordinate.UNITS_PER_METRE.toDouble()
        if (metres < 1_000.0) return lengthText(units, language)
        val tenths = swiftRoundedToLong(metres / 100.0)
        val text = "${tenths / 10L}.${tenths % 10L}"
        return language.pick("$text km", "$text 公里", "$text km")
    }

    // endregion

    // region Station, PlanPoint, WorldBounds, Network summary

    /**
     * Station summary with platform count and total length (`GameWorld.stationSummary(_:in:)`).
     */
    fun stationSummary(world: GameWorldEngine.GameWorld, id: StationID, language: DisplayLanguage): String {
        val label = language.pick("Station", "車站", "駅")
        val station = GameWorldEngine.station(world, id) ?: return "$label · #${id.rawValue}"
        val parts = ArrayList<String>(3)
        parts.add(label)
        parts.add(station.name)
        val platforms = GameWorldEngine.trackPlatforms(world, id)
        if (platforms.isNotEmpty()) {
            var totalLength = 0L
            for (platform in platforms) {
                totalLength = Math.addExact(totalLength, platform.length)
            }
            val length = lengthText(totalLength, language)
            parts.add(
                if (platforms.size == 1) {
                    language.pick("1 platform, $length", "1 座月台，共 $length", "ホーム1面、$length")
                } else {
                    language.pick(
                        "${platforms.size} platforms, $length",
                        "${platforms.size} 座月台，共 $length",
                        "ホーム${platforms.size}面、$length",
                    )
                },
            )
        }
        return parts.joinToString(" · ")
    }

    /** Where a station stands (`Station.placeText(in:)`). */
    fun stationPlaceText(station: Station, language: DisplayLanguage): String =
        planPointPlaceText(station.point, language)

    /** A plan point in metres east and south (`PlanPoint.placeText(in:)`). */
    fun planPointPlaceText(point: CatalogPlanPoint, language: DisplayLanguage): String =
        "x ${lengthText(point.x, language)}, y ${lengthText(point.y, language)}"

    /** World map accessibility label (`WorldBounds.mapLabel(in:)`). */
    fun mapLabel(bounds: CatalogWorldBounds, language: DisplayLanguage): String {
        val east = kilometresText(bounds.width)
        val south = kilometresText(bounds.height)
        return language.pick(
            "Map, $east by $south kilometres",
            "地圖，$east × $south 公里",
            "地図、$east×$south km",
        )
    }

    /** [units] in kilometres to the nearest tenth (`WorldBounds.kilometresText(_:)`). */
    fun kilometresText(units: Long): String {
        val tenth = KILOMETRE_TENTH_UNITS
        val tenths = (units + tenth / 2L) / tenth
        return "${tenths / 10L}.${tenths % 10L}"
    }

    /**
     * Built stations and track edges count (`GameWorld.networkSummary(in:)`).
     * Mirrors Swift's `switch language { case .english, .japanese: ... case .traditionalChinese: ... }`.
     */
    fun networkSummary(world: GameWorldEngine.GameWorld, language: DisplayLanguage): String {
        val stationCount = world.stations.size
        val edgeCount = world.network.edges.size
        return when (language) {
            DisplayLanguage.ENGLISH, DisplayLanguage.JAPANESE -> {
                val stationText = if (stationCount == 1) "1 station" else "$stationCount stations"
                val edgeText = if (edgeCount == 1) "1 track section" else "$edgeCount track sections"
                "$stationText · $edgeText"
            }

            DisplayLanguage.TRADITIONAL_CHINESE -> "$stationCount 座車站 · $edgeCount 段軌道"
        }
    }

    // endregion

    // region Train position, stop, where, path, movement, IDs

    /** Builds a [StationStopWorld] view over [world] for exact `StationStopEngine` queries. */
    private fun toStationStopWorld(world: GameWorldEngine.GameWorld): StationStopWorld {
        val edges = world.network.edges.map { StationStopEdge(id = it.id, length = it.length) }
        val network = StationStopNetwork(edges = edges, platforms = world.network.platforms)
        val trains = world.trains.map { train ->
            StationStopTrain(
                id = train.id.rawValue,
                position = train.position?.let { StationStopPosition(traversal = it.traversal, offset = it.offset) },
                movement = StationStopMovement(
                    edges = train.movement.edges,
                    cursor = train.movement.cursor,
                    end = train.movement.end,
                ),
                trailEdges = train.trailEdges,
                length = train.length,
            )
        }
        return StationStopWorld(network = network, trains = trains)
    }

    /** Location of a train position on [world]'s track network (`GameWorld.location(of:)`). */
    fun trackLocation(world: GameWorldEngine.GameWorld, position: TrainCorePosition): TrackLocation? {
        val geometry = world.network.geometry(of = position.traversal.edge) ?: return null
        if (position.offset !in 0L..geometry.length) return null
        return geometry.location(distance = position.offset, going = position.traversal.direction.toInterlocking())
    }

    /**
     * Stations a train is stopped at, with short-platform warning when applicable
     * (`GameWorld.stationStopText(of:in:)`).
     */
    fun stationStopText(world: GameWorldEngine.GameWorld, id: TrainID, language: DisplayLanguage): String? {
        val stopWorld = toStationStopWorld(world)
        val stopped = StationStopEngine.stationsStoppedAt(stopWorld, id.rawValue)
        if (stopped.isEmpty()) return null
        val names = stopped.map { rawId ->
            GameWorldEngine.station(world, StationID(rawId))?.name ?: "#$rawId"
        }
        val text = when (language) {
            DisplayLanguage.ENGLISH -> "Stopped at ${names.joinToString(", ")}"
            DisplayLanguage.TRADITIONAL_CHINESE -> "停在 ${names.joinToString("、")}"
            DisplayLanguage.JAPANESE -> "${names.joinToString(", ")}に停車"
        }
        val wholeTrain = StationStopEngine.stationsBesideWholeTrain(stopWorld, id.rawValue)
        if (wholeTrain.size >= stopped.size) return text
        return text + language.pick(
            " · the platform is too short for all its cars",
            " · 月台太短，容不下所有車廂",
            " · ホームが短く全車両が収まりません",
        )
    }

    /**
     * Where train [id] is in player terms (`GameWorld.trainWhereText(of:in:)`).
     */
    fun trainWhereText(world: GameWorldEngine.GameWorld, id: TrainID, language: DisplayLanguage): String? {
        val train = GameWorldEngine.train(world, id) ?: return null
        val position = train.position ?: return trainPositionText(train, language)
        val point = trackLocation(world, position)?.position?.plan
            ?: return language.pick("On the track", "在軌道上", "線路上")
        var nearestStation: Station? = null
        var nearestSquared = 0L
        for (station in world.stations) {
            val dx = station.location.x - point.x
            val dy = station.location.y - point.y
            val squared = dx * dx + dy * dy
            if (nearestStation == null || squared < nearestSquared) {
                nearestStation = station
                nearestSquared = squared
            }
        }
        val station = nearestStation ?: return language.pick("On the track", "在軌道上", "線路上")
        if (nearestSquared <= NEAR_STATION_REACH * NEAR_STATION_REACH) {
            return language.pick(
                "Near ${station.name}",
                "在 ${station.name} 附近",
                "${station.name}付近",
            )
        }
        val distance = distanceText(swiftRoundedToLong(sqrt(nearestSquared.toDouble())), language)
        return language.pick(
            "$distance from ${station.name}",
            "距 ${station.name} $distance",
            "${station.name}から$distance",
        )
    }

    /** Raw position text (`TrainPosition.displayText(in:)`). */
    fun trainPositionDisplayText(position: TrainCorePosition, language: DisplayLanguage): String {
        val edgeText = trackEdgeDisplayText(position.traversal.edge, language)
        val dirEn = if (position.traversal.direction == TrackEdgeDirection.FORWARD) "forward" else "backward"
        val dirZh = if (position.traversal.direction == TrackEdgeDirection.FORWARD) "正向" else "反向"
        val offsetText = lengthText(position.offset, language)
        return language.pick(
            "$edgeText $dirEn, $offsetText along",
            "$edgeText $dirZh，距起點 $offsetText",
            "$edgeText $dirEn、起点から$offsetText",
        )
    }

    /** `"Node #3"` / `"節點 #3"` / `"ノード #3"` (`TrackNodeID.displayText(in:)`). */
    fun trackNodeDisplayText(id: TrackNodeID, language: DisplayLanguage): String =
        language.pick("Node #${id.number}", "節點 #${id.number}", "ノード #${id.number}")

    /** `"Track #3"` / `"軌段 #3"` / `"区間 #3"` (`TrackEdgeID.displayText(in:)`). */
    fun trackEdgeDisplayText(id: TrackEdgeID, language: DisplayLanguage): String =
        language.pick("Track #${id.number}", "軌段 #${id.number}", "区間 #${id.number}")

    /** Train position or `"Not on the track"` (`Train.positionText(in:)`). */
    fun trainPositionText(train: Train, language: DisplayLanguage): String =
        train.position?.let { trainPositionDisplayText(it, language) }
            ?: language.pick("Not on the track", "不在軌道上", "線路外")

    /** `"1 car"`, `"3 cars"` (`Train.carsText(in:)`). */
    fun trainCarsText(train: Train, language: DisplayLanguage): String = carsText(train.cars, language)

    /** `"1 car"`, `"3 cars"`, `"3 節車廂"`, `"3両"` (`Train.carsText(_:in:)`). */
    fun carsText(cars: Int, language: DisplayLanguage): String =
        if (cars == 1) {
            language.pick("1 car", "1 節車廂", "1両")
        } else {
            language.pick("$cars cars", "$cars 節車廂", "${cars}両")
        }

    /** Whether [train] has a path ahead on the track network (`Train.hasPathAhead`). */
    fun trainHasPathAhead(train: Train): Boolean {
        val offset = train.position?.offset ?: return false
        if (train.movement.remainingEdges.isNotEmpty()) return true
        val end = train.movement.end ?: return false
        return end > offset
    }

    /**
     * Remaining path description (`Train.pathText(in:)`).
     * Mirrors Swift's `switch language { case .english, .japanese: ... case .traditionalChinese: ... }`.
     */
    fun trainPathText(train: Train, language: DisplayLanguage): String {
        val offset = train.position?.offset
            ?: return language.pick("No path ahead", "前方沒有路徑", "前方に進路なし")
        val edges = train.movement.remainingEdges
        val last = edges.lastOrNull()
        if (last == null) {
            val end = train.movement.end
            if (end == null || end <= offset) {
                return language.pick("No path ahead", "前方沒有路徑", "前方に進路なし")
            }
            val ahead = distanceText(end - offset, language)
            return language.pick(
                "Path: stops $ahead ahead",
                "路徑：前方 $ahead 處停車",
                "進路：${ahead}先で停車",
            )
        }
        val edge = trackEdgeDisplayText(last, language)
        val stop = train.movement.end?.let { endOffset ->
            val along = lengthText(endOffset, language)
            language.pick(", stopping $along along it", "，在其 $along 處停車", "、途中${along}で停車")
        } ?: ""
        return when (language) {
            DisplayLanguage.ENGLISH, DisplayLanguage.JAPANESE ->
                if (edges.size == 1) {
                    "Path: 1 more edge, $edge$stop"
                } else {
                    "Path: ${edges.size} more edges, ending on $edge$stop"
                }

            DisplayLanguage.TRADITIONAL_CHINESE ->
                if (edges.size == 1) {
                    "路徑：再 1 個軌段，$edge$stop"
                } else {
                    "路徑：再 ${edges.size} 個軌段，終於$edge$stop"
                }
        }
    }

    /** Movement rate description (`TrainMovement.rateText(in:)`). */
    fun trainMovementRateText(movement: TrainCoreMovement, language: DisplayLanguage): String =
        language.pick("Rate ${movement.rate} / min", "速率 ${movement.rate}／分鐘", "レート ${movement.rate}／分")

    // endregion

    // region GameError messages and between-tunnels check

    /**
     * Insufficient funds message (`GameError.insufficientFundsText(required:available:doing:in:)`).
     */
    fun insufficientFundsText(
        required: Money,
        available: Money,
        doing: String?,
        language: DisplayLanguage,
        currency: DisplayCurrency = DisplayCurrency.TWD,
    ): String {
        val (reqText, availText) = currency.shortfallTexts(required, available)
        if (doing == null) {
            return language.pick(
                "Not enough cash: this costs $reqText and you have $availText.",
                "餘額不足：需要 $reqText，目前只有 $availText。",
                "残高不足：${reqText}必要ですが、残高は${availText}です。",
            )
        }
        return language.pick(
            "Not enough cash to $doing: it costs $reqText and you have $availText.",
            "餘額不足，無法$doing：需要 $reqText，目前只有 $availText。",
            "残高不足で${doing}できません：${reqText}必要ですが、残高は${availText}です。",
        )
    }

    /**
     * Decision 1722: `playerMessage(in:betweenTunnels:)` using 6 m clearance copy when both tracks are in tunnels.
     */
    fun gameErrorPlayerMessage(
        error: GameError,
        language: DisplayLanguage,
        betweenTunnels: Boolean,
        currency: DisplayCurrency = DisplayCurrency.TWD,
    ): String {
        if (!betweenTunnels) return gameErrorPlayerMessage(error, language, currency)
        return when (error) {
            is GameError.TrackConflict -> language.pick(
                "Both tracks are in tunnels there and would cross without 6 m between them. Pass over or under it, or join the two tracks where they meet.",
                "這段軌道會與另一段軌道交叉，兩段都在隧道裡，但高度差不到 6 公尺。請從上方或下方通過，或讓兩段軌道在交會處相接。",
                "どちらの線路もトンネル内にあり、6 mの間隔なしに交差します。上か下を通すか、交わる所で2本をつなげてください。",
            )

            is GameError.TrackTooClose -> language.pick(
                "Both tracks are in tunnels there and would run less than 4 m beside each other. Keep parallel tracks 4 m apart, centre to centre, or pass 6 m over or under.",
                "這段軌道與另一段軌道並行時距離不到 4 公尺，兩段都在隧道裡。平行的軌道中心之間至少要 4 公尺，或上下相差 6 公尺。",
                "どちらの線路もトンネル内にあり、4 m未満で並びます。並行する線路は中心間を4 m空けるか、6 m上下に離してください。",
            )

            else -> gameErrorPlayerMessage(error, language, currency)
        }
    }

    /**
     * Decision 1722: whether [error] refuses tunnel [geometry] for meeting [world]'s edge where both are in tunnels
     * (`GameError.isBetweenTunnels(building:structure:in:)`).
     */
    fun gameErrorIsBetweenTunnels(
        error: GameError,
        geometry: TrackGeometry?,
        structure: TrackProfileStructure,
        world: GameWorldEngine.GameWorld,
    ): Boolean {
        val other = when (error) {
            is GameError.TrackConflict -> TrackEdgeID.edge(error.edge)
            is GameError.TrackTooClose -> TrackEdgeID.edge(error.edge)
            else -> return false
        }
        if (structure != TrackProfileStructure.TUNNEL) return false
        val edge = world.network.edge(other) ?: return false
        val tunnels = edge.sectionSpans.filter { it.kind == TrackSectionKind.TUNNEL }
        if (tunnels.isEmpty()) return false
        if (tunnels.size == 1 && tunnels[0].start == 0L && tunnels[0].end >= edge.length) return true
        val ownGeometry = geometry ?: return false
        val theirs = world.network.geometry(of = other) ?: return false
        val step = 2L * WorldCoordinate.UNITS_PER_METRE
        val near = 6L * WorldCoordinate.UNITS_PER_METRE
        val own = ArrayList<CatalogPlanPoint>()
        var d = 0L
        while (d <= ownGeometry.length) {
            own.add(ownGeometry.location(d).position.plan)
            if (ownGeometry.length - d < step) break
            d += step
        }
        var met = false
        var distance = 0L
        while (distance <= theirs.length) {
            val point = theirs.location(distance).position.plan
            val close = own.any { abs(it.x - point.x) <= near && abs(it.y - point.y) <= near }
            if (close) {
                met = true
                val inside = tunnels.any { span ->
                    (span.start < distance || span.start == 0L) && (distance < span.end || span.end >= edge.length)
                }
                if (!inside) return false
            }
            if (theirs.length - distance < step) break
            distance += step
        }
        return met
    }

    /**
     * Player-actionable message for every [GameError] case (`GameError.playerMessage(in:)`).
     */
    fun gameErrorPlayerMessage(
        error: GameError,
        language: DisplayLanguage,
        currency: DisplayCurrency = DisplayCurrency.TWD,
    ): String = when (error) {
        is GameError.InvalidMapSize -> {
            val w = lengthText(error.width, language)
            val h = lengthText(error.height, language)
            language.pick(
                "A map $w by $h is not supported.",
                "不支援 $w × $h 的地圖。",
                "${w}×${h}の地図には対応していません。",
            )
        }

        is GameError.OutOfBounds -> {
            val p = planPointPlaceText(error.point, language)
            language.pick("$p is outside the map.", "$p 在地圖外。", "${p}は地図の外です。")
        }

        GameError.InvalidName -> language.pick("Enter a name.", "請輸入名稱。", "名前を入力してください。")

        is GameError.InsufficientFunds -> insufficientFundsText(
            required = error.required,
            available = error.available,
            doing = null,
            language = language,
            currency = currency,
        )

        is GameError.UnknownTrain -> language.pick(
            "That train is no longer there.",
            "那列車已經不在了。",
            "その列車はもうありません。",
        )

        is GameError.TrainAlreadyPlaced -> language.pick(
            "That train is already on the track.",
            "這列車已經在軌道上。",
            "その列車はすでに線路上にあります。",
        )

        is GameError.TrainNotPlaced -> language.pick(
            "That train is not on the track.",
            "這列車不在軌道上。",
            "その列車は線路上にありません。",
        )

        GameError.InvalidTrainPosition -> language.pick(
            "A train can only be placed on the track, with track behind it for all its cars.",
            "列車只能放在軌道上，而且後方要有足夠的軌道容納所有車廂。",
            "列車は線路上にのみ置けます。後方に全車両分の線路が必要です。",
        )

        GameError.InvalidMovementRate -> language.pick(
            "A train's rate cannot be negative.",
            "列車的速率不能是負數。",
            "列車のレートは負にできません。",
        )

        GameError.InvalidContinuation -> language.pick(
            "The train cannot follow that path: each step must lead to joined track, without turning back.",
            "列車無法沿這條路徑行駛：每一步都必須接到相連的軌道，而且不能折返。",
            "列車はその進路を走れません：各区間はつながった線路へ進み、折り返してはいけません。",
        )

        GameError.ClockOverflow -> language.pick(
            "Game time cannot advance any further.",
            "遊戲時間已經無法再往前推進。",
            "ゲーム時間をこれ以上進められません。",
        )

        GameError.IdsExhausted -> language.pick(
            "This game has no IDs left for anything more of this kind.",
            "這個遊戲已經沒有可用的編號，無法再增加這類項目。",
            "このゲームでは、この種類の項目に使える番号が残っていません。",
        )

        GameError.InvalidTimetable -> language.pick(
            "A timetable's times cannot be negative or go back: each stop leaves no earlier than it arrives, and no later than the next stop arrives. A repeating timetable needs a stop, and a period long enough to start again without going back.",
            "時刻表的時間不能是負數，也不能倒流：每一站的發車不早於到站，也不晚於下一站的到站。重複的時刻表至少要有一站，週期也要夠長，重新開始時時間才不會倒流。",
            "時刻表の時刻は負にも逆戻りにもできません：各駅の発車は到着より早くなく、次の駅の到着より遅くできません。繰り返す時刻表には停車駅が1つ以上必要で、逆戻りせずに再開できる長さの周期が必要です。",
        )

        is GameError.UnknownStation -> language.pick(
            "That station is no longer there.",
            "那個車站已經不在了。",
            "その駅はもうありません。",
        )

        is GameError.TrainInService -> language.pick(
            "That train is on the track or on a line. Take it off the line and the track first.",
            "這列車還在軌道或路線上。請先把它從路線與軌道上撤下。",
            "その列車は線路上か路線にあります。先に路線と線路から外してください。",
        )

        is GameError.TrainServiceActive -> language.pick(
            "That train is running its timetable. Stop its service first.",
            "這列車正在依時刻表運行。請先停止它的服務。",
            "その列車は時刻表どおり運行中です。先に運行を停止してください。",
        )

        is GameError.TrainServiceNotActive -> language.pick(
            "That train is not running a timetable.",
            "這列車沒有在依時刻表運行。",
            "その列車は時刻表で運行していません。",
        )

        is GameError.NoTimetable -> language.pick(
            "That train has no timetable to run.",
            "這列車沒有可執行的時刻表。",
            "その列車には運行する時刻表がありません。",
        )

        is GameError.TrainNotAtFirstStop -> language.pick(
            "That train must be stopped at its timetable's first station to start its service.",
            "這列車必須停在時刻表的第一站，才能開始服務。",
            "運行を始めるには、列車を時刻表の最初の駅に停めておく必要があります。",
        )

        is GameError.UnknownLine -> language.pick(
            "That line is no longer there.",
            "那條路線已經不在了。",
            "その路線はもうありません。",
        )

        GameError.InvalidLineStops -> language.pick(
            "A line calls at two stations or more, and not at the same station twice in a row. A ring calls at three or more, and not at the same station first and last.",
            "路線至少要停靠兩個車站，而且不能連續兩次停靠同一站。環線至少要三站，第一站與最後一站也不能相同。",
            "路線は2駅以上に停車し、同じ駅に続けて停車できません。環状線は3駅以上に停車し、最初と最後を同じ駅にできません。",
        )

        GameError.InvalidTrainPerformance -> language.pick(
            "That acceleration, braking or top speed is out of range.",
            "加速度、減速度或最高速度超出範圍。",
            "加速度、減速度、最高速度のいずれかが範囲外です。",
        )

        GameError.InvalidLineDwell -> {
            val minSec = ServiceDwellEngine.MINIMUM
            val maxMin = ServiceLineEngine.MAXIMUM_DWELL_SECONDS / 60L
            language.pick(
                "A train stays at a stop $minSec s to $maxMin min.",
                "停站時間要在 $minSec 秒到 $maxMin 分鐘之間。",
                "停車時間は${minSec}秒〜${maxMin}分です。",
            )
        }

        GameError.InvalidDispatchPattern -> language.pick(
            "That way of sending trains out does not work on this line.",
            "這條路線不能用這種發車方式。",
            "その発車方式はこの路線では使えません。",
        )

        GameError.InvalidServiceWindow -> language.pick(
            "A line opens between 00:00 and 23:59 and closes after it opens, by 06:00 the next morning.",
            "開班時間須在 00:00 到 23:59 之間，收班時間須晚於開班時間，最晚到次日 06:00。",
            "路線の運行開始は00:00〜23:59で、終了は開始より後、翌朝06:00までです。",
        )

        GameError.InvalidTrainsInService -> language.pick(
            "A line runs from 0 to 1,000 trains at each level.",
            "路線每個時段的上線列車數要在 0 到 1,000 列之間。",
            "路線の各時間帯の列車数は0〜1,000本です。",
        )

        GameError.InvalidServiceDay -> language.pick(
            "The day's service levels must start at 00:00 and change at later times within the day.",
            "一天的服務等級必須從 00:00 開始，之後只能在同一天較晚的時間改變。",
            "1日の運行区分は00:00から始め、同じ日のより後の時刻で切り替えてください。",
        )

        GameError.InvalidHeadway -> language.pick(
            "A target headway must be between 2 minutes and 24 hours.",
            "目標班距須在 2 分鐘到 24 小時之間。",
            "目標の運転間隔は2分〜24時間です。",
        )

        is GameError.TrainOnLine -> language.pick(
            "That train runs for a line. Take it off the line first.",
            "這列車正在為路線服務。請先把它從路線移除。",
            "その列車は路線用です。先に路線から外してください。",
        )

        is GameError.TrainNotOnLine -> language.pick(
            "That train is not on a line.",
            "這列車不屬於任何路線。",
            "その列車は路線に属していません。",
        )

        GameError.InvalidLineRoutePreference -> language.pick(
            "Choose a route for a leg of this service.",
            "請為這個停站模式的路段選擇進路。",
            "この停車パターンの区間の経路を選んでください。",
        )

        GameError.InvalidLineRuns -> language.pick(
            "A timetable's trains each run between two of the line's stops at times that never go back. A ring, a line with patterns or one calling at a station twice has no timetable.",
            "時刻表的每一班車都在路線的兩站之間行駛，時間不能倒退。環線、有停站模式或重複停靠同一站的路線不能有時刻表。",
            "時刻表の各列車は路線の2駅間を、逆戻りしない時刻で走ります。環状線、停車パターンのある路線、同じ駅に2回停まる路線には時刻表がありません。",
        )

        GameError.InvalidLinePattern -> language.pick(
            "A pattern calls at two of its line's stops or more, in the line's order. A ring has no patterns.",
            "停站模式至少要依路線的順序，停靠路線上的兩站以上。環線不能有停站模式。",
            "停車パターンは路線の順に、路線の2駅以上に停車します。環状線には停車パターンがありません。",
        )

        is GameError.UnknownLinePattern -> {
            val num = error.index + 1L
            language.pick(
                "The line has no pattern #$num.",
                "這條路線沒有停站模式 #$num。",
                "この路線に停車パターン #$num はありません。",
            )
        }

        GameError.InvalidTrainLength -> {
            val minCars = TrainLengthEngine.MINIMUM_CARS
            val maxCars = TrainLengthEngine.MAXIMUM_CARS
            language.pick(
                "A train has $minCars to $maxCars cars.",
                "列車可以有 $minCars 到 $maxCars 節車廂。",
                "列車は${minCars}〜${maxCars}両です。",
            )
        }

        is GameError.UnknownTrackNode -> language.pick(
            "That point of the track network no longer exists.",
            "這個軌道接點已經不存在。",
            "その線路の接点はもうありません。",
        )

        is GameError.UnknownTrackEdge -> language.pick(
            "That track no longer exists.",
            "這段軌道已經不存在。",
            "その線路はもうありません。",
        )

        GameError.InvalidTrackGeometry -> language.pick(
            "Track can't be built there: it must stay on the map, at most 64 m above the ground and 1,024 m below it, start and end at different points, and run smoothly.",
            "這裡不能建軌道：軌道必須在地圖內、離地最高 64 公尺、地下最深 1,024 公尺，起點與終點不能是同一點，而且線形要平順。",
            "ここには線路を敷けません：地図内で、地上64 m以下・地下1,024 m以内、始点と終点が別の点で、なめらかな線形にしてください。",
        )

        is GameError.TrackNodeInUse -> language.pick(
            "Track still ends there. Remove that track first.",
            "還有軌道接在這裡。請先拆除那段軌道。",
            "まだ線路がつながっています。先にその線路を撤去してください。",
        )

        is GameError.TrackEdgeInUse -> language.pick(
            "A train is on that track. Take the train off the track first.",
            "這段軌道上有列車。請先把列車移出軌道。",
            "その線路に列車がいます。先に列車を線路から外してください。",
        )

        GameError.TrackTooSteep -> language.pick(
            "That track would be too steep. Track may climb or fall at most 40 in 1000; make it longer or the height difference smaller.",
            "這段軌道太陡了。坡度最多是千分之 40；請把軌道加長，或縮小高度差。",
            "勾配が急すぎます。勾配は最大40‰です：線路を長くするか、高低差を小さくしてください。",
        )

        GameError.TurnoutTooSteep -> language.pick(
            "A turnout can stand on a grade of at most 25 in 1000, and this track is steeper. Start from its end, or from gentler track.",
            "轉轍器最多只能設在千分之 25 的坡度上，這段軌道比它陡。請從它的端點，或從較平緩的軌道接出。",
            "分岐器は25‰以下の勾配にしか置けず、この線路はそれより急です。線路の端か、緩やかな線路から始めてください。",
        )

        GameError.InvalidTrackStructure -> language.pick(
            "That structure can't carry track at those heights: surface track stays within 2 m of the ground, viaducts and bridges above it, tunnels below it.",
            "這種結構物無法在這個高度鋪設軌道：地面軌道與地面的高度差在 2 公尺以內，高架與橋樑在地面以上，隧道在地面以下。",
            "その構造物はその高さに線路を通せません：地平は地面から2 m以内、高架と橋は地面より上、トンネルは地面より下です。",
        )

        is GameError.TrackConflict -> language.pick(
            "That track would cross another track without 8 m between them. Pass over or under it, or join the two tracks where they meet.",
            "這段軌道會與另一段軌道交叉，但兩者的高度差不到 8 公尺。請從上方或下方通過，或讓兩段軌道在交會處相接。",
            "その線路は8 mの間隔なしに別の線路と交差します。上か下を通すか、交わる所で2本をつなげてください。",
        )

        is GameError.TrackTooClose -> language.pick(
            "That track would run less than 4 m beside another track. Keep parallel tracks 4 m apart, centre to centre, or pass 8 m over or under.",
            "這段軌道與另一段軌道並行時距離不到 4 公尺。平行的軌道中心之間至少要 4 公尺，或上下相差 8 公尺。",
            "その線路は別の線路と4 m未満で並びます。並行する線路は中心間を4 m空けるか、8 m上下に離してください。",
        )

        is GameError.TracksWouldBeTooClose -> language.pick(
            "Without that track, two tracks nearby would run less than 4 m apart with no junction near. Remove one of them first.",
            "拆掉這段軌道之後，附近兩段軌道之間會不到 4 公尺，又沒有相接的交會點。請先拆掉其中一條。",
            "その線路がなくなると、近くの2本が4 m未満で並び、近くに分岐もありません。先にどちらかを撤去してください。",
        )

        is GameError.TrackEdgeInLineRoute -> language.pick(
            "A line's chosen path runs along that track. Clear the line's path first.",
            "有路線指定的進路經過這段軌道。請先清除該路線指定的進路。",
            "路線の指定経路がその線路を通っています。先に路線の経路を解除してください。",
        )

        is GameError.TrackEdgeHasPlatform -> language.pick(
            "A station has a platform on that track. Remove the platform first: in Network, choose Remove, tap that track and tap “Remove platform”.",
            "這段軌道上有車站的月台。請先拆除月台：在「路網」選「拆除」，點這段軌道，再按「拆除月台」。",
            "その線路に駅のホームがあります。先にホームを撤去してください：「路線網」で「撤去」を選び、その線路をタップして「ホームを撤去」をタップします。",
        )

        GameError.InvalidPlatform -> language.pick(
            "A platform must lie on a level stretch of a single track and not overlap another platform.",
            "月台必須位於同一段軌道的平坦區間，而且不能與其他月台重疊。",
            "ホームは単線の平坦な区間に置き、他のホームと重ならないようにしてください。",
        )

        is GameError.TrackReserved -> language.pick(
            "A train's route runs over that track. Wait for it to pass.",
            "有列車的路線要經過這段軌道，請等它通過。",
            "列車の進路がその線路を通ります。通過を待ってください。",
        )

        is GameError.TrackClosed -> language.pick(
            "That track is closed. Open it first.",
            "這段軌道已封閉，請先開放。",
            "その線路は閉鎖中です。先に開通させてください。",
        )

        is GameError.TrainsShareTrack -> language.pick(
            "Two trains need the same track, so traffic control can't be turned on. Move one of them first.",
            "有兩列車需要同一段軌道，所以無法開啟交通控制。請先移動其中一列。",
            "2本の列車が同じ線路を必要とするため、運行管理をオンにできません。先にどちらかを動かしてください。",
        )

        GameError.InvalidStationDemand -> {
            val maxTrips = groupedText(StationDemand.MAXIMUM_DAILY_TRIPS)
            language.pick(
                "A station starts 0 to $maxTrips trips a day.",
                "車站每天的出發旅次是 0 到 $maxTrips。",
                "駅の1日の旅客数は0〜${maxTrips}です。",
            )
        }

        GameError.InvalidModeShift -> language.pick(
            "Between 0% and 100% of riders can switch to scooters or cars.",
            "改騎機車或開車的旅客比例是 0% 到 100%。",
            "バイクや車に乗り換える利用者の割合は0%〜100%です。",
        )

        GameError.InvalidFareRules -> language.pick(
            "Fares must be 0 or more, and distance steps must start at 0 km, follow on without gaps, and end with one that has no end.",
            "票價須為非負金額；階梯票價的區間須從 0 公里開始連續銜接，最後一個區間的結束距離須留空。",
            "運賃は0以上で、距離の段階は0 kmから隙間なく続き、最後は終点なしにしてください。",
        )

        GameError.InvalidLoanAmount -> {
            val step = currency.moneyText(CompanyAccounts.LOAN_STEP)
            val maxLoan = currency.moneyText(CompanyAccounts.MAXIMUM_LOAN)
            language.pick(
                "Loans are borrowed and repaid $step at a time, up to $maxLoan in all, and no more than is owed.",
                "貸款以每次 $step 借入與償還，總額最多 $maxLoan，償還不能超過欠款。",
                "借入と返済は${step}単位で、合計${maxLoan}まで、借入額を超えて返済はできません。",
            )
        }

        GameError.LoanNeedsManagement -> language.pick(
            "Only a managed company can borrow.",
            "只有經營模式的公司可以貸款。",
            "借り入れできるのは経営モードのみです。",
        )

        GameError.LoanNeedsLimitedFunds -> language.pick(
            "Loans are on hold while funds are unlimited. Turn unlimited funds off to borrow or repay.",
            "資金無限時貸款暫停。關掉資金無限後才能借款或還款。",
            "資金無制限の間は借入金が停止します。借入・返済するには資金無制限をオフにしてください。",
        )

        GameError.InvalidTermLoan -> language.pick(
            "The bank cannot make this term loan: check the amount, the term and how much it still lends.",
            "銀行無法承作這筆定期貸款：請確認金額、年期與目前還能借的額度。",
            "銀行はこの定期借入に応じられません：金額、期間、残りの融資枠を確認してください。",
        )

        GameError.StationDemandFromLand -> language.pick(
            "A managed company's ridership comes from the land round its stations.",
            "經營模式的客源來自車站周邊的土地，不能直接設定。",
            "経営モードの利用者は駅周辺の土地から生まれます。",
        )

        GameError.InvalidTransferGroup -> language.pick(
            "A station cannot be linked with itself.",
            "車站不能和自己組成轉乘群組。",
            "駅を自分自身と結ぶことはできません。",
        )

        GameError.InvalidScenario -> language.pick(
            "This challenge cannot be started here.",
            "這個挑戰無法在這裡開始。",
            "このチャレンジはここでは始められません。",
        )

        is GameError.TrainTypeUnavailable -> {
            val name = if (error.type != null) {
                trainTypeTitleByCode(error.type, language)
            } else {
                standardCarName(language)
            }
            language.pick(
                "$name is not available in this era.",
                "這個年代還沒有$name。",
                "この時代には${name}はありません。",
            )
        }

        is GameError.BuildingOverlaps -> language.pick(
            "That would stand on another building.",
            "這裡已經有建物。",
            "ほかの建物と重なります。",
        )

        is GameError.BuildingOnTrack -> language.pick(
            "A building cannot stand on or right beside track.",
            "建物不能蓋在軌道上或緊貼軌道。",
            "建物は線路上や線路のすぐ横には建てられません。",
        )

        is GameError.BuildingOnStation -> language.pick(
            "A building cannot stand on a station.",
            "建物不能蓋在車站上。",
            "建物は駅の上には建てられません。",
        )

        is GameError.UnknownPlacedBuilding -> language.pick(
            "That building is no longer there.",
            "那棟建物已經不在了。",
            "その建物はもうありません。",
        )

        GameError.InvalidZoneArea -> {
            val side = Zoning.MAXIMUM_SIDE
            language.pick(
                "Zone cells inside the map, at most $side cells a side at a time.",
                "分區要在地圖內，一次最多 $side × $side 格。",
                "用途地域は地図内で、1回に一辺${side}マスまでです。",
            )
        }

        is GameError.OnWater -> language.pick(
            "Nothing can be built or zoned on water.",
            "水上不能蓋建物，也不能劃分區。",
            "水上には建設も用途地域の指定もできません。",
        )

        is GameError.OnSteepSlope -> language.pick(
            "The hillside is too steep to build or zone on.",
            "坡度太陡，不能蓋建物，也不能劃分區。",
            "斜面が急すぎて、建設も用途地域の指定もできません。",
        )

        GameError.NeedsShore -> language.pick(
            "A wharf or a marina goes on the shore, part over the water.",
            "漁人碼頭與遊艇港要蓋在岸邊，一部分在水上。",
            "埠頭やマリーナは岸に、一部を水上にかけて建てます。",
        )

        GameError.InvalidBuildingLook -> language.pick(
            "This building does not come in that look.",
            "這種建物沒有這個外觀。",
            "この建物にその外観はありません。",
        )

        is GameError.MuseumAlreadyBuilt -> language.pick(
            "Your company already has a railway museum. A map has only one.",
            "你的公司已經有一座鐵道博物館，一張地圖只能蓋一座。",
            "すでに鉄道博物館があります。1つの地図に1館だけです。",
        )

        GameError.SightNeedsTourism -> language.pick(
            "No tourists come to this map, so a temple, a night market or a railway museum would have no visitors.",
            "這張地圖沒有觀光客，廟、夜市和鐵道博物館不會有人來。",
            "この地図には観光客が来ないため、寺院、夜市、鉄道博物館には誰も来ません。",
        )

        GameError.InvalidDrivenRun -> language.pick(
            "This run could not be counted.",
            "這一趟沒有辦法計入。",
            "この運転は記録できませんでした。",
        )

        GameError.GroundNotLoaded -> language.pick(
            "The ground there has not been read yet.",
            "那裡的地面高度還沒有讀入。",
            "その場所の地面はまだ読み込まれていません。",
        )

        GameError.TrackOverWater -> language.pick(
            "Track crosses water only on a bridge at least 4 m above it, or in a tunnel at least 10 m below.",
            "軌道要過水只能用橋（離水面至少 4 公尺）或隧道（水面下至少 10 公尺）。",
            "線路が水上を渡れるのは、水面から4 m以上の橋か、10 m以上深いトンネルだけです。",
        )

        GameError.StructureTooHigh -> language.pick(
            "A viaduct or bridge stands at most 64 m above the ground.",
            "高架或橋離地面最多 64 公尺。",
            "高架と橋は地面から最大64 mです。",
        )

        GameError.FreightNotEnabled -> language.pick(
            "This game has no freight.",
            "這局遊戲沒有貨運。",
            "このゲームには貨物がありません。",
        )

        is GameError.FreightFacilityExists -> language.pick(
            "That station already has a freight yard.",
            "這個車站已經有貨運場。",
            "その駅にはすでに貨物ヤードがあります。",
        )

        is GameError.NoFreightFacility -> language.pick(
            "That station has no freight yard.",
            "這個車站沒有貨運場。",
            "その駅には貨物ヤードがありません。",
        )

        GameError.BuildingMaterialsNotEnabled -> language.pick(
            "This game has no building materials.",
            "這局遊戲沒有建材。",
            "このゲームには建設資材がありません。",
        )

        GameError.MapExpansionNotEnabled -> language.pick(
            "This map is not bought tile by tile.",
            "這張地圖沒有分區塊購買。",
            "この地図は区画ごとに購入する形式ではありません。",
        )

        GameError.MapExpansionEnabled -> language.pick(
            "This map is bought tile by tile already.",
            "這張地圖已經是分區塊購買。",
            "この地図はすでに区画ごとに購入する形式です。",
        )

        GameError.InvalidMapTile -> language.pick(
            "That tile is not on the map.",
            "那一塊不在地圖上。",
            "その区画は地図上にありません。",
        )

        GameError.InvalidRidersStep -> language.pick(
            "The riders each tile needs must be at least 1.",
            "每塊要的每日運量至少是 1 人次。",
            "各区画に必要な利用者は1以上にしてください。",
        )

        GameError.MapTileOwned -> language.pick(
            "You own that tile already.",
            "這一塊已經是你的了。",
            "その区画はすでに所有しています。",
        )

        GameError.MapTileNotAdjacent -> language.pick(
            "Buy a tile next to one you own.",
            "只能買和已擁有區塊相鄰的一塊。",
            "所有している区画の隣を購入してください。",
        )

        is GameError.MapExpansionLocked -> {
            val riders = groupedText(error.ridersNeeded)
            language.pick(
                "Carry $riders riders in a day to buy one more tile.",
                "要有一天的運量達到 $riders 人次，才能再買一塊。",
                "もう1区画買うには、1日に${riders}人を運んでください。",
            )
        }

        GameError.TourismNotEnabled -> language.pick(
            "This game has no tourism.",
            "這局遊戲沒有觀光。",
            "このゲームには観光がありません。",
        )

        is GameError.UnknownAttraction -> language.pick(
            "There is no such attraction.",
            "沒有這個景點。",
            "その観光地はありません。",
        )

        GameError.AttractionMaxedOut -> language.pick(
            "The souvenir shop is at its top level.",
            "名產店已經是最高等級。",
            "土産物店は最高レベルです。",
        )

        GameError.CityRequestsNotEnabled -> language.pick(
            "This game has no city requests.",
            "這局遊戲沒有城市委託案。",
            "このゲームには都市の依頼がありません。",
        )

        is GameError.UnknownCityRequest -> language.pick(
            "That request is no longer open.",
            "這件委託已經不在了。",
            "その依頼はもう受け付けていません。",
        )

        is GameError.CityRequestLimitReached -> {
            val plural = if (error.limit == 1L) "" else "s"
            language.pick(
                "The city trusts you with ${error.limit} request$plural at a time: finish one first.",
                "以目前的信賴度，同時只能承接 ${error.limit} 件委託，先完成一件吧。",
                "都市の信頼で同時に受けられる依頼は${error.limit}件までです：先に1件を完了してください。",
            )
        }

        is GameError.DepotIsLineStop -> language.pick(
            "A depot cannot be a line's stop: trains only wait there out of service.",
            "機廠不能當路線的停靠站：列車只在那裡停放，不載客。",
            "車両基地は路線の停車駅にできません：列車は回送で待機するだけです。",
        )

        is GameError.NotADepot -> language.pick(
            "That station is not a depot.",
            "這個車站不是機廠。",
            "その駅は車両基地ではありません。",
        )

        is GameError.StationIsDepot -> language.pick(
            "A depot has no shops and cannot be expanded.",
            "機廠不能開店，也不能擴建。",
            "車両基地には店舗を置けず、拡張もできません。",
        )

        is GameError.StationIsSignal -> language.pick(
            "Trains only stop at a signal station to turn back or wait: it takes no passengers, shops or expansion.",
            "號誌站只讓列車停車換方向或等車：不載客，也不能開店或擴建。",
            "信号場では列車は折り返しか待ち合わせのためだけに停まります。旅客の乗降も、店や拡張もできません。",
        )

        is GameError.StationHasCommerce -> language.pick(
            "This station has shops: demolish them before making it a depot.",
            "這個車站有商業：先拆除商業，才能改成機廠。",
            "この駅には店舗があります：車両基地にする前に解体してください。",
        )

        GameError.StationCommerceMaxedOut -> language.pick(
            "The station's shops are at their top level.",
            "這一站的商業已經是最高等級。",
            "この駅の店舗は最高レベルです。",
        )

        is GameError.NoStationCommerce -> language.pick(
            "This station has no shops.",
            "這個車站沒有商業。",
            "この駅には店舗がありません。",
        )

        is GameError.StationIsExpanded -> language.pick(
            "This station has been expanded, so it cannot become a depot.",
            "這個車站已經擴建，不能改成機廠。",
            "この駅は拡張済みのため、車両基地にできません。",
        )

        GameError.StationExpansionMaxedOut -> language.pick(
            "The station is already at its largest.",
            "這個車站已經擴建到最大。",
            "この駅はすでに最大規模です。",
        )

        is GameError.StationTooQuietToExpand -> {
            val needed = groupedText(error.needed)
            language.pick(
                "Expanding needs $needed people a day through the station.",
                "每日進出要達 $needed 人次才能擴建。",
                "拡張には1日${needed}人の駅利用が必要です。",
            )
        }

        GameError.StationNotFullToExpand -> language.pick(
            "The station has not been full often enough lately, so expanding would not carry more people.",
            "這一站最近不常客滿，擴建也不會多載旅客。",
            "最近この駅が満員になることが少ないため、拡張しても運べる人は増えません。",
        )

        GameError.LineAlreadyAcquired -> language.pick(
            "This line is already yours.",
            "這條線已經是你的了。",
            "この路線はすでにあなたのものです。",
        )

        GameError.InvalidAcquisition -> language.pick(
            "This line can't be bought as it is.",
            "這條線現在不能收購。",
            "この路線は今のままでは買収できません。",
        )

        GameError.RoadsNotEnabled -> language.pick(
            "This game has no roads to build on.",
            "這局遊戲沒有道路。",
            "このゲームには建設できる道路がありません。",
        )

        GameError.RoadsEnabled -> language.pick(
            "This game has roads already.",
            "這局遊戲已經有道路了。",
            "このゲームにはすでに道路があります。",
        )

        GameError.InvalidRoads -> language.pick(
            "The roads could not be read for this part of the map.",
            "這一帶的道路讀不進來。",
            "地図のこの部分の道路を読み込めませんでした。",
        )

        is GameError.StationOnRoad -> language.pick(
            "A road already reaches this station.",
            "這個車站已經有路接到了。",
            "この駅にはすでに道路がつながっています。",
        )

        GameError.RoadTooFar -> language.pick(
            "The roads haven't grown this far yet: a station road reaches at most 512 m.",
            "路還沒長到這裡：站前路最長 512 公尺。",
            "道路はまだここまで伸びていません：駅前道路は最長512 mです。",
        )

        is GameError.UnknownBusRoute -> language.pick(
            "That bus route no longer exists.",
            "這條公車路線已經不在了。",
            "そのバス路線はもうありません。",
        )

        GameError.InvalidBusRoute -> language.pick(
            "A bus route needs 1 to 64 stops, a bus every 1 to 720 minutes and at most 99 buses.",
            "公車路線要有 1 到 64 個站牌、每 1 到 720 分鐘一班，最多 99 輛車。",
            "バス路線には停留所1〜64か所、運行間隔1〜720分、バス99台以下が必要です。",
        )

        GameError.BusStopOffRoad -> language.pick(
            "Bus stops, and the station the route ends at, must be on a road.",
            "公車站牌和路線終點的車站都要在路上。",
            "停留所と路線の終点の駅は道路上に置いてください。",
        )

        is GameError.BusStopsNotConnected -> language.pick(
            "No road joins these stops: put them on roads that meet.",
            "這幾個站牌之間沒有路相連：站牌要放在連在一起的路上。",
            "これらの停留所を結ぶ道路がありません：つながった道路に置いてください。",
        )

        is GameError.RoadTooSteep -> language.pick(
            "A road can't be built on this steep slope.",
            "這裡坡太陡，不能鋪路。",
            "この急斜面には道路を敷けません。",
        )

        is GameError.NotOwnRoad -> language.pick(
            "This is the city's road: only roads you built can be taken up.",
            "這是城市的路，只能拆自己鋪的路。",
            "これは都市の道路です：撤去できるのは自分で敷いた道路だけです。",
        )

        is GameError.RoadInUse -> language.pick(
            "A bus route runs along this road: change the route first.",
            "有公車路線走這段路，請先改路線。",
            "この道路をバス路線が通っています：先に路線を変更してください。",
        )

        is GameError.TrainCannotClimb -> language.pick(
            "This line runs on mountain track, which only a mountain train such as the Alishan Forest Railway's can climb. Choose that type.",
            "這條路線有登山軌道，只有阿里山林鐵這類登山列車爬得上去。請改用登山車種。",
            "この路線には山岳線路があり、阿里山森林鉄道のような登山列車しか登れません。その車種を選んでください。",
        )

        is GameError.TrackSystemMismatch -> language.pick(
            "Monorail and maglev guideways can't join ordinary track or each other. Start this track somewhere else.",
            "單軌、磁浮的軌道梁不能和一般軌道或別種梁接在一起，請從別的地方開始鋪。",
            "モノレールとリニアの軌道桁は、普通の線路や互いにつなげられません。別の場所から敷いてください。",
        )

        is GameError.TrainTrackMismatch -> language.pick(
            "This train doesn't run on this kind of track: monorail and maglev trains need their own guideway, and other trains can't use one.",
            "這種列車不能跑這種軌道：單軌和磁浮列車要走自己的軌道梁，其他列車不能上梁。",
            "この列車はこの種類の線路を走れません：モノレールとリニアの列車は専用の軌道桁が必要で、他の列車は使えません。",
        )

        is GameError.TrainGaugeMismatch -> language.pick(
            "This train doesn't fit this track's gauge: Taiwan Railway trains need 1,067 mm track, high-speed and metro trains 1,435 mm, a Shinkansen-size train Shinkansen-size track, and the Alishan train its 762 mm track.",
            "這列車的軌距或車體大小不合這段軌道：台鐵的車要 1,067 mm 軌道，高鐵與捷運要 1,435 mm，新幹線大小的車要新幹線級的軌道，阿里山林鐵的車只跑 762 mm。",
            "この列車はこの線路の軌間に合いません：台鉄の列車は1,067 mm、高速鉄道と地下鉄は1,435 mm、新幹線サイズの列車は新幹線規格の線路、阿里山の列車は762 mmの線路が必要です。",
        )

        is GameError.UnknownCableway -> language.pick(
            "That cableway no longer exists.",
            "這條纜車已經不在了。",
            "そのロープウェイはもうありません。",
        )

        GameError.InvalidCableway -> language.pick(
            "A cableway needs 2 to 8 stops with stations at both ends, each span at most 5 km.",
            "纜車要有 2 到 8 站，兩端都是車站，每段最長 5 公里。",
            "ロープウェイは両端が駅の2〜8駅で、各区間は最長5 kmです。",
        )

        is GameError.UnknownFerryRoute -> language.pick(
            "That ferry route no longer exists.",
            "這條渡輪航線已經不在了。",
            "そのフェリー航路はもうありません。",
        )

        GameError.InvalidFerryRoute -> language.pick(
            "A ferry route needs 2 to 8 piers, each crossing at most 30 km, and up to 20 boats.",
            "渡輪航線要有 2 到 8 個碼頭，每段航程最長 30 公里，船最多 20 艘。",
            "フェリー航路は桟橋2〜8か所、各区間最長30 km、船は20隻までです。",
        )

        is GameError.PierNotBesideWater -> language.pick(
            "A pier goes on the shore, right beside the water.",
            "碼頭要蓋在岸邊，緊鄰水面。",
            "桟橋は岸の、水際のすぐ横に置きます。",
        )

        is GameError.UnknownAirRoute -> language.pick(
            "That air route no longer exists.",
            "這條航線已經不在了。",
            "その航空路線はもうありません。",
        )

        GameError.InvalidAirRoute -> language.pick(
            "This route can't be flown from this airport.",
            "這座機場飛不了這條航線。",
            "この空港からはこの路線を運航できません。",
        )

        GameError.AirRouteAlreadyBought -> language.pick(
            "You already fly this route, or as many routes as you can.",
            "這條航線你已經在飛了，或已經到了航線的上限。",
            "この路線はすでに運航中か、運航できる路線数の上限です。",
        )

        is GameError.RunwayTooShort -> {
            val metres = groupedText(error.size.minimumRunwayMetres)
            language.pick(
                "The runway is too short for this aircraft: it needs $metres m. Pick a smaller one.",
                "跑道太短，這種飛機要 $metres 公尺。請選小一點的飛機。",
                "滑走路が短すぎます：この機体には$metres mが必要です。小さい機体を選んでください。",
            )
        }

        GameError.InvalidMelody -> {
            val maxNotes = PlayerMelodyEngine.MAXIMUM_NOTES
            language.pick(
                "A melody needs at least one note, and at most $maxNotes.",
                "旋律至少要有一個音，最多 $maxNotes 個。",
                "メロディは1音以上、${maxNotes}音までです。",
            )
        }

        GameError.TooManyMelodies -> {
            val maxMelodies = PlayerMelodyEngine.MAXIMUM_MELODIES
            language.pick(
                "You can keep up to $maxMelodies melodies: delete one first.",
                "最多可以存 $maxMelodies 首旋律：先刪掉一首。",
                "保存できるメロディは${maxMelodies}曲までです：先に1曲削除してください。",
            )
        }

        is GameError.UnknownPlayerMelody -> language.pick(
            "That melody no longer exists.",
            "這首旋律已經不在了。",
            "そのメロディはもうありません。",
        )

        GameError.InvalidUndergroundMall -> language.pick(
            "An underground mall runs from one station to another, 50 to 1,000 m long, without turning back on itself.",
            "地下街要從一座車站連到另一座，長 50 到 1,000 公尺，中間不能折返。",
            "地下街は駅と駅を結び、長さは50〜1,000 mで、途中で折り返せません。",
        )

        is GameError.UndergroundMallOverlaps -> language.pick(
            "Another underground mall is in the way on this level.",
            "這一層已經有別的地下街擋住了。",
            "この階には別の地下街があり、通せません。",
        )

        is GameError.UndergroundMallNearTunnel -> language.pick(
            "A tunnel is too close here. Try another level or another way.",
            "這裡離隧道太近。換一層，或改走別的路。",
            "トンネルに近すぎます。別の階か、別の経路にしてください。",
        )

        is GameError.StationHasNoUndergroundAccess -> language.pick(
            "This station needs an underground platform or a way down from the street first.",
            "這個車站要先有地下月台，或從地面往下的出入口。",
            "この駅には、先に地下ホームか地上から下りる出入口が必要です。",
        )

        is GameError.UnknownUndergroundMall -> language.pick(
            "That underground mall no longer exists.",
            "這條地下街已經不在了。",
            "その地下街はもうありません。",
        )

        GameError.InvalidVerticalLink -> language.pick(
            "Pick two different levels to join.",
            "請選兩個不同的樓層。",
            "異なる2つの階を選んでください。",
        )

        is GameError.StationLevelMissing -> language.pick(
            "This station does not have that level.",
            "這個車站沒有這一層。",
            "この駅にその階はありません。",
        )

        is GameError.VerticalLinkLimitReached -> language.pick(
            "This station already has ${error.limit} of these, the most it can have.",
            "這個車站的這種設施已經有 ${error.limit} 座，到上限了。",
            "この駅にはこの設備がすでに${error.limit}基あり、上限です。",
        )

        is GameError.StationHasUnderground -> language.pick(
            "This station has levels built underground, so it cannot become a depot or a signal station.",
            "這個車站已經蓋了地下設施，不能改成機廠或號誌站。",
            "この駅には地下の設備があるため、車両基地や信号場にはできません。",
        )

        is GameError.DepotInUse -> language.pick(
            "A line keeps its trains at this depot: untick it on that line's depots first.",
            "有路線把列車停在這個機廠：先在那條路線的機廠清單取消勾選。",
            "路線がこの車両基地に列車を置いています：先にその路線の車両基地でチェックを外してください。",
        )

        is GameError.DepotListedTwice -> language.pick(
            "This depot is already one of the line's.",
            "這個機廠已經是這條路線的了。",
            "この車両基地はすでにこの路線のものです。",
        )

        is GameError.DepotBlocksLine -> language.pick(
            "No line runs over a depot's sidings, and a line would then have no way along its stops.",
            "路線不能走機廠的停車線，設成機廠會讓一條路線走不通。",
            "車両基地の留置線を通る路線はなく、路線が停車駅間を走れなくなります。",
        )

        is GameError.MapTileNotOwned -> language.pick(
            "You don't own this land yet: buy the tile with Expand Map first.",
            "這塊地還不是你的，請先用「擴建地圖」買下這一塊。",
            "この土地はまだ所有していません：先に「地図を拡張」でこの区画を購入してください。",
        )

        GameError.InvalidGround -> language.pick(
            "Each block of the ground's heights must lie in the world and be read once.",
            "每個地面高度的區塊須在世界範圍內，而且只讀入一次。",
            "地面の高さの各ブロックは世界内にあり、1回だけ読み込む必要があります。",
        )

        GameError.InvalidTerrain -> language.pick(
            "Each cell of water must lie in the world, appear once and have no land on it.",
            "每格水域須在世界範圍內、只列一次，而且上面沒有土地。",
            "水域の各マスは世界内にあり、1回だけ現れ、上に陸地がない必要があります。",
        )

        GameError.InvalidLand -> {
            val maxPerCell = groupedText(LandBlocksEngine.MAXIMUM_PER_CELL)
            language.pick(
                "Each cell of land must lie in the world, appear once, and hold 0 to $maxPerCell residents and jobs, not both 0.",
                "每格土地須在世界範圍內、只列一次，居民與就業各 0 到 $maxPerCell，且不能都是 0。",
                "陸地の各マスは世界内にあり、1回だけ現れ、住民と雇用を0〜${maxPerCell}（両方0は不可）持つ必要があります。",
            )
        }
    }

    // endregion

    // region GameTime, GameDate, GameClock, GameSpeed

    private const val MINUTES_PER_DAY: Long = 1_440L

    private fun twoDigits(value: Long): String = if (value < 10L) "0$value" else "$value"

    private fun dayAndMinute(time: GameTime): Pair<Long, Long> {
        val m = time.minute
        var day = m / MINUTES_PER_DAY
        var minuteOfDay = m % MINUTES_PER_DAY
        if (minuteOfDay < 0L) {
            minuteOfDay += MINUTES_PER_DAY
            day -= 1L
        }
        return day to minuteOfDay
    }

    /** `"Day 1 · 08:30"` / `"第 1 日 · 08:30"` / `"1日目 · 08:30"` (`GameTime.displayText(in:)`). */
    fun gameTimeDisplayText(time: GameTime, language: DisplayLanguage): String {
        val (day, minuteOfDay) = dayAndMinute(time)
        val hhmm = "${twoDigits(minuteOfDay / 60L)}:${twoDigits(minuteOfDay % 60L)}"
        val dayNumber = day + 1L
        return language.pick("Day $dayNumber · $hhmm", "第 $dayNumber 日 · $hhmm", "${dayNumber}日目 · $hhmm")
    }

    /** `"Day 1 · 08:30:15"` (`GameTime.displayTextWithSeconds(in:)`). */
    fun gameTimeDisplayTextWithSeconds(time: GameTime, language: DisplayLanguage): String =
        "${gameTimeDisplayText(time, language)}:${twoDigits(time.secondOfMinute)}"

    /**
     * Calendar date of a game day (`GameDate`, decisions 175 and 1107).
     */
    data class GameDate(val day: Long) {
        /** Year starting from 1 (`GameDate.year`). */
        val year: Long get() = Math.addExact(GameCalendar.year(ofDay = day), 1L)

        /** Month 1..12 (`GameDate.month`). */
        val month: Int get() = GameCalendar.date(ofDay = day).month

        /** Day of month 1..31 (`GameDate.dayOfMonth`). */
        val dayOfMonth: Int get() = GameCalendar.date(ofDay = day).day

        /** 0 for Sunday .. 6 for Saturday (`GameDate.weekday`). */
        val weekday: Int get() = StationDemandEngine.weekday(day)

        /** `"Sat"` or `"六"` (`GameDate.weekdayName(in:)`). Japanese falls back to English as in Swift. */
        fun weekdayName(language: DisplayLanguage): String = when (language) {
            DisplayLanguage.ENGLISH, DisplayLanguage.JAPANESE -> WEEKDAYS_EN[weekday]
            DisplayLanguage.TRADITIONAL_CHINESE -> WEEKDAYS_ZH[weekday]
        }

        /** `"Year 2 · May 12 (Sat)"` / `"第 2 年 5 月 12 日（六）"` (`GameDate.text(in:)`). */
        fun text(language: DisplayLanguage): String {
            val y = year
            val m = month
            val d = dayOfMonth
            val wd = weekdayName(language)
            return language.pick(
                "Year $y · ${MONTHS_EN[m - 1]} $d ($wd)",
                "第 $y 年 $m 月 $d 日（$wd）",
                "${y}年目 · ${MONTHS_EN[m - 1]}${d}日（$wd）",
            )
        }

        /**
         * `"May 12 (Sat)"` / `"5/12（六）"` (`GameDate.shortText(in:)`).
         * Note: in Swift 6.4.4 `.japanese`, `PatternIndex` rejects `"{0} {1} ({2})"`
         * because its static literal segments contain no letters, so `.japanese`
         * retains the English format verbatim.
         */
        fun shortText(language: DisplayLanguage): String {
            val m = month
            val d = dayOfMonth
            val wd = weekdayName(language)
            return when (language) {
                DisplayLanguage.ENGLISH, DisplayLanguage.JAPANESE -> "${MONTHS_EN[m - 1]} $d ($wd)"
                DisplayLanguage.TRADITIONAL_CHINESE -> "$m/$d（$wd）"
            }
        }

        companion object {
            /** `value / divisor` rounded down (`GameDate.floorDivide(_:_:)`). */
            fun floorDivide(value: Long, divisor: Long): Long {
                val quotient = value / divisor
                return if (value % divisor < 0L) quotient - 1L else quotient
            }
        }
    }

    /** Date of the day [time] falls in (`GameTime.date`). */
    fun gameTimeDate(time: GameTime): GameDate =
        GameDate(day = GameDate.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY))

    /**
     * Calendar clock text (`GameTime.calendarText(in:)`).
     * Note: in Swift 6.4.4 `.japanese`, interpolated literals route through
     * `TranslationTable.translate(String)` where `PatternIndex` rejects `"{0} {1}"`
     * (no letters in literal words), keeping `"$dateText $hhmm"`.
     */
    fun gameTimeCalendarText(time: GameTime, language: DisplayLanguage): String {
        val minuteOfDay = (time.minute % MINUTES_PER_DAY + MINUTES_PER_DAY) % MINUTES_PER_DAY
        val hhmm = "${twoDigits(minuteOfDay / 60L)}:${twoDigits(minuteOfDay % 60L)}"
        val dateText = gameTimeDate(time).text(language)
        return language.pick("$dateText $hhmm", "$dateText$hhmm", "$dateText $hhmm")
    }

    /** Shorter calendar clock text (`GameTime.shortCalendarText(in:)`, decision 226). */
    fun gameTimeShortCalendarText(time: GameTime, language: DisplayLanguage): String {
        val minuteOfDay = (time.minute % MINUTES_PER_DAY + MINUTES_PER_DAY) % MINUTES_PER_DAY
        val hhmm = "${twoDigits(minuteOfDay / 60L)}:${twoDigits(minuteOfDay % 60L)}"
        val date = gameTimeDate(time)
        val day = date.shortText(language)
        return language.pick(
            "Y${date.year} $day $hhmm",
            "${date.year} 年 $day$hhmm",
            "${date.year}年目 $day $hhmm",
        )
    }

    private fun showsWholeMinutesOnly(clock: GameClock): Boolean =
        clock.now.isWholeMinute &&
            (clock.speed == GameSpeed.PAUSED || clock.speed.tenthsPerTick >= GameSpeed.NORMAL.tenthsPerTick)

    private fun withSecondsWhileTheyMatter(clock: GameClock, text: String): String {
        if (showsWholeMinutesOnly(clock)) return text
        val seconds = clock.now.secondOfMinute
        return "$text:${if (seconds < 10L) "0" else ""}$seconds"
    }

    /** HUD clock text (`GameClock.displayText(in:)`). */
    fun gameClockDisplayText(clock: GameClock, language: DisplayLanguage): String =
        if (showsWholeMinutesOnly(clock)) {
            gameTimeDisplayText(clock.now, language)
        } else {
            gameTimeDisplayTextWithSeconds(clock.now, language)
        }

    /** HUD calendar clock text (`GameClock.calendarText(in:)`). */
    fun gameClockCalendarText(clock: GameClock, language: DisplayLanguage): String =
        withSecondsWhileTheyMatter(clock, gameTimeCalendarText(clock.now, language))

    /** Shorter HUD calendar clock text (`GameClock.shortCalendarText(in:)`). */
    fun gameClockShortCalendarText(clock: GameClock, language: DisplayLanguage): String =
        withSecondsWhileTheyMatter(clock, gameTimeShortCalendarText(clock.now, language))

    /** Compact speed label (`GameSpeed.label(in:)`). */
    fun gameSpeedLabel(speed: GameSpeed, language: DisplayLanguage): String = when (speed) {
        GameSpeed.PAUSED -> language.pick("Pause", "暫停", "一時停止")
        GameSpeed.X1 -> "1×"
        GameSpeed.X10 -> "10×"
        GameSpeed.X60 -> "60×"
        GameSpeed.NORMAL -> "600×"
        GameSpeed.DOUBLE -> "1200×"
        GameSpeed.FAST -> "6000×"
    }

    /** Spoken accessibility name of a speed (`GameSpeed.accessibilityName(in:)`). */
    fun gameSpeedAccessibilityName(speed: GameSpeed, language: DisplayLanguage): String = when (speed) {
        GameSpeed.PAUSED -> language.pick("Paused", "已暫停", "一時停止中")
        GameSpeed.X1 -> language.pick("Real time", "真實時間", "実時間")
        GameSpeed.X10 -> language.pick("10 times real time", "真實時間的 10 倍", "実時間の10倍")
        GameSpeed.X60 -> language.pick("60 times real time", "真實時間的 60 倍", "実時間の60倍")
        GameSpeed.NORMAL -> language.pick("600 times real time", "真實時間的 600 倍", "実時間の600倍")
        GameSpeed.DOUBLE -> language.pick("1200 times real time", "真實時間的 1200 倍", "実時間の1200倍")
        GameSpeed.FAST -> language.pick("6000 times real time, fast forward", "真實時間的 6000 倍，快轉", "実時間の6000倍、早送り")
    }

    // endregion

    // region Selection inspector text

    /**
     * What the inspector shows about the current selection (`GameSession.selectionText()`).
     * Cross-file text providers (`waitingLines`, `trainSummary`, `buildingInspectorText`,
     * `trackInspectionText`) are injected so this remains purely functional.
     */
    fun selectionText(
        world: GameWorldEngine.GameWorld,
        language: DisplayLanguage,
        selectedStation: Station? = null,
        tappedTrainID: TrainID? = null,
        selectedBuildingID: Long? = null,
        selectedTrackEdge: TrackEdgeID? = null,
        waitingLines: (StationID) -> List<String> = { emptyList() },
        trainSummary: (TrainID) -> String? = { null },
        buildingInspectorText: (Long) -> String? = { null },
        trackInspectionText: (TrackEdgeID) -> String? = { null },
    ): String? {
        if (selectedStation != null) {
            val summary = stationSummary(world, selectedStation.id, language)
            val lines = waitingLines(selectedStation.id)
            return (listOf(summary) + lines).joinToString("\n")
        }
        if (tappedTrainID != null) {
            val summary = trainSummary(tappedTrainID)
            if (summary != null) return summary
        }
        if (selectedBuildingID != null) {
            val text = buildingInspectorText(selectedBuildingID)
            if (text != null) return text
        }
        if (selectedTrackEdge != null) {
            val text = trackInspectionText(selectedTrackEdge)
            if (text != null) return text
        }
        return null
    }

    // endregion

    // region TrainType names & Train.typeText

    /** Localized name row for a [TrainType] code (`TrainType.names`). */
    data class LocalizedName(
        val english: String,
        val chinese: String,
        val japanese: String,
    ) {
        fun inLanguage(language: DisplayLanguage): String = language.pick(english, chinese, japanese)
    }

    /** All 33 built-in train type names (`TrainType.names`, decisions 171, 225, 961, 986, 1855). */
    val TRAIN_TYPE_NAMES: Map<String, LocalizedName> = linkedMapOf(
        "A" to LocalizedName("Large metro", "大型捷運", "大型地下鉄"),
        "B" to LocalizedName("Medium metro", "中型捷運", "中型地下鉄"),
        "C" to LocalizedName("Light metro", "輕型捷運", "小型地下鉄"),
        "L" to LocalizedName("Linear-motor metro", "線性馬達捷運", "リニア地下鉄"),
        "D" to LocalizedName("Multi-door metro", "多門捷運", "多扉地下鉄"),
        "APM" to LocalizedName("Automated shuttle", "自動接駁列車", "自動運転シャトル"),
        "MAGLEV" to LocalizedName("Maglev train", "磁浮列車", "リニアモーターカー"),
        "SKYRAIL" to LocalizedName("Light monorail", "輕型單軌", "小型モノレール"),
        "MONORAIL" to LocalizedName("Monorail train", "單軌列車", "モノレール"),
        "STEAM" to LocalizedName("Steam train", "蒸汽列車", "蒸気列車"),
        "HSR" to LocalizedName("High-speed set", "高鐵列車", "高速鉄道車両"),
        "EMU3000" to LocalizedName("New Tze-Chiang", "新自強號", "新自強号"),
        "EMU100" to LocalizedName("EMU100 Tze-Chiang", "EMU100 自強號", "EMU100 自強号"),
        "E200CK" to LocalizedName("Chu-Kuang, E200 locomotive", "莒光號（E200 電力機車）", "莒光号（E200電気機関車）"),
        "E500CK" to LocalizedName("Chu-Kuang, E500 locomotive", "莒光號（E500 電力機車）", "莒光号（E500電気機関車）"),
        "R100CK" to LocalizedName("Chu-Kuang, R100 diesel", "莒光號（R100 柴電機車）", "莒光号（R100ディーゼル機関車）"),
        "R200CK" to LocalizedName("Chu-Kuang, R200 diesel", "莒光號（R200 柴電機車）", "莒光号（R200ディーゼル機関車）"),
        "HAIFENG" to LocalizedName("Hai-Feng sightseeing train", "海風號", "海風号"),
        "BLUE" to LocalizedName("Blue Train sightseeing train", "藍皮解憂號", "藍皮解憂号"),
        "SHANLAN" to LocalizedName("Shan-Lan sightseeing train", "山嵐號", "山嵐号"),
        "MINGRI" to LocalizedName("Ming-Ri sightseeing train", "鳴日號", "鳴日号"),
        "STAR" to LocalizedName("Formosa Star sightseeing train", "環島之星", "環島之星"),
        "SUMMER" to LocalizedName("Midsummer Formosa steam train", "仲夏寶島號", "仲夏宝島号"),
        "ALISHAN" to LocalizedName("Alishan Forest Railway mountain train", "阿里山林鐵登山列車", "阿里山森林鉄道の登山列車"),
        "TAROKO" to LocalizedName("TEMU1000 Taroko", "TEMU1000 太魯閣號", "TEMU1000 太魯閣号"),
        "PUYUMA" to LocalizedName("TEMU2000 Puyuma", "TEMU2000 普悠瑪號", "TEMU2000 普悠瑪号"),
        "EMU800" to LocalizedName("EMU800 local", "EMU800 區間車", "EMU800 区間車"),
        "PUSHPULL" to LocalizedName("Push-pull Tze-Chiang", "推拉式自強號", "プッシュプル自強号"),
        "DR3100" to LocalizedName("DR3100 diesel Tze-Chiang", "DR3100 柴聯自強號", "DR3100 気動車自強号"),
        "DR1000" to LocalizedName("DR1000 railcar", "DR1000 柴油客車", "DR1000形気動車"),
        "C381" to LocalizedName("Taipei Metro C381", "台北捷運 C381", "台北MRT C381"),
        "KEIKYU1000" to LocalizedName("Keikyu New 1000", "京急新1000形", "京急新1000形"),
        "JREAST20" to LocalizedName("JR East commuter train", "JR 東日本通勤電車", "JR東日本 通勤形電車"),
    )

    /** Localized train type title (`TrainType.title(in:)`). */
    fun trainTypeTitle(type: TrainType, language: DisplayLanguage): String =
        trainTypeTitleByCode(type.rawValue, language)

    /** Localized train type title by raw code; throws [IllegalStateException] when unknown (mirrors `preconditionFailure`). */
    fun trainTypeTitleByCode(code: String, language: DisplayLanguage): String {
        val name = TRAIN_TYPE_NAMES[code] ?: error("The train type $code has no name.")
        return name.inLanguage(language)
    }

    /** Name of a car without a type (`Train.standardCarName(in:)`). */
    fun standardCarName(language: DisplayLanguage): String =
        language.pick(STANDARD_CAR_NAME_EN, STANDARD_CAR_NAME_ZH, STANDARD_CAR_NAME_JA)

    /** Train type, rated capacity per car, and door count (`Train.typeText(in:)`). */
    fun trainTypeText(train: Train, language: DisplayLanguage): String =
        trainTypeText(train.type, language)

    /** Train type, rated capacity per car, and door count (`Train.typeText(_:in:)`). */
    fun trainTypeText(type: TrainType?, language: DisplayLanguage): String {
        val name = if (type != null) trainTypeTitle(type, language) else standardCarName(language)
        val perCar = type?.ratedCapacityPerCar ?: TrainTypeEngine.STANDARD_RATED_CAPACITY_PER_CAR
        val doors = type?.doorsPerCar ?: ServiceDwellEngine.DOORS_PER_CAR
        return language.pick(
            "$name · $perCar a car · $doors doors",
            "$name · 每節 $perCar 人 · $doors 門",
            "$name · 1両${perCar}人 · ${doors}ドア",
        )
    }

    // endregion

    // region LineColor hex & names

    /** All 20 preset line colour names (`LineColor.presetNames`). */
    val LINE_COLOR_PRESET_NAMES: Map<Int, LocalizedName> = linkedMapOf(
        0xF5F5F5 to LocalizedName("White", "白", "白"),
        0xEF5350 to LocalizedName("Red", "紅", "赤"),
        0xFF7043 to LocalizedName("Orange", "橘", "オレンジ"),
        0xFFD54F to LocalizedName("Pale yellow", "淡黃", "Pale yellow"),
        0xAED581 to LocalizedName("Light green", "淺綠", "薄緑"),
        0x66BB6A to LocalizedName("Green", "綠", "緑"),
        0x26A69A to LocalizedName("Teal", "藍綠", "青緑"),
        0x4DD0E1 to LocalizedName("Light blue", "淺藍", "水色"),
        0x42A5F5 to LocalizedName("Blue", "藍", "青"),
        0x5C6BC0 to LocalizedName("Indigo", "靛藍", "藍"),
        0xAB47BC to LocalizedName("Purple", "紫", "紫"),
        0xEC407A to LocalizedName("Pink", "粉紅", "ピンク"),
        0xFF80AB to LocalizedName("Light pink", "淺粉紅", "Light pink"),
        0xA1887F to LocalizedName("Brown", "棕", "茶"),
        0x78909C to LocalizedName("Grey", "灰", "グレー"),
        0xFFCC02 to LocalizedName("Yellow", "黃", "黄"),
        0xFF6E40 to LocalizedName("Bright orange", "亮橘", "Bright orange"),
        0x00E5FF to LocalizedName("Cyan", "青", "Cyan"),
        0x69F0AE to LocalizedName("Mint", "薄荷綠", "Mint"),
        0xEEFF41 to LocalizedName("Lime", "萊姆綠", "Lime"),
    )

    /** All 15 hue code colour names (`LineColor.hueNames`). */
    val LINE_COLOR_HUE_NAMES: Map<String, LocalizedName> = linkedMapOf(
        "W" to LocalizedName("White", "白", "白"),
        "K" to LocalizedName("Black", "黑", "黒"),
        "GY" to LocalizedName("Grey", "灰", "グレー"),
        "R" to LocalizedName("Red", "紅", "赤"),
        "O" to LocalizedName("Orange", "橘", "オレンジ"),
        "BR" to LocalizedName("Brown", "棕", "茶"),
        "Y" to LocalizedName("Yellow", "黃", "黄"),
        "G" to LocalizedName("Green", "綠", "緑"),
        "LG" to LocalizedName("Light green", "淺綠", "薄緑"),
        "T" to LocalizedName("Teal", "藍綠", "青緑"),
        "LB" to LocalizedName("Light blue", "淺藍", "水色"),
        "BL" to LocalizedName("Blue", "藍", "青"),
        "IN" to LocalizedName("Indigo", "靛藍", "藍"),
        "P" to LocalizedName("Purple", "紫", "紫"),
        "PK" to LocalizedName("Pink", "粉紅", "ピンク"),
    )

    private val LINE_BADGE_NAMED_CODES: Map<Int, String> = mapOf(
        0xF5F5F5 to "W", 0xEF5350 to "R", 0xFF7043 to "O", 0xFFD54F to "Y", 0xAED581 to "LG",
        0x66BB6A to "G", 0x26A69A to "T", 0x4DD0E1 to "LB", 0x42A5F5 to "BL", 0x5C6BC0 to "IN",
        0xAB47BC to "P", 0xEC407A to "PK", 0xFF80AB to "PK", 0xA1887F to "BR", 0x78909C to "GY",
        0xFFCC02 to "Y", 0xFF6E40 to "O", 0x00E5FF to "LB", 0x69F0AE to "LG", 0xEEFF41 to "LG",
        0x1273E0 to "BL", 0x219E5C to "G", 0xE08514 to "O", 0x7A47D1 to "P", 0x0D99B8 to "LB", 0xD93D3D to "R",
    )

    private val FALLBACK_COLOR_NAME = LocalizedName("Colour", "顏色", "色")

    /**
     * Automatic badge code from an RGB colour (`LineBadge.automaticCode(rgb:)`, decision 1903).
     */
    fun automaticLineColorCode(rgb: Int): String = LINE_BADGE_NAMED_CODES[rgb] ?: hueCode(rgb)

    private fun hueCode(rgb: Int): String {
        val r = ((rgb ushr 16) and 0xFF).toDouble() / 255.0
        val g = ((rgb ushr 8) and 0xFF).toDouble() / 255.0
        val b = (rgb and 0xFF).toDouble() / 255.0
        val high = max(r, max(g, b))
        val low = min(r, min(g, b))
        val lightness = (high + low) / 2.0
        val chroma = high - low
        if (chroma <= 0.12) {
            return when {
                lightness > 0.85 -> "W"
                lightness < 0.2 -> "K"
                else -> "GY"
            }
        }
        var hue = when {
            high == r -> (g - b) / chroma
            high == g -> (b - r) / chroma + 2.0
            else -> (r - g) / chroma + 4.0
        }
        hue *= 60.0
        if (hue < 0.0) hue += 360.0
        return when {
            hue < 15.0 -> "R"
            hue < 45.0 -> if (lightness < 0.45 && high < 0.8) "BR" else "O"
            hue < 70.0 -> "Y"
            hue < 160.0 -> "G"
            hue < 185.0 -> "T"
            hue < 200.0 -> "LB"
            hue < 255.0 -> "BL"
            hue < 300.0 -> "P"
            hue < 345.0 -> "PK"
            else -> "R"
        }
    }

    /** `"#EF5350"` uppercase 6-digit hex (`LineColor.hexText`). */
    fun lineColorHexText(rgb: Int): String {
        val digits = rgb.toString(16).uppercase()
        val pad = maxOf(0, 6 - digits.length)
        return "#" + "0".repeat(pad) + digits
    }

    /** `"#EF5350"` for [GameWorldEngine.LineColor]. */
    fun lineColorHexText(color: GameWorldEngine.LineColor): String = lineColorHexText(color.rgb)

    /** Colour name for menus and accessibility (`LineColor.nameText(in:)`). */
    fun lineColorNameText(rgb: Int, language: DisplayLanguage): String {
        val name = LINE_COLOR_PRESET_NAMES[rgb]
            ?: LINE_COLOR_HUE_NAMES[automaticLineColorCode(rgb)]
            ?: FALLBACK_COLOR_NAME
        return name.inLanguage(language)
    }

    /** Colour name for [GameWorldEngine.LineColor]. */
    fun lineColorNameText(color: GameWorldEngine.LineColor, language: DisplayLanguage): String =
        lineColorNameText(color.rgb, language)

    // endregion
}
