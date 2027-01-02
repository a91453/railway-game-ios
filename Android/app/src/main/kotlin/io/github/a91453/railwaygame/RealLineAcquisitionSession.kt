package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine
import io.github.a91453.railwaygame.RealLineAcquisitionOffers.Sale
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning.Offer

/** Transient state only. The caller runs the detached calculation and owns the game world. */
internal class RealLineAcquisitionSession {
    private data class Key(
        val bounds: CatalogWorldBounds, val anchor: GeoAnchor?, val bought: List<LineAcquisitionEngine.LineAcquisition>,
        val railways: Long, val highSpeedRail: Boolean,
    )
    private var memo: Pair<Key, Sale>? = null
    data class Request(val bundle: List<RealBranchLine>, val revision: Long, val railways: Long, val releases: Long)
    data class Handover(
        val purchase: Build.Purchase, val acquired: RealLineAcquisitionText.Acquired,
        val newTiles: List<ZoningTile>, val extraPoints: List<CatalogPlanPoint>,
    )
    var preparing: Request? = null
        private set
    var shown: List<Offer>? = null
        private set
    var lastLineAcquired: RealLineAcquisitionText.Acquired? = null
        private set

    fun realLineSale(world: GameWorld, railways: Long, compute: () -> Sale): Sale {
        val key = Key(world.bounds, world.geoAnchor, world.acquisitions.toList(), railways, RealLineAcquisitionEngine.sellsHighSpeedRail(world))
        memo?.let { if (it.first == key) return it.second }
        val sale = if (world.geoAnchor == null) Sale(emptyList(), emptyList(), false, emptyList()) else compute()
        memo = key to sale
        return sale
    }

    fun buyableRealLine(
        world: GameWorld, station: StationID, sale: Sale, nearest: (CatalogPlanPoint) -> List<Pair<String, String>>,
    ): RealBranchLine? {
        val at = GameWorldEngine.station(world, station)?.takeUnless { it.isDepot } ?: return null
        return nearest(at.point).firstNotNullOfOrNull { (system, name) -> sale.buyableRealLine(name, system) }
    }

    private var trialReleases = 0L

    private fun withoutTrials(offers: List<Offer>) = offers.map { it.copy(trial = null) }

    fun memoryRunsShort(tier: DeviceMemoryTier) {
        if (tier != DeviceMemoryTier.LOW_RAM_4GB) return
        trialReleases++
        shown?.takeIf { offers -> offers.any { it.trial != null } }?.let { shown = withoutTrials(it) }
    }

    fun offerRealLine(bundle: List<RealBranchLine>, revision: Long, railways: Long): Request {
        shown = null
        return Request(bundle.toList(), revision, railways, trialReleases).also { preparing = it }
    }

    /** A revision change requests fresh work. A cancelled job cannot replace a newer card. */
    fun prepared(request: Request, offers: List<Offer>, revision: Long, railways: Long): Request? {
        if (preparing !== request) return null
        if (revision != request.revision || railways != request.railways) return offerRealLine(request.bundle, revision, railways)
        shown = if (request.releases == trialReleases) offers.toList() else withoutTrials(offers)
        preparing = null
        return null
    }

    fun closeRealLineOffer() {
        preparing = null
        shown = null
    }

    /** Buys [offers] one after another on copies of [world]; the first refusal refuses them all. */
    fun purchase(offers: List<Offer>, world: GameWorld, env: Build.Environment): GameErrorOutcome<Handover> {
        val today = Build.startsToday(world.clock.now)
        val owned = world.mapExpansion?.owned.orEmpty().toSet()
        val prices = mutableListOf<Build.Price>()
        val acquired = mutableListOf<RealLineAcquisitionText.Acquired>()
        val points = mutableListOf<CatalogPlanPoint>()
        var after = world
        for ((i, offer) in offers.withIndex()) {
            val plan = offer.acquisition ?: return GameErrorOutcome.Refused(offer.error ?: GameError.InvalidAcquisition)
            if (i > 0) env.readLand(after)
            val purchase = offer.trial?.built(plan, after) ?: when (val result = Build.build(plan, after, env)) {
                is GameErrorOutcome.Done -> result.value
                is GameErrorOutcome.Refused -> return result
            }
            after = purchase.world
            prices += purchase.price
            acquired += RealLineAcquisitionText.Acquired(plan, purchase.line, today)
            points += plan.stops.map { it.at }
        }
        val first = acquired.firstOrNull() ?: return GameErrorOutcome.Refused(GameError.InvalidAcquisition)
        val price = prices.reduce { a, b -> Build.Price(a.land + b.land, a.building + b.building, a.trains + b.trains, a.riders + b.riders) }
        return GameErrorOutcome.Done(Handover(
            Build.Purchase(after, first.line, price), first.copy(with = acquired.drop(1)),
            after.mapExpansion?.owned.orEmpty().filterNot { it in owned }, points,
        ))
    }

    /** The purchase is in the game: the card gives way to what was bought. */
    fun bought(handover: Handover) {
        lastLineAcquired = handover.acquired
        shown = null
    }

    fun acquireRealLine(offer: Offer, world: GameWorld, env: Build.Environment): GameErrorOutcome<Handover> =
        purchase(listOf(offer), world, env).also { if (it is GameErrorOutcome.Done) bought(it.value) }
}
