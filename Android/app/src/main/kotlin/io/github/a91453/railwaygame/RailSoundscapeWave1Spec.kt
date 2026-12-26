package io.github.a91453.railwaygame

/*
 * Decision 2264: 48 kHz railway soundscape Wave 1 mixing, distance attenuation,
 * cabin interior low-pass filtering, viaduct resonance, tunnel early reflection
 * & reverb decay, speed-of-sound propagation delay, and original copyright-free
 * pentatonic / chordal arrival chime pitch sequences, value by value identical
 * to iOS's (Sources/GamePresentation/RailSoundscapeWave1Spec.swift). The pure
 * stateless solver lives in RailSoundscapeWave1Engine.kt.
 *
 * Whole integers only (Long, Int, ULong): sample rate in Hz, distances in whole
 * metres, speeds in whole km/h, ratios in thousandths (Permille), cut-offs in
 * whole Hz, and times in whole milliseconds or 48 kHz samples. Zero
 * floating-point types appear anywhere in this contract. Nothing here touches
 * GameCore, saves (locked at v131), or any UI screen yet.
 *
 * RailSoundscapeWave1EngineTest reads the Swift files and holds this port to
 * them, so change the two together.
 */

/** The four rolling-stock acoustic classes modeled by Wave 1 soundscape mixing. */
internal enum class RailSoundscapeVehicleClass(
    val rawValue: String,
    val order: Int,
) {
    HIGH_SPEED_VIADUCT("high-speed-viaduct", 0),
    FREIGHT_DIESEL("freight-diesel", 1),
    COMMUTER_EMU("commuter-emu", 2),
    LIGHT_RAIL("light-rail", 3),
}

/** Camera acoustic listening perspectives. */
internal enum class RailSoundscapeCameraView(
    val rawValue: String,
    val order: Int,
    val isInterior: Boolean,
) {
    EXTERIOR_TRACKSIDE("exterior-trackside", 0, false),
    EXTERIOR_AERIAL("exterior-aerial", 1, false),
    CAB_INTERIOR("cab-interior", 2, true),
    PASSENGER_SALOON("passenger-saloon", 3, true),
}

/** Musical interval family for original copyright-free arrival chime sequences. */
internal enum class RailSoundscapeChimeScaleKind(
    val rawValue: String,
    val allowedSemitoneOffsets: List<Long>,
) {
    MAJOR_PENTATONIC("major-pentatonic", listOf(0L, 2L, 4L, 7L, 9L)),
    MAJOR_TRIAD("major-triad", listOf(0L, 4L, 7L)),
    OPEN_FIFTH("open-fifth", listOf(0L, 7L)),
    MAJOR_SEVENTH_CHORD("major-seventh-chord", listOf(0L, 4L, 7L, 11L)),
}

/** Acoustic profile for one rolling-stock class in the 48 kHz Wave 1 mixer. */
internal data class RailSoundscapeVehicleProfile(
    val vehicleClass: RailSoundscapeVehicleClass,
    val referenceSpeedKmh: Long,
    val rollingMinSpeedKmh: Long,
    val windOnsetSpeedKmh: Long,
    val idlePropulsionPermille: Long,
    val fullPropulsionPermille: Long,
    val rollingFloorPermille: Long,
    val rollingFullPermille: Long,
    val windShearFullPermille: Long,
    val viaductResonanceFullPermille: Long,
    val exteriorReferenceDistanceM: Long,
    val exteriorSilenceDistanceM: Long,
    val baseOpenAirLowPassHz: Long,
    val cabLowPassHz: Long,
    val saloonLowPassHz: Long,
    val defaultChimeID: String,
)

/** Per-track acoustic transmission factors (permille) for a camera view. */
internal data class RailSoundscapeCameraProfile(
    val cameraView: RailSoundscapeCameraView,
    val propulsionTransmissionPermille: Long,
    val railImpactTransmissionPermille: Long,
    val windShearTransmissionPermille: Long,
    val viaductTransmissionPermille: Long,
    val platformAmbienceTransmissionPermille: Long,
    val chimeTransmissionPermille: Long,
    val reverbTransmissionPermille: Long,
    val exteriorLowPassFactorPermille: Long,
)

