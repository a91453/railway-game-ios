package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2140: [AnnualTaxesEngine], [DayPassEngine] and [ExpressCargoEngine]
 * against GameCore.
 *
 * The tables and the digests of the long sweeps are what the unchanged Swift
 * sources answered to the same inputs (a throwaway program linked with
 * GameCore, Swift 6.4.3, 2026-12-25), not what these engines did. The rest is
 * read from the Swift sources and the saves in `SaveFixtures/`, or worked out
 * by hand where the test says so. When Swift changes, a source lock below goes
 * red: carry the change over, then update the lock and the values.
 */
class AnnualTaxesDayPassExpressCargoTest {
    private val standard = WorldRuleModifiers.STANDARD
    private val scaled = WorldRuleModifiers(maintenanceCostMultiplierPermille = 1_337L, revenueMultiplierPermille = 1_255L)
    private val sandbox = WorldRuleModifiers.SANDBOX
    private val on = AnnualTaxesState(annualTaxes = true)

    // region Annual taxes

    @Test
    fun theTaxRatesAreSwifts() {
        // profit or base | income tax | house tax | land tax
        val table = """
            -9223372036854775808|0|0|0
            -50000000|0|0|0
            -1|0|0|0
            0|0|0|0
            99|0|0|0
            100|0|0|0
            3399|0|0|0
            3400|0|100|0
            9999|0|200|0
            10000|0|300|100
            12000000|0|360000|120000
            12000001|0|360000|120000
            12000100|0|360000|120000
            12000199|0|360000|120000
            12000200|100|360000|120000
            15000000|1500000|450000|150000
            19999999|3999900|599900|199900
            20000000|4000000|600000|200000
            20000100|4000000|600000|200000
            90000000|18000000|2700000|900000
            100000099|20000000|3000000|1000000
            1125899906842624|225179981368500|33776997205200|11258999068400
            9223372036854775807|1844674407370955100|276701161105643200|92233720368547700
        """
        for (line in lines(table)) assertEquals(line, rates(line.substringBefore('|').toLong()))
        val draw = Draw(2_140L)
        val bounds = listOf(30_000L, 40_000_000L, 10_000_000_000L, Long.MAX_VALUE)
        assertEquals("8c999ca7bf1c4c3d", digest(List(5_000) { rates(draw.next(bounds[it % 4])) }))
    }

    private fun rates(amount: Long): String = listOf(
        amount,
        AnnualTaxesEngine.annualIncomeTax(Money(amount)).amount,
        AnnualTaxesEngine.annualHouseTax(Money(amount)).amount,
        AnnualTaxesEngine.annualLandTax(Money(amount)).amount,
    ).joinToString("|")

    @Test
    fun theTaxesFallDueOnTheLastDayOfMayAndOfNovember() {
        // year | income and house tax | land tax
        val table = """
            -3|-946|-763
            -2|-580|-397
            -1|-215|-32
            0|150|333
            1|515|698
            2|881|1064
            3|1246|1429
            4|1611|1794
            5|1976|2159
            6|2342|2525
        """
        for (line in lines(table)) assertEquals(line, dueDays(line.substringBefore('|').toLong()))
        assertEquals("6642d7d8b1afac8d", digest((-500L..500L).map(::dueDays)))
    }

    private fun dueDays(year: Long): String =
        "$year|${AnnualTaxesEngine.incomeTaxDueDay(year)}|${AnnualTaxesEngine.landTaxDueDay(year)}"

    @Test
    fun thePlatformsPayTheirUpkeepOnceRoundedUp() {
        // platform lengths | annual taxes off | standard | scaled | sandbox
        val table = """
            |0|0|0|0
            6400|0|30000|40110|0
            6401|0|30100|40244|0
            1025,3333|0|20500|27409|0
            6463,6463,6463|0|90900|121533|0
            10007,8191,12345|0|143200|191458|0
        """
        for (line in lines(table)) {
            val lengths = longs(line.substringBefore('|'))
            val answers = listOf(AnnualTaxesState() to standard, on to standard, on to scaled, on to sandbox)
                .map { (state, modifiers) -> AnnualTaxesEngine.dailyStationUpkeep(state, lengths, modifiers).amount }
            assertEquals(line, line.substringBefore('|') + "|" + answers.joinToString("|"))
        }
        val midnight = GameTime(86_340L)
        assertEquals(
            """{"amount":-191458,"breakdown":[{"amount":-191458,"item":"stationUpkeep"}],"kind":"dailyStationUpkeep","time":86340}""",
            MultiRegionJson.encode(checkNotNull(AnnualTaxesEngine.settleStationUpkeep(on, listOf(10_007L, 8_191L, 12_345L), scaled, midnight))),
        )
        assertNull(AnnualTaxesEngine.settleStationUpkeep(AnnualTaxesState(), listOf(6_400L), standard, midnight))
        assertNull(AnnualTaxesEngine.settleStationUpkeep(on, listOf(6_400L), sandbox, midnight))
        assertNull(AnnualTaxesEngine.settleStationUpkeep(on, emptyList(), standard, midnight))
        assertThrows(ArithmeticException::class.java) {
            AnnualTaxesEngine.dailyStationUpkeep(on, listOf(Long.MAX_VALUE, 1L), standard)
        }
    }

    @Test
    fun theLandUnderTheBuildingsIsTaxedAsLand() {
        // stations | buildings | tiles | land under each building | house base | land base |
        // house and land tax with the standard rules, scaled, sandbox
        val table = """
            72000000|0|0||72000000|0|2160000|0|2160000|0|0|0
            68400000|17000000|5000050|9000000,1234567|75165433|15234617|2254900|152300|2254900|152300|0|0
            0|5000|0|7777|0|7777|0|0|0|0|0|0
            0|0|0||0|0|0|0|0|0|0|0
            123456789|987654320|55555555|111111111,1,99|999999898|166666766|29999900|1666600|29999900|1666600|0|0
        """
        for (line in lines(table)) {
            val given = line.split("|")
            val holdings = AnnualTaxesHoldings(
                stations = Money(given[0].toLong()),
                buildings = Money(given[1].toLong()),
                land = Money(given[2].toLong()),
                buildingLandCosts = longs(given[3]).map(::Money),
            )
            val taxes = listOf(standard, scaled, sandbox)
                .map { AnnualTaxesEngine.estimatedPropertyTaxes(on, holdings, it) }
                .flatMap { listOf(it.house.amount, it.land.amount) }
            val bases = listOf(AnnualTaxesEngine.houseTaxBase(holdings).amount, AnnualTaxesEngine.landTaxBase(holdings).amount)
            assertEquals(line, (given.take(4) + bases + taxes).joinToString("|"))
            assertEquals(
                AnnualPropertyTaxes(Money.ZERO, Money.ZERO),
                AnnualTaxesEngine.estimatedPropertyTaxes(AnnualTaxesState(), holdings, standard),
            )
        }
        assertEquals(Money(18_000_000L), AnnualTaxesEngine.estimatedIncomeTax(on, Money(90_000_000L), scaled))
        assertEquals(Money.ZERO, AnnualTaxesEngine.estimatedIncomeTax(on, Money(90_000_000L), sandbox))
        assertEquals(Money.ZERO, AnnualTaxesEngine.estimatedIncomeTax(AnnualTaxesState(), Money(90_000_000L), standard))
    }

