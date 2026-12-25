package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets

/*
 * Decision 2159 (iOS decision 1195): pure, offline plain-text share code for
 * player melodies (`ATL1:<base64url>-<8HEX>`). Encodes and validates the
 * melody's name, notes (via [PlayerMelodyEngine.isValid]), and a CRC-32
 * checksum with zero network dependencies. A 1:1 port of GameCore's
 * `Railway/MelodyShareCode.swift`.
 *
 * Pure values, whole numbers only. GameCore stays the one authority; nothing in
 * the app reads this yet. Change iOS first: the tests lock the Swift source.
 */

/** Why decoding a share code failed (`MelodyShareCode.DecodeError`). */
internal enum class MelodyShareDecodeError {
    INVALID_FORMAT,
    CHECKSUM_MISMATCH,
    UNSUPPORTED_VERSION,
    INVALID_NAME,
    INVALID_MELODY,
}

/** A validated melody decoded from a share code (`MelodyShareCode.Decoded`). */
internal data class MelodyShareDecoded(
    val name: String,
    val notes: List<PlayerMelNote>,
)

/** Result of [MelodyShareCodeEngine.decode]. */
internal sealed interface MelodyShareDecodeResult {
    data class Success(val value: MelodyShareDecoded) : MelodyShareDecodeResult
    data class Failure(val error: MelodyShareDecodeError) : MelodyShareDecodeResult
}

/** Plain-text `ATL1:` share-code encoder/decoder (`MelodyShareCode`, decision 1195). */
internal object MelodyShareCodeEngine {
    /** Current share-code prefix (`MelodyShareCode.prefix`). */
    const val PREFIX: String = "ATL1:"
    private const val PAYLOAD_VERSION: Int = 1
    private const val MAXIMUM_NAME_BYTES: Int = 512

    private val alphabet: ByteArray =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".encodeToByteArray()

    /** Encodes [melody] into a share code, or returns `null` if invalid. */
    fun encode(melody: PlayerMelMelody): String? =
        encode(name = melody.name, notes = melody.notes)

    /**
     * Encodes [name] and [notes] into a plain-text `ATL1:...` share code,
     * returning `null` if the name is blank/too long or [notes] break
     * [PlayerMelodyEngine.isValid].
     */
    fun encode(name: String, notes: List<PlayerMelNote>): String? {
        val trimmed = trimWhitespace(name)
        if (trimmed.isEmpty() || !PlayerMelodyEngine.isValid(notes)) return null
        val nameBytes = trimmed.encodeToByteArray()
        if (nameBytes.size > MAXIMUM_NAME_BYTES) return null

        val payload = ByteArray(4 + nameBytes.size + notes.size * 5)
        var cursor = 0
        payload[cursor++] = PAYLOAD_VERSION.toByte()
        payload[cursor++] = ((nameBytes.size ushr 8) and 0xFF).toByte()
        payload[cursor++] = (nameBytes.size and 0xFF).toByte()
        nameBytes.copyInto(payload, destinationOffset = cursor)
        cursor += nameBytes.size
        payload[cursor++] = notes.size.toByte()

        for (note in notes) {
            if (note.pitch !in 0L..255L || note.start !in 0L..65_535L || note.length !in 0L..65_535L) {
                return null
            }
            val pitch = note.pitch.toInt()
            val start = note.start.toInt()
            val length = note.length.toInt()
            payload[cursor++] = pitch.toByte()
            payload[cursor++] = ((start ushr 8) and 0xFF).toByte()
            payload[cursor++] = (start and 0xFF).toByte()
            payload[cursor++] = ((length ushr 8) and 0xFF).toByte()
            payload[cursor++] = (length and 0xFF).toByte()
        }

        val encodedPayload = base64URLEncode(payload)
        val checksum = crc32Hex(crc32(payload))
        return "$PREFIX$encodedPayload-$checksum"
    }

