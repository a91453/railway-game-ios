package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of decisions 219, 853, 866, 868 and 1195): the
 * station arrival chimes, official departure melodies and line-direction
 * melody assignments of `Sources/GameCore/Railway/StationSounds.swift`, rule
 * for rule.
 *
 * Pure values, exact JSON compatibility with Swift's `Codable` (including
 * `AssignedDepartureMelody`'s single-key check over its coding keys `official`
 * and `player`). GameCore stays the one authority for a running game; nothing
 * in the app reads this yet. Interop helpers connect with decision 2159's
 * [PlayerMelOfficialMelody] and [PlayerMelAssignedDepartureMelody]. Change iOS
 * first: the tests lock the Swift source.
 */

/** Which of the arrival chimes a station rings (`StationChime`, decision 219/866). */
internal enum class StationChime(override val rawValue: String) : MultiRegionRawValue {
    /** A small station: the two-note bell. */
    LOCAL("local"),

    /** An interchange: two or more passenger lines, or a high-speed line. */
    METRO("metro"),

    /** An attraction is within the station's catchment. */
    TOURIST("tourist"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): StationChime? =
            entries.firstOrNull { it.rawValue == rawValue }

        fun fromJson(json: JsonValue): StationChime = MultiRegionJson.asEnum(json)

        fun fromJson(text: String): StationChime = fromJson(MultiRegionJson.parse(text))
    }
}

/**
 * The six official melodies a train plays as its doors start closing
 * (`DepartureMelody`, decisions 853 and 868).
 */
internal enum class DepartureMelody(override val rawValue: String) : MultiRegionRawValue {
    A("a"),
    B("b"),
    C("c"),
    D("d"),
    E("e"),
    F("f"),
    ;

    /** Converts to decision 2159's [PlayerMelOfficialMelody]. */
    fun toPlayerMelOfficial(): PlayerMelOfficialMelody = when (this) {
        A -> PlayerMelOfficialMelody.A
        B -> PlayerMelOfficialMelody.B
        C -> PlayerMelOfficialMelody.C
        D -> PlayerMelOfficialMelody.D
        E -> PlayerMelOfficialMelody.E
        F -> PlayerMelOfficialMelody.F
    }

    companion object {
        fun fromRawValue(rawValue: String): DepartureMelody? =
            entries.firstOrNull { it.rawValue == rawValue }

        fun fromPlayerMelOfficial(melody: PlayerMelOfficialMelody): DepartureMelody = when (melody) {
            PlayerMelOfficialMelody.A -> A
            PlayerMelOfficialMelody.B -> B
            PlayerMelOfficialMelody.C -> C
            PlayerMelOfficialMelody.D -> D
            PlayerMelOfficialMelody.E -> E
            PlayerMelOfficialMelody.F -> F
        }

        fun fromJson(json: JsonValue): DepartureMelody = MultiRegionJson.asEnum(json)

        fun fromJson(text: String): DepartureMelody = fromJson(MultiRegionJson.parse(text))
    }
}

/**
 * A departure melody assigned to a line direction, either one of the official
 * six or a player melody by its raw ID (`AssignedDepartureMelody`, decision 1195).
 */
internal sealed interface AssignedDepartureMelody : MultiRegionEncodable {
    data class Official(val melody: DepartureMelody) : AssignedDepartureMelody {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "official" to melody.toJson(),
        )
    }

    data class Player(val id: Long) : AssignedDepartureMelody {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "player" to MultiRegionJson.number(id),
        )
    }

    /** Converts to decision 2159's [PlayerMelAssignedDepartureMelody]. */
    fun toPlayerMelAssigned(): PlayerMelAssignedDepartureMelody = when (this) {
        is Official -> PlayerMelAssignedDepartureMelody.Official(melody.toPlayerMelOfficial())
        is Player -> PlayerMelAssignedDepartureMelody.Player(id)
    }

    companion object {
        fun fromPlayerMelAssigned(assigned: PlayerMelAssignedDepartureMelody): AssignedDepartureMelody = when (assigned) {
            is PlayerMelAssignedDepartureMelody.Official -> Official(DepartureMelody.fromPlayerMelOfficial(assigned.melody))
            is PlayerMelAssignedDepartureMelody.Player -> Player(assigned.id)
        }

        /**
         * Decodes `{"official": "..."}` or `{"player": n}` matching Swift's
         * `KeyedDecodingContainer<CodingKeys>.allKeys.count == 1`: exactly one
         * of the two coding keys must be present (unknown extra keys are
         * ignored as in Swift `JSONDecoder`, while explicit `null` is rejected).
         */
        fun fromJson(json: JsonValue): AssignedDepartureMelody {
            val members = MultiRegionJsonObject(json)
            val hasOfficial = "official" in members.keys
            val hasPlayer = "player" in members.keys
            if (hasOfficial == hasPlayer) {
                throw MultiRegionDecodingException(
                    "An assigned departure melody specifies either \"official\" or \"player\".",
                )
            }
            return if (hasOfficial) {
                Official(DepartureMelody.fromJson(members.value("official")))
            } else {
                Player(members.long("player"))
            }
        }

        fun fromJson(text: String): AssignedDepartureMelody = fromJson(MultiRegionJson.parse(text))
    }
}
