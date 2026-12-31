package io.github.a91453.railwaygame

/*
 * Decision 2098 (Android port of iOS decision 1566, RAIL-IC-FARE-CLEARING-GATE-SPEC):
 * what one stored-value IC card does at the gates when its holder rides across
 * operators. A tap-in opens a trip; a tap-out closes it, cutting a through-running
 * trip at the virtual boundary station into one leg per operator, taking off the
 * through discount, the rider's concession and a gated transfer discount when the
 * gap since the last exit falls inside the window, and splitting what the card
 * actually paid between the operators and the clearing house so that not one minor
 * unit is lost. It also decides what happens with no tap-in, a same-station return,
 * a forgotten tap-out, a balance too low to enter and a fare that would overdraw
 * the card past its limit.
 *
 * [RailICFareClearingGateEngine] runs it. Whole numbers only: money in each card's
 * minor unit (`minorUnits`: New Taiwan dollars, yen, Hong Kong cents, euro cents),
 * times in seconds after the service day's midnight (`seconds`), distances in
 * metres (`meters`) and rates in per-mille (`permille`). Nothing here runs a train,
 * changes a save or touches GameCore.
 *
 * Value by value the same as `Sources/GamePresentation/RailICFareClearingGateSpec.swift`.
 * `RailICFareClearingGateEngineTest` reads the Swift files and holds this one to them,
 * so change the two together.
 */

// Enumerations

/** The four regional stored-value card systems. */
internal enum class RailICFareClearingCardSystem(val rawValue: String) {
    /** EasyCard: TRA, Taipei Metro and the Taoyuan Airport MRT, in New Taiwan dollars. */
    EASY_CARD_NTD("easyCardNTD"),

    /** manaca and Suica (mutual use): Meitetsu, the Nagoya subway, JR East and Tokyo Metro, in yen. */
    MANACA_SUICA_JPY("manacaSuicaJPY"),

    /** Octopus: the MTR heavy rail and the Light Rail, in Hong Kong cents. */
    OCTOPUS_HKD("octopusHKD"),

    /** Waltti in Rovaniemi: the Linkkari buses and the player's own line, in euro cents. */
    WALTTI_EUR("walttiEUR"),
}

/** The regions the scenarios come from. */
internal enum class RailICFareClearingRegion(val rawValue: String) {
    TAIPEI("taipei"),
    NAGOYA("nagoya"),
    TOKYO("tokyo"),
    HONG_KONG("hongKong"),
    ROVANIEMI("rovaniemi"),
}

/** Who the card belongs to, which picks a fare multiplier. */
internal enum class RailICFareClearingRiderProfile(val rawValue: String) {
    ADULT("adult"),
    SENIOR("senior"),
    STUDENT("student"),
    CHILD("child"),
}

/** What the exit gate does when the card has no tap-in. */
internal enum class RailICFareClearingMissingEntryPolicy(val rawValue: String) {
    /** The gate stays shut; the rider goes to the fare adjustment machine. */
    BLOCK_AT_GATE("blockAtGate"),

    /** The exit operator's highest fare is charged and the gate opens. */
    CHARGE_MAX_FARE("chargeMaxFare"),

    /** The exit operator's starting fare plus a fixed penalty is charged. */
    CHARGE_MINIMUM_PENALTY("chargeMinimumPenalty"),

    /** The highest fare is charged, the gate opens and the card is locked until a counter clears it. */
    MAX_FARE_LOCK_PENDING("maxFareLockPending"),
}

/** What a transfer window is measured from. */
internal enum class RailICFareClearingTransferAnchor(val rawValue: String) {
    /** From the previous trip's tap-out to this trip's tap-in. */
    PREVIOUS_EXIT("previousExit"),

    /** From the first tap-in of the chain of transfers (a timed ticket). */
    JOURNEY_START("journeyStart"),
}

/** How a transfer discount is worked out. */
internal enum class RailICFareClearingTransferMode(val rawValue: String) {
    /** A fixed amount off, never more than the trip's fare. */
    FIXED_DISCOUNT("fixedDiscount"),

    /** The trip is free up to a cap. */
    WAIVE_UP_TO_CAP("waiveUpToCap"),

    /** The trip pays only what it costs above the dearest trip already paid in the chain (a zone upgrade). */
    UPGRADE_DIFFERENCE("upgradeDifference"),
}

/** Where a value comes from. */
internal enum class RailICFareClearingProvenanceKind(val rawValue: String) {
    /** A public railway fact (a through service, a gated transfer, a card). */
    PUBLIC_FACT("publicFact"),

    /** A formula or identity that holds by arithmetic. */
    EXACT_MATH("exactMath"),

    /** A number the game chose; listed by the audit's `--pending`. */
    GAME_DEFAULT("gameDefault"),
}

/** What a card event is. */
internal enum class RailICFareClearingEventKind(val rawValue: String) {
    TAP_IN("tapIn"),
    TAP_OUT("tapOut"),
    TOP_UP("topUp"),

    /** A station counter clears a card locked for review. */
    COUNTER_CLEAR("counterClear"),
}

/** Why a card may not pass a gate before anything else is checked. */
internal enum class RailICFareClearingLock(val rawValue: String) {
    NONE("none"),

    /** The balance is below zero; a top-up that brings it to zero or more unlocks it. */
    TOP_UP("topUp"),

    /** A missing tap-in was charged; only a counter unlocks it. */
    REVIEW("review"),
}

// Constants

/** Global constants of the contract. */
internal object RailICFareClearingConstants {
    /** Per-mille denominator (exact). */
    const val PERMILLE_DENOMINATOR = 1000

    /** Largest balance, top-up or fare accepted, in minor units. */
    const val MAX_AMOUNT_MINOR = 100_000_000

    /** Latest event time accepted: two service days, in seconds. */
    const val MAX_TIME_SEC = 172_800

    /** Longest station position accepted (500 km). */
    const val MAX_METERS = 500_000

    /** Most transfers a rule may chain. */
    const val MAX_CHAIN_LIMIT = 8
}

// Registry records

/** The rules one card system applies at every gate. */
internal data class RailICFareClearingCardRule(
    val system: RailICFareClearingCardSystem,
    /** ISO 4217 code of the card's currency. */
    val currency: String,
    /** Minor units in one major unit (1 for dollars and yen, 100 for cents). */
    val minorPerMajor: Int,
    /** The clearing house that takes the clearing fee. */
    val clearingHouseID: String,
    /** The clearing fee, per-mille of what the card paid, rounded down. */
    val clearingFeePermille: Int,
    /** The lowest balance a tap-in accepts. */
    val entryMinimumMinor: Int,
    /** Whether a tap-in also needs the entry operator's starting fare. */
    val entryNeedsBaseFare: Boolean,
    /** How far below zero one exit may take the balance. */
    val overdraftLimitMinor: Int,
    /** A tap-out at the tap-in station this soon after is free. */
    val sameStationWindowSec: Int,
    val missingEntryPolicy: RailICFareClearingMissingEntryPolicy,
    /** The penalty added to the starting fare under [RailICFareClearingMissingEntryPolicy.CHARGE_MINIMUM_PENALTY]. */
    val missingEntryPenaltyMinor: Int,
)

