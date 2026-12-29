package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailDiscoveryEngine.Coordinate
import io.github.a91453.railwaygame.RailDiscoveryEngine.Countries
import io.github.a91453.railwaygame.RailDiscoveryEngine.Frame
import io.github.a91453.railwaygame.RailDiscoveryEngine.Language
import io.github.a91453.railwaygame.RailDiscoveryEngine.Names
import io.github.a91453.railwaygame.RailDiscoveryEngine.Region
import io.github.a91453.railwaygame.RailDiscoveryEngine.SwiftText
import io.github.a91453.railwaygame.RailDiscoveryEngine.Words

/*
 * Decision 2202 (Android 1:1 port of iOS decisions 1190, 1228, 1240, 1698,
 * 1750, 1775 and 1776): `Sources/GamePresentation/CabAnnouncer.swift`, rule for
 * rule: when a followed train announces its next stop, what it says in each
 * language, and the recorded phrases, names and pauses the announcement is
 * spliced from.
 *
 * The words of the announcement itself (languages, phrases, segments, pauses)
 * are the parts of `CabAnnouncerAudio.swift` these rules are written in. What
 * other Swift files decide is asked of [Queries] and [Catalog]. Nothing here
 * plays a sound or reads or changes a running game. Every type lives inside the
 * object. Change iOS first: the tests lock the Swift source.
 */
internal object CabAnnouncerEngine {
    // region When announcements are heard (`CabAnnouncerMode`)

    /** The camera on a followed train (`Map3DFollow.View`). */
    enum class FollowView {
        CAB,
        WINDOW,
        BACK,
        ABOVE_BACK,
        SIDE,
        STATION,
    }

    /** Whether announcements are on, and what the switch says (`CabAnnouncerMode`). */
    object Mode {
        const val STORAGE_KEY: String = "map.cabAnnouncer"
        const val DEFAULT_ENABLED: Boolean = true

        /** The fastest speed at which speech is still understood (`1×` full, `10×` compact). */
        val MAXIMUM_SPEED: GameSpeed = GameSpeed.X10
        /** Decision 2393: shortest real-time leg duration (seconds) that still speaks a compact `10×` callout. */
        const val COMPACT_MINIMUM_REAL_SECONDS: Double = 3.0
        /** Decision 2393: fallback minimum leg distance (metres) for compact `10×` callouts without a timetable run. */
        const val COMPACT_MINIMUM_LEG_METRES: Double = 350.0
        /** Decision 2393: do not start a fresh compact `10×` callout inside the final 30% of the leg. */
        const val COMPACT_REMAINING_SHARE_FLOOR: Double = 0.30

        /** Decision 2393: whether [speed] uses compact single-language once-per-stop callouts (`10×`). */
        fun isCompact(speed: GameSpeed): Boolean =
            speed.tenthsPerTick > GameSpeed.X1.tenthsPerTick && speed.tenthsPerTick <= MAXIMUM_SPEED.tenthsPerTick

        fun allows(view: FollowView): Boolean = when (view) {
            FollowView.CAB, FollowView.WINDOW, FollowView.BACK, FollowView.ABOVE_BACK -> true
            FollowView.SIDE, FollowView.STATION -> false
        }

        fun allows(speed: GameSpeed, isPaused: Boolean): Boolean = !isPaused && speed.tenthsPerTick <= MAXIMUM_SPEED.tenthsPerTick

        /** Whether what is being said stops at once. */
        fun shouldSilence(
            isFollowingTrain: Boolean,
            followView: FollowView?,
            speed: GameSpeed,
            isPaused: Boolean,
            enabled: Boolean,
            soundsOn: Boolean,
        ): Boolean {
            if (!isFollowingTrain || !enabled || !soundsOn || followView == null) return true
            return !allows(followView) || !allows(speed, isPaused)
        }

        fun toggleTitle(words: Words): String = words.text("Cab Announcements", "車內廣播")

        fun statusText(enabled: Boolean, words: Words): String =
            if (enabled) words.text("Announcements On", "車內廣播開啟") else words.text("Announcements Muted", "車內廣播靜音")

        fun hint(enabled: Boolean, words: Words): String = if (enabled) {
            words.text(
                "Speaks next-stop and arrival announcements while following a train. Tap to mute.",
                "跟車時播放下一站與到站車內廣播。點一下靜音。",
            )
        } else {
            words.text("Cab announcements are muted. Tap to turn on.", "車內廣播已靜音。點一下開啟。")
        }
    }

    // endregion

    // region What an announcement is made of (`CabAnnouncerAudio.swift`)

    /** The languages announcements are recorded in (`CabSpeechLanguage`). */
    enum class SpeechLanguage(val bcp47: String) {
        JA_JP("ja-JP"),
        ZH_TW("zh-TW"),
        ZH_HK("zh-HK"),
        FI_FI("fi-FI"),
        EN_US("en-US"),
        ;

        companion object {
            fun of(language: Language): SpeechLanguage = when (language) {
                Language.TRADITIONAL_CHINESE -> ZH_TW
                Language.ENGLISH -> EN_US
                Language.JAPANESE -> JA_JP
            }

            /** The region's language and then English, or the player's alone off the real maps (`languagePair(for:displayLanguage:)`). */
            fun pair(region: Region?, language: Language): List<SpeechLanguage> = when (region) {
                Region.KYUSHU, Region.KANSAI -> listOf(JA_JP, EN_US)
                Region.TAIWAN -> listOf(ZH_TW, EN_US)
                Region.HONG_KONG -> listOf(ZH_HK, EN_US)
                Region.ROVANIEMI -> listOf(FI_FI, EN_US)
                null -> listOf(of(language))
            }
        }
    }

