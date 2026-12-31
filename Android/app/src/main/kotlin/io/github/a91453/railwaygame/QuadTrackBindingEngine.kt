package io.github.a91453.railwaygame

/*
 * Decision 2192 (Android port of decisions 1368 and 1433, Phase 2B A4):
 * four-track (or six-track) corridor edge bindings, slot assignments, station
 * faces, structural and network validation, split/growth/pruning tracking, and
 * strict save JSON coding — a 1:1 port of
 * `Sources/GameCore/Railway/QuadTrackBinding.swift`.
 *
 * Pure values, whole numbers only: no floating-point normals, no meshes, no
 * cached state. All new types are nested inside [QuadTrackBindingEngine] to
 * guarantee zero top-level symbol collisions. GameCore remains the sole
 * authority for a running game; change iOS first (tests lock the Swift source).
 */

/** Four-track and six-track corridor binding rules (`QuadTrackBinding.swift`). */
internal object QuadTrackBindingEngine {
    /** The tracks a binding may have: four, or six where a station adds a stopping track each way. */
    val TRACK_COUNTS: Set<Int> = setOf(4, 6)

    /**
     * The farthest chainage kept, along an edge or the corridor: 2^31 units
     * (~33,000 km), so splitting a member's corridor in proportion never overflows.
     */
    const val MAXIMUM_CHAINAGE: Long = 1L shl 31

    /** The longest face, island or real line name kept. */
    const val MAXIMUM_NAME_LENGTH: Int = 64

    /** The most cars a face may limit a train to. */
    const val MAXIMUM_CARS: Int = 64

    /**
     * A four-track binding's number (`QuadTrackBindingID`, decision 1368):
     * 1 or more, unique within a world.
     */
    @JvmInline
    value class QuadTrackBindingID(val rawValue: Long) : Comparable<QuadTrackBindingID>, MultiRegionEncodable {
        override fun compareTo(other: QuadTrackBindingID): Int = rawValue.compareTo(other.rawValue)

        override fun toJson(): JsonValue = MultiRegionJson.number(rawValue)

        companion object {
            fun fromJson(json: JsonValue): QuadTrackBindingID = QuadTrackBindingID(MultiRegionJson.asLong(json))
        }
    }

    /**
     * The roles of the four tracks from slot 0 to slot 3
     * (`QuadTrackBinding.Arrangement`, decision 1334).
     */
    enum class Arrangement(override val rawValue: String) : MultiRegionRawValue {
        /** Fast, stopping, stopping, fast. */
        DIRECTIONAL_EXPRESS_OUTER("directionalExpressOuter"),

        /** Stopping, fast, fast, stopping. */
        DIRECTIONAL_EXPRESS_INNER("directionalExpressInner"),

        /** Fast, fast, stopping, stopping. */
        BY_LINE_EXPRESS_LEFT("byLineExpressLeft"),

        /** Stopping, stopping, fast, fast. */
        BY_LINE_LOCAL_LEFT("byLineLocalLeft"),
        ;

        companion object {
            fun fromJson(json: JsonValue): Arrangement = MultiRegionJson.asEnum(json)
        }
    }

    /**
     * Whether the trains of a station face's track may stop there
     * (`QuadTrackBinding.BoardRule`, decision 1334).
     */
    enum class BoardRule(override val rawValue: String) : MultiRegionRawValue {
        OPEN("open"),

        /** Fenced off: trains pass. */
        CLOSED("closed"),

        /** Open in the peaks only. */
        PEAK_ONLY("peakOnly"),
        ;

        companion object {
            fun fromJson(json: JsonValue): BoardRule = MultiRegionJson.asEnum(json)
        }
    }

