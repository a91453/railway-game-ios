package io.github.a91453.railwaygame

/*
 * Decision 2037: iOS's contract of the 3D map's sounds (decision 1517,
 * `Map3DAudioSpatialMixSpec.swift`), every name and number kept: how loud each
 * sound is at a distance and a speed, how a tunnel, an underground station, a
 * steel bridge or the buildings in between colour it, and which sounds keep a
 * voice when a device cannot play them all. The formulas are in
 * [Map3DAudioSpatialMixEngine].
 *
 * Every value is an integer: metres (M), kilometres per hour (Kmh), hertz (Hz),
 * permille (0 to 1,000) and tenths of a decibel (DeciDb, -120 is -12.0 dB).
 * No rule reads any of it and nothing is saved. Change it on iOS first:
 * `Map3DAudioSpatialMixEngineTest` reads the Swift source.
 */

/** The six kinds of sound the 3D map places in space. */
internal enum class Map3DAudioSourceCategory(val rawValue: String) {
    /** The traction motor and its inverter whine, louder with speed. */
    TRACTION_MOTOR("tractionMotor"),

    /** Wheels over rail joints and the rolling roar; silent at a standstill. */
    RAIL_JOINT_ROLL("railJointRoll"),

    /** A level crossing's warning bell. */
    CROSSING_BELL("crossingBell"),

    /** A platform's departure melody or an arrival announcement. */
    STATION_CHIME_TTS("stationChimeTTS"),

    /** A train's horn or whistle. */
    HORN_WHISTLE("hornWhistle"),

    /** The city, sea wind or river bed under everything else. */
    AMBIENT_CITY_NATURE("ambientCityNature"),
}

/** How a source fades between its reference distance and its last audible metre. */
internal enum class Map3DAudioRolloff(val rawValue: String) {
    /** Straight down from full at the reference distance to nothing at the last audible metre. */
    LINEAR("linear"),

    /** Reference distance over distance, cut at the last audible metre. */
    INVERSE("inverse"),
}

/** Where a source or the camera is. */
internal enum class Map3DAcousticEnvironment(val rawValue: String) {
    OPEN_AIR("openAir"),
    INSIDE_TUNNEL("insideTunnel"),
    STEEL_BRIDGE("steelBridge"),
    UNDERGROUND_STATION("undergroundStation"),
    URBAN_CANYON("urbanCanyon"),
}

/** The four device classes by memory, each with its own voice budget. */
internal enum class Map3DAudioDeviceTier(val rawValue: String) {
    GB4("gb4"),
    GB6("gb6"),
    GB8("gb8"),
    GB12_PLUS("gb12Plus"),
}

/** Whether a value follows from arithmetic, or is the game's own choice still waiting for listening on devices. */
internal enum class Map3DAudioValueBasis(val rawValue: String) {
    EXACT_MATH("exactMath"),
    GAME_DEFAULT("gameDefault"),
}

/** One kind of sound: how far it carries, how it fades, how speed scales it, and how much it matters when voices run short. */
internal data class Map3DAudioSourceProfile(
    val category: Map3DAudioSourceCategory,
    /** Full loudness at this distance and nearer. */
    val refDistanceM: Int,
    /** Silent beyond this distance. */
    val maxAudibleDistanceM: Int,
    /** Below this speed a speed-scaled source is silent. */
    val minSpeedKmh: Int,
    /** The speed at which a speed-scaled source is at full loudness; 0 for a source speed does not scale. */
    val fullSpeedKmh: Int,
    /** What a speed-scaled source keeps at [minSpeedKmh] (a stopped train's auxiliary power for the motor). */
    val stationaryFloorPermille: Int,
    val rolloff: Map3DAudioRolloff,
    val priority: Int,
)

/** One acoustic environment: whether it closes a sound in, and the reverb a camera in it hears when source and camera are both outside. */
internal data class Map3DAcousticEnvironmentProfile(
    val environment: Map3DAcousticEnvironment,
    val isEnclosed: Boolean,
    val openReverbWetPermille: Int,
)

/** A device class's hard limit of spatial voices playing at once. */
internal data class Map3DAudioDeviceQuota(val tier: Map3DAudioDeviceTier, val maxActiveVoices: Int)

/** One named value of the contract, with its unit and basis. */
internal data class Map3DAudioTunable(
    val key: String,
    val value: Int,
    val unit: String,
    val basis: Map3DAudioValueBasis,
    val note: String,
)

/** One sound placed in the world for the mixer to weigh. */
internal data class Map3DAudioVoiceInput(
    val sourceID: String,
    val category: Map3DAudioSourceCategory,
    /** From the camera to the source. */
    val distanceM: Int,
    val speedKmh: Int,
    val sourceEnvironment: Map3DAcousticEnvironment,
    val listenerEnvironment: Map3DAcousticEnvironment,
    /** Buildings on the line of sight from the camera to the source. */
    val occludingBuildings: Int,
    /** The source belongs to the train the camera follows. */
    val isFollowedTrain: Boolean,
) {
    companion object {
        /**
         * A voice written as `id|category|distanceM|speedKmh|sourceEnv|listenerEnv|occluders|followed(0/1)`,
         * the form the verification cases use; `null` when a field is missing,
         * unknown or negative, or the id is empty or not ASCII. iOS's `init?(spec:)`.
         */
        fun parse(spec: String): Map3DAudioVoiceInput? {
            // As Swift's Int(_:), which reads ASCII digits only; toIntOrNull alone takes any script's.
            if (spec.any { it.code >= 128 }) return null
            val fields = spec.split('|')
            if (fields.size != 8 || fields[0].isEmpty() || (fields[7] != "0" && fields[7] != "1")) return null
            fun count(text: String) = text.toIntOrNull()?.takeIf { it >= 0 }
            fun environment(name: String) = Map3DAcousticEnvironment.entries.firstOrNull { it.rawValue == name }
            return Map3DAudioVoiceInput(
                sourceID = fields[0],
                category = Map3DAudioSourceCategory.entries.firstOrNull { it.rawValue == fields[1] } ?: return null,
                distanceM = count(fields[2]) ?: return null,
                speedKmh = count(fields[3]) ?: return null,
                sourceEnvironment = environment(fields[4]) ?: return null,
                listenerEnvironment = environment(fields[5]) ?: return null,
                occludingBuildings = count(fields[6]) ?: return null,
                isFollowedTrain = fields[7] == "1",
            )
        }
    }
}

