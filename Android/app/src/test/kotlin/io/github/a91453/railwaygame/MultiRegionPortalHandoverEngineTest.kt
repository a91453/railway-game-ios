package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.MultiRegionPortalHandoverEngine as Portals
import io.github.a91453.railwaygame.MultiRegionPortalHandoverEngine.Access
import io.github.a91453.railwaygame.MultiRegionPortalHandoverEngine.CrossingKey
import io.github.a91453.railwaygame.MultiRegionPortalHandoverEngine.LockReason
import io.github.a91453.railwaygame.MultiRegionPortalHandoverEngine.Outcome
import io.github.a91453.railwaygame.MultiRegionPortalHandoverEngine.PortalRule
import io.github.a91453.railwaygame.MultiRegionPortalHandoverEngine.Rejection
import io.github.a91453.railwaygame.MultiRegionTestKit.handover
import io.github.a91453.railwaygame.PortalHandover.Direction.DOWN
import io.github.a91453.railwaygame.PortalHandover.Direction.UP
import io.github.a91453.railwaygame.RegionID.FUKUOKA
import io.github.a91453.railwaygame.RegionID.HONG_KONG
import io.github.a91453.railwaygame.RegionID.JP_HOKURIKU
import io.github.a91453.railwaygame.RegionID.JP_KANSAI
import io.github.a91453.railwaygame.RegionID.JP_NAGOYA
import io.github.a91453.railwaygame.RegionID.JP_SANYO
import io.github.a91453.railwaygame.RegionID.JP_TOKYO
import io.github.a91453.railwaygame.RegionID.ROVANIEMI
import io.github.a91453.railwaygame.RegionID.TAIWAN
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2124: the portal half of `MultiRegionEngineTests.swift` (decision
 * 1479) under its iOS names; then the same cases put to both the compiled
 * Swift engine and this one, and locks on the Swift sources.
 */
class MultiRegionPortalHandoverEngineTest {
    private val kit = MultiRegionTestKit
    private val none = emptyList<PortalHandover>()

    private fun portal(id: String) = LedgerBorderPortalCatalog.portal(id)!!

    /** Every region open and every through route bought. */
    private val everything = Access(RegionID.entries.toSet(), LedgerBorderPortalCatalog.JAPAN.map { it.id }.toSet())

    private fun turnedBack(outcome: Outcome): Outcome.TurnedBack {
        assertTrue("a locked neighbour is a turnback, not $outcome", outcome is Outcome.TurnedBack)
        return outcome as Outcome.TurnedBack
    }

    // Both ways, once each