    /** A recorded phrase (`CabSpeechPhrase`). */
    enum class Phrase(val rawValue: String, val language: SpeechLanguage) {
        JA_WELCOME("ja_welcome", SpeechLanguage.JA_JP),
        JA_BOUND_PREFIX("ja_bound_prefix", SpeechLanguage.JA_JP),
        JA_BOUND_SUFFIX("ja_bound_suffix", SpeechLanguage.JA_JP),
        JA_NEXT("ja_next", SpeechLanguage.JA_JP),
        JA_APPROACHING("ja_approaching", SpeechLanguage.JA_JP),
        JA_TERMINUS("ja_terminus", SpeechLanguage.JA_JP),
        JA_TRANSFER("ja_transfer", SpeechLanguage.JA_JP),
        JA_BELONGINGS("ja_belongings", SpeechLanguage.JA_JP),
        JA_MIND_STEP("ja_mind_step", SpeechLanguage.JA_JP),
        JA_HOLD_ON("ja_hold_on", SpeechLanguage.JA_JP),
        JA_HOLD_DEPART("ja_hold_depart", SpeechLanguage.JA_JP),
        JA_DOOR_CLOSING("ja_door_closing", SpeechLanguage.JA_JP),
        JA_DOOR_RIGHT("ja_door_right", SpeechLanguage.JA_JP),
        JA_SWAY_WARN("ja_sway_warn", SpeechLanguage.JA_JP),
        JA_PLATFORM_IN("ja_platform_in", SpeechLanguage.JA_JP),
        JA_PLATFORM_BOARD("ja_platform_board", SpeechLanguage.JA_JP),
        JA_PAUSE("ja_pause", SpeechLanguage.JA_JP),
        JA_DESU("ja_desu", SpeechLanguage.JA_JP),
        JA_NEXT_TERMINUS("ja_next_terminus", SpeechLanguage.JA_JP),
        JA_APPROACHING_TERMINUS("ja_approaching_terminus", SpeechLanguage.JA_JP),
        JA_ARRIVING_AT("ja_arriving_at", SpeechLanguage.JA_JP),
        JA_TRANSFER_OTHER("ja_transfer_other", SpeechLanguage.JA_JP),
        JA_THANK_YOU("ja_thank_you", SpeechLanguage.JA_JP),
        ZH_TW_GREETING("zh_tw_greeting", SpeechLanguage.ZH_TW),
        ZH_TW_WELCOME_ABOARD("zh_tw_welcome_aboard", SpeechLanguage.ZH_TW),
        ZH_TW_TRAIN_BOUND_FOR("zh_tw_train_bound_for", SpeechLanguage.ZH_TW),
        ZH_TW_BOUND_FOR("zh_tw_bound_for", SpeechLanguage.ZH_TW),
        ZH_TW_NEXT("zh_tw_next", SpeechLanguage.ZH_TW),
        ZH_TW_NEXT_TERMINUS("zh_tw_next_terminus", SpeechLanguage.ZH_TW),
        ZH_TW_TRANSFER_CAN("zh_tw_transfer_can", SpeechLanguage.ZH_TW),
        ZH_TW_TRANSFER_OTHER("zh_tw_transfer_other", SpeechLanguage.ZH_TW),
        ZH_TW_APPROACHING("zh_tw_approaching", SpeechLanguage.ZH_TW),
        ZH_TW_APPROACHING_TERMINUS("zh_tw_approaching_terminus", SpeechLanguage.ZH_TW),
        ZH_TW_TERMINUS_THANKS("zh_tw_terminus_thanks", SpeechLanguage.ZH_TW),
        ZH_TW_TRANSFER_PREFIX("zh_tw_transfer_prefix", SpeechLanguage.ZH_TW),
        ZH_TW_TRANSFER_PREPARE_EXIT("zh_tw_transfer_prepare_exit", SpeechLanguage.ZH_TW),
        ZH_TW_TRANSFER_OTHER_PREPARE_EXIT("zh_tw_transfer_other_prepare_exit", SpeechLanguage.ZH_TW),
        ZH_TW_PREPARE_EXIT("zh_tw_prepare_exit", SpeechLanguage.ZH_TW),
        ZH_TW_MIND_GAP("zh_tw_mind_gap", SpeechLanguage.ZH_TW),
        ZH_TW_DOOR_CLOSING("zh_tw_door_closing", SpeechLanguage.ZH_TW),
        ZH_HK_GREETING("zh_hk_greeting", SpeechLanguage.ZH_HK),
        ZH_HK_WELCOME_ABOARD("zh_hk_welcome_aboard", SpeechLanguage.ZH_HK),
        ZH_HK_TRAIN_BOUND_FOR("zh_hk_train_bound_for", SpeechLanguage.ZH_HK),
        ZH_HK_BOUND_FOR("zh_hk_bound_for", SpeechLanguage.ZH_HK),
        ZH_HK_NEXT("zh_hk_next", SpeechLanguage.ZH_HK),
        ZH_HK_NEXT_TERMINUS("zh_hk_next_terminus", SpeechLanguage.ZH_HK),
        ZH_HK_TRANSFER_CAN("zh_hk_transfer_can", SpeechLanguage.ZH_HK),
        ZH_HK_TRANSFER_OTHER("zh_hk_transfer_other", SpeechLanguage.ZH_HK),
        ZH_HK_APPROACHING("zh_hk_approaching", SpeechLanguage.ZH_HK),
        ZH_HK_APPROACHING_TERMINUS("zh_hk_approaching_terminus", SpeechLanguage.ZH_HK),
        ZH_HK_TERMINUS_THANKS("zh_hk_terminus_thanks", SpeechLanguage.ZH_HK),
        ZH_HK_TRANSFER_PREFIX("zh_hk_transfer_prefix", SpeechLanguage.ZH_HK),
        ZH_HK_TRANSFER_PREPARE_EXIT("zh_hk_transfer_prepare_exit", SpeechLanguage.ZH_HK),
        ZH_HK_TRANSFER_OTHER_PREPARE_EXIT("zh_hk_transfer_other_prepare_exit", SpeechLanguage.ZH_HK),
        ZH_HK_PREPARE_EXIT("zh_hk_prepare_exit", SpeechLanguage.ZH_HK),
        ZH_HK_MIND_GAP("zh_hk_mind_gap", SpeechLanguage.ZH_HK),
        ZH_HK_DOOR_CLOSING("zh_hk_door_closing", SpeechLanguage.ZH_HK),
        FI_WELCOME("fi_welcome", SpeechLanguage.FI_FI),
        FI_DESTINATION_IS("fi_destination_is", SpeechLanguage.FI_FI),
        FI_NEXT("fi_next", SpeechLanguage.FI_FI),
        FI_NEXT_TERMINUS("fi_next_terminus", SpeechLanguage.FI_FI),
        FI_TERMINUS("fi_terminus", SpeechLanguage.FI_FI),
        FI_APPROACHING("fi_approaching", SpeechLanguage.FI_FI),
        FI_APPROACHING_TERMINUS("fi_approaching_terminus", SpeechLanguage.FI_FI),
        FI_TRANSFER_LINE("fi_transfer_line", SpeechLanguage.FI_FI),
        FI_TRANSFER_OTHER("fi_transfer_other", SpeechLanguage.FI_FI),
        FI_TRANSFER_PREPARE_EXIT("fi_transfer_prepare_exit", SpeechLanguage.FI_FI),
        FI_PREPARE_EXIT("fi_prepare_exit", SpeechLanguage.FI_FI),
        FI_THANK_YOU("fi_thank_you", SpeechLanguage.FI_FI),
        FI_BELONGINGS("fi_belongings", SpeechLanguage.FI_FI),
        FI_MIND_STEP("fi_mind_step", SpeechLanguage.FI_FI),
        EN_WELCOME_ABOARD("en_welcome_aboard", SpeechLanguage.EN_US),
        EN_THIS_TRAIN_BOUND_FOR("en_this_train_bound_for", SpeechLanguage.EN_US),
        EN_BOUND_FOR("en_bound_for", SpeechLanguage.EN_US),
        EN_NEXT("en_next", SpeechLanguage.EN_US),
        EN_NEXT_IS("en_next_is", SpeechLanguage.EN_US),
        EN_TERMINAL_STATION("en_terminal_station", SpeechLanguage.EN_US),
        EN_APPROACHING("en_approaching", SpeechLanguage.EN_US),
        EN_CHANGE_HERE_FOR("en_change_here_for", SpeechLanguage.EN_US),
        EN_AND("en_and", SpeechLanguage.EN_US),
        EN_TRANSFER_STATION("en_transfer_station", SpeechLanguage.EN_US),
        EN_TRANSFER_HERE("en_transfer_here", SpeechLanguage.EN_US),
        EN_THANK_YOU("en_thank_you", SpeechLanguage.EN_US),
        EN_BELONGINGS("en_belongings", SpeechLanguage.EN_US),
        EN_MIND_GAP("en_mind_gap", SpeechLanguage.EN_US),
        EN_PREPARE_EXIT("en_prepare_exit", SpeechLanguage.EN_US),
        EN_DOOR_CLOSING("en_door_closing", SpeechLanguage.EN_US),
    }

    /** One piece of an announcement, spoken in turn (`CabSpeechSegment`). */
    sealed interface Segment {
        data class Phrase(val phrase: CabAnnouncerEngine.Phrase) : Segment

        /** A station's name: recorded where there is a recording, else [spokenText] read out. */
        data class StationName(val rawName: String, val spokenText: String, val language: SpeechLanguage) : Segment

        data class SpokenText(val text: String, val language: SpeechLanguage) : Segment

        data class Pause(val milliseconds: Int) : Segment
    }

    /** `CabSpeechTiming`: between a phrase and a name, between clauses, and before the next language. */
    const val PREFIX_TO_STATION_MS: Int = 50
    const val CLAUSE_PAUSE_MS: Int = 200
    const val LANGUAGE_SWITCH_MS: Int = 320

