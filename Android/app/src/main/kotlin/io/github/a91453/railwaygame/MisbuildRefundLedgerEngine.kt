package io.github.a91453.railwaygame

/*
 * Decision 2134 (iOS decision 1800): what was paid lately for track, stations
 * and the company's buildings, so that one taken down soon after it was built
 * by mistake gives part of its price back. A 1:1 port of GameCore's
 * `Economy/MisbuildRefundLedger.swift`.
 *
 * Pure values: what Swift does to a `GameWorld` in place, this answers as a
 * new ledger and the amounts to book. GameCore stays the one authority for a
 * world's money, and nothing in the app reads this yet. Times are game
 * seconds, amounts [Money]. Change iOS first: the tests read the Swift source.
 */

/** The payments a world still remembers, by the game's clock. Empty while the refund window is 0. */
internal data class MisbuildRefundLedger(
    /** In the order paid. */
    val entries: List<Entry> = emptyList(),
) : MultiRegionEncodable {
    /** What was paid for; the names are those of iOS's `AssetRecord.Kind` too. */
    enum class Kind(override val rawValue: String) : MultiRegionRawValue {
        /** A track edge, by its number. */
        TRACK("track"),

        /** A station, by its ID. */
        STATION("station"),

        /** A building of the company's, by its ID. */
        BUILDING("building"),
    }

    /** One payment. A track edge lengthened later has one more. */
    data class Entry(
        val kind: Kind,
        val owner: Long,
        /** When it was paid, in game seconds. */
        val paidAt: Long,
        /** What left the company's cash. */
        val paid: Money,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "kind" to kind.toJson(),
            "owner" to MultiRegionJson.number(owner),
            "paidAt" to MultiRegionJson.number(paidAt),
            "paid" to paid.toJson(),
        )

        companion object {
            fun fromJson(json: JsonValue): Entry {
                val members = MultiRegionJsonObject(json)
                return Entry(
                    kind = members.enum("kind"),
                    owner = members.long("owner"),
                    paidAt = members.long("paidAt"),
                    paid = Money.fromJson(members.value("paid")),
                )
            }
        }
    }

    /** A part of a split track edge: its number and its length. */
    data class TrackPart(val edge: Long, val length: Long)

    val isEmpty: Boolean get() = entries.isEmpty()

    /** With [paid] for [owner] at [now] remembered: all together no more than [MAXIMUM_ASSET_COST]. */
    fun record(kind: Kind, owner: Long, paid: Money, now: Long): MisbuildRefundLedger {
        val room = entries.fold(MAXIMUM_ASSET_COST) { left, entry -> Math.subtractExact(left, entry.paid.amount) }
        val kept = minOf(paid, Money(room))
        if (kept <= Money.ZERO) return this
        return MisbuildRefundLedger(entries + Entry(kind, owner, paidAt = now, paid = kept))
    }

    /**
     * What was paid for [owner] no more than [window] seconds before [now],
     * together; `null` when nothing was.
     */
    fun paid(kind: Kind, owner: Long, now: Long, window: Long): Money? {
        val live = entries.filter { it.kind == kind && it.owner == owner && isLive(it, now, window) }
        return if (live.isEmpty()) null else live.fold(Money.ZERO) { sum, entry -> sum + entry.paid }
    }

    /** Without what was paid for [owner]: it is gone. */
    fun forget(kind: Kind, owner: Long): MisbuildRefundLedger =
        MisbuildRefundLedger(entries.filterNot { it.kind == kind && it.owner == owner })

    /** Without the payments the window has closed on. */
    fun prune(now: Long, window: Long): MisbuildRefundLedger =
        MisbuildRefundLedger(entries.filter { isLive(it, now, window) })

    /**
     * With the payments for track edge [edge] shared between the two it was
     * split into, by length: rounded down for the first, the rest to the
     * second. A part that comes to nothing is not remembered.
     */
    fun splitTrack(edge: Long, first: TrackPart, second: TrackPart): MisbuildRefundLedger {
        if (entries.none { it.kind == Kind.TRACK && it.owner == edge }) return this
        return MisbuildRefundLedger(
            entries.flatMap { entry ->
                if (entry.kind != Kind.TRACK || entry.owner != edge) return@flatMap listOf(entry)
                val share = WorldRuleModifiers.share(
                    entry.paid,
                    numerator = first.length,
                    denominator = Math.addExact(first.length, second.length),
                )
                listOf(first.edge to share, second.edge to entry.paid - share).mapNotNull { (owner, paid) ->
                    if (paid > Money.ZERO) entry.copy(owner = owner, paid = paid) else null
                }
            },
        )
    }

    override fun toJson(): JsonValue = MultiRegionJson.array(entries)

    companion object {
        /** The most the payments may come to together (iOS `CompanyAccounts.maximumAssetCost`): 2^50. */
        const val MAXIMUM_ASSET_COST: Long = 1L shl 50

        fun fromJson(json: JsonValue): MisbuildRefundLedger = MisbuildRefundLedger(MultiRegionJson.list(json, Entry::fromJson))

        /** Whether [entry] was paid no more than [window] seconds before [now], and not after it. */
        private fun isLive(entry: Entry, now: Long, window: Long): Boolean {
            if (window <= 0L) return false
            // Paid at or before now, the age is below 0 only when it overflowed.
            return entry.paidAt <= now && now - entry.paidAt in 0L..window
        }
    }
}