    /** With the annual taxes on for even days and off for odd ones: what is owed is paid either way. */
    @Test
    fun whatIsOwedIsPaidWhenDue() {
        // day | owed (income, house, land) | left | rows | the accounts' members | the world's members
        val table = """
            150|18000000,2052000,10000|0,0,10000|[{"amount":-18000000,"breakdown":[{"amount":-18000000,"item":"incomeTax"}],"kind":"annualIncomeTax","time":13046340},{"amount":-2052000,"breakdown":[{"amount":-2052000,"item":"houseTax"}],"kind":"annualHouseTax","time":13046340}]|{"landTaxPayable":10000}|{"annualTaxes":true}
            149|1,1,1|1,1,1|[]|{"houseTaxPayable":1,"incomeTaxPayable":1,"landTaxPayable":1}|{}
            333|500,600,700|500,600,0|[{"amount":-700,"breakdown":[{"amount":-700,"item":"propertyTax"}],"kind":"annualLandTax","time":28857540}]|{"houseTaxPayable":600,"incomeTaxPayable":500}|{}
            515|100,0,5|0,0,5|[{"amount":-100,"breakdown":[{"amount":-100,"item":"incomeTax"}],"kind":"annualIncomeTax","time":44582340}]|{"landTaxPayable":5}|{}
            515|0,100,5|0,0,5|[{"amount":-100,"breakdown":[{"amount":-100,"item":"houseTax"}],"kind":"annualHouseTax","time":44582340}]|{"landTaxPayable":5}|{}
            698|0,0,12300|0,0,0|[{"amount":-12300,"breakdown":[{"amount":-12300,"item":"propertyTax"}],"kind":"annualLandTax","time":60393540}]|{}|{"annualTaxes":true}
            881|0,0,0|0,0,0|[]|{}|{}
            880|4,5,6|4,5,6|[]|{"houseTaxPayable":5,"incomeTaxPayable":4,"landTaxPayable":6}|{"annualTaxes":true}
            881|4,5,6|0,0,6|[{"amount":-4,"breakdown":[{"amount":-4,"item":"incomeTax"}],"kind":"annualIncomeTax","time":76204740},{"amount":-5,"breakdown":[{"amount":-5,"item":"houseTax"}],"kind":"annualHouseTax","time":76204740}]|{"landTaxPayable":6}|{}
            -215|7,8,9|0,0,9|[{"amount":-7,"breakdown":[{"amount":-7,"item":"incomeTax"}],"kind":"annualIncomeTax","time":-18489660},{"amount":-8,"breakdown":[{"amount":-8,"item":"houseTax"}],"kind":"annualHouseTax","time":-18489660}]|{"landTaxPayable":9}|{}
        """
        for (line in lines(table)) {
            val given = line.split("|")
            val day = given[0].toLong()
            val (income, house, land) = longs(given[1]).map(::Money)
            val state = AnnualTaxesState(day % 2L == 0L, income, house, land)
            val (left, rows) = AnnualTaxesEngine.payTaxesDue(state, day, GameTime((day + 1L) * GameTime.SECONDS_PER_DAY - 60L))
            assertEquals(
                line,
                listOf(
                    given[0], given[1],
                    listOf(left.incomeTaxPayable, left.houseTaxPayable, left.landTaxPayable).joinToString(",") { "${it.amount}" },
                    MultiRegionJson.encode(rows),
                    MultiRegionJson.encode(left.accountsMembers()),
                    MultiRegionJson.encode(left.worldMembers()),
                ).joinToString("|"),
            )
        }
    }

    @Test
    fun turningTheTaxesOffLeavesWhatIsOwed() {
        val owing = AnnualTaxesState(true, Money(100L), Money(200L), Money(300L))
        assertEquals(owing.copy(annualTaxes = false), AnnualTaxesEngine.setAnnualTaxes(owing, false))
        assertEquals(owing, AnnualTaxesEngine.setAnnualTaxes(AnnualTaxesEngine.setAnnualTaxes(owing, false), true))
    }

    @Test
    fun taxesOwedOutOfRangeAreRefused() {
        val refused = "The taxes owed are out of range."
        for ((owed, problem) in listOf(-1L to refused, 0L to null, (1L shl 50) to null, (1L shl 50) + 1L to refused)) {
            assertEquals(problem, AnnualTaxesEngine.problem(AnnualTaxesState(incomeTaxPayable = Money(owed))))
            assertEquals(problem, AnnualTaxesEngine.problem(AnnualTaxesState(houseTaxPayable = Money(owed))))
            assertEquals(problem, AnnualTaxesEngine.problem(AnnualTaxesState(landTaxPayable = Money(owed))))
        }
        assertTrue("\"$refused\"" in source("Economy/Operations.swift"))
    }

    /** Each was decoded by Swift too, from a whole world with the same members. */
    @Test
    fun aSaveWithoutTheMembersOwesNothing() {
        fun read(json: String) = AnnualTaxesState.fromJson(MultiRegionJson.parse(json))
        val nothing = AnnualTaxesState()
        assertEquals(nothing, read("""{"accounts":{"mode":"free"}}"""))
        assertEquals(
            nothing,
            read("""{"annualTaxes":null,"accounts":{"incomeTaxPayable":null,"houseTaxPayable":null,"landTaxPayable":null}}"""),
        )
        assertEquals(nothing, read("{}"))
        assertEquals(
            AnnualTaxesState(true, Money(100L), Money(200L), Money(300L)),
            read("""{"annualTaxes":true,"accounts":{"incomeTaxPayable":100,"houseTaxPayable":200,"landTaxPayable":300}}"""),
        )
        for (json in listOf(
            """{"accounts":null}""", """{"annualTaxes":"true"}""", """{"annualTaxes":1}""", """{"accounts":{"landTaxPayable":"1"}}""",
        )) {
            assertThrows(json, MultiRegionDecodingException::class.java) { read(json) }
        }
    }

