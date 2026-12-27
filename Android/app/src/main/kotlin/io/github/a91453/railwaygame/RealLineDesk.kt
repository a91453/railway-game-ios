package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine
import io.github.a91453.railwaygame.RealLineAcquisitionOffers.Sale
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning.Offer
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning.Problem
import io.github.a91453.railwaygame.RealLineAcquisitionText.Acquired
import io.github.a91453.railwaygame.RealLineAcquisitionText.Loan
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * The real railways of the map in play: its lines, their drawings, timetables and ground. [offer]
 * runs off the GameCore thread and lays out [RealBranchLine] as it is sold in the world it is
 * given (after a line it shares a stretch with, from where they part).
 */
internal interface RealLineSource {
    /** Goes up when other railways are loaded: what was worked out from the old ones is worked out again. */
    val railways: Long
    val environment: Build.Environment

    /**
     * Reads the railways of [world]'s map where they are not in yet, off this thread. `true` while
     * they are on their way: [done] is then called, on any thread, once they are in or cannot be had.
     */
    fun prepare(world: GameWorld, done: () -> Unit): Boolean = false
    fun sale(world: GameWorld): Sale
    fun offer(world: GameWorld, line: RealBranchLine): Offer
}

internal object RealLineBundles {
    /** Every line that is sold as a real one on some map, by its id. */
    val everyLine: Set<String> by lazy {
        (RealLineAcquisitionEngine.urbanLines + RealLineAcquisitionEngine.overseasLines)
            .mapTo(HashSet()) { RealLineAcquisitionEngine.dataSystem(it.system) + ":" + it.network }
    }

    /**
     * Decision 862, `RealLineLaying.offer(for:)`: the lines one after another, each on a world with
     * those before it bought. The first laid is the first the company's land reaches. A line that
     * cannot be laid ends the offers with its reason.
     */
    fun offers(
        world: GameWorld, bundle: List<RealBranchLine>, environment: Build.Environment, offer: (GameWorld, RealBranchLine) -> Offer,
    ): List<Offer> {
        if (bundle.size == 1) return listOf(offer(world, bundle.single()))
        var built = world.deepCopy().also { it.economy = it.economy.fundedForPricing() }
        val left = bundle.toMutableList()
        val offers = mutableListOf<Offer>()
        while (left.isNotEmpty()) {
            var outOfReach: Offer? = null
            var next: Pair<RealBranchLine, Offer>? = null
            for (line in left) {
                val laid = offer(built, line)
                if (laid.acquisition != null || laid.problem != Problem.LAND) {
                    next = line to laid
                    break
                }
                if (outOfReach == null) outOfReach = laid
            }
            val (line, laid) = next ?: return offers + listOfNotNull(outOfReach)
            offers += laid
            val plan = laid.acquisition ?: return offers
            left.remove(line)
            if (left.isEmpty()) break
            built = laid.trial?.built(plan, built)?.world ?: when (val result = Build.build(plan, built, environment)) {
                is GameErrorOutcome.Done -> result.value.world
                is GameErrorOutcome.Refused ->
                    return offers.dropLast(1) + Offer(laid.line, problem = Problem.BUILD, error = result.error)
            }
            environment.readLand(built)
        }
        return offers
    }

    /** What they cost together; `null` where one of [bundle]'s lines cannot be bought. */
    fun price(bundle: List<RealBranchLine>, offers: List<Offer>): Build.Price? {
        val prices = offers.mapNotNull { offer -> offer.price.takeIf { offer.acquisition != null } }
        if (prices.isEmpty() || prices.size != bundle.size) return null
        return prices.reduce { a, b -> Build.Price(a.land + b.land, a.building + b.building, a.trains + b.trains, a.riders + b.riders) }
    }
}

/**
 * Decision 2214: buying real lines, from the list to the line in the game. [background] runs the
 * long work and [post] brings its answer back to the GameCore thread, on which everything else here
 * is called. Without a [source] nothing is for sale, and the game is never read.
 */
