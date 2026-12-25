package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DAudioSpatialMixRegistry as R
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/*
 * Decision 2037: iOS's `Map3DAudioSpatialMixEngine` (decision 1517): the integer
 * formulas of [Map3DAudioSpatialMixRegistry]. Every step divides with truncation
 * towards zero on non-negative integers, so the same inputs give the same
 * permille, hertz and tenths of a decibel on Android, on iOS and in
 * `tools/map3d-preview/audio_spatial_mix_audit.py`. No Android in it.
 *
 * Nothing plays through it yet: decision 2037 says how [AudioEngine] is to.
 */

/** Distance, speed and bridge for one source, before the environment. */
internal data class Map3DAudioSpatialGain(
    val distanceGainPermille: Int,
    val speedFactorPermille: Int,
    val bridgeBoostPermille: Int,
    val spatialGainPermille: Int,
)

/** What the environment does to one source as the camera hears it. */
internal data class Map3DAcousticFilter(
    val lowPassCutoffHz: Int,
    val reverbWetPermille: Int,
    /** Factor on the spatial gain (1,000 unless muffled). */
    val gainPermille: Int,
)

/** One voice worked out: its rank, every intermediate value and its final gain. */
internal data class Map3DAudioVoiceResult(
    val input: Map3DAudioVoiceInput,
    val priority: Int,
    val spatial: Map3DAudioSpatialGain,
    val filter: Map3DAcousticFilter,
    /** Gain after the environment, before ducking. */
    val finalGainPermille: Int,
) {
    val sourceID: String get() = input.sourceID
    val category: Map3DAudioSourceCategory get() = input.category
    val distanceM: Int get() = input.distanceM
}

/** One voice that won a slot, with its gain after ducking. */
internal data class Map3DAudioActiveVoice(
    val result: Map3DAudioVoiceResult,
    val mixedGainPermille: Int,
    val attenuationDeciDb: Int,
)

/** A device's mix of many voices. */
internal data class Map3DAudioMixResult(
    val tier: Map3DAudioDeviceTier,
    val maxActiveVoices: Int,
    val voiceCount: Int,
    /** Audible voices in rank order, the first [maxActiveVoices] of them playing. */
    val active: List<Map3DAudioActiveVoice>,
    /** Audible voices that lost their slot, in rank order. */
    val culled: List<Map3DAudioVoiceResult>,
    /** Voices at 0 permille, in rank order; they never take a slot. */
    val silent: List<Map3DAudioVoiceResult>,
    val duckingActive: Boolean,
    /** Factor on the background music: 650 while ducked, 1,000 otherwise. */
    val bgmDuckPermille: Int,
) {
    val audibleCount: Int get() = active.size + culled.size
}

internal object Map3DAudioSpatialMixEngine {
    private val enclosed = Map3DAcousticFilter(R.ENCLOSED_LOW_PASS_HZ, R.ENCLOSED_REVERB_WET_PERMILLE, R.GAIN_CEILING_PERMILLE)
    private val muffled = Map3DAcousticFilter(R.MUFFLED_LOW_PASS_HZ, 0, R.MUFFLED_GAIN_PERMILLE)

    // region 1. Distance, speed and bridge

    /** Full at the reference distance and nearer, 0 beyond the last audible metre, linear or inverse in between. */
    fun distanceGainPermille(category: Map3DAudioSourceCategory, distanceM: Int): Int {
        val profile = R.source(category)
        val distance = max(0, distanceM)
        if (distance <= profile.refDistanceM) return R.GAIN_CEILING_PERMILLE
        if (distance > profile.maxAudibleDistanceM) return 0
        return when (profile.rolloff) {
            Map3DAudioRolloff.LINEAR ->
                R.GAIN_CEILING_PERMILLE * (profile.maxAudibleDistanceM - distance) / (profile.maxAudibleDistanceM - profile.refDistanceM)
            Map3DAudioRolloff.INVERSE -> R.GAIN_CEILING_PERMILLE * profile.refDistanceM / distance
        }
    }