    // endregion

    // region Day pass

    @Test
    fun theUptakeIsSwifts() {
        // price | value of the rides | thousandths who buy
        val table = """
            500|2000|500
            1000|2000|500
            1001|2000|499
            1500|2000|250
            1900|2000|50
            1999|2000|0
            2000|2000|0
            3000|2000|0
            100|0|0
            100|-5|0
            -100|300|500
            4500|6000|250
            2400|3000|200
            7|9|222
        """
        for (line in lines(table)) assertEquals(line, longs(line.replace('|', ',')).let { uptake(it[0], it[1]) })
        val draw = Draw(324L)
        val bounds = listOf(100L, 20_000L, 9_000_000_000L)
        assertEquals(
            "84995d5a366fd332",
            digest(
                List(5_000) {
                    val value = draw.next(bounds[it % 3])
                    uptake(draw.next(bounds[it % 3]), value)
                },
            ),
        )
        // Swift traps on both: the difference, then the product, is past an Int64.
        assertThrows(ArithmeticException::class.java) { DayPassEngine.uptake(Money(Long.MIN_VALUE), Money(1L)) }
        assertThrows(ArithmeticException::class.java) { DayPassEngine.uptake(Money(1L), Money(Long.MAX_VALUE)) }
    }

    private fun uptake(price: Long, value: Long): String = "$price|$value|${DayPassEngine.uptake(Money(price), Money(value))}"

    private val standardBands = DayPassFareRules.Distance(
        listOf(
            DayPassFareBand(0L, 6_000L, Money(1_100L)), DayPassFareBand(6_000L, 12_000L, Money(1_400L)),
            DayPassFareBand(12_000L, 22_000L, Money(1_700L)), DayPassFareBand(22_000L, 32_000L, Money(2_000L)),
            DayPassFareBand(32_000L, null, Money(2_400L)),
        ),
    )

    @Test
    fun theSuggestedPriceIsThreeShortestFares() {
        fun suggested(rules: DayPassFareRules) = DayPassEngine.suggestedPrice(rules).amount
        fun flat(cents: Long) = DayPassFareRules.Flat(Money(cents))
        assertEquals(4_500L, suggested(flat(1_500L)))
        assertEquals(3_300L, suggested(standardBands))
        assertEquals("a fare of 0 is charged as NT$15", 4_500L, suggested(flat(0L)))
        assertEquals(3L, suggested(flat(1L)))
        assertEquals(4_500L, suggested(flat(-5L)))
        val emptyFirst = listOf(
            DayPassFareBand(0L, 0L, Money(700L)), DayPassFareBand(0L, 10L, Money(900L)), DayPassFareBand(10L, null, Money(1_100L)),
        )
        assertEquals(2_700L, suggested(DayPassFareRules.Distance(emptyFirst)))
        assertEquals(4_500L, suggested(DayPassFareRules.Distance(emptyList())))
        assertEquals(2_400L, suggested(DayPassFareRules.Distance(listOf(DayPassFareBand(0L, 0L, Money(800L))))))
        assertThrows(ArithmeticException::class.java) { suggested(flat(Long.MAX_VALUE)) }

        // A step ends just before its last metre: metres | its fare | the fare a little nearer.
        for ((metres, fare, nearer) in listOf(
            listOf(0L, 1_100L, 1_100L), listOf(5_999L, 1_100L, 1_100L), listOf(6_000L, 1_400L, 1_100L),
            listOf(12_000L, 1_700L, 1_400L), listOf(32_000L, 2_400L, 2_000L), listOf(500_000L, 2_400L, 2_400L),
        )) {
            val squared = metres * 64L * (metres * 64L)
            assertEquals(Money(fare), standardBands.fare(squared))
            assertEquals(Money(nearer), standardBands.fare(maxOf(0L, squared - 1L)))
        }
    }

    @Test
    fun thePriceIsWholeDollarsFromOne() {
        val table = """
            -9223372036854775808|refused
            -100|refused
            0|refused
            50|refused
            99|refused
            100|sold
            101|refused
            1550|refused
            4500|sold
            3000000000|sold
            3000000100|refused
            2999999950|refused
        """
        for (line in lines(table)) {
            val price = Money(line.substringBefore('|').toLong())
            val sold = line.endsWith("sold")
            val expected = if (sold) DayPassPriceChange.Set(price) else DayPassPriceChange.InvalidFareRules
            assertEquals(line, expected, DayPassEngine.setDayPass(price))
            assertEquals(line, if (sold) null else "The day pass's price is out of range.", DayPassEngine.priceProblem(price))
        }
        assertEquals(DayPassPriceChange.Set(null), DayPassEngine.setDayPass(null))
        assertNull(DayPassEngine.priceProblem(null))
        assertTrue("\"The day pass's price is out of range.\"" in source("Economy/Operations.swift"))
    }

    /** The world of iOS `DayPassTests`: Home (1), an outside connection, and Foot (2) and Peak (3), each by a sight. */
    private fun passes(price: Long, fare: Long, tourists: Pair<Long, Long>, modifiers: WorldRuleModifiers): DayPassDay {
        val outsideFare = Money(225L)
        val places = mapOf(1L to 10_000L, 2L to 100_000L, 3L to 130_000L)
        return DayPassEngine.dayPassDay(managed = true, Money(price), hasTourism = true, modifiers) { atPrice ->
            DayPassEngine.count(
                price = atPrice,
                visitors = listOf(
                    DayPassSightVisitors(2L, listOf(DayPassTourists(1L, tourists.first, back = true))),
                    DayPassSightVisitors(3L, listOf(DayPassTourists(1L, tourists.second, back = true))),
                ),
                sights = listOf(DayPassSight(1L, 2L), DayPassSight(2L, 3L)),
                squaredDistance = { a, b -> (places.getValue(a) - places.getValue(b)).let { it * it } },
                reaches = { _, _ -> true },
                passFare = { a, b ->
                    val outside = a == 1L || b == 1L
                    DayPassEngine.passFare(Money(fare) + if (outside) outsideFare else Money.ZERO, a == 1L, b == 1L, outsideFare)
                },
            )
        }
    }

