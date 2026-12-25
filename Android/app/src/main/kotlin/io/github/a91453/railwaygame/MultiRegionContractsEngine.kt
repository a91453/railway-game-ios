package io.github.a91453.railwaygame

/*
 * Decision 2195 (Android port of decision 1245,
 * KANSAI-DAY1-REGION-PORTAL-CONTRACTS Stage A): the complete multi-region
 * contract value types, Japan border portal catalog, statistical snapshot
 * schema, and cross-border train handover contract of
 * `Sources/GameCore/World/MultiRegionContracts.swift`, rule for rule.
 *
 * Pure values, whole numbers only: places in ten-millionths of a degree
 * ([GeoAnchor]), times in game seconds, money in [Money], speeds in whole km/h
 * (`1..2000` / `0..2000`), shares in per-mille (`0..1000`) or per ten
 * thousand. Every JSON coder matches Swift's `JSONEncoder(.sortedKeys)` and
 * validated `Codable` decoders byte for byte, including `MoneyEngine`'s
 * decoding scale and Swift canonical (NFC) string equality. All new types live
 * inside [MultiRegionContractsEngine] to guarantee zero top-level symbol
 * collisions with `MultiRegionDemandODSpec.kt` and `MultiRegionLedgerEngine.kt`.
 * GameCore stays the sole authority; change iOS first (tests lock the Swift
 * source).
 */

/** Multi-region value contracts and Japan border portal catalog (`MultiRegionContracts.swift`). */
internal object MultiRegionContractsEngine {
    /** Maximum handover / cab speed in km/h (`LimitedRunningCurve.maximumSpeed`). */
    const val MAXIMUM_SPEED_KMH: Long = ServiceRunLimitedCurve.MAXIMUM_SPEED

    /** Region lookup by saved raw string (`RegionID(rawValue:)`). */
    fun regionIdFromRaw(rawValue: String): RegionID? =
        RegionID.entries.firstOrNull { compareAsSwift(it.rawValue, rawValue) == 0 }

    /** Decodes a [RegionID] JSON string with Swift's `Codable` semantics. */
    fun regionIdFromJson(json: JsonValue): RegionID {
        val raw = MultiRegionJson.asText(json)
        return regionIdFromRaw(raw)
            ?: throw MultiRegionDecodingException("\"$raw\" is not a RegionID.")
    }

    fun regionIdFromJson(text: String): RegionID = regionIdFromJson(MultiRegionJson.parse(text))

    /**
     * Whether every name in [names] appears once, compared with Swift's
     * canonical (NFC) string equality (`BorderPortalSpec.isUnique(_:)`).
     */
    fun isUnique(names: List<String>): Boolean {
        for (index in names.indices) {
            val candidate = names[index]
            for (earlier in 0 until index) {
                if (compareAsSwift(names[earlier], candidate) == 0) return false
            }
        }
        return true
    }

    // region Border portals

    /**
     * Where a railway leaves one region's map for the next (`BorderPortalSpec`).
     *
     * Joins [fromRegion] and [toRegion] both ways; [headingDegrees] points
     * from [fromRegion] to [toRegion].
     */
    @ConsistentCopyVisibility
    data class BorderPortalSpec private constructor(
        val id: String,
        val fromRegion: RegionID,
        val toRegion: RegionID,
        val position: GeoAnchor,
        val headingDegrees: Int,
        val systemIDs: List<String>,
        val tunnelSectionID: String?,
        val handoverSpeedLimitKmh: Long,
    ) : MultiRegionEncodable {
        /** Whether it joins [a] and [b], either way round (`connects(_:_:)`). */
        fun connects(a: RegionID, b: RegionID): Boolean =
            (fromRegion == a && toRegion == b) || (fromRegion == b && toRegion == a)

        /** The region on its other side from [region], or `null` (`region(across:)`). */
        fun regionAcross(region: RegionID): RegionID? = when (region) {
            fromRegion -> toRegion
            toRegion -> fromRegion
            else -> null
        }

        /** Which way a train leaving [region] through it runs, `0..<360`, or `null` (`heading(leaving:)`). */
        fun headingLeaving(region: RegionID): Int? = when (region) {
            fromRegion -> headingDegrees
            toRegion -> (headingDegrees + 180) % 360
            else -> null
        }

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "id" to MultiRegionJson.text(id),
            "fromRegion" to fromRegion.toJson(),
            "toRegion" to toRegion.toJson(),
            "latitude" to MultiRegionJson.number(position.latitude),
            "longitude" to MultiRegionJson.number(position.longitude),
            "headingDegrees" to MultiRegionJson.number(headingDegrees.toLong()),
            "systemIDs" to MultiRegionJson.texts(systemIDs),
            "tunnelSectionID" to tunnelSectionID?.let(MultiRegionJson::text),
            "handoverSpeedLimitKmh" to MultiRegionJson.number(handoverSpeedLimitKmh),
        )

