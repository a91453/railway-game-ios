package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AppStoreTutorialOnboardingSpec as Spec

// Decision 2127: the Android 1:1 counterpart of iOS decision 1523
// (Sources/GamePresentation/AppStoreTutorialOnboardingSpec.swift): the 1.0
// first-run tutorial as a contract. Eight steps from moving the map to the
// first fare and the timetable, each with its prerequisite, the game event
// that finishes it and a time budget (all eight within five minutes); a skip
// that works from every step; a replay from Settings in a sandbox that never
// writes the player's own save; a rescue for the four ways a new player gets
// stuck; and the length and reading pace of the cards in Traditional Chinese,
// Japanese and English, one card at a time.
//
// Data only: no screen reads it yet. Every value is a whole number (seconds,
// characters, points, yuan, permille), a Long as Swift's Int is 64 bits. The
// types sit inside [AppStoreTutorialOnboardingSpec], as on iOS, so their short
// names (Step, Card, Language) meet nothing else in this package.
// AppStoreTutorialOnboardingEngineTest holds every row to the Swift file.

/** The types of decision 1523's tutorial contract. */
object AppStoreTutorialOnboardingSpec {
    /** An enum that carries its Swift raw value, the form written in saves, tokens and codes. */
    interface RawValued {
        val rawValue: String
    }

    /** Swift's `init?(rawValue:)`. */
    internal inline fun <reified E> fromRaw(raw: String): E? where E : Enum<E>, E : RawValued =
        enumValues<E>().firstOrNull { it.rawValue == raw }

    /** How sure a number is. */
    enum class Certainty(override val rawValue: String) : RawValued {
        /** A formula, or a value derived from others by one: exact. */
        EXACT_MATH("exactMath"),

        /** A published device fact (the iPhone SE's screen in points). */
        DEVICE_SPEC("deviceSpec"),

        /** A value this project chose; to be tuned in player tests. */
        GAME_DEFAULT("gameDefault"),
    }

    /** The eight steps of the tutorial, in order. */
    enum class StepID(override val rawValue: String) : RawValued {
        STEP01_CAMERA_PAN_ZOOM("step01CameraPanZoom"),
        STEP02_BUILD_FIRST_STATION("step02BuildFirstStation"),
        STEP03_LAY_FIRST_TRACK("step03LayFirstTrack"),
        STEP04_PLACE_DEPOT("step04PlaceDepot"),
        STEP05_BUY_FIRST_TRAIN("step05BuyFirstTrain"),
        STEP06_ASSIGN_ROUTE_AND_DEPART("step06AssignRouteAndDepart"),
        STEP07_WATCH_FIRST_FARE_INCOME("step07WatchFirstFareIncome"),
        STEP08_OPEN_TIMETABLE_AND_REAL_MAP("step08OpenTimetableAndRealMap"),
    }

    /** The game event that finishes a step. */
    enum class GameEvent(override val rawValue: String) : RawValued {
        CAMERA_PANNED_AND_ZOOMED("cameraPannedAndZoomed"),
        STATION_BUILT("stationBuilt"),
        TRACK_LAID("trackLaid"),
        DEPOT_PLACED("depotPlaced"),
        TRAIN_BOUGHT("trainBought"),
        TRAIN_DEPARTED("trainDeparted"),
        FARE_COLLECTED("fareCollected"),
        TIMETABLE_AND_REAL_MAP_OPENED("timetableAndRealMapOpened"),
    }

    /** What a step builds, and what later steps need to still be there. */
    enum class AssetKind(override val rawValue: String) : RawValued {
        STATION("station"),
        TRACK("track"),
        DEPOT("depot"),
        TRAIN("train"),

        /** The train assigned to the line and running. */
        ROUTE("route"),
    }

    /** The tutorial's three languages. */
    enum class Language(override val rawValue: String) : RawValued {
        ZH_HANT("zhHant"),
        JA("ja"),
        EN("en"),
    }

    /** What a card on screen is for. A card replaces the one on screen only when its priority is higher. */
    enum class CalloutKind(override val rawValue: String, val priority: Int) : RawValued {
        STEP("step", 1),
        HINT("hint", 2),
        RESCUE("rescue", 3),
    }

    /** The device a scenario was written for. The rules are the same on both; the smallest phone sets the card geometry. */
    enum class Device(override val rawValue: String) : RawValued {
        IPHONE("iPhone"),
        IPAD("iPad"),
    }

    /** The four ways a new player gets stuck in the tutorial. */
    enum class StuckSituation(override val rawValue: String) : RawValued {
        BALANCE_BELOW_STEP_COST("balanceBelowStepCost"),
        REQUIRED_ASSET_DELETED("requiredAssetDeleted"),
        CAMERA_LOST_OFF_MAP("cameraLostOffMap"),
        INACTIVITY_PROLONGED("inactivityProlonged"),
    }