    @Test
    fun aDaysPassesAreSwifts() {
        // tourists | fare | price | modifiers | sold | sales | journeys | rides | their fares | net | visits | the row's amount
        val table = """
            even|1500|4500|standard|120|540000|360000|240|360000|180000|2:120,3:120|-180000
            even|1500|4500|scaled|120|677700|451800|240|451800|225900|2:120,3:120|-225900
            even|1500|5900|standard|6|35400|18000|12|18000|17400|2:6,3:6|-600
            even|1500|5900|scaled|6|44427|22590|12|22590|21837|2:6,3:6|-753
            even|1500|6000|standard|0|0|0|0|0|0||none
            even|1500|6000|scaled|0|0|0|0|0|0||none
            even|1234|1100|standard|240|264000|592300|480|592300|-328300|2:240,3:240|-920600
            even|1234|1100|scaled|240|331320|743337|480|743337|-412017|2:240,3:240|-1155354
            even|1234|2400|standard|240|576000|592300|480|592300|-16300|2:240,3:240|-608600
            even|1234|2400|scaled|240|722880|743337|480|743337|-20457|2:240,3:240|-763794
            even|1234|3300|standard|158|521400|389900|316|389900|131500|2:158,3:158|-258400
            even|1234|3300|scaled|158|654357|489325|316|489325|165032|2:158,3:158|-324293
            even|1234|4500|standard|42|189000|103700|84|103700|85300|2:42,3:42|-18400
            even|1234|4500|scaled|42|237195|130144|84|130144|107051|2:42,3:42|-23093
            even|1234|5900|standard|0|0|0|0|0|0||none
            even|1234|5900|scaled|0|0|0|0|0|0||none
            even|1234|6000|standard|0|0|0|0|0|0||none
            even|1234|6000|scaled|0|0|0|0|0|0||none
            uneven|1234|1100|standard|463|509300|1142700|926|1142700|-633400|2:463,3:463|-1776100
            uneven|1234|1100|scaled|463|639172|1434089|926|1434089|-794917|2:463,3:463|-2229006
            uneven|1234|2400|standard|463|1111200|1142700|926|1142700|-31500|2:463,3:463|-1174200
            uneven|1234|2400|scaled|463|1394556|1434089|926|1434089|-39533|2:463,3:463|-1473622
            uneven|1234|3300|standard|307|1013100|757700|614|757700|255400|2:307,3:307|-502300
            uneven|1234|3300|scaled|307|1271441|950914|614|950914|320527|2:307,3:307|-630387
            uneven|1234|4500|standard|81|364500|199900|162|199900|164600|2:81,3:81|-35300
            uneven|1234|4500|scaled|81|457448|250875|162|250875|206573|2:81,3:81|-44302
            uneven|1234|5900|standard|0|0|0|0|0|0||none
            uneven|1234|5900|scaled|0|0|0|0|0|0||none
        """
        for (line in lines(table)) {
            val given = line.split("|")
            val tourists = if (given[0] == "even") 240L to 240L else 221L to 707L
            val price = Money(given[2].toLong())
            val day = passes(price.amount, given[1].toLong(), tourists, if (given[3] == "scaled") scaled else standard)
            val row = DayPassEngine.settle(managed = true, price, day, GameTime(86_340L))
            val answer = given.take(4) + listOf(
                day.sold, day.sales.amount, day.journeyFares.amount, day.rides, day.rideFares.amount, day.net.amount,
                day.visits.toSortedMap().entries.joinToString(",") { "${it.key}:${it.value}" },
                row?.amount?.amount ?: "none",
            )
            assertEquals(line, answer.joinToString("|"))
        }
    }

    @Test
    fun midnightSettlesThePassesAsOneRow() {
        val time = GameTime(86_340L)
        val price = Money(4_500L)
        val day = passes(price.amount, 1_500L, 240L to 240L, standard)
        assertEquals(
            """{"amount":-180000,"breakdown":[{"amount":540000,"item":"dayPassSales"},{"amount":-720000,"item":"dayPassFares"}],""" +
                """"kind":"dailyDayPass","time":86340}""",
            MultiRegionJson.encode(checkNotNull(DayPassEngine.settle(managed = true, price, day, time))),
        )
        assertNull(DayPassEngine.settle(managed = false, price, day, time))
        assertNull(DayPassEngine.settle(managed = true, null, day, time))
        assertNull(DayPassEngine.settle(managed = true, price, DayPassDay(), time))
    }

    @Test
    fun noneAreSoldInFreePlayWithoutAPriceOrWithoutTourism() {
        val unasked: (Money) -> DayPassDay = { throw AssertionError("counted") }
        val price = Money(4_500L)
        assertEquals(DayPassDay(), DayPassEngine.dayPassDay(managed = false, price, hasTourism = true, standard, unasked))
        assertEquals(DayPassDay(), DayPassEngine.dayPassDay(managed = true, null, hasTourism = true, standard, unasked))
        assertEquals(DayPassDay(), DayPassEngine.dayPassDay(managed = true, price, hasTourism = false, standard, unasked))
    }

    /**
     * By hand, as iOS `testASightAloneIsWorthOnlyTheTripThere`: at NT$24 of
     * NT$30 a fifth of 240 buy. Those who cannot ride back have only NT$15 of
     * rides, so none of them do at NT$24, and half at NT$7.
     */
    @Test
    fun aSightAloneIsWorthOnlyTheTripThere() {
        fun alone(price: Long, back: Boolean) = DayPassEngine.count(
            price = Money(price),
            visitors = listOf(DayPassSightVisitors(2L, listOf(DayPassTourists(1L, 240L, back)))),
            sights = listOf(DayPassSight(1L, 2L)),
            squaredDistance = { _, _ -> 1L },
            reaches = { _, _ -> true },
            passFare = { _, _ -> Money(1_500L) },
        )
        val there = alone(2_400L, back = true)
        assertEquals(
            DayPassDay(sold = 48L, sales = Money(115_200L), journeyFares = Money(144_000L), visits = mapOf(2L to 48L)), there,
        )
        assertEquals(Money(-28_800L), there.net)
        assertEquals(DayPassDay(), alone(2_400L, back = false))
        assertEquals(
            DayPassDay(sold = 120L, sales = Money(84_000L), journeyFares = Money(180_000L), visits = mapOf(2L to 120L)),
            alone(700L, back = false),
        )
    }