/** One note in an original copyright-free arrival chime pitch sequence. */
internal data class RailSoundscapeChimeNote(
    val midiNote: Long,
    val onsetMs: Long,
    val durationMs: Long,
    val velocityPermille: Long,
)

/** An original, copyright-free pentatonic or chordal arrival chime motif. */
internal data class RailSoundscapeChimeSequence(
    val id: String,
    val vehicleClass: RailSoundscapeVehicleClass?,
    val scaleKind: RailSoundscapeChimeScaleKind,
    val rootMidiNote: Long,
    val notes: List<RailSoundscapeChimeNote>,
) {
    val totalDurationMs: Long
        get() = notes.fold(0L) { acc, note -> maxOf(acc, note.onsetMs + note.durationMs) }
}

/** Stateless input parameters for a single 48 kHz Wave 1 soundscape evaluation. */
internal data class RailSoundscapeFrameInput(
    val speedKmh: Long,
    val vehicleClass: RailSoundscapeVehicleClass,
    val cameraView: RailSoundscapeCameraView,
    val distanceM: Long,
    val inTunnel: Boolean = false,
    val onViaduct: Boolean = false,
    val atPlatform: Boolean = false,
)

/** Deterministic pure-integer output of the Wave 1 48 kHz soundscape solver. */
internal data class RailSoundscapeMixOutput(
    val vehicleClass: RailSoundscapeVehicleClass,
    val cameraView: RailSoundscapeCameraView,
    val effectiveSpeedKmh: Long,
    val effectiveDistanceM: Long,
    val isAudible: Boolean,
    val propulsionGainPermille: Long,
    val railImpactGainPermille: Long,
    val windShearGainPermille: Long,
    val viaductResonanceGainPermille: Long,
    val platformAmbienceGainPermille: Long,
    val arrivalChimeGainPermille: Long,
    val masterGainPermille: Long,
    val distanceAttenuationPermille: Long,
    val lowPassCutoffHz: Long,
    val reverbWetPermille: Long,
    val earlyReflectionDelayMs: Long,
    val earlyReflectionSamples48k: Long,
    val reverbDecayMs: Long,
    val propagationDelayMs: Long,
    val propagationDelaySamples48k: Long,
    val activeChimeID: String?,
)

/** Sample-accurate 48 kHz schedule entry for one original arrival chime note. */
internal data class RailSoundscapeChimeEvent48k(
    val midiNote: Long,
    val frequencyHz: Long,
    val startSample48k: Long,
    val durationSamples48k: Long,
    val velocityPermille: Long,
)

/** One of the sixteen cross-platform verification cases pinned by FNV-1a 64. */
internal data class RailSoundscapeStandardCase(
    val id: String,
    val input: RailSoundscapeFrameInput,
    val expected: String,
    val digest: ULong,
)

/** All Wave 1 48 kHz soundscape constants, profiles, original chimes, and pinned verification cases. */
internal object RailSoundscapeWave1Spec {
    // 48 kHz Baseline & Acoustic Constants
    const val CONTRACT_VERSION: Long = 1L
    const val SAMPLE_RATE_HZ: Long = 48_000L
    const val NYQUIST_HZ: Long = 24_000L
    const val SAMPLES_PER_MS: Long = 48L
    const val FRAME_BLOCK_SAMPLES: Long = 480L
    const val FRAME_BLOCK_DURATION_MS: Long = 10L
    const val PERMILLE_SCALE: Long = 1_000L
    const val SPEED_OF_SOUND_MPS: Long = 343L
    const val MAX_SPEED_KMH: Long = 400L
    const val MAX_DISTANCE_M: Long = 5_000L
    const val SILENCE_GAIN_FLOOR_PERMILLE: Long = 15L
    const val LOW_PASS_MIN_HZ: Long = 800L
    const val LOW_PASS_MAX_HZ: Long = 20_000L
    const val AIR_ABSORPTION_HZ_PER_METER: Long = 6L
    const val AIR_ABSORPTION_MIN_LOW_PASS_HZ: Long = 6_500L

