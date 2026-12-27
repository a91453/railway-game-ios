package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.GameWorldEngine.LineID

/**
 * Decision 2314: iOS's `TrainCarsPlan` (decision 2303), what changing how many cars some trains
 * have would do, worked out before it is done. GameCore's rules are the ones it always had: cars
 * added are paid for, cars taken off bring nothing back, and a train on a trip keeps its cars.
 */
internal data class TrainCarsPlan(
    val scope: Scope,
    /** The cars asked for, a train. */
    val target: Int,
    /** The cars the trains have now: those that change, or where none does, all of them. */
    val fewest: Int,
    val most: Int,
    /** How many trains change now. */
    val changing: Int,
    /** How many have other cars but are on a trip, and stay as they are. */
    val running: Int,
    /** How many have the cars asked for already. */
    val matching: Int,
    /** What the cars added cost in all; nothing where cars are taken off. */
    val cost: Money,
    val capacityPercent: Int,
    val shortPlatform: ShortPlatform?,
    val isOnTrip: Boolean,
    val isAffordable: Boolean,
    /** Whether it is asked twice: it takes much of the cash, or takes cars off. */
    val needsConfirmation: Boolean,
) {
    /** What it changes: every train of a line, or one train. */
    sealed interface Scope {
        data class Line(val id: Long) : Scope
        data class OneTrain(val id: Long) : Scope
    }

    /**
     * The platform that is too short for the trains: [cars] stand inside one at every stop. With
     * [overhangs] the trains stop there all the same, the last car past the end.
     */
    data class ShortPlatform(val station: String, val cars: Int, val overhangs: Boolean)

    val removesCars: Boolean get() = most > target
    val asksForChange: Boolean get() = changing + running > 0
}

/** iOS's `TrainCarsConfirmation`: the second press a costly change waits for. */
internal data class TrainCarsConfirmation(val pressed: TrainCarsPlan? = null) {
    /** What was pressed first asked for the same cars, and no less than it costs now. */
    fun isWaiting(plan: TrainCarsPlan): Boolean =
        plan.needsConfirmation && pressed != null &&
            pressed.scope == plan.scope && pressed.target == plan.target && plan.cost <= pressed.cost

    /** The button pressed for [plan]: whether to do it now, and what waits after it. */
    fun press(plan: TrainCarsPlan): Pair<Boolean, TrainCarsConfirmation> =
        // What the cash does not pay is refused at once, not asked twice.
        if (!plan.needsConfirmation || !plan.isAffordable || isWaiting(plan)) true to TrainCarsConfirmation()
        else false to TrainCarsConfirmation(plan)
}

internal object TrainCarsPlanEngine {
    /** Asked twice from this share of the cash up: a fifth. */
    private const val COSTLY_SHARE = 5L

    /** iOS's `overhangSlackDivisor`: past the end by less than a sixteenth of a car is not told. */
    private const val OVERHANG_SLACK_DIVISOR = 16L

    val CARS: IntRange = TrainLengthEngine.MINIMUM_CARS..TrainLengthEngine.MAXIMUM_CARS

    /** What re-forming the trains of [scope] into [cars] cars would do; `null` where there is no train. */
    fun plan(world: GameWorld, scope: TrainCarsPlan.Scope, cars: Int? = null): TrainCarsPlan? {
        val trains = trains(world, scope)
        if (trains.isEmpty()) return null
        val target = (cars ?: trains.maxOf { it.cars }).coerceIn(CARS)
        val different = trains.filter { it.cars != target }
        val changing = different.filter { it.execution == null }
        val shown = changing.ifEmpty { different.ifEmpty { trains } }
        val cost = changing.fold(Money.ZERO) { sum, train -> saturated(sum, carsCost(world, train, target)) }
        val before = changing.sumOf { it.cars * it.ratedCapacityPerCar }
        val after = changing.sumOf { target * it.ratedCapacityPerCar }
        val takesMuch = cost > Money.ZERO && !world.economy.unlimitedFunds &&
            cost.amount >= maxOf(world.economy.balance.amount, 0L) / COSTLY_SHARE
        return TrainCarsPlan(
            scope = scope, target = target, fewest = shown.minOf { it.cars }, most = shown.maxOf { it.cars },
            changing = changing.size, running = different.size - changing.size, matching = trains.size - different.size,
            cost = cost, capacityPercent = if (before > 0) percent(after - before, before) else 0,
            shortPlatform = different.firstNotNullOfOrNull { shortPlatform(world, it, target) },
            isOnTrip = trains.all { it.execution != null }, isAffordable = world.economy.canAfford(cost),
            needsConfirmation = takesMuch || changing.any { it.cars > target },
        )
    }

    fun trains(world: GameWorld, scope: TrainCarsPlan.Scope): List<Train> = when (scope) {
        is TrainCarsPlan.Scope.Line ->
            GameWorldEngine.line(world, LineID(scope.id))?.assignedTrains.orEmpty().mapNotNull { GameWorldEngine.train(world, it) }
        is TrainCarsPlan.Scope.OneTrain -> listOfNotNull(GameWorldEngine.train(world, TrainID(scope.id)))
    }

    /** Swift's `(Double(change) * 100 / Double(before)).rounded()`: halves away from zero. */
    private fun percent(change: Long, before: Long): Int {
        val exact = change.toDouble() * 100 / before.toDouble()
        return (if (exact < 0) -Math.floor(-exact + 0.5) else Math.floor(exact + 0.5)).toInt()
    }