    @Test
    fun theNextSightIsTheNearestThatCanBeRiddenBothWays() {
        val distances = mapOf(1L to 0L, 2L to 900L, 3L to 900L, 4L to 900L, 5L to 100L, 6L to 16_200L, 7L to 900L)
        fun next(from: Long, sights: List<Pair<Long, Long>>, vararg refused: Pair<Long, Long>) = DayPassEngine.nextSight(
            from, sights.map { DayPassSight(it.first, it.second) },
            squaredDistance = { a, b -> if (a == 1L) distances[b] else null },
            reaches = { a, b -> (a to b) !in refused },
        )?.let { it.id to it.station }
        val all = listOf(11L to 7L, 12L to 4L, 13L to 3L, 14L to 2L, 15L to 6L, 16L to 1L, 17L to 2L)
        assertEquals("the lowest of four as near, its first sight", 14L to 2L, next(1L, all))
        assertEquals(13L to 3L, next(1L, all, 1L to 2L))
        assertEquals(13L to 3L, next(1L, all, 2L to 1L))
        assertEquals(11L to 7L, next(1L, all, 2L to 1L, 1L to 3L, 4L to 1L))
        assertEquals(15L to 6L, next(1L, all, 2L to 1L, 1L to 3L, 4L to 1L, 7L to 1L))
        assertNull(next(1L, all, 2L to 1L, 1L to 3L, 4L to 1L, 7L to 1L, 1L to 6L))
        assertEquals(18L to 5L, next(1L, all + (18L to 5L)))
        assertNull(next(1L, listOf(1L to 99L)))
        assertNull(next(1L, listOf(1L to 1L)))
        assertNull(next(1L, emptyList()))
        assertNull(next(99L, all))
    }

    @Test
    fun theOutsideConnectionsFareIsNotTheCompanys() {
        val outside = Money(225L)
        assertEquals(Money(1_500L), DayPassEngine.passFare(Money(1_725L), isOriginOutside = true, isDestinationOutside = false, outside))
        assertEquals(Money(1_500L), DayPassEngine.passFare(Money(1_725L), isOriginOutside = false, isDestinationOutside = true, outside))
        assertEquals("once, however many ends", Money(1_500L), DayPassEngine.passFare(Money(1_725L), true, true, outside))
        assertEquals(Money(1_500L), DayPassEngine.passFare(Money(1_500L), isOriginOutside = false, isDestinationOutside = false, outside))
        assertEquals(Money.ZERO, DayPassEngine.passFare(null, isOriginOutside = true, isDestinationOutside = false, outside))
    }

    @Test
    fun thePassSavesAndLoads() {
        fun read(json: String, scale: Long = 1L) = DayPassEngine.priceFromAccounts(MultiRegionJson.parse(json), scale)
        assertEquals("""{"dayPass":1500}""", MultiRegionJson.encode(DayPassEngine.accountsMembers(Money(1_500L))))
        assertEquals("none on sale writes nothing", "{}", MultiRegionJson.encode(DayPassEngine.accountsMembers(null)))
        assertNull(read("{}"))
        assertNull(read("""{"dayPass":null}"""))
        assertEquals(Money(1_500L), read("""{"dayPass":1500}"""))
        assertEquals(Money(4_500L), read("""{"dayPass":1500}""", scale = 3L))
        assertEquals(Money(9_223_372_036_854_775_806L), read("""{"dayPass":3074457345618258602}""", scale = 3L))
        assertThrows(MultiRegionDecodingException::class.java) { read("""{"dayPass":3074457345618258603}""", scale = 3L) }
        assertThrows(MultiRegionDecodingException::class.java) { read("""{"dayPass":"1500"}""") }
    }

    @Test
    fun wholeDollarsAreRoundedHalfUp() {
        for ((cents, dollars) in listOf(
            -151L to -200L, -150L to -100L, -50L to 0L, 49L to 0L, 50L to 100L, Long.MIN_VALUE to -9_223_372_036_854_775_800L,
        )) {
            assertEquals(Money(dollars), DayPassEngine.wholeDollars(cents))
        }
        assertThrows(ArithmeticException::class.java) { DayPassEngine.wholeDollars(Long.MAX_VALUE) }
    }

    // endregion

    // region Express cargo

    @Test
    fun theTimePromisedIsSwifts() {
        // world units | seconds
        val table = """
            0|1800
            1|1800
            711|1800
            712|1801
            64000|1890
            92800|1930
            2560000|5400
            6400001|10800
            100000000|142425
        """
        for (line in lines(table)) {
            val distance = line.substringBefore('|').toLong()
            assertEquals(line, "$distance|${ExpressCargoEngine.promisedSeconds(distance)}")
        }
        assertThrows(ArithmeticException::class.java) { ExpressCargoEngine.promisedSeconds(Long.MAX_VALUE) }
    }

    @Test
    fun theTimesPriceIsSwifts() {
        assertEquals(
            listOf(1_000L, 1_000L, 991L, 613L, 338L, 1_000L, 334L, 334L, 334L),
            listOf(-777L, 0L, 777L, 1_554L, 2_331L, Long.MIN_VALUE, Long.MAX_VALUE, 2_999L, 3_000L).map(ExpressCargoEngine::timePermille),
        )
        assertEquals("b4977f96b564e2f9", digest((-60L..3_200L).map { "$it|${ExpressCargoEngine.timePermille(it)}" }))
        // Nothing promised to be late against: Swift traps on the division.
        assertThrows(ArithmeticException::class.java) { ExpressCargoEngine.timePermille(seconds = 5L, distance = -1_280_000L) }
    }

    @Test
    fun theFaresAreSwifts() {
        // tons | world units | seconds on board | thousandths | fare
        val table = """
            1|2560000|0|1000|180000
            1|2560000|5400|968|174200
            1|2560000|8100|667|120100
            1|2560000|9223372036854775807|334|60100
            1|2560000|-9223372036854775808|1000|180000
            160|92800|600|999|1043000
            640|555555555|900000|927|23175000000
            640|555555555|9223372036854775807|334|8350000000
            7|12345|2000|945|5700
            1|1|0|1000|0
            0|5000|0|1000|0
            3|0|9999|334|0
            1|711|0|1000|0
            1000000|9000000000|0|1000|632812500000000
        """
        for (line in lines(table)) assertEquals(line, longs(line.replace('|', ',')).let { fare(it[0], it[1], it[2]) })
        val draw = Draw(1_802L)
        assertEquals(
            "9daaa99138fa8e43",
            digest(
                List(5_000) {
                    val tons = 1L + draw.next(640L)
                    val distance = draw.next(30_000_000L)
                    fare(tons, distance, draw.next(60_000L))
                },
            ),
        )
        assertThrows(ArithmeticException::class.java) { ExpressCargoEngine.fare(Long.MAX_VALUE, 2L, 0L) }
    }

    private fun fare(tons: Long, distance: Long, seconds: Long): String = listOf(
        tons, distance, seconds, ExpressCargoEngine.timePermille(seconds, distance), ExpressCargoEngine.fare(tons, distance, seconds).amount,
    ).joinToString("|")