    const val VIADUCT_REVERB_WET_PERMILLE: Long = 80L
    const val VIADUCT_EARLY_REFLECTION_MS: Long = 8L
    const val VIADUCT_REVERB_DECAY_MS: Long = 180L

    const val PLATFORM_AMBIENCE_BASE_PERMILLE: Long = 520L
    const val PLATFORM_REFERENCE_DISTANCE_M: Long = 20L
    const val PLATFORM_SILENCE_DISTANCE_M: Long = 250L
    const val PLATFORM_REVERB_WET_PERMILLE: Long = 180L
    const val PLATFORM_EARLY_REFLECTION_MS: Long = 12L
    const val PLATFORM_REVERB_DECAY_MS: Long = 420L

    const val TUNNEL_TRACKSIDE_LOW_PASS_HZ: Long = 6_200L
    const val TUNNEL_TRACKSIDE_REVERB_WET_PERMILLE: Long = 680L
    const val TUNNEL_EARLY_REFLECTION_MS: Long = 18L
    const val TUNNEL_REVERB_DECAY_MS: Long = 1_450L

    const val UNDERGROUND_PLATFORM_EARLY_REFLECTION_MS: Long = 24L
    const val UNDERGROUND_PLATFORM_REVERB_DECAY_MS: Long = 1_800L
    const val UNDERGROUND_PLATFORM_REVERB_WET_PERMILLE: Long = 740L

    const val TUNNEL_INTERIOR_LOW_PASS_FACTOR_PERMILLE: Long = 850L
    const val TUNNEL_ROLLING_BOOST_PERMILLE: Long = 1_180L
    const val TUNNEL_WIND_BOOST_PERMILLE: Long = 1_250L

    const val TUNNEL_AERIAL_MUFFLE_GAIN_PERMILLE: Long = 320L
    const val TUNNEL_AERIAL_MUFFLE_LOW_PASS_HZ: Long = 1_200L
    const val TUNNEL_AERIAL_REVERB_WET_PERMILLE: Long = 120L
    const val TUNNEL_AERIAL_EARLY_REFLECTION_MS: Long = 28L
    const val TUNNEL_AERIAL_REVERB_DECAY_MS: Long = 900L

    const val CHIME_FULL_MAX_SPEED_KMH: Long = 40L
    const val CHIME_FADE_OUT_SPEED_KMH: Long = 60L
    const val CHIME_BASE_GAIN_PERMILLE: Long = 820L
    const val MAX_CHIME_DURATION_MS: Long = 2_500L

    const val MIDI_MIN_NOTE: Long = 48L
    const val MIDI_MAX_NOTE: Long = 96L

    const val FNV_OFFSET_BASIS: ULong = 0xcbf29ce484222325uL
    const val FNV_PRIME: ULong = 0x00000100000001b3uL
    const val STANDARD_CASES_CORPUS_DIGEST: ULong = 0x5ed520b929c7f525uL

    /** Nearest whole-hertz frequency for MIDI pitches 48 (C3) through 96 (C7) at A4 = 440 Hz. */
    val midiFrequenciesHz: List<Long> = listOf(
        131L, 139L, 147L, 156L, 165L, 175L, 185L, 196L, 208L, 220L, 233L, 247L,
        262L, 277L, 294L, 311L, 330L, 349L, 370L, 392L, 415L, 440L, 466L, 494L,
        523L, 554L, 587L, 622L, 659L, 698L, 740L, 784L, 831L, 880L, 932L, 988L,
        1_047L, 1_109L, 1_175L, 1_245L, 1_319L, 1_397L, 1_480L, 1_568L, 1_661L, 1_760L, 1_865L, 1_976L,
        2_093L,
    )

