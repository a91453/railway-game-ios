package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.CabAnnouncerEngine.Announcement
import io.github.a91453.railwaygame.CabAnnouncerEngine.FollowView
import io.github.a91453.railwaygame.CabAnnouncerEngine.Key
import io.github.a91453.railwaygame.CabAnnouncerEngine.Mode
import io.github.a91453.railwaygame.CabAnnouncerEngine.Phase
import io.github.a91453.railwaygame.CabAnnouncerEngine.Queries
import io.github.a91453.railwaygame.CabAnnouncerEngine.SafetyKind
import io.github.a91453.railwaygame.CabAnnouncerEngine.SpeechLanguage
import io.github.a91453.railwaygame.CabAnnouncerEngine.StationAudioContext
import io.github.a91453.railwaygame.RailDiscoveryEngine.Coordinate
import io.github.a91453.railwaygame.RailDiscoveryEngine.Language
import io.github.a91453.railwaygame.RailDiscoveryEngine.Names
import io.github.a91453.railwaygame.RailDiscoveryEngine.Region
import io.github.a91453.railwaygame.RailDiscoveryEngine.SwiftText

/**
 * Decision 2491: pure-Kotlin runtime bridge translating live Android followed-train
 * snapshots ([TrainFollowState], [LineSummary], [StationPlace], [WorldRegionInfo],
 * and [Speed]) into edge-triggered [CabAnnouncerEngine] announcements, door-closing
 * safety prompts, and follow-target interruption actions (zero `android.*` /
 * `androidx.*` imports, zero non-null assertions).
 */
internal sealed interface CabAnnouncerRuntimeAction {
    /** Followed train changed, stopped following, paused, or exceeded 10× speech speed. */
    data class InterruptFollowTarget(val trainId: Long?) : CabAnnouncerRuntimeAction

    /** Plays a structured departure or approaching announcement. */
    data class SpeakAnnouncement(
        val announcement: Announcement,
        val priority: CabAnnouncementPriority = CabAnnouncementPriority.NORMAL,
    ) : CabAnnouncerRuntimeAction

    /** Plays a high-priority door-closing safety prompt resolved from bundled common PA phrases. */
    data class PlaySafetyAnnouncement(
        val id: String,
        val followTrainId: Long,
        val clips: List<CabAnnouncementClip>,
        val priority: CabAnnouncementPriority = CabAnnouncementPriority.HIGH,
    ) : CabAnnouncerRuntimeAction
}

/**
 * Stateful edge-triggered followed-train cabin announcement coordinator.
 *
 * Mirrors iOS `CabAnnouncer.swift` + `CabAnnouncerMode`:
 * - Full bilingual announcements + door-closing safety prompts at `1×`;
 * - Compact single-language next-stop callouts at `10×` (decision 2393);
 * - Immediate silence and BGM duck release when paused, above `10×`, leaving
 *   follow mode, switching trains, or riding freight/deadheading trains.
 */