    @Test
    fun theTimeRunsFromTheEndOfTheHourLoaded() {
        // hour loaded | now | seconds on board
        val table = """
            2|10500|0
            2|10800|0
            2|12000|1200
            -1|0|0
            -1|59|59
            -3|-3600|3600
            0|0|0
        """
        for (line in lines(table)) {
            val (hour, now) = longs(line.replace('|', ','))
            assertEquals(line, "$hour|$now|${ExpressCargoEngine.secondsOnBoard(hour, GameTime(now))}")
        }
        assertThrows(ArithmeticException::class.java) { ExpressCargoEngine.secondsOnBoard(Long.MAX_VALUE, GameTime.ZERO) }
        assertThrows(ArithmeticException::class.java) { ExpressCargoEngine.secondsOnBoard(0L, GameTime(Long.MIN_VALUE)) }
    }

    @Test
    fun settingAYardToExpressIsSwifts() {
        val yards = listOf(
            ExpressCargoYard(1L, stock = 101L, accrual = 7L),
            ExpressCargoYard(2L, stock = 99L, isExpress = true),
            ExpressCargoYard(3L, stock = 1_999L, accrual = 23_999L, product = ExpressCargoKind.MATERIALS),
        )
        // case | station | express | lost before | answer | yards | lost | which send express | any express
        val table = """
            start|1|true|5|ok|[{"accrual":7,"express":true,"station":1,"stock":40},{"express":true,"station":2,"stock":99},{"accrual":23999,"product":"materials","station":3,"stock":1999}]|66|true,true,false,false|true
            again|2|true|5|ok|[{"accrual":7,"station":1,"stock":101},{"express":true,"station":2,"stock":99},{"accrual":23999,"product":"materials","station":3,"stock":1999}]|5|false,true,false,false|true
            stop|2|false|5|ok|[{"accrual":7,"station":1,"stock":101},{"station":2,"stock":99},{"accrual":23999,"product":"materials","station":3,"stock":1999}]|5|false,false,false,false|false
            already goods|1|false|5|ok|[{"accrual":7,"station":1,"stock":101},{"express":true,"station":2,"stock":99},{"accrual":23999,"product":"materials","station":3,"stock":1999}]|5|false,true,false,false|true
            materials|3|true|5|ok|[{"accrual":7,"station":1,"stock":101},{"express":true,"station":2,"stock":99},{"accrual":23999,"express":true,"station":3,"stock":799}]|1205|false,true,true,false|true
            full total|1|true|1099511627766|ok|[{"accrual":7,"express":true,"station":1,"stock":40},{"express":true,"station":2,"stock":99},{"accrual":23999,"product":"materials","station":3,"stock":1999}]|1099511627776|true,true,false,false|true
            no yard|4|true|5|noFreightFacility|[{"accrual":7,"station":1,"stock":101},{"express":true,"station":2,"stock":99},{"accrual":23999,"product":"materials","station":3,"stock":1999}]|5|false,true,false,false|true
            no depth|4|true|5|freightNotEnabled|[{"accrual":7,"station":1,"stock":101},{"express":true,"station":2,"stock":99},{"accrual":23999,"product":"materials","station":3,"stock":1999}]|5|false,true,false,false|true
            no freight|1|true|5|freightNotEnabled|nil|-1|false,false,false,false|false
        """
        for (line in lines(table)) {
            val given = line.split("|")
            val station = given[1].toLong()
            val before = if (given[0] == "no freight") null else ExpressCargoFreight(yards, lost = given[3].toLong())
            val change = ExpressCargoEngine.setFreightExpress(before, given[0] != "no depth", station, given[2].toBoolean())
            val (answer, after) = when (change) {
                is ExpressCargoChange.Set -> "ok" to change.freight
                ExpressCargoChange.FreightNotEnabled -> "freightNotEnabled" to before
                is ExpressCargoChange.NoFreightFacility -> "noFreightFacility" to before.also { assertEquals(station, change.station) }
            }
            assertEquals(
                line,
                (given.take(4) + listOf(
                    answer,
                    after?.let { MultiRegionJson.encode(it.facilities) } ?: "nil",
                    after?.lost ?: -1L,
                    (1L..4L).joinToString(",") { "${ExpressCargoEngine.sendsExpress(after, it)}" },
                    after != null && ExpressCargoEngine.hasExpress(after),
                )).joinToString("|"),
            )
        }
    }

    @Test
    fun withoutItsRulesExpressIsGoodsAndNoTonIsLost() {
        fun read(yards: String, loads: String) = ExpressCargoFreight(
            MultiRegionJson.list(MultiRegionJson.parse(yards), ExpressCargoYard::fromJson),
            MultiRegionJson.list(MultiRegionJson.parse(loads), ExpressCargoTrainLoad::fromJson),
            lost = 9L,
        )
        val before = read(
            """[{"express":true,"station":1,"stock":40},{"product":"materials","station":2,"stock":3}]""",
            """[{"groups":[{"origin":1,"tons":5},{"loadedHour":-1,"origin":1,"tons":10},{"loadedHour":0,"origin":1,"tons":20},{"kind":"materials","origin":1,"tons":7},{"loadedHour":98,"origin":2,"tons":1},{"loadedHour":99,"origin":2,"tons":2}],"train":1},{"groups":[{"origin":1,"tons":5},{"origin":1,"tons":6}],"train":2},{"groups":[{"loadedHour":4,"origin":3,"tons":9},{"kind":"materials","origin":1,"tons":8},{"origin":3,"tons":1}],"train":3}]""",
        )
        assertTrue(ExpressCargoEngine.hasExpress(before))
        val after = ExpressCargoEngine.dropExpress(before)
        assertFalse(ExpressCargoEngine.hasExpress(after))
        assertEquals("""[{"station":1,"stock":40},{"product":"materials","station":2,"stock":3}]""", MultiRegionJson.encode(after.facilities))
        assertEquals(
            """[{"groups":[{"origin":1,"tons":35},{"kind":"materials","origin":1,"tons":7},{"origin":2,"tons":3}],"train":1},{"groups":[{"origin":1,"tons":5},{"origin":1,"tons":6}],"train":2},{"groups":[{"origin":3,"tons":10},{"kind":"materials","origin":1,"tons":8}],"train":3}]""",
            MultiRegionJson.encode(after.loads),
        )
        assertEquals(before.loads.map { it.tons }, after.loads.map { it.tons })
        assertEquals(9L, after.lost)

        val onBoard = ExpressCargoFreight(loads = listOf(ExpressCargoTrainLoad(1L, listOf(ExpressCargoGroup(1L, loadedHour = 0L, tons = 1L)))))
        assertTrue("on board only", ExpressCargoEngine.hasExpress(onBoard))
        assertFalse(ExpressCargoEngine.hasExpress(ExpressCargoFreight()))
    }

