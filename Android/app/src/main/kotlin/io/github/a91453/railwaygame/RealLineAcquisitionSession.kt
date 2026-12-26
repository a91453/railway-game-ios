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
        val railways: Long, val blockSections: Boolean,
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
        val key = Key(world.bounds, world.geoAnchor, world.acquisitions.toList(), railways, world.blockSections)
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

    fun acquireRealLine(offer: Offer, world: GameWorld, env: Build.Environment): GameErrorOutcome<Handover> {
        val plan = offer.acquisition ?: return GameErrorOutcome.Refused(offer.error ?: GameError.InvalidAcquisition)
        val today = Build.startsToday(world.clock.now)
        val purchase = offer.trial?.built(plan, world) ?: when (val result = Build.build(plan, world, env)) {
            is GameErrorOutcome.Done -> result.value
            is GameErrorOutcome.Refused -> return result
        }
        val owned = world.mapExpansion?.owned.orEmpty().toSet()
        val newTiles = purchase.world.mapExpansion?.owned.orEmpty().filterNot { it in owned }
        val acquired = RealLineAcquisitionText.Acquired(plan, purchase.line, today)
        lastLineAcquired = acquired
        shown = null
        return GameErrorOutcome.Done(Handover(purchase, acquired, newTiles, plan.stops.map { it.at }))
    }
}
