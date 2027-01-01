package io.github.a91453.railwaygame

/*
 * Decision 2520: the world's rules, the government's contracts and freight
 * through `Sources/GameCoreC/ContractsFreightBridge.swift`. Decision 2527: the
 * deeper economy's switch and a station's freight yard, too. Decision 2534:
 * and what a yard sends, goods or building materials.
 *
 * Pure Kotlin, JVM-testable. GameCore decides everything: this reads its
 * snapshot into what [ContractsFreightPresenter] takes, asks it for one change
 * at a time and names its answer. Malformed JSON is `null`, never an
 * exception. Everything the player can press carries the world it was shown of
 * ([ContractsFreightState.worldEpoch]) and what it showed.
 */

private const val CONTRACTS_FREIGHT_SCHEMA = 1L

/** A station with a freight yard, or with building materials. */
internal data class ContractsFreightStation(
    val id: Long,
    val name: String,
    val point: CatalogPlanPoint,
    /** What its yard is made in a day, which only GameCore can say: it reads the land. */
    val supplyTonsPerDay: Long,
    /** Whether iOS would offer express here. */
    val canSetExpress: Boolean,
    /** Whether the cargo let off at its yard is also sold outside (`GameWorld.sellsCargoOutside(at:)`). */
    val sellsOutside: Boolean,
)

/** A line of a world with freight. */
internal data class ContractsFreightLine(
    val id: Long,
    val name: String,
    val isFreight: Boolean,
    /** Whether iOS would let it be changed: there is a yard, and no train on the line. */
    val canSetFreight: Boolean,
    val trainCount: Int,
    /** Its trains, for a freight line only. */
    val trains: List<FreightEngine.Train>,
)

