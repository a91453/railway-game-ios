package io.github.a91453.railwaygame

import java.util.EnumMap

/**
 * Decision 2478: pure Kotlin SFX cue catalog, debounce/concurrency planner,
 * and game-event mappers (zero `android.*` / `androidx.*` imports) so every
 * routing rule is deterministic and verified directly on the JVM.
 */

/** Asset folder inside APK assets where `gameSfx` packs the short WAV cues. */
const val SFX_ASSET_DIR = "audio/sfx"

/** Default player volume for interface, station and cab sound effects (decision 2478). */
const val DEFAULT_SFX_VOLUME = 0.8f

/**
 * Debounce spacing buckets aligned with iOS `GameAudio.spacingKey(of:)`:
 * cues in the same bucket share a minimum interval so rapid triggers never stack harshly.
 */
enum class SfxSpacingGroup {
    AIR_BRAKE,
    BRAKE_RELEASE,
    BUILD_DONE,
    ARRIVAL_CHIME,
    ARRIVAL_MOTIF,
    COINS,
    DOOR_LOCK,
    GOAL_MET,
    HORN,
    LINE_ACQUIRED,
    LINE_OPENED,
    NEW_TRAIN,
    NOTCH_CLICK,
    PASSING_WIND,
    RAIL_JOINT,
    REFUSED,
    TICKET_ISSUED,
    WARNING,
    WHOOSH,
    WORKS_DEMOLISH,
    WORKS_DISMANTLE,
    WORKS_HEAVY_PLACE,
}

/** Per-category voice polyphony cap so busy scenes stay clear and undistorted. */
enum class SfxConcurrencyGroup(val maxConcurrent: Int) {
    CHIME(maxConcurrent = 1),
    HORN(maxConcurrent = 1),
    FANFARE(maxConcurrent = 2),
    BUILD_ACTION(maxConcurrent = 3),
    CAB_CONTROL(maxConcurrent = 3),
    ALERT(maxConcurrent = 2),
    UI_FEEDBACK(maxConcurrent = 3),
    RAIL_EVENT(maxConcurrent = 2),
}

/**
 * Every bundled short WAV cue packaged by Gradle `gameSfx` from
 * `RailwayGameApp/Resources/Audio/`. Base volumes and debounce intervals align
 * with iOS `GameAudio.swift` (`baseVolume(of:)` and `spacing(of:)`).
 */