        companion object {
            /**
             * Builds a portal, or `null` if any field violates Swift's
             * `BorderPortalSpec.init?` invariants.
             */
            fun create(
                id: String,
                fromRegion: RegionID,
                toRegion: RegionID,
                position: GeoAnchor,
                headingDegrees: Int,
                systemIDs: List<String>,
                tunnelSectionID: String?,
                handoverSpeedLimitKmh: Long,
            ): BorderPortalSpec? {
                if (id.isEmpty() ||
                    fromRegion == toRegion ||
                    headingDegrees !in 0 until 360 ||
                    systemIDs.isEmpty() ||
                    systemIDs.any { it.isEmpty() } ||
                    !isUnique(systemIDs) ||
                    (tunnelSectionID != null && tunnelSectionID.isEmpty()) ||
                    handoverSpeedLimitKmh !in 1L..MAXIMUM_SPEED_KMH
                ) {
                    return null
                }
                return BorderPortalSpec(
                    id = id,
                    fromRegion = fromRegion,
                    toRegion = toRegion,
                    position = position,
                    headingDegrees = headingDegrees,
                    systemIDs = systemIDs.toList(),
                    tunnelSectionID = tunnelSectionID,
                    handoverSpeedLimitKmh = handoverSpeedLimitKmh,
                )
            }

            fun fromJson(json: JsonValue): BorderPortalSpec {
                val container = MultiRegionJsonObject(json)
                val position = GeoAnchor.create(
                    latitude = container.long("latitude"),
                    longitude = container.long("longitude"),
                ) ?: throw MultiRegionDecodingException(
                    "A portal's latitude is within ±90° and its longitude from −180° up to 180°, in ten-millionths of a degree.",
                )
                val headingLong = container.long("headingDegrees")
                val heading = if (headingLong in 0L until 360L) headingLong.toInt() else -1
                return create(
                    id = container.text("id"),
                    fromRegion = regionIdFromJson(container.value("fromRegion")),
                    toRegion = regionIdFromJson(container.value("toRegion")),
                    position = position,
                    headingDegrees = heading,
                    systemIDs = container.texts("systemIDs"),
                    tunnelSectionID = container.optional("tunnelSectionID")?.let(MultiRegionJson::asText),
                    handoverSpeedLimitKmh = container.long("handoverSpeedLimitKmh"),
                ) ?: throw MultiRegionDecodingException(
                    "A portal has a name, two regions, a heading in 0..<360, its systems once each and a speed limit within the game's.",
                )
            }

            fun fromJson(text: String): BorderPortalSpec = fromJson(MultiRegionJson.parse(text))
        }
    }

    /** The catalog of portals between Japan's regions (`BorderPortalCatalog`). */
    object BorderPortalCatalog {
        /** The five portals of the regions of Japan, Kyushu's first, then eastward. */
        val japan: List<BorderPortalSpec> = listOf(
            portal(
                id = "portal-kanmon",
                from = RegionID.FUKUOKA,
                to = RegionID.JP_SANYO,
                latitude = 342_275_036L,
                longitude = 1_321_866_577L,
                heading = 29,
                systems = listOf("sanyoshinkansen"),
                tunnel = "sanyo-iwakuni-tunnel",
                kmh = 300L,
            ),
            portal(
                id = "portal-sanyo-kansai",
                from = RegionID.JP_SANYO,
                to = RegionID.JP_KANSAI,
                latitude = 346_978_189L,
                longitude = 1_351_523_830L,
                heading = 80,
                systems = listOf("sanyoshinkansen"),
                tunnel = "sanyo-kobe-tunnel",
                kmh = 275L,
            ),
            portal(
                id = "portal-tokaido-central",
                from = RegionID.JP_KANSAI,
                to = RegionID.JP_NAGOYA,
                latitude = 353_610_561L,
                longitude = 1_364_133_866L,
                heading = 95,
                systems = listOf("tokaidoshinkansen"),
                tunnel = null,
                kmh = 285L,
            ),
            portal(
                id = "portal-tokaido-east",
                from = RegionID.JP_NAGOYA,
                to = RegionID.JP_TOKYO,
                latitude = 351_039_112L,
                longitude = 1_390_197_404L,
                heading = 98,
                systems = listOf("tokaidoshinkansen"),
                tunnel = "tokaido-shin-tanna-tunnel",
                kmh = 285L,
            ),
            portal(
                id = "portal-hokuriku-south",
                from = RegionID.JP_KANSAI,
                to = RegionID.JP_HOKURIKU,
                latitude = 357_476_813L,
                longitude = 1_361_350_306L,
                heading = 17,
                systems = listOf("hokurikushinkansen"),
                tunnel = "hokuriku-shin-hokuriku-tunnel",
                kmh = 260L,
            ),
        )

        /** Every portal the game knows (`BorderPortalCatalog.all`). */
        val all: List<BorderPortalSpec> get() = japan

        /** The portal named [id] among [portals], or `null` (`portal(id:in:)`). */
        fun portal(id: String, portals: List<BorderPortalSpec> = all): BorderPortalSpec? =
            portals.firstOrNull { compareAsSwift(it.id, id) == 0 }

        /** The portals among [portals] that [region] touches, in order (`portals(touching:in:)`). */
        fun portalsTouching(region: RegionID, portals: List<BorderPortalSpec> = all): List<BorderPortalSpec> =
            portals.filter { it.regionAcross(region) != null }

        /** The portals among [portals] between [a] and [b], in order (`portals(between:and:in:)`). */
        fun portalsBetween(
            a: RegionID,
            b: RegionID,
            portals: List<BorderPortalSpec> = all,
        ): List<BorderPortalSpec> = portals.filter { it.connects(a, b) }

        /** The regions reached from [region] through [portals], once each in [RegionID] order (`neighbours(of:in:)`). */
        fun neighbours(region: RegionID, portals: List<BorderPortalSpec> = all): List<RegionID> {
            val across = portals.mapNotNull { it.regionAcross(region) }
            return RegionID.entries.filter { it in across }
        }

        private fun portal(
            id: String,
            from: RegionID,
            to: RegionID,
            latitude: Long,
            longitude: Long,
            heading: Int,
            systems: List<String>,
            tunnel: String?,
            kmh: Long,
        ): BorderPortalSpec = checkNotNull(
            GeoAnchor.create(latitude, longitude)?.let { position ->
                BorderPortalSpec.create(id, from, to, position, heading, systems, tunnel, kmh)
            },
        ) { "BorderPortalCatalog: $id is out of shape" }
    }

    // endregion

    // region Region statistical snapshot

    /** A part of the day a line's service is counted in (`ServicePeriod`). */
    enum class ServicePeriod(override val rawValue: String) : MultiRegionRawValue {
        MORNING_PEAK("morningPeak"),
        OFF_PEAK("offPeak"),
        EVENING_PEAK("eveningPeak"),
        LATE_NIGHT("lateNight"),
        ;

        companion object {
            /** Whether [periods] follow the strict order of [entries], none twice (`ServicePeriod.inOrder(_:)`). */
            fun inOrder(periods: List<ServicePeriod>): Boolean =
                periods.zipWithNext().all { (first, second) -> first.ordinal < second.ordinal }

            fun fromJson(json: JsonValue): ServicePeriod {
                val raw = MultiRegionJson.asText(json)
                return entries.firstOrNull { compareAsSwift(it.rawValue, raw) == 0 }
                    ?: throw MultiRegionDecodingException("\"$raw\" is not a ServicePeriod.")
            }

            fun fromJson(text: String): ServicePeriod = fromJson(MultiRegionJson.parse(text))
        }
    }

    /**
     * How a region ran when the player left it or at midnight
     * (`RegionStatisticalSnapshot`).
     */
    @ConsistentCopyVisibility
    data class RegionStatisticalSnapshot private constructor(
        val regionID: RegionID,
        val capturedAtSeconds: Long,
        val dailyRevenue: Money,
        val dailyOperatingCost: Money,
        val cityGrowthRate: Long,
        val lineMetrics: List<LineMetrics>,
        val portalFlows: List<PortalFlow>,
    ) : MultiRegionEncodable {
        /** A line's service through the day (`RegionStatisticalSnapshot.LineMetrics`). */
        @ConsistentCopyVisibility
        data class LineMetrics private constructor(
            val lineID: String,
            val periods: List<PeriodMetrics>,
        ) : MultiRegionEncodable {
            override fun toJson(): JsonValue = MultiRegionJson.obj(
                "lineID" to MultiRegionJson.text(lineID),
                "periods" to MultiRegionJson.array(periods),
            )

            companion object {
                fun create(lineID: String, periods: List<PeriodMetrics>): LineMetrics? {
                    if (lineID.isEmpty() || !ServicePeriod.inOrder(periods.map { it.period })) return null
                    return LineMetrics(lineID = lineID, periods = periods.toList())
                }

                fun fromJson(json: JsonValue): LineMetrics {
                    val container = MultiRegionJsonObject(json)
                    val lineID = container.text("lineID")
                    val periods = container.optional("periods")?.let {
                        MultiRegionJson.list(it, PeriodMetrics::fromJson)
                    } ?: emptyList()
                    return create(lineID = lineID, periods = periods)
                        ?: throw MultiRegionDecodingException(
                            "A line has a name and its parts of the day in order, each once.",
                        )
                }

                fun fromJson(text: String): LineMetrics = fromJson(MultiRegionJson.parse(text))
            }
        }

        /** A line's service in one part of the day (`RegionStatisticalSnapshot.PeriodMetrics`). */
        @ConsistentCopyVisibility
        data class PeriodMetrics private constructor(
            val period: ServicePeriod,
            val headwaySeconds: Long,
            val seatsPerHour: Long,
            val onTimePerMille: Int,
            val averageDelaySeconds: Long,
            val delays: DelaySpread,
        ) : MultiRegionEncodable {
            override fun toJson(): JsonValue = MultiRegionJson.obj(
                "period" to period.toJson(),
                "headwaySeconds" to MultiRegionJson.number(headwaySeconds),
                "seatsPerHour" to MultiRegionJson.number(seatsPerHour),
                "onTimePerMille" to MultiRegionJson.number(onTimePerMille.toLong()),
                "averageDelaySeconds" to MultiRegionJson.number(averageDelaySeconds),
                "delays" to delays.toJson(),
            )

            companion object {
                fun create(
                    period: ServicePeriod,
                    headwaySeconds: Long,
                    seatsPerHour: Long,
                    onTimePerMille: Int,
                    averageDelaySeconds: Long,
                    delays: DelaySpread,
                ): PeriodMetrics? {
                    if (headwaySeconds < 0L ||
                        seatsPerHour < 0L ||
                        onTimePerMille !in 0..1_000 ||
                        averageDelaySeconds < 0L
                    ) {
                        return null
                    }
                    return PeriodMetrics(
                        period = period,
                        headwaySeconds = headwaySeconds,
                        seatsPerHour = seatsPerHour,
                        onTimePerMille = onTimePerMille,
                        averageDelaySeconds = averageDelaySeconds,
                        delays = delays,
                    )
                }

                fun fromJson(json: JsonValue): PeriodMetrics {
                    val container = MultiRegionJsonObject(json)
                    val onTimeLong = container.long("onTimePerMille")
                    val onTime = if (onTimeLong in 0L..1_000L) onTimeLong.toInt() else -1
                    return create(
                        period = ServicePeriod.fromJson(container.value("period")),
                        headwaySeconds = container.long("headwaySeconds"),
                        seatsPerHour = container.long("seatsPerHour"),
                        onTimePerMille = onTime,
                        averageDelaySeconds = container.optional("averageDelaySeconds")?.let(MultiRegionJson::asLong) ?: 0L,
                        delays = container.optional("delays")?.let(DelaySpread::fromJson) ?: DelaySpread.EMPTY,
                    ) ?: throw MultiRegionDecodingException(
                        "A part of the day's figures are 0 or more, its on-time share at most 1000 per mille.",
                    )
                }

                fun fromJson(text: String): PeriodMetrics = fromJson(MultiRegionJson.parse(text))
            }
        }

        /** How many trains fell into each lateness bucket (`RegionStatisticalSnapshot.DelaySpread`). */
        @ConsistentCopyVisibility
        data class DelaySpread private constructor(
            val withinOneMinute: Long,
            val withinFiveMinutes: Long,
            val withinFifteenMinutes: Long,
            val overFifteenMinutes: Long,
        ) : MultiRegionEncodable {
            override fun toJson(): JsonValue = MultiRegionJson.obj(
                "withinOneMinute" to MultiRegionJson.number(withinOneMinute),
                "withinFiveMinutes" to MultiRegionJson.number(withinFiveMinutes),
                "withinFifteenMinutes" to MultiRegionJson.number(withinFifteenMinutes),
                "overFifteenMinutes" to MultiRegionJson.number(overFifteenMinutes),
            )

            companion object {
                /** No trains (`DelaySpread.empty`). */
                val EMPTY: DelaySpread = DelaySpread(0L, 0L, 0L, 0L)

                fun create(
                    withinOneMinute: Long,
                    withinFiveMinutes: Long,
                    withinFifteenMinutes: Long,
                    overFifteenMinutes: Long,
                ): DelaySpread? {
                    if (withinOneMinute < 0L ||
                        withinFiveMinutes < 0L ||
                        withinFifteenMinutes < 0L ||
                        overFifteenMinutes < 0L
                    ) {
                        return null
                    }
                    return DelaySpread(withinOneMinute, withinFiveMinutes, withinFifteenMinutes, overFifteenMinutes)
                }

                fun fromJson(json: JsonValue): DelaySpread {
                    val container = MultiRegionJsonObject(json)
                    return create(
                        withinOneMinute = container.optional("withinOneMinute")?.let(MultiRegionJson::asLong) ?: 0L,
                        withinFiveMinutes = container.optional("withinFiveMinutes")?.let(MultiRegionJson::asLong) ?: 0L,
                        withinFifteenMinutes = container.optional("withinFifteenMinutes")?.let(MultiRegionJson::asLong) ?: 0L,
                        overFifteenMinutes = container.optional("overFifteenMinutes")?.let(MultiRegionJson::asLong) ?: 0L,
                    ) ?: throw MultiRegionDecodingException("Trains are counted 0 or more.")
                }

                fun fromJson(text: String): DelaySpread = fromJson(MultiRegionJson.parse(text))
            }
        }

        /** Daily passengers and train headways through one portal (`RegionStatisticalSnapshot.PortalFlow`). */
        @ConsistentCopyVisibility
        data class PortalFlow private constructor(
            val portalID: String,
            val outboundPassengers: Long,
            val inboundPassengers: Long,
            val headways: List<PortalHeadway>,
        ) : MultiRegionEncodable {
            override fun toJson(): JsonValue = MultiRegionJson.obj(
                "portalID" to MultiRegionJson.text(portalID),
                "outboundPassengers" to MultiRegionJson.number(outboundPassengers),
                "inboundPassengers" to MultiRegionJson.number(inboundPassengers),
                "headways" to MultiRegionJson.array(headways),
            )

            companion object {
                fun create(
                    portalID: String,
                    outboundPassengers: Long,
                    inboundPassengers: Long,
                    headways: List<PortalHeadway>,
                ): PortalFlow? {
                    if (portalID.isEmpty() ||
                        outboundPassengers < 0L ||
                        inboundPassengers < 0L ||
                        !ServicePeriod.inOrder(headways.map { it.period })
                    ) {
                        return null
                    }
                    return PortalFlow(
                        portalID = portalID,
                        outboundPassengers = outboundPassengers,
                        inboundPassengers = inboundPassengers,
                        headways = headways.toList(),
                    )
                }

                fun fromJson(json: JsonValue): PortalFlow {
                    val container = MultiRegionJsonObject(json)
                    val headways = container.optional("headways")?.let {
                        MultiRegionJson.list(it, PortalHeadway::fromJson)
                    } ?: emptyList()
                    return create(
                        portalID = container.text("portalID"),
                        outboundPassengers = container.optional("outboundPassengers")?.let(MultiRegionJson::asLong) ?: 0L,
                        inboundPassengers = container.optional("inboundPassengers")?.let(MultiRegionJson::asLong) ?: 0L,
                        headways = headways,
                    ) ?: throw MultiRegionDecodingException(
                        "A portal's flow names it, counts 0 or more and has its parts of the day in order, each once.",
                    )
                }

                fun fromJson(text: String): PortalFlow = fromJson(MultiRegionJson.parse(text))
            }
        }

        /** Directional headways through a portal in one period (`RegionStatisticalSnapshot.PortalHeadway`). */
        @ConsistentCopyVisibility
        data class PortalHeadway private constructor(
            val period: ServicePeriod,
            val outboundHeadwaySeconds: Long,
            val inboundHeadwaySeconds: Long,
        ) : MultiRegionEncodable {
            override fun toJson(): JsonValue = MultiRegionJson.obj(
                "period" to period.toJson(),
                "outboundHeadwaySeconds" to MultiRegionJson.number(outboundHeadwaySeconds),
                "inboundHeadwaySeconds" to MultiRegionJson.number(inboundHeadwaySeconds),
            )

            companion object {
                fun create(
                    period: ServicePeriod,
                    outboundHeadwaySeconds: Long,
                    inboundHeadwaySeconds: Long,
                ): PortalHeadway? {
                    if (outboundHeadwaySeconds < 0L || inboundHeadwaySeconds < 0L) return null
                    return PortalHeadway(
                        period = period,
                        outboundHeadwaySeconds = outboundHeadwaySeconds,
                        inboundHeadwaySeconds = inboundHeadwaySeconds,
                    )
                }

                fun fromJson(json: JsonValue): PortalHeadway {
                    val container = MultiRegionJsonObject(json)
                    return create(
                        period = ServicePeriod.fromJson(container.value("period")),
                        outboundHeadwaySeconds = container.optional("outboundHeadwaySeconds")?.let(MultiRegionJson::asLong) ?: 0L,
                        inboundHeadwaySeconds = container.optional("inboundHeadwaySeconds")?.let(MultiRegionJson::asLong) ?: 0L,
                    ) ?: throw MultiRegionDecodingException("A portal's headways are 0 or more.")
                }

                fun fromJson(text: String): PortalHeadway = fromJson(MultiRegionJson.parse(text))
            }
        }

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "regionID" to regionID.toJson(),
            "capturedAtSeconds" to MultiRegionJson.number(capturedAtSeconds),
            "dailyRevenue" to dailyRevenue.toJson(),
            "dailyOperatingCost" to dailyOperatingCost.toJson(),
            "cityGrowthRate" to MultiRegionJson.number(cityGrowthRate),
            "lineMetrics" to MultiRegionJson.array(lineMetrics),
            "portalFlows" to MultiRegionJson.array(portalFlows),
        )

        companion object {
            /** Empty ledger for [regionID] taken at second 0 (`init(emptyLedgerFor:)`). */
            fun emptyLedgerFor(regionID: RegionID): RegionStatisticalSnapshot = RegionStatisticalSnapshot(
                regionID = regionID,
                capturedAtSeconds = 0L,
                dailyRevenue = Money.ZERO,
                dailyOperatingCost = Money.ZERO,
                cityGrowthRate = 0L,
                lineMetrics = emptyList(),
                portalFlows = emptyList(),
            )

            fun create(
                regionID: RegionID,
                capturedAtSeconds: Long,
                dailyRevenue: Money,
                dailyOperatingCost: Money,
                cityGrowthRate: Long,
                lineMetrics: List<LineMetrics>,
                portalFlows: List<PortalFlow>,
            ): RegionStatisticalSnapshot? {
                if (capturedAtSeconds < 0L ||
                    dailyRevenue < Money.ZERO ||
                    dailyOperatingCost < Money.ZERO ||
                    !isUnique(lineMetrics.map { it.lineID }) ||
                    !isUnique(portalFlows.map { it.portalID })
                ) {
                    return null
                }
                return RegionStatisticalSnapshot(
                    regionID = regionID,
                    capturedAtSeconds = capturedAtSeconds,
                    dailyRevenue = dailyRevenue,
                    dailyOperatingCost = dailyOperatingCost,
                    cityGrowthRate = cityGrowthRate,
                    lineMetrics = lineMetrics.toList(),
                    portalFlows = portalFlows.toList(),
                )
            }

            fun fromJson(
                json: JsonValue,
                moneyScale: Long = MoneyEngine.DECODING_SCALE,
            ): RegionStatisticalSnapshot {
                val container = MultiRegionJsonObject(json)
                val lineMetrics = container.optional("lineMetrics")?.let {
                    MultiRegionJson.list(it, LineMetrics::fromJson)
                } ?: emptyList()
                val portalFlows = container.optional("portalFlows")?.let {
                    MultiRegionJson.list(it, PortalFlow::fromJson)
                } ?: emptyList()
                return create(
                    regionID = regionIdFromJson(container.value("regionID")),
                    capturedAtSeconds = container.long("capturedAtSeconds"),
                    dailyRevenue = MoneyEngine.ifPresent(container, "dailyRevenue", moneyScale),
                    dailyOperatingCost = MoneyEngine.ifPresent(container, "dailyOperatingCost", moneyScale),
                    cityGrowthRate = container.optional("cityGrowthRate")?.let(MultiRegionJson::asLong) ?: 0L,
                    lineMetrics = lineMetrics,
                    portalFlows = portalFlows,
                ) ?: throw MultiRegionDecodingException(
                    "A region's record has no time or amount below zero, and each line and portal once.",
                )
            }

            fun fromJson(
                text: String,
                moneyScale: Long = MoneyEngine.DECODING_SCALE,
            ): RegionStatisticalSnapshot = fromJson(MultiRegionJson.parse(text), moneyScale)
        }
    }

    // endregion

    // region Portal handover

    /**
     * A train handed from one region's map to the next through a portal
     * (`PortalHandover`).
     *
     * Swift's 64-bit `Int` fields (`carCount`, `manualDriveThrottle`,
     * `brakeStep`) are represented as `Long` to preserve the exact 64-bit
     * range.
     */
    @ConsistentCopyVisibility
    data class PortalHandover private constructor(
        val portalID: String,
        val fromRegion: RegionID,
        val toRegion: RegionID,
        val direction: Direction,
        val trainNumber: String,
        val serviceTier: String,
        val rollingStockID: String,
        val carCount: Long,
        val crossingTimeSeconds: Long,
        val delaySeconds: Long,
        val aboardPassengers: AboardPassengers,
        val cameraFollowToken: String?,
        val manualDriveThrottle: Long?,
        val brakeStep: Long?,
        val speedKmh: Long?,
    ) : MultiRegionEncodable {
        /** Direction along the line (`PortalHandover.Direction`). */
        enum class Direction(override val rawValue: String) : MultiRegionRawValue {
            UP("up"),
            DOWN("down"),
            ;

            companion object {
                fun fromJson(json: JsonValue): Direction {
                    val raw = MultiRegionJson.asText(json)
                    return entries.firstOrNull { compareAsSwift(it.rawValue, raw) == 0 }
                        ?: throw MultiRegionDecodingException("\"$raw\" is not a Direction.")
                }

                fun fromJson(text: String): Direction = fromJson(MultiRegionJson.parse(text))
            }
        }

        /** Passengers aboard and per-hub breakdown (`PortalHandover.AboardPassengers`). */
        @ConsistentCopyVisibility
        data class AboardPassengers private constructor(
            val total: Long,
            val byHub: List<HubCount>,
        ) : MultiRegionEncodable {
            override fun toJson(): JsonValue = MultiRegionJson.obj(
                "total" to MultiRegionJson.number(total),
                "byHub" to MultiRegionJson.array(byHub),
            )

            companion object {
                /** No one aboard (`AboardPassengers.empty`). */
                val EMPTY: AboardPassengers = AboardPassengers(0L, emptyList())

                fun create(total: Long, byHub: List<HubCount>): AboardPassengers? {
                    if (total < 0L || !isUnique(byHub.map { it.hubID })) return null
                    var sum = 0L
                    for (hub in byHub) {
                        val next = sum + hub.passengers
                        val overflow = ((sum xor next) and (hub.passengers xor next)) < 0L
                        if (overflow) return null
                        sum = next
                    }
                    if (sum > total) return null
                    return AboardPassengers(total = total, byHub = byHub.toList())
                }

                fun fromJson(json: JsonValue): AboardPassengers {
                    val container = MultiRegionJsonObject(json)
                    val byHub = container.optional("byHub")?.let {
                        MultiRegionJson.list(it, HubCount::fromJson)
                    } ?: emptyList()
                    return create(total = container.long("total"), byHub = byHub)
                        ?: throw MultiRegionDecodingException(
                            "The passengers aboard are 0 or more, each hub once, the hubs together at most the total.",
                        )
                }

                fun fromJson(text: String): AboardPassengers = fromJson(MultiRegionJson.parse(text))
            }
        }

        /** Passengers bound for one hub (`PortalHandover.HubCount`). */
        @ConsistentCopyVisibility
        data class HubCount private constructor(
            val hubID: String,
            val passengers: Long,
        ) : MultiRegionEncodable {
            override fun toJson(): JsonValue = MultiRegionJson.obj(
                "hubID" to MultiRegionJson.text(hubID),
                "passengers" to MultiRegionJson.number(passengers),
            )

            companion object {
                fun create(hubID: String, passengers: Long): HubCount? {
                    if (hubID.isEmpty() || passengers < 0L) return null
                    return HubCount(hubID = hubID, passengers = passengers)
                }

                fun fromJson(json: JsonValue): HubCount {
                    val container = MultiRegionJsonObject(json)
                    return create(hubID = container.text("hubID"), passengers = container.long("passengers"))
                        ?: throw MultiRegionDecodingException("A hub has a name and 0 or more passengers.")
                }

                fun fromJson(text: String): HubCount = fromJson(MultiRegionJson.parse(text))
            }
        }

        /** Whether it crosses through [portal] (`crosses(_:)`). */
        fun crosses(portal: BorderPortalSpec): Boolean =
            compareAsSwift(portal.id, portalID) == 0 && portal.connects(fromRegion, toRegion)

        /** Whether the player is riding or driving it (`isFollowed`). */
        val isFollowed: Boolean
            get() = cameraFollowToken != null ||
                manualDriveThrottle != null ||
                brakeStep != null ||
                speedKmh != null

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "portalID" to MultiRegionJson.text(portalID),
            "fromRegion" to fromRegion.toJson(),
            "toRegion" to toRegion.toJson(),
            "direction" to direction.toJson(),
            "trainNumber" to MultiRegionJson.text(trainNumber),
            "serviceTier" to MultiRegionJson.text(serviceTier),
            "rollingStockID" to MultiRegionJson.text(rollingStockID),
            "carCount" to MultiRegionJson.number(carCount),
            "crossingTimeSeconds" to MultiRegionJson.number(crossingTimeSeconds),
            "delaySeconds" to MultiRegionJson.number(delaySeconds),
            "aboardPassengers" to aboardPassengers.toJson(),
            "cameraFollowToken" to cameraFollowToken?.let(MultiRegionJson::text),
            "manualDriveThrottle" to manualDriveThrottle?.let(MultiRegionJson::number),
            "brakeStep" to brakeStep?.let(MultiRegionJson::number),
            "speedKmh" to speedKmh?.let(MultiRegionJson::number),
        )

        companion object {
            fun create(
                portalID: String,
                fromRegion: RegionID,
                toRegion: RegionID,
                direction: Direction,
                trainNumber: String,
                serviceTier: String,
                rollingStockID: String,
                carCount: Long,
                crossingTimeSeconds: Long,
                delaySeconds: Long,
                aboardPassengers: AboardPassengers,
                cameraFollowToken: String? = null,
                manualDriveThrottle: Long? = null,
                brakeStep: Long? = null,
                speedKmh: Long? = null,
            ): PortalHandover? {
                val power = manualDriveThrottle ?: 0L
                val brake = brakeStep ?: 0L
                if (portalID.isEmpty() ||
                    fromRegion == toRegion ||
                    trainNumber.isEmpty() ||
                    serviceTier.isEmpty() ||
                    rollingStockID.isEmpty() ||
                    carCount < 1L ||
                    crossingTimeSeconds < 0L ||
                    (cameraFollowToken != null && cameraFollowToken.isEmpty()) ||
                    power < 0L ||
                    brake < 0L ||
                    (power > 0L && brake > 0L) ||
                    (speedKmh != null && speedKmh !in 0L..MAXIMUM_SPEED_KMH)
                ) {
                    return null
                }
                return PortalHandover(
                    portalID = portalID,
                    fromRegion = fromRegion,
                    toRegion = toRegion,
                    direction = direction,
                    trainNumber = trainNumber,
                    serviceTier = serviceTier,
                    rollingStockID = rollingStockID,
                    carCount = carCount,
                    crossingTimeSeconds = crossingTimeSeconds,
                    delaySeconds = delaySeconds,
                    aboardPassengers = aboardPassengers,
                    cameraFollowToken = cameraFollowToken,
                    manualDriveThrottle = manualDriveThrottle,
                    brakeStep = brakeStep,
                    speedKmh = speedKmh,
                )
            }

            fun fromJson(json: JsonValue): PortalHandover {
                val container = MultiRegionJsonObject(json)
                return create(
                    portalID = container.text("portalID"),
                    fromRegion = regionIdFromJson(container.value("fromRegion")),
                    toRegion = regionIdFromJson(container.value("toRegion")),
                    direction = Direction.fromJson(container.value("direction")),
                    trainNumber = container.text("trainNumber"),
                    serviceTier = container.text("serviceTier"),
                    rollingStockID = container.text("rollingStockID"),
                    carCount = container.long("carCount"),
                    crossingTimeSeconds = container.long("crossingTimeSeconds"),
                    delaySeconds = container.optional("delaySeconds")?.let(MultiRegionJson::asLong) ?: 0L,
                    aboardPassengers = container.optional("aboardPassengers")?.let(AboardPassengers::fromJson)
                        ?: AboardPassengers.EMPTY,
                    cameraFollowToken = container.optional("cameraFollowToken")?.let(MultiRegionJson::asText),
                    manualDriveThrottle = container.optional("manualDriveThrottle")?.let(MultiRegionJson::asLong),
                    brakeStep = container.optional("brakeStep")?.let(MultiRegionJson::asLong),
                    speedKmh = container.optional("speedKmh")?.let(MultiRegionJson::asLong),
                ) ?: throw MultiRegionDecodingException(
                    "A handover names its portal, two regions, its train and at least one car, and its cab within the game's limits.",
                )
            }

            fun fromJson(text: String): PortalHandover = fromJson(MultiRegionJson.parse(text))
        }
    }

    // endregion
}