    fun midiFrequencyHz(midiNote: Long): Long? {
        if (midiNote < MIDI_MIN_NOTE || midiNote > MIDI_MAX_NOTE) return null
        return midiFrequenciesHz[(midiNote - MIDI_MIN_NOTE).toInt()]
    }

    val vehicleProfiles: List<RailSoundscapeVehicleProfile> = listOf(
        RailSoundscapeVehicleProfile(
            vehicleClass = RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT,
            referenceSpeedKmh = 300L,
            rollingMinSpeedKmh = 5L,
            windOnsetSpeedKmh = 80L,
            idlePropulsionPermille = 80L,
            fullPropulsionPermille = 620L,
            rollingFloorPermille = 110L,
            rollingFullPermille = 680L,
            windShearFullPermille = 960L,
            viaductResonanceFullPermille = 880L,
            exteriorReferenceDistanceM = 25L,
            exteriorSilenceDistanceM = 1_200L,
            baseOpenAirLowPassHz = 18_000L,
            cabLowPassHz = 3_200L,
            saloonLowPassHz = 2_600L,
            defaultChimeID = "orig-w1-hsr-pentatonic-ascend",
        ),
        RailSoundscapeVehicleProfile(
            vehicleClass = RailSoundscapeVehicleClass.FREIGHT_DIESEL,
            referenceSpeedKmh = 100L,
            rollingMinSpeedKmh = 2L,
            windOnsetSpeedKmh = 50L,
            idlePropulsionPermille = 460L,
            fullPropulsionPermille = 920L,
            rollingFloorPermille = 280L,
            rollingFullPermille = 960L,
            windShearFullPermille = 320L,
            viaductResonanceFullPermille = 760L,
            exteriorReferenceDistanceM = 30L,
            exteriorSilenceDistanceM = 1_000L,
            baseOpenAirLowPassHz = 12_500L,
            cabLowPassHz = 2_600L,
            saloonLowPassHz = 2_200L,
            defaultChimeID = "orig-w1-freight-yard-fifth-chime",
        ),
        RailSoundscapeVehicleProfile(
            vehicleClass = RailSoundscapeVehicleClass.COMMUTER_EMU,
            referenceSpeedKmh = 120L,
            rollingMinSpeedKmh = 3L,
            windOnsetSpeedKmh = 60L,
            idlePropulsionPermille = 140L,
            fullPropulsionPermille = 940L,
            rollingFloorPermille = 180L,
            rollingFullPermille = 780L,
            windShearFullPermille = 520L,
            viaductResonanceFullPermille = 640L,
            exteriorReferenceDistanceM = 20L,
            exteriorSilenceDistanceM = 750L,
            baseOpenAirLowPassHz = 16_500L,
            cabLowPassHz = 4_200L,
            saloonLowPassHz = 3_400L,
            defaultChimeID = "orig-w1-commuter-pentatonic-wave",
        ),
        RailSoundscapeVehicleProfile(
            vehicleClass = RailSoundscapeVehicleClass.LIGHT_RAIL,
            referenceSpeedKmh = 60L,
            rollingMinSpeedKmh = 2L,
            windOnsetSpeedKmh = 40L,
            idlePropulsionPermille = 110L,
            fullPropulsionPermille = 680L,
            rollingFloorPermille = 140L,
            rollingFullPermille = 560L,
            windShearFullPermille = 220L,
            viaductResonanceFullPermille = 420L,
            exteriorReferenceDistanceM = 15L,
            exteriorSilenceDistanceM = 450L,
            baseOpenAirLowPassHz = 15_500L,
            cabLowPassHz = 5_000L,
            saloonLowPassHz = 4_200L,
            defaultChimeID = "orig-w1-lightrail-triad-bloom",
        ),
    )

    fun vehicleProfile(vehicleClass: RailSoundscapeVehicleClass): RailSoundscapeVehicleProfile =
        vehicleProfiles[vehicleClass.order]