enum class GameSfxCue(
    val fileName: String,
    val baseVolume: Float,
    val minSpacingMillis: Long,
    val spacingGroup: SfxSpacingGroup,
    val concurrencyGroup: SfxConcurrencyGroup,
    val estimatedDurationMillis: Long,
    val priority: Int = 1,
) {
    AIR_BRAKE(
        fileName = "air-brake.wav",
        baseVolume = 0.42f,
        minSpacingMillis = 200L,
        spacingGroup = SfxSpacingGroup.AIR_BRAKE,
        concurrencyGroup = SfxConcurrencyGroup.CAB_CONTROL,
        estimatedDurationMillis = 1_200L,
    ),
    BRAKE_RELEASE(
        fileName = "brake-release.wav",
        baseVolume = 0.40f,
        minSpacingMillis = 200L,
        spacingGroup = SfxSpacingGroup.BRAKE_RELEASE,
        concurrencyGroup = SfxConcurrencyGroup.CAB_CONTROL,
        estimatedDurationMillis = 650L,
    ),
    BUILD_DONE(
        fileName = "build-done.wav",
        baseVolume = 0.60f,
        minSpacingMillis = 150L,
        spacingGroup = SfxSpacingGroup.BUILD_DONE,
        concurrencyGroup = SfxConcurrencyGroup.BUILD_ACTION,
        estimatedDurationMillis = 800L,
    ),
    CHIME_LOCAL_MOTIF(
        fileName = "chime-local-motif.wav",
        baseVolume = 0.55f,
        minSpacingMillis = 1_500L,
        spacingGroup = SfxSpacingGroup.ARRIVAL_MOTIF,
        concurrencyGroup = SfxConcurrencyGroup.CHIME,
        estimatedDurationMillis = 800L,
        priority = 2,
    ),
    CHIME_METRO_MOTIF(
        fileName = "chime-metro-motif.wav",
        baseVolume = 0.55f,
        minSpacingMillis = 1_500L,
        spacingGroup = SfxSpacingGroup.ARRIVAL_MOTIF,
        concurrencyGroup = SfxConcurrencyGroup.CHIME,
        estimatedDurationMillis = 800L,
        priority = 2,
    ),
    CHIME_METRO(
        fileName = "chime-metro.wav",
        baseVolume = 0.55f,
        minSpacingMillis = 500L,
        spacingGroup = SfxSpacingGroup.ARRIVAL_CHIME,
        concurrencyGroup = SfxConcurrencyGroup.CHIME,
        estimatedDurationMillis = 1_800L,
        priority = 2,
    ),
    CHIME_TOURIST_MOTIF(
        fileName = "chime-tourist-motif.wav",
        baseVolume = 0.55f,
        minSpacingMillis = 1_500L,
        spacingGroup = SfxSpacingGroup.ARRIVAL_MOTIF,
        concurrencyGroup = SfxConcurrencyGroup.CHIME,
        estimatedDurationMillis = 800L,
        priority = 2,
    ),
    CHIME_TOURIST(
        fileName = "chime-tourist.wav",
        baseVolume = 0.55f,
        minSpacingMillis = 500L,
        spacingGroup = SfxSpacingGroup.ARRIVAL_CHIME,
        concurrencyGroup = SfxConcurrencyGroup.CHIME,
        estimatedDurationMillis = 2_400L,
        priority = 2,
    ),
    COINS(
        fileName = "coins.wav",
        baseVolume = 0.35f,
        minSpacingMillis = 300L,
        spacingGroup = SfxSpacingGroup.COINS,
        concurrencyGroup = SfxConcurrencyGroup.UI_FEEDBACK,
        estimatedDurationMillis = 900L,
    ),
    DOOR_LOCK(
        fileName = "door-lock.wav",
        baseVolume = 0.48f,
        minSpacingMillis = 300L,
        spacingGroup = SfxSpacingGroup.DOOR_LOCK,
        concurrencyGroup = SfxConcurrencyGroup.CAB_CONTROL,
        estimatedDurationMillis = 200L,
    ),
    GOAL_MET(
        fileName = "goal-met.wav",
        baseVolume = 0.45f,
        minSpacingMillis = 2_000L,
        spacingGroup = SfxSpacingGroup.GOAL_MET,
        concurrencyGroup = SfxConcurrencyGroup.FANFARE,
        estimatedDurationMillis = 1_200L,
        priority = 3,
    ),
    HORN_DIESEL(
        fileName = "horn-diesel.wav",
        baseVolume = 0.45f,
        minSpacingMillis = 450L,
        spacingGroup = SfxSpacingGroup.HORN,
        concurrencyGroup = SfxConcurrencyGroup.HORN,
        estimatedDurationMillis = 1_570L,
        priority = 2,
    ),
    HORN_ELECTRIC(
        fileName = "horn-electric.wav",
        baseVolume = 0.45f,
        minSpacingMillis = 450L,
        spacingGroup = SfxSpacingGroup.HORN,
        concurrencyGroup = SfxConcurrencyGroup.HORN,
        estimatedDurationMillis = 1_070L,
        priority = 2,
    ),
    HORN_HIGH_SPEED(
        fileName = "horn-highSpeed.wav",
        baseVolume = 0.45f,
        minSpacingMillis = 450L,
        spacingGroup = SfxSpacingGroup.HORN,
        concurrencyGroup = SfxConcurrencyGroup.HORN,
        estimatedDurationMillis = 735L,
        priority = 2,
    ),
    HORN_METRO(
        fileName = "horn-metro.wav",
        baseVolume = 0.45f,
        minSpacingMillis = 450L,
        spacingGroup = SfxSpacingGroup.HORN,
        concurrencyGroup = SfxConcurrencyGroup.HORN,
        estimatedDurationMillis = 370L,
        priority = 2,
    ),
    HORN_STEAM(
        fileName = "horn-steam.wav",
        baseVolume = 0.45f,
        minSpacingMillis = 450L,
        spacingGroup = SfxSpacingGroup.HORN,
        concurrencyGroup = SfxConcurrencyGroup.HORN,
        estimatedDurationMillis = 1_860L,
        priority = 2,
    ),
    LINE_ACQUIRED(
        fileName = "line-acquired.wav",
        baseVolume = 0.55f,
        minSpacingMillis = 2_000L,
        spacingGroup = SfxSpacingGroup.LINE_ACQUIRED,
        concurrencyGroup = SfxConcurrencyGroup.FANFARE,
        estimatedDurationMillis = 1_500L,
        priority = 3,
    ),
    LINE_OPENED(
        fileName = "line-opened.wav",
        baseVolume = 0.75f,
        minSpacingMillis = 3_000L,
        spacingGroup = SfxSpacingGroup.LINE_OPENED,
        concurrencyGroup = SfxConcurrencyGroup.FANFARE,
        estimatedDurationMillis = 3_000L,
        priority = 3,
    ),
    NEW_TRAIN(
        fileName = "new-train.wav",
        baseVolume = 0.55f,
        minSpacingMillis = 1_000L,
        spacingGroup = SfxSpacingGroup.NEW_TRAIN,
        concurrencyGroup = SfxConcurrencyGroup.FANFARE,
        estimatedDurationMillis = 2_400L,
        priority = 2,
    ),
    NOTCH_CLICK(
        fileName = "notch-click.wav",
        baseVolume = 0.35f,
        minSpacingMillis = 50L,
        spacingGroup = SfxSpacingGroup.NOTCH_CLICK,
        concurrencyGroup = SfxConcurrencyGroup.CAB_CONTROL,
        estimatedDurationMillis = 90L,
    ),
    PASSING_WIND(
        fileName = "passing-wind.wav",
        baseVolume = 0.58f,
        minSpacingMillis = 1_000L,
        spacingGroup = SfxSpacingGroup.PASSING_WIND,
        concurrencyGroup = SfxConcurrencyGroup.RAIL_EVENT,
        estimatedDurationMillis = 900L,
    ),
    RAIL_JOINT(
        fileName = "rail-joint.wav",
        baseVolume = 0.70f,
        minSpacingMillis = 100L,
        spacingGroup = SfxSpacingGroup.RAIL_JOINT,
        concurrencyGroup = SfxConcurrencyGroup.BUILD_ACTION,
        estimatedDurationMillis = 350L,
    ),
    REFUSED(
        fileName = "refused.wav",
        baseVolume = 0.50f,
        minSpacingMillis = 600L,
        spacingGroup = SfxSpacingGroup.REFUSED,
        concurrencyGroup = SfxConcurrencyGroup.ALERT,
        estimatedDurationMillis = 550L,
        priority = 2,
    ),
    STATION_CHIME(
        fileName = "station-chime.wav",
        baseVolume = 0.55f,
        minSpacingMillis = 500L,
        spacingGroup = SfxSpacingGroup.ARRIVAL_CHIME,
        concurrencyGroup = SfxConcurrencyGroup.CHIME,
        estimatedDurationMillis = 2_200L,
        priority = 2,
    ),
    TICKET_ISSUED(
        fileName = "ticket-issued.wav",
        baseVolume = 0.50f,
        minSpacingMillis = 700L,
        spacingGroup = SfxSpacingGroup.TICKET_ISSUED,
        concurrencyGroup = SfxConcurrencyGroup.UI_FEEDBACK,
        estimatedDurationMillis = 700L,
    ),
    WARNING(
        fileName = "warning.wav",
        baseVolume = 0.45f,
        minSpacingMillis = 2_000L,
        spacingGroup = SfxSpacingGroup.WARNING,
        concurrencyGroup = SfxConcurrencyGroup.ALERT,
        estimatedDurationMillis = 900L,
        priority = 2,
    ),
    WHOOSH(
        fileName = "whoosh.wav",
        baseVolume = 0.30f,
        minSpacingMillis = 250L,
        spacingGroup = SfxSpacingGroup.WHOOSH,
        concurrencyGroup = SfxConcurrencyGroup.UI_FEEDBACK,
        estimatedDurationMillis = 1_000L,
    ),
    WORKS_DEMOLISH(
        fileName = "works-demolish.wav",
        baseVolume = 0.52f,
        minSpacingMillis = 250L,
        spacingGroup = SfxSpacingGroup.WORKS_DEMOLISH,
        concurrencyGroup = SfxConcurrencyGroup.BUILD_ACTION,
        estimatedDurationMillis = 1_890L,
    ),
    WORKS_DISMANTLE(
        fileName = "works-dismantle.wav",
        baseVolume = 0.50f,
        minSpacingMillis = 120L,
        spacingGroup = SfxSpacingGroup.WORKS_DISMANTLE,
        concurrencyGroup = SfxConcurrencyGroup.BUILD_ACTION,
        estimatedDurationMillis = 440L,
    ),
    WORKS_HEAVY_PLACE(
        fileName = "works-heavy-place.wav",
        baseVolume = 0.58f,
        minSpacingMillis = 180L,
        spacingGroup = SfxSpacingGroup.WORKS_HEAVY_PLACE,
        concurrencyGroup = SfxConcurrencyGroup.BUILD_ACTION,
        estimatedDurationMillis = 480L,
    ),
    ;

    val assetPath: String get() = "$SFX_ASSET_DIR/$fileName"

    /** Whether a conventional railway driver blows this horn automatically approaching stops (iOS `TrainHorn.blowsByItself`). */
    val blowsByItself: Boolean
        get() = this == HORN_ELECTRIC || this == HORN_DIESEL || this == HORN_STEAM
}