    /** Who a card belongs to: a step, or a rescue. */
    enum class CardOwner(override val rawValue: String) : RawValued {
        STEP01_CAMERA_PAN_ZOOM("step01CameraPanZoom"),
        STEP02_BUILD_FIRST_STATION("step02BuildFirstStation"),
        STEP03_LAY_FIRST_TRACK("step03LayFirstTrack"),
        STEP04_PLACE_DEPOT("step04PlaceDepot"),
        STEP05_BUY_FIRST_TRAIN("step05BuyFirstTrain"),
        STEP06_ASSIGN_ROUTE_AND_DEPART("step06AssignRouteAndDepart"),
        STEP07_WATCH_FIRST_FARE_INCOME("step07WatchFirstFareIncome"),
        STEP08_OPEN_TIMETABLE_AND_REAL_MAP("step08OpenTimetableAndRealMap"),
        RESCUE_GRANT("rescueGrant"),
        RESCUE_REWIND("rescueRewind"),
        RESCUE_RETURN_HOME("rescueReturnHome"),
        RESCUE_OFFER("rescueOffer"),
    }

    /** One tutorial step. */
    data class Step(
        val id: StepID,
        /** 1 to 8. */
        val order: Long,
        /** The step that must be done first (`null` for the first). */
        val prerequisite: StepID?,
        /** The game event that finishes it. */
        val requiredEvent: GameEvent,
        /** What must still exist while the player is on this step: every asset an earlier step built. */
        val requiresAssets: List<AssetKind>,
        /** What finishing it builds, if anything. */
        val producesAsset: AssetKind?,
        /** What the step costs the player, in yuan (0: free). */
        val costYuan: Long,
        /** How long a new player should take, in seconds. */
        val budgetSec: Long,
    )

    /** A tunable number with its unit and certainty. */
    data class Tunable(
        val id: String,
        val value: Long,
        val unit: String,
        val certainty: Certainty,
        val note: String,
    )

    /** An exact formula of the contract. */
    data class Formula(
        val id: String,
        val expression: String,
        val certainty: Certainty,
    )

    /** One tutorial card's text in one language. */
    data class Card(
        val owner: CardOwner,
        val language: Language,
        val text: String,
    )

    /**
     * A playtest scenario: the actions a player takes (tokens, see
     * [AppStoreTutorialOnboardingEngine.Action.parse]) and the state they end
     * in ([AppStoreTutorialOnboardingEngine.outcome]).
     */
    data class Scenario(
        val id: String,
        val device: Device,
        val title: String,
        val actions: List<String>,
        val expected: String,
    )

    /**
     * A reference case: one input line for
     * [AppStoreTutorialOnboardingEngine.runCase] and its exact output, which
     * the Python audit computes too.
     */
    data class StandardCase(
        val id: String,
        val input: String,
        val expected: String,
    )
}

/** Decision 1523's numbers, steps, cards, scenarios and reference cases. */
object AppStoreTutorialOnboardingRegistry {

    // region Time

    const val TUTORIAL_BUDGET_LIMIT_SEC = 300L
    const val IDLE_ARROW_SEC = 20L
    const val IDLE_DEMO_SEC = 45L
    const val IDLE_OFFER_SEC = 90L

    // endregion

    // region Money

    const val STARTING_BALANCE_YUAN = 150_000L
    const val RESCUE_GRANT_PERMILLE = 1_500L

    // endregion

    // region Card length and pace

    const val ZH_HANT_HARD_LIMIT = 36L
    const val JA_HARD_LIMIT = 42L
    const val EN_HARD_LIMIT = 120L
    const val ZH_HANT_SOFT_LIMIT = 30L
    const val JA_SOFT_LIMIT = 36L
    const val EN_SOFT_LIMIT = 100L
    const val MAX_CONCURRENT_CALLOUTS = 1L
    const val ZH_HANT_READ_PER_SEC = 6L
    const val JA_READ_PER_SEC = 7L
    const val EN_READ_PER_SEC = 15L
    const val MIN_DWELL_SEC = 3L
    const val COLLAPSE_GRACE_SEC = 6L

    // endregion

    // region Card geometry (iPhone SE, the narrowest supported screen)

    const val SCREEN_WIDTH_PT = 375L
    const val SCREEN_HEIGHT_PT = 667L
    const val CARD_SIDE_MARGIN_PT = 16L
    const val CARD_PADDING_PT = 16L
    const val CJK_GLYPH_PT = 17L
    const val LATIN_GLYPH_PT = 9L
    const val LINE_HEIGHT_PT = 22L
    const val TITLE_LINE_PT = 22L
    const val BUTTON_ROW_PT = 44L
    const val TOP_RESERVED_PT = 64L
    const val TOOLBAR_PT = 96L
    const val MIN_FREE_MAP_PT = 300L

    // endregion

    // region Tutorial map (metres)

    const val MAP_MIN_X = 0L
    const val MAP_MAX_X = 4_000L
    const val MAP_MIN_Y = 0L
    const val MAP_MAX_Y = 3_000L
    const val HOME_X = 1_200L
    const val HOME_Y = 900L

    // endregion

    // region Steps