    @Test
    fun theCargosJsonIsSwifts() {
        // type | read | written again, or refused
        val table = """
            CargoGroup|{"origin":1,"tons":5}|{"origin":1,"tons":5}
            CargoGroup|{"origin":1,"kind":"goods","loadedHour":null,"tons":5}|{"origin":1,"tons":5}
            CargoGroup|{"origin":1,"loadedHour":-1,"tons":0}|{"loadedHour":-1,"origin":1,"tons":0}
            CargoGroup|{"kind":"materials","origin":1,"tons":5}|{"kind":"materials","origin":1,"tons":5}
            CargoGroup|{"kind":"materials","loadedHour":3,"origin":1,"tons":5}|refused
            CargoGroup|{"loadedHour":-2562047788015215,"origin":1,"tons":5}|{"loadedHour":-2562047788015215,"origin":1,"tons":5}
            CargoGroup|{"loadedHour":-2562047788015216,"origin":1,"tons":5}|refused
            CargoGroup|{"loadedHour":2562047788015214,"origin":1,"tons":5}|{"loadedHour":2562047788015214,"origin":1,"tons":5}
            CargoGroup|{"loadedHour":2562047788015215,"origin":1,"tons":5}|refused
            CargoGroup|{"kind":"express","origin":1,"tons":5}|refused
            CargoGroup|{"origin":1}|refused
            CargoGroup|{"tons":1}|refused
            StationFreight|{"station":2}|{"station":2}
            StationFreight|{"express":true,"station":1,"stock":174}|{"express":true,"station":1,"stock":174}
            StationFreight|{"express":false,"station":1,"accrual":0,"stock":0,"product":"goods"}|{"station":1}
            StationFreight|{"express":null,"station":1,"stock":null}|{"station":1}
            StationFreight|{"express":true,"product":"materials","station":1}|refused
            StationFreight|{"accrual":23999,"product":"materials","station":1,"stock":2000}|{"accrual":23999,"product":"materials","station":1,"stock":2000}
            StationFreight|{"station":1,"stock":2001}|refused
            StationFreight|{"station":1,"stock":-1}|refused
            StationFreight|{"accrual":24000,"station":1}|refused
            StationFreight|{"accrual":-1,"station":1}|refused
            StationFreight|{"express":1,"station":1}|refused
            StationFreight|{"stock":1}|refused
            TrainCargo|{"groups":[{"loadedHour":98,"origin":1,"tons":160}],"train":1}|{"groups":[{"loadedHour":98,"origin":1,"tons":160}],"train":1}
            TrainCargo|{"groups":[],"train":1}|{"groups":[],"train":1}
            TrainCargo|{"train":1}|refused
        """
        for (line in lines(table)) {
            val (type, json, expected) = line.split("|")
            val decode: (JsonValue) -> MultiRegionEncodable = when (type) {
                "CargoGroup" -> ExpressCargoGroup::fromJson
                "StationFreight" -> ExpressCargoYard::fromJson
                else -> ExpressCargoTrainLoad::fromJson
            }
            val answer = try {
                MultiRegionJson.encode(decode(MultiRegionJson.parse(json)))
            } catch (_: MultiRegionDecodingException) {
                "refused"
            }
            assertEquals(line, expected, answer)
        }
    }

    // endregion

    // region The saves GameCore wrote (read only)

    @Test
    fun theOldSavesReadAsInSwift() {
        // Version 68, in the dollars of before version 76: NT$45 is written as 1500.
        val passes = save("v68-day-pass")
        assertEquals(Money(4_500L), DayPassEngine.priceFromAccounts(accounts(passes), scale = 3L))
        assertEquals(AnnualTaxesState(), AnnualTaxesState.fromJson(passes))
        val passRow = entry(passes, "dailyDayPass")
        val settled = DayPassEngine.settle(
            managed = true, Money(1_500L), DayPassDay(sales = Money(27_000L), journeyFares = Money(18_000L), rideFares = Money(18_000L)),
            GameTime(86_340L),
        )
        assertEquals(MultiRegionJson.encode(passRow), MultiRegionJson.encode(checkNotNull(settled)))

        val income = save("v99-annual-taxes")
        assertEquals(AnnualTaxesState(true, incomeTaxPayable = Money(18_000_000L)), AnnualTaxesState.fromJson(income))
        assertNull(DayPassEngine.priceFromAccounts(accounts(income)))

        // Version 100: a platform of 100 m, and 3 % of a station's book value owed.
        val house = save("v100-house-tax")
        assertEquals(AnnualTaxesState(true, houseTaxPayable = Money(2_052_000L)), AnnualTaxesState.fromJson(house))
        val upkeep = entry(house, "dailyStationUpkeep")
        val paid = AnnualTaxesEngine.settleStationUpkeep(on, listOf(6_400L), standard, GameTime(checkNotNull(upkeep.long("time"))))
        assertEquals(MultiRegionJson.encode(upkeep), MultiRegionJson.encode(checkNotNull(paid)))
    }

    @Test
    fun theExpressSaveReadsAndWritesTheSame() {
        val freight = checkNotNull(save("v131-economy-depth").obj("freight"))
        val yards = MultiRegionJson.list(freight.members.getValue("facilities"), ExpressCargoYard::fromJson)
        val loads = MultiRegionJson.list(freight.members.getValue("loads"), ExpressCargoTrainLoad::fromJson)
        assertEquals(listOf(ExpressCargoYard(1L, stock = 174L, isExpress = true), ExpressCargoYard(2L)), yards)
        assertEquals(listOf(ExpressCargoTrainLoad(1L, listOf(ExpressCargoGroup(1L, loadedHour = 98L, tons = 160L)))), loads)
        assertEquals(MultiRegionJson.encode(freight.members.getValue("facilities")), MultiRegionJson.encode(yards))
        assertEquals(MultiRegionJson.encode(freight.members.getValue("loads")), MultiRegionJson.encode(loads))
    }

    private fun save(name: String): JsonValue.Object {
        val text = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name.json").readText()
        return checkNotNull(checkNotNull(MiniJson.parseObject(text)).obj("world"))
    }

    private fun accounts(world: JsonValue.Object): JsonValue.Object = checkNotNull(world.obj("accounts"))

    private fun entry(world: JsonValue.Object, kind: String): JsonValue.Object =
        checkNotNull(accounts(world).objects("entries")).first { it.string("kind") == kind }

    // endregion

    // region The Swift sources