/** Plays short bundled game sound effects (decision 2478). No call waits, and none throws. */
interface SfxOutput {
    fun play(cue: GameSfxCue, gain: Float)
    fun stopAll()
    fun release()
}

/**
 * Pure Kotlin debounce, concurrency cap and gain planner for [GameSfxCue].
 * All clock reads go through [clockMillis] so unit tests control time deterministically.
 */
class SfxCueRouter(
    private val clockMillis: () -> Long = { System.nanoTime() / 1_000_000L },
    private val maxGlobalConcurrent: Int = MAX_GLOBAL_CONCURRENT,
) {
    /** Approved playback instruction with a finite gain strictly within `(0f, 1f]`. */
    data class PlayPlan(val cue: GameSfxCue, val gain: Float)

    private data class ActiveStream(val group: SfxConcurrencyGroup, val endsAtMillis: Long)

    private val lastPlayedAt = EnumMap<SfxSpacingGroup, Long>(SfxSpacingGroup::class.java)
    private val activeStreams = ArrayDeque<ActiveStream>()

    /**
     * Evaluates whether [cue] should play now and at what mixed gain.
     * Returns `null` when muted, out of foreground, invalid/zero volume, debounced,
     * or over per-group/global concurrency limits.
     */
    fun plan(
        cue: GameSfxCue,
        sfxOn: Boolean,
        sfxVolume: Float,
        inFront: Boolean,
        focusMultiplier: Float = 1f,
        extraGain: Float = 1f,
    ): PlayPlan? {
        if (!inFront || !sfxOn) return null
        val userVol = clampGain(sfxVolume)
        val focusVol = clampGain(focusMultiplier)
        val cueExtra = clampGain(extraGain)
        val effectiveGain = clampGain(cue.baseVolume * userVol * focusVol * cueExtra)
        if (effectiveGain <= 0f) return null

        val now = clockMillis()
        val last = lastPlayedAt[cue.spacingGroup]
        if (last != null) {
            val elapsed = now - last
            if (elapsed in 0L until cue.minSpacingMillis) return null
        }

        pruneExpired(now)
        if (activeStreams.size >= maxGlobalConcurrent) return null
        val groupActive = activeStreams.count { it.group == cue.concurrencyGroup }
        if (groupActive >= cue.concurrencyGroup.maxConcurrent) return null

        lastPlayedAt[cue.spacingGroup] = now
        activeStreams.addLast(ActiveStream(cue.concurrencyGroup, now + cue.estimatedDurationMillis))
        return PlayPlan(cue = cue, gain = effectiveGain)
    }

    /** Clears active stream windows (for example after `stopAll()`), keeping recent debounce timestamps optional. */
    fun clearActiveStreams() {
        activeStreams.clear()
    }

    /** Resets all debounce timestamps and active voice tracking. */
    fun reset() {
        lastPlayedAt.clear()
        activeStreams.clear()
    }

    private fun pruneExpired(now: Long) {
        val iterator = activeStreams.iterator()
        while (iterator.hasNext()) {
            val entry = iterator.next()
            if (entry.endsAtMillis <= now) {
                iterator.remove()
            }
        }
    }

    companion object {
        /** Global simultaneous voice limit, matched to `SoundPool.Builder.setMaxStreams`. */
        const val MAX_GLOBAL_CONCURRENT = 8

        /** Approach window in game seconds for conventional railway 1× approach horns. */
        const val APPROACH_HORN_WINDOW_SECONDS = 25L

        private val STEAM_SCRIPT = listOf("蒸汽", "蒸気", "仲夏寶島", "仲夏宝岛")
        private val STEAM_WORDS = listOf("steam", "sl")
        private val TOURIST_SCRIPT = listOf(
            "觀光", "観光", "森林鐵路", "森林鉄道", "阿里山", "平溪", "內灣", "内湾", "集集", "登山", "遊覽",
        )
        private val TOURIST_WORDS = listOf("tourist", "scenic", "sightseeing", "forest railway", "mountain railway", "alishan")

        /**
         * Clamps any gain or volume into `0f..1f`.
         * Non-finite `NaN` and `-Infinity` fail safe to `0f` so invalid inputs never clip or pop;
         * `+Infinity` clamps to `1f`.
         */
        fun clampGain(value: Float): Float = when {
            value.isNaN() -> 0f
            value == Float.POSITIVE_INFINITY -> 1f
            value == Float.NEGATIVE_INFINITY -> 0f
            else -> value.coerceIn(0f, 1f)
        }

        /** Maps `ManualDriveEngine.notchCues` 1:1 into [GameSfxCue] entries. */
        internal fun cuesForNotchChange(
            from: ManualDriveEngine.Notch,
            to: ManualDriveEngine.Notch,
        ): List<GameSfxCue> = ManualDriveEngine.notchCues(from, to).map { notchCue ->
            when (notchCue) {
                ManualDriveEngine.NotchSoundCue.NOTCH_CLICK -> GameSfxCue.NOTCH_CLICK
                ManualDriveEngine.NotchSoundCue.AIR_BRAKE -> GameSfxCue.AIR_BRAKE
                ManualDriveEngine.NotchSoundCue.BRAKE_RELEASE -> GameSfxCue.BRAKE_RELEASE
            }
        }

        /** Door-lock SFX when the player closes manual-drive doors at a stop. */
        internal fun cueForManualDriveDoors(
            from: ManualDriveController.Doors,
            to: ManualDriveController.Doors,
        ): GameSfxCue? = if (from == ManualDriveController.Doors.OPEN && to == ManualDriveController.Doors.CLOSED) {
            GameSfxCue.DOOR_LOCK
        } else {
            null
        }

        /** Edge-triggered SFX for manual-drive run phase, protection, slip and completion. */
        internal fun cueForManualDriveTransition(
            from: ManualDriveEngine.Reading,
            to: ManualDriveEngine.Reading,
        ): GameSfxCue? {
            if (from.phase == ManualDriveEngine.Reading.Phase.WAITING && to.phase == ManualDriveEngine.Reading.Phase.DRIVING) {
                return GameSfxCue.DOOR_LOCK
            }
            val result = to.result
            if (result != null) {
                if (from.result != null) return null
                return if (result.outcome == ManualDriveEngine.Outcome.STOPPED) {
                    GameSfxCue.GOAL_MET
                } else {
                    GameSfxCue.WARNING
                }
            }
            if (to.protection?.isBraking == true && from.protection?.isBraking != true) {
                return GameSfxCue.WARNING
            }
            if (from.slip == null && to.slip != null) {
                return GameSfxCue.WARNING
            }
            return null
        }

        /** Maps an interactive action feedback banner to its corresponding SFX cue. */
        fun cueForFeedback(feedback: InteractiveActionFeedback): GameSfxCue = when (feedback.kind) {
            FeedbackKind.LINE_BUILT -> GameSfxCue.LINE_OPENED
            FeedbackKind.LINE_ALREADY_OWNED,
            FeedbackKind.LINE_INSUFFICIENT_FUNDS,
            FeedbackKind.LINE_BUILD_FAILED,
            FeedbackKind.DISPATCH_INSUFFICIENT_FUNDS,
            FeedbackKind.DISPATCH_FAILED,
            FeedbackKind.COMMERCE_INSUFFICIENT_FUNDS,
            FeedbackKind.COMMERCE_MAXED_OUT,
            FeedbackKind.COMMERCE_NONE,
            FeedbackKind.COMMERCE_FAILED,
            FeedbackKind.EXPANSION_INSUFFICIENT_FUNDS,
            FeedbackKind.EXPANSION_MAXED_OUT,
            FeedbackKind.EXPANSION_TOO_QUIET,
            FeedbackKind.EXPANSION_NOT_FULL,
            FeedbackKind.EXPANSION_FAILED,
            FeedbackKind.WORLD_RULES_FIXED,
            FeedbackKind.ECONOMY_DEPTH_NEEDS_MANAGEMENT,
            FeedbackKind.CONTRACTS_FULL,
            FeedbackKind.FREIGHT_YARD_INSUFFICIENT_FUNDS,
            FeedbackKind.LINE_FREIGHT_HAS_TRAINS,
            FeedbackKind.WORLD_CHANGE_FAILED,
            FeedbackKind.SAVE_FAILED,
            FeedbackKind.FINANCE_INSUFFICIENT_FUNDS,
            FeedbackKind.FINANCE_LOAN_ALREADY_SETTLED,
            FeedbackKind.FINANCE_INVALID_AMOUNT,
            FeedbackKind.FINANCE_NEEDS_MANAGEMENT,
            FeedbackKind.FINANCE_UNLIMITED_FUNDS,
            FeedbackKind.FINANCE_ACTION_FAILED,
            -> GameSfxCue.REFUSED
            FeedbackKind.DISPATCH_RESUMED,
            FeedbackKind.DISPATCH_SUSPENDED,
            FeedbackKind.DISPATCH_HEADWAY_UPDATED,
            FeedbackKind.WORLD_RULES_CHANGED,
            FeedbackKind.ECONOMY_DEPTH_ON,
            FeedbackKind.ECONOMY_DEPTH_OFF,
            FeedbackKind.CONTRACT_GIVEN_UP,
            FeedbackKind.CONTRACT_TURNED_DOWN,
            FeedbackKind.FREIGHT_YARD_EXPRESS_ON,
            FeedbackKind.FREIGHT_YARD_EXPRESS_OFF,
            FeedbackKind.FREIGHT_YARD_SENDS_GOODS,
            FeedbackKind.FREIGHT_YARD_SENDS_MATERIALS,
            FeedbackKind.LINE_FREIGHT_ON,
            FeedbackKind.LINE_FREIGHT_OFF,
            FeedbackKind.SAVE_LOADED,
            FeedbackKind.NEW_GAME_STARTED,
            FeedbackKind.FINANCE_DAY_PASS_DISABLED,
            -> GameSfxCue.WHOOSH
            FeedbackKind.DISPATCH_TRAIN_ADDED -> GameSfxCue.NEW_TRAIN
            FeedbackKind.DISPATCH_TRAIN_REMOVED,
            FeedbackKind.FINANCE_LOAN_BORROWED,
            FeedbackKind.FINANCE_LOAN_REPAID,
            FeedbackKind.FINANCE_TERM_LOAN_SIGNED,
            FeedbackKind.FINANCE_TERM_LOAN_REPAID,
            -> GameSfxCue.COINS
            FeedbackKind.COMMERCE_BUILT ->
                if (feedback.numericValue >= StationCommerceLevel.MALL.rawValue) {
                    GameSfxCue.WORKS_HEAVY_PLACE
                } else {
                    GameSfxCue.BUILD_DONE
                }
            FeedbackKind.EXPANSION_BUILT ->
                if (feedback.numericValue >= StationExpansion.HALL.capacity) {
                    GameSfxCue.WORKS_HEAVY_PLACE
                } else {
                    GameSfxCue.BUILD_DONE
                }
            FeedbackKind.FREIGHT_YARD_BUILT -> GameSfxCue.BUILD_DONE
            FeedbackKind.COMMERCE_DEMOLISHED, FeedbackKind.FREIGHT_YARD_REMOVED -> GameSfxCue.WORKS_DEMOLISH
            FeedbackKind.CONTRACT_ACCEPTED,
            FeedbackKind.SAVE_CREATED,
            FeedbackKind.FINANCE_FARES_FLAT_UPDATED,
            FeedbackKind.FINANCE_FARES_DISTANCE_UPDATED,
            FeedbackKind.FINANCE_DAY_PASS_ENABLED,
            -> GameSfxCue.TICKET_ISSUED
            FeedbackKind.SAVE_LOADED_PAUSED_LINES_LOST,
            FeedbackKind.FINANCE_QUOTE_STALE,
            -> GameSfxCue.WARNING
            FeedbackKind.SAVE_DELETED -> GameSfxCue.WORKS_DISMANTLE
        }

        /** Edge-triggered SFX for real-line acquisition completion or refusal. */
        internal fun cueForRealLineTransition(
            previous: RealLineDesk.State?,
            current: RealLineDesk.State,
        ): GameSfxCue? {
            if (previous == null) return null
            if (current.acquired != null && current.acquired != previous.acquired) {
                return GameSfxCue.LINE_ACQUIRED
            }
            val hadProblem = previous.card?.let { it.refusal != null || it.error != null } == true
            val hasProblem = current.card?.let { it.refusal != null || it.error != null } == true
            if (!hadProblem && hasProblem) {
                return GameSfxCue.REFUSED
            }
            return null
        }

        /**
         * Decision 2485: edge-triggered warning SFX when an active challenge enters
         * insolvency countdown, crosses into the critical window (`<= 7` days), or
         * triggers high-speed (`>= 60x -> 10x`) cash-crisis auto-slowdown.
         */
        fun cueForInsolvencyTransition(
            previous: InsolvencyBannerState?,
            current: InsolvencyBannerState?,
        ): GameSfxCue? {
            if (current == null) return null
            if (previous == null) return GameSfxCue.WARNING
            if (!previous.isCritical && current.isCritical) return GameSfxCue.WARNING
            if (previous.slowdown == null && current.slowdown != null) return GameSfxCue.WARNING
            return null
        }

        /** Decision 2485: SFX cue when evaluating a free-play mode switch guard. */
        fun cueForFreePlaySwitch(check: FreePlaySwitchCheck): GameSfxCue? = when (check) {
            FreePlaySwitchCheck.Unchanged -> null
            FreePlaySwitchCheck.Allowed -> GameSfxCue.WHOOSH
            is FreePlaySwitchCheck.Refused -> GameSfxCue.REFUSED
        }

        /**
         * Decision 2504: edge-triggered warning SFX when a network newly enters a
         * critical deadlock (0 -> >0 deadlocked trains) or adds another deadlocked
         * train. Never fires for normal signal waits or steady-state ticks.
         */
        internal fun cueForSignalAlertTransition(
            previous: SignalAlertHudState?,
            current: SignalAlertHudState?,
        ): GameSfxCue? {
            if (current == null || current.tone != SignalAlertTone.CRITICAL || current.deadlockedCount <= 0) {
                return null
            }
            val prevDeadlocked = previous?.deadlockedCount ?: 0
            return if (current.deadlockedCount > prevDeadlocked) GameSfxCue.WARNING else null
        }

        /** Picks the followed train's horn voice aligned with iOS `TrainHorn.of(_:)` and [TrainAcoustics]. */
        fun hornForLine(line: LineSummary?, cars: Int): GameSfxCue {
            if (line != null && TrainVariantResolver.mentions(line.name, line.code, STEAM_SCRIPT, STEAM_WORDS)) {
                return GameSfxCue.HORN_STEAM
            }
            val acoustics = TrainAcoustics.of(line, cars)
            return when {
                acoustics.kind == TrainAcousticClass.HIGH_SPEED -> GameSfxCue.HORN_HIGH_SPEED
                acoustics.isMetro -> GameSfxCue.HORN_METRO
                acoustics.kind == TrainAcousticClass.COMBUSTION -> GameSfxCue.HORN_DIESEL
                else -> GameSfxCue.HORN_ELECTRIC
            }
        }

        /** Picks the arrival chime (or short motif at ≥ 600×) for a followed train's station call. */
        fun arrivalChimeForLine(line: LineSummary?, cars: Int, speed: Speed): GameSfxCue {
            val useMotif = speed.tenthsPerTick >= Speed.X600.tenthsPerTick
            val isTourist = line != null &&
                TrainVariantResolver.mentions(line.name, line.code, TOURIST_SCRIPT, TOURIST_WORDS)
            if (isTourist) {
                return if (useMotif) GameSfxCue.CHIME_TOURIST_MOTIF else GameSfxCue.CHIME_TOURIST
            }
            val isMetro = TrainAcoustics.of(line, cars).isMetro ||
                (line != null && TrainVariantResolver.isMetro(line.name, line.code))
            if (isMetro) {
                return if (useMotif) GameSfxCue.CHIME_METRO_MOTIF else GameSfxCue.CHIME_METRO
            }
            return if (useMotif) GameSfxCue.CHIME_LOCAL_MOTIF else GameSfxCue.STATION_CHIME
        }

        /**
         * Edge-triggered station chime, departure door-lock, or 1× conventional approach horn
         * for the currently followed train. Never fires on the first snapshot, after switching
         * trains, or while paused.
         */
        fun cueForFollowedTrainTransition(
            previous: TrainFollowState?,
            current: TrainFollowState?,
            previousGameSeconds: Long?,
            currentGameSeconds: Long?,
            speed: Speed,
            line: LineSummary?,
        ): GameSfxCue? {
            if (previous == null || current == null || previous.trainId != current.trainId || speed == Speed.PAUSED) {
                return null
            }
            if (!previous.isWaitingAtStation && current.isWaitingAtStation) {
                return arrivalChimeForLine(line, current.cars, speed)
            }
            if (
                previous.isWaitingAtStation &&
                !current.isWaitingAtStation &&
                current.isTravelling &&
                speed.tenthsPerTick <= Speed.X60.tenthsPerTick
            ) {
                return GameSfxCue.DOOR_LOCK
            }
            if (
                speed == Speed.X1 &&
                previous.isTravelling &&
                current.isTravelling &&
                !current.isWaitingAtStation &&
                previous.nextStationIndex >= 0 &&
                previous.nextStationIndex == current.nextStationIndex &&
                previous.nextArrivalSeconds >= 0L &&
                current.nextArrivalSeconds >= 0L &&
                previousGameSeconds != null &&
                currentGameSeconds != null
            ) {
                val horn = hornForLine(line, current.cars)
                if (horn.blowsByItself) {
                    val prevEta = previous.nextArrivalSeconds - previousGameSeconds
                    val currEta = current.nextArrivalSeconds - currentGameSeconds
                    if (prevEta > APPROACH_HORN_WINDOW_SECONDS && currEta in 1L..APPROACH_HORN_WINDOW_SECONDS) {
                        return horn
                    }
                }
            }
            return null
        }
    }
}