    /**
     * 1,000 for a source speed does not scale; otherwise 0 below the minimum
     * speed, then rising evenly from the stationary floor to 1,000 at full speed.
     */
    fun speedFactorPermille(category: Map3DAudioSourceCategory, speedKmh: Int): Int {
        val profile = R.source(category)
        val speed = max(0, speedKmh)
        if (profile.fullSpeedKmh == 0) return R.GAIN_CEILING_PERMILLE
        if (speed < profile.minSpeedKmh) return 0
        val floor = profile.stationaryFloorPermille
        return floor + (R.GAIN_CEILING_PERMILLE - floor) * min(speed, profile.fullSpeedKmh) / profile.fullSpeedKmh
    }

    /**
     * Distance times speed, plus the steel bridge's rumble for a train's motor
     * and rolling sound that is heard at all, capped at 1,000.
     */
    fun spatialGain(
        category: Map3DAudioSourceCategory,
        distanceM: Int,
        speedKmh: Int,
        sourceEnvironment: Map3DAcousticEnvironment,
    ): Map3DAudioSpatialGain {
        val distanceGain = distanceGainPermille(category, distanceM)
        val speedFactor = speedFactorPermille(category, speedKmh)
        val scaled = distanceGain * speedFactor / R.GAIN_CEILING_PERMILLE
        val isRollingStock = category == Map3DAudioSourceCategory.TRACTION_MOTOR || category == Map3DAudioSourceCategory.RAIL_JOINT_ROLL
        val isRumbling = sourceEnvironment == Map3DAcousticEnvironment.STEEL_BRIDGE && isRollingStock && scaled > 0
        val boost = if (isRumbling) R.BRIDGE_RESONANCE_BOOST_PERMILLE else 0
        return Map3DAudioSpatialGain(distanceGain, speedFactor, boost, min(R.GAIN_CEILING_PERMILLE, scaled + boost))
    }

    // endregion

    // region 2. Tunnel, underground and buildings

    /**
     * Both enclosed: reverb and a closed-in cutoff. One enclosed and the other
     * not: muffled and quieter. Both outside: the cutoff falls with each building
     * on the line of sight down to its floor, and the camera's surroundings add
     * their reverb.
     */
    fun acousticFilter(source: Map3DAcousticEnvironment, listener: Map3DAcousticEnvironment, occludingBuildings: Int): Map3DAcousticFilter {
        val isSourceEnclosed = R.environment(source).isEnclosed
        val isListenerEnclosed = R.environment(listener).isEnclosed
        if (isSourceEnclosed && isListenerEnclosed) return enclosed
        if (isSourceEnclosed != isListenerEnclosed) return muffled
        // Long, as iOS's Int: a count near Int.MAX_VALUE would come round to a high cutoff.
        val cutoff = max(R.OCCLUSION_FLOOR_HZ.toLong(), R.OPEN_AIR_LOW_PASS_HZ - R.OCCLUSION_STEP_HZ.toLong() * max(0, occludingBuildings))
        return Map3DAcousticFilter(cutoff.toInt(), R.environment(listener).openReverbWetPermille, R.GAIN_CEILING_PERMILLE)
    }

    // endregion

    // region Decibels

    /**
     * Attenuation of a gain in tenths of a decibel, 0 at full and -600 (-60.0 dB)
     * at 1 permille and below: the whole decibel from
     * [Map3DAudioSpatialMixRegistry.decibelTablePpm], the tenths interpolated in
     * integers and truncated.
     */
    fun attenuationDeciDb(gainPermille: Int): Int {
        if (gainPermille >= R.GAIN_CEILING_PERMILLE) return 0
        if (gainPermille <= 0) return R.SILENCE_DECI_DB
        val table = R.decibelTablePpm
        val ppm = gainPermille * 1_000
        if (ppm <= table[table.size - 1]) return R.SILENCE_DECI_DB
        var step = 0
        while (table[step + 1] >= ppm) step += 1
        val upper = table[step]
        val lower = table[step + 1]
        return -(10 * step + 10 * (upper - ppm) / (upper - lower))
    }

