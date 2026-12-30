package io.github.a91453.railwaygame

/**
 * Decision 2464: how the 3D map draws a line whose trains wear a chosen appearance
 * ([TrainAppearanceDesk.State.setKeysByLineIndex]). Each train set of the catalogue is a kind of its
 * own after [TrainModelVariant]'s, so the map pools its models as it does the ordinary ones. Plain
 * Kotlin, tested without a device.
 */
internal object WornTrainModels {
    /** The catalogue's train sets, once each. */
    val SET_KEYS: List<String> = TrainAppearanceOverrideRegistry.CATALOG.map { it.trainSetKey }.distinct()

    private val FIRST_KIND = TrainModelVariant.entries.size

    /** How many kinds of model there are, the ordinary ones first. */
    val KINDS: Int = FIRST_KIND + SET_KEYS.size

    private val KIND_BY_KEY: Map<String, Int> = SET_KEYS.withIndex().associate { (place, key) -> key to FIRST_KIND + place }

    /** The catalogue's train sets that are in the game itself: worn even where no region's pack has them. */
    val BUNDLED: Map<String, TrainModelVariant> = mapOf("taoyuanAirport1000" to TrainModelVariant.COMMUTER)

    /** `null` for a set the catalogue does not have. */
    fun kindOf(setKey: String): Int? = KIND_BY_KEY[setKey]

    fun setKeyOf(kind: Int): String? = SET_KEYS.getOrNull(kind - FIRST_KIND)

    /** The kind each line of [setKeysByLineIndex] is drawn as. */
    fun kindsByLine(setKeysByLineIndex: Map<Int, String>): Map<Int, Int> = buildMap {
        for ((line, key) in setKeysByLineIndex) kindOf(key)?.let { put(line, it) }
    }

    /** Which of a set's cars stands at a place of a train. */
    enum class Car { CAB, MIDDLE, TAIL }

    /**
     * The car at [place] of a train of [cars]. A set with a tail of its own (a coach behind its
     * locomotive, a driving trailer) ends in it, others in their cab turned round; one of two cars and
     * no middle one is coupled to another of itself.
     */
    fun carAt(place: Int, cars: Int, hasMiddle: Boolean, hasTail: Boolean): Car = when {
        place == 0 -> Car.CAB
        place == cars - 1 -> if (hasTail) Car.TAIL else Car.CAB
        hasMiddle -> Car.MIDDLE
        hasTail && place % 2 == 1 -> Car.TAIL
        else -> Car.CAB
    }

    /** The meshes' names of one set. */
    data class Names(val cab: String, val middle: String?, val tail: String?)

    /** One set read and ready to upload. */
    class Meshes(val cab: PackedMesh3D, val middle: PackedMesh3D?, val tail: PackedMesh3D?)

    /**
     * The meshes of each of [setKeys], from the first of [sources] that has it (the world's own pack
     * first); a set none has is left out, and the line keeps its ordinary model. Reads the packs'
     * headers before any mesh. Off the main thread; never throws.
     */
    fun load(setKeys: Set<String>, sources: List<RegionalPackSource?>): Map<String, Meshes> {
        val left = setKeys.filterTo(LinkedHashSet()) { it in KIND_BY_KEY }
        val out = LinkedHashMap<String, Meshes>()
        for (source in sources) {
            if (left.isEmpty()) break
            val whole = source as? RegionalPackSource.Whole ?: continue
            val names = runCatching { whole.meshTriangles().keys }.getOrNull() ?: continue
            val picks = left.mapNotNull { key -> RegionalM3daRuntimeResolver.wornTrainMeshes(key, names)?.let { key to it } }
            if (picks.isEmpty()) continue
            val wanted = picks.flatMapTo(HashSet()) { (_, set) -> listOfNotNull(set.cab, set.middle, set.tail) }
            val read = runCatching { whole.loadMeshes { it in wanted } }.getOrNull() ?: continue
            for ((key, set) in picks) {
                val cab = read[set.cab] ?: continue
                out[key] = Meshes(cab, set.middle?.let(read::get), set.tail?.let(read::get))
                left -= key
            }
        }
        return out
    }

    /** The catalogue's sets [sources] or the game itself can draw. Reads headers only; never throws. */
    fun drawable(sources: List<RegionalPackSource?>): Set<String> {
        val out = BUNDLED.keys.toHashSet()
        for (source in sources) {
            val whole = source as? RegionalPackSource.Whole ?: continue
            val names = runCatching { whole.meshTriangles().keys }.getOrNull() ?: continue
            SET_KEYS.filterTo(out) { RegionalM3daRuntimeResolver.wornTrainMeshes(it, names) != null }
        }
        return out
    }
}