internal class RealLineDesk(
    private val source: RealLineSource?, private val bridge: SaveBridge,
    private val background: (() -> Unit) -> Unit, private val post: (() -> Unit) -> Unit,
) {
    /** What the card shows. Its offers hold no trial worlds; the session keeps those. */
    data class Card(
        val bundle: List<RealBranchLine>, val offers: List<Offer>? = null, val price: Build.Price? = null,
        val shortOf: Money? = null, val loan: Loan? = null, val availableLoan: Money? = null,
        val startsToday: Boolean = false, val realTransfers: Boolean = true,
        val refusal: RealLineHandover.Refusal? = null, val error: GameError? = null,
    )

    data class State(
        val bundles: List<List<RealBranchLine>> = emptyList(), val card: Card? = null, val acquired: Acquired? = null,
        /** The map's railways are being read: what is for sale is not known yet. */
        val preparing: Boolean = false,
    ) {
        /**
         * Decision 2291: a real line for sale takes the place of the plainer one of the same name in
         * [catalog], so the player never sees both. One already built stays listed, and its real
         * line is not sold beside it ([forSale]). Without real railways the catalog is as it was.
         */
        fun listed(catalog: List<BuyableLineSummary>): List<BuyableLineSummary> {
            if (preparing) return catalog.filter { it.isOwned || it.key !in RealLineBundles.everyLine }
            val sold = bundles.flatMapTo(HashSet()) { bundle -> bundle.map { it.id } }
            return if (sold.isEmpty()) catalog else catalog.filter { it.isOwned || it.key !in sold }
        }

        /** [bundles] without the lines the company already runs from [catalog]. */
        fun forSale(catalog: List<BuyableLineSummary>): List<List<RealBranchLine>> {
            val built = catalog.filter { it.isOwned }.mapTo(HashSet()) { it.key }
            return bundles.map { bundle -> bundle.filter { it.id !in built } }.filter { it.isNotEmpty() }
        }
    }

    data class Bought(val world: Long, val acquired: Acquired, val price: Money)

    private val session = RealLineAcquisitionSession()
    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state

    private fun show(change: (State) -> State) {
        _state.value = change(_state.value)
    }

    /** The native world last looked at, while it is in play: whose lines are listed once its railways are in. */
    private var looked: Long? = null

    /** Works out what is for sale in the native [world], once its map's railways are read. */
    fun look(world: Long) {
        val source = source ?: return
        looked = world
        val opened = RealLineHandover.read(world, bridge)
        var listed = false
        val preparing = opened != null && source.prepare(opened.world) {
            post {
                listed = true
                looked?.let { list(RealLineHandover.read(it, bridge)) }
            }
        }
        if (!preparing) list(opened) else if (!listed) show { it.copy(bundles = emptyList(), preparing = true) }
    }

    private fun list(opened: RealLineHandover.Opened?) {
        val source = source ?: return
        val bundles = opened?.let { session.realLineSale(it.world, source.railways) { source.sale(it.world) }.bundles }.orEmpty()
        show { it.copy(bundles = bundles, preparing = false) }
    }

    /** Another world is in play: nothing worked out for the last one stands. */
    fun worldChanged() {
        looked = null
        session.closeRealLineOffer()
        show { State() }
    }

    fun offer(world: Long, bundle: List<RealBranchLine>, revision: Long) {
        val source = source ?: return
        if (bundle.isEmpty()) return
        val opened = RealLineHandover.read(world, bridge)
        if (opened == null) {
            session.closeRealLineOffer()
            show { it.copy(card = Card(bundle, refusal = RealLineHandover.Refusal.SAVE_NOT_KEPT)) }
            return
        }
        val request = session.offerRealLine(bundle, revision, source.railways)
        show { it.copy(card = Card(bundle), acquired = null) }
        background {
            val answer = runCatching {
                RealLineBundles.offers(opened.world, bundle, source.environment) { on, line -> source.offer(on, line) }
            }
            // One that failed says so on the card: the player is not left waiting.
            val offers = answer.getOrElse { listOf(Offer(bundle.first(), problem = Problem.MISSING_DATA)) }
            post { answered(request, offers, opened.world) }
        }
    }

    private fun answered(request: RealLineAcquisitionSession.Request, offers: List<Offer>, world: GameWorld) {
        val source = source ?: return
        // Closed since, or another line asked for.
        if (session.preparing !== request) return
        // The world's own changes are met when it is bought; only other railways make this offer wrong.
        session.prepared(request, offers, request.revision, source.railways)?.let {
            session.closeRealLineOffer()
            show { state -> state.copy(card = null) }
            return
        }
        val price = RealLineBundles.price(request.bundle, offers)
        val finances = price?.let { finances(it.total, world) }
        show {
            it.copy(
                card = Card(
                    request.bundle, offers.map { offer -> offer.copy(trial = null) }, price, finances?.first, finances?.second,
                    finances?.third, Build.startsToday(world.clock.now), world.realTransfers,
                ),
            )
        }
    }

    /** What is short of [total], the loan that covers it and what may still be borrowed. */
    private fun finances(total: Money, world: GameWorld): Triple<Money?, Loan?, Money?> {
        if (world.economy.unlimitedFunds) return Triple(null, null, null)
        val short = (total - world.economy.balance).takeIf { it > Money.ZERO }
        if (world.accounts.mode != EconomyMode.MANAGEMENT) return Triple(short, null, null)
        return Triple(
            short, RealLineAcquisitionText.loanFor(total, world),
            maxOf(Money.ZERO, CompanyAccounts.MAXIMUM_LOAN - world.accounts.loan),
        )
    }

    fun close() {
        session.closeRealLineOffer()
        show { it.copy(card = null) }
    }

    fun dismissAcquired() = show { it.copy(acquired = null) }

    fun memoryRunsShort(tier: DeviceMemoryTier) = session.memoryRunsShort(tier)

    /**
     * Buys what the card shows, all of its lines or none, after borrowing what is short when
     * [borrowing]. The answer's world is the caller's to put in play; `null` leaves the game as it
     * was and says why on the card.
     */
    fun acquire(world: Long, borrowing: Boolean): Bought? {
        val source = source ?: return null
        val offers = session.shown ?: return null
        val card = _state.value.card ?: return null
        val price = card.price ?: return null
        val (taken, handover) = try {
            RealLineHandover.exchange(world, bridge) { before ->
                val start = if (borrowing) borrowed(before, price.total) else before
                when (val bought = session.purchase(offers, start, source.environment)) {
                    is GameErrorOutcome.Done -> bought.value.purchase.world to bought.value
                    is GameErrorOutcome.Refused -> throw RealLineHandover.Refused(error = bought.error)
                }
            }
        } catch (refused: RealLineHandover.Refused) {
            show { it.copy(card = card.copy(refusal = refused.refusal, error = refused.error)) }
            return null
        }
        session.bought(handover)
        show { State(acquired = handover.acquired) }
        return Bought(taken, handover.acquired, handover.purchase.price.total)
    }

    private fun borrowed(world: GameWorld, total: Money): GameWorld {
        val loan = RealLineAcquisitionText.loanFor(total, world) ?: return world
        val books = OperationsWorld(economy = world.economy, accounts = world.accounts, clock = world.clock.now)
        return when (val result = OperationsEngine.borrow(books, loan.amount)) {
            is GameErrorOutcome.Done -> world.deepCopy().also {
                it.economy = result.value.economy
                it.accounts = result.value.accounts
            }
            is GameErrorOutcome.Refused -> throw RealLineHandover.Refused(error = result.error)
        }
    }
}