    private val PREFIX_PAUSE = Segment.Pause(PREFIX_TO_STATION_MS)
    private val CLAUSE_PAUSE = Segment.Pause(CLAUSE_PAUSE_MS)

    /** `CabSafetyAnnouncementKind`. */
    enum class SafetyKind(val rawValue: String) {
        DOOR_CLOSING("doorClosing"),
        MIND_STEP_OR_GAP("mindStepOrGap"),
    }

    /** What tells apart the recordings of two stations of one name (`CabStationAudioContext`). */
    data class StationAudioContext(
        val region: Region? = null,
        val systemId: String? = null,
        val stationCoordinates: Map<String, Coordinate> = emptyMap(),
    )

    /** When along a leg it is said (`CabAnnouncement.Phase`). */
    enum class Phase(val rawValue: String) {
        DEPARTURE("departure"),
        APPROACHING("approaching"),
    }

    /** Each is said once (`CabAnnouncement.Key`). */
    data class Key(val trainId: TrainID, val cycle: Long, val stopIndex: Int, val phase: Phase)

    /** An announcement ready to be spoken (`CabAnnouncement`). */
    data class Announcement(
        val key: Key,
        val text: String,
        /** BCP 47, of [text]. */
        val voiceLanguage: String,
        val stationName: String,
        val isTerminus: Boolean,
        val transferLines: List<String>,
        val segments: List<Segment> = emptyList(),
        val speechLanguages: List<SpeechLanguage> = emptyList(),
        val stationAudioContext: StationAudioContext = StationAudioContext(),
    )

    // endregion

    // region What the rules read

    /** How far a train is along its leg, in metres. */
    data class Progress(val coveredMetres: Double, val remainingMetres: Double)

    /** A line on sale: the system its data is under, its number there, and the names it is bought under (`RealBranchLine`). */
    data class CatalogLine(val dataSystem: String, val network: String, val names: Names)

    /** The real lines on sale, whose names `purchasedName(ofRealLine:)` looks up. */
    data class Catalog(
        /** The through services sold as a line of their own (`ShinkansenThroughRuns`, `KansaiShinkansenThroughRuns`): the purchase's name and the line's. */
        val throughRuns: List<Pair<String, Names>> = emptyList(),
        /** `RealBranchLine.urbanLines`, then `overseasLines`. */
        val lines: List<CatalogLine> = emptyList(),
        /** `RealBranchLine.names`: Taiwan Railway's lines by number. */
        val taiwanRailway: Map<String, Names> = emptyMap(),
    )

    /** What other Swift files answer about the world. */
    interface Queries {
        /** How a name is written for the voice to read it right (`CabAnnouncerPronunciation.spoken(_:for:)`). */
        fun spoken(name: String, language: Language): String

        /** `TrainType.title(in:)`. */
        fun title(type: TrainType): Names

        /** How far, in world units, [run] is [milliseconds] after it began; `null` when it has no curve (`runCurve(of:for:)`). */
        fun distance(run: ServiceDwellRun, performance: TrainPerformance, milliseconds: Long): Long?

        /** World units left on the train's path (`pathDistanceLeft(of:)`). */
        fun pathDistanceLeft(train: Train): Long?

        /** `trainSpeedKMH(of:)`. */
        fun speedKmh(train: TrainID): Double
    }

    /** What the rules read of a `GameWorld`. */
    data class World(
        val clock: GameClock,
        val stations: List<Station>,
        val lines: List<ServiceLineEngine.ServiceLine>,
        val queries: Queries,
        val transferGroups: List<TransferGroup> = emptyList(),
        val acquisitions: List<LineAcquisitionEngine.LineAcquisition> = emptyList(),
        val catalog: Catalog = Catalog(),
        val geoAnchor: GeoAnchor? = null,
        val frame: Frame? = null,
        val countries: Countries = Countries { "TW" },
    ) {
        internal fun station(id: StationID): Station? = stations.firstOrNull { it.id == id }

        internal fun line(id: ServiceLineEngine.LineID): ServiceLineEngine.ServiceLine? = lines.firstOrNull { it.id == id }

        internal fun assignedLine(train: TrainID): ServiceLineEngine.ServiceLine? =
            lines.firstOrNull { line -> (0 until line.serviceCount).any { train in line.trainsOfService(it) } }

        internal fun assignedPattern(train: TrainID): Int? = lines.firstNotNullOfOrNull { line ->
            line.patterns.indexOfFirst { train in it.trains }.takeIf { it >= 0 }
        }

        internal fun purchase(line: ServiceLineEngine.LineID): String? =
            acquisitions.firstOrNull { it.kind == LineAcquisitionEngine.Kind.RAILWAY && it.line == line.rawValue }?.realLine
    }

    // endregion

    // region When it is said

    const val DEPARTURE_START_METRES: Double = 35.0
    const val DEPARTURE_WINDOW_METRES: Double = 400.0
    const val APPROACH_METRES: Double = 550.0
    const val HIGH_SPEED_APPROACH_METRES: Double = 1_200.0

    /** Nearer the stop than this nothing new is begun. */
    const val MINIMUM_REMAINING_METRES: Double = 15.0

    fun voiceLanguage(language: Language): String = SpeechLanguage.of(language).bcp47

    data class Transfers(val lines: List<String>, val hasRealTransfer: Boolean)

    /**
     * The first two other passenger lines at [station] or a station linked with
     * it, named in [speechLanguage] or, with none, as the player sees them
     * (`transferInfo(at:excluding:in:for:)`).
     */
    fun transferInfo(
        world: World,
        station: StationID,
        excluding: ServiceLineEngine.LineID?,
        speechLanguage: SpeechLanguage? = null,
    ): Transfers {
        val group = world.transferGroups.firstOrNull { station.rawValue in it.stations }
        val complex = group?.stations?.mapTo(HashSet(), ::StationID) ?: hashSetOf(station)
        val seen = HashSet<String>()
        val names = ArrayList<String>()
        for (line in world.lines) {
            if (line.id == excluding || line.isFreight || line.stops.none { it in complex }) continue
            val name = SwiftText.trimmed(if (speechLanguage == null) line.name else localizedLineName(line, world, speechLanguage))
            if (name.isEmpty() || !seen.add(SwiftText.canonical(name))) continue
            names += name
            if (names.size >= 2) break
        }
        return Transfers(names, complex.any { (world.station(it)?.transferPoints ?: 0L) > 0L })
    }

    /** Whether [stopIndex] ends the trip [train] is on; a ring has no end (`isTerminus(stopIndex:of:in:)`). */
    fun isTerminus(stopIndex: Int, train: Train, world: World): Boolean {
        if (world.assignedLine(train.id)?.isRing == true) return false
        if (stopIndex !in train.timetable.indices || train.timetable.size < 2) return false
        return stopIndex == lastStopOfTrip(train, maxOf(0, stopIndex - 1))
    }

    /** The last stop of the trip leaving stop [index], or `null` (`Train.trip(leaving:)` of `DepartureBoard.swift`). */
    private fun lastStopOfTrip(train: Train, index: Int): Int? {
        val timetable = train.timetable
        if (timetable.size <= 1 || index !in timetable.indices) return null
        val from = minOf(index, timetable.size - 2)
        return (from + 1 until timetable.size).firstOrNull { timetable[it].reverses } ?: (timetable.size - 1)
    }

