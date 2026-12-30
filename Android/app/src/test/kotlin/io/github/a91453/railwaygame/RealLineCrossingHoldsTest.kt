package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2459: the heights the real lines keep where they cross are iOS's. */
class RealLineCrossingHoldsTest {
    @Test fun theTableIsIOSs() {
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/RealLineCrossingHolds.swift").readText()
        val entry = Regex(
            """\.init\(line: "([^"]+)", latitude: ([\d.]+), longitude: ([\d.]+), reach: (\d+), """ +
                """height: \.(ground|over|under)(?:\((\w+)\))?(?:, beside: "([^"]+)")?\)""",
        )
        val theirs = entry.findAll(swift).map { match ->
            val (line, latitude, longitude, reach, kind, by, beside) = match.destructured
            val metres = if (by == "clear") RealLineCrossingHold.CLEAR else by.toDoubleOrNull()
            val height = when (kind) {
                "ground" -> RealLineCrossingHold.Height.OnGround
                "over" -> RealLineCrossingHold.Height.Over(metres!!)
                else -> RealLineCrossingHold.Height.Under(metres!!)
            }
            RealLineCrossingHold(line, latitude.toDouble(), longitude.toDouble(), reach.toDouble(), height, beside.ifEmpty { null })
        }.toList()
        assertEquals(Regex("""\.init\(line:""").findAll(swift).count(), theirs.size)
        assertEquals(theirs, RealLineCrossingHold.all)
        assertTrue("static let clear = ${RealLineCrossingHold.CLEAR}" in swift)
    }

    @Test fun aHoldBesideALineAsksForIt() {
        assertEquals(1, RealLineCrossingHold.of("jrwest:HRK", emptySet()).size)
        assertEquals(2, RealLineCrossingHold.of("jrwest:HRK", setOf("hanshin:HS")).size)
        assertTrue(RealLineCrossingHold.of("jrwest:O", setOf("hanshin:HS")).isEmpty())
    }
}