    /** A stretch of one edge in one slot (`QuadTrackBinding.Member`). */
    data class Member(
        val edge: TrackEdgeID,
        val slot: Int,
        /** Along the edge from its `from` node, in world units (inclusive endpoints). */
        val range: LongRange,
        /** Whether the corridor runs from the edge's `to` node to its `from` node here. */
        val reversed: Boolean = false,
        /** Its stretch of the corridor's chainage, in world units. */
        val corridorStart: Long,
        val corridorEnd: Long,
        /** Which tracks share a structure (viaduct deck, embankment): 0 or more. */
        val supportGroup: Int = 0,
    ) : MultiRegionEncodable {
        fun overlaps(other: Member): Boolean =
            edge == other.edge && range.first < other.range.last && other.range.first < range.last

        val isWellFormed: Boolean
            get() = range.first >= 0L && range.first < range.last && range.last <= MAXIMUM_CHAINAGE &&
                corridorStart >= 0L && corridorStart < corridorEnd && corridorEnd <= MAXIMUM_CHAINAGE &&
                supportGroup >= 0 && (edge.networkNumber ?: 0L) >= 1L

        /**
         * Encodes `"range"` as `[start, end]`, `"reversed"` only when true,
         * and `"supportGroup"` only when non-zero (`QuadTrackBinding.Member.encode(to:)`).
         */
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "edge" to MultiRegionJson.number(edge.networkNumber ?: 0L),
            "slot" to MultiRegionJson.number(slot.toLong()),
            "range" to MultiRegionJson.numbers(listOf(range.first, range.last)),
            "reversed" to if (reversed) JsonValue.Bool(true) else null,
            "corridorStart" to MultiRegionJson.number(corridorStart),
            "corridorEnd" to MultiRegionJson.number(corridorEnd),
            "supportGroup" to if (supportGroup != 0) MultiRegionJson.number(supportGroup.toLong()) else null,
        )