    val steps: List<Spec.Step> = listOf(
        Spec.Step(
            id = Spec.StepID.STEP01_CAMERA_PAN_ZOOM,
            order = 1,
            prerequisite = null,
            requiredEvent = Spec.GameEvent.CAMERA_PANNED_AND_ZOOMED,
            requiresAssets = emptyList(),
            producesAsset = null,
            costYuan = 0,
            budgetSec = 20,
        ),
        Spec.Step(
            id = Spec.StepID.STEP02_BUILD_FIRST_STATION,
            order = 2,
            prerequisite = Spec.StepID.STEP01_CAMERA_PAN_ZOOM,
            requiredEvent = Spec.GameEvent.STATION_BUILT,
            requiresAssets = emptyList(),
            producesAsset = Spec.AssetKind.STATION,
            costYuan = 30_000,
            budgetSec = 40,
        ),
        Spec.Step(
            id = Spec.StepID.STEP03_LAY_FIRST_TRACK,
            order = 3,
            prerequisite = Spec.StepID.STEP02_BUILD_FIRST_STATION,
            requiredEvent = Spec.GameEvent.TRACK_LAID,
            requiresAssets = listOf(Spec.AssetKind.STATION),
            producesAsset = Spec.AssetKind.TRACK,
            costYuan = 24_000,
            budgetSec = 50,
        ),
        Spec.Step(
            id = Spec.StepID.STEP04_PLACE_DEPOT,
            order = 4,
            prerequisite = Spec.StepID.STEP03_LAY_FIRST_TRACK,
            requiredEvent = Spec.GameEvent.DEPOT_PLACED,
            requiresAssets = listOf(Spec.AssetKind.STATION, Spec.AssetKind.TRACK),
            producesAsset = Spec.AssetKind.DEPOT,
            costYuan = 20_000,
            budgetSec = 35,
        ),
        Spec.Step(
            id = Spec.StepID.STEP05_BUY_FIRST_TRAIN,
            order = 5,
            prerequisite = Spec.StepID.STEP04_PLACE_DEPOT,
            requiredEvent = Spec.GameEvent.TRAIN_BOUGHT,
            requiresAssets = listOf(Spec.AssetKind.STATION, Spec.AssetKind.TRACK, Spec.AssetKind.DEPOT),
            producesAsset = Spec.AssetKind.TRAIN,
            costYuan = 36_000,
            budgetSec = 30,
        ),
        Spec.Step(
            id = Spec.StepID.STEP06_ASSIGN_ROUTE_AND_DEPART,
            order = 6,
            prerequisite = Spec.StepID.STEP05_BUY_FIRST_TRAIN,
            requiredEvent = Spec.GameEvent.TRAIN_DEPARTED,
            requiresAssets = listOf(Spec.AssetKind.STATION, Spec.AssetKind.TRACK, Spec.AssetKind.DEPOT, Spec.AssetKind.TRAIN),
            producesAsset = Spec.AssetKind.ROUTE,
            costYuan = 0,
            budgetSec = 45,
        ),
        Spec.Step(
            id = Spec.StepID.STEP07_WATCH_FIRST_FARE_INCOME,
            order = 7,
            prerequisite = Spec.StepID.STEP06_ASSIGN_ROUTE_AND_DEPART,
            requiredEvent = Spec.GameEvent.FARE_COLLECTED,
            requiresAssets = listOf(Spec.AssetKind.STATION, Spec.AssetKind.TRACK, Spec.AssetKind.DEPOT, Spec.AssetKind.TRAIN, Spec.AssetKind.ROUTE),
            producesAsset = null,
            costYuan = 0,
            budgetSec = 40,
        ),
        Spec.Step(
            id = Spec.StepID.STEP08_OPEN_TIMETABLE_AND_REAL_MAP,
            order = 8,
            prerequisite = Spec.StepID.STEP07_WATCH_FIRST_FARE_INCOME,
            requiredEvent = Spec.GameEvent.TIMETABLE_AND_REAL_MAP_OPENED,
            requiresAssets = listOf(Spec.AssetKind.STATION, Spec.AssetKind.TRACK, Spec.AssetKind.DEPOT, Spec.AssetKind.TRAIN, Spec.AssetKind.ROUTE),
            producesAsset = null,
            costYuan = 0,
            budgetSec = 30,
        ),
    )

    // endregion

    // region Tunables and formulas