/** The world's rules, contracts and freight at one moment (`rg_world_contracts_freight_json`). */
internal data class ContractsFreightState(
    /** Which opened world this is of; 0 for none. */
    val worldEpoch: Long,
    val second: Long,
    val mode: EconomyMode,
    val rules: WorldRuleModifiers,
    /** Whether the rules are a scenario's own. */
    val rulesAreFixed: Boolean,
    /** `null` while the deeper economy is off. */
    val economyDepth: EconomyDepth?,
    /** The lines the contracts name, with what they made in the last week. */
    val contractLines: List<GovernmentContractsLine>,
    val contractLineNames: Map<Long, String>,
    val airportNames: Map<Long, TrilingualLabel>,
    /** `null` while freight is off. */
    val freight: FreightEngine.State?,
    /** Whether the stations by the map's edge are outside connections. */
    val outsideConnections: Boolean,
    val stations: List<ContractsFreightStation>,
    val lines: List<ContractsFreightLine>,
    /** What a freight yard costs at this world's rules. */
    val yardPrice: Money,
    val freightRevenueToday: Money,
    val exportRevenueToday: Money,
) {
    /** What [ContractsFreightPresenter.present] takes. */
    fun input(): ContractsFreightInput = ContractsFreightInput(
        ruleModifiers = rules,
        rulesAreFixed = rulesAreFixed,
        isManagedMode = mode == EconomyMode.MANAGEMENT,
        economyDepth = economyDepth,
        nowSeconds = second,
        lineNames = contractLineNames,
        airportNames = airportNames,
        contractLines = contractLines,
        freightWorld = FreightEngine.World(
            freight = freight,
            now = GameTime(second),
            accounts = CompanyAccounts(mode = mode),
            ruleModifiers = rules,
            stations = stations.map { FreightEngine.Station(it.id, it.point) },
            lines = lines.map { line -> FreightEngine.Line(line.id, line.isFreight, line.trains.map { it.id }) },
            trains = lines.flatMap { it.trains },
        ),
        stationNames = stations.associate { it.id to it.name },
        freightLineNames = lines.associate { it.id to it.name },
        dailyFreightRevenueCents = freightRevenueToday.amount,
        dailyExportRevenueCents = exportRevenueToday.amount,
        yardSupplyTons = stations.associate { it.id to it.supplyTonsPerDay },
    )

    fun isOnOffer(contractId: Long): Boolean = economyDepth?.offer?.id == contractId

    fun isInHand(contractId: Long): Boolean = economyDepth?.active.orEmpty().any { it.id == contractId }

    /** Whether [stationId]'s yard sends express; `null` without a yard. */
    fun isExpress(stationId: Long): Boolean? = freight?.facilities?.firstOrNull { it.station == stationId }?.isExpress

    /** What [stationId]'s yard sends; `null` without a yard. */
    fun product(stationId: Long): ExpressCargoKind? = freight?.facilities?.firstOrNull { it.station == stationId }?.product

    fun line(lineId: Long): ContractsFreightLine? = lines.firstOrNull { it.id == lineId }

    // region What the player can press: `null` where there is nothing to press

    fun rulesRequest(rules: WorldRuleModifiers): ContractsFreightRequest? =
        if (rulesAreFixed) null else ContractsFreightRequest.SetRules(worldEpoch, this.rules, rules)

    /** As on iOS: turned on only for a managed company, turned off anywhere but in a scenario. */
    fun economyDepthRequest(enabled: Boolean): ContractsFreightRequest? {
        val shown = economyDepth != null
        if (enabled == shown || rulesAreFixed || (enabled && mode != EconomyMode.MANAGEMENT)) return null
        return ContractsFreightRequest.SetEconomyDepth(worldEpoch, shown, enabled)
    }

    /** iOS's `economyDepthHoldsSomething`: what is lost when the deeper economy is turned off. */
    val economyDepthHoldsSomething: Boolean
        get() = economyDepth != null &&
            (economyDepth.active.isNotEmpty() || economyDepth.owed > Money.ZERO || freight?.facilities.orEmpty().any { it.isExpress })

    /** Stays with both contracts in hand, so that GameCore's answer can say why not. */
    fun acceptRequest(contractId: Long): ContractsFreightRequest? =
        if (isOnOffer(contractId)) ContractsFreightRequest.Accept(worldEpoch, contractId) else null

    /** Turns down a contract on offer, or gives up one in hand: whichever it is here. */
    fun declineRequest(contractId: Long): ContractsFreightRequest? = when {
        isOnOffer(contractId) -> ContractsFreightRequest.Decline(worldEpoch, contractId, shownInHand = false)
        isInHand(contractId) -> ContractsFreightRequest.Decline(worldEpoch, contractId, shownInHand = true)
        else -> null
    }

    fun expressRequest(stationId: Long, enabled: Boolean): ContractsFreightRequest? {
        if (stations.none { it.id == stationId && it.canSetExpress }) return null
        val shown = isExpress(stationId) ?: return null
        return ContractsFreightRequest.SetExpress(worldEpoch, stationId, shown, enabled)
    }

    /** `null` without a yard or building materials, and for what it sends already, as on iOS. */
    fun productRequest(stationId: Long, product: ExpressCargoKind): ContractsFreightRequest? {
        val shown = product(stationId)?.takeIf { it != product && freight?.buildingMaterials == true } ?: return null
        return ContractsFreightRequest.SetProduct(worldEpoch, stationId, shown, product)
    }

    /** `null` without freight, and where there is a yard. */
    fun buildYardRequest(stationId: Long): ContractsFreightRequest? =
        if (freight == null || isExpress(stationId) != null) null else ContractsFreightRequest.BuildYard(worldEpoch, stationId, yardPrice)

    fun removeYardRequest(stationId: Long): ContractsFreightRequest? =
        if (isExpress(stationId) == null) null else ContractsFreightRequest.RemoveYard(worldEpoch, stationId)

    fun lineFreightRequest(lineId: Long, isFreight: Boolean): ContractsFreightRequest? {
        val line = line(lineId)?.takeIf { it.canSetFreight } ?: return null
        return ContractsFreightRequest.SetLineFreight(worldEpoch, lineId, line.isFreight, isFreight)
    }

    // endregion

    companion object {
        /** `null` for no world, or for JSON that is not this snapshot's. */
        fun parse(json: ByteArray?, worldEpoch: Long): ContractsFreightState? = try {
            MiniJson.parseObject(json)?.let(::MultiRegionJsonObject)?.takeIf { it.long("schema") == CONTRACTS_FREIGHT_SCHEMA }?.let { read(it, worldEpoch) }
        } catch (_: MultiRegionDecodingException) {
            null
        } catch (_: ArithmeticException) {
            null
        }

        private fun read(world: MultiRegionJsonObject, worldEpoch: Long): ContractsFreightState {
            val depth = world.optional("contracts")?.let { depth(MultiRegionJsonObject(it)) }
            if (world.bool("economyDepth") != (depth != null)) {
                throw MultiRegionDecodingException("Contracts are told exactly while the deeper economy is on.")
            }
            val named = world.list("contractLines", ::MultiRegionJsonObject)
            return ContractsFreightState(
                worldEpoch = worldEpoch,
                second = world.long("second"),
                mode = world.enum("mode"),
                rules = rules(MultiRegionJsonObject(world.value("rules"))),
                rulesAreFixed = world.bool("rulesAreFixed"),
                economyDepth = depth,
                contractLines = named.map { line ->
                    GovernmentContractsLine(
                        id = line.long("id"),
                        stops = emptyList(),
                        days = line.list("days") { day ->
                            MultiRegionJsonObject(day).let { GovernmentContractsLineDay(it.long("day"), Money.fromJson(it.value("profit"))) }
                        },
                    )
                },
                contractLineNames = named.associate { it.long("id") to it.text("name") },
                airportNames = world.list("contractAirports", ::MultiRegionJsonObject).associate { airport ->
                    val english = airport.text("englishName")
                    airport.long("id") to TrilingualLabel(english, airport.text("name"), JAPANESE_AIRPORTS[english] ?: english)
                },
                freight = world.optional("freight")?.let { FreightEngine.State.fromJson(it) },
                outsideConnections = world.bool("outsideConnections"),
                stations = world.list("stations") { member ->
                    MultiRegionJsonObject(member).let {
                        ContractsFreightStation(
                            it.long("id"), it.text("name"), CatalogPlanPoint(it.long("x"), it.long("y")), it.long("supplyTonsPerDay"), it.bool("canSetExpress"),
                            it.bool("sellsOutside"),
                        )
                    }
                },
                lines = world.list("lines") { member ->
                    MultiRegionJsonObject(member).let { line ->
                        ContractsFreightLine(
                            line.long("id"), line.text("name"), line.bool("isFreight"), line.bool("canSetFreight"), line.int("trainCount"),
                            line.list("trains") { train ->
                                MultiRegionJsonObject(train).let { FreightEngine.Train(it.long("id"), it.long("cars"), calls = emptyList()) }
                            },
                        )
                    }
                },
                yardPrice = Money.fromJson(world.value("yardPrice")),
                freightRevenueToday = Money.fromJson(world.value("freightRevenueToday")),
                exportRevenueToday = Money.fromJson(world.value("exportRevenueToday")),
            )
        }

        /** Every value is asked for: one missing must not pass for the standard rule. */
        private fun rules(told: MultiRegionJsonObject) = WorldRuleModifiers(
            noCosts = told.bool("noCosts"),
            noVehicleRetirement = told.bool("noVehicleRetirement"),
            revenueMultiplierPermille = told.long("revenueMultiplierPermille"),
            constructionCostMultiplierPermille = told.long("constructionCostMultiplierPermille"),
            maintenanceCostMultiplierPermille = told.long("maintenanceCostMultiplierPermille"),
            misbuildRefundWindowSeconds = told.long("misbuildRefundWindowSeconds"),
            misbuildRefundPermille = told.long("misbuildRefundPermille"),
        )

        private fun depth(told: MultiRegionJsonObject): EconomyDepth {
            val seed = told.long("seed")
            if (seed !in 0L..UInt.MAX_VALUE.toLong()) throw MultiRegionDecodingException("\"seed\" is out of range.")
            val offers = told.list("offers", GovernmentContract::fromJson)
            if (offers.size > 1) throw MultiRegionDecodingException("A month offers one contract.")
            return EconomyDepth(
                seed = seed.toUInt(),
                regionMultiplier = told.long("regionMultiplier"),
                startedDay = told.long("startedDay"),
                offer = offers.firstOrNull(),
                active = told.list("active", GovernmentContract::fromJson),
                results = told.list("results", GovernmentContractResult::fromJson),
                owed = Money.fromJson(told.value("owed")),
                paid = Money.fromJson(told.value("paid")),
                punctualityPaid = Money.fromJson(told.value("punctualityPaid")),
                nextID = told.long("nextID"),
            )
        }

        /**
         * The airports' Japanese names by their English ones, as iOS's
         * translation table has them. One that is not here keeps its English
         * name, as on iOS.
         */
        val JAPANESE_AIRPORTS: Map<String, String> = mapOf(
            "Taipei Songshan Airport" to "台北松山空港",
            "Taichung International Airport" to "台中国際空港",
            "Kaohsiung International Airport" to "高雄国際空港",
            "Penghu Airport" to "澎湖空港",
            "Hualien Airport" to "花蓮空港",
            "Taitung Airport" to "台東空港",
            "Tainan Airport" to "台南空港",
            "Chiayi Airport" to "嘉義空港",
            "Qimei Airport" to "七美空港",
            "Lanyu Airport" to "蘭嶼空港",
            "Green Island Airport" to "緑島空港",
            "Hong Kong International Airport" to "香港国際空港",
            "Fukuoka Airport" to "福岡空港",
            "Aso Kumamoto Airport" to "阿蘇くまもと空港",
            "Kyushu Saga International Airport" to "九州佐賀国際空港",
            "Kitakyushu Airport" to "北九州空港",
            "Amakusa Airport" to "天草空港",
            "Nagasaki Airport" to "長崎空港",
            "Iki Airport" to "壱岐空港",
            "Kagoshima Airport" to "鹿児島空港",
            "Yamaguchi Ube Airport" to "山口宇部空港",
            "Iwakuni Kintaikyo Airport" to "岩国錦帯橋空港",
            "Oita Airport" to "大分空港",
            "Miyazaki Airport" to "宮崎空港",
            "Kansai International Airport" to "関西国際空港",
            "Osaka International Airport (Itami)" to "大阪国際空港（伊丹）",
            "Kobe Airport" to "神戸空港",
        )
    }
}