    val cameraProfiles: List<RailSoundscapeCameraProfile> = listOf(
        RailSoundscapeCameraProfile(
            cameraView = RailSoundscapeCameraView.EXTERIOR_TRACKSIDE,
            propulsionTransmissionPermille = 1_000L,
            railImpactTransmissionPermille = 1_000L,
            windShearTransmissionPermille = 1_000L,
            viaductTransmissionPermille = 1_000L,
            platformAmbienceTransmissionPermille = 1_000L,
            chimeTransmissionPermille = 1_000L,
            reverbTransmissionPermille = 1_000L,
            exteriorLowPassFactorPermille = 1_000L,
        ),
        RailSoundscapeCameraProfile(
            cameraView = RailSoundscapeCameraView.EXTERIOR_AERIAL,
            propulsionTransmissionPermille = 620L,
            railImpactTransmissionPermille = 680L,
            windShearTransmissionPermille = 580L,
            viaductTransmissionPermille = 780L,
            platformAmbienceTransmissionPermille = 720L,
            chimeTransmissionPermille = 650L,
            reverbTransmissionPermille = 650L,
            exteriorLowPassFactorPermille = 820L,
        ),
        RailSoundscapeCameraProfile(
            cameraView = RailSoundscapeCameraView.CAB_INTERIOR,
            propulsionTransmissionPermille = 880L,
            railImpactTransmissionPermille = 460L,
            windShearTransmissionPermille = 380L,
            viaductTransmissionPermille = 520L,
            platformAmbienceTransmissionPermille = 280L,
            chimeTransmissionPermille = 620L,
            reverbTransmissionPermille = 680L,
            exteriorLowPassFactorPermille = 1_000L,
        ),
        RailSoundscapeCameraProfile(
            cameraView = RailSoundscapeCameraView.PASSENGER_SALOON,
            propulsionTransmissionPermille = 540L,
            railImpactTransmissionPermille = 340L,
            windShearTransmissionPermille = 220L,
            viaductTransmissionPermille = 400L,
            platformAmbienceTransmissionPermille = 360L,
            chimeTransmissionPermille = 740L,
            reverbTransmissionPermille = 560L,
            exteriorLowPassFactorPermille = 1_000L,
        ),
    )

    fun cameraProfile(cameraView: RailSoundscapeCameraView): RailSoundscapeCameraProfile =
        cameraProfiles[cameraView.order]

