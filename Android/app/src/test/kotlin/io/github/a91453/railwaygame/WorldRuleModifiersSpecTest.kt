package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2134: [WorldRuleModifiers] against GameCore's
 * `Economy/WorldRuleModifiers.swift`: the values worked out by hand in
 * `Tests/GameCoreTests/WorldRuleModifiersTests.swift`, and the ranges, the
 * defaults and the presets read from the Swift source.
 */
class WorldRuleModifiersSpecTest {
    private val swift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Economy/WorldRuleModifiers.swift").readText()
    }

    private val custom = WorldRuleModifiers(
        revenueMultiplierPermille = 1_750L, constructionCostMultiplierPermille = 500L,
        maintenanceCostMultiplierPermille = 1_333L, misbuildRefundWindowSeconds = 90L, misbuildRefundPermille = 333L,
    )
    private val presets = listOf(
        WorldRuleModifiers.STANDARD, WorldRuleModifiers.SANDBOX, WorldRuleModifiers.FORGIVING_BUILDER, custom,
    )

    private fun decode(json: String) = WorldRuleModifiers.fromJson(MultiRegionJson.parse(json))

    private fun figures(rules: WorldRuleModifiers) = listOf(
        rules.revenueMultiplierPermille, rules.constructionCostMultiplierPermille, rules.maintenanceCostMultiplierPermille,
        rules.misbuildRefundWindowSeconds, rules.misbuildRefundPermille,
    )

    private fun swiftNumber(raw: String): Long = raw.replace("_", "").toLong()

    // region The Swift source

    @Test
    fun rangesAreThoseOfTheSwiftSource() {
        val ranges = Regex("""static let (\w+Range) = ([\d_]+)\.\.\.([\d_]+)""").findAll(swift)
            .associate { it.groupValues[1] to swiftNumber(it.groupValues[2])..swiftNumber(it.groupValues[3]) }
        assertEquals(
            mapOf(
                "revenueRange" to WorldRuleModifiers.REVENUE_RANGE,
                "costRange" to WorldRuleModifiers.COST_RANGE,
                "refundWindowRange" to WorldRuleModifiers.REFUND_WINDOW_RANGE,
                "refundRange" to WorldRuleModifiers.REFUND_RANGE,
            ),
            ranges,
        )
    }

    @Test
    fun defaultsAndPresetsAreThoseOfTheSwiftSource() {
        val signature = swift.substringAfter("public init(\n").substringBefore(") {")
        val defaults = Regex("""(\w+): (?:Bool|Int) = ([\w]+)""").findAll(signature).associate { it.groupValues[1] to it.groupValues[2] }
        val members = (WorldRuleModifiers.STANDARD.toJson() as JsonValue.Object).members
        assertEquals(members.keys, defaults.keys)
        for ((key, value) in defaults) {
            val expected = when (value) {
                "true", "false" -> JsonValue.Bool(value.toBoolean())
                else -> JsonValue.Number(swiftNumber(value))
            }
            assertEquals(key, expected, members[key])
        }

        assertTrue(swift.contains("static let standard = WorldRuleModifiers()\n"))
        assertTrue(
            swift.contains("static let sandbox = WorldRuleModifiers(noCosts: true, noVehicleRetirement: true, misbuildRefundWindowSeconds: 60)"),
        )
        assertTrue(
            swift.contains("static let forgivingBuilder = WorldRuleModifiers(misbuildRefundWindowSeconds: 60, misbuildRefundPermille: 750)"),
        )
    }

    // endregion

    // region The values

    @Test
    fun presetsHoldTheirRules() {
        assertEquals(WorldRuleModifiers.STANDARD, WorldRuleModifiers())
        assertEquals(listOf(1_000L, 1_000L, 1_000L, 0L, 750L), figures(WorldRuleModifiers.STANDARD))
        assertTrue(!WorldRuleModifiers.STANDARD.noCosts && !WorldRuleModifiers.STANDARD.noVehicleRetirement)
        assertTrue(WorldRuleModifiers.SANDBOX.noCosts && WorldRuleModifiers.SANDBOX.noVehicleRetirement)
        assertEquals(60L, WorldRuleModifiers.SANDBOX.misbuildRefundWindowSeconds)
        assertEquals(60L, WorldRuleModifiers.FORGIVING_BUILDER.misbuildRefundWindowSeconds)
        assertEquals(750L, WorldRuleModifiers.FORGIVING_BUILDER.misbuildRefundPermille)
        assertEquals(4, presets.toSet().size)
    }

    @Test
    fun everyValueIsBroughtIntoItsRange() {
        val low = WorldRuleModifiers(
            revenueMultiplierPermille = 0L, constructionCostMultiplierPermille = -1L, maintenanceCostMultiplierPermille = -1L,
            misbuildRefundWindowSeconds = -1L, misbuildRefundPermille = -1L,
        )
        assertEquals(listOf(250L, 0L, 0L, 0L, 0L), figures(low))
        // As setting each one does in Swift.
        val high = WorldRuleModifiers()
            .copy(revenueMultiplierPermille = Long.MAX_VALUE)
            .copy(constructionCostMultiplierPermille = Long.MAX_VALUE)
            .copy(maintenanceCostMultiplierPermille = Long.MAX_VALUE)
            .copy(misbuildRefundWindowSeconds = Long.MAX_VALUE)
            .copy(misbuildRefundPermille = Long.MAX_VALUE)
        assertEquals(listOf(3_000L, 3_000L, 3_000L, 86_400L, 1_000L), figures(high))
    }

    @Test
    fun aCopyChangesOnlyWhatItIsGivenAndEqualityReadsEveryValue() {
        assertEquals(custom, custom.copy())
        assertEquals(custom.hashCode(), custom.copy().hashCode())
        val changed = listOf(
            custom.copy(noCosts = true), custom.copy(noVehicleRetirement = true), custom.copy(revenueMultiplierPermille = 1_751L),
            custom.copy(constructionCostMultiplierPermille = 501L), custom.copy(maintenanceCostMultiplierPermille = 1_334L),
            custom.copy(misbuildRefundWindowSeconds = 91L), custom.copy(misbuildRefundPermille = 334L),
        )
        for (rules in changed) assertNotEquals(custom, rules)
        assertEquals(changed.size, changed.toSet().size)
    }

    // endregion

    // region Amounts

    @Test
    fun amountsAreExactAndNeverOverflow() {
        for (amount in listOf(0L, 1L, 999L, 1_000L, 123_456_789L, Long.MAX_VALUE)) {
            assertEquals(Money(amount), WorldRuleModifiers.scaled(Money(amount), 1_000L))
        }
        assertEquals("half up", Money(2L), WorldRuleModifiers.scaled(Money(1L), 1_500L))
        assertEquals(Money(1L), WorldRuleModifiers.scaled(Money(1L), 1_499L))
        assertEquals(Money(2_500L), WorldRuleModifiers.scaled(Money(10_001L), 250L))
        assertEquals(Money(Long.MAX_VALUE), WorldRuleModifiers.scaled(Money(Long.MAX_VALUE), 3_000L))
        assertEquals("nothing or less stays as it is", Money(-5_000L), WorldRuleModifiers.scaled(Money(-5_000L), 3_000L))
        assertEquals(Money.ZERO, WorldRuleModifiers.scaled(Money(Long.MAX_VALUE), 0L))
    }

    @Test
    fun scalingStopsExactlyWhereALongEnds() {
        // At 3000 the amount is tripled: a third of the most is the last that fits.
        val third = Long.MAX_VALUE / 3L
        assertEquals(Money(third * 3L), WorldRuleModifiers.scaled(Money(third), 3_000L))
        assertEquals(Money(Long.MAX_VALUE), WorldRuleModifiers.scaled(Money(third + 1L), 3_000L))
    }

    @Test
    fun aRefundIsRoundedDownAndNeverMoreThanWasPaid() {
        assertEquals(Money(750L), WorldRuleModifiers.FORGIVING_BUILDER.misbuildRefund(Money(1_001L)))
        assertEquals(Money(Long.MAX_VALUE), WorldRuleModifiers(misbuildRefundPermille = 1_000L).misbuildRefund(Money(Long.MAX_VALUE)))
        assertEquals(Money.ZERO, WorldRuleModifiers(misbuildRefundPermille = 0L).misbuildRefund(Money(1_000L)))
        assertEquals(Money.ZERO, WorldRuleModifiers.FORGIVING_BUILDER.misbuildRefund(Money.ZERO))
        assertEquals(Money.ZERO, WorldRuleModifiers.FORGIVING_BUILDER.misbuildRefund(Money(-1_000L)))
    }

    @Test
    fun aShareIsExactPastALongAndThrowsWhereSwiftTraps() {
        // The product is 2^63 - 1 squared; the quotient still fits.
        assertEquals(Money(Long.MAX_VALUE), WorldRuleModifiers.share(Money(Long.MAX_VALUE), Long.MAX_VALUE, Long.MAX_VALUE))
        assertEquals(Money(Long.MAX_VALUE / 2L), WorldRuleModifiers.share(Money(Long.MAX_VALUE), 1L, 2L))
        assertThrows(ArithmeticException::class.java) { WorldRuleModifiers.share(Money(1L), 1L, 0L) }
        assertThrows(ArithmeticException::class.java) { WorldRuleModifiers.share(Money(Long.MAX_VALUE), 2L, 1L) }
    }

    @Test
    fun eachKindOfMoneyTakesItsOwnMultiplier() {
        val amount = Money(10_000L)
        assertEquals(Money(17_500L), custom.revenue(amount))
        assertEquals(Money(5_000L), custom.constructionCost(amount))
        assertEquals(Money(13_330L), custom.maintenanceCost(amount))
        assertEquals(amount, custom.otherCost(amount))
        for (cost in listOf(WorldRuleModifiers::constructionCost, WorldRuleModifiers::maintenanceCost, WorldRuleModifiers::otherCost)) {
            assertEquals("the standard rules change nothing", amount, cost(WorldRuleModifiers.STANDARD, amount))
            assertEquals("a sandbox charges nothing", Money.ZERO, cost(WorldRuleModifiers.SANDBOX, amount))
        }
        assertEquals("a sandbox still earns", amount, WorldRuleModifiers.SANDBOX.revenue(amount))
        // Costs nothing even with a multiplier set beside it.
        assertEquals(Money.ZERO, custom.copy(noCosts = true).constructionCost(amount))
    }

    @Test
    fun aWorldChargesItsPricesTimesTheMultiplier() {
        val costs = WorldRuleConstructionCosts(Money(9_000L), Money(720_000L), Money(360_000L), Money(36_000L))
        assertEquals(costs, WorldRuleModifiers.STANDARD.chargedCosts(costs))
        assertEquals(
            WorldRuleConstructionCosts(Money(13_500L), Money(1_080_000L), Money(540_000L), Money(54_000L)),
            WorldRuleModifiers(constructionCostMultiplierPermille = 1_500L).chargedCosts(costs),
        )
        assertEquals(
            WorldRuleConstructionCosts(Money.ZERO, Money.ZERO, Money.ZERO, Money.ZERO),
            WorldRuleModifiers.SANDBOX.chargedCosts(costs),
        )
    }

    // endregion

    // region JSON

    @Test
    fun eachValueDecodesOnItsOwn() {
        assertEquals(WorldRuleModifiers.STANDARD, decode("{}"))
        assertEquals(
            WorldRuleModifiers.FORGIVING_BUILDER,
            decode("""{"noCosts": "yes", "revenueMultiplierPermille": null, "misbuildRefundWindowSeconds": 60, "later": 1}"""),
        )
        assertEquals(3_000L, decode("""{"maintenanceCostMultiplierPermille": 9000}""").maintenanceCostMultiplierPermille)
        assertEquals("past an Int", 3_000L, decode("""{"revenueMultiplierPermille": 9000000000}""").revenueMultiplierPermille)
        assertThrows(MultiRegionDecodingException::class.java) { decode("[]") }
    }

    @Test
    fun everyValueIsWrittenUnderItsSwiftNameAndReadBack() {
        val keys = Regex("""case ([\w, ]+)""").findAll(swift.substringAfter("enum CodingKeys").substringBefore("}"))
            .flatMap { it.groupValues[1].split(", ") }.toSet()
        for (rules in presets) {
            assertEquals(keys, (rules.toJson() as JsonValue.Object).members.keys)
            assertEquals(rules, decode(MultiRegionJson.encode(rules)))
        }
        assertEquals(
            """{"constructionCostMultiplierPermille":1000,"maintenanceCostMultiplierPermille":1000,"misbuildRefundPermille":750,""" +
                """"misbuildRefundWindowSeconds":60,"noCosts":true,"noVehicleRetirement":true,"revenueMultiplierPermille":1000}""",
            MultiRegionJson.encode(WorldRuleModifiers.SANDBOX),
        )
    }

    // endregion
}