    val tunables: List<Spec.Tunable> = listOf(
        Spec.Tunable("tutorialBudgetLimitSec", TUTORIAL_BUDGET_LIMIT_SEC, "s", Spec.Certainty.GAME_DEFAULT, "all eight steps within five minutes"),
        Spec.Tunable("idleArrowSec", IDLE_ARROW_SEC, "s", Spec.Certainty.GAME_DEFAULT, "arrow hint, and the return-home pulse off the map"),
        Spec.Tunable("idleDemoSec", IDLE_DEMO_SEC, "s", Spec.Certainty.GAME_DEFAULT, "interactive demonstration"),
        Spec.Tunable("idleOfferSec", IDLE_OFFER_SEC, "s", Spec.Certainty.GAME_DEFAULT, "offer to finish the step or skip"),
        Spec.Tunable("startingBalanceYuan", STARTING_BALANCE_YUAN, "yuan", Spec.Certainty.GAME_DEFAULT, "tutorial starting money"),
        Spec.Tunable("rescueGrantPermille", RESCUE_GRANT_PERMILLE, "permille", Spec.Certainty.GAME_DEFAULT, "grant tops the balance up to 1.5 times the step cost"),
        Spec.Tunable("zhHantHardLimit", ZH_HANT_HARD_LIMIT, "chars", Spec.Certainty.GAME_DEFAULT, "Traditional Chinese card hard limit"),
        Spec.Tunable("jaHardLimit", JA_HARD_LIMIT, "chars", Spec.Certainty.GAME_DEFAULT, "Japanese card hard limit"),
        Spec.Tunable("enHardLimit", EN_HARD_LIMIT, "chars", Spec.Certainty.GAME_DEFAULT, "English card hard limit"),
        Spec.Tunable("zhHantSoftLimit", ZH_HANT_SOFT_LIMIT, "chars", Spec.Certainty.GAME_DEFAULT, "Traditional Chinese limit for the registry's own cards"),
        Spec.Tunable("jaSoftLimit", JA_SOFT_LIMIT, "chars", Spec.Certainty.GAME_DEFAULT, "Japanese limit for the registry's own cards"),
        Spec.Tunable("enSoftLimit", EN_SOFT_LIMIT, "chars", Spec.Certainty.GAME_DEFAULT, "English limit for the registry's own cards"),
        Spec.Tunable("maxConcurrentCallouts", MAX_CONCURRENT_CALLOUTS, "cards", Spec.Certainty.GAME_DEFAULT, "cards on screen at once"),
        Spec.Tunable("zhHantReadPerSec", ZH_HANT_READ_PER_SEC, "chars/s", Spec.Certainty.GAME_DEFAULT, "Traditional Chinese reading pace"),
        Spec.Tunable("jaReadPerSec", JA_READ_PER_SEC, "chars/s", Spec.Certainty.GAME_DEFAULT, "Japanese reading pace"),
        Spec.Tunable("enReadPerSec", EN_READ_PER_SEC, "chars/s", Spec.Certainty.GAME_DEFAULT, "English reading pace"),
        Spec.Tunable("minDwellSec", MIN_DWELL_SEC, "s", Spec.Certainty.GAME_DEFAULT, "shortest time a card stays open"),
        Spec.Tunable("collapseGraceSec", COLLAPSE_GRACE_SEC, "s", Spec.Certainty.GAME_DEFAULT, "time after the dwell before a card folds to its title"),
        Spec.Tunable("screenWidthPt", SCREEN_WIDTH_PT, "pt", Spec.Certainty.DEVICE_SPEC, "iPhone SE width"),
        Spec.Tunable("screenHeightPt", SCREEN_HEIGHT_PT, "pt", Spec.Certainty.DEVICE_SPEC, "iPhone SE height"),
        Spec.Tunable("cardSideMarginPt", CARD_SIDE_MARGIN_PT, "pt", Spec.Certainty.GAME_DEFAULT, "card margin to the screen edge"),
        Spec.Tunable("cardPaddingPt", CARD_PADDING_PT, "pt", Spec.Certainty.GAME_DEFAULT, "card inner padding"),
        Spec.Tunable("cjkGlyphPt", CJK_GLYPH_PT, "pt", Spec.Certainty.GAME_DEFAULT, "Chinese and Japanese glyph width"),
        Spec.Tunable("latinGlyphPt", LATIN_GLYPH_PT, "pt", Spec.Certainty.GAME_DEFAULT, "English average glyph width, rounded up"),
        Spec.Tunable("lineHeightPt", LINE_HEIGHT_PT, "pt", Spec.Certainty.GAME_DEFAULT, "body line height"),
        Spec.Tunable("titleLinePt", TITLE_LINE_PT, "pt", Spec.Certainty.GAME_DEFAULT, "card title line"),
        Spec.Tunable("buttonRowPt", BUTTON_ROW_PT, "pt", Spec.Certainty.GAME_DEFAULT, "Skip and Next row"),
        Spec.Tunable("topReservedPt", TOP_RESERVED_PT, "pt", Spec.Certainty.GAME_DEFAULT, "status bar and top HUD"),
        Spec.Tunable("toolbarPt", TOOLBAR_PT, "pt", Spec.Certainty.GAME_DEFAULT, "bottom toolbar and home indicator"),
        Spec.Tunable("minFreeMapPt", MIN_FREE_MAP_PT, "pt", Spec.Certainty.GAME_DEFAULT, "map band left free to tap"),
        Spec.Tunable("mapMinX", MAP_MIN_X, "m", Spec.Certainty.GAME_DEFAULT, "tutorial map west edge"),
        Spec.Tunable("mapMaxX", MAP_MAX_X, "m", Spec.Certainty.GAME_DEFAULT, "tutorial map east edge"),
        Spec.Tunable("mapMinY", MAP_MIN_Y, "m", Spec.Certainty.GAME_DEFAULT, "tutorial map south edge"),
        Spec.Tunable("mapMaxY", MAP_MAX_Y, "m", Spec.Certainty.GAME_DEFAULT, "tutorial map north edge"),
        Spec.Tunable("homeX", HOME_X, "m", Spec.Certainty.GAME_DEFAULT, "start point east"),
        Spec.Tunable("homeY", HOME_Y, "m", Spec.Certainty.GAME_DEFAULT, "start point north"),
    )