/** One real place the contract is checked against. */
internal data class Map3DAudioScenario(val id: String, val region: String, val title: String, val summary: String)

/** Whether a case weighs each voice alone or mixes them on one device. */
internal enum class Map3DAudioCaseKind(val rawValue: String) {
    VOICE("voice"),
    MIX("mix"),
}

/** One verification case: its voices and the exact text the engine prints for them. */
internal data class Map3DAudioVerificationCase(
    val id: String,
    val scenarioID: String,
    val kind: Map3DAudioCaseKind,
    /** The device of a [Map3DAudioCaseKind.MIX] case; `null` for a voice case. */
    val deviceTier: Map3DAudioDeviceTier?,
    val voices: List<String>,
    val expected: List<String>,
)

/** The contract's values, scenarios and verification cases. */
internal object Map3DAudioSpatialMixRegistry {
    // region Constants

    /** Full loudness; every gain is capped here. */
    const val GAIN_CEILING_PERMILLE = 1_000

    /** -60.0 dB: the attenuation reported for silence. */
    const val SILENCE_DECI_DB = -600

    /** Added to a train's motor and rolling sound on a steel bridge. */
    const val BRIDGE_RESONANCE_BOOST_PERMILLE = 200

    /** Low-pass cutoff in the open with nothing in the way. */
    const val OPEN_AIR_LOW_PASS_HZ = 18_000

    /** Taken off the cutoff by each building on the line of sight. */
    const val OCCLUSION_STEP_HZ = 2_500

    /** The lowest cutoff buildings can bring. */
    const val OCCLUSION_FLOOR_HZ = 2_200

    /** Cutoff when one of source and camera is in a tunnel or underground and the other is not. */
    const val MUFFLED_LOW_PASS_HZ = 1_200

    /** Gain factor for the same case. */
    const val MUFFLED_GAIN_PERMILLE = 350

    /** Cutoff when source and camera are both in a tunnel or an underground station. */
    const val ENCLOSED_LOW_PASS_HZ = 6_500

    /** Reverb when source and camera are both enclosed. */
    const val ENCLOSED_REVERB_WET_PERMILLE = 450

    /** The followed train's motor and rolling sound rank here. */
    const val FOLLOWED_TRAIN_PRIORITY = 75

    /** A chime, announcement or horn this loud ducks the ambience and the music. */
    const val DUCK_TRIGGER_PERMILLE = 500

    /** What the ambience and the music are multiplied by while ducked. */
    const val DUCK_GAIN_PERMILLE = 650

    // endregion

    // region Tables; the first three in the order of their enums, which the lookups rely on

    val sources: List<Map3DAudioSourceProfile> = listOf(
        Map3DAudioSourceProfile(Map3DAudioSourceCategory.TRACTION_MOTOR, refDistanceM = 20, maxAudibleDistanceM = 600, minSpeedKmh = 0, fullSpeedKmh = 160, stationaryFloorPermille = 150, rolloff = Map3DAudioRolloff.INVERSE, priority = 55),
        Map3DAudioSourceProfile(Map3DAudioSourceCategory.RAIL_JOINT_ROLL, refDistanceM = 15, maxAudibleDistanceM = 500, minSpeedKmh = 3, fullSpeedKmh = 130, stationaryFloorPermille = 0, rolloff = Map3DAudioRolloff.INVERSE, priority = 45),
        Map3DAudioSourceProfile(Map3DAudioSourceCategory.CROSSING_BELL, refDistanceM = 10, maxAudibleDistanceM = 250, minSpeedKmh = 0, fullSpeedKmh = 0, stationaryFloorPermille = 0, rolloff = Map3DAudioRolloff.LINEAR, priority = 80),
        Map3DAudioSourceProfile(Map3DAudioSourceCategory.STATION_CHIME_TTS, refDistanceM = 30, maxAudibleDistanceM = 200, minSpeedKmh = 0, fullSpeedKmh = 0, stationaryFloorPermille = 0, rolloff = Map3DAudioRolloff.LINEAR, priority = 90),
        Map3DAudioSourceProfile(Map3DAudioSourceCategory.HORN_WHISTLE, refDistanceM = 50, maxAudibleDistanceM = 2_000, minSpeedKmh = 0, fullSpeedKmh = 0, stationaryFloorPermille = 0, rolloff = Map3DAudioRolloff.INVERSE, priority = 100),
        Map3DAudioSourceProfile(Map3DAudioSourceCategory.AMBIENT_CITY_NATURE, refDistanceM = 100, maxAudibleDistanceM = 800, minSpeedKmh = 0, fullSpeedKmh = 0, stationaryFloorPermille = 0, rolloff = Map3DAudioRolloff.LINEAR, priority = 20),
    )

    val environments: List<Map3DAcousticEnvironmentProfile> = listOf(
        Map3DAcousticEnvironmentProfile(Map3DAcousticEnvironment.OPEN_AIR, isEnclosed = false, openReverbWetPermille = 0),
        Map3DAcousticEnvironmentProfile(Map3DAcousticEnvironment.INSIDE_TUNNEL, isEnclosed = true, openReverbWetPermille = 0),
        Map3DAcousticEnvironmentProfile(Map3DAcousticEnvironment.STEEL_BRIDGE, isEnclosed = false, openReverbWetPermille = 0),
        Map3DAcousticEnvironmentProfile(Map3DAcousticEnvironment.UNDERGROUND_STATION, isEnclosed = true, openReverbWetPermille = 0),
        Map3DAcousticEnvironmentProfile(Map3DAcousticEnvironment.URBAN_CANYON, isEnclosed = false, openReverbWetPermille = 150),
    )