/** One press, with what it was shown of. */
internal sealed interface ContractsFreightRequest {
    val worldEpoch: Long

    data class SetRules(override val worldEpoch: Long, val shown: WorldRuleModifiers, val rules: WorldRuleModifiers) : ContractsFreightRequest

    data class SetEconomyDepth(override val worldEpoch: Long, val shown: Boolean, val enabled: Boolean) : ContractsFreightRequest

    data class Accept(override val worldEpoch: Long, val contractId: Long) : ContractsFreightRequest

    /** [shownInHand]: it was shown in hand, to be given up, rather than on offer, to be turned down. */
    data class Decline(override val worldEpoch: Long, val contractId: Long, val shownInHand: Boolean) : ContractsFreightRequest

    data class SetExpress(override val worldEpoch: Long, val stationId: Long, val shown: Boolean, val enabled: Boolean) : ContractsFreightRequest

    data class SetProduct(
        override val worldEpoch: Long,
        val stationId: Long,
        val shown: ExpressCargoKind,
        val product: ExpressCargoKind,
    ) : ContractsFreightRequest

    /** [shownPrice]: what the button said it costs, so that no more is paid than was read. */
    data class BuildYard(override val worldEpoch: Long, val stationId: Long, val shownPrice: Money) : ContractsFreightRequest

