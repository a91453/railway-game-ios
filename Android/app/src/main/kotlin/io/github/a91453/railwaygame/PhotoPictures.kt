// Decision 1986: this lint check comes with MapLibre's own Timber, and asks an app
// that logs with Timber not to mix in Log. The app plants no Timber tree, so a
// line sent there would be lost.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.content.ContentResolver
import android.content.ContentValues
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import android.util.Log
import java.io.IOException
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** What the map gives for a picture: its own drawing with nothing of the screen over it, and the camera that drew it. */
internal class PhotoPicture<P>(val picture: P, val sight: PhotoSight?)

/** What became of a picture. */
internal data class PhotoOutcome(val isSaved: Boolean, val kept: RailPassportStore.SaveResult?)

/**
 * Decision 2325: one press of the shutter. The picture goes to the phone's own and, on its own, the
 * postcards it is go into the passport: neither waits on the other's luck. No Android in it.
 */
internal class PhotoShutter<P>(
    private val take: () -> PhotoPicture<P>?,
    /** The ids of the postcards a picture from there is. */
    private val postcards: suspend (PhotoSight) -> List<String>,
    private val keep: suspend (List<String>) -> RailPassportStore.SaveResult?,
    private val save: suspend (P) -> Boolean,
) {
    suspend fun press(): PhotoOutcome {
        val taken = take() ?: return PhotoOutcome(isSaved = false, kept = null)
        val ids = taken.sight?.let { postcards(it) }.orEmpty()
        val kept = if (ids.isEmpty()) null else keep(ids)
        return PhotoOutcome(save(taken.picture), kept)
    }
}

/**
 * Decision 2325: puts a picture among the phone's own (`MediaStore`, the Pictures folder). An app
 * needs no permission for pictures it adds itself. Until it is written whole it is pending, which no
 * gallery shows; one that fails leaves nothing behind. Runs off the main thread, and never throws.
 */
internal object PhotoPictures {
    private const val TAG = "PhotoPictures"
    const val MIME_TYPE = "image/jpeg"
    private const val QUALITY = 95

    /** The album, by the game's own name. */
    const val ALBUM = "AlongTheLine"

    /** `AlongTheLine_20261228_153012_345.jpg`, by the device's clock and in digits every gallery sorts. */
    fun fileName(epochMillis: Long, zone: ZoneId): String =
        "${ALBUM}_${DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss_SSS", Locale.ROOT).format(Instant.ofEpochMilli(epochMillis).atZone(zone))}.jpg"

    /** Saves [picture] with [credit], the map data's own, small in its corner. */
    fun save(resolver: ContentResolver, picture: Bitmap, credit: String, density: Float): Boolean {
        var added: Uri? = null
        return try {
            val signed = signed(picture, credit, density)
            val now = System.currentTimeMillis()
            val uri = resolver.insert(
                MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
                ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, fileName(now, ZoneId.systemDefault()))
                    put(MediaStore.Images.Media.MIME_TYPE, MIME_TYPE)
                    put(MediaStore.Images.Media.DATE_TAKEN, now)
                    put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/$ALBUM")
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                },
            ) ?: return false
            added = uri
            val isWritten = resolver.openOutputStream(uri)?.use { signed.compress(Bitmap.CompressFormat.JPEG, QUALITY, it) } == true
            if (!isWritten) throw IOException("The picture was not written")
            val shown = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
            if (resolver.update(uri, shown, null, null) != 1) throw IOException("The picture was not published")
            true
        } catch (e: Exception) {
            // No storage, no space, a profile that keeps no pictures: the player is told, and plays on.
            Log.w(TAG, "The picture was not saved", e)
            remove(resolver, added)
            false
        } catch (e: OutOfMemoryError) {
            Log.w(TAG, "No memory for the picture", e)
            remove(resolver, added)
            false
        }
    }

    /** Takes back a picture that was only begun. */
    private fun remove(resolver: ContentResolver, begun: Uri?) {
        if (begun == null) return
        try {
            resolver.delete(begun, null, null)
        } catch (e: Exception) {
            Log.w(TAG, "The unfinished picture was not removed", e)
        }
    }

    /** [picture] with [credit] in its lower left corner, as iOS's pictures of the map carry it. */
    private fun signed(picture: Bitmap, credit: String, density: Float): Bitmap {
        if (credit.isBlank()) return picture
        val signed = if (picture.isMutable) picture else picture.copy(Bitmap.Config.ARGB_8888, true) ?: throw IOException("No room to sign the picture")
        val size = CREDIT_DP * density
        val margin = CREDIT_MARGIN_DP * density
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            color = CREDIT_COLOUR
            textSize = size
            setShadowLayer(size / 4f, 0f, 0f, CREDIT_SHADE)
        }
        val room = signed.width - margin * 2f
        val wide = paint.measureText(credit)
        if (room > 0f && wide > room) paint.textSize = size * room / wide
        Canvas(signed).drawText(credit, margin, signed.height - margin - paint.descent(), paint)
        return signed
    }

    private const val CREDIT_DP = 10f
    private const val CREDIT_MARGIN_DP = 8f

    /** On a picture and no part of the interface: white over a soft dark edge reads on any sky or ground. */
    private const val CREDIT_COLOUR = -0x1a000001
    private const val CREDIT_SHADE = -0x67000000
}