    val deviceQuotas: List<Map3DAudioDeviceQuota> = listOf(
        Map3DAudioDeviceQuota(Map3DAudioDeviceTier.GB4, maxActiveVoices = 12),
        Map3DAudioDeviceQuota(Map3DAudioDeviceTier.GB6, maxActiveVoices = 18),
        Map3DAudioDeviceQuota(Map3DAudioDeviceTier.GB8, maxActiveVoices = 24),
        Map3DAudioDeviceQuota(Map3DAudioDeviceTier.GB12_PLUS, maxActiveVoices = 32),
    )

    /** round(1,000,000 × 10^(−k/20)) for k = 0 to 60 dB: gain in parts per million at each whole decibel. */
    val decibelTablePpm: List<Int> = listOf(
        1_000_000, 891_251, 794_328, 707_946, 630_957, 562_341, 501_187, 446_684, 398_107, 354_813,
        316_228, 281_838, 251_189, 223_872, 199_526, 177_828, 158_489, 141_254, 125_893, 112_202,
        100_000, 89_125, 79_433, 70_795, 63_096, 56_234, 50_119, 44_668, 39_811, 35_481,
        31_623, 28_184, 25_119, 22_387, 19_953, 17_783, 15_849, 14_125, 12_589, 11_220,
        10_000, 8_913, 7_943, 7_079, 6_310, 5_623, 5_012, 4_467, 3_981, 3_548,
        3_162, 2_818, 2_512, 2_239, 1_995, 1_778, 1_585, 1_413, 1_259, 1_122,
        1_000,
    )

    // endregion

    // region Named values, scenarios and verification cases

