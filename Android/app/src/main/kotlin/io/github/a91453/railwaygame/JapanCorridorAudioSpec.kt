package io.github.a91453.railwaygame

/*
 * Decision 2094: the Android 1:1 copy of iOS's decision 1495
 * (`Sources/GamePresentation/JapanCorridorAudioSpec.swift`), the soundscape
 * contract of the five regions of Japan a Shinkansen runs through — Tokyo,
 * Nagoya, Kansai, Sanyo and Kyushu (`JapanCorridorRegionID.FUKUOKA`): how the
 * track under a train sounds (six kinds of track structure), how that is heard
 * from each camera, and which of the game's own melodies each region's railways
 * play.
 *
 * Pure values, worked out each time and never saved; nothing in GameCore reads
 * them and nothing in Android plays through them yet. Whole numbers only: gains
 * in per-mille (`0..1000`), filter cut-offs in whole hertz, speeds in whole
 * km/h, times in whole seconds or milliseconds, so the same inputs give the
 * same mix on every device.
 *
 * Every melody here is the game's own: a seed key and a tonal style the game's
 * melody writer grows a tune from. No note of any real railway's departure
 * melody or of any commercial piece is written down or copied.
 *
 * Note on naming: `SpeedAcousticEngine.kt` already defines a 5-case
 * `TrackAcousticSurface` for its real-time synthesizer, so this contract names
 * the 6-case iOS enum [CorridorTrackAcousticSurface]. Change iOS first:
 * `JapanCorridorAudioEngineTest` reads the Swift sources directly.
 */

// region Shared corridor regions and border portals (GameCore `MultiRegionContracts.swift`, decision 1245)