internal class CabAnnouncerFollowCoordinator(
    private val manifestLibraryProvider: () -> CabAnnouncerManifestLibrary = { CabAnnouncerManifestLibrary.EMPTY },
) {
    private var activeTrainId: Long? = null
    private var previousFollow: TrainFollowState? = null
    private var previousGameSeconds: Long? = null
    private var legCycle: Long = 0L
    private var announcedDepartureStop: Int = -1
    private var announcedApproachStop: Int = -1
    private var announcedDoorClosingLeg: Long = -1L

    /** Resets all state and emits an interruption for [nextTrainId] if the followed target changed. */
    fun onFollowTargetChanged(nextTrainId: Long?): CabAnnouncerRuntimeAction? {
        if (nextTrainId == activeTrainId && previousFollow == null) return null
        activeTrainId = nextTrainId
        previousFollow = null
        previousGameSeconds = null
        legCycle = 0L
        announcedDepartureStop = -1
        announcedApproachStop = -1
        announcedDoorClosingLeg = -1L
        return CabAnnouncerRuntimeAction.InterruptFollowTarget(nextTrainId)
    }

    /**
     * Evaluates one followed-train observation and returns the ordered actions to
     * dispatch to [AudioEngine] (empty when nothing new should be spoken).
     */
    fun observe(
        isFollowingTrain: Boolean,
        isDriving: Boolean,
        railLevelView: Boolean,
        followed: TrainFollowState?,
        nowGameSeconds: Long?,
        speed: Speed,
        line: LineSummary?,
        stations: List<StationPlace>,
        regionId: String?,
        displayLanguage: Language,
    ): List<CabAnnouncerRuntimeAction> {
        val gameSpeed = GameSpeed.fromSessionSpeed(speed)
        val view = if (isFollowingTrain) {
            if (railLevelView || isDriving) FollowView.CAB else FollowView.BACK
        } else {
            null
        }
        val currentTrainId = if (isFollowingTrain) followed?.trainId else null
        val actions = ArrayList<CabAnnouncerRuntimeAction>(2)

        // 1. Target changed or exited follow mode -> interrupt immediately.
        if (currentTrainId != activeTrainId) {
            activeTrainId = currentTrainId
            previousFollow = null
            previousGameSeconds = null
            legCycle = 0L
            announcedDepartureStop = -1
            announcedApproachStop = -1
            announcedDoorClosingLeg = -1L
            actions.add(CabAnnouncerRuntimeAction.InterruptFollowTarget(currentTrainId))
        }

        // 2. Speed / pause / freight / deadheading silence gates.
        val isPaused = speed == Speed.PAUSED
        if (!isFollowingTrain ||
            followed == null ||
            view == null ||
            !Mode.allows(view) ||
            !Mode.allows(gameSpeed, isPaused) ||
            followed.isDeadheading ||
            line?.isFreight == true
        ) {
            if (previousFollow != null) {
                previousFollow = null
                previousGameSeconds = null
                if (actions.isEmpty()) {
                    actions.add(CabAnnouncerRuntimeAction.InterruptFollowTarget(currentTrainId))
                }
            }
            return actions
        }

        val prev = previousFollow
        val prevSec = previousGameSeconds
        previousFollow = followed
        previousGameSeconds = nowGameSeconds

        // First observation of a train records baseline without firing a false edge;
        // if already travelling toward a valid passenger stop, allow departure next-stop once.
        val region = regionOf(regionId)
        val isCompact = Mode.isCompact(gameSpeed)
        val fullLanguages = SpeechLanguage.pair(region, displayLanguage)
        val nextStation = stations.firstOrNull { it.index == followed.nextStationIndex }
        val currentStation = stations.firstOrNull { it.index == followed.currentStationIndex }

        // Detect transition onto a new leg (departing a stop or next station changed).
        val departedStation = prev != null &&
            prev.trainId == followed.trainId &&
            prev.isWaitingAtStation &&
            !followed.isWaitingAtStation &&
            followed.isTravelling

        val targetStopChanged = prev != null &&
            prev.trainId == followed.trainId &&
            followed.nextStationIndex >= 0 &&
            followed.nextStationIndex != prev.nextStationIndex

        if (departedStation || targetStopChanged) {
            legCycle += 1L
            announcedDepartureStop = -1
            announcedApproachStop = -1
        }

        // 3. Door-closing high-priority safety prompt on departure at 1x.
        if (departedStation && !isCompact && announcedDoorClosingLeg != legCycle) {
            val safetySegments = CabAnnouncerEngine.safetySegments(SafetyKind.DOOR_CLOSING, fullLanguages)
            val library = manifestLibraryProvider()
            val safetyClips = safetySegments.mapNotNull { seg ->
                library.resolveSegment(seg, primaryLanguage = fullLanguages.firstOrNull())
            }
            if (safetyClips.isNotEmpty()) {
                announcedDoorClosingLeg = legCycle
                actions.add(
                    CabAnnouncerRuntimeAction.PlaySafetyAnnouncement(
                        id = "door_closing:${followed.trainId}:$legCycle",
                        followTrainId = followed.trainId,
                        clips = safetyClips,
                        priority = CabAnnouncementPriority.HIGH,
                    ),
                )
            }
        }

        // 4. Departure / Next-stop announcement when travelling toward a passenger station.
        if (followed.isTravelling &&
            !followed.isWaitingAtStation &&
            nextStation != null &&
            !nextStation.isDepot &&
            announcedDepartureStop != nextStation.index
        ) {
            val eta = remainingSeconds(followed, nowGameSeconds)
            val approachWindow = approachWindowSeconds(line)
            val tooCloseForDeparture = eta != null && eta <= approachWindow
            if (!tooCloseForDeparture) {
                announcedDepartureStop = nextStation.index
                val announcement = buildAnnouncement(
                    trainId = followed.trainId,
                    cycle = legCycle,
                    stopIndex = nextStation.index,
                    phase = Phase.DEPARTURE,
                    station = nextStation,
                    line = line,
                    region = region,
                    displayLanguage = displayLanguage,
                    isCompact = isCompact,
                )
                if (announcement != null) {
                    actions.add(CabAnnouncerRuntimeAction.SpeakAnnouncement(announcement, CabAnnouncementPriority.NORMAL))
                }
            }
        }

        // 5. Approaching / Arriving announcement at 1x (never in compact 10x mode).
        if (!isCompact && nextStation != null && !nextStation.isDepot && announcedApproachStop != nextStation.index) {
            val approachWindow = approachWindowSeconds(line)
            val currEta = remainingSeconds(followed, nowGameSeconds)
            val prevEta = if (prev != null && prev.trainId == followed.trainId && prev.nextStationIndex == followed.nextStationIndex) {
                remainingSeconds(prev, prevSec)
            } else {
                null
            }
            val crossedApproachEta = followed.isTravelling &&
                !followed.isWaitingAtStation &&
                currEta != null &&
                currEta in MIN_APPROACH_ETA_SECONDS..approachWindow &&
                (prevEta == null || prevEta > approachWindow)

            if (crossedApproachEta) {
                announcedApproachStop = nextStation.index
                val announcement = buildAnnouncement(
                    trainId = followed.trainId,
                    cycle = legCycle,
                    stopIndex = nextStation.index,
                    phase = Phase.APPROACHING,
                    station = nextStation,
                    line = line,
                    region = region,
                    displayLanguage = displayLanguage,
                    isCompact = false,
                )
                if (announcement != null) {
                    actions.add(CabAnnouncerRuntimeAction.SpeakAnnouncement(announcement, CabAnnouncementPriority.NORMAL))
                }
            }
        }

        // Fallback arrival callout if the train arrived at a passenger station before ETA crossed the window.
        if (!isCompact &&
            prev != null &&
            prev.trainId == followed.trainId &&
            !prev.isWaitingAtStation &&
            followed.isWaitingAtStation &&
            currentStation != null &&
            !currentStation.isDepot &&
            announcedApproachStop != currentStation.index
        ) {
            announcedApproachStop = currentStation.index
            val announcement = buildAnnouncement(
                trainId = followed.trainId,
                cycle = legCycle,
                stopIndex = currentStation.index,
                phase = Phase.APPROACHING,
                station = currentStation,
                line = line,
                region = region,
                displayLanguage = displayLanguage,
                isCompact = false,
            )
            if (announcement != null) {
                actions.add(CabAnnouncerRuntimeAction.SpeakAnnouncement(announcement, CabAnnouncementPriority.NORMAL))
            }
        }

        return actions
    }

    /** Builds a manual-drive door-closing safety action when doors close at `1×`. */
    fun manualDriveDoorClosing(
        trainId: Long,
        regionId: String?,
        displayLanguage: Language,
        nonce: Long,
    ): CabAnnouncerRuntimeAction.PlaySafetyAnnouncement? {
        val region = regionOf(regionId)
        val languages = SpeechLanguage.pair(region, displayLanguage)
        val segments = CabAnnouncerEngine.safetySegments(SafetyKind.DOOR_CLOSING, languages)
        val library = manifestLibraryProvider()
        val clips = segments.mapNotNull { seg ->
            library.resolveSegment(seg, primaryLanguage = languages.firstOrNull())
        }
        if (clips.isEmpty()) return null
        return CabAnnouncerRuntimeAction.PlaySafetyAnnouncement(
            id = "manual_door_closing:$trainId:$nonce",
            followTrainId = trainId,
            clips = clips,
            priority = CabAnnouncementPriority.HIGH,
        )
    }

    private fun buildAnnouncement(
        trainId: Long,
        cycle: Long,
        stopIndex: Int,
        phase: Phase,
        station: StationPlace,
        line: LineSummary?,
        region: Region?,
        displayLanguage: Language,
        isCompact: Boolean,
    ): Announcement? {
        val stationName = SwiftText.trimmed(station.name)
        if (stationName.isEmpty()) return null
        val fullLanguages = SpeechLanguage.pair(region, displayLanguage)
        val speechLanguages = if (isCompact) fullLanguages.take(1) else fullLanguages
        val serviceName = line?.name?.let(SwiftText::trimmed)?.takeIf { it.isNotEmpty() }
        val text = if (isCompact) {
            CabAnnouncerEngine.compactScript(
                stationName = stationName,
                isTerminus = false,
                language = displayLanguage,
                queries = RuntimePronunciationQueries,
            )
        } else {
            CabAnnouncerEngine.script(
                phase = phase,
                serviceName = serviceName,
                destinationName = null,
                stationName = stationName,
                isTerminus = false,
                transferLines = emptyList(),
                hasRealTransfer = false,
                language = displayLanguage,
                queries = RuntimePronunciationQueries,
            )
        }
        val segments = if (isCompact) {
            speechLanguages.firstOrNull()?.let { lang ->
                CabAnnouncerEngine.compactSegments(
                    stationName = stationName,
                    isTerminus = false,
                    language = lang,
                    queries = RuntimePronunciationQueries,
                )
            }.orEmpty()
        } else {
            CabAnnouncerEngine.segments(
                phase = phase,
                serviceName = serviceName,
                destinationName = null,
                stationName = stationName,
                isTerminus = false,
                transferLines = emptyList(),
                hasRealTransfer = false,
                languages = speechLanguages,
                queries = RuntimePronunciationQueries,
            )
        }
        if (segments.isEmpty()) return null
        val coords = if (station.latitude.isFinite() && station.longitude.isFinite()) {
            mapOf(stationName to Coordinate(station.latitude, station.longitude))
        } else {
            emptyMap()
        }
        return Announcement(
            key = Key(TrainID(trainId), cycle, stopIndex, phase),
            text = text,
            voiceLanguage = CabAnnouncerEngine.voiceLanguage(displayLanguage),
            stationName = stationName,
            isTerminus = false,
            transferLines = emptyList(),
            segments = segments,
            speechLanguages = speechLanguages,
            stationAudioContext = StationAudioContext(
                region = region,
                systemId = line?.code?.lowercase()?.takeIf { it.isNotBlank() },
                stationCoordinates = coords,
            ),
        )
    }

    private fun remainingSeconds(follow: TrainFollowState, nowGameSeconds: Long?): Long? {
        if (nowGameSeconds == null || follow.nextArrivalSeconds < 0L) return null
        return follow.nextArrivalSeconds - nowGameSeconds
    }

    private fun approachWindowSeconds(line: LineSummary?): Long =
        if (line?.isHighSpeed == true) HIGH_SPEED_APPROACH_WINDOW_SECONDS else DEFAULT_APPROACH_WINDOW_SECONDS

    private object RuntimePronunciationQueries : Queries {
        override fun spoken(name: String, language: Language): String = name
        override fun title(type: TrainType): Names = Names(type.rawValue, type.rawValue, type.rawValue)
        override fun distance(run: ServiceDwellRun, performance: TrainPerformance, milliseconds: Long): Long? = null
        override fun pathDistanceLeft(train: Train): Long? = null
        override fun speedKmh(train: TrainID): Double = 0.0
    }

    companion object {
        const val DEFAULT_APPROACH_WINDOW_SECONDS: Long = 25L
        const val HIGH_SPEED_APPROACH_WINDOW_SECONDS: Long = 40L
        const val MIN_APPROACH_ETA_SECONDS: Long = 2L

        /** Maps GameCore's [WorldRegionInfo.regionId] to [RailDiscoveryEngine.Region]. */
        fun regionOf(regionId: String?): Region? = when (regionId?.trim()) {
            "taiwan" -> Region.TAIWAN
            "hongKong" -> Region.HONG_KONG
            "fukuoka" -> Region.KYUSHU
            "jp-kansai" -> Region.KANSAI
            "rovaniemi" -> Region.ROVANIEMI
            else -> null
        }

        /** Maps [AdvisorLanguage] (UI locale) to [RailDiscoveryEngine.Language]. */
        fun languageOf(language: AdvisorLanguage): Language = when (language) {
            AdvisorLanguage.TRADITIONAL_CHINESE -> Language.TRADITIONAL_CHINESE
            AdvisorLanguage.JAPANESE -> Language.JAPANESE
            AdvisorLanguage.ENGLISH -> Language.ENGLISH
        }
    }
}