    val tunables: List<Map3DAudioTunable> = listOf(
        Map3DAudioTunable("gainCeilingPermille", 1_000, "permille", Map3DAudioValueBasis.EXACT_MATH, "Full scale of every gain."),
        Map3DAudioTunable("silenceDeciDb", -600, "deciDb", Map3DAudioValueBasis.EXACT_MATH, "Bottom of the 0 to 60 dB table, reported for silence."),
        Map3DAudioTunable("tractionMotor.refDistanceM", 20, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Motor at full loudness within one car length."),
        Map3DAudioTunable("tractionMotor.maxAudibleDistanceM", 600, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Motor whine gone beyond 600 m."),
        Map3DAudioTunable("tractionMotor.minSpeedKmh", 0, "kmh", Map3DAudioValueBasis.GAME_DEFAULT, "The motor never goes fully quiet: auxiliary power at rest."),
        Map3DAudioTunable("tractionMotor.fullSpeedKmh", 160, "kmh", Map3DAudioValueBasis.GAME_DEFAULT, "Motor at full loudness from 160 km/h."),
        Map3DAudioTunable("tractionMotor.stationaryFloorPermille", 150, "permille", Map3DAudioValueBasis.GAME_DEFAULT, "Auxiliary power and compressor hum of a stopped train."),
        Map3DAudioTunable("tractionMotor.priority", 55, "rank", Map3DAudioValueBasis.GAME_DEFAULT, "Other trains' motors."),
        Map3DAudioTunable("railJointRoll.refDistanceM", 15, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Wheel and joint sound at full loudness beside the track."),
        Map3DAudioTunable("railJointRoll.maxAudibleDistanceM", 500, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Rolling sound gone beyond 500 m."),
        Map3DAudioTunable("railJointRoll.minSpeedKmh", 3, "kmh", Map3DAudioValueBasis.GAME_DEFAULT, "No rolling sound below walking pace."),
        Map3DAudioTunable("railJointRoll.fullSpeedKmh", 130, "kmh", Map3DAudioValueBasis.GAME_DEFAULT, "Rolling sound at full loudness from 130 km/h."),
        Map3DAudioTunable("railJointRoll.stationaryFloorPermille", 0, "permille", Map3DAudioValueBasis.GAME_DEFAULT, "Nothing rolls at rest."),
        Map3DAudioTunable("railJointRoll.priority", 45, "rank", Map3DAudioValueBasis.GAME_DEFAULT, "Other trains' rolling sound."),
        Map3DAudioTunable("crossingBell.refDistanceM", 10, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Bell at full loudness at the gate."),
        Map3DAudioTunable("crossingBell.maxAudibleDistanceM", 250, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Bell gone beyond 250 m."),
        Map3DAudioTunable("crossingBell.priority", 80, "rank", Map3DAudioValueBasis.GAME_DEFAULT, "Safety sound, above any train."),
        Map3DAudioTunable("stationChimeTTS.refDistanceM", 30, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Melody or announcement at full loudness on the platform."),
        Map3DAudioTunable("stationChimeTTS.maxAudibleDistanceM", 200, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Platform speakers gone beyond 200 m."),
        Map3DAudioTunable("stationChimeTTS.priority", 90, "rank", Map3DAudioValueBasis.GAME_DEFAULT, "Platform melody and announcement."),
        Map3DAudioTunable("hornWhistle.refDistanceM", 50, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Horn at full loudness within 50 m."),
        Map3DAudioTunable("hornWhistle.maxAudibleDistanceM", 2_000, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Horn gone beyond 2 km."),
        Map3DAudioTunable("hornWhistle.priority", 100, "rank", Map3DAudioValueBasis.GAME_DEFAULT, "Highest: a horn is never dropped for another sound."),
        Map3DAudioTunable("ambientCityNature.refDistanceM", 100, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Ambience bed at full loudness within 100 m."),
        Map3DAudioTunable("ambientCityNature.maxAudibleDistanceM", 800, "m", Map3DAudioValueBasis.GAME_DEFAULT, "Ambience bed gone beyond 800 m."),
        Map3DAudioTunable("ambientCityNature.priority", 20, "rank", Map3DAudioValueBasis.GAME_DEFAULT, "Lowest: dropped first."),
        Map3DAudioTunable("followedTrainPriority", 75, "rank", Map3DAudioValueBasis.GAME_DEFAULT, "The followed train's motor and rolling sound."),
        Map3DAudioTunable("bridgeResonanceBoostPermille", 200, "permille", Map3DAudioValueBasis.GAME_DEFAULT, "Steel bridge rumble added to motor and rolling sound."),
        Map3DAudioTunable("openAirLowPassHz", 18_000, "Hz", Map3DAudioValueBasis.GAME_DEFAULT, "Nothing in the way."),
        Map3DAudioTunable("occlusionStepHz", 2_500, "Hz", Map3DAudioValueBasis.GAME_DEFAULT, "Each building on the line of sight."),
        Map3DAudioTunable("occlusionFloorHz", 2_200, "Hz", Map3DAudioValueBasis.GAME_DEFAULT, "Buildings never bring the cutoff lower."),
        Map3DAudioTunable("muffledLowPassHz", 1_200, "Hz", Map3DAudioValueBasis.GAME_DEFAULT, "A train in a tunnel heard from outside, or the reverse."),
        Map3DAudioTunable("muffledGainPermille", 350, "permille", Map3DAudioValueBasis.GAME_DEFAULT, "The same case's loss of loudness."),
        Map3DAudioTunable("enclosedLowPassHz", 6_500, "Hz", Map3DAudioValueBasis.GAME_DEFAULT, "Train and camera in the same tunnel or underground station."),
        Map3DAudioTunable("enclosedReverbWetPermille", 450, "permille", Map3DAudioValueBasis.GAME_DEFAULT, "The same case's reverb."),
        Map3DAudioTunable("urbanCanyon.openReverbWetPermille", 150, "permille", Map3DAudioValueBasis.GAME_DEFAULT, "Reflections between high-rises."),
        Map3DAudioTunable("duckTriggerPermille", 500, "permille", Map3DAudioValueBasis.GAME_DEFAULT, "A chime, announcement or horn this loud ducks the bed."),
        Map3DAudioTunable("duckGainPermille", 650, "permille", Map3DAudioValueBasis.GAME_DEFAULT, "Ambience and music at 650 permille while ducked."),
        Map3DAudioTunable("maxActiveVoices.gb4", 12, "voices", Map3DAudioValueBasis.GAME_DEFAULT, "4 GB devices."),
        Map3DAudioTunable("maxActiveVoices.gb6", 18, "voices", Map3DAudioValueBasis.GAME_DEFAULT, "6 GB devices."),
        Map3DAudioTunable("maxActiveVoices.gb8", 24, "voices", Map3DAudioValueBasis.GAME_DEFAULT, "8 GB devices."),
        Map3DAudioTunable("maxActiveVoices.gb12Plus", 32, "voices", Map3DAudioValueBasis.GAME_DEFAULT, "12 GB and larger devices."),
    )

    val scenarios: List<Map3DAudioScenario> = listOf(
        Map3DAudioScenario("tokyo-shinjuku-rush", "jp-tokyo", "東京新宿尖峰：36 個聲源搶 4 GB 舊機的 12 聲道", "Departure melody, the followed train and the nearest crossing keep their voices; distant rolling sound and the city bed are dropped."),
        Map3DAudioScenario("taitung-sanli-tunnel", "taiwan", "臺東線山里隧道：列車進洞、鏡頭在洞外", "The train is muffled to 1,200 Hz and 350 permille while the camera waits at the portal."),
        Map3DAudioScenario("taipei-metro-underground", "taiwan", "台北捷運板南線地下月台", "Train and camera share the underground platform: 450 permille reverb, 6,500 Hz."),
        Map3DAudioScenario("osaka-subway-underground", "jp-kansai", "大阪地下鐵御堂筋線地下月台的發車旋律", "The platform melody rings in the underground hall with the same reverb."),
        Map3DAudioScenario("river-steel-truss-bridge", "taiwan", "跨河鋼桁橋：輪軌與馬達轟鳴", "Rolling and motor sound gain 200 permille on the steel bridge, capped at 1,000; a bell on the bridge does not."),
        Map3DAudioScenario("taiwan-level-crossing-wait", "taiwan", "平交道停等警鈴", "The bell fades straight down from the gate and is silent at its last audible metre."),
        Map3DAudioScenario("taiwan-station-stopped-train", "taiwan", "站內靜止列車 0 km/h", "Wheels are silent at rest; the motor keeps its 150 permille auxiliary hum."),
        Map3DAudioScenario("hongkong-urban-canyon", "hongkong", "香港旺角高樓峽谷：東鐵線隔著大樓", "Three buildings bring the cutoff to 10,500 Hz; eight or more reach the 2,200 Hz floor."),
        Map3DAudioScenario("taipei-main-tts-duck", "taiwan", "台北車站地下月台到站廣播觸發閃避", "An announcement at 500 permille ducks the hall ambience and the music to 650 permille."),
        Map3DAudioScenario("fukuoka-seaside-chime", "fukuoka", "香椎線海之中道：海風與遠處旋律", "A melody and a horn just under 500 permille leave the sea wind and the music untouched."),
        Map3DAudioScenario("rovaniemi-snowfield-horn", "rovaniemi", "羅瓦涅米雪原：兩公里外的鳴笛", "A horn is still heard at 2,000 m and silent one metre further."),
        Map3DAudioScenario("kansai-gb6-junction", "jp-kansai", "京都近郊平交道群：6 GB 裝置的同級破平", "Four bells at the same distance and the followed train's two sounds are ordered by id when voices run out."),
    )

    val verificationCases: List<Map3DAudioVerificationCase> = listOf(
        Map3DAudioVerificationCase(
            id = "C01-shinjuku-gb4-36-voices",
            scenarioID = "tokyo-shinjuku-rush",
            kind = Map3DAudioCaseKind.MIX,
            deviceTier = Map3DAudioDeviceTier.GB4,
            voices = listOf(
                "chime-shinjuku-p14|stationChimeTTS|20|0|openAir|urbanCanyon|0|0",
                "follow-e235-motor|tractionMotor|18|35|openAir|urbanCanyon|0|1",
                "follow-e235-rail|railJointRoll|18|35|openAir|urbanCanyon|0|1",
                "xing-okubo-1|crossingBell|90|0|openAir|urbanCanyon|1|0",
                "xing-far-2|crossingBell|320|0|openAir|urbanCanyon|2|0",
                "xing-far-3|crossingBell|410|0|openAir|urbanCanyon|2|0",
                "chuo-rapid-01-motor|tractionMotor|40|45|openAir|urbanCanyon|0|0",
                "chuo-rapid-02-motor|tractionMotor|55|30|openAir|urbanCanyon|0|0",
                "sobu-local-03-motor|tractionMotor|70|60|openAir|urbanCanyon|0|0",
                "yamanote-05-motor|tractionMotor|70|60|openAir|urbanCanyon|0|0",
                "yamanote-04-motor|tractionMotor|95|25|openAir|urbanCanyon|0|0",
                "saikyo-06-motor|tractionMotor|130|70|openAir|urbanCanyon|1|0",
                "shonan-07-motor|tractionMotor|180|40|openAir|urbanCanyon|1|0",
                "odakyu-08-motor|tractionMotor|240|80|openAir|urbanCanyon|1|0",
                "keio-09-motor|tractionMotor|330|90|openAir|urbanCanyon|1|0",
                "marunouchi-10-motor|tractionMotor|450|65|openAir|urbanCanyon|1|0",
                "chuo-rapid-01-rail|railJointRoll|30|45|openAir|urbanCanyon|0|0",
                "chuo-rapid-02-rail|railJointRoll|45|30|openAir|urbanCanyon|0|0",
                "sobu-local-03-rail|railJointRoll|60|60|openAir|urbanCanyon|0|0",
                "yamanote-05-rail|railJointRoll|85|60|openAir|urbanCanyon|0|0",
                "yamanote-04-rail|railJointRoll|110|25|openAir|urbanCanyon|1|0",
                "saikyo-06-rail|railJointRoll|150|70|openAir|urbanCanyon|1|0",
                "shonan-07-rail|railJointRoll|210|40|openAir|urbanCanyon|1|0",
                "odakyu-08-rail|railJointRoll|280|80|openAir|urbanCanyon|1|0",
                "keio-09-rail|railJointRoll|360|90|openAir|urbanCanyon|1|0",
                "marunouchi-10-rail|railJointRoll|480|65|openAir|urbanCanyon|1|0",
                "ambient-shinjuku-01|ambientCityNature|120|0|urbanCanyon|urbanCanyon|1|0",
                "ambient-shinjuku-02|ambientCityNature|160|0|urbanCanyon|urbanCanyon|2|0",
                "ambient-shinjuku-03|ambientCityNature|200|0|urbanCanyon|urbanCanyon|0|0",
                "ambient-shinjuku-04|ambientCityNature|260|0|urbanCanyon|urbanCanyon|1|0",
                "ambient-shinjuku-05|ambientCityNature|320|0|urbanCanyon|urbanCanyon|2|0",
                "ambient-shinjuku-06|ambientCityNature|400|0|urbanCanyon|urbanCanyon|0|0",
                "ambient-shinjuku-07|ambientCityNature|480|0|urbanCanyon|urbanCanyon|1|0",
                "ambient-shinjuku-08|ambientCityNature|560|0|urbanCanyon|urbanCanyon|2|0",
                "ambient-shinjuku-09|ambientCityNature|640|0|urbanCanyon|urbanCanyon|0|0",
                "ambient-shinjuku-10|ambientCityNature|720|0|urbanCanyon|urbanCanyon|1|0",
            ),
            expected = listOf(
                "mix tier=gb4 max=12 voices=36 audible=34 silent=2 active=12 culled=22 duck=on bgm=650‰",
                "#01 p=90 chime-shinjuku-p14 stationChimeTTS d=20m gain=1000‰ att=0.0dB lp=18000Hz wet=150‰",
                "#02 p=80 xing-okubo-1 crossingBell d=90m gain=666‰ att=-3.5dB lp=15500Hz wet=150‰",
                "#03 p=75 follow-e235-motor tractionMotor d=18m gain=335‰ att=-9.5dB lp=18000Hz wet=150‰",
                "#04 p=75 follow-e235-rail railJointRoll d=18m gain=224‰ att=-12.9dB lp=18000Hz wet=150‰",
                "#05 p=55 chuo-rapid-01-motor tractionMotor d=40m gain=194‰ att=-14.2dB lp=18000Hz wet=150‰",
                "#06 p=55 chuo-rapid-02-motor tractionMotor d=55m gain=112‰ att=-19.0dB lp=18000Hz wet=150‰",
                "#07 p=55 sobu-local-03-motor tractionMotor d=70m gain=133‰ att=-17.5dB lp=18000Hz wet=150‰",
                "#08 p=55 yamanote-05-motor tractionMotor d=70m gain=133‰ att=-17.5dB lp=18000Hz wet=150‰",
                "#09 p=55 yamanote-04-motor tractionMotor d=95m gain=59‰ att=-24.5dB lp=18000Hz wet=150‰",
                "#10 p=55 saikyo-06-motor tractionMotor d=130m gain=79‰ att=-22.0dB lp=15500Hz wet=150‰",
                "#11 p=55 shonan-07-motor tractionMotor d=180m gain=40‰ att=-27.9dB lp=15500Hz wet=150‰",
                "#12 p=55 odakyu-08-motor tractionMotor d=240m gain=47‰ att=-26.5dB lp=15500Hz wet=150‰",
                "culled=keio-09-motor,marunouchi-10-motor,chuo-rapid-01-rail,chuo-rapid-02-rail,sobu-local-03-rail,yamanote-05-rail,yamanote-04-rail,saikyo-06-rail,shonan-07-rail,odakyu-08-rail,keio-09-rail,marunouchi-10-rail,ambient-shinjuku-01,ambient-shinjuku-02,ambient-shinjuku-03,ambient-shinjuku-04,ambient-shinjuku-05,ambient-shinjuku-06,ambient-shinjuku-07,ambient-shinjuku-08,ambient-shinjuku-09,ambient-shinjuku-10",
                "silent=xing-far-2,xing-far-3",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C02-sanli-tunnel-muffled",
            scenarioID = "taitung-sanli-tunnel",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "sanli-train-motor|tractionMotor|80|90|insideTunnel|openAir|0|0",
                "sanli-train-rail|railJointRoll|80|90|insideTunnel|openAir|0|0",
            ),
            expected = listOf(
                "voice sanli-train-motor tractionMotor p=55 d=80m v=90kmh env=insideTunnel>openAir occ=0 dist=250‰ speed=628‰ bridge=+0‰ spatial=157‰ lp=1200Hz wet=0‰ occl=350‰ gain=54‰ att=-25.3dB",
                "voice sanli-train-rail railJointRoll p=45 d=80m v=90kmh env=insideTunnel>openAir occ=0 dist=187‰ speed=692‰ bridge=+0‰ spatial=129‰ lp=1200Hz wet=0‰ occl=350‰ gain=45‰ att=-26.9dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C03-taipei-metro-platform-reverb",
            scenarioID = "taipei-metro-underground",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "bannan-train-motor|tractionMotor|40|35|undergroundStation|undergroundStation|0|0",
                "bannan-train-rail|railJointRoll|40|35|undergroundStation|undergroundStation|0|0",
            ),
            expected = listOf(
                "voice bannan-train-motor tractionMotor p=55 d=40m v=35kmh env=undergroundStation>undergroundStation occ=0 dist=500‰ speed=335‰ bridge=+0‰ spatial=167‰ lp=6500Hz wet=450‰ occl=1000‰ gain=167‰ att=-15.5dB",
                "voice bannan-train-rail railJointRoll p=45 d=40m v=35kmh env=undergroundStation>undergroundStation occ=0 dist=375‰ speed=269‰ bridge=+0‰ spatial=100‰ lp=6500Hz wet=450‰ occl=1000‰ gain=100‰ att=-20.0dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C04-osaka-subway-chime-reverb",
            scenarioID = "osaka-subway-underground",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "midosuji-chime|stationChimeTTS|35|0|undergroundStation|undergroundStation|0|0",
            ),
            expected = listOf(
                "voice midosuji-chime stationChimeTTS p=90 d=35m v=0kmh env=undergroundStation>undergroundStation occ=0 dist=970‰ speed=1000‰ bridge=+0‰ spatial=970‰ lp=6500Hz wet=450‰ occl=1000‰ gain=970‰ att=-0.2dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C05-steel-bridge-capped",
            scenarioID = "river-steel-truss-bridge",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "bridge-near-rail|railJointRoll|10|130|steelBridge|openAir|0|0",
                "bridge-near-motor|tractionMotor|10|130|steelBridge|openAir|0|0",
            ),
            expected = listOf(
                "voice bridge-near-rail railJointRoll p=45 d=10m v=130kmh env=steelBridge>openAir occ=0 dist=1000‰ speed=1000‰ bridge=+200‰ spatial=1000‰ lp=18000Hz wet=0‰ occl=1000‰ gain=1000‰ att=0.0dB",
                "voice bridge-near-motor tractionMotor p=55 d=10m v=130kmh env=steelBridge>openAir occ=0 dist=1000‰ speed=840‰ bridge=+200‰ spatial=1000‰ lp=18000Hz wet=0‰ occl=1000‰ gain=1000‰ att=0.0dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C06-steel-bridge-boost",
            scenarioID = "river-steel-truss-bridge",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "bridge-far-rail|railJointRoll|60|100|steelBridge|openAir|0|0",
                "bridge-bell|crossingBell|60|0|steelBridge|openAir|0|0",
            ),
            expected = listOf(
                "voice bridge-far-rail railJointRoll p=45 d=60m v=100kmh env=steelBridge>openAir occ=0 dist=250‰ speed=769‰ bridge=+200‰ spatial=392‰ lp=18000Hz wet=0‰ occl=1000‰ gain=392‰ att=-8.1dB",
                "voice bridge-bell crossingBell p=80 d=60m v=0kmh env=steelBridge>openAir occ=0 dist=791‰ speed=1000‰ bridge=+0‰ spatial=791‰ lp=18000Hz wet=0‰ occl=1000‰ gain=791‰ att=-2.0dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C07-level-crossing-wait",
            scenarioID = "taiwan-level-crossing-wait",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "xing-wait-bell|crossingBell|40|0|openAir|openAir|0|0",
                "xing-edge-bell|crossingBell|250|0|openAir|openAir|0|0",
            ),
            expected = listOf(
                "voice xing-wait-bell crossingBell p=80 d=40m v=0kmh env=openAir>openAir occ=0 dist=875‰ speed=1000‰ bridge=+0‰ spatial=875‰ lp=18000Hz wet=0‰ occl=1000‰ gain=875‰ att=-1.1dB",
                "voice xing-edge-bell crossingBell p=80 d=250m v=0kmh env=openAir>openAir occ=0 dist=0‰ speed=1000‰ bridge=+0‰ spatial=0‰ lp=18000Hz wet=0‰ occl=1000‰ gain=0‰ att=-60.0dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C08-stopped-train-rail-zero",
            scenarioID = "taiwan-station-stopped-train",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "stopped-emu-rail|railJointRoll|12|0|openAir|openAir|0|0",
            ),
            expected = listOf(
                "voice stopped-emu-rail railJointRoll p=45 d=12m v=0kmh env=openAir>openAir occ=0 dist=1000‰ speed=0‰ bridge=+0‰ spatial=0‰ lp=18000Hz wet=0‰ occl=1000‰ gain=0‰ att=-60.0dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C09-stopped-train-motor-aux",
            scenarioID = "taiwan-station-stopped-train",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "stopped-emu-motor|tractionMotor|12|0|openAir|openAir|0|0",
            ),
            expected = listOf(
                "voice stopped-emu-motor tractionMotor p=55 d=12m v=0kmh env=openAir>openAir occ=0 dist=1000‰ speed=150‰ bridge=+0‰ spatial=150‰ lp=18000Hz wet=0‰ occl=1000‰ gain=150‰ att=-16.4dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C10-hongkong-canyon-3-buildings",
            scenarioID = "hongkong-urban-canyon",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "hk-eastrail-motor|tractionMotor|120|60|openAir|urbanCanyon|3|0",
            ),
            expected = listOf(
                "voice hk-eastrail-motor tractionMotor p=55 d=120m v=60kmh env=openAir>urbanCanyon occ=3 dist=166‰ speed=468‰ bridge=+0‰ spatial=77‰ lp=10500Hz wet=150‰ occl=1000‰ gain=77‰ att=-22.2dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C11-hongkong-canyon-floor",
            scenarioID = "hongkong-urban-canyon",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "hk-eastrail-horn|hornWhistle|400|0|openAir|urbanCanyon|8|0",
            ),
            expected = listOf(
                "voice hk-eastrail-horn hornWhistle p=100 d=400m v=0kmh env=openAir>urbanCanyon occ=8 dist=125‰ speed=1000‰ bridge=+0‰ spatial=125‰ lp=2200Hz wet=150‰ occl=1000‰ gain=125‰ att=-18.0dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C12-taipei-tts-duck-on",
            scenarioID = "taipei-main-tts-duck",
            kind = Map3DAudioCaseKind.MIX,
            deviceTier = Map3DAudioDeviceTier.GB4,
            voices = listOf(
                "tts-taipei-b1|stationChimeTTS|115|0|undergroundStation|undergroundStation|0|0",
                "ambient-taipei-hall|ambientCityNature|300|0|undergroundStation|undergroundStation|0|0",
                "tra-emu-motor|tractionMotor|60|0|undergroundStation|undergroundStation|0|0",
                "tra-emu-rail|railJointRoll|60|0|undergroundStation|undergroundStation|0|0",
            ),
            expected = listOf(
                "mix tier=gb4 max=12 voices=4 audible=3 silent=1 active=3 culled=0 duck=on bgm=650‰",
                "#01 p=90 tts-taipei-b1 stationChimeTTS d=115m gain=500‰ att=-6.0dB lp=6500Hz wet=450‰",
                "#02 p=55 tra-emu-motor tractionMotor d=60m gain=49‰ att=-26.2dB lp=6500Hz wet=450‰",
                "#03 p=20 ambient-taipei-hall ambientCityNature d=300m gain=464‰ att=-6.6dB lp=6500Hz wet=450‰",
                "culled=-",
                "silent=tra-emu-rail",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C13-fukuoka-seaside-duck-off",
            scenarioID = "fukuoka-seaside-chime",
            kind = Map3DAudioCaseKind.MIX,
            deviceTier = Map3DAudioDeviceTier.GB6,
            voices = listOf(
                "chime-uminonakamichi|stationChimeTTS|116|0|openAir|openAir|0|0",
                "horn-kashii-dmu|hornWhistle|101|0|openAir|openAir|0|0",
                "ambient-sea-breeze|ambientCityNature|250|0|openAir|openAir|0|0",
            ),
            expected = listOf(
                "mix tier=gb6 max=18 voices=3 audible=3 silent=0 active=3 culled=0 duck=off bgm=1000‰",
                "#01 p=100 horn-kashii-dmu hornWhistle d=101m gain=495‰ att=-6.1dB lp=18000Hz wet=0‰",
                "#02 p=90 chime-uminonakamichi stationChimeTTS d=116m gain=494‰ att=-6.1dB lp=18000Hz wet=0‰",
                "#03 p=20 ambient-sea-breeze ambientCityNature d=250m gain=785‰ att=-2.1dB lp=18000Hz wet=0‰",
                "culled=-",
                "silent=-",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C14-rovaniemi-horn-far",
            scenarioID = "rovaniemi-snowfield-horn",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "rovaniemi-ic-horn|hornWhistle|1800|0|openAir|openAir|0|0",
                "rovaniemi-snow-wind|ambientCityNature|150|0|openAir|openAir|0|0",
            ),
            expected = listOf(
                "voice rovaniemi-ic-horn hornWhistle p=100 d=1800m v=0kmh env=openAir>openAir occ=0 dist=27‰ speed=1000‰ bridge=+0‰ spatial=27‰ lp=18000Hz wet=0‰ occl=1000‰ gain=27‰ att=-31.3dB",
                "voice rovaniemi-snow-wind ambientCityNature p=20 d=150m v=0kmh env=openAir>openAir occ=0 dist=928‰ speed=1000‰ bridge=+0‰ spatial=928‰ lp=18000Hz wet=0‰ occl=1000‰ gain=928‰ att=-0.6dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C15-horn-beyond-max-silent",
            scenarioID = "rovaniemi-snowfield-horn",
            kind = Map3DAudioCaseKind.VOICE,
            deviceTier = null,
            voices = listOf(
                "rovaniemi-edge-horn|hornWhistle|2000|0|openAir|openAir|0|0",
                "rovaniemi-far-horn|hornWhistle|2001|0|openAir|openAir|0|0",
            ),
            expected = listOf(
                "voice rovaniemi-edge-horn hornWhistle p=100 d=2000m v=0kmh env=openAir>openAir occ=0 dist=25‰ speed=1000‰ bridge=+0‰ spatial=25‰ lp=18000Hz wet=0‰ occl=1000‰ gain=25‰ att=-32.0dB",
                "voice rovaniemi-far-horn hornWhistle p=100 d=2001m v=0kmh env=openAir>openAir occ=0 dist=0‰ speed=1000‰ bridge=+0‰ spatial=0‰ lp=18000Hz wet=0‰ occl=1000‰ gain=0‰ att=-60.0dB",
            ),
        ),
        Map3DAudioVerificationCase(
            id = "C16-kansai-gb6-tie-break",
            scenarioID = "kansai-gb6-junction",
            kind = Map3DAudioCaseKind.MIX,
            deviceTier = Map3DAudioDeviceTier.GB6,
            voices = listOf(
                "horn-kansai-limited|hornWhistle|300|80|openAir|openAir|0|0",
                "xing-kyoto-c|crossingBell|60|0|openAir|openAir|0|0",
                "xing-kyoto-a|crossingBell|60|0|openAir|openAir|0|0",
                "xing-kyoto-d|crossingBell|60|0|openAir|openAir|0|0",
                "xing-kyoto-b|crossingBell|60|0|openAir|openAir|0|0",
                "follow-kansai-rail|railJointRoll|25|60|openAir|openAir|0|1",
                "follow-kansai-motor|tractionMotor|25|60|openAir|openAir|0|1",
                "kansai-local-1-motor|tractionMotor|40|50|openAir|openAir|0|0",
                "kansai-local-2-motor|tractionMotor|80|70|openAir|openAir|0|0",
                "kansai-local-3-motor|tractionMotor|120|90|openAir|openAir|0|0",
                "kansai-local-4-motor|tractionMotor|160|40|openAir|openAir|0|0",
                "kansai-local-5-motor|tractionMotor|200|100|openAir|openAir|0|0",
                "kansai-local-1-rail|railJointRoll|35|50|openAir|openAir|0|0",
                "kansai-local-2-rail|railJointRoll|70|70|openAir|openAir|0|0",
                "kansai-local-3-rail|railJointRoll|140|90|openAir|openAir|0|0",
                "kansai-local-4-rail|railJointRoll|210|40|openAir|openAir|0|0",
                "ambient-kansai-1|ambientCityNature|150|0|openAir|openAir|0|0",
                "ambient-kansai-3|ambientCityNature|300|0|openAir|openAir|0|0",
                "ambient-kansai-2|ambientCityNature|300|0|openAir|openAir|0|0",
                "ambient-kansai-4|ambientCityNature|600|0|openAir|openAir|0|0",
            ),
            expected = listOf(
                "mix tier=gb6 max=18 voices=20 audible=20 silent=0 active=18 culled=2 duck=off bgm=1000‰",
                "#01 p=100 horn-kansai-limited hornWhistle d=300m gain=166‰ att=-15.6dB lp=18000Hz wet=0‰",
                "#02 p=80 xing-kyoto-a crossingBell d=60m gain=791‰ att=-2.0dB lp=18000Hz wet=0‰",
                "#03 p=80 xing-kyoto-b crossingBell d=60m gain=791‰ att=-2.0dB lp=18000Hz wet=0‰",
                "#04 p=80 xing-kyoto-c crossingBell d=60m gain=791‰ att=-2.0dB lp=18000Hz wet=0‰",
                "#05 p=80 xing-kyoto-d crossingBell d=60m gain=791‰ att=-2.0dB lp=18000Hz wet=0‰",
                "#06 p=75 follow-kansai-motor tractionMotor d=25m gain=374‰ att=-8.5dB lp=18000Hz wet=0‰",
                "#07 p=75 follow-kansai-rail railJointRoll d=25m gain=276‰ att=-11.1dB lp=18000Hz wet=0‰",
                "#08 p=55 kansai-local-1-motor tractionMotor d=40m gain=207‰ att=-13.6dB lp=18000Hz wet=0‰",
                "#09 p=55 kansai-local-2-motor tractionMotor d=80m gain=130‰ att=-17.7dB lp=18000Hz wet=0‰",
                "#10 p=55 kansai-local-3-motor tractionMotor d=120m gain=104‰ att=-19.6dB lp=18000Hz wet=0‰",
                "#11 p=55 kansai-local-4-motor tractionMotor d=160m gain=45‰ att=-26.9dB lp=18000Hz wet=0‰",
                "#12 p=55 kansai-local-5-motor tractionMotor d=200m gain=68‰ att=-23.3dB lp=18000Hz wet=0‰",
                "#13 p=45 kansai-local-1-rail railJointRoll d=35m gain=164‰ att=-15.7dB lp=18000Hz wet=0‰",
                "#14 p=45 kansai-local-2-rail railJointRoll d=70m gain=115‰ att=-18.7dB lp=18000Hz wet=0‰",
                "#15 p=45 kansai-local-3-rail railJointRoll d=140m gain=74‰ att=-22.6dB lp=18000Hz wet=0‰",
                "#16 p=45 kansai-local-4-rail railJointRoll d=210m gain=21‰ att=-33.5dB lp=18000Hz wet=0‰",
                "#17 p=20 ambient-kansai-1 ambientCityNature d=150m gain=928‰ att=-0.6dB lp=18000Hz wet=0‰",
                "#18 p=20 ambient-kansai-2 ambientCityNature d=300m gain=714‰ att=-2.9dB lp=18000Hz wet=0‰",
                "culled=ambient-kansai-3,ambient-kansai-4",
                "silent=-",
            ),
        ),
    )

    // endregion

    // region Lookups

    fun source(category: Map3DAudioSourceCategory): Map3DAudioSourceProfile = sources[category.ordinal]

    fun environment(environment: Map3DAcousticEnvironment): Map3DAcousticEnvironmentProfile = environments[environment.ordinal]

    fun maxActiveVoices(tier: Map3DAudioDeviceTier): Int = deviceQuotas[tier.ordinal].maxActiveVoices

    /** Every [Map3DAudioValueBasis.GAME_DEFAULT] value: waiting for binaural listening on devices. */
    val pendingItems: List<Map3DAudioTunable> get() = tunables.filter { it.basis == Map3DAudioValueBasis.GAME_DEFAULT }

    // endregion
}