        companion object {
            /** The order members are kept in (`Member.precedes(_:_:)`). */
            fun precedes(a: Member, b: Member): Boolean = compare(a, b) < 0

            val COMPARATOR: Comparator<Member> = Comparator { a, b -> compare(a, b) }

            private fun compare(a: Member, b: Member): Int {
                var c = a.slot.compareTo(b.slot)
                if (c != 0) return c
                c = a.corridorStart.compareTo(b.corridorStart)
                if (c != 0) return c
                c = (a.edge.networkNumber ?: 0L).compareTo(b.edge.networkNumber ?: 0L)
                if (c != 0) return c
                return a.range.first.compareTo(b.range.first)
            }

            /** Decodes a member, rejecting explicit `"reversed": false` and malformed bounds. */
            fun fromJson(json: JsonValue): Member {
                val container = MultiRegionJsonObject(json)
                val bounds = container.longs("range")
                if (bounds.size != 2 || bounds[0] > bounds[1]) {
                    throw MultiRegionDecodingException("A member's range is its start and its end.")
                }
                val hasReversed = "reversed" in container.keys
                val reversed = if (hasReversed) container.bool("reversed") else false
                val supportGroup = if ("supportGroup" in container.keys) container.int("supportGroup") else 0
                val member = Member(
                    edge = TrackEdgeID.edge(container.long("edge")),
                    slot = container.int("slot"),
                    range = bounds[0]..bounds[1],
                    reversed = reversed,
                    corridorStart = container.long("corridorStart"),
                    corridorEnd = container.long("corridorEnd"),
                    supportGroup = supportGroup,
                )
                if (hasReversed && !member.reversed) {
                    throw MultiRegionDecodingException("A member is written with \"reversed\" only when it is.")
                }
                if (!member.isWellFormed) {
                    throw MultiRegionDecodingException("A member is a stretch of an edge and of the corridor.")
                }
                return member
            }

            fun fromJson(text: String): Member = fromJson(MultiRegionJson.parse(text))
        }
    }

    /** A face of a station's platform on the corridor (`QuadTrackBinding.StationFace`). */
    data class StationFace(
        val station: StationID,
        /** The face's name in the line's data (`"A46-3"`), once per station. */
        val faceID: String,
        val edge: TrackEdgeID,
        val boardRule: BoardRule = BoardRule.OPEN,
        /** The island platform it is a side of, if it is one. */
        val islandID: String? = null,
        /** The most cars a train stopping there may have, if less than the platform takes. */
        val maxCars: Int? = null,
    ) : MultiRegionEncodable {
        val isWellFormed: Boolean
            get() {
                fun validName(text: String): Boolean =
                    text.isNotEmpty() && GoalsEngine.characterCount(text) <= MAXIMUM_NAME_LENGTH
                return station.rawValue >= 1L &&
                    validName(faceID) &&
                    (islandID == null || validName(islandID)) &&
                    (maxCars == null || maxCars in 1..MAXIMUM_CARS) &&
                    (edge.networkNumber ?: 0L) >= 1L
            }

        /**
         * Encodes `"boardRule"` only when not `"open"`, `"islandID"` and
         * `"maxCars"` only when present (`QuadTrackBinding.StationFace.encode(to:)`).
         */
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "station" to station.toJson(),
            "faceID" to MultiRegionJson.text(faceID),
            "edge" to MultiRegionJson.number(edge.networkNumber ?: 0L),
            "boardRule" to if (boardRule != BoardRule.OPEN) boardRule.toJson() else null,
            "islandID" to islandID?.let(MultiRegionJson::text),
            "maxCars" to maxCars?.let { MultiRegionJson.number(it.toLong()) },
        )

        companion object {
            /** The order faces are kept in (`StationFace.precedes(_:_:)`). */
            fun precedes(a: StationFace, b: StationFace): Boolean = compare(a, b) < 0

            val COMPARATOR: Comparator<StationFace> = Comparator { a, b -> compare(a, b) }

            private fun compare(a: StationFace, b: StationFace): Int {
                val c = a.station.rawValue.compareTo(b.station.rawValue)
                if (c != 0) return c
                return compareAsSwift(a.faceID, b.faceID)
            }

            /** Decodes a station face, rejecting explicit `"boardRule": "open"` and explicit `null` optionals. */
            fun fromJson(json: JsonValue): StationFace {
                val container = MultiRegionJsonObject(json)
                val hasBoardRule = "boardRule" in container.keys
                val boardRule = if (hasBoardRule) container.enum<BoardRule>("boardRule") else BoardRule.OPEN
                val islandID = if ("islandID" in container.keys) container.text("islandID") else null
                val maxCars = if ("maxCars" in container.keys) container.int("maxCars") else null
                val face = StationFace(
                    station = StationID.fromJson(container.value("station")),
                    faceID = container.text("faceID"),
                    edge = TrackEdgeID.edge(container.long("edge")),
                    boardRule = boardRule,
                    islandID = islandID,
                    maxCars = maxCars,
                )
                if (hasBoardRule && face.boardRule == BoardRule.OPEN) {
                    throw MultiRegionDecodingException("A face is written with \"boardRule\" only when it is not open.")
                }
                if (!face.isWellFormed) {
                    throw MultiRegionDecodingException("A face has a station, a name and an edge.")
                }
                return face
            }

            fun fromJson(text: String): StationFace = fromJson(MultiRegionJson.parse(text))
        }
    }

    /**
     * Why a binding cannot be held (`QuadTrackBinding.Problem`, decision 1368),
     * checked in declaration order: own form, world references, bounds, overlap.
     */
    sealed interface Problem {
        data class DuplicateID(val id: QuadTrackBindingID) : Problem
        data class Malformed(val id: QuadTrackBindingID) : Problem
        data class InvalidSlot(val id: QuadTrackBindingID, val slot: Int) : Problem
        data class UnknownEdge(val edge: TrackEdgeID) : Problem
        data class UnknownStation(val station: StationID) : Problem
        data class RangeOutsideEdge(val edge: TrackEdgeID) : Problem
        data class OverlappingMembers(val edge: TrackEdgeID) : Problem
    }

    /** Exception carrying a [Problem] for throwing-style validation parity. */
    class ValidationException(val problem: Problem) : Exception("Four-track binding validation failed: $problem")

    /** Edge growth at `from` and `to` ends (`following(grown:was:lengths:)`). */
    data class Growth(val from: Long, val to: Long)

    /** Minimal network snapshot needed by [validate] (edge lengths by edge ID). */
    data class NetworkSnapshot(val edgeLengths: Map<TrackEdgeID, Long>) {
        fun edgeLength(edge: TrackEdgeID): Long? = edgeLengths[edge]
    }

    private data class FaceKey(val station: StationID, val faceID: String)

    /**
     * The edges of one four-track or six-track corridor (`QuadTrackBinding`,
     * decision 1368). [members] and [stationFaces] are always kept in their
     * canonical sorted order.
     */
    class QuadTrackBinding private constructor(
        val id: QuadTrackBindingID,
        val realLine: String?,
        val arrangement: Arrangement,
        val trackCount: Int,
        val members: List<Member>,
        val stationFaces: List<StationFace>,
    ) : MultiRegionEncodable {
        /** The edges its members are on, each once, in ascending edge order (`QuadTrackBinding.edges`). */
        val edges: List<TrackEdgeID>
            get() = members.map { it.edge }.toSet().sorted()

        /** Its own form, apart from the world (`QuadTrackBinding.formProblem()`). */
        fun formProblem(): Problem? {
            val validLine = realLine == null ||
                (realLine.isNotEmpty() && GoalsEngine.characterCount(realLine) <= MAXIMUM_NAME_LENGTH)
            val uniqueFaces = stationFaces.map { FaceKey(it.station, it.faceID) }.toSet().size == stationFaces.size
            if (id.rawValue < 1L || members.isEmpty() || !members.all { it.isWellFormed } ||
                !stationFaces.all { it.isWellFormed } || !uniqueFaces || !validLine
            ) {
                return Problem.Malformed(id)
            }
            if (trackCount !in TRACK_COUNTS) {
                return Problem.Malformed(id)
            }
            val badSlot = members.firstOrNull { it.slot !in 0 until trackCount }
            if (badSlot != null) {
                return Problem.InvalidSlot(id, badSlot.slot)
            }
            return null
        }

        /** Checks this binding by itself against [network] and [stations] (`QuadTrackBinding.validate(in:stations:)`). */
        fun validate(network: NetworkSnapshot, stations: Collection<StationID>) {
            validateAll(listOf(this), network, stations)
        }

        /** Non-throwing form of [validate], returning the first [Problem] or `null`. */
        fun validationProblem(network: NetworkSnapshot, stations: Collection<StationID>): Problem? =
            validateAllProblem(listOf(this), network, stations)

        /**
         * Returns this binding updated for splitting edge [id] at [cut] into
         * [first] ([firstLength]) and [second] ([secondLength])
         * (`QuadTrackBinding.splitting(_:at:into:length:_:length:faceEdge:)`,
         * decisions 1368 and 1433).
         */
        fun splitting(
            id: TrackEdgeID,
            at: Long,
            first: TrackEdgeID,
            firstLength: Long,
            second: TrackEdgeID,
            secondLength: Long,
            faceEdge: (StationID) -> TrackEdgeID,
        ): QuadTrackBinding {
            val pieces = mutableListOf<Member>()
            for (member in members) {
                if (member.edge != id) {
                    pieces += member
                    continue
                }
                val start = member.range.first
                val end = member.range.last
                var middle = member.corridorStart
                if (start < at && at < end) {
                    val firstTrack = Math.subtractExact(
                        minOf(at, firstLength),
                        minOf(maxOf(0L, start), firstLength),
                    )
                    val secondTrack = minOf(Math.subtractExact(end, at), secondLength)
                    val span = Math.subtractExact(member.corridorEnd, member.corridorStart)
                    var share = Math.multiplyExact(span, Math.subtractExact(at, start)) / Math.subtractExact(end, start)
                    share = when {
                        firstTrack <= 0L || secondTrack <= 0L -> if (firstTrack > 0L) span else 0L
                        span == 1L -> if (firstTrack >= secondTrack) 1L else 0L
                        else -> minOf(maxOf(share, 1L), Math.subtractExact(span, 1L))
                    }
                    middle = if (member.reversed) {
                        Math.subtractExact(member.corridorEnd, share)
                    } else {
                        Math.addExact(member.corridorStart, share)
                    }
                }
                fun piece(edge: TrackEdgeID, near: Long, far: Long, length: Long, corridorStart: Long, corridorEnd: Long) {
                    val low = minOf(maxOf(0L, near), length)
                    val high = minOf(maxOf(0L, far), length)
                    if (low >= high || corridorStart >= corridorEnd) return
                    pieces += Member(
                        edge = edge,
                        slot = member.slot,
                        range = low..high,
                        reversed = member.reversed,
                        corridorStart = corridorStart,
                        corridorEnd = corridorEnd,
                        supportGroup = member.supportGroup,
                    )
                }
                when {
                    end <= at -> piece(first, start, end, firstLength, member.corridorStart, member.corridorEnd)
                    start >= at -> piece(
                        second,
                        Math.subtractExact(start, at),
                        Math.subtractExact(end, at),
                        secondLength,
                        member.corridorStart,
                        member.corridorEnd,
                    )
                    else -> {
                        val beforeStart = if (member.reversed) middle else member.corridorStart
                        val beforeEnd = if (member.reversed) member.corridorEnd else middle
                        val afterStart = if (member.reversed) member.corridorStart else middle
                        val afterEnd = if (member.reversed) middle else member.corridorEnd
                        piece(first, start, at, firstLength, beforeStart, beforeEnd)
                        piece(second, 0L, Math.subtractExact(end, at), secondLength, afterStart, afterEnd)
                    }
                }
            }
            val faces = stationFaces.map { face ->
                if (face.edge == id) {
                    StationFace(
                        station = face.station,
                        faceID = face.faceID,
                        edge = faceEdge(face.station),
                        boardRule = face.boardRule,
                        islandID = face.islandID,
                        maxCars = face.maxCars,
                    )
                } else {
                    face
                }
            }
            return of(
                id = this.id,
                realLine = realLine,
                arrangement = arrangement,
                trackCount = trackCount,
                members = pieces,
                stationFaces = faces,
            )
        }

        /**
         * Returns this binding updated for lengthened/shrunk edges that kept
         * their IDs (`QuadTrackBinding.following(grown:was:lengths:)`,
         * decision 691).
         */
        fun following(
            grown: Map<TrackEdgeID, Growth>,
            was: Map<TrackEdgeID, Long>,
            lengths: Map<TrackEdgeID, Long>,
        ): QuadTrackBinding {
            val moved = members.mapNotNull { member ->
                val growth = grown[member.edge] ?: return@mapNotNull member
                val old = was[member.edge] ?: return@mapNotNull member
                val length = lengths[member.edge] ?: return@mapNotNull member
                val low = if (member.range.first == 0L) 0L else Math.addExact(member.range.first, growth.from)
                val high = if (member.range.last == old) length else Math.addExact(member.range.last, growth.from)
                val start = minOf(maxOf(0L, low), length)
                val end = minOf(maxOf(0L, high), length)
                if (start >= end) return@mapNotNull null
                Member(
                    edge = member.edge,
                    slot = member.slot,
                    range = start..end,
                    reversed = member.reversed,
                    corridorStart = member.corridorStart,
                    corridorEnd = member.corridorEnd,
                    supportGroup = member.supportGroup,
                )
            }
            return of(
                id = id,
                realLine = realLine,
                arrangement = arrangement,
                trackCount = trackCount,
                members = moved,
                stationFaces = stationFaces,
            )
        }

        /**
         * Returns this binding pruned to standing edges and stations, or `null`
         * when no member remains (`QuadTrackBinding.keeping(edges:stations:)`).
         */
        fun keeping(
            standing: (TrackEdgeID) -> Long?,
            stations: Set<StationID>,
        ): QuadTrackBinding? {
            val kept = members.filter { member -> standing(member.edge)?.let { member.range.last <= it } ?: false }
            if (kept.isEmpty()) return null
            val faces = stationFaces.filter { it.station in stations && standing(it.edge) != null }
            return of(
                id = id,
                realLine = realLine,
                arrangement = arrangement,
                trackCount = trackCount,
                members = kept,
                stationFaces = faces,
            )
        }

        /**
         * Encodes `"realLine"` only when present, `"trackCount"` only when not 4,
         * and `"stationFaces"` only when non-empty (`QuadTrackBinding.encode(to:)`).
         */
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "id" to id.toJson(),
            "realLine" to realLine?.let(MultiRegionJson::text),
            "arrangement" to arrangement.toJson(),
            "trackCount" to if (trackCount != 4) MultiRegionJson.number(trackCount.toLong()) else null,
            "members" to MultiRegionJson.array(members),
            "stationFaces" to if (stationFaces.isNotEmpty()) MultiRegionJson.array(stationFaces) else null,
        )

        override fun equals(other: Any?): Boolean {
            if (this === other) return true
            if (other !is QuadTrackBinding) return false
            return id == other.id && realLine == other.realLine && arrangement == other.arrangement &&
                trackCount == other.trackCount && members == other.members && stationFaces == other.stationFaces
        }

        override fun hashCode(): Int {
            var result = id.hashCode()
            result = 31 * result + (realLine?.hashCode() ?: 0)
            result = 31 * result + arrangement.hashCode()
            result = 31 * result + trackCount
            result = 31 * result + members.hashCode()
            result = 31 * result + stationFaces.hashCode()
            return result
        }

        override fun toString(): String =
            "QuadTrackBinding(id=$id, realLine=$realLine, arrangement=$arrangement, trackCount=$trackCount, members=$members, stationFaces=$stationFaces)"

        companion object {
            /** Constructs a [QuadTrackBinding], sorting [members] and [stationFaces] into canonical order. */
            fun of(
                id: QuadTrackBindingID,
                realLine: String? = null,
                arrangement: Arrangement,
                trackCount: Int = 4,
                members: List<Member>,
                stationFaces: List<StationFace> = emptyList(),
            ): QuadTrackBinding = QuadTrackBinding(
                id = id,
                realLine = realLine,
                arrangement = arrangement,
                trackCount = trackCount,
                members = members.sortedWith(Member.COMPARATOR),
                stationFaces = stationFaces.sortedWith(StationFace.COMPARATOR),
            )

            /** Decodes a binding with Swift's exact `contains` and `formProblem()` checks. */
            fun fromJson(json: JsonValue): QuadTrackBinding {
                val container = MultiRegionJsonObject(json)
                val hasFaces = "stationFaces" in container.keys
                val binding = of(
                    id = QuadTrackBindingID.fromJson(container.value("id")),
                    realLine = if ("realLine" in container.keys) container.text("realLine") else null,
                    arrangement = container.enum("arrangement"),
                    trackCount = if ("trackCount" in container.keys) container.int("trackCount") else 4,
                    members = container.list("members", Member::fromJson),
                    stationFaces = if (hasFaces) container.list("stationFaces", StationFace::fromJson) else emptyList(),
                )
                if (hasFaces && binding.stationFaces.isEmpty()) {
                    throw MultiRegionDecodingException("A binding is written with \"stationFaces\" only when it has some.")
                }
                binding.formProblem()?.let { problem ->
                    throw MultiRegionDecodingException("Four-track binding ${binding.id.rawValue} is not well formed: $problem.")
                }
                return binding
            }

            fun fromJson(text: String): QuadTrackBinding = fromJson(MultiRegionJson.parse(text))
        }
    }

    /**
     * Checks [bindings] together against [network] and [stations], throwing
     * [ValidationException] on the first problem in [Problem] order
     * (`QuadTrackBinding.validate(_:in:stations:)`).
     */
    fun validateAll(
        bindings: List<QuadTrackBinding>,
        network: NetworkSnapshot,
        stations: Collection<StationID>,
    ) {
        validateAllProblem(bindings, network, stations)?.let { throw ValidationException(it) }
    }

    /** Non-throwing form of [validateAll], returning the first [Problem] or `null`. */
    fun validateAllProblem(
        bindings: List<QuadTrackBinding>,
        network: NetworkSnapshot,
        stations: Collection<StationID>,
    ): Problem? {
        val seen = HashSet<QuadTrackBindingID>()
        for (binding in bindings) {
            if (!seen.add(binding.id)) return Problem.DuplicateID(binding.id)
            binding.formProblem()?.let { return it }
        }
        val standing = stations.toSet()
        for (binding in bindings) {
            for (member in binding.members) {
                if (network.edgeLength(member.edge) == null) return Problem.UnknownEdge(member.edge)
            }
            for (face in binding.stationFaces) {
                if (network.edgeLength(face.edge) == null) return Problem.UnknownEdge(face.edge)
            }
            val unknownStation = binding.stationFaces.firstOrNull { it.station !in standing }
            if (unknownStation != null) return Problem.UnknownStation(unknownStation.station)
            val outside = binding.members.firstOrNull { it.range.last > (network.edgeLength(it.edge) ?: 0L) }
            if (outside != null) return Problem.RangeOutsideEdge(outside.edge)
        }
        val onEdge = HashMap<TrackEdgeID, MutableList<Member>>()
        for (binding in bindings) {
            for (member in binding.members) {
                onEdge.getOrPut(member.edge) { ArrayList() }.add(member)
            }
        }
        for (edge in onEdge.keys.sorted()) {
            val along = onEdge.getValue(edge).sortedBy { it.range.first }
            for (i in 0 until along.size - 1) {
                if (along[i].overlaps(along[i + 1])) return Problem.OverlappingMembers(edge)
            }
        }
        return null
    }
}
