package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.util.UUID

// Decision 2464: the appearance a player chooses for a line's trains, after iOS's
// `GameSession+TrainAppearance.swift` (decisions 1834 and 2450). Only how they are drawn: no
// command, nothing in the save. [TrainAppearanceOverrideEngine] has the rules. Pure Kotlin, JVM-testable.

/** iOS `TrainAppearanceEntitlementContext(coordinator:)`, of the maps the player may start. */
internal data class TrainAppearanceAccess(val entitlement: TrainAppearanceEntitlementContext) {
    companion object {
        fun of(maps: RegionEntitlement) = TrainAppearanceAccess(
            when {
                // With nothing sold, every map is open and every look with it.
                !maps.paywallActive || maps.unlockedAll -> TrainAppearanceEntitlementContext.allRegionsUnlocked(maps.chosenFreeMap)
                // Decision 2556: the store's own word, a refund in it too.
                maps.storeLedger != null -> TrainAppearanceEntitlementContext.fromSnapshot(IapEntitlementEngine.snapshot(maps.storeLedger))
                else -> maps.chosenFreeMap?.let { TrainAppearanceEntitlementContext.freeStarter(it) }
                    ?: TrainAppearanceEntitlementContext.UNSELECTED_FIRST_LAUNCH
            },
        )
    }
}

/** What of a world decides which appearances its lines can wear. */
internal data class TrainAppearanceFacts(
    val targets: Map<Long, TrainAppearanceLineTarget> = emptyMap(),
    /** iOS `acquiredRealLineIDs(in:)`: the real railways bought in this world. */
    val acquiredRealLineIDs: Set<String> = emptySet(),
) {
    companion object {
        /** Of a save GameCore wrote just now; `null` for one this build cannot read. */
        fun read(save: ByteArray): TrainAppearanceFacts? = try {
            val envelope = SavedGameEngine.inspectEnvelope(save.decodeToString())
            if (envelope.plan.saveVersion != SavedGameEngine.CURRENT_VERSION) null
            else of(GameWorldCodableEngine.decode(envelope.worldJson))
        } catch (_: Exception) {
            null
        }

        /** iOS `lineTargets(in:region:)`; the region is put in by [TrainAppearanceDesk], which is told it. */
        fun of(world: GameWorld): TrainAppearanceFacts {
            val railways = world.acquisitions.filter { it.kind == LineAcquisitionEngine.Kind.RAILWAY }
            val bought = railways.mapNotNullTo(HashSet()) { it.line }
            val trains = world.trains.associateBy { it.id }
            val targets = world.lines.associate { line ->
                val id = line.id.rawValue
                val type = line.assignedTrains.firstNotNullOfOrNull { trains[it] }?.type
                id to TrainAppearanceLineTarget.of(
                    lineID = id, region = null, isCustomLine = id !in bought, isFreightLine = line.isFreight,
                    trainType = type?.let { TrainAppearanceTrainType(it.rawValue, familyOf(it)) },
                )
            }
            return TrainAppearanceFacts(targets, railways.mapTo(HashSet()) { it.realLine })
        }

        private fun familyOf(type: TrainType): TrainAppearanceTrainFamily = when (type.family) {
            TrainFamily.METRO -> TrainAppearanceTrainFamily.METRO
            TrainFamily.RAILWAY -> TrainAppearanceTrainFamily.RAILWAY
            TrainFamily.HIGH_SPEED -> TrainAppearanceTrainFamily.HIGH_SPEED
            TrainFamily.SPECIAL -> TrainAppearanceTrainFamily.SPECIAL
        }
    }
}

/**
 * The GameCore thread's side of the appearances: every call is made on that thread. GameCoreC tells
 * neither a line's kind of train nor which lines were bought, so both are read from the save it
 * writes, decoded on [background] and brought back by [post]; only when a line's page asks or some
 * line has a choice, and only when the lines have changed since.
 *
 * Each game keeps its own record, by its row as on iOS (decision 1801): the slot of a save by hand,
 * or a row of its own ([newRow]) from the first choice in a game never saved so, which the autosave
 * remembers. A new game has neither, so it starts with none of another's choices.
 */