    val formulas: List<Spec.Formula> = listOf(
        Spec.Formula("budgetTotal", "total = sum(step.budgetSec) <= tutorialBudgetLimitSec", Spec.Certainty.EXACT_MATH),
        Spec.Formula("grantTarget", "target = costYuan * rescueGrantPermille / 1000; grant = target - balance when 0 < costYuan and balance < costYuan", Spec.Certainty.EXACT_MATH),
        Spec.Formula("idleTier", "idle >= idleOfferSec: offer; >= idleDemoSec: demo; >= idleArrowSec: arrow; else none", Spec.Certainty.EXACT_MATH),
        Spec.Formula("offMap", "x < mapMinX or x > mapMaxX or y < mapMinY or y > mapMaxY", Spec.Certainty.EXACT_MATH),
        Spec.Formula("rewindTarget", "earliest step whose producesAsset is a missing requiresAsset", Spec.Certainty.EXACT_MATH),
        Spec.Formula("units", "units = count of Unicode scalars", Spec.Certainty.EXACT_MATH),
        Spec.Formula("cardTextWidth", "screenWidthPt - 2 * cardSideMarginPt - 2 * cardPaddingPt", Spec.Certainty.EXACT_MATH),
        Spec.Formula("charsPerLine", "cardTextWidth / glyphPt", Spec.Certainty.EXACT_MATH),
        Spec.Formula("lines", "ceil(units / charsPerLine)", Spec.Certainty.EXACT_MATH),
        Spec.Formula("cardHeight", "2 * cardPaddingPt + titleLinePt + buttonRowPt + lines * lineHeightPt", Spec.Certainty.EXACT_MATH),
        Spec.Formula("maxCardHeight", "screenHeightPt - topReservedPt - toolbarPt - minFreeMapPt", Spec.Certainty.EXACT_MATH),
        Spec.Formula("dwell", "max(minDwellSec, ceil(units / readPerSec))", Spec.Certainty.EXACT_MATH),
        Spec.Formula("collapse", "dwell + collapseGraceSec < idleArrowSec", Spec.Certainty.EXACT_MATH),
        Spec.Formula("casesDigest", "FNV-1a 64 of the UTF-8 of every expected output joined by newlines", Spec.Certainty.EXACT_MATH),
    )

    // endregion

    // region Cards

