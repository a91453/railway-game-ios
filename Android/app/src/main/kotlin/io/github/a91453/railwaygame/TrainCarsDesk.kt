package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.TrainCarsPlan.Scope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Decision 2314: the line page's control for how many cars its trains have. GameCoreC has no
 * command for it, so a change goes the way a real line is bought ([RealLineHandover]): worked out
 * on a copy, and taken back only once GameCore has read the whole of it. [background] decodes the
 * copy and [post] brings the answer to the GameCore thread, on which everything else is called.
 */
internal class TrainCarsDesk(
    private val bridge: SaveBridge,
    private val background: (() -> Unit) -> Unit,
    private val post: (() -> Unit) -> Unit,
    private val now: () -> Long = System::nanoTime,
) {
    /** The line's trains, or one of them, and what each number of cars would do. */
    data class Row(val scope: Scope, val name: String, val cars: Int, val plans: Map<Int, TrainCarsPlan>)

    sealed interface Answer {
        data class Changed(
            val name: String, val isLine: Boolean, val cars: Int, val changed: Int, val left: List<TrainCarsPlanEngine.Left>, val paid: Money,
        ) : Answer
        data class Refused(val error: GameError) : Answer
        data class NotTaken(val refusal: RealLineHandover.Refusal) : Answer

        val isGood: Boolean get() = this is Changed && changed > 0
    }

    data class State(
        /** The line whose trains [rows] are; `null` while the control is shut. */
        val lineId: Long? = null,
        /** `null` while they are read. */
        val rows: List<Row>? = null,
        val confirmation: TrainCarsConfirmation = TrainCarsConfirmation(),
        val answer: Answer? = null,
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state

    /** The reading on its way, if any: another line or world makes its answer worthless. */
    private var reading: Any? = null
    private var readAt: Long? = null

    /** Shows [lineId]'s trains as they are in [world] now. */
    fun open(world: Long, lineId: Long) {
        if (_state.value.lineId != lineId) _state.value = State(lineId)
        read(world, lineId)
    }

    /** The player turned to another train or number: read again, unless that was done a moment ago. */
    fun lookAgain(world: Long) {
        val lineId = _state.value.lineId ?: return
        val last = readAt
        if (reading != null || last != null && now() - last < FRESH_NANOS) return
        read(world, lineId)
    }

    fun close() {
        reading = null
        readAt = null
        _state.value = State()
    }

    private fun read(world: Long, lineId: Long) {
        val request = Any()
        reading = request
        val save = bridge.saveWorld(world)
        background {
            val rows = save?.let { RealLineHandover.open(it) }?.let { rows(it.world, lineId) }
            post {
                if (reading === request) {
                    reading = null
                    readAt = now()
                    _state.value = if (rows != null) _state.value.copy(rows = rows)
                    else _state.value.copy(rows = emptyList(), answer = Answer.NotTaken(RealLineHandover.Refusal.SAVE_NOT_KEPT))
                }
            }
        }
    }

    /**
     * The button pressed for [cars] cars. Returns the native world holding the change, the
     * caller's to put in play; `null` leaves the game as it was, and [state] says why or asks again.
     */
    fun press(world: Long, scope: Scope, cars: Int): Long? {
        val shown = _state.value
        val lineId = shown.lineId ?: return null
        val plan = shown.rows?.firstOrNull { it.scope == scope }?.plans?.get(cars) ?: return null
        val (goes, waiting) = shown.confirmation.press(plan)
        _state.value = shown.copy(confirmation = waiting, answer = null)
        if (!goes) return null
        // The game went on since the plan was read: a change that takes much of the cash now, or costs
        // more than the player agreed to on the second press, is asked again.
        val agreed = TrainCarsConfirmation(plan.takeIf { it.needsConfirmation })
        var asked: TrainCarsPlan? = null
        var answer: Answer? = null
        var after: List<Row>? = null
        val taken = try {
            RealLineHandover.exchange(world, bridge) { before ->
                after = rows(before, lineId)
                val fresh = TrainCarsPlanEngine.plan(before, scope, cars)
                if (fresh != null && fresh.isAffordable && fresh.needsConfirmation && !agreed.isWaiting(fresh)) {
                    asked = fresh
                    throw RealLineHandover.Refused()
                }
                when (val done = TrainCarsPlanEngine.change(before, scope, cars)) {
                    is GameErrorOutcome.Refused -> throw RealLineHandover.Refused(error = done.error)
                    is GameErrorOutcome.Done -> {
                        val change = done.value
                        answer = Answer.Changed(name(before, scope), scope is Scope.Line, cars, change.changed, change.left, change.paid)
                        if (change.changed == 0) throw RealLineHandover.Refused()
                        after = rows(change.world, lineId)
                        change.world to Unit
                    }
                }
            }.first
        } catch (refused: RealLineHandover.Refused) {
            refused.error?.let { answer = Answer.Refused(it) }
            refused.refusal?.let { answer = Answer.NotTaken(it) }
            null
        }
        // Whatever was being read is older than this.
        reading = null
        readAt = now()
        _state.value = State(lineId, after ?: shown.rows, TrainCarsConfirmation(asked), answer)
        return taken
    }

    private fun name(world: GameWorldEngine.GameWorld, scope: Scope): String = when (scope) {
        is Scope.Line -> GameWorldEngine.line(world, GameWorldEngine.LineID(scope.id))?.name
        is Scope.OneTrain -> GameWorldEngine.train(world, TrainID(scope.id))?.name
    }.orEmpty()

    private companion object {
        /** A plan read this lately is not read again as the player taps on. */
        const val FRESH_NANOS = 3_000_000_000L

        /** The whole line first (not on a ring, as on iOS), then each of its trains. */
        fun rows(world: GameWorldEngine.GameWorld, lineId: Long): List<Row> {
            val whole = Scope.Line(lineId)
            val line = GameWorldEngine.line(world, GameWorldEngine.LineID(lineId)) ?: return emptyList()
            val trains = TrainCarsPlanEngine.trains(world, whole)
            val each = trains.map { Scope.OneTrain(it.id.rawValue) to it.name }
            val scopes = if (line.isRing) each else listOf(whole to line.name) + each
            return scopes.mapNotNull { (scope, name) ->
                val start = TrainCarsPlanEngine.plan(world, scope) ?: return@mapNotNull null
                val plans = TrainCarsPlanEngine.CARS.associateWith { requireNotNull(TrainCarsPlanEngine.plan(world, scope, it)) }
                Row(scope, name, start.target, plans)
            }
        }
    }
}