/** The game's regions by the names they are saved under (GameCore `RegionID`, decision 1245). */
internal enum class JapanCorridorRegionID(
    val rawValue: String,
    val isJapanRegion: Boolean,
    val isOpenForGameplay: Boolean,
) {
    TAIWAN("taiwan", isJapanRegion = false, isOpenForGameplay = true),
    HONG_KONG("hongKong", isJapanRegion = false, isOpenForGameplay = true),
    ROVANIEMI("rovaniemi", isJapanRegion = false, isOpenForGameplay = true),

    /** Kyushu and Yamaguchi: the map opened round Fukuoka. */
    FUKUOKA("fukuoka", isJapanRegion = true, isOpenForGameplay = true),

    /** Kyoto, Osaka and Kobe, with their prefectures round them. */
    JP_KANSAI("jp-kansai", isJapanRegion = true, isOpenForGameplay = false),

    /** Nagoya and the Tokaido between Kansai and Tokyo. */
    JP_NAGOYA("jp-nagoya", isJapanRegion = true, isOpenForGameplay = false),

    /** Tokyo and the cities round it. */
    JP_TOKYO("jp-tokyo", isJapanRegion = true, isOpenForGameplay = false),

    /** Okayama and Hiroshima, between Kansai and Yamaguchi. */
    JP_SANYO("jp-sanyo", isJapanRegion = true, isOpenForGameplay = false),

    /** Tsuruga, Fukui and Kanazawa. */
    JP_HOKURIKU("jp-hokuriku", isJapanRegion = true, isOpenForGameplay = false),
    ;

    companion object {
        fun fromRawValue(rawValue: String): JapanCorridorRegionID? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/**
 * The fields of GameCore's `BorderPortalSpec` (decision 1245) read by the
 * Japan corridor soundscape and announcement contracts.
 */
internal data class JapanCorridorBorderPortalSpec(
    val id: String,
    val fromRegion: JapanCorridorRegionID,
    val toRegion: JapanCorridorRegionID,
    val headingDegrees: Int,
    val systemIDs: List<String>,
    val tunnelSectionID: String?,
    val handoverSpeedLimitKmh: Long,
)

/** The five Japan portals of GameCore's `BorderPortalCatalog.japan` (decision 1245), Kyushu first, then eastward. */
internal object JapanCorridorBorderPortalCatalog {
    val japan: List<JapanCorridorBorderPortalSpec> = listOf(
        JapanCorridorBorderPortalSpec(
            id = "portal-kanmon",
            fromRegion = JapanCorridorRegionID.FUKUOKA,
            toRegion = JapanCorridorRegionID.JP_SANYO,
            headingDegrees = 29,
            systemIDs = listOf("sanyoshinkansen"),
            tunnelSectionID = "sanyo-iwakuni-tunnel",
            handoverSpeedLimitKmh = 300L,
        ),
        JapanCorridorBorderPortalSpec(
            id = "portal-sanyo-kansai",
            fromRegion = JapanCorridorRegionID.JP_SANYO,
            toRegion = JapanCorridorRegionID.JP_KANSAI,
            headingDegrees = 80,
            systemIDs = listOf("sanyoshinkansen"),
            tunnelSectionID = "sanyo-kobe-tunnel",
            handoverSpeedLimitKmh = 275L,
        ),
        JapanCorridorBorderPortalSpec(
            id = "portal-tokaido-central",
            fromRegion = JapanCorridorRegionID.JP_KANSAI,
            toRegion = JapanCorridorRegionID.JP_NAGOYA,
            headingDegrees = 95,
            systemIDs = listOf("tokaidoshinkansen"),
            tunnelSectionID = null,
            handoverSpeedLimitKmh = 285L,
        ),
        JapanCorridorBorderPortalSpec(
            id = "portal-tokaido-east",
            fromRegion = JapanCorridorRegionID.JP_NAGOYA,
            toRegion = JapanCorridorRegionID.JP_TOKYO,
            headingDegrees = 98,
            systemIDs = listOf("tokaidoshinkansen"),
            tunnelSectionID = "tokaido-shin-tanna-tunnel",
            handoverSpeedLimitKmh = 285L,
        ),
        JapanCorridorBorderPortalSpec(
            id = "portal-hokuriku-south",
            fromRegion = JapanCorridorRegionID.JP_KANSAI,
            toRegion = JapanCorridorRegionID.JP_HOKURIKU,
            headingDegrees = 17,
            systemIDs = listOf("hokurikushinkansen"),
            tunnelSectionID = "hokuriku-shin-hokuriku-tunnel",
            handoverSpeedLimitKmh = 260L,
        ),
    )

    val all: List<JapanCorridorBorderPortalSpec> get() = japan

    fun portal(id: String, portals: List<JapanCorridorBorderPortalSpec> = all): JapanCorridorBorderPortalSpec? =
        portals.firstOrNull { it.id == id }
}

// endregion

// region Track structure

/** The structure under the track, as far as its sound goes (iOS `TrackAcousticSurface`). */
internal enum class CorridorTrackAcousticSurface(val rawValue: String) {
    /** Plain track on ballast in the open: the beat of the rail joints. */
    BALLAST_OPEN("ballastOpen"),

    /** A Shinkansen viaduct's slab track: smooth, low wheel-on-rail noise at high speed. */
    SLAB_VIADUCT("slabViaduct"),

    /** A long steel truss bridge: the low and middle bands of the steel ringing under the train. */
    STEEL_TRUSS_BRIDGE("steelTrussBridge"),

    /** A long mountain or undersea tunnel: heavy reverberation, a low, muffled roar, and the pressure pulse at the portal. */
    LONG_TUNNEL("longTunnel"),

    /** A city subway: a closed, echoing box in which the gears and the third rail are heard clearly. */
    UNDERGROUND_METRO("undergroundMetro"),

    /** A tramway sharing the street: slow flange squeal and the gong at the crossings. */
    STREET_TRAMWAY("streetTramway"),
    ;

    /** Whether the structure is open to the sky (and to the weather and the city round it). */
    val isOpenAir: Boolean
        get() = when (this) {
            BALLAST_OPEN, SLAB_VIADUCT, STEEL_TRUSS_BRIDGE, STREET_TRAMWAY -> true
            LONG_TUNNEL, UNDERGROUND_METRO -> false
        }

    /** The structure's sound beside the track (decision 1495's table). */
    val profile: TrackAcousticProfile
        get() = when (this) {
            BALLAST_OPEN -> TrackAcousticProfile(
                rollingFloorPerMille = 180, rollingFullPerMille = 820, referenceSpeedKmh = 130,
                windOnsetKmh = 60, windFullPerMille = 520, bridgeResonanceFullPerMille = 0,
                reverbPerMille = 60, ambientCityPerMille = 480, lowPassCutoffHz = 16_000,
                motorIdlePerMille = 60, motorFullPerMille = 640,
            )
            SLAB_VIADUCT -> TrackAcousticProfile(
                rollingFloorPerMille = 120, rollingFullPerMille = 760, referenceSpeedKmh = 320,
                windOnsetKmh = 80, windFullPerMille = 900, bridgeResonanceFullPerMille = 90,
                reverbPerMille = 90, ambientCityPerMille = 340, lowPassCutoffHz = 14_500,
                motorIdlePerMille = 50, motorFullPerMille = 560,
            )
            STEEL_TRUSS_BRIDGE -> TrackAcousticProfile(
                rollingFloorPerMille = 220, rollingFullPerMille = 900, referenceSpeedKmh = 160,
                windOnsetKmh = 60, windFullPerMille = 620, bridgeResonanceFullPerMille = 880,
                reverbPerMille = 220, ambientCityPerMille = 260, lowPassCutoffHz = 12_000,
                motorIdlePerMille = 60, motorFullPerMille = 600,
            )
            LONG_TUNNEL -> TrackAcousticProfile(
                rollingFloorPerMille = 200, rollingFullPerMille = 940, referenceSpeedKmh = 300,
                windOnsetKmh = 60, windFullPerMille = 980, bridgeResonanceFullPerMille = 0,
                reverbPerMille = 920, ambientCityPerMille = 0, lowPassCutoffHz = 6_200,
                motorIdlePerMille = 70, motorFullPerMille = 700,
            )
            UNDERGROUND_METRO -> TrackAcousticProfile(
                rollingFloorPerMille = 200, rollingFullPerMille = 860, referenceSpeedKmh = 110,
                windOnsetKmh = 40, windFullPerMille = 700, bridgeResonanceFullPerMille = 0,
                reverbPerMille = 740, ambientCityPerMille = 0, lowPassCutoffHz = 11_500,
                motorIdlePerMille = 90, motorFullPerMille = 820,
            )
            STREET_TRAMWAY -> TrackAcousticProfile(
                rollingFloorPerMille = 140, rollingFullPerMille = 520, referenceSpeedKmh = 40,
                windOnsetKmh = 30, windFullPerMille = 160, bridgeResonanceFullPerMille = 0,
                reverbPerMille = 140, ambientCityPerMille = 820, lowPassCutoffHz = 15_000,
                motorIdlePerMille = 70, motorFullPerMille = 480,
            )
        }

    companion object {
        fun fromRawValue(rawValue: String): CorridorTrackAcousticSurface? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** How one [CorridorTrackAcousticSurface] sounds heard from beside the track, in calm weather. */
internal data class TrackAcousticProfile(
    /** The wheels' noise just above standstill, per-mille. */
    val rollingFloorPerMille: Int,
    /** The wheels' noise at [referenceSpeedKmh] and above, per-mille. */
    val rollingFullPerMille: Int,
    /** The speed the structure's sounds reach their fullest at, km/h. */
    val referenceSpeedKmh: Int,
    /** The speed below which no wind is heard, km/h. */
    val windOnsetKmh: Int,
    /** The wind's rush at [referenceSpeedKmh], per-mille. */
    val windFullPerMille: Int,
    /** The structure's own ringing at [referenceSpeedKmh], per-mille. */
    val bridgeResonanceFullPerMille: Int,
    /** How much the structure reverberates, per-mille. */
    val reverbPerMille: Int,
    /** How much of the city round it is heard, per-mille. */
    val ambientCityPerMille: Int,
    /** The low-pass filter's cut-off beside the track, hertz. */
    val lowPassCutoffHz: Int,
    /** The motors' and auxiliaries' hum at a standstill, per-mille. */
    val motorIdlePerMille: Int,
    /** The motors' hum at [referenceSpeedKmh], per-mille. */
    val motorFullPerMille: Int,
)

// endregion

// region Camera

/** Where the player hears the train from. */
internal enum class CorridorCameraPerspective(val rawValue: String) {
    /** Standing beside the line. */
    EXTERIOR_TRACKSIDE("exteriorTrackside"),

    /** The map seen from above. */
    AERIAL_OVERVIEW("aerialOverview"),

    /** In the driver's cab. */
    CAB_INTERIOR("cabInterior"),

    /** Among the passengers. */
    PASSENGER_SALOON("passengerSaloon"),
    ;

    /** Whether the player is inside the train, behind its body. */
    val isInsideTrain: Boolean
        get() = when (this) {
            EXTERIOR_TRACKSIDE, AERIAL_OVERVIEW -> false
            CAB_INTERIOR, PASSENGER_SALOON -> true
        }

    /** How the camera hears (decision 1495's table). */
    val transmission: CorridorPerspectiveTransmission
        get() = when (this) {
            EXTERIOR_TRACKSIDE -> CorridorPerspectiveTransmission(
                rollingPerMille = 1_000, motorPerMille = 700, bridgePerMille = 1_000,
                reverbPerMille = 1_000, windPerMille = 1_000, ambientPerMille = 1_000,
                lowPassPerMille = 1_000, tunnelPulsePerMille = 1_000,
            )
            AERIAL_OVERVIEW -> CorridorPerspectiveTransmission(
                rollingPerMille = 550, motorPerMille = 400, bridgePerMille = 700,
                reverbPerMille = 600, windPerMille = 450, ambientPerMille = 750,
                lowPassPerMille = 850, tunnelPulsePerMille = 600,
            )
            CAB_INTERIOR -> CorridorPerspectiveTransmission(
                rollingPerMille = 420, motorPerMille = 900, bridgePerMille = 500,
                reverbPerMille = 400, windPerMille = 300, ambientPerMille = 200,
                lowPassPerMille = 450, tunnelPulsePerMille = 700,
            )
            PASSENGER_SALOON -> CorridorPerspectiveTransmission(
                rollingPerMille = 300, motorPerMille = 500, bridgePerMille = 380,
                reverbPerMille = 350, windPerMille = 180, ambientPerMille = 150,
                lowPassPerMille = 380, tunnelPulsePerMille = 500,
            )
        }

    companion object {
        fun fromRawValue(rawValue: String): CorridorCameraPerspective? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** How much of each sound reaches a [CorridorCameraPerspective], all per-mille of what is heard beside the track. */
internal data class CorridorPerspectiveTransmission(
    val rollingPerMille: Int,
    val motorPerMille: Int,
    val bridgePerMille: Int,
    val reverbPerMille: Int,
    val windPerMille: Int,
    val ambientPerMille: Int,
    /** The share of the trackside low-pass cut-off left: under 1000 inside the train, as its body keeps the high notes out. */
    val lowPassPerMille: Int,
    /** How strongly the pressure pulse at a tunnel's portal is felt. */
    val tunnelPulsePerMille: Int,
)

// endregion

// region The mix

/**
 * One moment's mix of the corridor's sounds: what the app sets its players'
 * gains and filter to. Gains are per-mille (`0..1000`), the cut-off whole hertz.
 */
internal data class CorridorAudioMixFrame(
    val rollingNoiseGainPerMille: Int,
    val motorTractionGainPerMille: Int,
    val bridgeResonancePerMille: Int,
    val tunnelReverbPerMille: Int,
    val lowPassCutoffHz: Int,
    val windRushGainPerMille: Int,
    val ambientCityGainPerMille: Int,
) {
    init {
        require(
            isValid(
                rollingNoiseGainPerMille = rollingNoiseGainPerMille,
                motorTractionGainPerMille = motorTractionGainPerMille,
                bridgeResonancePerMille = bridgeResonancePerMille,
                tunnelReverbPerMille = tunnelReverbPerMille,
                lowPassCutoffHz = lowPassCutoffHz,
                windRushGainPerMille = windRushGainPerMille,
                ambientCityGainPerMille = ambientCityGainPerMille,
            ),
        ) { "a gain is outside 0...1000 or the cut-off outside 200...20000 Hz" }
    }

    companion object {
        /** The lowest and highest cut-off a frame may have, hertz. */
        val LOW_PASS_RANGE: IntRange = 200..20_000

        fun isValid(
            rollingNoiseGainPerMille: Int,
            motorTractionGainPerMille: Int,
            bridgeResonancePerMille: Int,
            tunnelReverbPerMille: Int,
            lowPassCutoffHz: Int,
            windRushGainPerMille: Int,
            ambientCityGainPerMille: Int,
        ): Boolean =
            rollingNoiseGainPerMille in JapanCorridorAudioSpec.PER_MILLE_RANGE &&
                motorTractionGainPerMille in JapanCorridorAudioSpec.PER_MILLE_RANGE &&
                bridgeResonancePerMille in JapanCorridorAudioSpec.PER_MILLE_RANGE &&
                tunnelReverbPerMille in JapanCorridorAudioSpec.PER_MILLE_RANGE &&
                windRushGainPerMille in JapanCorridorAudioSpec.PER_MILLE_RANGE &&
                ambientCityGainPerMille in JapanCorridorAudioSpec.PER_MILLE_RANGE &&
                lowPassCutoffHz in LOW_PASS_RANGE

        /** A frame, `null` when a gain is outside `0..1000` or the cut-off outside [LOW_PASS_RANGE] (iOS `init?`). */
        fun create(
            rollingNoiseGainPerMille: Int,
            motorTractionGainPerMille: Int,
            bridgeResonancePerMille: Int,
            tunnelReverbPerMille: Int,
            lowPassCutoffHz: Int,
            windRushGainPerMille: Int,
            ambientCityGainPerMille: Int,
        ): CorridorAudioMixFrame? =
            if (
                isValid(
                    rollingNoiseGainPerMille = rollingNoiseGainPerMille,
                    motorTractionGainPerMille = motorTractionGainPerMille,
                    bridgeResonancePerMille = bridgeResonancePerMille,
                    tunnelReverbPerMille = tunnelReverbPerMille,
                    lowPassCutoffHz = lowPassCutoffHz,
                    windRushGainPerMille = windRushGainPerMille,
                    ambientCityGainPerMille = ambientCityGainPerMille,
                )
            ) {
                CorridorAudioMixFrame(
                    rollingNoiseGainPerMille = rollingNoiseGainPerMille,
                    motorTractionGainPerMille = motorTractionGainPerMille,
                    bridgeResonancePerMille = bridgeResonancePerMille,
                    tunnelReverbPerMille = tunnelReverbPerMille,
                    lowPassCutoffHz = lowPassCutoffHz,
                    windRushGainPerMille = windRushGainPerMille,
                    ambientCityGainPerMille = ambientCityGainPerMille,
                )
            } else {
                null
            }
    }
}

// endregion

// region Railways and melodies

/** The kinds of railway a region's melodies are told apart by. */
internal enum class CorridorRailSystemKind(val rawValue: String) {
    SHINKANSEN("shinkansen"),
    JR_CONVENTIONAL("jr-conventional"),
    URBAN_SUBWAY("urban-subway"),
    PRIVATE_RAILWAY("private-railway"),
    STREET_TRAM("street-tram"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): CorridorRailSystemKind? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** The character of one of the game's own melodies. */
internal enum class ChimeTonalStyle(val rawValue: String) {
    /** A bright major scale. */
    MAJOR_BRIGHT("majorBright"),

    /** A soft major pentatonic, no semitones. */
    PENTATONIC_SOFT("pentatonicSoft"),

    /** A crisp glockenspiel, short struck notes. */
    GLOCKENSPIEL_CRISP("glockenspielCrisp"),

    /** Mixolydian, the lowered seventh: warm and unhurried. */
    MIXOLYDIAN_WARM("mixolydianWarm"),

    /** Lydian, the raised fourth: airy, a little floating. */
    LYDIAN_AIRY("lydianAiry"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): ChimeTonalStyle? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** What may be heard at once, lowest first: a sound is turned down (ducked) while one above it plays. */
internal enum class CorridorAudioPriority(val rawValue: Int) {
    AMBIENCE(0),
    DEPARTURE_MELODY(1),
    CABIN_CHIME(2),
    STATION_ANNOUNCEMENT(3),
    SAFETY_ALARM(4),
    ;

    companion object {
        fun fromRawValue(rawValue: Int): CorridorAudioPriority? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/**
 * One of the game's own departure melodies, for one kind of railway in one
 * region: the seed the game's melody writer grows it from and its character.
 * No real melody's notes are written here.
 */
internal data class OriginalChimeAssignment(
    val region: JapanCorridorRegionID,
    val system: CorridorRailSystemKind,
    /** The melody's key, `orig-` and then the region and the railway. */
    val melodyID: String,
    val tonalStyle: ChimeTonalStyle,
    /** The melody's tonic, a MIDI note in [ROOT_PITCH_RANGE]. */
    val rootPitch: Int,
    /** Beats per minute, in [TEMPO_RANGE]. */
    val tempoBPM: Int,
    /** The longest it plays, whole seconds, at most [JapanCorridorAudioSpec.MAX_MELODY_SECONDS]. */
    val maxPlaySeconds: Int,
) {
    init {
        require(isValid(melodyID = melodyID, rootPitch = rootPitch, tempoBPM = tempoBPM, maxPlaySeconds = maxPlaySeconds)) {
            "not one of the game's own melodies, or a note, tempo or length out of range"
        }
    }

    /** Where it stands among the sounds: a departure melody. */
    val priority: CorridorAudioPriority get() = CorridorAudioPriority.DEPARTURE_MELODY

    /** The seed the melody writer grows the tune from: the FNV-1a hash of [melodyID], the same on every device. */
    val seedKey: UInt get() = JapanCorridorAudioSpec.seedKey(melodyID)

    companion object {
        val ROOT_PITCH_RANGE: IntRange = 60..84
        val TEMPO_RANGE: IntRange = 80..144

        fun isValid(melodyID: String, rootPitch: Int, tempoBPM: Int, maxPlaySeconds: Int): Boolean =
            JapanCorridorAudioSpec.isOriginalMelodyID(melodyID) &&
                rootPitch in ROOT_PITCH_RANGE &&
                tempoBPM in TEMPO_RANGE &&
                maxPlaySeconds in 1..JapanCorridorAudioSpec.MAX_MELODY_SECONDS

        /** An assignment, `null` when it is out of shape (iOS `init?`). */
        fun create(
            region: JapanCorridorRegionID,
            system: CorridorRailSystemKind,
            melodyID: String,
            tonalStyle: ChimeTonalStyle,
            rootPitch: Int,
            tempoBPM: Int,
            maxPlaySeconds: Int,
        ): OriginalChimeAssignment? =
            if (isValid(melodyID = melodyID, rootPitch = rootPitch, tempoBPM = tempoBPM, maxPlaySeconds = maxPlaySeconds)) {
                OriginalChimeAssignment(
                    region = region,
                    system = system,
                    melodyID = melodyID,
                    tonalStyle = tonalStyle,
                    rootPitch = rootPitch,
                    tempoBPM = tempoBPM,
                    maxPlaySeconds = maxPlaySeconds,
                )
            } else {
                null
            }
    }
}

/**
 * The chime played in the cabin as a Shinkansen crosses a border portal into
 * the next region: the game's own, in that region's Shinkansen melody's character.
 */
internal data class CrossRegionCabinChime(
    /** The [JapanCorridorBorderPortalSpec.id] crossed. */
    val portalID: String,
    /** The region the train comes into. */
    val enteringRegion: JapanCorridorRegionID,
    val melodyID: String,
    val tonalStyle: ChimeTonalStyle,
    val rootPitch: Int,
    val tempoBPM: Int,
    val maxPlaySeconds: Int,
) {
    /** Where it stands among the sounds: a cabin chime. */
    val priority: CorridorAudioPriority get() = CorridorAudioPriority.CABIN_CHIME

    /** The melody writer's seed, as [OriginalChimeAssignment.seedKey]. */
    val seedKey: UInt get() = JapanCorridorAudioSpec.seedKey(melodyID)
}

// endregion

// region The tables

/** Decision 1495's tables. */
internal object JapanCorridorAudioSpec {
    /** The five regions, west of Hokuriku, a Shinkansen runs through, east to west. */
    val regions: List<JapanCorridorRegionID> = listOf(
        JapanCorridorRegionID.JP_TOKYO,
        JapanCorridorRegionID.JP_NAGOYA,
        JapanCorridorRegionID.JP_KANSAI,
        JapanCorridorRegionID.JP_SANYO,
        JapanCorridorRegionID.FUKUOKA,
    )

    /** Every gain is in this range. */
    val PER_MILLE_RANGE: IntRange = 0..1_000

    /** The longest a departure melody or cabin chime plays, seconds. */
    const val MAX_MELODY_SECONDS = 12

    /** The longest a cross-region cabin chime plays, seconds. */
    const val CABIN_CHIME_SECONDS = 6

    /** The fastest speed the mix tells apart, km/h; faster is heard as it. */
    const val SPEED_CEILING_KMH = 360

    /** Whether [melodyID] names one of the game's own melodies: `orig-` and then lowercase letters, digits and hyphens. */
    fun isOriginalMelodyID(melodyID: String): Boolean {
        if (!melodyID.startsWith("orig-") || melodyID.length <= 5) return false
        return melodyID.all { ch ->
            val value = ch.code
            // a...z, 0...9 and the hyphen.
            value in 97..122 || value in 48..57 || value == 45
        }
    }

    /** The FNV-1a 32-bit hash of [text], as iOS `DepartureMelody` picks a line's melody. */
    fun seedKey(text: String): UInt {
        var hash = 0x811C_9DC5u
        for (byte in text.encodeToByteArray()) {
            hash = hash xor byte.toUByte().toUInt()
            hash *= 0x0100_0193u
        }
        return hash
    }

    /**
     * The departure melody of every kind of railway in every region, region by
     * region in [regions]' order, the railways in [CorridorRailSystemKind.entries]'
     * order. Within a region no two share a style, and no two regions' Shinkansen do.
     */
    val assignments: List<OriginalChimeAssignment> = listOf(
        assignment(JapanCorridorRegionID.JP_TOKYO, CorridorRailSystemKind.SHINKANSEN, ChimeTonalStyle.MAJOR_BRIGHT, root = 72, bpm = 120, seconds = 8),
        assignment(JapanCorridorRegionID.JP_TOKYO, CorridorRailSystemKind.JR_CONVENTIONAL, ChimeTonalStyle.GLOCKENSPIEL_CRISP, root = 76, bpm = 132, seconds = 7),
        assignment(JapanCorridorRegionID.JP_TOKYO, CorridorRailSystemKind.URBAN_SUBWAY, ChimeTonalStyle.PENTATONIC_SOFT, root = 74, bpm = 112, seconds = 6),
        assignment(JapanCorridorRegionID.JP_TOKYO, CorridorRailSystemKind.PRIVATE_RAILWAY, ChimeTonalStyle.LYDIAN_AIRY, root = 79, bpm = 126, seconds = 7),
        assignment(JapanCorridorRegionID.JP_TOKYO, CorridorRailSystemKind.STREET_TRAM, ChimeTonalStyle.MIXOLYDIAN_WARM, root = 67, bpm = 96, seconds = 5),

        assignment(JapanCorridorRegionID.JP_NAGOYA, CorridorRailSystemKind.SHINKANSEN, ChimeTonalStyle.LYDIAN_AIRY, root = 74, bpm = 118, seconds = 8),
        assignment(JapanCorridorRegionID.JP_NAGOYA, CorridorRailSystemKind.JR_CONVENTIONAL, ChimeTonalStyle.MAJOR_BRIGHT, root = 72, bpm = 128, seconds = 7),
        assignment(JapanCorridorRegionID.JP_NAGOYA, CorridorRailSystemKind.URBAN_SUBWAY, ChimeTonalStyle.GLOCKENSPIEL_CRISP, root = 77, bpm = 116, seconds = 6),
        assignment(JapanCorridorRegionID.JP_NAGOYA, CorridorRailSystemKind.PRIVATE_RAILWAY, ChimeTonalStyle.PENTATONIC_SOFT, root = 69, bpm = 104, seconds = 7),
        assignment(JapanCorridorRegionID.JP_NAGOYA, CorridorRailSystemKind.STREET_TRAM, ChimeTonalStyle.MIXOLYDIAN_WARM, root = 65, bpm = 92, seconds = 5),

        assignment(JapanCorridorRegionID.JP_KANSAI, CorridorRailSystemKind.SHINKANSEN, ChimeTonalStyle.PENTATONIC_SOFT, root = 71, bpm = 114, seconds = 8),
        assignment(JapanCorridorRegionID.JP_KANSAI, CorridorRailSystemKind.JR_CONVENTIONAL, ChimeTonalStyle.MIXOLYDIAN_WARM, root = 74, bpm = 124, seconds = 7),
        assignment(JapanCorridorRegionID.JP_KANSAI, CorridorRailSystemKind.URBAN_SUBWAY, ChimeTonalStyle.MAJOR_BRIGHT, root = 76, bpm = 120, seconds = 6),
        assignment(JapanCorridorRegionID.JP_KANSAI, CorridorRailSystemKind.PRIVATE_RAILWAY, ChimeTonalStyle.GLOCKENSPIEL_CRISP, root = 79, bpm = 108, seconds = 9),
        assignment(JapanCorridorRegionID.JP_KANSAI, CorridorRailSystemKind.STREET_TRAM, ChimeTonalStyle.LYDIAN_AIRY, root = 69, bpm = 90, seconds = 5),

        assignment(JapanCorridorRegionID.JP_SANYO, CorridorRailSystemKind.SHINKANSEN, ChimeTonalStyle.GLOCKENSPIEL_CRISP, root = 76, bpm = 116, seconds = 8),
        assignment(JapanCorridorRegionID.JP_SANYO, CorridorRailSystemKind.JR_CONVENTIONAL, ChimeTonalStyle.PENTATONIC_SOFT, root = 70, bpm = 110, seconds = 7),
        assignment(JapanCorridorRegionID.JP_SANYO, CorridorRailSystemKind.URBAN_SUBWAY, ChimeTonalStyle.LYDIAN_AIRY, root = 72, bpm = 106, seconds = 6),
        assignment(JapanCorridorRegionID.JP_SANYO, CorridorRailSystemKind.PRIVATE_RAILWAY, ChimeTonalStyle.MAJOR_BRIGHT, root = 67, bpm = 100, seconds = 7),
        assignment(JapanCorridorRegionID.JP_SANYO, CorridorRailSystemKind.STREET_TRAM, ChimeTonalStyle.MIXOLYDIAN_WARM, root = 64, bpm = 88, seconds = 6),

        assignment(JapanCorridorRegionID.FUKUOKA, CorridorRailSystemKind.SHINKANSEN, ChimeTonalStyle.MIXOLYDIAN_WARM, root = 74, bpm = 122, seconds = 8),
        assignment(JapanCorridorRegionID.FUKUOKA, CorridorRailSystemKind.JR_CONVENTIONAL, ChimeTonalStyle.LYDIAN_AIRY, root = 76, bpm = 118, seconds = 7),
        assignment(JapanCorridorRegionID.FUKUOKA, CorridorRailSystemKind.URBAN_SUBWAY, ChimeTonalStyle.PENTATONIC_SOFT, root = 72, bpm = 112, seconds = 6),
        assignment(JapanCorridorRegionID.FUKUOKA, CorridorRailSystemKind.PRIVATE_RAILWAY, ChimeTonalStyle.MAJOR_BRIGHT, root = 79, bpm = 126, seconds = 7),
        assignment(JapanCorridorRegionID.FUKUOKA, CorridorRailSystemKind.STREET_TRAM, ChimeTonalStyle.GLOCKENSPIEL_CRISP, root = 71, bpm = 94, seconds = 5),
    )

    /** The melody of [system] in [region], `null` outside the five regions. */
    fun assignment(region: JapanCorridorRegionID, system: CorridorRailSystemKind): OriginalChimeAssignment? =
        assignments.firstOrNull { it.region == region && it.system == system }

    /** The portals of [JapanCorridorBorderPortalCatalog.japan] with one of the five regions on both sides, in the catalogue's order. */
    val corridorPortals: List<JapanCorridorBorderPortalSpec>
        get() = JapanCorridorBorderPortalCatalog.japan.filter { it.fromRegion in regions && it.toRegion in regions }

    /** A cabin chime for each way through each of [corridorPortals]: the way to `toRegion` first, then back. */
    val crossRegionCabinChimes: List<CrossRegionCabinChime>
        get() = corridorPortals.flatMap { portal ->
            listOf(portal.toRegion, portal.fromRegion).mapNotNull { entering ->
                cabinChime(portalID = portal.id, entering = entering)
            }
        }

    private fun cabinChime(portalID: String, entering: JapanCorridorRegionID): CrossRegionCabinChime? {
        val shinkansen = assignment(region = entering, system = CorridorRailSystemKind.SHINKANSEN) ?: return null
        return CrossRegionCabinChime(
            portalID = portalID,
            enteringRegion = entering,
            melodyID = "orig-cabin-$portalID-to-${entering.rawValue}",
            tonalStyle = shinkansen.tonalStyle,
            rootPitch = shinkansen.rootPitch,
            tempoBPM = shinkansen.tempoBPM,
            maxPlaySeconds = CABIN_CHIME_SECONDS,
        )
    }

    private fun assignment(
        region: JapanCorridorRegionID,
        system: CorridorRailSystemKind,
        style: ChimeTonalStyle,
        root: Int,
        bpm: Int,
        seconds: Int,
    ): OriginalChimeAssignment =
        OriginalChimeAssignment.create(
            region = region,
            system = system,
            melodyID = "orig-${region.rawValue}-${system.rawValue}",
            tonalStyle = style,
            rootPitch = root,
            tempoBPM = bpm,
            maxPlaySeconds = seconds,
        ) ?: error("JapanCorridorAudioSpec: $region $system is out of shape")
}

// endregion