internal class TrainAppearanceDesk(
    private val bridge: SaveBridge,
    private val store: TrainAppearancePreferenceStore,
    private val background: (() -> Unit) -> Unit,
    private val post: (() -> Unit) -> Unit,
    private val newRow: () -> String = { "game_${UUID.randomUUID()}" },
) {
    /** What the line page and the 3D map draw from; a new one for every change. */
    data class State(
        val facts: TrainAppearanceFacts = TrainAppearanceFacts(),
        val preferences: TrainAppearancePreferenceSnapshot = TrainAppearancePreferenceSnapshot.EMPTY,
        val entitlement: TrainAppearanceEntitlementContext = TrainAppearanceEntitlementContext.UNSELECTED_FIRST_LAUNCH,
        /** iOS `trainAppearanceSetKeys`, by line: the train set each line of this index is drawn as. */
        val setKeysByLineIndex: Map<Int, String> = emptyMap(),
    ) {
        /** `false` while the record is one a newer build wrote, which this one must not write over. */
        val canChange: Boolean get() = preferences.schemaVersion <= TrainAppearancePreferenceSnapshot.CURRENT_SCHEMA_VERSION

        /**
         * iOS `offersTrainAppearance(on:)`: a passenger line the company laid itself, or a bought real
         * line with a look of its own to choose (decision 2450: the forest railway's two).
         */
        fun offers(lineId: Long): Boolean {
            val target = facts.targets[lineId] ?: return false
            if (!canChange) return false
            if (target.isCustomLine) return !target.isFreightLine
            return TrainAppearanceOverrideRegistry.CATALOG.any { it.compatibility.isCompatible(target) }
        }

        /** iOS `trainAppearance(of:)`; `null` for a line not known (yet). */
        fun appearance(lineId: Long): TrainAppearanceResolution? = facts.targets[lineId]?.let {
            TrainAppearanceOverrideEngine.resolvedAppearance(it, preferences, entitlement, facts.acquiredRealLineIDs)
        }

        /** iOS `trainAppearanceMenu(for:)`: the picker's rows, this map's region first. */
        fun menu(lineId: Long): TrainAppearanceMenuSnapshot? = facts.targets[lineId]?.let {
            TrainAppearanceOverrideEngine.menuSnapshot(it, preferences, entitlement, facts.acquiredRealLineIDs)
        }

        /** iOS `canWearBoughtLook(on:)` (decision 1890): whether a look it can wear now is of a real line bought here. */
        fun canWearBoughtLook(lineId: Long): Boolean = facts.acquiredRealLineIDs.isNotEmpty() && offers(lineId) &&
            menu(lineId)?.availableOptions.orEmpty().any { it.option.isUnlocked(facts.acquiredRealLineIDs) }
    }

    /** What became of a choice. */
    data class Choice(
        val verdict: TrainAppearanceGateVerdict,
        /** The game has a row only since this choice: the next autosave has to say so. */
        val madeRow: Boolean,
    )

    /** A line as [lines] is told it: enough to know that what was read of the world is out of date. */
    private data class Known(val index: Int, val id: Long, val trains: Int, val isFreight: Boolean)

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state

    /** The game's row, `null` for one with none yet. */
    var row: String? = null
        private set
    private var region: IapRegion? = null
    private var known: List<Known> = emptyList()
    /** The lines [State.facts] were read with, `null` when they must be read again. */
    private var readFor: List<Known>? = null
    /** The reading on its way: another world makes its answer worthless. */
    private var reading: Any? = null
    /** A line's page is open. */
    private var isWatched = false

    /** Another game is on the screen, of [gameRow]: nothing of the last one's stays. */
    fun opened(gameRow: String?) {
        row = gameRow
        known = emptyList()
        readAgain()
        show(_state.value.copy(facts = TrainAppearanceFacts(), preferences = store.loadForSaveRow(gameRow).snapshot))
    }

    /** The same game with a change of the player's in it: trains may be of another kind, a line may be bought. */
    fun readAgain() {
        reading = null
        readFor = null
    }

    /** The lines as they are in [world] now, on a map of [regionId]; told about once a second. */
    fun lines(world: Long, lines: List<LineSummary>, regionId: String?) {
        val next = lines.map { Known(it.index, it.id, it.assignedTrains, it.isFreight) }
        val nowIn = regionId?.let(LaunchRegions::paidRegionOf)
        if (next != known || nowIn != region) {
            known = next
            region = nowIn
            show(_state.value.copy(facts = inRegion(_state.value.facts)))
        }
        readIfNeeded(world)
    }

    /** A line's page opened, or it closed ([isOpen] `false`). */
    fun watch(world: Long, isOpen: Boolean) {
        isWatched = isOpen
        readIfNeeded(world)
    }

    /** iOS `setTrainAppearanceAccess(_:region:)`: a choice no longer covered stays recorded, and is drawn again once it is. */
    fun setAccess(access: TrainAppearanceAccess) = show(_state.value.copy(entitlement = access.entitlement))

    /**
     * iOS `chooseTrainAppearance(_:on:)`: one that is locked, does not suit the line or is not in the
     * catalogue changes nothing; the verdict says why. `null` when the line has none to choose.
     */
    fun choose(id: String, lineId: Long): Choice? {
        val now = _state.value
        val target = now.facts.targets[lineId] ?: return null
        if (!now.canChange || known.none { it.id == lineId }) return null
        val result = TrainAppearanceOverrideEngine.applyOverride(id, target, now.preferences, now.entitlement, now.facts.acquiredRealLineIDs)
        return Choice(result.verdict, result.didApply && keep(result.preferences))
    }

    /** iOS `restoreDefaultTrainAppearance(on:)`: the line's trains as their own again. */
    fun restoreDefault(lineId: Long) {
        val now = _state.value
        // With the lines not known, every record would look like a gone line's.
        if (now.canChange && known.any { it.id == lineId }) keep(TrainAppearanceOverrideEngine.clearOverride(lineId, now.preferences))
    }

    /** The row a save by hand is written with: `null` for the slot's own, but a record this build cannot copy stays where it is. */
    fun rowForSaveByHand(): String? = if (_state.value.canChange) null else row

    /** The game was saved by hand to a slot of row [savedRow], and goes on in it, as after iOS's Save As. */
    fun savedByHand(savedRow: String?) {
        if (savedRow == null || savedRow == row) return
        row = savedRow
        store.saveForSaveRow(_state.value.preferences, savedRow)
    }

    /** Slot [slotId] is gone; its record too, unless this game or one of [left] is of the same row. */
    fun deleted(slotId: String, left: List<SaveSlotSummary>) {
        if (slotId != row && left.none { it.gameRow == slotId }) store.clearForSaveRow(slotId)
    }

    /** Whether the game has a row only since now. */
    private fun keep(chosen: TrainAppearancePreferenceSnapshot): Boolean {
        // As on iOS: a line that is gone drops its record at the next choice.
        val kept = TrainAppearanceOverrideEngine.prunedPreferencesForLineIDs(chosen, known.mapTo(HashSet()) { it.id })
        if (kept == _state.value.preferences) return false
        val isNew = row == null
        val home = row ?: newRow().also { row = it }
        store.saveForSaveRow(kept, home)
        show(_state.value.copy(preferences = kept))
        return isNew
    }

    private fun readIfNeeded(world: Long) {
        if (readFor == known || !isWatched && _state.value.preferences.isEmpty) return
        val request = Any()
        reading = request
        readFor = known
        val save = bridge.saveWorld(world) ?: return
        background {
            val facts = TrainAppearanceFacts.read(save)
            post {
                if (reading === request) {
                    reading = null
                    // One that cannot be read leaves what was known; it is asked for again when the lines change.
                    if (facts != null) show(_state.value.copy(facts = inRegion(facts)))
                }
            }
        }
    }

    private fun inRegion(facts: TrainAppearanceFacts) = facts.copy(targets = facts.targets.mapValues { it.value.copy(region = region) })

    /** [next] with the sets the lines wear worked out anew. */
    private fun show(next: State) {
        val keys = TrainAppearanceOverrideEngine.lineSetKeys(
            next.facts.targets, next.facts.acquiredRealLineIDs, next.preferences.overridesByLineID, next.entitlement,
        )
        val byIndex = LinkedHashMap<Int, String>()
        for (line in known) keys[line.id]?.let { byIndex[line.index] = it }
        _state.value = next.copy(setKeysByLineIndex = byIndex)
    }
}
