package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1732: the player's train model choice per line, kept on the
 * device as one string, outside the save.
 */
class TrainLiveryPreferenceStoreTest {
    private val i = TrainModelVariant.INTERCITY
    private val e = TrainModelVariant.EXPRESS
    private val c = TrainModelVariant.COMMUTER

    @Test
    fun encodeAndDecode_roundTripEveryVariantAndAwkwardKeys() {
        val overrides = mapOf(
            "code:bl" to e,
            "code:thsr" to c,
            "name:Blue Line" to i,
            "name:a=b%c\nd\re" to e,
            "name:板南線" to i,
            "name:%3D" to c,
        )
        val text = TrainLiveryOverride.encode(overrides)
        assertEquals(overrides, TrainLiveryOverride.decode(text))
        // One line per entry; no raw newline, carriage return or equals sign leaks from a key.
        assertEquals(overrides.size, text.split('\n').size)
        for (line in text.split('\n')) assertEquals(line, 1, line.count { it == '=' })
        assertFalse(text.contains('\r'))
        // The same map always gives the same text, whatever its order.
        assertEquals(text, TrainLiveryOverride.encode(overrides.entries.reversed().associate { it.key to it.value }))
        assertEquals("code:bl=express\ncode:thsr=commuter", TrainLiveryOverride.encode(mapOf("code:thsr" to c, "code:bl" to e)))
        for (variant in TrainModelVariant.entries) {
            assertEquals(variant, TrainLiveryOverride.parseVariant(TrainLiveryOverride.storageKey(variant)))
        }
    }

    @Test
    fun decode_skipsDamagedEntriesAndKeepsTheRest() {
        assertEquals(emptyMap<String, TrainModelVariant>(), TrainLiveryOverride.decode(null))
        assertEquals(emptyMap<String, TrainModelVariant>(), TrainLiveryOverride.decode(""))
        val damaged = listOf(
            "code:bl=express",
            "no separator",
            "=commuter",
            "   =intercity",
            "code:x=monorail",
            "code:y=",
            "code:bad%zz=express",
            "code:cut%3=express",
            "code:thsr= Commuter ",
            "code:bl=intercity",
            "code:crlf=express\r",
        ).joinToString("\n")
        assertEquals(
            mapOf("code:bl" to i, "code:thsr" to c, "code:crlf" to e),
            TrainLiveryOverride.decode(damaged),
        )
        // Blank keys are never written.
        assertEquals("", TrainLiveryOverride.encode(mapOf("" to e, "  " to c)))
    }

    @Test
    fun theStore_setsClearsAndResets() {
        val store = InMemoryTrainLiveryPreferenceStore()
        assertTrue(store.load().isEmpty())
        assertNull(store.raw)

        assertEquals(mapOf("code:bl" to e), store.set("code:bl", e))
        store.set("code:thsr", c)
        assertEquals(mapOf("code:bl" to e, "code:thsr" to c), store.load())
        // Choosing again replaces the choice.
        store.set("code:bl", i)
        assertEquals(i, store.load()["code:bl"])
        // A blank key is never kept.
        store.set(" ", e)
        assertEquals(setOf("code:bl", "code:thsr"), store.load().keys)

        assertEquals(mapOf("code:thsr" to c), store.clear("code:bl"))
        assertEquals(mapOf("code:thsr" to c), store.set("code:missing", null))
        store.reset()
        assertTrue(store.load().isEmpty())
        assertNull(store.raw)
    }

    @Test
    fun theStore_survivesDamagedTextAndRewritesItClean() {
        val store = InMemoryTrainLiveryPreferenceStore("code:bl=express\ngarbage\ncode:z=hovercraft")
        assertEquals(mapOf("code:bl" to e), store.load())
        store.set("code:thsr", i)
        assertEquals("code:bl=express\ncode:thsr=intercity", store.raw)
    }

    @Test
    fun theStoredChoices_driveTheResolver() {
        val store = InMemoryTrainLiveryPreferenceStore()
        store.set(TrainLiveryOverride.lineKey("板南線", "BL"), i)
        val reopened = InMemoryTrainLiveryPreferenceStore(store.raw)
        assertEquals(i, TrainVariantResolver.resolve("板南線", "BL", isHighSpeed = false, isFreight = false, cars = 6, liveryOverrides = reopened.load()))
        reopened.reset()
        assertEquals(c, TrainVariantResolver.resolve("板南線", "BL", isHighSpeed = false, isFreight = false, cars = 6, liveryOverrides = reopened.load()))
    }

    @Test
    fun theDeviceStore_keepsItsOwnFileAndNeverTouchesTheSave() {
        val source = StringsAndWiringTestSources.source("TrainLiveryPreferenceStore.kt")
        assertTrue(source.contains("const val PREFS_NAME = \"along_the_line_train_livery\""))
        assertFalse(source.contains("GameCoreNative"))
        assertFalse(source.contains("SaveSlot"))
        // The app's other preferences are untouched.
        val prefs = StringsAndWiringTestSources.source("AppPreferences.kt")
        assertFalse(prefs.contains("livery"))
    }
}