    private fun saturated(a: Money, b: Money): Money =
        try {
            Money(Math.addExact(a.amount, b.amount))
        } catch (_: ArithmeticException) {
            Money(Long.MAX_VALUE)
        }

    /** What [GameWorldOperationsEngine.setTrainCars] charges for [train]'s cars up to [cars]. */
    private fun carsCost(world: GameWorld, train: Train, cars: Int): Money {
        if (cars <= train.cars) return Money.ZERO
        val each = if (world.rollingStockEconomics) GameWorldEngine.rollingStockPricing(train.type).eachCar else world.economy.costs.car
        return try {
            world.ruleModifiers.constructionCost(Money(Math.multiplyExact(each.amount, (cars - train.cars).toLong())))
        } catch (_: ArithmeticException) {
            Money(Long.MAX_VALUE)
        }
    }

    /**
     * iOS's `shortPlatformCall(ofTrain:cars:)`: the first stop [train] would be too long for with
     * [cars] cars, else the first where its last car would stand past the platform's end.
     */
    fun shortPlatform(world: GameWorld, train: Train, cars: Int): TrainCarsPlan.ShortPlatform? {
        val line = GameWorldEngine.assignedLine(world, train.id)?.let { GameWorldEngine.line(world, it) } ?: return null
        val stops = GameWorldEngine.assignedPattern(world, train.id)?.let { line.patterns[it].calls.map(line.stops::get) } ?: line.stops
        val longest = stops.map { stop -> GameWorldEngine.trackPlatforms(world, stop).maxOfOrNull { it.length } }
        val shortest = longest.filterNotNull().minOrNull() ?: return null
        val pitch = train.carPitch
        if (pitch <= 0L) return null
        // The whole train; `length` is from its first car's centre to its last's.
        val whole = cars * pitch
        val length = whole - pitch
        val slack = pitch / OVERHANG_SLACK_DIVISOR
        val fit = maxOf(((shortest + slack) / pitch).toInt(), TrainLengthEngine.MINIMUM_CARS)
        fun at(index: Int, overhangs: Boolean) = TrainCarsPlan.ShortPlatform(
            world.stations.firstOrNull { it.id == stops[index] }?.name ?: "", fit, overhangs,
        )
        longest.indexOfFirst { it != null && it < length }.takeIf { it >= 0 }?.let { return at(it, false) }
        if (cars <= 1) return null
        return longest.indexOfFirst { it != null && it + slack < whole }.takeIf { it >= 0 }?.let { at(it, true) }
    }

    /** A train that stayed as it was, and the rule that kept it so; `null` for one on a trip. */
    data class Left(val name: String, val error: GameError?)

    data class Changed(val world: GameWorld, val changed: Int, val left: List<Left>, val paid: Money)

    /**
     * Gives the waiting trains of [scope] [cars] cars, on a copy of [world], each by itself: a
     * train that cannot be put back where it stood stays as it was, by name. Refused whole where
     * the cash does not pay for all of them.
     */
    fun change(world: GameWorld, scope: TrainCarsPlan.Scope, cars: Int): GameErrorOutcome<Changed> {
        val plan = plan(world, scope, cars)
            ?: return GameErrorOutcome.Refused(
                when (scope) {
                    is TrainCarsPlan.Scope.Line -> GameError.UnknownLine(scope.id)
                    is TrainCarsPlan.Scope.OneTrain -> GameError.UnknownTrain(scope.id)
                },
            )
        if (plan.changing > 0 && !plan.isAffordable) {
            return GameErrorOutcome.Refused(GameError.InsufficientFunds(plan.cost, world.economy.balance))
        }
        var now = world.deepCopy()
        var changed = 0
        val left = mutableListOf<Left>()
        for (train in trains(world, scope)) {
            if (train.cars == plan.target) continue
            if (train.execution != null) {
                left += Left(train.name, null)
                continue
            }
            val attempt = now.deepCopy()
            when (val done = refit(attempt, train.id, plan.target)) {
                is GameErrorOutcome.Done -> {
                    now = attempt
                    changed += 1
                }
                is GameErrorOutcome.Refused -> left += Left(train.name, done.error)
            }
        }
        val paid = Money(world.economy.balance.amount - now.economy.balance.amount)
        return GameErrorOutcome.Done(Changed(now, changed, left, paid))
    }

    /**
     * iOS's `refit(_:toCars:in:)`: off its line and the track, changed, then back where it stood
     * and on the service it ran. [world] is left half done when refused: the caller drops it.
     */
    private fun refit(world: GameWorld, id: TrainID, cars: Int): GameErrorOutcome<Unit> {
        val train = GameWorldEngine.train(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownTrain(id.rawValue))
        val position = train.position
        val line = GameWorldEngine.assignedLine(world, id)
        val pattern = GameWorldEngine.assignedPattern(world, id)
        val steps = listOfNotNull<() -> GameErrorOutcome<Unit>>(
            { GameWorldOperationsEngine.unassignTrain(world, id) }.takeIf { position != null && line != null },
            { GameWorldOperationsEngine.unplaceTrain(world, id) }.takeIf { position != null },
            { GameWorldOperationsEngine.setTrainCars(world, id, cars) },
            position?.let { stood -> { GameWorldOperationsEngine.placeTrain(world, id, stood) } },
            line?.takeIf { position != null }?.let { on -> { GameWorldOperationsEngine.assignTrain(world, id, on, pattern) } },
        )
        for (step in steps) {
            val outcome = step()
            if (outcome is GameErrorOutcome.Refused) return outcome
        }
        return GameErrorOutcome.Done(Unit)
    }
}