    val cards: List<Spec.Card> = listOf(
        Spec.Card(Spec.CardOwner.STEP01_CAMERA_PAN_ZOOM, Spec.Language.ZH_HANT, "拖曳地圖移動，兩指捏合縮放，找到發光的起點。"),
        Spec.Card(Spec.CardOwner.STEP01_CAMERA_PAN_ZOOM, Spec.Language.JA, "ドラッグで地図を動かし、ピンチで拡大縮小して光る起点を探そう。"),
        Spec.Card(Spec.CardOwner.STEP01_CAMERA_PAN_ZOOM, Spec.Language.EN, "Drag to move the map and pinch to zoom. Find the glowing start point."),
        Spec.Card(Spec.CardOwner.STEP02_BUILD_FIRST_STATION, Spec.Language.ZH_HANT, "點建造並選車站，在發光處放下第一座車站。"),
        Spec.Card(Spec.CardOwner.STEP02_BUILD_FIRST_STATION, Spec.Language.JA, "建設をタップして駅を選び、光る場所に最初の駅を置こう。"),
        Spec.Card(Spec.CardOwner.STEP02_BUILD_FIRST_STATION, Spec.Language.EN, "Tap Build, choose Station, and place your first station on the glowing spot."),
        Spec.Card(Spec.CardOwner.STEP03_LAY_FIRST_TRACK, Spec.Language.ZH_HANT, "選鐵軌，從車站拉到下一個發光點，鋪好第一段路線。"),
        Spec.Card(Spec.CardOwner.STEP03_LAY_FIRST_TRACK, Spec.Language.JA, "線路を選び、駅から次の光る地点までなぞって最初の線路を敷こう。"),
        Spec.Card(Spec.CardOwner.STEP03_LAY_FIRST_TRACK, Spec.Language.EN, "Choose Track and drag from your station to the next glowing spot to lay your first line."),
        Spec.Card(Spec.CardOwner.STEP04_PLACE_DEPOT, Spec.Language.ZH_HANT, "在路線旁蓋一座機廠，列車會在這裡出入庫與保養。"),
        Spec.Card(Spec.CardOwner.STEP04_PLACE_DEPOT, Spec.Language.JA, "線路の横に車両基地を建てよう。列車はここから出入りして点検を受けます。"),
        Spec.Card(Spec.CardOwner.STEP04_PLACE_DEPOT, Spec.Language.EN, "Build a depot beside the line. Trains leave from it and return there for upkeep."),
        Spec.Card(Spec.CardOwner.STEP05_BUY_FIRST_TRAIN, Spec.Language.ZH_HANT, "打開列車，買下第一列火車，它會停在機廠等你派車。"),
        Spec.Card(Spec.CardOwner.STEP05_BUY_FIRST_TRAIN, Spec.Language.JA, "列車を開いて最初の車両を買おう。車両基地で出番を待ちます。"),
        Spec.Card(Spec.CardOwner.STEP05_BUY_FIRST_TRAIN, Spec.Language.EN, "Open Trains and buy your first train. It waits in the depot until you send it out."),
        Spec.Card(Spec.CardOwner.STEP06_ASSIGN_ROUTE_AND_DEPART, Spec.Language.ZH_HANT, "把列車指定到這條路線，按發車，看它開出第一班。"),
        Spec.Card(Spec.CardOwner.STEP06_ASSIGN_ROUTE_AND_DEPART, Spec.Language.JA, "列車をこの路線に割り当てて発車を押し、最初の便を見送ろう。"),
        Spec.Card(Spec.CardOwner.STEP06_ASSIGN_ROUTE_AND_DEPART, Spec.Language.EN, "Assign the train to this line and tap Depart to watch its first run."),
        Spec.Card(Spec.CardOwner.STEP07_WATCH_FIRST_FARE_INCOME, Spec.Language.ZH_HANT, "列車到站載客，第一筆車資就會進帳。"),
        Spec.Card(Spec.CardOwner.STEP07_WATCH_FIRST_FARE_INCOME, Spec.Language.JA, "列車が駅で乗客を乗せると、最初の運賃が入ります。"),
        Spec.Card(Spec.CardOwner.STEP07_WATCH_FIRST_FARE_INCOME, Spec.Language.EN, "When the train picks up passengers at a station, your first fares come in."),
        Spec.Card(Spec.CardOwner.STEP08_OPEN_TIMETABLE_AND_REAL_MAP, Spec.Language.ZH_HANT, "打開時刻表看班次，再切到實景地圖看真實路線。"),
        Spec.Card(Spec.CardOwner.STEP08_OPEN_TIMETABLE_AND_REAL_MAP, Spec.Language.JA, "時刻表で便を確かめ、実景地図に切り替えて本物の路線を見よう。"),
        Spec.Card(Spec.CardOwner.STEP08_OPEN_TIMETABLE_AND_REAL_MAP, Spec.Language.EN, "Open the timetable to see your runs, then switch to the real-world map to see real lines."),
        Spec.Card(Spec.CardOwner.RESCUE_GRANT, Spec.Language.ZH_HANT, "教學補助已入帳，不必歸還，繼續下一步吧。"),
        Spec.Card(Spec.CardOwner.RESCUE_GRANT, Spec.Language.JA, "チュートリアル用の資金を追加しました。返済は不要です。"),
        Spec.Card(Spec.CardOwner.RESCUE_GRANT, Spec.Language.EN, "Tutorial funds added. You do not need to pay them back."),
        Spec.Card(Spec.CardOwner.RESCUE_REWIND, Spec.Language.ZH_HANT, "這一步需要的設施不見了，先回上一步重蓋。"),
        Spec.Card(Spec.CardOwner.RESCUE_REWIND, Spec.Language.JA, "必要な施設がなくなったので、前の手順に戻って建て直そう。"),
        Spec.Card(Spec.CardOwner.RESCUE_REWIND, Spec.Language.EN, "Something this step needs is gone, so we went back a step to build it again."),
        Spec.Card(Spec.CardOwner.RESCUE_RETURN_HOME, Spec.Language.ZH_HANT, "點這裡回到起點車站。"),
        Spec.Card(Spec.CardOwner.RESCUE_RETURN_HOME, Spec.Language.JA, "ここをタップすると最初の駅に戻ります。"),
        Spec.Card(Spec.CardOwner.RESCUE_RETURN_HOME, Spec.Language.EN, "Tap here to go back to your first station."),
        Spec.Card(Spec.CardOwner.RESCUE_OFFER, Spec.Language.ZH_HANT, "卡住了嗎？可以代你完成這一步，或跳過教學。"),
        Spec.Card(Spec.CardOwner.RESCUE_OFFER, Spec.Language.JA, "困ったら、この手順をおまかせするかチュートリアルをスキップできます。"),
        Spec.Card(Spec.CardOwner.RESCUE_OFFER, Spec.Language.EN, "Stuck? Let us finish this step for you, or skip the tutorial."),
    )

    // endregion

    // region Scenarios