    /** What a followed train says now, or `null` (`evaluate(following:in:view:language:enabled:drivenProgress:compact:)`). */
    fun evaluate(
        train: Train?,
        world: World,
        view: FollowView?,
        language: Language,
        enabled: Boolean = true,
        drivenProgress: Progress? = null,
        compact: Boolean? = null,
    ): Announcement? {
        if (!enabled || train == null || view == null || !Mode.allows(view)) return null
        if (!Mode.allows(world.clock.speed, world.clock.isPaused) || train.isDeadheading) return null
        val line = world.assignedLine(train.id)
        if (line?.isFreight == true || train.type?.rawValue == "FREIGHT") return null
        val execution = train.execution as? ServiceDwellExecution.TravellingToStop ?: return null
        val stopIndex = execution.stop
        val target = train.timetable.getOrNull(stopIndex)?.station ?: return null
        val station = world.station(target) ?: return null
        if (station.isSignal || station.isDepot) return null
        val (progress, wholeLeg) = legProgress(train, world, drivenProgress) ?: return null

        val isCompact = compact ?: Mode.isCompact(world.clock.speed)
        val total = maxOf(wholeLeg, progress.coveredMetres + progress.remainingMetres)
        val phase = if (isCompact) {
            val speedFactor = maxOf(1.0, world.clock.speed.tenthsPerTick.toDouble() / GameSpeed.X1.tenthsPerTick.toDouble())
            val run = if (drivenProgress == null) train.times?.run else null
            if (run != null) {
                if (run.seconds.toDouble() / speedFactor < Mode.COMPACT_MINIMUM_REAL_SECONDS) return null
            } else if (total < Mode.COMPACT_MINIMUM_LEG_METRES) {
                return null
            }
            val departureStart = if (total > 0.0) minOf(DEPARTURE_START_METRES, total * 0.10) else DEPARTURE_START_METRES
            val remainingFloor = maxOf(MINIMUM_REMAINING_METRES, total * Mode.COMPACT_REMAINING_SHARE_FLOOR)
            if (progress.coveredMetres >= departureStart && progress.remainingMetres > remainingFloor) Phase.DEPARTURE else return null
        } else {
            phase(progress, wholeLeg, train.performance.isHighSpeed) ?: return null
        }

        val isTerminus = isTerminus(stopIndex, train, world)
        val destination = if (line?.isRing == true) null else destinationStation(train, stopIndex, world)
        val transfers = transferInfo(world, target, line?.id)
        val region = RailDiscoveryEngine.detect(world.geoAnchor, world.countries)
        val fullSpeechLanguages = SpeechLanguage.pair(region, language)
        val speechLanguages = if (isCompact) fullSpeechLanguages.take(1) else fullSpeechLanguages
        val coordinates = LinkedHashMap<String, Coordinate>()
        world.frame?.let { frame ->
            fun put(place: Station) {
                coordinates[place.name] = frame.coordinate(place.point.x.toDouble(), place.point.y.toDouble())
            }
            if (!isCompact && destination != null && !SwiftText.same(destination.name, station.name)) put(destination)
            put(station)
        }
        val text: String
        val plannedSegments: List<Segment>
        val announcedTransfers: List<String>
        if (isCompact) {
            text = compactScript(station.name, isTerminus, language, world.queries)
            plannedSegments = speechLanguages.firstOrNull()?.let { compactSegments(station.name, isTerminus, it, world.queries) }.orEmpty()
            announcedTransfers = emptyList()
        } else {
            // Decision 1698: each language has its own names of the lines.
            val services = HashMap<SpeechLanguage, String>()
            val transferLines = HashMap<SpeechLanguage, List<String>>()
            for (speech in speechLanguages) {
                val service = if (line == null) {
                    train.type?.let { world.queries.title(it)[displayLanguage(speech)] }
                } else {
                    serviceLabel(localizedLineName(line, world, speech), train, line, world, speech)
                }
                if (service != null) services[speech] = service
                transferLines[speech] = transferInfo(world, target, line?.id, speech).lines
            }
            val serviceName = if (line == null) {
                train.type?.let { world.queries.title(it)[language] }
            } else {
                serviceLabel(line.name, train, line, world, SpeechLanguage.of(language))
            }
            text = script(
                phase, serviceName, destination?.name, station.name, isTerminus, transfers.lines, transfers.hasRealTransfer, language, world.queries,
            )
            plannedSegments = segments(
                phase, services, destination?.name, station.name, isTerminus, transferLines, transfers.hasRealTransfer, speechLanguages, world.queries,
            )
            announcedTransfers = transfers.lines
        }
        return Announcement(
            key = Key(train.id, execution.cycle, stopIndex, phase),
            text = text,
            voiceLanguage = voiceLanguage(language),
            stationName = station.name,
            isTerminus = isTerminus,
            transferLines = announcedTransfers,
            segments = plannedSegments,
            speechLanguages = speechLanguages,
            stationAudioContext = StationAudioContext(
                region = region,
                systemId = line?.let { world.purchase(it.id) }?.split(':')?.firstOrNull { it.isNotEmpty() },
                stationCoordinates = coordinates,
            ),
        )
    }

    /** Which announcement is due so far along a leg of [wholeLeg] metres, or `null`. */
    private fun phase(progress: Progress, wholeLeg: Double, isHighSpeed: Boolean): Phase? {
        val approach = if (isHighSpeed) HIGH_SPEED_APPROACH_METRES else APPROACH_METRES
        val total = maxOf(wholeLeg, progress.coveredMetres + progress.remainingMetres)
        val isKnown = total > 0.0
        val effectiveApproach = if (isKnown) minOf(approach, total * 0.40) else approach
        val departureStart = if (isKnown) minOf(DEPARTURE_START_METRES, total * 0.10) else DEPARTURE_START_METRES
        val departureEnd = if (isKnown) {
            minOf(maxOf(DEPARTURE_WINDOW_METRES, total * 0.35), maxOf(0.0, total - effectiveApproach))
        } else {
            DEPARTURE_WINDOW_METRES
        }
        return when {
            progress.remainingMetres <= effectiveApproach && progress.remainingMetres >= MINIMUM_REMAINING_METRES -> Phase.APPROACHING
            progress.coveredMetres >= departureStart && progress.coveredMetres <= departureEnd &&
                progress.remainingMetres > effectiveApproach -> Phase.DEPARTURE
            else -> null
        }
    }

    /** How far along its leg the train is, and the leg's metres (`legProgress(of:in:drivenProgress:)`). */
    private fun legProgress(train: Train, world: World, driven: Progress?): Pair<Progress, Double>? {
        if (driven != null) {
            val covered = maxOf(0.0, driven.coveredMetres)
            val remaining = maxOf(0.0, driven.remainingMetres)
            return Progress(covered, remaining) to covered + remaining
        }
        val metre = WorldCoordinate.UNITS_PER_METRE.toDouble()
        val now = world.clock.now.seconds
        val run = train.times?.run
        if (run != null) {
            val elapsed = maxOf(0L, Math.subtractExact(now, run.start.seconds))
            // Asked even of a run that is over: without a curve the path is read below.
            val along = world.queries.distance(run, train.performance, Math.multiplyExact(minOf(elapsed, run.seconds), 1_000L))
            if (along != null) {
                val done = if (elapsed >= run.seconds) run.length else along
                return Progress(done / metre, maxOf(0L, run.length - done) / metre) to run.length / metre
            }
        }
        val left = world.queries.pathDistanceLeft(train) ?: return null
        val remaining = left / metre
        val elapsed = train.times?.departure?.let { maxOf(0L, Math.subtractExact(now, it.seconds)).toDouble() } ?: 0.0
        val covered = maxOf(0.0, elapsed * (world.queries.speedKmh(train.id) / 3.6))
        return Progress(covered, remaining) to covered + remaining
    }

    private fun destinationStation(train: Train, stopIndex: Int, world: World): Station? =
        lastStopOfTrip(train, maxOf(0, stopIndex - 1))?.let { world.station(train.timetable[it].station) }

    // endregion

    // region Names of lines