/**
 * One operator's distance fare on a card.
 *
 * `fare = min(maxFareMinor, baseFareMinor + ceil(max(0, meters - baseMeters) / stepMeters) * stepFareMinor)`.
 */
internal data class RailICFareClearingOperator(
    val id: String,
    val system: RailICFareClearingCardSystem,
    val name: String,
    val baseFareMinor: Int,
    val baseMeters: Int,
    val stepMeters: Int,
    val stepFareMinor: Int,
    val maxFareMinor: Int,
)

/**
 * A station's gate, on one operator's line. Two operators' stations that share a
 * platform without a gate between them are joined by a [RailICFareClearingThroughRule].
 */
internal data class RailICFareClearingStation(
    val id: String,
    val operatorID: String,
    val name: String,
    /** Position along the operator's fare line. */
    val positionMeters: Int,
)

/**
 * Two operators whose trains run through each other's lines with no gate at the
 * boundary station; a trip across it is cut there into two legs.
 */
internal data class RailICFareClearingThroughRule(
    val id: String,
    val operatorA: String,
    val boundaryStationA: String,
    val operatorB: String,
    val boundaryStationB: String,
    /** Taken off the sum of the two legs, never more than the cheaper leg. */
    val throughDiscountMinor: Int,
)

/** A discount for tapping in at [toOperatorID] soon after leaving [fromOperatorID] (one direction only). */
internal data class RailICFareClearingTransferRule(
    val id: String,
    val fromOperatorID: String,
    val toOperatorID: String,
    val windowSec: Int,
    val anchor: RailICFareClearingTransferAnchor,
    val mode: RailICFareClearingTransferMode,
    /** The fixed discount or the cap; unused by [RailICFareClearingTransferMode.UPGRADE_DIFFERENCE]. */
    val discountMinor: Int,
    /** How many transfers in a row may take it. */
    val maxChain: Int,
)

/**
 * A rider profile's fare multiplier on one card system.
 *
 * `fare = floor(base * permille / 1000)`, then `min(fare, capMinor)` when `capMinor > 0`.
 */
internal data class RailICFareClearingProfileRule(
    val system: RailICFareClearingCardSystem,
    val profile: RailICFareClearingRiderProfile,
    val permille: Int,
    val capMinor: Int,
)

/** Where one group of values comes from. */
internal data class RailICFareClearingProvenance(
    val key: String,
    val kind: RailICFareClearingProvenanceKind,
    val note: String,
)

// Cards and events

/** One event at a gate or a counter. */
internal data class RailICFareClearingEvent(
    val kind: RailICFareClearingEventKind,
    /** The gate's station (empty for a top-up or a counter). */
    val stationID: String,
    val timeSec: Int,
    /** The top-up amount (0 otherwise). */
    val amountMinor: Int,
)

/** A card as it is issued for a case. */
internal data class RailICFareClearingCardSeed(
    val cardID: String,
    val system: RailICFareClearingCardSystem,
    val profile: RailICFareClearingRiderProfile,
    val balanceMinor: Int,
)

/** A trip the card has tapped in for and not yet out. */
internal data class RailICFareClearingOpenEntry(
    val stationID: String,
    val operatorID: String,
    val timeSec: Int,
)

/** The last completed trip, which a transfer discount is measured from. */
internal data class RailICFareClearingLastTrip(
    val exitOperatorID: String,
    val exitTimeSec: Int,
    /** The tap-in that started the chain of transfers. */
    val chainStartSec: Int,
    /** Transfers already taken in the chain. */
    val chainLength: Int,
    /** The dearest concession fare paid in the chain. */
    val chainBestFareMinor: Int,
)

/** Everything the card itself remembers. */
internal data class RailICFareClearingCardState(
    val cardID: String,
    val system: RailICFareClearingCardSystem,
    val profile: RailICFareClearingRiderProfile,
    val balanceMinor: Int,
    val lock: RailICFareClearingLock = RailICFareClearingLock.NONE,
    val openEntry: RailICFareClearingOpenEntry? = null,
    val lastTrip: RailICFareClearingLastTrip? = null,
    val lastEventSec: Int = 0,
) {
    constructor(seed: RailICFareClearingCardSeed) : this(
        cardID = seed.cardID,
        system = seed.system,
        profile = seed.profile,
        balanceMinor = seed.balanceMinor,
        lock = RailICFareClearingLock.NONE,
        openEntry = null,
        lastTrip = null,
        lastEventSec = 0,
    )
}

/** A card, its events and the pinned signature of what the gates did. */
internal data class RailICFareClearingCase(
    val id: String,
    val region: RailICFareClearingRegion,
    val title: String,
    val card: RailICFareClearingCardSeed,
    val events: List<RailICFareClearingEvent>,
    val expected: String,
)

// Registry

/**
 * The contract's data: card rules, fares, stations, through and transfer rules,
 * rider profiles, sources and the pinned cases.
 */
