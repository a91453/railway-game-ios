package io.github.a91453.railwaygame

/*
 * Decision 2159 (iOS decision 883): departure melodies written by the player
 * in the melody workshop, kept in the world, validated whole and played by
 * stations or lines set to them. A 1:1 port of GameCore's
 * `Railway/PlayerMelody.swift` (and `AssignedDepartureMelody` from
 * `Railway/StationSounds.swift` needed for validation).
 *
 * Pure values, whole numbers only: what Swift changes in place comes back as a
 * new value. GameCore stays the one authority for a world's melodies, and
 * nothing in the app reads this yet. IDs and note ticks are `Long`, as
 * Swift's `Int` is 64 bits wide. Change iOS first: the tests lock the Swift
 * source.
 */

/** One note of a player melody, in score ticks (`MelodyNote`, 960 a beat). */
internal data class PlayerMelNote(
    val pitch: Long,
    val start: Long,
    val length: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "pitch" to MultiRegionJson.number(pitch),
        "start" to MultiRegionJson.number(start),
        "length" to MultiRegionJson.number(length),
    )

    companion object {
        /** Notes in the order a melody keeps them: by start, then pitch (`MelodyNote.precedes`). */
        fun precedes(lhs: PlayerMelNote, rhs: PlayerMelNote): Boolean =
            lhs.start < rhs.start || (lhs.start == rhs.start && lhs.pitch < rhs.pitch)

        fun fromJson(json: JsonValue): PlayerMelNote {
            val members = MultiRegionJsonObject(json)
            return PlayerMelNote(
                pitch = members.long("pitch"),
                start = members.long("start"),
                length = members.long("length"),
            )
        }
    }
}

/** The six official departure melodies (`DepartureMelody`, decision 853/868). */
internal enum class PlayerMelOfficialMelody(override val rawValue: String) : MultiRegionRawValue {
    A("a"),
    B("b"),
    C("c"),
    D("d"),
    E("e"),
    F("f"),
}

/** A departure melody assigned to a line direction (`AssignedDepartureMelody`, decision 1195). */
internal sealed interface PlayerMelAssignedDepartureMelody : MultiRegionEncodable {
    data class Official(val melody: PlayerMelOfficialMelody) : PlayerMelAssignedDepartureMelody {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "official" to melody.toJson(),
        )
    }

    data class Player(val id: Long) : PlayerMelAssignedDepartureMelody {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "player" to MultiRegionJson.number(id),
        )
    }

    companion object {
        fun fromJson(json: JsonValue): PlayerMelAssignedDepartureMelody {
            val members = MultiRegionJsonObject(json)
            if (members.keys.size != 1) {
                throw MultiRegionDecodingException("An assigned departure melody specifies either \"official\" or \"player\".")
            }
            return when {
                "official" in members.keys -> Official(members.enum<PlayerMelOfficialMelody>("official"))
                "player" in members.keys -> Player(members.long("player"))
                else -> throw MultiRegionDecodingException("An assigned departure melody specifies either \"official\" or \"player\".")
            }
        }
    }
}

/** A melody the player wrote (`PlayerMelody`, decision 883). */
internal data class PlayerMelMelody(
    val id: Long,
    val name: String,
    val notes: List<PlayerMelNote>,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.number(id),
        "name" to MultiRegionJson.text(name),
        "notes" to MultiRegionJson.array(notes),
    )

    companion object {
        fun fromJson(json: JsonValue): PlayerMelMelody {
            val members = MultiRegionJsonObject(json)
            val id = members.long("id")
            val name = members.text("name")
            val notes = members.list("notes", PlayerMelNote::fromJson)
            if (!PlayerMelodyEngine.hasNonWhitespace(name)) {
                throw MultiRegionDecodingException("Melody $id has no name.")
            }
            if (!PlayerMelodyEngine.isValid(notes)) {
                throw MultiRegionDecodingException(
                    "Melody $id: 1 to ${PlayerMelodyEngine.MAXIMUM_NOTES} notes, pitches ${PlayerMelodyEngine.MIN_PITCH}..${PlayerMelodyEngine.MAX_PITCH}, on sixteenths within ${PlayerMelodyEngine.LENGTH} ticks, in order and none twice.",
                )
            }
            return PlayerMelMelody(id = id, name = name, notes = notes)
        }
    }
}

/** A station's departure-melody fields read by player-melody rules. */
internal data class PlayerMelStation(
    val id: Long,
    val playerMelody: Long? = null,
    val departureMelody: PlayerMelOfficialMelody? = null,
)

/** A line's directional departure-melody fields read by player-melody rules. */
internal data class PlayerMelLine(
    val id: Long,
    val outboundMelody: PlayerMelAssignedDepartureMelody? = null,
    val inboundMelody: PlayerMelAssignedDepartureMelody? = null,
)