    /** The player's language whose names [speechLanguage] uses (`displayLanguage(for:)`). */
    fun displayLanguage(speechLanguage: SpeechLanguage): Language = when (speechLanguage) {
        SpeechLanguage.ZH_TW, SpeechLanguage.ZH_HK -> Language.TRADITIONAL_CHINESE
        SpeechLanguage.JA_JP -> Language.JAPANESE
        SpeechLanguage.EN_US, SpeechLanguage.FI_FI -> Language.ENGLISH
    }

    /** Lines spoken in Japanese otherwise than they are written (`spokenJapaneseRouteNames`, decisions 1750 and 1775). */
    val SPOKEN_JAPANESE_ROUTE_NAMES: Map<String, String> = mapOf("kyushushinkansen:KS2" to "九州新幹線")

    /** [line]'s name in [speechLanguage]: a bought line's own, unless the player renamed it (`localizedLineName(of:in:for:)`). */
    fun localizedLineName(line: ServiceLineEngine.ServiceLine, world: World, speechLanguage: SpeechLanguage): String {
        val realLine = world.purchase(line.id) ?: return line.name
        val names = purchasedName(world.catalog, realLine) ?: return line.name
        val shown = SwiftText.trimmed(line.name)
        if (Language.entries.none { SwiftText.same(names[it], shown) }) return line.name
        if (speechLanguage == SpeechLanguage.JA_JP) SPOKEN_JAPANESE_ROUTE_NAMES[realLine]?.let { return it }
        return names[displayLanguage(speechLanguage)]
    }

    /** The names the real line [id] is bought under, or `null` for one not on sale (`purchasedName(ofRealLine:)`). */
    fun purchasedName(catalog: Catalog, id: String): Names? {
        catalog.throughRuns.firstOrNull { it.first == id }?.let { return it.second }
        catalog.lines.firstOrNull { "${it.dataSystem}:${it.network}" == id }?.let { return it.names }
        // Swift's `split(separator: ":", maxSplits: 1)`, which passes over empty parts.
        val parts = id.trimStart(':').split(":", limit = 2)
        return if (parts.size == 2 && parts[0] == "tra" && parts[1].isNotEmpty()) catalog.taiwanRailway[parts[1]] else null
    }

    /** [name] with what a service that passes stops is called; Hong Kong says the line alone (`formatServiceLabel`, decision 1776). */
    private fun serviceLabel(
        name: String,
        train: Train,
        line: ServiceLineEngine.ServiceLine,
        world: World,
        speechLanguage: SpeechLanguage,
    ): String {
        val calls = world.assignedPattern(train.id)?.let(line.patterns::getOrNull)?.calls ?: return name
        if (calls.size < 2 || calls.size >= calls.last() - calls.first() + 1) return name
        val isNonStop = calls.size == 2
        return when (speechLanguage) {
            SpeechLanguage.ZH_TW -> if (isNonStop) "${name}直達車" else "${name}快速列車"
            SpeechLanguage.ZH_HK -> name
            SpeechLanguage.EN_US, SpeechLanguage.FI_FI -> if (isNonStop) "$name Non-stop" else "$name Express"
            SpeechLanguage.JA_JP -> if (isNonStop) "${name}直通" else "${name}快速"
        }
    }

    // endregion

    // region The text

    /** Decision 2393: concise next-stop text spoken in compact `10×` mode (`compactScript(stationName:isTerminus:in:)`). */
    fun compactScript(
        stationName: String,
        isTerminus: Boolean,
        language: Language,
        queries: Queries,
    ): String {
        val station = queries.spoken(SwiftText.trimmed(stationName), language)
        return when (language) {
            Language.TRADITIONAL_CHINESE -> if (isTerminus) "下一站是終點站，$station。" else "下一站，$station。"
            Language.ENGLISH -> if (isTerminus) "The next stop is $station, the terminal station." else "Next stop, $station."
            Language.JAPANESE -> if (isTerminus) "次は、終点、${station}です。" else "次は、${station}です。"
        }
    }

    /** Decision 2393: concise single-language PA segments for compact `10×` mode (`compactSegments(stationName:isTerminus:language:)`). */
    fun compactSegments(
        stationName: String,
        isTerminus: Boolean,
        language: SpeechLanguage,
        queries: Queries,
    ): List<Segment> {
        val rawStation = SwiftText.trimmed(stationName)
        if (rawStation.isEmpty()) return emptyList()
        val call = Call(null, null, rawStation, Phase.DEPARTURE, isTerminus, emptyList(), false, queries)
        return when (language) {
            SpeechLanguage.JA_JP -> listOf(
                Segment.Phrase(if (isTerminus) Phrase.JA_NEXT_TERMINUS else Phrase.JA_NEXT),
                PREFIX_PAUSE,
                call.named(rawStation, SpeechLanguage.JA_JP),
                PREFIX_PAUSE,
                Segment.Phrase(Phrase.JA_DESU),
            )
            SpeechLanguage.ZH_TW -> listOf(
                Segment.Phrase(if (isTerminus) Phrase.ZH_TW_NEXT_TERMINUS else Phrase.ZH_TW_NEXT),
                PREFIX_PAUSE,
                call.named(rawStation, SpeechLanguage.ZH_TW),
            )
            SpeechLanguage.ZH_HK -> listOf(
                Segment.Phrase(if (isTerminus) Phrase.ZH_HK_NEXT_TERMINUS else Phrase.ZH_HK_NEXT),
                PREFIX_PAUSE,
                call.named(rawStation, SpeechLanguage.ZH_HK),
            )
            SpeechLanguage.FI_FI -> listOf(
                Segment.Phrase(if (isTerminus) Phrase.FI_NEXT_TERMINUS else Phrase.FI_NEXT),
                PREFIX_PAUSE,
                call.named(rawStation, SpeechLanguage.FI_FI),
            )
            SpeechLanguage.EN_US -> if (isTerminus) {
                listOf(
                    Segment.Phrase(Phrase.EN_NEXT_IS),
                    PREFIX_PAUSE,
                    call.named(rawStation, SpeechLanguage.EN_US),
                    PREFIX_PAUSE,
                    Segment.Phrase(Phrase.EN_TERMINAL_STATION),
                )
            } else {
                listOf(
                    Segment.Phrase(Phrase.EN_NEXT),
                    PREFIX_PAUSE,
                    call.named(rawStation, SpeechLanguage.EN_US),
                )
            }
        }
    }

    /** The announcement as text (`script(phase:serviceName:destinationName:stationName:isTerminus:transferLines:hasRealTransfer:in:)`). */
    fun script(
        phase: Phase,
        serviceName: String?,
        destinationName: String?,
        stationName: String,
        isTerminus: Boolean,
        transferLines: List<String>,
        hasRealTransfer: Boolean,
        language: Language,
        queries: Queries,
    ): String {
        val rawStation = SwiftText.trimmed(stationName)
        val service = named(serviceName)
        val destination = named(destinationName)?.takeIf { !SwiftText.same(it, rawStation) }?.let { queries.spoken(it, language) }
        val station = queries.spoken(rawStation, language)
        return when (language) {
            Language.TRADITIONAL_CHINESE -> chineseScript(phase, service, destination, station, isTerminus, transferLines, hasRealTransfer)
            Language.ENGLISH -> englishScript(phase, service, destination, station, isTerminus, transferLines, hasRealTransfer)
            Language.JAPANESE -> japaneseScript(phase, service, destination, station, isTerminus, transferLines, hasRealTransfer)
        }
    }

    private fun named(name: String?): String? = name?.let(SwiftText::trimmed)?.takeIf { it.isNotEmpty() }