    @Test
    fun testAHandoverIsTakenOnce() {
        val engine = Portals()
        val up = handover("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, UP, "Nozomi 2")
        assertEquals(Outcome.Forwarded(up), engine.submit(up, everything))
        assertEquals(listOf(up), engine.pending(JP_KANSAI))
        assertEquals(listOf(CrossingKey(up)), engine.seen)

        val once = engine.copy()
        assertEquals(Outcome.Duplicate(CrossingKey(up)), engine.submit(up, everything))
        assertEquals("whatever is open by then", Outcome.Duplicate(CrossingKey(up)), engine.submit(up, Access.GAME_DEFAULT))
        assertEquals("nothing changed", once, engine)

        // The same train at another time, or another train at the same time, is another crossing.
        val nextDay = handover("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, UP, "Nozomi 2", at = 30_000 + GameTime.SECONDS_PER_DAY)
        val other = handover("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, UP, "Nozomi 4")
        assertEquals(Outcome.Forwarded(nextDay), engine.submit(nextDay, everything))
        assertEquals(Outcome.Forwarded(other), engine.submit(other, everything))
        assertEquals("in the order they cross", listOf(up, other, nextDay), engine.pending(JP_KANSAI))
        assertNotEquals("the copy is another value", once, engine)
        assertEquals(listOf(up), once.queued)
    }

    @Test
    fun testEachWayHasItsOwnQueue() {
        val engine = Portals()
        val laterUp = handover("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, UP, "Nozomi 4", at = 31_000)
        val up = handover("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, UP, "Nozomi 2", at = 30_000)
        val down = handover("portal-sanyo-kansai", JP_KANSAI, JP_SANYO, DOWN, "Nozomi 1", at = 30_100)
        val east = handover("portal-tokaido-central", JP_NAGOYA, JP_KANSAI, DOWN, "Hikari 501", "hikari", at = 30_050)
        for (train in listOf(laterUp, up, down, east)) assertEquals(Outcome.Forwarded(train), engine.submit(train, everything))
        assertEquals(listOf(up, east, laterUp), engine.pending(JP_KANSAI))
        assertEquals(listOf(up, laterUp), engine.pending(JP_KANSAI, "portal-sanyo-kansai"))
        assertEquals(listOf(down), engine.pending(JP_SANYO))
        assertEquals(none, engine.pending(JP_TOKYO))

        assertEquals("none has crossed yet", none, engine.dequeue(JP_KANSAI, 29_999))
        assertEquals(listOf(up, east), engine.dequeue(JP_KANSAI, 30_500))
        assertEquals("taken once", none, engine.dequeue(JP_KANSAI, 30_500))
        assertEquals(listOf(laterUp), engine.pending(JP_KANSAI))
        assertEquals("not through that portal", none, engine.dequeue(JP_SANYO, 40_000, "portal-kanmon"))
        assertEquals(listOf(down), engine.dequeue(JP_SANYO, 40_000))
        assertEquals("at its second", listOf(laterUp), engine.dequeue(JP_KANSAI, 31_000))
        assertEquals(none, engine.queued)

        // Taken out of the queue is still taken: it does not come in again.
        assertEquals(Outcome.Duplicate(CrossingKey(up)), engine.submit(up, everything))
        assertEquals(none, engine.queued)
    }

    // A locked neighbour

    @Test
    fun testATrainForALockedRegionTurnsBackInFigures() {
        val engine = Portals()
        val onlyKyushu = Access(setOf(FUKUOKA), emptySet())
        val out = handover("portal-kanmon", FUKUOKA, JP_SANYO, UP, "Sakura 550", "sakura", 8, 40_000, 400, "follow-7")
        val (externalRevenue, turnback) = turnedBack(engine.submit(out, onlyKyushu))
        assertEquals("NT$100 for each of 400 passengers", Money(4_000_000), externalRevenue)
        assertEquals(CrossingKey(out), turnback.key)
        assertEquals(JP_SANYO, turnback.lockedRegion)
        assertEquals(LockReason.REGION_NOT_OPEN, turnback.reason)
        assertEquals(400, turnback.passengers)
        assertEquals("the camera stays on this side", "follow-7", turnback.releasedFollowToken)

        val back = turnback.returning
        assertEquals("portal-kanmon", back.portalID)
        assertEquals(JP_SANYO, back.fromRegion)
        assertEquals(FUKUOKA, back.toRegion)
        assertEquals(DOWN, back.direction)
        assertEquals("Sakura 549", back.trainNumber)
        assertEquals("sakura", back.serviceTier)
        assertEquals(8, back.carCount)
        assertEquals("half an hour away", 41_800, back.crossingTimeSeconds)
        assertEquals(0, back.delaySeconds)
        assertEquals(400, back.aboardPassengers.total)
        assertFalse(back.isFollowed)
        assertNull("the train coming back is a handover like any other", Portals.validate(back))

        // The game goes on in the one region: the train is waiting to come back, and nothing waits for the locked one.
        assertEquals(listOf(back), engine.pending(FUKUOKA))
        assertEquals(none, engine.pending(JP_SANYO))
        assertEquals(none, engine.dequeue(FUKUOKA, 41_799))
        assertEquals(listOf(back), engine.dequeue(FUKUOKA, 41_800))

        // Handed in again it is not paid for again.
        val once = engine.copy()
        assertEquals(Outcome.Duplicate(CrossingKey(out)), engine.submit(out, onlyKyushu))
        assertEquals("nor does its return come in twice", Outcome.Duplicate(CrossingKey(back)), engine.submit(back, onlyKyushu))
        assertEquals(once, engine)
    }

    @Test
    fun testARegionOpenWithoutItsThroughRouteIsLockedToo() {
        fun reason(access: Access): LockReason? {
            val out = handover("portal-kanmon", FUKUOKA, JP_SANYO, UP, "Sakura 550", "sakura", 8)
            val turnedBack = (Portals().submit(out, access) as? Outcome.TurnedBack)?.turnback?.reason
            assertEquals("the engine turns it back for the reason the access gives", turnedBack, access.lockReason(out))
            return access.lockReason(out)
        }
        assertEquals(LockReason.THROUGH_ROUTE_NOT_BOUGHT, reason(Access(setOf(FUKUOKA, JP_SANYO), emptySet())))
        assertEquals(LockReason.REGION_NOT_OPEN, reason(Access(setOf(FUKUOKA), setOf("portal-kanmon"))))
        assertEquals(
            "another portal's route is not this one's", LockReason.THROUGH_ROUTE_NOT_BOUGHT,
            reason(Access(setOf(FUKUOKA, JP_SANYO), setOf("portal-sanyo-kansai"))),
        )
        assertNull(reason(Access(setOf(FUKUOKA, JP_SANYO), setOf("portal-kanmon"))))
        assertEquals("today only Kyushu of Japan is open", LockReason.REGION_NOT_OPEN, reason(Access.GAME_DEFAULT))
        assertEquals(setOf(TAIWAN, HONG_KONG, ROVANIEMI, FUKUOKA), Access.GAME_DEFAULT.openRegions)
        assertEquals(emptySet<String>(), Access.GAME_DEFAULT.throughPortalIDs)

        // Once the region is opened and the route bought, the next train goes through.
        val engine = Portals()
        val first = handover("portal-kanmon", FUKUOKA, JP_SANYO, UP, "Sakura 550", "sakura", 8, 40_000)
        val second = handover("portal-kanmon", FUKUOKA, JP_SANYO, UP, "Sakura 552", "sakura", 8, 43_600)
        turnedBack(engine.submit(first, Access.GAME_DEFAULT))
        assertEquals(Outcome.Forwarded(second), engine.submit(second, everything))
        assertEquals(listOf(second), engine.pending(JP_SANYO))
    }

    @Test
    fun testATurnbacksPaymentNeverOverflows() {
        val full = handover("portal-kanmon", FUKUOKA, JP_SANYO, UP, tier = "sakura", cars = 8, passengers = Long.MAX_VALUE)
        assertEquals(Money(Long.MAX_VALUE), turnedBack(Portals().submit(full, Access.GAME_DEFAULT)).externalRevenue)

        // A portal's own rate and time away.
        val rule = PortalRule.of("portal-kanmon", FUKUOKA, listOf("sakura"), 8, Money(250), 600)!!
        val other = Portals()
        val out = handover("portal-kanmon", FUKUOKA, JP_SANYO, UP, tier = "sakura", cars = 8, at = 1_000, passengers = 3)
        val (revenue, turnback) = turnedBack(other.submit(out, Access.GAME_DEFAULT, rules = listOf(rule)))
        assertEquals(Money(750), revenue)
        assertEquals(1_600, turnback.returning.crossingTimeSeconds)
        val never = PortalRule.of("portal-kanmon", FUKUOKA, listOf("sakura"), 8, turnbackSeconds = Long.MAX_VALUE)!!
        val before = other.copy()
        assertEquals(
            Outcome.Rejected(Rejection.TimeOutOfRange),
            other.submit(
                handover("portal-kanmon", FUKUOKA, JP_SANYO, UP, "Sakura 2", "sakura", 8), Access.GAME_DEFAULT, rules = listOf(never),
            ),
        )
        assertEquals("nothing was taken", before, other)
    }

    // Checking a handover

    @Test
    fun testAHandoverOutOfShapeIsRejectedAndChangesNothing() {
        val engine = Portals()
        fun rejection(train: PortalHandover): Rejection? {
            val checked = Portals.validate(train)
            assertEquals(checked?.let { Outcome.Rejected(it) } ?: Outcome.Forwarded(train), engine.submit(train, everything))
            return checked
        }
        fun east(
            from: RegionID = JP_TOKYO, to: RegionID = JP_NAGOYA, direction: PortalHandover.Direction = DOWN, tier: String = "nozomi", cars: Int = 16,
            at: Long = 30_000, token: String? = null, speed: Long? = null,
        ) = handover("portal-tokaido-east", from, to, direction, tier = tier, cars = cars, at = at, token = token, speed = speed)
        assertEquals(Rejection.UnknownPortal, rejection(handover("portal-seikan", JP_TOKYO, JP_NAGOYA, DOWN)))
        assertEquals(Rejection.PortalDoesNotJoinRegions, rejection(handover("portal-kanmon", JP_KANSAI, JP_NAGOYA, DOWN)))
        assertEquals("Mizuho does not run east of Shin-Osaka", Rejection.ServiceNotThroughPortal, rejection(east(tier = "mizuho")))
        assertEquals(Rejection.FormationTooLong(16), rejection(east(cars = 17)))
        assertEquals(
            Rejection.FormationTooLong(12), rejection(handover("portal-hokuriku-south", JP_KANSAI, JP_HOKURIKU, UP, tier = "kagayaki", cars = 16)),
        )
        assertEquals(Rejection.AgainstPortalDirection, rejection(east(direction = UP)))
        assertEquals(Rejection.AgainstPortalDirection, rejection(east(from = JP_NAGOYA, to = JP_TOKYO)))
        assertEquals(Rejection.OverPortalSpeed(285), rejection(east(token = "t", speed = 290)))
        assertEquals(Rejection.TimeOutOfRange, rejection(east(at = Portals.MAXIMUM_CROSSING_SECOND + 1)))
        assertEquals("nothing was taken", Portals(), engine)

        // One region on both sides cannot even be written down.
        assertNull(PortalHandover.of("portal-kanmon", FUKUOKA, FUKUOKA, UP, "1", "sakura", "r", 8, 0, 0, PortalHandover.AboardPassengers.EMPTY))

        assertNull(rejection(handover("portal-hokuriku-south", JP_KANSAI, JP_HOKURIKU, UP, "Kagayaki 502", "kagayaki", 12)))
        assertNull(
            "290 km/h is within the Sanyo's 300",
            rejection(handover("portal-kanmon", JP_SANYO, FUKUOKA, DOWN, "Nozomi 3", token = "t", speed = 290)),
        )
    }

    @Test
    fun testATrainDrivenTooFastIsSlowedToThePortalsSpeed() {
        val east = portal("portal-tokaido-east")
        val fast = handover("portal-tokaido-east", JP_TOKYO, JP_NAGOYA, DOWN, passengers = 900, token = "t", throttle = 4, speed = 290)
        val slowed = Portals.limited(fast, east)
        assertEquals(285L, slowed.speedKmh)
        assertNull(Portals.validate(slowed))
        assertEquals("t", slowed.cameraFollowToken)
        assertEquals(4, slowed.manualDriveThrottle)
        assertEquals(fast.aboardPassengers, slowed.aboardPassengers)
        assertEquals(fast.trainNumber, slowed.trainNumber)
        assertEquals(fast.crossingTimeSeconds, slowed.crossingTimeSeconds)

        val steady = handover("portal-tokaido-east", JP_TOKYO, JP_NAGOYA, DOWN, token = "t", speed = 280)
        assertEquals(steady, Portals.limited(steady, east))
        val ridden = handover("portal-tokaido-east", JP_TOKYO, JP_NAGOYA, DOWN, token = "t")
        assertEquals(ridden, Portals.limited(ridden, east))
    }

    @Test
    fun testTheFivePortalsOfJapanEachHaveARuleBothWays() {
        assertEquals(LedgerBorderPortalCatalog.JAPAN.map { it.id }, Portals.STANDARD_RULES.map { it.portalID })
        assertEquals(
            listOf("portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east", "portal-hokuriku-south"),
            Portals.STANDARD_RULES.map { it.portalID },
        )
        val engine = Portals()
        for (spec in LedgerBorderPortalCatalog.JAPAN) {
            val rule = Portals.rule(spec.id)!!
            val upInto = checkNotNull(spec.regionAcross(rule.downInto)) { "${spec.id}: down runs into one of its two regions" }
            assertTrue(rule.maximumCarCount <= Portals.STANDARD_MAXIMUM_CAR_COUNT)
            assertEquals(Portals.STANDARD_EXTERNAL_REVENUE_PER_PASSENGER, rule.externalRevenuePerPassenger)
            assertEquals(Portals.STANDARD_TURNBACK_SECONDS, rule.turnbackSeconds)
            for (tier in rule.serviceTiers) {
                val down = handover(spec.id, upInto, rule.downInto, DOWN, "$tier 1", tier, rule.maximumCarCount)
                val up = handover(spec.id, rule.downInto, upInto, UP, "$tier 2", tier, rule.maximumCarCount)
                assertEquals("${spec.id} $tier down", Outcome.Forwarded(down), engine.submit(down, everything))
                assertEquals("${spec.id} $tier up", Outcome.Forwarded(up), engine.submit(up, everything))
                assertEquals(Outcome.Duplicate(CrossingKey(down)), engine.submit(down, everything))
            }
        }
        assertEquals("down is away from Shin-Osaka", FUKUOKA, Portals.rule("portal-kanmon")?.downInto)
        assertEquals(JP_SANYO, Portals.rule("portal-sanyo-kansai")?.downInto)
        assertEquals("down is away from Tokyo", JP_KANSAI, Portals.rule("portal-tokaido-central")?.downInto)
        assertEquals(JP_NAGOYA, Portals.rule("portal-tokaido-east")?.downInto)
        assertEquals("down is toward Tsuruga", JP_KANSAI, Portals.rule("portal-hokuriku-south")?.downInto)
        assertEquals(listOf("kagayaki", "hakutaka", "tsurugi"), Portals.rule("portal-hokuriku-south")?.serviceTiers)
        assertNull(Portals.rule("portal-seikan"))

        fun made(id: String = "p", tiers: List<String> = listOf("a"), cars: Int = 1, rate: Long = 0, away: Long = 1) =
            PortalRule.of(id, FUKUOKA, tiers, cars, Money(rate), away)
        assertNotNull(made())
        assertNull(made(id = ""))
        assertNull(made(tiers = emptyList()))
        assertNull(made(tiers = listOf("a", "a")))
        assertNull(made(tiers = listOf("")))
        assertNull(made(cars = 0))
        assertNull(made(rate = -1))
        assertNull(made(away = 0))
    }

    @Test
    fun testAPortalWithNoRuleTakesAnyServiceEitherWay() {
        val anchor = LedgerGeoAnchor.of(250_000_000, 1_210_000_000)!!
        val strait = listOf(LedgerBorderPortalSpec.of("portal-test", TAIWAN, HONG_KONG, anchor, 240, listOf("test"), null, 160)!!)
        val engine = Portals()
        val access = Access(setOf(TAIWAN, HONG_KONG), setOf("portal-test"))
        val down = handover("portal-test", TAIWAN, HONG_KONG, DOWN, "Express 1", "express")
        val alsoDown = handover("portal-test", HONG_KONG, TAIWAN, DOWN, "Express 3", "express")
        assertEquals(Outcome.Forwarded(down), engine.submit(down, access, strait))
        assertEquals(Outcome.Forwarded(alsoDown), engine.submit(alsoDown, access, strait))
        assertEquals(Rejection.FormationTooLong(16), Portals.validate(handover("portal-test", TAIWAN, HONG_KONG, DOWN, cars = 17), strait))
        assertEquals("not in the game's own catalog", Rejection.UnknownPortal, Portals.validate(down))

        val locked = handover("portal-test", TAIWAN, HONG_KONG, UP, "Express 8", "express", passengers = 10)
        val (revenue, turnback) = turnedBack(engine.submit(locked, Access.GAME_DEFAULT, strait))
        assertEquals(Money(100_000), revenue)
        assertEquals(LockReason.THROUGH_ROUTE_NOT_BOUGHT, turnback.reason)
        assertEquals("Express 7", turnback.returning.trainNumber)
        assertEquals(31_800, turnback.returning.crossingTimeSeconds)
    }

    @Test
    fun testATrainComesBackUnderItsPairedNumber() {
        assertEquals("Nozomi 2", Portals.returnTrainNumber("Nozomi 1"))
        assertEquals("Nozomi 1", Portals.returnTrainNumber("Nozomi 2"))
        assertEquals("Sakura 549", Portals.returnTrainNumber("Sakura 550"))
        assertEquals("Kodama 1", Portals.returnTrainNumber("Kodama 0"))
        assertEquals("Tsurugi R", Portals.returnTrainNumber("Tsurugi"))
        assertEquals("9001A R", Portals.returnTrainNumber("9001A"))
        assertEquals("too long to be a number", "12345678901 R", Portals.returnTrainNumber("12345678901"))
        assertEquals("のぞみ 226", Portals.returnTrainNumber("のぞみ 225"))
    }

    // Tokyo to Kyushu

    @Test
    fun testATrainIsRelayedFromTokyoToKyushuThroughFourPortals() {
        val engine = Portals()
        val token = "follow-nozomi-1"
        // Tokyo → Nagoya → Kansai → Sanyo → Kyushu.
        val onward = listOf("portal-tokaido-central" to 27_600L, "portal-sanyo-kansai" to 33_000L, "portal-kanmon" to 39_000L)
        var current = handover("portal-tokaido-east", JP_TOKYO, JP_NAGOYA, DOWN, at = 24_000, passengers = 1_100, token = token, throttle = 2, speed = 270)
        val entered = mutableListOf<RegionID>()
        val crossed = mutableListOf<String>()
        for (step in 0..onward.size) {
            assertEquals(current.portalID, Outcome.Forwarded(current), engine.submit(current, everything))
            assertEquals(Outcome.Duplicate(CrossingKey(current)), engine.submit(current, everything))
            assertEquals(listOf(current), engine.dequeue(current.toRegion, current.crossingTimeSeconds))
            entered += current.toRegion
            crossed += current.portalID
            assertEquals("one train number on every map", "Nozomi 1", current.trainNumber)
            assertEquals(DOWN, current.direction)
            assertEquals("the camera goes with it", token, current.cameraFollowToken)
            assertEquals(2, current.manualDriveThrottle)
            assertEquals(270L, current.speedKmh)
            assertEquals(1_100, current.aboardPassengers.total)
            assertEquals(16, current.carCount)
            if (step < onward.size) current = Portals.onward(current, portal(onward[step].first), onward[step].second)!!
        }
        assertEquals(listOf(JP_NAGOYA, JP_KANSAI, JP_SANYO, FUKUOKA), entered)
        assertEquals(listOf("portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"), crossed)
        assertEquals(none, engine.queued)
        assertEquals(listOf(24_000L, 27_600L, 33_000L, 39_000L), engine.seen.map { it.crossingTimeSeconds })

        // And back up the same four, Kyushu to Tokyo.
        var back = handover("portal-kanmon", FUKUOKA, JP_SANYO, UP, "Nozomi 2", at = 50_000)
        val returned = mutableListOf(back.toRegion)
        assertEquals(Outcome.Forwarded(back), engine.submit(back, everything))
        for ((portalID, second) in listOf("portal-sanyo-kansai" to 56_000L, "portal-tokaido-central" to 61_400L, "portal-tokaido-east" to 65_000L)) {
            back = Portals.onward(back, portal(portalID), second)!!
            assertEquals(portalID, Outcome.Forwarded(back), engine.submit(back, everything))
            returned += back.toRegion
        }
        assertEquals(listOf(JP_SANYO, JP_KANSAI, JP_NAGOYA, JP_TOKYO), returned)
    }

    @Test
    fun testTheRelayStopsAtALockedRegionAndTheGameGoesOn() {
        val engine = Portals()
        val eastOnly = Access(setOf(JP_TOKYO, JP_NAGOYA, JP_KANSAI), setOf("portal-tokaido-east", "portal-tokaido-central"))
        val first = handover("portal-tokaido-east", JP_TOKYO, JP_NAGOYA, DOWN, at = 24_000, passengers = 800, token = "follow-1")
        assertEquals(Outcome.Forwarded(first), engine.submit(first, eastOnly))
        val second = Portals.onward(first, portal("portal-tokaido-central"), 27_600)!!
        assertEquals(Outcome.Forwarded(second), engine.submit(second, eastOnly))
        val third = Portals.onward(second, portal("portal-sanyo-kansai"), 33_000)!!
        val (revenue, turnback) = turnedBack(engine.submit(third, eastOnly))
        assertEquals(Money(8_000_000), revenue)
        assertEquals(JP_SANYO, turnback.lockedRegion)
        assertEquals(LockReason.REGION_NOT_OPEN, turnback.reason)
        assertEquals("follow-1", turnback.releasedFollowToken)
        assertEquals("Nozomi 2", turnback.returning.trainNumber)
        assertEquals(UP, turnback.returning.direction)
        assertEquals(JP_KANSAI, turnback.returning.toRegion)
        assertNull(Portals.validate(turnback.returning))
        assertEquals("nothing waits for a region that is not there", none, engine.pending(JP_SANYO))
        assertEquals(listOf(second, turnback.returning), engine.pending(JP_KANSAI))

        // The train that came back goes on up toward Tokyo.
        val home = Portals.onward(turnback.returning, portal("portal-tokaido-central"), 38_000)!!
        assertEquals(JP_NAGOYA, home.toRegion)
        assertEquals(Outcome.Forwarded(home), engine.submit(home, eastOnly))
    }

    @Test
    fun testTheNextPortalMustBeOnTheWay() {
        val arrived = handover("portal-tokaido-east", JP_TOKYO, JP_NAGOYA, DOWN, at = 24_000, passengers = 5)
        assertNull("not Nagoya's portal", Portals.onward(arrived, portal("portal-kanmon"), 30_000))
        assertNull("the way it came", Portals.onward(arrived, portal("portal-tokaido-east"), 30_000))
        assertNull("before it came", Portals.onward(arrived, portal("portal-tokaido-central"), 23_999))
        val aboard = PortalHandover.AboardPassengers.of(4, listOf(PortalHandover.HubCount.of("shin-osaka", 3)!!))!!
        val next = Portals.onward(arrived, portal("portal-tokaido-central"), 24_000, 90, aboard)!!
        assertEquals(JP_NAGOYA, next.fromRegion)
        assertEquals(JP_KANSAI, next.toRegion)
        assertEquals(90, next.delaySeconds)
        assertEquals(aboard, next.aboardPassengers)
    }

    // Forgetting and coding

    @Test
    fun testForgottenCrossingsAreNeverTakenAgain() {
        val engine = Portals()
        val early = handover("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, UP, "Nozomi 2", at = 30_000)
        val late = handover("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, UP, "Nozomi 4", at = 60_000)
        assertEquals(Outcome.Forwarded(early), engine.submit(early, everything))
        assertEquals(Outcome.Forwarded(late), engine.submit(late, everything))

        engine.forget(10)
        assertEquals("nothing is that old", 2, engine.seen.size)
        engine.forget(50_000)
        assertEquals(50_000, engine.forgottenBeforeSeconds)
        assertEquals(listOf(CrossingKey(late)), engine.seen)
        assertEquals("a train still waiting stays waiting", listOf(early, late), engine.pending(JP_KANSAI))
        assertEquals("not taken twice", Outcome.Rejected(Rejection.Stale), engine.submit(early, everything))
        assertEquals(Outcome.Duplicate(CrossingKey(late)), engine.submit(late, everything))
        assertEquals(listOf(early, late), engine.pending(JP_KANSAI))

        engine.forget(40_000)
        assertEquals("it does not remember again", 50_000, engine.forgottenBeforeSeconds)
        val atTheLine = handover("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, UP, "Nozomi 6", at = 50_000)
        assertEquals(Outcome.Forwarded(atTheLine), engine.submit(atTheLine, everything))
    }

    @Test
    fun testAHandoverEngineReadsBackWhatItWrote() {
        val engine = Portals()
        kit.roundTrip(engine, { it.toJson() }, Portals::fromJson)
        assertEquals("all of it may be left out", engine, Portals.fromJson(MultiRegionLedgerJson.parse("{}")))
        val trains = listOf(
            handover("portal-sanyo-kansai", JP_SANYO, JP_KANSAI, UP, "Nozomi 2", at = 30_000, passengers = 700, token = "f", speed = 250),
            handover("portal-sanyo-kansai", JP_KANSAI, JP_SANYO, DOWN, "Nozomi 1", at = 30_100),
            handover("portal-kanmon", FUKUOKA, JP_SANYO, UP, "Sakura 550", "sakura", 8, 40_000, 400),
        )
        for (train in trains) engine.submit(train, Access(setOf(JP_KANSAI, FUKUOKA), setOf("portal-sanyo-kansai")))
        engine.forget(30_050)
        assertEquals("one forwarded, two turned back and waiting to return", 3, engine.queued.size)
        assertEquals(listOf(JP_KANSAI, JP_KANSAI, FUKUOKA), engine.queued.map { it.toRegion })
        assertEquals("the first crossing forgotten, the other two and their returns kept", 4, engine.seen.size)
        kit.roundTrip(engine, { it.toJson() }, Portals::fromJson)
        kit.roundTrip(CrossingKey(trains[0]), { it.toJson() }, CrossingKey::fromJson)

        fun key(portal: String, second: Long) = """{"portalID":"$portal","trainNumber":"1","crossingTimeSeconds":$second}"""
        kit.refusesJson("crossings out of order", """{"seen":[${key("b", 5)},${key("a", 1)}]}""", Portals::fromJson)
        kit.refusesJson("a crossing twice", """{"seen":[${key("a", 1)},${key("a", 1)}]}""", Portals::fromJson)
        kit.refusesJson(
            "a crossing from before what it has forgotten", """{"forgottenBeforeSeconds":10,"seen":[${key("a", 1)}]}""", Portals::fromJson,
        )
        kit.refusesJson("a time below zero", """{"forgottenBeforeSeconds":-1}""", Portals::fromJson)
        val train = kit.json(trains[0].toJson())
        Portals.fromJson(MultiRegionLedgerJson.parse("{\"queued\":[$train]}"))
        kit.refusesJson("a train waiting twice", "{\"queued\":[$train,$train]}", Portals::fromJson)
    }

    // The same cases put to the compiled Swift engine

    @Test
    fun handoversAreSwifts() {
        val lines = mutableListOf<String>()
        val random = MultiRegionTestKit.Draws(5)
        val japan = LedgerBorderPortalCatalog.JAPAN
        val ids = japan.map { it.id } + "portal-seikan"
        val tiers = listOf("nozomi", "hikari", "sakura", "kagayaki")
        val trains = listOf("Nozomi 1", "Nozomi 2", "Sakura 9", "のぞみ 5", "が", "が 2", "Tsurugi")
        repeat(20) {
            val engine = Portals()
            repeat(500) step@{
                val operation = random.next(12)
                if (operation == 0L) {
                    val region = RegionID.entries[random.index(9)]
                    lines += kit.json(engine.dequeue(region, random.next(20_000)).map { it.toJson() })
                    return@step
                }
                if (operation == 1L) {
                    engine.forget(random.next(4_000))
                    lines += "${engine.seen.size} ${engine.forgottenBeforeSeconds}"
                    return@step
                }
                val id = ids[if (random.next(60) == 0L) 5 else random.index(5)]
                val spec = LedgerBorderPortalCatalog.portal(id) ?: japan[0]
                val down = random.next(2) == 0L
                val wrong = random.next(12) == 0L
                val rule = Portals.rule(spec.id)!!
                val upInto = spec.regionAcross(rule.downInto)!!
                val from = if (down != wrong) upInto else rule.downInto
                val to = if (down != wrong) rule.downInto else upInto
                val train = trains[random.index(7)]
                val tier = if (random.next(8) == 0L) tiers[random.index(4)] else rule.serviceTiers[random.index(rule.serviceTiers.size)]
                val cars = 1 + random.index(17)
                val at = if (random.next(30) == 0L) Portals.MAXIMUM_CROSSING_SECOND + random.next(2) else random.next(100) * 200
                val people = if (random.next(20) == 0L) Long.MAX_VALUE / 2 else random.next(1_500)
                val token = if (random.next(3) == 0L) "t${random.next(9)}" else null
                val throttle = if (random.next(4) == 0L) random.index(5) else null
                val brake = if ((throttle ?: 0) == 0 && random.next(4) == 0L) random.index(8) else null
                val speed = if (random.next(4) == 0L) random.next(320) else null
                val handover = PortalHandover.of(
                    id, from, to, if (down) DOWN else UP, train, tier, "n700s", cars, at, random.next(100) - 20,
                    PortalHandover.AboardPassengers.of(people, emptyList())!!, token, throttle, brake, speed,
                )!!
                if (operation == 2L) {
                    val next = japan[random.index(5)]
                    lines += Portals.onward(handover, next, random.next(20_000))?.let { kit.json(it.toJson()) } ?: "nil"
                    lines += kit.json(Portals.limited(handover, next).toJson())
                    return@step
                }
                val regions = RegionID.entries.filter { random.next(4) != 0L }.toSet()
                val through = ids.filter { random.next(4) != 0L }.toSet()
                lines += when (val outcome = engine.submit(handover, Access(regions, through))) {
                    is Outcome.Forwarded -> "forwarded ${kit.json(outcome.handover.toJson())}"
                    is Outcome.Duplicate -> "duplicate ${kit.json(outcome.key.toJson())}"
                    is Outcome.Rejected -> "rejected ${name(outcome.rejection)}"
                    is Outcome.TurnedBack -> with(outcome.turnback) {
                        "turned ${outcome.externalRevenue.amount} ${kit.json(key.toJson())} ${lockedRegion.rawValue} ${reason.rawValue} " +
                            "$passengers ${kit.json(returning.toJson())} ${releasedFollowToken ?: "-"}"
                    }
                }
            }
            lines += kit.json(engine.toJson())
            kit.roundTrip(engine, { it.toJson() }, Portals::fromJson)
        }
        assertEquals("10860 219da0ea5143c4fbfcc60b25417a9af1fb455ce5241e3bd213ee339f751fdea7", kit.digest(lines))
    }

    private fun name(rejection: Rejection): String {
        val name = rejection.javaClass.simpleName.replaceFirstChar { it.lowercase() }
        return when (rejection) {
            is Rejection.FormationTooLong -> "$name ${rejection.maximumCarCount}"
            is Rejection.OverPortalSpeed -> "$name ${rejection.limitKmh}"
            else -> name
        }
    }

    @Test
    fun returnNumbersAreSwifts() {
        val numbers = listOf(
            "", "1", "0", "Nozomi 001", "Nozomi 100", "x999999999", "x999999998", "x1234567890", "のぞみ 225", "のぞみ ２２５", "9001A", "A-7", "7 ",
            "٣", "e\u03014", "🚄8",
        )
        assertEquals("16 a902502b41ffd67161556c7eec5879cc21fe3a79deb39c9ee397639ef6d54e1b", kit.digest(numbers.map(Portals::returnTrainNumber)))
    }

    /** A name written with a joined or a separate mark is one name, and names go by their scalars, not their UTF-16 units. */
    @Test
    fun namesAreOrderedAsSwiftOrdersThem() {
        val words = listOf(
            "", "a", "B", "b", "é", "e\u0301", "ez", "f", "が", "か\u3099", "か", "き", "\uff5e", "\uD83D\uDE00", "\ue000", "ab", "Å", "\u212b",
        )
        val lines = words.map { first ->
            words.joinToString("") { second ->
                val order = CrossingKey("p", first, 0).compareTo(CrossingKey("p", second, 0))
                if (order < 0) "<" else if (order == 0) "=" else ">"
            }
        }
        assertEquals("18 b0f9466bc1562f16907833c5318da30fffeac6685e2cabb882edf2835a2ae03a", kit.digest(lines))
        // Swift 6.4.3 puts "が R" after "が" but before the same "が" written as two scalars; here equal names have one place.
        assertTrue(CrossingKey("p", "が R", 0) > CrossingKey("p", "が", 0))
        assertTrue(CrossingKey("p", "が R", 0) > CrossingKey("p", "か\u3099", 0))
        val joined = CrossingKey("p", "が", 0)
        val separate = CrossingKey("p", "か\u3099", 0)
        assertEquals(joined, separate)
        assertEquals(joined.hashCode(), separate.hashCode())
        assertNotEquals(joined, CrossingKey("p", "か", 0))
        assertNotEquals(joined, CrossingKey("q", "が", 0))
        assertNotEquals(joined, CrossingKey("p", "が", 1))
    }

    // Held to iOS

    @Test
    fun wholeNumbersOnly() = kit.assertWholeNumbersOnly("MultiRegionPortalHandoverEngine.kt")

    /** As in [MultiRegionLedgerEngineTest]: when one is not the same, port the change first, then write the new number. */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        assertEquals(
            mapOf(
                "MultiRegionPortalHandoverEngine.swift" to "2fbe81f1da17c1de80cc427fbfde571a30d1e508b93f66eb8ad481e2f17fc284",
                "MultiRegionEngineTests.swift" to "4452ea4a029ffd064a6836bba579af973d3852e046a713555f28a5cef4165cd5",
            ),
            mapOf(
                "MultiRegionPortalHandoverEngine.swift" to kit.codeLock(kit.swift("Sources/GameCore/World/MultiRegionPortalHandoverEngine.swift")),
                "MultiRegionEngineTests.swift" to
                    kit.codeLock(kit.swift("Tests/GameCoreTests/MultiRegionEngineTests.swift").substringBefore("// MARK: The tunnel")),
            ),
        )
    }
}