/** The part of a world `PlayerMelody.swift` reads and changes. */
internal data class PlayerMelWorld(
    val playerMelodies: List<PlayerMelMelody> = emptyList(),
    val nextPlayerMelodyID: Long = 1L,
    val stations: List<PlayerMelStation> = emptyList(),
    val lines: List<PlayerMelLine> = emptyList(),
)

/** Why a command on player melodies changes nothing (`GameError`). */
internal sealed interface PlayerMelRefusal {
    data object InvalidName : PlayerMelRefusal
    data object InvalidMelody : PlayerMelRefusal
    data object TooManyMelodies : PlayerMelRefusal
    data object IDsExhausted : PlayerMelRefusal
    data class UnknownPlayerMelody(val id: Long) : PlayerMelRefusal
}

/** Result of [PlayerMelodyEngine.addPlayerMelody]. */
internal sealed interface PlayerMelAddResult {
    data class Added(val world: PlayerMelWorld, val melody: PlayerMelMelody) : PlayerMelAddResult
    data class Refused(val reason: PlayerMelRefusal) : PlayerMelAddResult
}

/** Result of [PlayerMelodyEngine.editPlayerMelody] and [PlayerMelodyEngine.removePlayerMelody]. */
internal sealed interface PlayerMelUpdateResult {
    data class Changed(val world: PlayerMelWorld) : PlayerMelUpdateResult
    data class Refused(val reason: PlayerMelRefusal) : PlayerMelUpdateResult
}

/** Rules of `Railway/PlayerMelody.swift` (decision 883). */
internal object PlayerMelodyEngine {
    /** Ticks a beat, as every score of the game. */
    const val TICKS_PER_BEAT: Long = 960L

    /** Four bars of three beats (decision 853). */
    const val LENGTH: Long = 4L * 3L * TICKS_PER_BEAT

    /** Shortest step a note may start on or last: a sixteenth. */
    const val STEP: Long = TICKS_PER_BEAT / 4L

    /** Lowest allowed MIDI pitch (C5). */
    const val MIN_PITCH: Long = 72L

    /** Highest allowed MIDI pitch (C7). */
    const val MAX_PITCH: Long = 96L

    /** Maximum notes one melody holds. */
    const val MAXIMUM_NOTES: Int = 128

    /** Maximum melodies one world holds. */
    const val MAXIMUM_MELODIES: Int = 16

    /** Unicode `White_Space` check matching Swift's `Character.isWhitespace`. */
    internal fun isSwiftWhitespace(ch: Char): Boolean = when (ch) {
        '\t', '\n', '\u000B', '\u000C', '\r', ' ',
        '\u0085', '\u00A0', '\u1680',
        in '\u2000'..'\u200A',
        '\u2028', '\u2029', '\u202F', '\u205F', '\u3000',
        -> true
        else -> false
    }

    internal fun hasNonWhitespace(text: String): Boolean = text.any { !isSwiftWhitespace(it) }

    /**
     * Whether [notes] can be a melody: 1 to [MAXIMUM_NOTES] notes, each pitch in
     * [MIN_PITCH]..[MAX_PITCH], each start and length a whole number of [STEP]s,
     * each note at least one step long and ending by [LENGTH], in order of start
     * and pitch with no two alike in both (`PlayerMelody.isValid(_:)`).
     */
    fun isValid(notes: List<PlayerMelNote>): Boolean {
        if (notes.size !in 1..MAXIMUM_NOTES) return false
        for (index in notes.indices) {
            val note = notes[index]
            if (note.pitch !in MIN_PITCH..MAX_PITCH ||
                note.start < 0L ||
                note.length < STEP ||
                note.start % STEP != 0L ||
                note.length % STEP != 0L ||
                note.length > LENGTH - note.start
            ) {
                return false
            }
            if (index > 0 && !PlayerMelNote.precedes(notes[index - 1], note)) return false
        }
        return true
    }

    /**
     * Adds a melody named [name] with [notes].
     * Checked in order: `InvalidName`, `InvalidMelody`, `TooManyMelodies`, `IDsExhausted`.
     */
    fun addPlayerMelody(world: PlayerMelWorld, name: String, notes: List<PlayerMelNote>): PlayerMelAddResult {
        if (!hasNonWhitespace(name)) return PlayerMelAddResult.Refused(PlayerMelRefusal.InvalidName)
        if (!isValid(notes)) return PlayerMelAddResult.Refused(PlayerMelRefusal.InvalidMelody)
        if (world.playerMelodies.size >= MAXIMUM_MELODIES) {
            return PlayerMelAddResult.Refused(PlayerMelRefusal.TooManyMelodies)
        }
        if (world.nextPlayerMelodyID == Long.MAX_VALUE) {
            return PlayerMelAddResult.Refused(PlayerMelRefusal.IDsExhausted)
        }
        val id = world.nextPlayerMelodyID
        val next = id + 1L
        val melody = PlayerMelMelody(id = id, name = name, notes = notes.toList())
        return PlayerMelAddResult.Added(
            world = world.copy(
                playerMelodies = world.playerMelodies + melody,
                nextPlayerMelodyID = next,
            ),
            melody = melody,
        )
    }