    data class RemoveYard(override val worldEpoch: Long, val stationId: Long) : ContractsFreightRequest

    data class SetLineFreight(override val worldEpoch: Long, val lineId: Long, val shown: Boolean, val isFreight: Boolean) : ContractsFreightRequest
}

/** GameCore's answer to a command. */
internal enum class ContractsFreightAnswer(val status: Int) {
    DONE(GameCoreNative.STATUS_OK),

    /** There is a yard already. */
    ALREADY_THERE(GameCoreNative.STATUS_ALREADY_OWNED),
    INSUFFICIENT_FUNDS(GameCoreNative.STATUS_INSUFFICIENT_FUNDS),

    /** No such contract, line, station or yard any more. */
    GONE(GameCoreNative.STATUS_INVALID_TARGET),

    /** The rules are a scenario's own. */
    LOCKED(GameCoreNative.STATUS_LOCKED),

    /** The deeper economy is a managed company's. */
    NEEDS_MANAGEMENT(GameCoreNative.STATUS_NEEDS_MANAGEMENT),
    CONTRACTS_FULL(GameCoreNative.STATUS_CONTRACTS_FULL),

    /** The game has no deeper economy, freight or building materials. */
    NOT_ENABLED(GameCoreNative.STATUS_NOT_ENABLED),
    TRAIN_ON_LINE(GameCoreNative.STATUS_TRAIN_ON_LINE),
    FAILED(GameCoreNative.STATUS_FAILED),
    ;