internal data class RailICFareClearingRegistry(
    val cardRules: List<RailICFareClearingCardRule>,
    val operators: List<RailICFareClearingOperator>,
    val stations: List<RailICFareClearingStation>,
    val throughRules: List<RailICFareClearingThroughRule>,
    val transferRules: List<RailICFareClearingTransferRule>,
    val profileRules: List<RailICFareClearingProfileRule>,
    val provenance: List<RailICFareClearingProvenance>,
) {
    /** The game defaults still to be checked against a source. */
    val pendingAssumptions: List<String>
        get() = provenance.filter { item -> item.kind == RailICFareClearingProvenanceKind.GAME_DEFAULT }.map { it.key }

    fun cardRule(system: RailICFareClearingCardSystem): RailICFareClearingCardRule? =
        cardRules.firstOrNull { rule -> rule.system == system }

    fun operatorRecord(id: String): RailICFareClearingOperator? =
        operators.firstOrNull { record -> record.id == id }

    fun station(id: String): RailICFareClearingStation? =
        stations.firstOrNull { record -> record.id == id }

    fun profileRule(
        system: RailICFareClearingCardSystem,
        profile: RailICFareClearingRiderProfile,
    ): RailICFareClearingProfileRule? =
        profileRules.firstOrNull { rule -> rule.system == system && rule.profile == profile }

    /** The through rule joining two operators, either way round. */
    fun throughRule(first: String, second: String): RailICFareClearingThroughRule? =
        throughRules.firstOrNull { rule ->
            (rule.operatorA == first && rule.operatorB == second) ||
                (rule.operatorA == second && rule.operatorB == first)
        }

    /** The transfer rule from one operator to another (one direction). */
    fun transferRule(from: String, to: String): RailICFareClearingTransferRule? =
        transferRules.firstOrNull { rule -> rule.fromOperatorID == from && rule.toOperatorID == to }

    companion object {
        val standard = RailICFareClearingRegistry(
            cardRules = listOf(
                RailICFareClearingCardRule(
                    system = RailICFareClearingCardSystem.EASY_CARD_NTD,
                    currency = "TWD",
                    minorPerMajor = 1,
                    clearingHouseID = "easycard-clearing",
                    clearingFeePermille = 20,
                    entryMinimumMinor = 0,
                    entryNeedsBaseFare = false,
                    overdraftLimitMinor = 60,
                    sameStationWindowSec = 300,
                    missingEntryPolicy = RailICFareClearingMissingEntryPolicy.MAX_FARE_LOCK_PENDING,
                    missingEntryPenaltyMinor = 0,
                ),
                RailICFareClearingCardRule(
                    system = RailICFareClearingCardSystem.MANACA_SUICA_JPY,
                    currency = "JPY",
                    minorPerMajor = 1,
                    clearingHouseID = "ic-mutual-clearing",
                    clearingFeePermille = 10,
                    entryMinimumMinor = 0,
                    entryNeedsBaseFare = true,
                    overdraftLimitMinor = 0,
                    sameStationWindowSec = 300,
                    missingEntryPolicy = RailICFareClearingMissingEntryPolicy.BLOCK_AT_GATE,
                    missingEntryPenaltyMinor = 0,
                ),
                RailICFareClearingCardRule(
                    system = RailICFareClearingCardSystem.OCTOPUS_HKD,
                    currency = "HKD",
                    minorPerMajor = 100,
                    clearingHouseID = "octopus-clearing",
                    clearingFeePermille = 15,
                    entryMinimumMinor = 0,
                    entryNeedsBaseFare = false,
                    overdraftLimitMinor = 5000,
                    sameStationWindowSec = 1200,
                    missingEntryPolicy = RailICFareClearingMissingEntryPolicy.CHARGE_MAX_FARE,
                    missingEntryPenaltyMinor = 0,
                ),
                RailICFareClearingCardRule(
                    system = RailICFareClearingCardSystem.WALTTI_EUR,
                    currency = "EUR",
                    minorPerMajor = 100,
                    clearingHouseID = "waltti-clearing",
                    clearingFeePermille = 5,
                    entryMinimumMinor = 0,
                    entryNeedsBaseFare = true,
                    overdraftLimitMinor = 0,
                    sameStationWindowSec = 300,
                    missingEntryPolicy = RailICFareClearingMissingEntryPolicy.CHARGE_MINIMUM_PENALTY,
                    missingEntryPenaltyMinor = 200,
                ),
            ),
            operators = listOf(
                RailICFareClearingOperator(id = "tra", system = RailICFareClearingCardSystem.EASY_CARD_NTD, name = "臺鐵", baseFareMinor = 15, baseMeters = 10_000, stepMeters = 2_000, stepFareMinor = 3, maxFareMinor = 400),
                RailICFareClearingOperator(id = "trtc", system = RailICFareClearingCardSystem.EASY_CARD_NTD, name = "臺北捷運", baseFareMinor = 20, baseMeters = 5_000, stepMeters = 5_000, stepFareMinor = 5, maxFareMinor = 65),
                RailICFareClearingOperator(id = "tymetro", system = RailICFareClearingCardSystem.EASY_CARD_NTD, name = "桃園機場捷運", baseFareMinor = 30, baseMeters = 5_000, stepMeters = 4_000, stepFareMinor = 15, maxFareMinor = 160),
                RailICFareClearingOperator(id = "meitetsu", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, name = "名鐵犬山線", baseFareMinor = 170, baseMeters = 4_000, stepMeters = 3_000, stepFareMinor = 50, maxFareMinor = 1200),
                RailICFareClearingOperator(id = "nagoya-subway", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, name = "名古屋市營地下鐵鶴舞線", baseFareMinor = 210, baseMeters = 3_000, stepMeters = 4_000, stepFareMinor = 40, maxFareMinor = 340),
                RailICFareClearingOperator(id = "jr-east", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, name = "JR東日本中央・總武緩行線", baseFareMinor = 150, baseMeters = 3_000, stepMeters = 3_000, stepFareMinor = 40, maxFareMinor = 1500),
                RailICFareClearingOperator(id = "tokyo-metro", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, name = "東京地下鐵東西線", baseFareMinor = 180, baseMeters = 6_000, stepMeters = 5_000, stepFareMinor = 30, maxFareMinor = 330),
                RailICFareClearingOperator(id = "mtr", system = RailICFareClearingCardSystem.OCTOPUS_HKD, name = "港鐵屯馬線", baseFareMinor = 550, baseMeters = 3_000, stepMeters = 3_000, stepFareMinor = 130, maxFareMinor = 6000),
                RailICFareClearingOperator(id = "light-rail", system = RailICFareClearingCardSystem.OCTOPUS_HKD, name = "輕鐵", baseFareMinor = 590, baseMeters = 2_000, stepMeters = 3_000, stepFareMinor = 70, maxFareMinor = 800),
                RailICFareClearingOperator(id = "linkkari", system = RailICFareClearingCardSystem.WALTTI_EUR, name = "Linkkari 市區公車", baseFareMinor = 320, baseMeters = 6_000, stepMeters = 6_000, stepFareMinor = 150, maxFareMinor = 770),
                RailICFareClearingOperator(id = "player-line", system = RailICFareClearingCardSystem.WALTTI_EUR, name = "玩家羅瓦涅米路線", baseFareMinor = 320, baseMeters = 6_000, stepMeters = 5_000, stepFareMinor = 120, maxFareMinor = 680),
            ),
            stations = listOf(
                RailICFareClearingStation(id = "tra-qidu", operatorID = "tra", name = "七堵", positionMeters = 0),
                RailICFareClearingStation(id = "tra-nangang", operatorID = "tra", name = "南港", positionMeters = 9_100),
                RailICFareClearingStation(id = "tra-songshan", operatorID = "tra", name = "松山", positionMeters = 12_400),
                RailICFareClearingStation(id = "tra-taipei", operatorID = "tra", name = "臺北", positionMeters = 18_800),
                RailICFareClearingStation(id = "tra-banqiao", operatorID = "tra", name = "板橋", positionMeters = 26_000),
                RailICFareClearingStation(id = "trtc-songshan", operatorID = "trtc", name = "松山", positionMeters = 0),
                RailICFareClearingStation(id = "trtc-nanjing-sanmin", operatorID = "trtc", name = "南京三民", positionMeters = 1_600),
                RailICFareClearingStation(id = "trtc-zhongshan", operatorID = "trtc", name = "中山", positionMeters = 7_300),
                RailICFareClearingStation(id = "trtc-taipei-main", operatorID = "trtc", name = "台北車站", positionMeters = 8_400),
                RailICFareClearingStation(id = "trtc-ximen", operatorID = "trtc", name = "西門", positionMeters = 9_600),
                RailICFareClearingStation(id = "tymetro-a1", operatorID = "tymetro", name = "A1 台北車站", positionMeters = 0),
                RailICFareClearingStation(id = "tymetro-a3", operatorID = "tymetro", name = "A3 新北產業園區", positionMeters = 10_600),
                RailICFareClearingStation(id = "tymetro-a12", operatorID = "tymetro", name = "A12 機場第一航廈", positionMeters = 35_700),
                RailICFareClearingStation(id = "meitetsu-inuyama", operatorID = "meitetsu", name = "犬山", positionMeters = 0),
                RailICFareClearingStation(id = "meitetsu-iwakura", operatorID = "meitetsu", name = "岩倉", positionMeters = 12_900),
                RailICFareClearingStation(id = "meitetsu-kamiotai", operatorID = "meitetsu", name = "上小田井", positionMeters = 24_700),
                RailICFareClearingStation(id = "subway-kamiotai", operatorID = "nagoya-subway", name = "上小田井", positionMeters = 0),
                RailICFareClearingStation(id = "subway-joshin", operatorID = "nagoya-subway", name = "淨心", positionMeters = 4_300),
                RailICFareClearingStation(id = "subway-fushimi", operatorID = "nagoya-subway", name = "伏見", positionMeters = 9_500),
                RailICFareClearingStation(id = "subway-yagoto", operatorID = "nagoya-subway", name = "八事", positionMeters = 16_000),
                RailICFareClearingStation(id = "jr-mitaka", operatorID = "jr-east", name = "三鷹", positionMeters = 0),
                RailICFareClearingStation(id = "jr-ogikubo", operatorID = "jr-east", name = "荻窪", positionMeters = 5_400),
                RailICFareClearingStation(id = "jr-nakano", operatorID = "jr-east", name = "中野", positionMeters = 9_400),
                RailICFareClearingStation(id = "metro-nakano", operatorID = "tokyo-metro", name = "中野", positionMeters = 0),
                RailICFareClearingStation(id = "metro-takadanobaba", operatorID = "tokyo-metro", name = "高田馬場", positionMeters = 4_000),
                RailICFareClearingStation(id = "metro-otemachi", operatorID = "tokyo-metro", name = "大手町", positionMeters = 10_000),
                RailICFareClearingStation(id = "metro-urayasu", operatorID = "tokyo-metro", name = "浦安", positionMeters = 19_100),
                RailICFareClearingStation(id = "metro-nishi-funabashi", operatorID = "tokyo-metro", name = "西船橋", positionMeters = 30_800),
                RailICFareClearingStation(id = "mtr-tuen-mun", operatorID = "mtr", name = "屯門", positionMeters = 0),
                RailICFareClearingStation(id = "mtr-siu-hong", operatorID = "mtr", name = "兆康", positionMeters = 2_100),
                RailICFareClearingStation(id = "mtr-yuen-long", operatorID = "mtr", name = "元朗", positionMeters = 9_400),
                RailICFareClearingStation(id = "mtr-mei-foo", operatorID = "mtr", name = "美孚", positionMeters = 25_000),
                RailICFareClearingStation(id = "lr-tuen-mun", operatorID = "light-rail", name = "屯門站", positionMeters = 0),
                RailICFareClearingStation(id = "lr-town-centre", operatorID = "light-rail", name = "市中心", positionMeters = 900),
                RailICFareClearingStation(id = "lr-siu-hong", operatorID = "light-rail", name = "兆康", positionMeters = 3_000),
                RailICFareClearingStation(id = "linkkari-station", operatorID = "linkkari", name = "Rautatieasema", positionMeters = 0),
                RailICFareClearingStation(id = "linkkari-keskusta", operatorID = "linkkari", name = "Keskusta", positionMeters = 1_500),
                RailICFareClearingStation(id = "linkkari-ounasvaara", operatorID = "linkkari", name = "Ounasvaara", positionMeters = 4_500),
                RailICFareClearingStation(id = "linkkari-napapiiri", operatorID = "linkkari", name = "Napapiiri", positionMeters = 8_400),
                RailICFareClearingStation(id = "player-station", operatorID = "player-line", name = "Rovaniemi asema", positionMeters = 0),
                RailICFareClearingStation(id = "player-napapiiri", operatorID = "player-line", name = "Napapiiri", positionMeters = 7_800),
                RailICFareClearingStation(id = "player-airport", operatorID = "player-line", name = "Lentoasema", positionMeters = 9_600),
            ),
            throughRules = listOf(
                RailICFareClearingThroughRule(id = "meitetsu-tsurumai-kamiotai", operatorA = "meitetsu", boundaryStationA = "meitetsu-kamiotai", operatorB = "nagoya-subway", boundaryStationB = "subway-kamiotai", throughDiscountMinor = 40),
                RailICFareClearingThroughRule(id = "jr-tozai-nakano", operatorA = "jr-east", boundaryStationA = "jr-nakano", operatorB = "tokyo-metro", boundaryStationB = "metro-nakano", throughDiscountMinor = 0),
            ),
            transferRules = listOf(
                RailICFareClearingTransferRule(id = "tra-to-trtc", fromOperatorID = "tra", toOperatorID = "trtc", windowSec = 3600, anchor = RailICFareClearingTransferAnchor.PREVIOUS_EXIT, mode = RailICFareClearingTransferMode.FIXED_DISCOUNT, discountMinor = 8, maxChain = 1),
                RailICFareClearingTransferRule(id = "trtc-to-tra", fromOperatorID = "trtc", toOperatorID = "tra", windowSec = 3600, anchor = RailICFareClearingTransferAnchor.PREVIOUS_EXIT, mode = RailICFareClearingTransferMode.FIXED_DISCOUNT, discountMinor = 8, maxChain = 1),
                RailICFareClearingTransferRule(id = "trtc-to-tymetro", fromOperatorID = "trtc", toOperatorID = "tymetro", windowSec = 3600, anchor = RailICFareClearingTransferAnchor.PREVIOUS_EXIT, mode = RailICFareClearingTransferMode.FIXED_DISCOUNT, discountMinor = 10, maxChain = 1),
                RailICFareClearingTransferRule(id = "tymetro-to-trtc", fromOperatorID = "tymetro", toOperatorID = "trtc", windowSec = 3600, anchor = RailICFareClearingTransferAnchor.PREVIOUS_EXIT, mode = RailICFareClearingTransferMode.FIXED_DISCOUNT, discountMinor = 10, maxChain = 1),
                RailICFareClearingTransferRule(id = "meitetsu-to-subway", fromOperatorID = "meitetsu", toOperatorID = "nagoya-subway", windowSec = 3600, anchor = RailICFareClearingTransferAnchor.PREVIOUS_EXIT, mode = RailICFareClearingTransferMode.FIXED_DISCOUNT, discountMinor = 40, maxChain = 1),
                RailICFareClearingTransferRule(id = "subway-to-meitetsu", fromOperatorID = "nagoya-subway", toOperatorID = "meitetsu", windowSec = 3600, anchor = RailICFareClearingTransferAnchor.PREVIOUS_EXIT, mode = RailICFareClearingTransferMode.FIXED_DISCOUNT, discountMinor = 40, maxChain = 1),
                RailICFareClearingTransferRule(id = "mtr-to-light-rail", fromOperatorID = "mtr", toOperatorID = "light-rail", windowSec = 1800, anchor = RailICFareClearingTransferAnchor.PREVIOUS_EXIT, mode = RailICFareClearingTransferMode.WAIVE_UP_TO_CAP, discountMinor = 800, maxChain = 1),
                RailICFareClearingTransferRule(id = "light-rail-to-mtr", fromOperatorID = "light-rail", toOperatorID = "mtr", windowSec = 1800, anchor = RailICFareClearingTransferAnchor.PREVIOUS_EXIT, mode = RailICFareClearingTransferMode.FIXED_DISCOUNT, discountMinor = 100, maxChain = 1),
                RailICFareClearingTransferRule(id = "linkkari-to-linkkari", fromOperatorID = "linkkari", toOperatorID = "linkkari", windowSec = 3600, anchor = RailICFareClearingTransferAnchor.JOURNEY_START, mode = RailICFareClearingTransferMode.UPGRADE_DIFFERENCE, discountMinor = 0, maxChain = 3),
                RailICFareClearingTransferRule(id = "linkkari-to-player", fromOperatorID = "linkkari", toOperatorID = "player-line", windowSec = 3600, anchor = RailICFareClearingTransferAnchor.JOURNEY_START, mode = RailICFareClearingTransferMode.UPGRADE_DIFFERENCE, discountMinor = 0, maxChain = 3),
                RailICFareClearingTransferRule(id = "player-to-linkkari", fromOperatorID = "player-line", toOperatorID = "linkkari", windowSec = 3600, anchor = RailICFareClearingTransferAnchor.JOURNEY_START, mode = RailICFareClearingTransferMode.UPGRADE_DIFFERENCE, discountMinor = 0, maxChain = 3),
            ),
            profileRules = listOf(
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, permille = 1000, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.SENIOR, permille = 500, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.STUDENT, permille = 800, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.CHILD, permille = 600, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.ADULT, permille = 1000, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.SENIOR, permille = 1000, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.STUDENT, permille = 1000, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.CHILD, permille = 500, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.ADULT, permille = 1000, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.SENIOR, permille = 500, capMinor = 200),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.STUDENT, permille = 500, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.CHILD, permille = 500, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.WALTTI_EUR, profile = RailICFareClearingRiderProfile.ADULT, permille = 1000, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.WALTTI_EUR, profile = RailICFareClearingRiderProfile.SENIOR, permille = 1000, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.WALTTI_EUR, profile = RailICFareClearingRiderProfile.STUDENT, permille = 700, capMinor = 0),
                RailICFareClearingProfileRule(system = RailICFareClearingCardSystem.WALTTI_EUR, profile = RailICFareClearingRiderProfile.CHILD, permille = 500, capMinor = 0),
            ),
            provenance = listOf(
                RailICFareClearingProvenance(key = "formula.legFare", kind = RailICFareClearingProvenanceKind.EXACT_MATH, note = "fare = min(max, base + ceil(max(0, meters - baseMeters) / stepMeters) * stepFare)"),
                RailICFareClearingProvenance(key = "formula.throughCut", kind = RailICFareClearingProvenanceKind.EXACT_MATH, note = "a trip across a through rule is cut at the boundary station into one leg per operator"),
                RailICFareClearingProvenance(key = "formula.throughDiscountCap", kind = RailICFareClearingProvenanceKind.EXACT_MATH, note = "through discount = min(rule, cheaper leg), never negative"),
                RailICFareClearingProvenance(key = "formula.concession", kind = RailICFareClearingProvenanceKind.EXACT_MATH, note = "concession = floor(fare * permille / 1000), capped when cap > 0"),
                RailICFareClearingProvenance(key = "formula.transferDiscount", kind = RailICFareClearingProvenanceKind.EXACT_MATH, note = "0 <= transfer discount <= concession fare"),
                RailICFareClearingProvenance(key = "formula.clearingConservation", kind = RailICFareClearingProvenanceKind.EXACT_MATH, note = "sum(allocations) + clearing fee == net paid"),
                RailICFareClearingProvenance(key = "formula.largestRemainder", kind = RailICFareClearingProvenanceKind.EXACT_MATH, note = "net minus fee split by leg fare, largest remainder, ties to the earlier leg; penalties all to the exit operator"),
                RailICFareClearingProvenance(key = "formula.overdraft", kind = RailICFareClearingProvenanceKind.EXACT_MATH, note = "blocked when balance - net < -limit; need = net - limit - balance; overdraft used = max(0, net - balance)"),
                RailICFareClearingProvenance(key = "fact.throughRunning", kind = RailICFareClearingProvenanceKind.PUBLIC_FACT, note = "Meitetsu Inuyama line and the Nagoya subway Tsurumai line run through at Kamiotai; JR Chuo-Sobu local and Tokyo Metro Tozai line at Nakano"),
                RailICFareClearingProvenance(key = "fact.gatedTransfers", kind = RailICFareClearingProvenanceKind.PUBLIC_FACT, note = "TRA and Taipei Metro at Songshan, Taipei Metro and the Airport MRT at Taipei Main (A1), MTR and Light Rail at Tuen Mun and Siu Hong, each through its own gates"),
                RailICFareClearingProvenance(key = "fact.cardSystems", kind = RailICFareClearingProvenanceKind.PUBLIC_FACT, note = "EasyCard, manaca and Suica in mutual use, Octopus, and Waltti on Rovaniemi's Linkkari buses"),
                RailICFareClearingProvenance(key = "card.easyCardNTD", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "fee 20 permille, entry >= 0, overdraft 60, same station 300 s, missing tap-in: highest fare and lock for review"),
                RailICFareClearingProvenance(key = "card.manacaSuicaJPY", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "fee 10 permille, entry >= starting fare, no overdraft, same station 300 s, missing tap-in: gate shut"),
                RailICFareClearingProvenance(key = "card.octopusHKD", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "fee 15 permille, entry >= 0, overdraft 5000 cents, same station 1200 s, missing tap-in: highest fare"),
                RailICFareClearingProvenance(key = "card.walttiEUR", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "fee 5 permille, entry >= starting fare, no overdraft, same station 300 s, missing tap-in: starting fare + 200 cents"),
                RailICFareClearingProvenance(key = "fares.operators", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "every operator's starting fare, steps and highest fare"),
                RailICFareClearingProvenance(key = "stations.positions", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "station positions along each fare line, rounded"),
                RailICFareClearingProvenance(key = "through.discounts", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "Kamiotai 40 yen, Nakano 0 yen"),
                RailICFareClearingProvenance(key = "transfer.windows", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "Taipei 3600 s, Nagoya 3600 s, Hong Kong 1800 s, Rovaniemi 3600 s from the first tap-in"),
                RailICFareClearingProvenance(key = "transfer.discounts", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "TRA and Taipei Metro 8, Airport MRT 10, Meitetsu and subway 40, MTR to Light Rail free up to 800 cents, Light Rail to MTR 100 cents, Waltti zone upgrade"),
                RailICFareClearingProvenance(key = "profile.multipliers", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "the sixteen profile multipliers and the Octopus senior cap of 200 cents"),
                RailICFareClearingProvenance(key = "scenario.numbers", kind = RailICFareClearingProvenanceKind.GAME_DEFAULT, note = "every balance, time and route of the scenarios and cases"),
            ),
        )

        /** FNV-1a 64 of the 28 pinned signatures joined by newlines, in hex. */
        const val EXPECTED_DIGEST = "5322695c6ead9a12"

        val standardScenarios: List<RailICFareClearingCase> = listOf(
            RailICFareClearingCase(
                id = "s01-nagoya-kamiotai-through-adult",
                region = RailICFareClearingRegion.NAGOYA,
                title = "名鐵岩倉→上小田井直通鶴舞線伏見，成人 manaca",
                card = RailICFareClearingCardSeed(cardID = "s01", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 2000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "meitetsu-iwakura", timeSec = 28800, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "subway-fushimi", timeSec = 31500, amountMinor = 0),
                ),
                expected = "entry open bal=2000 lock=none ; through open gross=610 thr=40 conc=570 xfer=0 gap=none net=570 fee=5 alloc=meitetsu:296,nagoya-subway:269 od=0 bal=1430 lock=none",
            ),
            RailICFareClearingCase(
                id = "s02-nagoya-kamiotai-through-child",
                region = RailICFareClearingRegion.NAGOYA,
                title = "鶴舞線八事→上小田井直通名鐵犬山，兒童半價",
                card = RailICFareClearingCardSeed(cardID = "s02", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.CHILD, balanceMinor = 1000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "subway-yagoto", timeSec = 61200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "meitetsu-inuyama", timeSec = 65400, amountMinor = 0),
                ),
                expected = "entry open bal=1000 lock=none ; through open gross=860 thr=40 conc=410 xfer=0 gap=none net=410 fee=4 alloc=nagoya-subway:161,meitetsu:245 od=0 bal=590 lock=none",
            ),
            RailICFareClearingCase(
                id = "s03-tokyo-nakano-tozai-through",
                region = RailICFareClearingRegion.TOKYO,
                title = "JR 三鷹→中野直通東西線大手町，Suica 無直通折扣",
                card = RailICFareClearingCardSeed(cardID = "s03", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 3000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "jr-mitaka", timeSec = 27000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "metro-otemachi", timeSec = 29400, amountMinor = 0),
                ),
                expected = "entry open bal=3000 lock=none ; through open gross=480 thr=0 conc=480 xfer=0 gap=none net=480 fee=4 alloc=jr-east:268,tokyo-metro:208 od=0 bal=2520 lock=none",
            ),
            RailICFareClearingCase(
                id = "s04-taipei-tra-songshan-transfer",
                region = RailICFareClearingRegion.TAIPEI,
                title = "臺鐵七堵→松山出站，600 秒後北捷松山進站到中山，轉乘優惠",
                card = RailICFareClearingCardSeed(cardID = "s04", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 500),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "tra-qidu", timeSec = 25200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "tra-songshan", timeSec = 26100, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "trtc-songshan", timeSec = 26700, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "trtc-zhongshan", timeSec = 27600, amountMinor = 0),
                ),
                expected = "entry open bal=500 lock=none ; single open gross=21 thr=0 conc=21 xfer=0 gap=none net=21 fee=0 alloc=tra:21 od=0 bal=479 lock=none ; entry open bal=479 lock=none ; single open gross=25 thr=0 conc=25 xfer=8 gap=600 net=17 fee=0 alloc=trtc:17 od=0 bal=462 lock=none",
            ),
            RailICFareClearingCase(
                id = "s05-taipei-airport-mrt-transfer-student",
                region = RailICFareClearingRegion.TAIPEI,
                title = "北捷中山→台北車站，900 秒後機捷 A1→A12，學生",
                card = RailICFareClearingCardSeed(cardID = "s05", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.STUDENT, balanceMinor = 400),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "trtc-zhongshan", timeSec = 30000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "trtc-taipei-main", timeSec = 30600, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "tymetro-a1", timeSec = 31500, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "tymetro-a12", timeSec = 33900, amountMinor = 0),
                ),
                expected = "entry open bal=400 lock=none ; single open gross=20 thr=0 conc=16 xfer=0 gap=none net=16 fee=0 alloc=trtc:16 od=0 bal=384 lock=none ; entry open bal=384 lock=none ; single open gross=150 thr=0 conc=120 xfer=10 gap=900 net=110 fee=2 alloc=tymetro:108 od=0 bal=274 lock=none",
            ),
            RailICFareClearingCase(
                id = "s06-hk-tuen-mun-mtr-to-light-rail",
                region = RailICFareClearingRegion.HONG_KONG,
                title = "港鐵美孚→屯門，420 秒後輕鐵屯門站→兆康，轉乘免費",
                card = RailICFareClearingCardSeed(cardID = "s06", system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 10000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "mtr-mei-foo", timeSec = 64800, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "mtr-tuen-mun", timeSec = 66600, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "lr-tuen-mun", timeSec = 67020, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "lr-siu-hong", timeSec = 67800, amountMinor = 0),
                ),
                expected = "entry open bal=10000 lock=none ; single open gross=1590 thr=0 conc=1590 xfer=0 gap=none net=1590 fee=23 alloc=mtr:1567 od=0 bal=8410 lock=none ; entry open bal=8410 lock=none ; single open gross=660 thr=0 conc=660 xfer=660 gap=420 net=0 fee=0 alloc=light-rail:0 od=0 bal=8410 lock=none",
            ),
            RailICFareClearingCase(
                id = "s07-hk-tuen-mun-light-rail-to-mtr-senior",
                region = RailICFareClearingRegion.HONG_KONG,
                title = "輕鐵兆康→屯門站，300 秒後港鐵屯門→美孚，長者兩元封頂再減轉乘優惠",
                card = RailICFareClearingCardSeed(cardID = "s07", system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.SENIOR, balanceMinor = 1000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "lr-siu-hong", timeSec = 36000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "lr-tuen-mun", timeSec = 36900, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "mtr-tuen-mun", timeSec = 37200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "mtr-mei-foo", timeSec = 39000, amountMinor = 0),
                ),
                expected = "entry open bal=1000 lock=none ; single open gross=660 thr=0 conc=200 xfer=0 gap=none net=200 fee=3 alloc=light-rail:197 od=0 bal=800 lock=none ; entry open bal=800 lock=none ; single open gross=1590 thr=0 conc=200 xfer=100 gap=300 net=100 fee=1 alloc=mtr:99 od=0 bal=700 lock=none",
            ),
            RailICFareClearingCase(
                id = "s08-rovaniemi-chain-within-window",
                region = RailICFareClearingRegion.ROVANIEMI,
                title = "羅瓦涅米：公車→玩家路線補區差→公車，首次進站後 3600 秒內連續轉乘",
                card = RailICFareClearingCardSeed(cardID = "s08", system = RailICFareClearingCardSystem.WALTTI_EUR, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 2000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "linkkari-station", timeSec = 54000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "linkkari-keskusta", timeSec = 54600, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "player-station", timeSec = 55200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "player-airport", timeSec = 56100, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "linkkari-napapiiri", timeSec = 57300, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "linkkari-ounasvaara", timeSec = 57900, amountMinor = 0),
                ),
                expected = "entry open bal=2000 lock=none ; single open gross=320 thr=0 conc=320 xfer=0 gap=none net=320 fee=1 alloc=linkkari:319 od=0 bal=1680 lock=none ; entry open bal=1680 lock=none ; single open gross=440 thr=0 conc=440 xfer=320 gap=600 net=120 fee=0 alloc=player-line:120 od=0 bal=1560 lock=none ; entry open bal=1560 lock=none ; single open gross=320 thr=0 conc=320 xfer=320 gap=1200 net=0 fee=0 alloc=linkkari:0 od=0 bal=1560 lock=none",
            ),
            RailICFareClearingCase(
                id = "s09-rovaniemi-window-expired",
                region = RailICFareClearingRegion.ROVANIEMI,
                title = "羅瓦涅米：學生首次進站後 3601 秒才轉乘，時窗已過付全額",
                card = RailICFareClearingCardSeed(cardID = "s09", system = RailICFareClearingCardSystem.WALTTI_EUR, profile = RailICFareClearingRiderProfile.STUDENT, balanceMinor = 2000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "linkkari-station", timeSec = 54000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "linkkari-napapiiri", timeSec = 55200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "player-napapiiri", timeSec = 57601, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "player-airport", timeSec = 58000, amountMinor = 0),
                ),
                expected = "entry open bal=2000 lock=none ; single open gross=470 thr=0 conc=329 xfer=0 gap=none net=329 fee=1 alloc=linkkari:328 od=0 bal=1671 lock=none ; entry open bal=1671 lock=none ; single open gross=320 thr=0 conc=224 xfer=0 gap=2401 net=224 fee=1 alloc=player-line:223 od=0 bal=1447 lock=none",
            ),
            RailICFareClearingCase(
                id = "s10-taipei-no-tap-in-review",
                region = RailICFareClearingRegion.TAIPEI,
                title = "北捷中山未拍進站就出站：扣最高票價並鎖卡，進站被擋，櫃檯解鎖後再搭",
                card = RailICFareClearingCardSeed(cardID = "s10", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 100),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "trtc-zhongshan", timeSec = 30000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "trtc-zhongshan", timeSec = 30060, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.COUNTER_CLEAR, stationID = "", timeSec = 30300, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "trtc-zhongshan", timeSec = 30360, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "trtc-ximen", timeSec = 30900, amountMinor = 0),
                ),
                expected = "noEntry open gross=65 thr=0 conc=65 xfer=0 gap=none net=65 fee=1 alloc=trtc:64 od=0 bal=35 lock=review ; entry blockedLocked bal=35 lock=review ; counter service bal=35 lock=none ; entry open bal=35 lock=none ; single open gross=20 thr=0 conc=20 xfer=0 gap=none net=20 fee=0 alloc=trtc:20 od=0 bal=15 lock=none",
            ),
            RailICFareClearingCase(
                id = "s11-hk-overdraft-top-up",
                region = RailICFareClearingRegion.HONG_KONG,
                title = "八達通餘額 3 元搭屯門→美孚：代墊至負數放行並鎖卡，進站被擋，增值後解鎖",
                card = RailICFareClearingCardSeed(cardID = "s11", system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 300),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "mtr-tuen-mun", timeSec = 72000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "mtr-mei-foo", timeSec = 73800, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "mtr-mei-foo", timeSec = 74000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TOP_UP, stationID = "", timeSec = 74100, amountMinor = 2000),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "mtr-mei-foo", timeSec = 74200, amountMinor = 0),
                ),
                expected = "entry open bal=300 lock=none ; single open gross=1590 thr=0 conc=1590 xfer=0 gap=none net=1590 fee=23 alloc=mtr:1567 od=1290 bal=-1290 lock=topUp ; entry blockedLocked bal=-1290 lock=topUp ; topUp service bal=710 lock=none ; entry open bal=710 lock=none",
            ),
            RailICFareClearingCase(
                id = "s12-nagoya-short-balance-fare-adjust",
                region = RailICFareClearingRegion.NAGOYA,
                title = "manaca 餘額不足直通運費：出站紅燈補票，精算機加值後再出站",
                card = RailICFareClearingCardSeed(cardID = "s12", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 300),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "meitetsu-iwakura", timeSec = 28800, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "subway-fushimi", timeSec = 31500, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TOP_UP, stationID = "", timeSec = 31560, amountMinor = 500),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "subway-fushimi", timeSec = 31620, amountMinor = 0),
                ),
                expected = "entry open bal=300 lock=none ; through blockedTopUp need=270 bal=300 lock=none ; topUp service bal=800 lock=none ; through open gross=610 thr=40 conc=570 xfer=0 gap=none net=570 fee=5 alloc=meitetsu:296,nagoya-subway:269 od=0 bal=230 lock=none",
            ),
        )

        val standardAuditCases: List<RailICFareClearingCase> = listOf(
            RailICFareClearingCase(
                id = "c01-same-station-free-at-window",
                region = RailICFareClearingRegion.TAIPEI,
                title = "同站進出恰 300 秒：退回免扣",
                card = RailICFareClearingCardSeed(cardID = "c01", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 100),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "trtc-ximen", timeSec = 36000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "trtc-ximen", timeSec = 36300, amountMinor = 0),
                ),
                expected = "entry open bal=100 lock=none ; sameFree open bal=100 lock=none",
            ),
            RailICFareClearingCase(
                id = "c02-same-station-charged-over-window",
                region = RailICFareClearingRegion.TAIPEI,
                title = "同站進出 301 秒：收起步價",
                card = RailICFareClearingCardSeed(cardID = "c02", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 100),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "trtc-ximen", timeSec = 36000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "trtc-ximen", timeSec = 36301, amountMinor = 0),
                ),
                expected = "entry open bal=100 lock=none ; sameCharged open gross=20 thr=0 conc=20 xfer=0 gap=none net=20 fee=0 alloc=trtc:20 od=0 bal=80 lock=none",
            ),
            RailICFareClearingCase(
                id = "c03-transfer-gap-at-window",
                region = RailICFareClearingRegion.TAIPEI,
                title = "臺鐵出站到北捷進站恰 3600 秒：給轉乘優惠",
                card = RailICFareClearingCardSeed(cardID = "c03", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 500),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "tra-banqiao", timeSec = 25200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "tra-songshan", timeSec = 26400, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "trtc-songshan", timeSec = 30000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "trtc-nanjing-sanmin", timeSec = 30300, amountMinor = 0),
                ),
                expected = "entry open bal=500 lock=none ; single open gross=21 thr=0 conc=21 xfer=0 gap=none net=21 fee=0 alloc=tra:21 od=0 bal=479 lock=none ; entry open bal=479 lock=none ; single open gross=20 thr=0 conc=20 xfer=8 gap=3600 net=12 fee=0 alloc=trtc:12 od=0 bal=467 lock=none",
            ),
            RailICFareClearingCase(
                id = "c04-transfer-gap-over-window",
                region = RailICFareClearingRegion.TAIPEI,
                title = "臺鐵出站到北捷進站 3601 秒：不給轉乘優惠",
                card = RailICFareClearingCardSeed(cardID = "c04", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 500),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "tra-banqiao", timeSec = 25200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "tra-songshan", timeSec = 26400, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "trtc-songshan", timeSec = 30001, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "trtc-nanjing-sanmin", timeSec = 30300, amountMinor = 0),
                ),
                expected = "entry open bal=500 lock=none ; single open gross=21 thr=0 conc=21 xfer=0 gap=none net=21 fee=0 alloc=tra:21 od=0 bal=479 lock=none ; entry open bal=479 lock=none ; single open gross=20 thr=0 conc=20 xfer=0 gap=3601 net=20 fee=0 alloc=trtc:20 od=0 bal=459 lock=none",
            ),
            RailICFareClearingCase(
                id = "c05-missed-tap-out-penalty",
                region = RailICFareClearingRegion.TAIPEI,
                title = "臺鐵臺北進站後忘了出站，下次在板橋進站：補扣上一趟最高票價再放行",
                card = RailICFareClearingCardSeed(cardID = "c05", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 1000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "tra-taipei", timeSec = 25200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "tra-banqiao", timeSec = 72000, amountMinor = 0),
                ),
                expected = "entry open bal=1000 lock=none ; missedOut open gross=400 thr=0 conc=400 xfer=0 gap=none net=400 fee=8 alloc=tra:392 od=0 bal=600 lock=none",
            ),
            RailICFareClearingCase(
                id = "c06-octopus-overdraft-at-limit",
                region = RailICFareClearingRegion.HONG_KONG,
                title = "八達通未拍進站扣最高票價，餘額恰到 -5000 仙：放行並鎖卡",
                card = RailICFareClearingCardSeed(cardID = "c06", system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 1000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "mtr-yuen-long", timeSec = 43200, amountMinor = 0),
                ),
                expected = "noEntry open gross=6000 thr=0 conc=6000 xfer=0 gap=none net=6000 fee=90 alloc=mtr:5910 od=5000 bal=-5000 lock=topUp",
            ),
            RailICFareClearingCase(
                id = "c07-octopus-overdraft-over-limit",
                region = RailICFareClearingRegion.HONG_KONG,
                title = "同上但會到 -5001 仙：紅燈補票，加值 1 仙後恰可出站",
                card = RailICFareClearingCardSeed(cardID = "c07", system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 999),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "mtr-yuen-long", timeSec = 43200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TOP_UP, stationID = "", timeSec = 43260, amountMinor = 1),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "mtr-yuen-long", timeSec = 43320, amountMinor = 0),
                ),
                expected = "noEntry blockedTopUp need=1 bal=999 lock=none ; topUp service bal=1000 lock=none ; noEntry open gross=6000 thr=0 conc=6000 xfer=0 gap=none net=6000 fee=90 alloc=mtr:5910 od=5000 bal=-5000 lock=topUp",
            ),
            RailICFareClearingCase(
                id = "c08-easycard-minus-60-lock",
                region = RailICFareClearingRegion.TAIPEI,
                title = "悠遊卡餘額 0 搭機捷 A1→A3 恰代墊 60 元：鎖卡、進站被擋、加值到 0 才解鎖",
                card = RailICFareClearingCardSeed(cardID = "c08", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 0),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "tymetro-a1", timeSec = 25200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "tymetro-a3", timeSec = 26100, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "tymetro-a3", timeSec = 26200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TOP_UP, stationID = "", timeSec = 26300, amountMinor = 59),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TOP_UP, stationID = "", timeSec = 26400, amountMinor = 1),
                ),
                expected = "entry open bal=0 lock=none ; single open gross=60 thr=0 conc=60 xfer=0 gap=none net=60 fee=1 alloc=tymetro:59 od=60 bal=-60 lock=topUp ; entry blockedLocked bal=-60 lock=topUp ; topUp service bal=-1 lock=topUp ; topUp service bal=0 lock=none",
            ),
            RailICFareClearingCase(
                id = "c09-manaca-entry-below-starting-fare",
                region = RailICFareClearingRegion.NAGOYA,
                title = "manaca 餘額 169 日圓低於名鐵起步價 170：進站紅燈",
                card = RailICFareClearingCardSeed(cardID = "c09", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 169),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "meitetsu-iwakura", timeSec = 28800, amountMinor = 0),
                ),
                expected = "entry blockedBalance bal=169 lock=none",
            ),
            RailICFareClearingCase(
                id = "c10-manaca-no-tap-in-blocked",
                region = RailICFareClearingRegion.NAGOYA,
                title = "manaca 未拍卡進站就到伏見出站：閘門擋下，不扣款",
                card = RailICFareClearingCardSeed(cardID = "c10", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 1000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "subway-fushimi", timeSec = 31500, amountMinor = 0),
                ),
                expected = "noEntry blockedNoEntry bal=1000 lock=none",
            ),
            RailICFareClearingCase(
                id = "c11-waltti-no-tap-in-penalty",
                region = RailICFareClearingRegion.ROVANIEMI,
                title = "Waltti 兒童卡未拍卡進站：兒童起步價加 200 仙罰款",
                card = RailICFareClearingCardSeed(cardID = "c11", system = RailICFareClearingCardSystem.WALTTI_EUR, profile = RailICFareClearingRiderProfile.CHILD, balanceMinor = 1000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "linkkari-keskusta", timeSec = 50400, amountMinor = 0),
                ),
                expected = "noEntry open gross=520 thr=0 conc=360 xfer=0 gap=none net=360 fee=1 alloc=linkkari:359 od=0 bal=640 lock=none",
            ),
            RailICFareClearingCase(
                id = "c12-through-remainder-tie",
                region = RailICFareClearingRegion.TOKYO,
                title = "JR 三鷹→中野直通東西線浦安：兩段票價同為 270 日圓，餘 1 日圓歸先行段",
                card = RailICFareClearingCardSeed(cardID = "c12", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 2000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "jr-mitaka", timeSec = 30000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "metro-urayasu", timeSec = 33600, amountMinor = 0),
                ),
                expected = "entry open bal=2000 lock=none ; through open gross=540 thr=0 conc=540 xfer=0 gap=none net=540 fee=5 alloc=jr-east:268,tokyo-metro:267 od=0 bal=1460 lock=none",
            ),
            RailICFareClearingCase(
                id = "c13-reject-unknown-station",
                region = RailICFareClearingRegion.TAIPEI,
                title = "出站站點不存在：拒絕，卡片維持進站狀態",
                card = RailICFareClearingCardSeed(cardID = "c13", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 100),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "trtc-zhongshan", timeSec = 30000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "trtc-atlantis", timeSec = 30600, amountMinor = 0),
                ),
                expected = "entry open bal=100 lock=none ; reject:unknownStation",
            ),
            RailICFareClearingCase(
                id = "c14-reject-negative-top-up",
                region = RailICFareClearingRegion.HONG_KONG,
                title = "負金額加值：拒絕",
                card = RailICFareClearingCardSeed(cardID = "c14", system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 500),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TOP_UP, stationID = "", timeSec = 36000, amountMinor = -100),
                ),
                expected = "reject:nonPositiveAmount",
            ),
            RailICFareClearingCase(
                id = "c15-reject-time-backwards",
                region = RailICFareClearingRegion.ROVANIEMI,
                title = "出站時刻早於進站：拒絕",
                card = RailICFareClearingCardSeed(cardID = "c15", system = RailICFareClearingCardSystem.WALTTI_EUR, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 1000),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "linkkari-station", timeSec = 54000, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "linkkari-keskusta", timeSec = 53999, amountMinor = 0),
                ),
                expected = "entry open bal=1000 lock=none ; reject:timeWentBackwards",
            ),
            RailICFareClearingCase(
                id = "c16-reject-through-without-rule",
                region = RailICFareClearingRegion.TAIPEI,
                title = "臺鐵進站、北捷出站卻沒有直通規則（兩者之間有閘門）：拒絕",
                card = RailICFareClearingCardSeed(cardID = "c16", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 500),
                events = listOf(
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_IN, stationID = "tra-taipei", timeSec = 25200, amountMinor = 0),
                    RailICFareClearingEvent(kind = RailICFareClearingEventKind.TAP_OUT, stationID = "trtc-zhongshan", timeSec = 26400, amountMinor = 0),
                ),
                expected = "entry open bal=500 lock=none ; reject:noThroughRoute",
            ),
        )
    }
}