    val scenarios: List<Spec.Scenario> = listOf(
        Spec.Scenario(
            id = "S01",
            device = Spec.Device.IPHONE,
            title = "iPhone smooth run through all eight steps",
            actions = listOf(
                "start",
                "do:cameraPannedAndZoomed@20",
                "do:stationBuilt@40",
                "do:trackLaid@50",
                "do:depotPlaced@35",
                "do:trainBought@30",
                "do:trainDeparted@45",
                "do:fareCollected@40",
                "do:timetableAndRealMapOpened@30",
            ),
            expected = "mode=completed step=- slot=career balance=40000 career=40000/r8 sandboxWrites=0 grants=0 rewinds=0 elapsed=290 last=completed",
        ),
        Spec.Scenario(
            id = "S02",
            device = Spec.Device.IPAD,
            title = "iPad smooth run, faster than the budgets",
            actions = listOf(
                "start",
                "do:cameraPannedAndZoomed@12",
                "do:stationBuilt@25",
                "do:trackLaid@38",
                "do:depotPlaced@22",
                "do:trainBought@18",
                "do:trainDeparted@30",
                "do:fareCollected@35",
                "do:timetableAndRealMapOpened@20",
            ),
            expected = "mode=completed step=- slot=career balance=40000 career=40000/r8 sandboxWrites=0 grants=0 rewinds=0 elapsed=200 last=completed",
        ),
        Spec.Scenario(
            id = "S03",
            device = Spec.Device.IPHONE,
            title = "skip at step 2 into free play, no hints after",
            actions = listOf(
                "start",
                "do:cameraPannedAndZoomed@15",
                "skip",
                "wait:120",
            ),
            expected = "mode=skipped step=- slot=career balance=150000 career=150000/r1 sandboxWrites=0 grants=0 rewinds=0 elapsed=15 last=ignored:wait",
        ),
        Spec.Scenario(
            id = "S04",
            device = Spec.Device.IPHONE,
            title = "overspending at step 3 gets the 1.5x grant",
            actions = listOf(
                "start",
                "do:cameraPannedAndZoomed@20",
                "do:stationBuilt@40",
                "spend:110000",
            ),
            expected = "mode=active step=step03LayFirstTrack slot=career balance=36000 career=36000/r2 sandboxWrites=0 grants=1 rewinds=0 elapsed=60 last=grant:26000->36000",
        ),
        Spec.Scenario(
            id = "S05",
            device = Spec.Device.IPHONE,
            title = "depot deleted at step 5 rewinds to step 4",
            actions = listOf(
                "start",
                "do:cameraPannedAndZoomed@20",
                "do:stationBuilt@40",
                "do:trackLaid@50",
                "do:depotPlaced@35",
                "delete:depot",
            ),
            expected = "mode=active step=step04PlaceDepot slot=career balance=76000 career=76000/r4 sandboxWrites=0 grants=0 rewinds=1 elapsed=145 last=rewind:step04PlaceDepot",
        ),
        Spec.Scenario(
            id = "S06",
            device = Spec.Device.IPHONE,
            title = "idle at step 1: 19 s nothing, 20 s arrow, 45 s demo, 90 s offer",
            actions = listOf(
                "start",
                "wait:19",
                "wait:1",
                "wait:25",
                "wait:45",
            ),
            expected = "mode=active step=step01CameraPanZoom slot=career balance=150000 career=150000/r0 sandboxWrites=0 grants=0 rewinds=0 elapsed=90 last=hint:offerAutoCompleteOrSkip",
        ),
        Spec.Scenario(
            id = "S07",
            device = Spec.Device.IPAD,
            title = "camera off the map, pulse at 20 s, tap brings it home",
            actions = listOf(
                "start",
                "do:cameraPannedAndZoomed@20",
                "pan:5200,900",
                "wait:19",
                "wait:1",
                "tapHome",
            ),
            expected = "mode=active step=step02BuildFirstStation slot=career balance=150000 career=150000/r1 sandboxWrites=0 grants=0 rewinds=0 elapsed=40 last=recentered:1200,900",
        ),
        Spec.Scenario(
            id = "S08",
            device = Spec.Device.IPHONE,
            title = "Traditional Chinese card of 37 characters is refused",
            actions = listOf(
                "start",
                "card:zhHant:step:先點建造再選車站，把第一座車站放在發光的圓圈裡，接著往右拉出一段新鐵軌吧。",
            ),
            expected = "mode=active step=step01CameraPanZoom slot=career balance=150000 career=150000/r0 sandboxWrites=0 grants=0 rewinds=0 elapsed=0 last=reject:overLength:zhHant:37/36",
        ),
        Spec.Scenario(
            id = "S09",
            device = Spec.Device.IPAD,
            title = "English card of 121 characters is refused",
            actions = listOf(
                "start",
                "card:en:step:Tap Build, choose Station and place it on the glowing ring, then drag a track to the right and build a depot by it soon!!",
            ),
            expected = "mode=active step=step01CameraPanZoom slot=career balance=150000 career=150000/r0 sandboxWrites=0 grants=0 rewinds=0 elapsed=0 last=reject:overLength:en:121/120",
        ),
        Spec.Scenario(
            id = "S10",
            device = Spec.Device.IPHONE,
            title = "a second card while one is shown is refused",
            actions = listOf(
                "start",
                "card:zhHant:step:拖曳地圖移動，兩指捏合縮放，找到發光的起點。",
                "card:ja:step:駅を選んで光る場所に置こう。",
                "card:en:rescue:Tap here to go back to your first station.",
                "card:zhHant:step:點建造並選車站，在發光處放下第一座車站。",
            ),
            expected = "mode=active step=step01CameraPanZoom slot=career balance=150000 career=150000/r0 sandboxWrites=0 grants=0 rewinds=0 elapsed=0 last=reject:concurrent:rescue",
        ),
        Spec.Scenario(
            id = "S11",
            device = Spec.Device.IPHONE,
            title = "replay from Settings in the sandbox, track deleted and relaid, the career save untouched",
            actions = listOf(
                "start",
                "do:cameraPannedAndZoomed@20",
                "do:stationBuilt@40",
                "do:trackLaid@50",
                "do:depotPlaced@35",
                "do:trainBought@30",
                "do:trainDeparted@45",
                "do:fareCollected@40",
                "do:timetableAndRealMapOpened@30",
                "replay",
                "do:cameraPannedAndZoomed@10",
                "do:stationBuilt@10",
                "do:trackLaid@10",
                "do:depotPlaced@10",
                "do:trainBought@10",
                "delete:track",
                "do:trackLaid@10",
            ),
            expected = "mode=active step=step06AssignRouteAndDepart slot=sandbox balance=16000 career=40000/r8 sandboxWrites=6 grants=0 rewinds=1 elapsed=60 last=advanced:step06AssignRouteAndDepart",
        ),
        Spec.Scenario(
            id = "S12",
            device = Spec.Device.IPAD,
            title = "a veteran skips at step 1, replays all eight in the sandbox, the career save untouched",
            actions = listOf(
                "start",
                "skip",
                "replay",
                "do:cameraPannedAndZoomed@10",
                "do:stationBuilt@10",
                "do:trackLaid@10",
                "do:depotPlaced@10",
                "do:trainBought@10",
                "do:trainDeparted@10",
                "do:fareCollected@10",
                "do:timetableAndRealMapOpened@10",
            ),
            expected = "mode=skipped step=- slot=career balance=150000 career=150000/r0 sandboxWrites=8 grants=0 rewinds=0 elapsed=80 last=sandbox:closed:completed",
        ),
    )