    /**
     * Decodes a plain-text share code, tolerating surrounding or embedded
     * whitespace/line breaks, and strictly validates checksum, UTF-8 name,
     * and [PlayerMelodyEngine.isValid].
     */
    fun decode(raw: String): MelodyShareDecodeResult {
        val compact = buildString(raw.length) {
            for (ch in raw) {
                if (!PlayerMelodyEngine.isSwiftWhitespace(ch)) append(ch)
            }
        }
        if (!compact.startsWith(PREFIX)) return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT)
        val body = compact.substring(PREFIX.length)
        val separator = body.lastIndexOf('-')
        if (separator < 0) return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT)

        val encodedPayload = body.substring(0, separator)
        val checksumText = body.substring(separator + 1)
        val expectedCRC = parseHexUInt32(checksumText)
            ?: return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT)
        val payload = base64URLDecode(encodedPayload)
            ?: return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT)
        if (payload.isEmpty()) return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT)
        if (crc32(payload) != expectedCRC) {
            return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.CHECKSUM_MISMATCH)
        }
        if ((payload[0].toInt() and 0xFF) != PAYLOAD_VERSION) {
            return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.UNSUPPORTED_VERSION)
        }
        if (payload.size < 4) {
            return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT)
        }

        val nameLength = ((payload[1].toInt() and 0xFF) shl 8) or (payload[2].toInt() and 0xFF)
        if (nameLength > MAXIMUM_NAME_BYTES || 3 + nameLength + 1 > payload.size) {
            return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT)
        }
        val nameSlice = payload.copyOfRange(3, 3 + nameLength)
        val decodedName = decodeStrictUTF8(nameSlice)
            ?: return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_NAME)
        val name = trimWhitespace(decodedName)
        if (!PlayerMelodyEngine.hasNonWhitespace(name)) {
            return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_NAME)
        }

        val countIndex = 3 + nameLength
        val noteCount = payload[countIndex].toInt() and 0xFF
        val notesStart = countIndex + 1
        if (payload.size != notesStart + noteCount * 5) {
            return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT)
        }

        val notes = ArrayList<PlayerMelNote>(noteCount)
        var cursor = notesStart
        for (i in 0 until noteCount) {
            val pitch = (payload[cursor].toInt() and 0xFF).toLong()
            val start = (((payload[cursor + 1].toInt() and 0xFF) shl 8) or (payload[cursor + 2].toInt() and 0xFF)).toLong()
            val length = (((payload[cursor + 3].toInt() and 0xFF) shl 8) or (payload[cursor + 4].toInt() and 0xFF)).toLong()
            notes += PlayerMelNote(pitch = pitch, start = start, length = length)
            cursor += 5
        }
        if (!PlayerMelodyEngine.isValid(notes)) {
            return MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_MELODY)
        }
        return MelodyShareDecodeResult.Success(MelodyShareDecoded(name = name, notes = notes))
    }

    internal fun base64URLEncode(bytes: ByteArray): String {
        val out = ByteArray((bytes.size * 4 + 2) / 3)
        var index = 0
        var outIndex = 0
        while (index < bytes.size) {
            val b0 = bytes[index].toInt() and 0xFF
            val hasB1 = index + 1 < bytes.size
            val hasB2 = index + 2 < bytes.size
            val b1 = if (hasB1) bytes[index + 1].toInt() and 0xFF else 0
            val b2 = if (hasB2) bytes[index + 2].toInt() and 0xFF else 0

            out[outIndex++] = alphabet[b0 ushr 2]
            out[outIndex++] = alphabet[((b0 and 0x03) shl 4) or (b1 ushr 4)]
            if (hasB1) {
                out[outIndex++] = alphabet[((b1 and 0x0F) shl 2) or (b2 ushr 6)]
            }
            if (hasB2) {
                out[outIndex++] = alphabet[b2 and 0x3F]
            }
            index += 3
        }
        return out.decodeToString()
    }

    internal fun base64URLDecode(text: String): ByteArray? {
        if (text.isEmpty() || text.length % 4 == 1) return null
        val raw = text.encodeToByteArray()
        val out = ByteArray((raw.size * 3) / 4)
        var index = 0
        var outIndex = 0
        while (index < raw.size) {
            val remaining = raw.size - index
            val c0 = base64Value(raw[index].toInt() and 0xFF) ?: return null
            val c1 = base64Value(raw[index + 1].toInt() and 0xFF) ?: return null
            if (remaining == 2) {
                if ((c1 and 0x0F) != 0) return null
                out[outIndex++] = ((c0 shl 2) or (c1 ushr 4)).toByte()
                break
            }
            val c2 = base64Value(raw[index + 2].toInt() and 0xFF) ?: return null
            if (remaining == 3) {
                if ((c2 and 0x03) != 0) return null
                out[outIndex++] = ((c0 shl 2) or (c1 ushr 4)).toByte()
                out[outIndex++] = (((c1 and 0x0F) shl 4) or (c2 ushr 2)).toByte()
                break
            }
            val c3 = base64Value(raw[index + 3].toInt() and 0xFF) ?: return null
            out[outIndex++] = ((c0 shl 2) or (c1 ushr 4)).toByte()
            out[outIndex++] = (((c1 and 0x0F) shl 4) or (c2 ushr 2)).toByte()
            out[outIndex++] = (((c2 and 0x03) shl 6) or c3).toByte()
            index += 4
        }
        return out.copyOf(outIndex)
    }

    private fun base64Value(byte: Int): Int? = when (byte) {
        in 65..90 -> byte - 65 // A-Z
        in 97..122 -> byte - 71 // a-z
        in 48..57 -> byte + 4 // 0-9
        45 -> 62 // -
        95 -> 63 // _
        else -> null
    }

    internal fun crc32(payload: ByteArray): UInt {
        var crc = 0xFFFF_FFFFu
        val domain = "ATL1".encodeToByteArray()
        for (byte in domain) {
            crc = crc32Step(crc, byte)
        }
        for (byte in payload) {
            crc = crc32Step(crc, byte)
        }
        return crc.inv()
    }

    private fun crc32Step(current: UInt, byte: Byte): UInt {
        var crc = current xor (byte.toUByte().toUInt())
        for (bit in 0 until 8) {
            val mask = if ((crc and 1u) != 0u) 0xFFFF_FFFFu else 0u
            crc = (crc shr 1) xor (0xEDB8_8320u and mask)
        }
        return crc
    }

    internal fun crc32Hex(value: UInt): String {
        val hex = value.toString(16).uppercase()
        return if (hex.length < 8) hex.padStart(8, '0') else hex
    }

    private fun parseHexUInt32(text: String): UInt? {
        if (text.length != 8) return null
        var value = 0u
        for (ch in text) {
            val digit = when (ch) {
                in '0'..'9' -> ch.code - '0'.code
                in 'a'..'f' -> ch.code - 'a'.code + 10
                in 'A'..'F' -> ch.code - 'A'.code + 10
                else -> return null
            }
            value = (value shl 4) or digit.toUInt()
        }
        return value
    }

    private fun trimWhitespace(text: String): String {
        var start = 0
        var end = text.length
        while (start < end && PlayerMelodyEngine.isSwiftWhitespace(text[start])) start++
        while (end > start && PlayerMelodyEngine.isSwiftWhitespace(text[end - 1])) end--
        return text.substring(start, end)
    }

    private fun decodeStrictUTF8(bytes: ByteArray): String? {
        val decoder = StandardCharsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
        return try {
            decoder.decode(ByteBuffer.wrap(bytes)).toString()
        } catch (_: CharacterCodingException) {
            null
        }
    }
}