    private fun chineseScript(
        phase: Phase,
        service: String?,
        destination: String?,
        station: String,
        isTerminus: Boolean,
        transferLines: List<String>,
        hasRealTransfer: Boolean,
    ): String {
        val lines = transferLines.joinToString("、")
        if (phase == Phase.APPROACHING) {
            return when {
                isTerminus -> "即將抵達終點站，$station。感謝您的搭乘，下車時請記得隨身行李。"
                transferLines.isNotEmpty() -> "即將抵達，$station。轉乘${lines}的旅客，請準備下車。"
                hasRealTransfer -> "即將抵達，$station。轉乘其他路線的旅客，請準備下車。"
                else -> "即將抵達，$station。請準備下車。"
            }
        }
        val welcome = when {
            service != null && destination != null -> "各位旅客您好，歡迎搭乘$service，開往$destination。"
            service != null -> "各位旅客您好，歡迎搭乘$service。"
            destination != null -> "各位旅客您好，本列車開往$destination。"
            else -> ""
        }
        val next = if (isTerminus) "下一站是終點站，$station。" else "下一站，$station。"
        val change = when {
            transferLines.isNotEmpty() -> "可轉乘$lines。"
            hasRealTransfer -> "本站可轉乘其他路線。"
            else -> ""
        }
        return welcome + next + change
    }

    private fun englishScript(
        phase: Phase,
        service: String?,
        destination: String?,
        station: String,
        isTerminus: Boolean,
        transferLines: List<String>,
        hasRealTransfer: Boolean,
    ): String {
        val change = "Change here for ${transferLines.joinToString(" and ")}."
        if (phase == Phase.APPROACHING) {
            return when {
                isTerminus -> "Now approaching $station, the terminal station. Thank you for riding with us."
                transferLines.isNotEmpty() -> "Now approaching $station. $change"
                hasRealTransfer -> "Now approaching $station. Transfer is available here."
                else -> "Now approaching $station."
            }
        }
        val welcome = when {
            service != null && destination != null -> "Welcome aboard $service, bound for $destination."
            service != null -> "Welcome aboard $service."
            destination != null -> "This train is bound for $destination."
            else -> null
        }
        val next = if (isTerminus) "The next stop is $station, the terminal station." else "Next stop, $station."
        val transfer = when {
            transferLines.isNotEmpty() -> change
            hasRealTransfer -> "Transfer is available at this station."
            else -> null
        }
        return listOfNotNull(welcome, next, transfer).joinToString(" ")
    }

    private fun japaneseScript(
        phase: Phase,
        service: String?,
        destination: String?,
        station: String,
        isTerminus: Boolean,
        transferLines: List<String>,
        hasRealTransfer: Boolean,
    ): String {
        val change = when {
            transferLines.isNotEmpty() -> "${transferLines.joinToString("、")}はお乗り換えです。"
            hasRealTransfer -> "他路線はお乗り換えです。"
            else -> ""
        }
        if (phase == Phase.APPROACHING) {
            return if (isTerminus) {
                "まもなく、終点、${station}に到着します。ご乗車ありがとうございました。"
            } else {
                "まもなく、${station}に到着します。$change"
            }
        }
        val welcome = when {
            service != null && destination != null -> "ご乗車ありがとうございます。$service、${destination}行きです。"
            service != null -> "ご乗車ありがとうございます。${service}です。"
            destination != null -> "ご乗車ありがとうございます。${destination}行きです。"
            else -> ""
        }
        val next = if (isTerminus) "次は、終点、${station}です。" else "次は、${station}です。"
        return welcome + next + change
    }

    // endregion

    // region The segments

    /** The announcement in the languages [region] has, each naming the lines alike (`segments(…region:displayLanguage:)`). */
    fun segments(
        phase: Phase,
        serviceName: String?,
        destinationName: String?,
        stationName: String,
        isTerminus: Boolean,
        transferLines: List<String>,
        hasRealTransfer: Boolean,
        region: Region?,
        displayLanguage: Language,
        queries: Queries,
    ): List<Segment> = segments(
        phase, serviceName, destinationName, stationName, isTerminus, transferLines, hasRealTransfer,
        SpeechLanguage.pair(region, displayLanguage), queries,
    )

    /** The announcement in [languages], each naming the lines alike (`segments(…languages:)`). */
    fun segments(
        phase: Phase,
        serviceName: String?,
        destinationName: String?,
        stationName: String,
        isTerminus: Boolean,
        transferLines: List<String>,
        hasRealTransfer: Boolean,
        languages: List<SpeechLanguage>,
        queries: Queries,
    ): List<Segment> = segments(
        phase, if (serviceName == null) emptyMap() else languages.associateWith { serviceName }, destinationName, stationName, isTerminus,
        languages.associateWith { transferLines }, hasRealTransfer, languages, queries,
    )

    /** The announcement in [languages] in turn, a pause between them (`segments(…serviceNamesByLanguage:…)`, decision 1698). */
    fun segments(
        phase: Phase,
        serviceNames: Map<SpeechLanguage, String>,
        destinationName: String?,
        stationName: String,
        isTerminus: Boolean,
        transferLines: Map<SpeechLanguage, List<String>>,
        hasRealTransfer: Boolean,
        languages: List<SpeechLanguage>,
        queries: Queries,
    ): List<Segment> {
        val station = SwiftText.trimmed(stationName)
        if (station.isEmpty()) return emptyList()
        val destination = named(destinationName)?.takeIf { !SwiftText.same(it, station) }
        return inTurn(languages.distinct()) { language ->
            val call = Call(
                service = named(serviceNames[language]),
                destination = destination,
                station = station,
                phase = phase,
                isTerminus = isTerminus,
                transferLines = transferLines[language].orEmpty().map(SwiftText::trimmed).filter { it.isNotEmpty() },
                hasRealTransfer = hasRealTransfer,
                queries = queries,
            )
            when (language) {
                SpeechLanguage.JA_JP -> japaneseSegments(call)
                SpeechLanguage.ZH_TW -> taiwanMandarinSegments(call)
                SpeechLanguage.ZH_HK -> hongKongCantoneseSegments(call)
                SpeechLanguage.FI_FI -> finnishSegments(call)
                SpeechLanguage.EN_US -> englishSegments(call)
            }
        }
    }

    /** The door and platform-gap warnings (`safetySegments(kind:languages:)`); Finnish has none for the doors. */
    fun safetySegments(kind: SafetyKind, languages: List<SpeechLanguage>): List<Segment> = inTurn(languages.distinct()) { language ->
        val isDoor = kind == SafetyKind.DOOR_CLOSING
        val phrase = when (language) {
            SpeechLanguage.JA_JP -> if (isDoor) Phrase.JA_DOOR_CLOSING else Phrase.JA_MIND_STEP
            SpeechLanguage.ZH_TW -> if (isDoor) Phrase.ZH_TW_DOOR_CLOSING else Phrase.ZH_TW_MIND_GAP
            SpeechLanguage.ZH_HK -> if (isDoor) Phrase.ZH_HK_DOOR_CLOSING else Phrase.ZH_HK_MIND_GAP
            SpeechLanguage.EN_US -> if (isDoor) Phrase.EN_DOOR_CLOSING else Phrase.EN_MIND_GAP
            SpeechLanguage.FI_FI -> if (isDoor) null else Phrase.FI_MIND_STEP
        }
        listOfNotNull(phrase?.let(Segment::Phrase))
    }

    private fun inTurn(languages: List<SpeechLanguage>, block: (SpeechLanguage) -> List<Segment>): List<Segment> {
        val result = ArrayList<Segment>()
        for (language in languages) {
            val spoken = block(language)
            if (spoken.isEmpty()) continue
            if (result.isNotEmpty()) result += Segment.Pause(LANGUAGE_SWITCH_MS)
            result += spoken
        }
        return result
    }