    companion object {
        fun of(status: Int): ContractsFreightAnswer = entries.firstOrNull { it.status == status } ?: FAILED
    }
}

/** What GameCore is asked, on a world's handle and only on the thread that keeps the world. */
internal interface ContractsFreightCore {
    fun state(world: Long, worldEpoch: Long): ContractsFreightState?

    fun setRules(world: Long, rules: WorldRuleModifiers): ContractsFreightAnswer

    fun setEconomyDepth(world: Long, enabled: Boolean): ContractsFreightAnswer

    fun accept(world: Long, contractId: Long): ContractsFreightAnswer

    fun decline(world: Long, contractId: Long): ContractsFreightAnswer

    fun setExpress(world: Long, stationId: Long, enabled: Boolean): ContractsFreightAnswer

    fun setProduct(world: Long, stationId: Long, product: ExpressCargoKind): ContractsFreightAnswer

    fun buildYard(world: Long, stationId: Long): ContractsFreightAnswer

    fun removeYard(world: Long, stationId: Long): ContractsFreightAnswer

    fun setLineFreight(world: Long, lineId: Long, isFreight: Boolean): ContractsFreightAnswer
}

/** The functions themselves. */
internal object ContractsFreightBridge : ContractsFreightCore {
    override fun state(world: Long, worldEpoch: Long): ContractsFreightState? =
        ContractsFreightState.parse(GameCoreNative.contractsFreightJson(world), worldEpoch)

    override fun setRules(world: Long, rules: WorldRuleModifiers): ContractsFreightAnswer = ContractsFreightAnswer.of(
        GameCoreNative.setRuleModifiers(
            world,
            noCosts = rules.noCosts,
            noVehicleRetirement = rules.noVehicleRetirement,
            revenuePermille = rules.revenueMultiplierPermille,
            constructionPermille = rules.constructionCostMultiplierPermille,
            maintenancePermille = rules.maintenanceCostMultiplierPermille,
            refundWindowSeconds = rules.misbuildRefundWindowSeconds,
            refundPermille = rules.misbuildRefundPermille,
        ),
    )

    override fun setEconomyDepth(world: Long, enabled: Boolean): ContractsFreightAnswer =
        ContractsFreightAnswer.of(GameCoreNative.setEconomyDepth(world, enabled))

    override fun accept(world: Long, contractId: Long): ContractsFreightAnswer =
        ContractsFreightAnswer.of(GameCoreNative.acceptGovernmentContract(world, contractId))