    /**
     * Rewrites melody [id], its name and its notes.
     * Checked in order: `UnknownPlayerMelody(id)`, `InvalidName`, `InvalidMelody`.
     */
    fun editPlayerMelody(world: PlayerMelWorld, id: Long, name: String, notes: List<PlayerMelNote>): PlayerMelUpdateResult {
        val index = world.playerMelodies.indexOfFirst { it.id == id }
        if (index < 0) return PlayerMelUpdateResult.Refused(PlayerMelRefusal.UnknownPlayerMelody(id))
        if (!hasNonWhitespace(name)) return PlayerMelUpdateResult.Refused(PlayerMelRefusal.InvalidName)
        if (!isValid(notes)) return PlayerMelUpdateResult.Refused(PlayerMelRefusal.InvalidMelody)
        val updated = world.playerMelodies.toMutableList()
        updated[index] = updated[index].copy(name = name, notes = notes.toList())
        return PlayerMelUpdateResult.Changed(world.copy(playerMelodies = updated))
    }

    /** Removes melody [id] and clears every station and line direction set to it (`stopPlaying`). */
    fun removePlayerMelody(world: PlayerMelWorld, id: Long): PlayerMelUpdateResult {
        val index = world.playerMelodies.indexOfFirst { it.id == id }
        if (index < 0) return PlayerMelUpdateResult.Refused(PlayerMelRefusal.UnknownPlayerMelody(id))
        val updatedMelodies = world.playerMelodies.toMutableList().apply { removeAt(index) }
        val updatedStations = world.stations.map { station ->
            if (station.playerMelody == id) station.copy(playerMelody = null) else station
        }
        val updatedLines = world.lines.map { line ->
            val out = if (line.outboundMelody == PlayerMelAssignedDepartureMelody.Player(id)) null else line.outboundMelody
            val inb = if (line.inboundMelody == PlayerMelAssignedDepartureMelody.Player(id)) null else line.inboundMelody
            if (out != line.outboundMelody || inb != line.inboundMelody) {
                line.copy(outboundMelody = out, inboundMelody = inb)
            } else {
                line
            }
        }
        return PlayerMelUpdateResult.Changed(
            world.copy(
                playerMelodies = updatedMelodies,
                stations = updatedStations,
                lines = updatedLines,
            ),
        )
    }

    /** The player melody [id], or `null` when there is none (`GameWorld.playerMelody(id:)`). */
    fun playerMelody(world: PlayerMelWorld, id: Long): PlayerMelMelody? =
        world.playerMelodies.firstOrNull { it.id == id }

    /**
     * Why the player melodies break a rule of decision 883, or `null` when valid
     * (`GameWorld.playerMelodiesProblem()`).
     */
    fun problem(world: PlayerMelWorld): String? {
        val rawIds = world.playerMelodies.map { it.id }
        val strictlyIncreasingBelowNext =
            rawIds.zipWithNext().all { (prev, next) -> prev < next } &&
                (rawIds.lastOrNull()?.let { it < world.nextPlayerMelodyID } ?: true)
        if (!strictlyIncreasingBelowNext || world.playerMelodies.any { it.id < 1L }) {
            return "Player melody IDs must be unique, ascending, from 1 and below nextPlayerMelodyID."
        }
        if (world.playerMelodies.size > MAXIMUM_MELODIES) {
            return "A world holds at most $MAXIMUM_MELODIES player melodies."
        }
        val ids = rawIds.toSet()
        for (station in world.stations) {
            val melody = station.playerMelody ?: continue
            if (melody !in ids) {
                return "Station ${station.id} plays player melody $melody, which does not exist."
            }
            if (station.departureMelody != null) {
                return "Station ${station.id} is set to a player melody and an official one."
            }
        }
        for (line in world.lines) {
            val outbound = line.outboundMelody
            if (outbound is PlayerMelAssignedDepartureMelody.Player && outbound.id !in ids) {
                return "Line ${line.id} plays outbound player melody ${outbound.id}, which does not exist."
            }
            val inbound = line.inboundMelody
            if (inbound is PlayerMelAssignedDepartureMelody.Player && inbound.id !in ids) {
                return "Line ${line.id} plays inbound player melody ${inbound.id}, which does not exist."
            }
        }
        return null
    }
}