    /** Five original copyright-free pentatonic and chordal arrival chime motifs. */
    val chimeSequences: List<RailSoundscapeChimeSequence> = listOf(
        RailSoundscapeChimeSequence(
            id = "orig-w1-hsr-pentatonic-ascend",
            vehicleClass = RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT,
            scaleKind = RailSoundscapeChimeScaleKind.MAJOR_PENTATONIC,
            rootMidiNote = 72L,
            notes = listOf(
                RailSoundscapeChimeNote(72L, 0L, 260L, 780L),
                RailSoundscapeChimeNote(74L, 240L, 260L, 820L),
                RailSoundscapeChimeNote(76L, 480L, 260L, 860L),
                RailSoundscapeChimeNote(79L, 720L, 300L, 900L),
                RailSoundscapeChimeNote(84L, 1_020L, 660L, 940L),
            ),
        ),
        RailSoundscapeChimeSequence(
            id = "orig-w1-freight-yard-fifth-chime",
            vehicleClass = RailSoundscapeVehicleClass.FREIGHT_DIESEL,
            scaleKind = RailSoundscapeChimeScaleKind.OPEN_FIFTH,
            rootMidiNote = 62L,
            notes = listOf(
                RailSoundscapeChimeNote(62L, 0L, 320L, 760L),
                RailSoundscapeChimeNote(69L, 320L, 320L, 840L),
                RailSoundscapeChimeNote(74L, 640L, 360L, 880L),
                RailSoundscapeChimeNote(69L, 1_000L, 440L, 720L),
            ),
        ),
        RailSoundscapeChimeSequence(
            id = "orig-w1-commuter-pentatonic-wave",
            vehicleClass = RailSoundscapeVehicleClass.COMMUTER_EMU,
            scaleKind = RailSoundscapeChimeScaleKind.MAJOR_PENTATONIC,
            rootMidiNote = 72L,
            notes = listOf(
                RailSoundscapeChimeNote(67L, 0L, 240L, 740L),
                RailSoundscapeChimeNote(72L, 240L, 240L, 820L),
                RailSoundscapeChimeNote(74L, 480L, 240L, 860L),
                RailSoundscapeChimeNote(76L, 720L, 280L, 900L),
                RailSoundscapeChimeNote(72L, 1_000L, 520L, 840L),
            ),
        ),
        RailSoundscapeChimeSequence(
            id = "orig-w1-lightrail-triad-bloom",
            vehicleClass = RailSoundscapeVehicleClass.LIGHT_RAIL,
            scaleKind = RailSoundscapeChimeScaleKind.MAJOR_TRIAD,
            rootMidiNote = 65L,
            notes = listOf(
                RailSoundscapeChimeNote(65L, 0L, 240L, 720L),
                RailSoundscapeChimeNote(69L, 240L, 240L, 800L),
                RailSoundscapeChimeNote(72L, 480L, 280L, 860L),
                RailSoundscapeChimeNote(77L, 760L, 520L, 900L),
            ),
        ),
        RailSoundscapeChimeSequence(
            id = "orig-w1-interchange-chord-cadence",
            vehicleClass = null,
            scaleKind = RailSoundscapeChimeScaleKind.MAJOR_SEVENTH_CHORD,
            rootMidiNote = 60L,
            notes = listOf(
                RailSoundscapeChimeNote(60L, 0L, 240L, 700L),
                RailSoundscapeChimeNote(64L, 240L, 240L, 760L),
                RailSoundscapeChimeNote(67L, 480L, 240L, 820L),
                RailSoundscapeChimeNote(71L, 720L, 280L, 860L),
                RailSoundscapeChimeNote(72L, 1_000L, 600L, 920L),
            ),
        ),
    )

    fun chimeSequence(id: String): RailSoundscapeChimeSequence? = chimeSequences.firstOrNull { it.id == id }

    fun isOriginalChimeID(id: String): Boolean {
        if (!id.startsWith("orig-w1-") || id.length <= 8) return false
        return id.all { ch -> ch in 'a'..'z' || ch in '0'..'9' || ch == '-' }
    }

    fun fnv1a64(text: String): ULong {
        var hash = FNV_OFFSET_BASIS
        for (byte in text.encodeToByteArray()) {
            hash = hash xor byte.toUByte().toULong()
            hash *= FNV_PRIME
        }
        return hash
    }

