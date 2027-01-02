package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException

/**
 * Decision 2602 (`AND-M4`): verifies that [PhotoPictures.save] releases native pixel memory via
 * `try / finally` on every exit path (success, early `false` return, I/O exception, OOM) while
 * never mutating or recycling a caller-retained bitmap when `recyclePicture = false`.
 */
class PhotoPicturesRecycleTest {
    private class FakeBitmap(val label: String, val mutable: Boolean) {
        var isRecycled: Boolean = false
            private set
        var recycleCalls: Int = 0
            private set
        var signedInPlace: Boolean = false

        fun recycle() {
            recycleCalls += 1
            isRecycled = true
        }
    }

    @Test
    fun mutableOwnedBitmap_isSignedInPlaceAndRecycledAfterWrite() {
        val input = FakeBitmap("capture", mutable = true)
        val events = mutableListOf<String>()

        val saved = PhotoPictures.saveWithLifecycle(
            picture = input,
            credit = "© OpenStreetMap",
            recyclePicture = true,
            isRecycled = { it.isRecycled },
            recycle = {
                events += "recycle:${it.label}"
                it.recycle()
            },
            prepare = { source, allowInPlace ->
                assertTrue("owned mutable bitmap should be signed in place", allowInPlace)
                source.signedInPlace = true
                events += "prepare:${source.label}"
                source
            },
            write = { output ->
                assertFalse("bitmap must still be live during compress", output.isRecycled)
                events += "write:${output.label}"
                true
            },
        )

        assertTrue(saved)
        assertTrue(input.signedInPlace)
        assertTrue(input.isRecycled)
        assertEquals(1, input.recycleCalls)
        assertEquals(listOf("prepare:capture", "write:capture", "recycle:capture"), events)
    }

    @Test
    fun immutableOwnedBitmap_recyclesInputBeforeWrite_andCopyInFinally() {
        val input = FakeBitmap("immutable", mutable = false)
        var copy: FakeBitmap? = null
        val events = mutableListOf<String>()

        val saved = PhotoPictures.saveWithLifecycle(
            picture = input,
            credit = "© OpenStreetMap",
            recyclePicture = true,
            isRecycled = { it.isRecycled },
            recycle = {
                events += "recycle:${it.label}"
                it.recycle()
            },
            prepare = { _, allowInPlace ->
                assertTrue(allowInPlace)
                events += "copy"
                FakeBitmap("signed-copy", mutable = true).also { copy = it }
            },
            write = { output ->
                assertTrue("input should already be recycled before MediaStore compress", input.isRecycled)
                assertFalse("signed copy must stay live during compress", output.isRecycled)
                events += "write:${output.label}"
                true
            },
        )

        assertTrue(saved)
        assertTrue(input.isRecycled)
        assertEquals(1, input.recycleCalls)
        val createdCopy = checkNotNull(copy)
        assertTrue(createdCopy.isRecycled)
        assertEquals(1, createdCopy.recycleCalls)
        assertEquals(listOf("copy", "recycle:immutable", "write:signed-copy", "recycle:signed-copy"), events)
    }

    @Test
    fun blankCreditOwnedBitmap_skipsPrepareAndRecyclesInput() {
        val input = FakeBitmap("blank-credit", mutable = false)
        var prepareCalled = false

        val saved = PhotoPictures.saveWithLifecycle(
            picture = input,
            credit = "   ",
            recyclePicture = true,
            isRecycled = { it.isRecycled },
            recycle = { it.recycle() },
            prepare = { _, _ ->
                prepareCalled = true
                input
            },
            write = { output ->
                assertTrue(output === input)
                assertFalse(output.isRecycled)
                true
            },
        )

        assertTrue(saved)
        assertFalse(prepareCalled)
        assertTrue(input.isRecycled)
        assertEquals(1, input.recycleCalls)
    }

    @Test
    fun earlyFalseReturnFromWrite_stillRecyclesOwnedAndCopyBitmaps() {
        val input = FakeBitmap("input", mutable = false)
        var copy: FakeBitmap? = null

        val saved = PhotoPictures.saveWithLifecycle(
            picture = input,
            credit = "© Map",
            recyclePicture = true,
            isRecycled = { it.isRecycled },
            recycle = { it.recycle() },
            prepare = { _, _ -> FakeBitmap("copy", mutable = true).also { copy = it } },
            write = { false },
        )

        assertFalse(saved)
        assertTrue(input.isRecycled)
        assertEquals(1, input.recycleCalls)
        val createdCopy = checkNotNull(copy)
        assertTrue(createdCopy.isRecycled)
        assertEquals(1, createdCopy.recycleCalls)
    }