    /** `-12.3` for -123, `0.0` for 0. */
    fun formatDeciDb(value: Int): String {
        val magnitude = abs(value.toLong())
        return "${if (value < 0) "-" else ""}${magnitude / 10}.${magnitude % 10}"
    }

    // endregion

    // region One voice

    fun priority(category: Map3DAudioSourceCategory, isFollowedTrain: Boolean): Int {
        val base = R.source(category).priority
        return if (isFollowedTrain) max(base, R.FOLLOWED_TRAIN_PRIORITY) else base
    }

    fun evaluate(voice: Map3DAudioVoiceInput): Map3DAudioVoiceResult {
        val spatial = spatialGain(voice.category, voice.distanceM, voice.speedKmh, voice.sourceEnvironment)
        val filter = acousticFilter(voice.sourceEnvironment, voice.listenerEnvironment, voice.occludingBuildings)
        return Map3DAudioVoiceResult(
            input = voice,
            priority = priority(voice.category, voice.isFollowedTrain),
            spatial = spatial,
            filter = filter,
            finalGainPermille = spatial.spatialGainPermille * filter.gainPermille / R.GAIN_CEILING_PERMILLE,
        )
    }

    // endregion

    // region 3. Voice pool and ducking

    /** Higher rank first, then nearer, then the smaller id by its UTF-8 bytes. */
    fun precedes(lhs: Map3DAudioVoiceResult, rhs: Map3DAudioVoiceResult): Boolean = rankOrder.compare(lhs, rhs) < 0

    private val rankOrder = Comparator<Map3DAudioVoiceResult> { lhs, rhs ->
        when {
            lhs.priority != rhs.priority -> rhs.priority.compareTo(lhs.priority)
            lhs.distanceM != rhs.distanceM -> lhs.distanceM.compareTo(rhs.distanceM)
            else -> compareUtf8(lhs.sourceID, rhs.sourceID)
        }
    }

    /** By code points, which is UTF-8's byte order; String's own is UTF-16's, which puts an emoji before U+FF5E. */
    private fun compareUtf8(lhs: String, rhs: String): Int {
        for (index in 0 until min(lhs.length, rhs.length)) {
            if (lhs[index] != rhs[index]) return lhs.codePointAt(index).compareTo(rhs.codePointAt(index))
        }
        return lhs.length.compareTo(rhs.length)
    }

    /** A chime, announcement or horn at 500 permille or louder ducks the bed. */
    fun isDuckTrigger(category: Map3DAudioSourceCategory, gainPermille: Int): Boolean =
        (category == Map3DAudioSourceCategory.STATION_CHIME_TTS || category == Map3DAudioSourceCategory.HORN_WHISTLE) &&
            gainPermille >= R.DUCK_TRIGGER_PERMILLE

    /**
     * Ranks the audible voices, keeps the device's quota, and ducks the ambience
     * and the music when a kept chime, announcement or horn is loud enough.
     */
    fun mix(voices: List<Map3DAudioVoiceInput>, tier: Map3DAudioDeviceTier): Map3DAudioMixResult {
        val (audible, silent) = voices.map(::evaluate).sortedWith(rankOrder).partition { it.finalGainPermille > 0 }
        val limit = R.maxActiveVoices(tier)
        val kept = audible.take(limit)
        val isDucked = kept.any { isDuckTrigger(it.category, it.finalGainPermille) }
        val active = kept.map { result ->
            val isBed = result.category == Map3DAudioSourceCategory.AMBIENT_CITY_NATURE
            val mixed = if (isDucked && isBed) result.finalGainPermille * R.DUCK_GAIN_PERMILLE / R.GAIN_CEILING_PERMILLE else result.finalGainPermille
            Map3DAudioActiveVoice(result, mixed, attenuationDeciDb(mixed))
        }
        return Map3DAudioMixResult(
            tier = tier,
            maxActiveVoices = limit,
            voiceCount = voices.size,
            active = active,
            culled = audible.drop(limit),
            silent = silent,
            duckingActive = isDucked,
            bgmDuckPermille = if (isDucked) R.DUCK_GAIN_PERMILLE else R.GAIN_CEILING_PERMILLE,
        )
    }