    val cases: List<RailSoundscapeStandardCase> = listOf(
        RailSoundscapeStandardCase(
            id = "C01",
            input = RailSoundscapeFrameInput(300L, RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 25L, false, true, false),
            expected = "v=high-speed-viaduct|cam=exterior-trackside|spd=300|d=25|aud=true|prop=620|rail=680|wind=960|viad=880|plat=0|chime=0|mst=1000|atten=1000|lp=18000|wet=80|er=8:384|dec=180|del=72:3498|cid=-",
            digest = 0xb71595b3a3156438uL,
        ),
        RailSoundscapeStandardCase(
            id = "C02",
            input = RailSoundscapeFrameInput(300L, RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT, RailSoundscapeCameraView.CAB_INTERIOR, 80L, false, true, false),
            expected = "v=high-speed-viaduct|cam=cab-interior|spd=300|d=0|aud=true|prop=545|rail=312|wind=364|viad=457|plat=0|chime=0|mst=828|atten=1000|lp=3200|wet=54|er=8:384|dec=180|del=0:0|cid=-",
            digest = 0x975fb8da708df0aauL,
        ),
        RailSoundscapeStandardCase(
            id = "C03",
            input = RailSoundscapeFrameInput(300L, RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT, RailSoundscapeCameraView.PASSENGER_SALOON, 80L, false, true, false),
            expected = "v=high-speed-viaduct|cam=passenger-saloon|spd=300|d=0|aud=true|prop=334|rail=231|wind=211|viad=352|plat=0|chime=0|mst=546|atten=1000|lp=2600|wet=44|er=8:384|dec=180|del=0:0|cid=-",
            digest = 0x7bd3aba6d9d1a512uL,
        ),
        RailSoundscapeStandardCase(
            id = "C04",
            input = RailSoundscapeFrameInput(260L, RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 40L, true, true, false),
            expected = "v=high-speed-viaduct|cam=exterior-trackside|spd=260|d=40|aud=true|prop=341|rail=444|wind=613|viad=0|plat=0|chime=0|mst=809|atten=625|lp=6200|wet=680|er=18:864|dec=1450|del=116:5597|cid=-",
            digest = 0xe783bcb3fbf91ee2uL,
        ),
        RailSoundscapeStandardCase(
            id = "C05",
            input = RailSoundscapeFrameInput(260L, RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT, RailSoundscapeCameraView.EXTERIOR_AERIAL, 180L, true, false, false),
            expected = "v=high-speed-viaduct|cam=exterior-aerial|spd=260|d=180|aud=true|prop=0|rail=21|wind=24|viad=0|plat=0|chime=0|mst=29|atten=138|lp=1200|wet=120|er=28:1344|dec=900|del=524:25189|cid=-",
            digest = 0x89f6b6a1aa8a4123uL,
        ),
        RailSoundscapeStandardCase(
            id = "C06",
            input = RailSoundscapeFrameInput(0L, RailSoundscapeVehicleClass.FREIGHT_DIESEL, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 30L, false, false, false),
            expected = "v=freight-diesel|cam=exterior-trackside|spd=0|d=30|aud=true|prop=460|rail=0|wind=0|viad=0|plat=0|chime=0|mst=460|atten=1000|lp=12500|wet=0|er=0:0|dec=0|del=87:4198|cid=-",
            digest = 0xbd60b6de3a3dadd5uL,
        ),
        RailSoundscapeStandardCase(
            id = "C07",
            input = RailSoundscapeFrameInput(85L, RailSoundscapeVehicleClass.FREIGHT_DIESEL, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 50L, false, false, false),
            expected = "v=freight-diesel|cam=exterior-trackside|spd=85|d=50|aud=true|prop=510|rail=514|wind=134|viad=0|plat=0|chime=0|mst=675|atten=600|lp=12380|wet=0|er=0:0|dec=0|del=145:6997|cid=-",
            digest = 0xd1d11263cc24768fuL,
        ),
        RailSoundscapeStandardCase(
            id = "C08",
            input = RailSoundscapeFrameInput(70L, RailSoundscapeVehicleClass.FREIGHT_DIESEL, RailSoundscapeCameraView.CAB_INTERIOR, 10L, false, true, false),
            expected = "v=freight-diesel|cam=cab-interior|spd=70|d=0|aud=true|prop=688|rail=347|wind=48|viad=276|plat=0|chime=0|mst=855|atten=1000|lp=2600|wet=54|er=8:384|dec=180|del=0:0|cid=-",
            digest = 0xafd30f56738d8aeauL,
        ),
        RailSoundscapeStandardCase(
            id = "C09",
            input = RailSoundscapeFrameInput(90L, RailSoundscapeVehicleClass.COMMUTER_EMU, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 40L, false, false, false),
            expected = "v=commuter-emu|cam=exterior-trackside|spd=90|d=40|aud=true|prop=370|rail=315|wind=130|viad=0|plat=0|chime=0|mst=481|atten=500|lp=16380|wet=0|er=0:0|dec=0|del=116:5597|cid=-",
            digest = 0xc251ad87f1d69c2euL,
        ),
        RailSoundscapeStandardCase(
            id = "C10",
            input = RailSoundscapeFrameInput(25L, RailSoundscapeVehicleClass.COMMUTER_EMU, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 20L, false, false, true),
            expected = "v=commuter-emu|cam=exterior-trackside|spd=25|d=20|aud=true|prop=306|rail=304|wind=0|viad=0|plat=520|chime=820|mst=1000|atten=1000|lp=16500|wet=180|er=12:576|dec=420|del=58:2798|cid=orig-w1-commuter-pentatonic-wave",
            digest = 0x5fdabdb608ec6559uL,
        ),
        RailSoundscapeStandardCase(
            id = "C11",
            input = RailSoundscapeFrameInput(50L, RailSoundscapeVehicleClass.COMMUTER_EMU, RailSoundscapeCameraView.PASSENGER_SALOON, 15L, false, false, true),
            expected = "v=commuter-emu|cam=passenger-saloon|spd=50|d=0|aud=true|prop=254|rail=145|wind=0|viad=0|plat=187|chime=303|mst=449|atten=1000|lp=3400|wet=100|er=12:576|dec=420|del=0:0|cid=orig-w1-commuter-pentatonic-wave",
            digest = 0x5134bb264a5ad43duL,
        ),
        RailSoundscapeStandardCase(
            id = "C12",
            input = RailSoundscapeFrameInput(30L, RailSoundscapeVehicleClass.COMMUTER_EMU, RailSoundscapeCameraView.CAB_INTERIOR, 5L, true, false, true),
            expected = "v=commuter-emu|cam=cab-interior|spd=30|d=0|aud=true|prop=299|rail=178|wind=0|viad=0|plat=145|chime=508|mst=663|atten=1000|lp=3570|wet=503|er=24:1152|dec=1800|del=0:0|cid=orig-w1-commuter-pentatonic-wave",
            digest = 0x7b0f1fb5801f8045uL,
        ),
        RailSoundscapeStandardCase(
            id = "C13",
            input = RailSoundscapeFrameInput(45L, RailSoundscapeVehicleClass.LIGHT_RAIL, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 15L, false, false, false),
            expected = "v=light-rail|cam=exterior-trackside|spd=45|d=15|aud=true|prop=537|rail=455|wind=55|viad=0|plat=0|chime=0|mst=664|atten=1000|lp=15500|wet=0|er=0:0|dec=0|del=43:2099|cid=-",
            digest = 0x859fd7502c396e30uL,
        ),
        RailSoundscapeStandardCase(
            id = "C14",
            input = RailSoundscapeFrameInput(0L, RailSoundscapeVehicleClass.LIGHT_RAIL, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 35L, false, true, true),
            expected = "v=light-rail|cam=exterior-trackside|spd=0|d=35|aud=true|prop=47|rail=0|wind=0|viad=0|plat=485|chime=765|mst=898|atten=428|lp=15380|wet=220|er=12:576|dec=420|del=102:4897|cid=orig-w1-lightrail-triad-bloom",
            digest = 0x3b434acf75023536uL,
        ),
        RailSoundscapeStandardCase(
            id = "C15",
            input = RailSoundscapeFrameInput(300L, RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 1_199L, false, true, false),
            expected = "v=high-speed-viaduct|cam=exterior-trackside|spd=300|d=1199|aud=true|prop=0|rail=0|wind=19|viad=17|plat=0|chime=0|mst=23|atten=20|lp=10956|wet=80|er=8:384|dec=180|del=3495:167790|cid=-",
            digest = 0x17b20c2278ebe39buL,
        ),
        RailSoundscapeStandardCase(
            id = "C16",
            input = RailSoundscapeFrameInput(999L, RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT, RailSoundscapeCameraView.EXTERIOR_AERIAL, 9_999L, true, true, true),
            expected = "v=high-speed-viaduct|cam=exterior-aerial|spd=400|d=5000|aud=false|prop=0|rail=0|wind=0|viad=0|plat=0|chime=0|mst=0|atten=0|lp=1200|wet=120|er=28:1344|dec=900|del=14577:699708|cid=-",
            digest = 0x55ff891d42173501uL,
        ),
    )
}