    @Test
    fun theConstantsAreSwifts() {
        val taxes = source("Economy/AnnualTaxes.swift")
        assertEquals(number(taxes, "annualIncomeTaxPercent"), AnnualTaxesEngine.ANNUAL_INCOME_TAX_PERCENT)
        assertEquals(number(taxes, "annualIncomeTaxThreshold"), AnnualTaxesEngine.ANNUAL_INCOME_TAX_THRESHOLD.amount)
        assertEquals(number(taxes, "annualIncomeTaxCapPercent"), AnnualTaxesEngine.ANNUAL_INCOME_TAX_CAP_PERCENT)
        assertEquals(number(taxes, "incomeTaxDueMonth"), AnnualTaxesEngine.INCOME_TAX_DUE_MONTH.toLong())
        assertEquals(number(taxes, "houseTaxPercent"), AnnualTaxesEngine.HOUSE_TAX_PERCENT)
        assertEquals(number(taxes, "landTaxPercent"), AnnualTaxesEngine.LAND_TAX_PERCENT)
        assertEquals(number(taxes, "landTaxDueMonth"), AnnualTaxesEngine.LAND_TAX_DUE_MONTH.toLong())
        assertEquals(number(taxes, "platformUpkeepPerMetre"), AnnualTaxesEngine.PLATFORM_UPKEEP_PER_METRE.amount)
        assertEquals(number(source("Geometry/WorldCoordinate.swift"), "unitsPerMetre"), AnnualTaxesEngine.UNITS_PER_METRE)
        assertTrue("static let maximumAccrued: Int64 = 1 << 50\n" in source("Economy/Operations.swift"))
        assertEquals(1L shl 50, AnnualTaxesEngine.MAXIMUM_ACCRUED)

        val pass = source("Economy/DayPass.swift")
        assertEquals(number(pass, "fullUptake"), DayPassEngine.FULL_UPTAKE)
        assertEquals(number(pass, "suggestedFares"), DayPassEngine.SUGGESTED_FARES)
        assertEquals(number(pass, "parkCapture"), DayPassEngine.PARK_CAPTURE)
        assertEquals(number(pass, "storeCapture"), DayPassEngine.STORE_CAPTURE)
        assertEquals(number(pass, "hotelStay"), DayPassEngine.HOTEL_STAY)
        val fares = source("Economy/Fares.swift")
        assertEquals(number(fares, "maximumFare"), DayPassEngine.MAXIMUM_FARE.amount)
        assertEquals(number(fares, "standardMinimum"), DayPassFareRules.STANDARD_MINIMUM.amount)

        val express = source("Freight/ExpressCargo.swift")
        assertEquals(number(express, "supplyPercent"), ExpressCargoEngine.SUPPLY_PERCENT)
        assertEquals(number(express, "priceFactor"), ExpressCargoEngine.PRICE_FACTOR)
        assertEquals(number(express, "promisedBase"), ExpressCargoEngine.PROMISED_BASE)
        assertEquals(number(express, "promisedSpeed"), ExpressCargoEngine.PROMISED_SPEED)
        assertEquals(number(express, "tableStep"), ExpressCargoEngine.TABLE_STEP)
        val rows = checkNotNull(Regex("""timeTable: \[Int64] = \[([\d,\s]+)]""").find(express)).groupValues[1]
        assertEquals(Regex("""\d+""").findAll(rows).map { it.value.toLong() }.toList(), ExpressCargoEngine.TIME_TABLE)
        assertEquals(61, ExpressCargoEngine.TIME_TABLE.size)
        val freight = source("Freight/Freight.swift")
        assertEquals(number(freight, "centsPerTonKilometre"), ExpressCargoEngine.CENTS_PER_TON_KILOMETRE)
        assertEquals(number(freight, "stockLimit"), ExpressCargoYard.STOCK_LIMIT)
        assertEquals(number(freight, "accrualUnit"), ExpressCargoYard.ACCRUAL_UNIT)
        assertTrue("static let maximumTons: Int64 = 1 << 40\n" in freight)
        assertEquals(1L shl 40, ExpressCargoEngine.MAXIMUM_TONS)
    }

    @Test
    fun theLedgersNamesAreSwifts() {
        val accounts = source("Economy/Accounts.swift")
        val items = accounts.substringAfter("enum LedgerItem").substringBefore("struct LedgerLine")
        val kinds = accounts.substringAfter("struct LedgerEntry").substringBefore("public let kind")
        for (item in SettlementLedgerItem.entries) assertTrue(item.rawValue, "case ${item.rawValue}\n" in items)
        for (kind in SettlementLedgerKind.entries) assertTrue(kind.rawValue, "case ${kind.rawValue}\n" in kinds)
    }

    /** Locks the Swift rules without comments or whitespace: when they change, carry the change over, then update this. */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        val advice = "changed: carry it over, then update this lock"
        assertEquals("AnnualTaxes.swift $advice", "3cc738fbe3b18aad", lock(source("Economy/AnnualTaxes.swift")))
        assertEquals("DayPass.swift $advice", "40fa4a24d5171173", lock(source("Economy/DayPass.swift")))
        assertEquals("ExpressCargo.swift $advice", "7814baf577090d1f", lock(source("Freight/ExpressCargo.swift")))
        // Who buys a pass is worked out at the end of Tourism.swift's touristFlows.
        val buyers = source("Passenger/Tourism.swift").replace(Regex("//.*"), "")
            .substringAfter("let sights = tourism.attractions.compactMap").substringBefore("return (flows, arrivals, passes)")
        assertEquals("touristFlows $advice", "566172a766385833", lock("let sights = tourism.attractions.compactMap$buyers"))
    }

    private fun source(path: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun number(source: String, name: String): Long =
        checkNotNull(Regex("""static let $name(?:: \w+)? = ([\d_]+)\n""").find(source)) { name }.groupValues[1].replace("_", "").toLong()

    // endregion

    private fun lock(code: String): String = fnv1a64(code.replace(Regex("//.*"), "").replace(Regex("\\s+"), ""))

    /** The digest of a sweep's answers, one a line. */
    private fun digest(answers: List<String>): String = fnv1a64(answers.joinToString("") { "$it\n" })

    private fun fnv1a64(text: String): String {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        return hash.toString(16).padStart(16, '0')
    }

    /** The fixed sequence the Swift program drew its inputs from. */
    private class Draw(seed: Long) {
        private var state = seed.toULong()

        fun next(bound: Long): Long {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return (state shr 1).toLong() % bound
        }
    }

    private fun lines(table: String): List<String> = table.trimIndent().lines().filter { it.isNotBlank() }

    private fun longs(list: String): List<Long> = list.split(",").filter { it.isNotEmpty() }.map { it.toLong() }
}