    // endregion

    // region 4. Verification text, the same as iOS's to the letter

    fun line(result: Map3DAudioVoiceResult): String {
        val voice = result.input
        val spatial = result.spatial
        val filter = result.filter
        return "voice ${voice.sourceID} ${voice.category.rawValue} p=${result.priority} d=${voice.distanceM}m v=${voice.speedKmh}kmh " +
            "env=${voice.sourceEnvironment.rawValue}>${voice.listenerEnvironment.rawValue} occ=${voice.occludingBuildings} " +
            "dist=${spatial.distanceGainPermille}‰ speed=${spatial.speedFactorPermille}‰ bridge=+${spatial.bridgeBoostPermille}‰ " +
            "spatial=${spatial.spatialGainPermille}‰ lp=${filter.lowPassCutoffHz}Hz wet=${filter.reverbWetPermille}‰ " +
            "occl=${filter.gainPermille}‰ gain=${result.finalGainPermille}‰ att=${formatDeciDb(attenuationDeciDb(result.finalGainPermille))}dB"
    }

    fun lines(mix: Map3DAudioMixResult): List<String> = buildList {
        add(
            "mix tier=${mix.tier.rawValue} max=${mix.maxActiveVoices} voices=${mix.voiceCount} audible=${mix.audibleCount} " +
                "silent=${mix.silent.size} active=${mix.active.size} culled=${mix.culled.size} " +
                "duck=${if (mix.duckingActive) "on" else "off"} bgm=${mix.bgmDuckPermille}‰",
        )
        mix.active.forEachIndexed { index, voice ->
            val result = voice.result
            add(
                "#${(index + 1).toString().padStart(2, '0')} p=${result.priority} ${result.sourceID} ${result.category.rawValue} d=${result.distanceM}m " +
                    "gain=${voice.mixedGainPermille}‰ att=${formatDeciDb(voice.attenuationDeciDb)}dB " +
                    "lp=${result.filter.lowPassCutoffHz}Hz wet=${result.filter.reverbWetPermille}‰",
            )
        }
        add("culled=" + mix.culled.joinToString(",") { it.sourceID }.ifEmpty { "-" })
        add("silent=" + mix.silent.joinToString(",") { it.sourceID }.ifEmpty { "-" })
    }

    /** The text a verification case prints, or `null` when one of its voices cannot be read or a mix case names no device. */
    fun lines(verificationCase: Map3DAudioVerificationCase): List<String>? {
        val voices = verificationCase.voices.map { Map3DAudioVoiceInput.parse(it) ?: return null }
        return when (verificationCase.kind) {
            Map3DAudioCaseKind.VOICE -> voices.map { line(evaluate(it)) }
            Map3DAudioCaseKind.MIX -> lines(mix(voices, verificationCase.deviceTier ?: return null))
        }
    }

    /** Every case whose printed text differs from the registry's, as `id: reason`; empty when the engine and the registry agree. */
    fun verifyAllCases(cases: List<Map3DAudioVerificationCase> = R.verificationCases): List<String> = cases.mapNotNull { case ->
        val got = lines(case)
        when (got) {
            null -> "${case.id}: cannot be read"
            case.expected -> null
            else -> {
                val same = got.zip(case.expected).takeWhile { (ours, expected) -> ours == expected }.size
                "${case.id}: differs at line ${same + 1}"
            }
        }
    }

    /** FNV-1a 64 of every expected line, each followed by a newline; iOS and the audit script have the same number. */
    fun caseTextDigest(cases: List<Map3DAudioVerificationCase> = R.verificationCases): ULong {
        var value = 0xCBF29CE484222325uL
        for (case in cases) for (text in case.expected) for (byte in "$text\n".encodeToByteArray()) {
            value = (value xor byte.toUByte().toULong()) * 0x100000001B3uL
        }
        return value
    }

    // endregion
}