    @Test
    fun ioExceptionAndOom_returnFalseAndRecycleAllOwnedOrTemporaryBitmaps() {
        for (failure in listOf(IOException("disk full"), OutOfMemoryError("bitmap oom"))) {
            // Failure during write after copy creation
            val writeInput = FakeBitmap("write-input", mutable = false)
            var writeCopy: FakeBitmap? = null
            val errors = mutableListOf<Throwable>()
            val writeResult = PhotoPictures.saveWithLifecycle(
                picture = writeInput,
                credit = "© Map",
                recyclePicture = true,
                isRecycled = { it.isRecycled },
                recycle = { it.recycle() },
                prepare = { _, _ -> FakeBitmap("write-copy", mutable = true).also { writeCopy = it } },
                write = { throw failure },
                onError = { errors += it },
            )
            assertFalse(writeResult)
            assertEquals(1, errors.size)
            assertTrue(writeInput.isRecycled)
            assertEquals(1, writeInput.recycleCalls)
            val createdCopy = checkNotNull(writeCopy)
            assertTrue(createdCopy.isRecycled)
            assertEquals(1, createdCopy.recycleCalls)

            // Failure during prepare before write
            val prepInput = FakeBitmap("prep-input", mutable = true)
            val prepErrors = mutableListOf<Throwable>()
            val prepResult = PhotoPictures.saveWithLifecycle(
                picture = prepInput,
                credit = "© Map",
                recyclePicture = true,
                isRecycled = { it.isRecycled },
                recycle = { it.recycle() },
                prepare = { _, _ -> throw failure },
                write = { error("write must not run after prepare fails") },
                onError = { prepErrors += it },
            )
            assertFalse(prepResult)
            assertEquals(1, prepErrors.size)
            assertTrue(prepInput.isRecycled)
            assertEquals(1, prepInput.recycleCalls)
        }
    }

    @Test
    fun callerRetainedBitmap_isNeverMutatedOrRecycled_whileTempCopyIsRecycled() {
        val external = FakeBitmap("external-mutable", mutable = true)
        var tempCopy: FakeBitmap? = null

        val saved = PhotoPictures.saveWithLifecycle(
            picture = external,
            credit = "© OpenStreetMap",
            recyclePicture = false,
            isRecycled = { it.isRecycled },
            recycle = { it.recycle() },
            prepare = { source, allowInPlace ->
                assertFalse("caller-retained bitmap must never be mutated in place", allowInPlace)
                assertTrue(source === external)
                FakeBitmap("temp-signed", mutable = true).also { tempCopy = it }
            },
            write = { output ->
                assertTrue(output === tempCopy)
                assertFalse(external.isRecycled)
                assertFalse(output.isRecycled)
                true
            },
        )

        assertTrue(saved)
        assertFalse("caller-retained bitmap must not be mutated", external.signedInPlace)
        assertFalse("caller-retained bitmap must never be recycled", external.isRecycled)
        assertEquals(0, external.recycleCalls)
        val createdCopy = checkNotNull(tempCopy)
        assertTrue("temporary watermark copy must be recycled", createdCopy.isRecycled)
        assertEquals(1, createdCopy.recycleCalls)

        // Blank credit with recyclePicture = false also leaves caller bitmap untouched.
        val blankSaved = PhotoPictures.saveWithLifecycle(
            picture = external,
            credit = "",
            recyclePicture = false,
            isRecycled = { it.isRecycled },
            recycle = { it.recycle() },
            prepare = { _, _ -> error("should not copy for blank credit") },
            write = { it === external },
        )
        assertTrue(blankSaved)
        assertFalse(external.isRecycled)
        assertEquals(0, external.recycleCalls)

        // Failure with recyclePicture = false recycles temp copy but preserves external bitmap.
        var failedCopy: FakeBitmap? = null
        val failed = PhotoPictures.saveWithLifecycle(
            picture = external,
            credit = "© OpenStreetMap",
            recyclePicture = false,
            isRecycled = { it.isRecycled },
            recycle = { it.recycle() },
            prepare = { _, allowInPlace ->
                assertFalse(allowInPlace)
                FakeBitmap("failed-copy", mutable = true).also { failedCopy = it }
            },
            write = { throw IOException("storage full") },
        )
        assertFalse(failed)
        assertFalse(external.isRecycled)
        assertEquals(0, external.recycleCalls)
        assertTrue(checkNotNull(failedCopy).isRecycled)
    }

    @Test
    fun consecutiveBurstCaptures_leaveZeroUnrecycledBitmaps() {
        val allocated = mutableListOf<FakeBitmap>()
        repeat(20) { shot ->
            val input = FakeBitmap("shot-$shot", mutable = shot % 2 == 0).also(allocated::add)
            PhotoPictures.saveWithLifecycle(
                picture = input,
                credit = if (shot % 5 == 0) "" else "© OpenStreetMap",
                recyclePicture = true,
                isRecycled = { it.isRecycled },
                recycle = { it.recycle() },
                prepare = { source, allowInPlace ->
                    if (allowInPlace && source.mutable) {
                        source
                    } else {
                        FakeBitmap("copy-$shot", mutable = true).also(allocated::add)
                    }
                },
                write = {
                    when (shot % 4) {
                        0 -> true
                        1 -> false
                        2 -> throw IOException("transient")
                        else -> throw OutOfMemoryError("burst")
                    }
                },
            )
        }
        assertTrue("burst allocated bitmaps", allocated.size >= 20)
        assertEquals(
            "no native bitmap may remain unrecycled after burst captures",
            emptyList<String>(),
            allocated.filterNot { it.isRecycled }.map { it.label },
        )
    }

    @Test
    fun photoPicturesSource_wiresFinallyRecycleAndSignedFailureCleanup() {
        val src = StringsAndWiringTestSources.source("PhotoPictures.kt")
        assertTrue(src.contains("recyclePicture: Boolean = true"))
        assertTrue(src.contains("it.recycle()"))
        assertTrue(src.contains("finally {"))
        assertTrue(src.contains("if (signed !== picture && !signed.isRecycled) signed.recycle()"))
        assertFalse("zero !! allowed", src.contains("!!"))
    }
}