    // endregion

    // region Reference cases

    val standardCases: List<Spec.StandardCase> = listOf(
        Spec.StandardCase("C01", "budget", "steps=8 total=290 limit=300 within"),
        Spec.StandardCase("C02", "rescue step=step03LayFirstTrack balance=24000", "none"),
        Spec.StandardCase("C03", "rescue step=step03LayFirstTrack balance=10000", "grant:26000->36000"),
        Spec.StandardCase("C04", "rescue step=step03LayFirstTrack balance=5000 granted=1", "hint:offerAutoCompleteOrSkip"),
        Spec.StandardCase("C05", "rescue step=step05BuyFirstTrain assets=station,track", "rewind:step04PlaceDepot"),
        Spec.StandardCase("C06", "rescue step=step07WatchFirstFareIncome assets=depot,train,route", "rewind:step02BuildFirstStation"),
        Spec.StandardCase("C07", "rescue step=step01CameraPanZoom idle=19", "none"),
        Spec.StandardCase("C08", "rescue step=step01CameraPanZoom idle=20", "hint:arrow"),
        Spec.StandardCase("C09", "rescue step=step01CameraPanZoom idle=45", "hint:demo"),
        Spec.StandardCase("C10", "rescue step=step01CameraPanZoom idle=90", "hint:offerAutoCompleteOrSkip"),
        Spec.StandardCase("C11", "rescue step=step02BuildFirstStation idle=20 cam=5200,900", "pulse:returnHome"),
        Spec.StandardCase("C12", "callout lang=zhHant kind=step visible=- text=先點建造再選車站，把第一座車站放在發光的圓圈裡，接著往右拉出一段鐵軌吧。", "show:zhHant:36/36"),
        Spec.StandardCase("C13", "callout lang=zhHant kind=step visible=- text=先點建造再選車站，把第一座車站放在發光的圓圈裡，接著往右拉出一段新鐵軌吧。", "reject:overLength:zhHant:37/36"),
        Spec.StandardCase("C14", "callout lang=en kind=step visible=- text=Tap Build, choose Station and place it on the glowing ring, then drag a track to the right and build a depot by it soon!!", "reject:overLength:en:121/120"),
        Spec.StandardCase("C15", "callout lang=ja kind=step visible=step text=駅を選んで光る場所に置こう。", "reject:concurrent:step"),
        Spec.StandardCase("C16", "dwell lang=en text=Tap Build, choose Station and place it on the glowing ring, then drag a track to the right and build a depot by it soon.", "units=120 lines=4 height=186pt dwell=8s collapse=14s fits"),
    )

    /** FNV-1a 64 of the sixteen expected outputs joined by newlines: the tests and the Python audit both recompute it. */
    const val STANDARD_CASES_DIGEST: ULong = 0x5b70_a8f6_6b2d_2a03uL

    // endregion

    // region Pending

    /**
     * Every number not yet tuned in a player test: the game-default tunables,
     * each step's time budget and each costed step's price.
     */
    val pendingItems: List<String>
        get() = tunables.filter { it.certainty == Spec.Certainty.GAME_DEFAULT }.map { "${it.id} = ${it.value} ${it.unit}" } +
            steps.map { "budget.${it.id.rawValue} = ${it.budgetSec} s" } +
            steps.filter { it.costYuan > 0 }.map { "cost.${it.id.rawValue} = ${it.costYuan} yuan" }

    // endregion
}