/** What taking something down leaves: the payments still remembered and the amounts to book. */
internal data class MisbuildDemolition(
    val ledger: MisbuildRefundLedger,
    /** What is given back; nothing when it was not paid for within the window. */
    val refund: Money,
    /** What the balance goes up by: [refund], or nothing with unlimited funds, which no payment moves. */
    val cashReceived: Money,
    /** Booked as a sale's price and the book value sold (a managed company's; free play keeps no accounts). */
    val saleProceeds: Money,
    val saleBookValue: Money,
    /** The book value written off when nothing is given back (a managed company's). */
    val writeOff: Money,
)

/** The rules of the refund that Swift keeps on `GameWorld`, on values. */
internal object MisbuildRefundEngine {
    /** What demolishing [owner] now would give back, or `null` when it was not paid for within the window. */
    fun refund(
        ledger: MisbuildRefundLedger,
        rules: WorldRuleModifiers,
        kind: MisbuildRefundLedger.Kind,
        owner: Long,
        now: Long,
    ): Money? = ledger.paid(kind, owner, now, rules.misbuildRefundWindowSeconds)?.let(rules::misbuildRefund)

    /**
     * [ledger] with [paid] for [owner] remembered and the closed payments
     * forgotten. With unlimited funds nothing left the cash, so nothing is.
     */
    fun recordPayment(
        ledger: MisbuildRefundLedger,
        rules: WorldRuleModifiers,
        kind: MisbuildRefundLedger.Kind,
        owner: Long,
        paid: Money,
        now: Long,
        unlimitedFunds: Boolean = false,
    ): MisbuildRefundLedger {
        val window = rules.misbuildRefundWindowSeconds
        if (window <= 0L || paid <= Money.ZERO || unlimitedFunds) return ledger
        return ledger.prune(now, window).record(kind, owner, paid, now)
    }

    /**
     * Takes demolished [owner], still worth [bookValue] on the books, off
     * them: written off, or within the window its refund is received, once,
     * and booked as a sale's is, so the loss is the book value less the
     * refund. Free play is paid back too, as it paid.
     */
    fun demolish(
        ledger: MisbuildRefundLedger,
        rules: WorldRuleModifiers,
        kind: MisbuildRefundLedger.Kind,
        owner: Long,
        now: Long,
        bookValue: Money,
        managed: Boolean,
        unlimitedFunds: Boolean = false,
    ): MisbuildDemolition {
        val refund = refund(ledger, rules, kind, owner, now) ?: Money.ZERO
        val refunded = refund > Money.ZERO
        return MisbuildDemolition(
            ledger = ledger.forget(kind, owner),
            refund = refund,
            cashReceived = if (unlimitedFunds) Money.ZERO else refund,
            saleProceeds = if (managed) refund else Money.ZERO,
            saleBookValue = if (managed && refunded) bookValue else Money.ZERO,
            writeOff = if (managed && !refunded) bookValue else Money.ZERO,
        )
    }

    /**
     * Why the payments remembered break a rule at [now], or `null`. [exists]
     * says whether the world has the track edge, station or building.
     */
    fun problem(
        ledger: MisbuildRefundLedger,
        now: Long,
        exists: (kind: MisbuildRefundLedger.Kind, owner: Long) -> Boolean,
    ): String? {
        val entries = ledger.entries
        val limit = MisbuildRefundLedger.MAXIMUM_ASSET_COST
        val listed = entries.zipWithNext().all { (earlier, later) -> earlier.paidAt <= later.paidAt } &&
            (entries.lastOrNull()?.let { it.paidAt <= now } ?: true) &&
            entries.all { it.paid.amount in 1L..limit }
        if (!listed) {
            return "Payments that may be refunded are listed in the order paid, none after now, each of an amount within bounds."
        }
        var total = 0L
        for (entry in entries) {
            if (!exists(entry.kind, entry.owner)) {
                return "A payment that may be refunded names a ${entry.kind.rawValue} that does not exist."
            }
            // Both are at most 2^50, so the sum cannot overflow.
            total += entry.paid.amount
            if (total > limit) return "The payments that may be refunded are out of range."
        }
        return null
    }
}