    /** What one language's segments are made from, its names trimmed. */
    private data class Call(
        val service: String?,
        val destination: String?,
        val station: String,
        val phase: Phase,
        val isTerminus: Boolean,
        val transferLines: List<String>,
        val hasRealTransfer: Boolean,
        val queries: Queries,
    ) {
        /** A station's name as [language] reads it (`stationSegment`, `CabSpeechLanguage.spokenName(_:)`). */
        fun named(name: String, language: SpeechLanguage): Segment {
            val spoken = when (language) {
                SpeechLanguage.ZH_TW -> queries.spoken(name, Language.TRADITIONAL_CHINESE)
                SpeechLanguage.JA_JP -> queries.spoken(name, Language.JAPANESE)
                SpeechLanguage.EN_US -> queries.spoken(name, Language.ENGLISH)
                SpeechLanguage.ZH_HK -> SwiftText.replace(name, '茘', '荔')
                SpeechLanguage.FI_FI -> name
            }
            return Segment.StationName(name, spoken, language)
        }
    }

    private fun japaneseSegments(call: Call): List<Segment> {
        val (service, destination) = call
        val out = ArrayList<Segment>()

        fun appendJapaneseTransfers() {
            if (call.transferLines.isNotEmpty()) {
                out += CLAUSE_PAUSE
                for ((index, line) in call.transferLines.withIndex()) {
                    if (index > 0) {
                        out += Segment.Phrase(Phrase.JA_PAUSE)
                    }
                    out += Segment.SpokenText(line, SpeechLanguage.JA_JP)
                }
                out += PREFIX_PAUSE
                out += Segment.Phrase(Phrase.JA_TRANSFER)
            } else if (call.hasRealTransfer) {
                out += CLAUSE_PAUSE
                out += Segment.Phrase(Phrase.JA_TRANSFER_OTHER)
            }
        }

        when (call.phase) {
            Phase.DEPARTURE -> {
                if (service != null && destination != null) {
                    out += Segment.Phrase(Phrase.JA_WELCOME)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.JA_BOUND_PREFIX)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(service, SpeechLanguage.JA_JP)
                    out += Segment.Phrase(Phrase.JA_PAUSE)
                    out += call.named(destination, SpeechLanguage.JA_JP)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.JA_BOUND_SUFFIX)
                } else if (service != null) {
                    out += Segment.Phrase(Phrase.JA_WELCOME)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.JA_BOUND_PREFIX)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(service, SpeechLanguage.JA_JP)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.JA_DESU)
                } else if (destination != null) {
                    out += Segment.Phrase(Phrase.JA_WELCOME)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.JA_BOUND_PREFIX)
                    out += PREFIX_PAUSE
                    out += call.named(destination, SpeechLanguage.JA_JP)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.JA_BOUND_SUFFIX)
                }

                if (out.isNotEmpty()) {
                    out += CLAUSE_PAUSE
                }
                out += Segment.Phrase(if (call.isTerminus) Phrase.JA_NEXT_TERMINUS else Phrase.JA_NEXT)
                out += PREFIX_PAUSE
                out += call.named(call.station, SpeechLanguage.JA_JP)
                out += PREFIX_PAUSE
                out += Segment.Phrase(Phrase.JA_DESU)
                appendJapaneseTransfers()
            }

            Phase.APPROACHING -> {
                out += Segment.Phrase(if (call.isTerminus) Phrase.JA_APPROACHING_TERMINUS else Phrase.JA_APPROACHING)
                out += PREFIX_PAUSE
                out += call.named(call.station, SpeechLanguage.JA_JP)
                out += PREFIX_PAUSE
                out += Segment.Phrase(Phrase.JA_ARRIVING_AT)
                if (call.isTerminus) {
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.JA_BELONGINGS)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.JA_THANK_YOU)
                } else {
                    appendJapaneseTransfers()
                }
            }
        }
        return out
    }

    private fun taiwanMandarinSegments(call: Call): List<Segment> {
        val (service, destination) = call
        val out = ArrayList<Segment>()

        when (call.phase) {
            Phase.DEPARTURE -> {
                if (service != null && destination != null) {
                    out += Segment.Phrase(Phrase.ZH_TW_GREETING)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.ZH_TW_WELCOME_ABOARD)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(service, SpeechLanguage.ZH_TW)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.ZH_TW_BOUND_FOR)
                    out += PREFIX_PAUSE
                    out += call.named(destination, SpeechLanguage.ZH_TW)
                } else if (service != null) {
                    out += Segment.Phrase(Phrase.ZH_TW_GREETING)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.ZH_TW_WELCOME_ABOARD)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(service, SpeechLanguage.ZH_TW)
                } else if (destination != null) {
                    out += Segment.Phrase(Phrase.ZH_TW_GREETING)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.ZH_TW_TRAIN_BOUND_FOR)
                    out += PREFIX_PAUSE
                    out += call.named(destination, SpeechLanguage.ZH_TW)
                }

                if (out.isNotEmpty()) {
                    out += CLAUSE_PAUSE
                }
                out += Segment.Phrase(if (call.isTerminus) Phrase.ZH_TW_NEXT_TERMINUS else Phrase.ZH_TW_NEXT)
                out += PREFIX_PAUSE
                out += call.named(call.station, SpeechLanguage.ZH_TW)

                if (call.transferLines.isNotEmpty()) {
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.ZH_TW_TRANSFER_CAN)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(call.transferLines.joinToString("、"), SpeechLanguage.ZH_TW)
                } else if (call.hasRealTransfer) {
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.ZH_TW_TRANSFER_OTHER)
                }
            }

            Phase.APPROACHING -> {
                out += Segment.Phrase(if (call.isTerminus) Phrase.ZH_TW_APPROACHING_TERMINUS else Phrase.ZH_TW_APPROACHING)
                out += PREFIX_PAUSE
                out += call.named(call.station, SpeechLanguage.ZH_TW)
                out += CLAUSE_PAUSE
                if (call.isTerminus) {
                    out += Segment.Phrase(Phrase.ZH_TW_TERMINUS_THANKS)
                } else if (call.transferLines.isNotEmpty()) {
                    out += Segment.Phrase(Phrase.ZH_TW_TRANSFER_PREFIX)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(call.transferLines.joinToString("、"), SpeechLanguage.ZH_TW)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.ZH_TW_TRANSFER_PREPARE_EXIT)
                } else if (call.hasRealTransfer) {
                    out += Segment.Phrase(Phrase.ZH_TW_TRANSFER_OTHER_PREPARE_EXIT)
                } else {
                    out += Segment.Phrase(Phrase.ZH_TW_PREPARE_EXIT)
                }
            }
        }
        return out
    }

    private fun hongKongCantoneseSegments(call: Call): List<Segment> {
        val (service, destination) = call
        val out = ArrayList<Segment>()

        when (call.phase) {
            Phase.DEPARTURE -> {
                if (service != null && destination != null) {
                    out += Segment.Phrase(Phrase.ZH_HK_GREETING)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.ZH_HK_WELCOME_ABOARD)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(service, SpeechLanguage.ZH_HK)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.ZH_HK_BOUND_FOR)
                    out += PREFIX_PAUSE
                    out += call.named(destination, SpeechLanguage.ZH_HK)
                } else if (service != null) {
                    out += Segment.Phrase(Phrase.ZH_HK_GREETING)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.ZH_HK_WELCOME_ABOARD)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(service, SpeechLanguage.ZH_HK)
                } else if (destination != null) {
                    out += Segment.Phrase(Phrase.ZH_HK_GREETING)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.ZH_HK_TRAIN_BOUND_FOR)
                    out += PREFIX_PAUSE
                    out += call.named(destination, SpeechLanguage.ZH_HK)
                }

                if (out.isNotEmpty()) {
                    out += CLAUSE_PAUSE
                }
                out += Segment.Phrase(if (call.isTerminus) Phrase.ZH_HK_NEXT_TERMINUS else Phrase.ZH_HK_NEXT)
                out += PREFIX_PAUSE
                out += call.named(call.station, SpeechLanguage.ZH_HK)

                if (call.transferLines.isNotEmpty()) {
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.ZH_HK_TRANSFER_CAN)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(call.transferLines.joinToString("、"), SpeechLanguage.ZH_HK)
                } else if (call.hasRealTransfer) {
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.ZH_HK_TRANSFER_OTHER)
                }
            }

            Phase.APPROACHING -> {
                out += Segment.Phrase(if (call.isTerminus) Phrase.ZH_HK_APPROACHING_TERMINUS else Phrase.ZH_HK_APPROACHING)
                out += PREFIX_PAUSE
                out += call.named(call.station, SpeechLanguage.ZH_HK)
                out += CLAUSE_PAUSE
                if (call.isTerminus) {
                    out += Segment.Phrase(Phrase.ZH_HK_TERMINUS_THANKS)
                } else if (call.transferLines.isNotEmpty()) {
                    out += Segment.Phrase(Phrase.ZH_HK_TRANSFER_PREFIX)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(call.transferLines.joinToString("、"), SpeechLanguage.ZH_HK)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.ZH_HK_TRANSFER_PREPARE_EXIT)
                } else if (call.hasRealTransfer) {
                    out += Segment.Phrase(Phrase.ZH_HK_TRANSFER_OTHER_PREPARE_EXIT)
                } else {
                    out += Segment.Phrase(Phrase.ZH_HK_PREPARE_EXIT)
                }
            }
        }
        return out
    }

    private fun finnishSegments(call: Call): List<Segment> {
        val (service, destination) = call
        val out = ArrayList<Segment>()

        when (call.phase) {
            Phase.DEPARTURE -> {
                if (service != null || destination != null) {
                    out += Segment.Phrase(Phrase.FI_WELCOME)
                    if (destination != null) {
                        out += CLAUSE_PAUSE
                        out += Segment.Phrase(Phrase.FI_DESTINATION_IS)
                        out += PREFIX_PAUSE
                        out += call.named(destination, SpeechLanguage.FI_FI)
                    }
                }

                if (out.isNotEmpty()) {
                    out += CLAUSE_PAUSE
                }
                out += Segment.Phrase(if (call.isTerminus) Phrase.FI_NEXT_TERMINUS else Phrase.FI_NEXT)
                out += PREFIX_PAUSE
                out += call.named(call.station, SpeechLanguage.FI_FI)

                if (call.transferLines.isNotEmpty()) {
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.FI_TRANSFER_LINE)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(call.transferLines.joinToString(", "), SpeechLanguage.FI_FI)
                } else if (call.hasRealTransfer) {
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.FI_TRANSFER_OTHER)
                }
            }

            Phase.APPROACHING -> {
                out += Segment.Phrase(if (call.isTerminus) Phrase.FI_APPROACHING_TERMINUS else Phrase.FI_APPROACHING)
                out += PREFIX_PAUSE
                out += call.named(call.station, SpeechLanguage.FI_FI)
                out += CLAUSE_PAUSE
                if (call.isTerminus) {
                    out += Segment.Phrase(Phrase.FI_BELONGINGS)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.FI_THANK_YOU)
                } else if (call.transferLines.isNotEmpty()) {
                    out += Segment.Phrase(Phrase.FI_TRANSFER_LINE)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(call.transferLines.joinToString(", "), SpeechLanguage.FI_FI)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.FI_TRANSFER_PREPARE_EXIT)
                } else if (call.hasRealTransfer) {
                    out += Segment.Phrase(Phrase.FI_TRANSFER_PREPARE_EXIT)
                } else {
                    out += Segment.Phrase(Phrase.FI_PREPARE_EXIT)
                }
            }
        }
        return out
    }

    private fun englishSegments(call: Call): List<Segment> {
        val (service, destination) = call
        val out = ArrayList<Segment>()

        fun appendEnglishTransferLines() {
            out += Segment.Phrase(Phrase.EN_CHANGE_HERE_FOR)
            out += PREFIX_PAUSE
            for ((index, line) in call.transferLines.withIndex()) {
                if (index > 0) {
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.EN_AND)
                    out += PREFIX_PAUSE
                }
                out += Segment.SpokenText(line, SpeechLanguage.EN_US)
            }
        }

        when (call.phase) {
            Phase.DEPARTURE -> {
                if (service != null && destination != null) {
                    out += Segment.Phrase(Phrase.EN_WELCOME_ABOARD)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(service, SpeechLanguage.EN_US)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.EN_BOUND_FOR)
                    out += PREFIX_PAUSE
                    out += call.named(destination, SpeechLanguage.EN_US)
                } else if (service != null) {
                    out += Segment.Phrase(Phrase.EN_WELCOME_ABOARD)
                    out += PREFIX_PAUSE
                    out += Segment.SpokenText(service, SpeechLanguage.EN_US)
                } else if (destination != null) {
                    out += Segment.Phrase(Phrase.EN_THIS_TRAIN_BOUND_FOR)
                    out += PREFIX_PAUSE
                    out += call.named(destination, SpeechLanguage.EN_US)
                }

                if (out.isNotEmpty()) {
                    out += CLAUSE_PAUSE
                }
                if (call.isTerminus) {
                    out += Segment.Phrase(Phrase.EN_NEXT_IS)
                    out += PREFIX_PAUSE
                    out += call.named(call.station, SpeechLanguage.EN_US)
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.EN_TERMINAL_STATION)
                } else {
                    out += Segment.Phrase(Phrase.EN_NEXT)
                    out += PREFIX_PAUSE
                    out += call.named(call.station, SpeechLanguage.EN_US)
                }

                if (call.transferLines.isNotEmpty()) {
                    out += CLAUSE_PAUSE
                    appendEnglishTransferLines()
                } else if (call.hasRealTransfer) {
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.EN_TRANSFER_STATION)
                }
            }

            Phase.APPROACHING -> {
                out += Segment.Phrase(Phrase.EN_APPROACHING)
                out += PREFIX_PAUSE
                out += call.named(call.station, SpeechLanguage.EN_US)
                if (call.isTerminus) {
                    out += PREFIX_PAUSE
                    out += Segment.Phrase(Phrase.EN_TERMINAL_STATION)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.EN_THANK_YOU)
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.EN_BELONGINGS)
                } else if (call.transferLines.isNotEmpty()) {
                    out += CLAUSE_PAUSE
                    appendEnglishTransferLines()
                } else if (call.hasRealTransfer) {
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.EN_TRANSFER_HERE)
                } else {
                    out += CLAUSE_PAUSE
                    out += Segment.Phrase(Phrase.EN_PREPARE_EXIT)
                }
            }
        }
        return out
    }

    // endregion

    // region Once each

    /** Says each announcement of a train's run once (`CabAnnouncerPlanner`). */
    class Planner {
        private val announced = HashSet<Key>()
        private var activeTrain: TrainID? = null

        /**
         * When the run under way leaves its first stop: every run of a real
         * line starts at stop 0 of cycle 0 again (decision 2412).
         */
        private var activeRunStart: GameTime? = null

        fun reset() {
            announced.clear()
            activeTrain = null
            activeRunStart = null
        }

        /** What [evaluate] says, unless it was said already. */
        fun nextAnnouncement(
            train: Train?,
            world: World,
            view: FollowView?,
            language: Language,
            enabled: Boolean = true,
            drivenProgress: Progress? = null,
            compact: Boolean? = null,
        ): Announcement? {
            val runStart = train?.timetable?.firstOrNull()?.departure
            if (train?.id != activeTrain || runStart != activeRunStart) {
                activeTrain = train?.id
                activeRunStart = runStart
                announced.clear()
            }
            val announcement = evaluate(train, world, view, language, enabled, drivenProgress, compact) ?: return null
            if (!announced.add(announcement.key)) return null
            if (announced.size > MOST_KEPT) {
                announced.clear()
                announced += announcement.key
            }
            return announcement
        }

        private companion object {
            const val MOST_KEPT = 32
        }
    }

    // endregion
}