    override fun decline(world: Long, contractId: Long): ContractsFreightAnswer =
        ContractsFreightAnswer.of(GameCoreNative.declineGovernmentContract(world, contractId))

    override fun setExpress(world: Long, stationId: Long, enabled: Boolean): ContractsFreightAnswer =
        ContractsFreightAnswer.of(GameCoreNative.setStationFreightExpress(world, stationId, enabled))

    override fun setProduct(world: Long, stationId: Long, product: ExpressCargoKind): ContractsFreightAnswer = ContractsFreightAnswer.of(
        GameCoreNative.setStationFreightProduct(
            world,
            stationId,
            when (product) {
                ExpressCargoKind.GOODS -> GameCoreNative.FREIGHT_GOODS
                ExpressCargoKind.MATERIALS -> GameCoreNative.FREIGHT_MATERIALS
            },
        ),
    )

    override fun buildYard(world: Long, stationId: Long): ContractsFreightAnswer =
        ContractsFreightAnswer.of(GameCoreNative.buildFreightFacility(world, stationId))

    override fun removeYard(world: Long, stationId: Long): ContractsFreightAnswer =
        ContractsFreightAnswer.of(GameCoreNative.removeFreightFacility(world, stationId))

    override fun setLineFreight(world: Long, lineId: Long, isFreight: Boolean): ContractsFreightAnswer =
        ContractsFreightAnswer.of(GameCoreNative.setLineFreight(world, lineId, isFreight))
}

/** The GameCore thread's side of the cards: every call is made on that thread, with the world it has open. */
internal class ContractsFreightDesk(private val core: ContractsFreightCore = ContractsFreightBridge) {
    fun state(world: Long, worldEpoch: Long): ContractsFreightState? = core.state(world, worldEpoch)

    /**
     * What became of [request]; `null`, with nothing asked, when it was made
     * of another world than the open one ([worldEpoch]), whose contract, line
     * or station of that number is not the one shown, or when what it showed
     * has changed since: a second tap must not give up the contract the first
     * one took, halve a yard's stock again, nor pay for a second yard; and
     * express pressed just after building materials were chosen must not turn
     * the yard back to goods.
     */
    fun apply(world: Long, worldEpoch: Long, request: ContractsFreightRequest): ContractsFreightAnswer? {
        if (request.worldEpoch != worldEpoch) return null
        val now = state(world, worldEpoch) ?: return ContractsFreightAnswer.FAILED
        return when (request) {
            is ContractsFreightRequest.SetRules ->
                if (now.rules == request.shown) core.setRules(world, request.rules) else null
            is ContractsFreightRequest.SetEconomyDepth ->
                if ((now.economyDepth != null) == request.shown) core.setEconomyDepth(world, request.enabled) else null
            is ContractsFreightRequest.Accept ->
                if (now.isOnOffer(request.contractId)) core.accept(world, request.contractId) else null
            is ContractsFreightRequest.Decline -> {
                val stands = if (request.shownInHand) now.isInHand(request.contractId) else now.isOnOffer(request.contractId)
                if (stands) core.decline(world, request.contractId) else null
            }
            is ContractsFreightRequest.SetExpress ->
                if (now.expressRequest(request.stationId, request.enabled) == request) core.setExpress(world, request.stationId, request.enabled) else null
            is ContractsFreightRequest.SetProduct ->
                if (now.productRequest(request.stationId, request.product) == request) core.setProduct(world, request.stationId, request.product) else null
            is ContractsFreightRequest.BuildYard ->
                if (now.buildYardRequest(request.stationId) == request) core.buildYard(world, request.stationId) else null
            is ContractsFreightRequest.RemoveYard ->
                if (now.isExpress(request.stationId) != null) core.removeYard(world, request.stationId) else null
            is ContractsFreightRequest.SetLineFreight ->
                if (now.line(request.lineId)?.isFreight == request.shown) core.setLineFreight(world, request.lineId, request.isFreight) else null
        }
    }
}
