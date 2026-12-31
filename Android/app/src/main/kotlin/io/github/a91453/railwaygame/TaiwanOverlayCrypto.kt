package io.github.a91453.railwaygame

/*
 * Decision 2089: Android port of iOS's `Sources/GamePresentation/TaiwanOverlayCrypto.swift`
 * (decision 1573). Pure Kotlin with zero external or platform-crypto dependencies, so
 * Android runs the exact same FIPS 180-4 SHA-256 / SHA-512 and RFC 8032 Ed25519
 * verification rules as iOS and Linux CI.
 *
 * Only verification lives here: the signing key never enters the repository or the app.
 * The Ed25519 check is a direct port of TweetNaCl's `crypto_sign_open` (Bernstein,
 * van Gastel, Janssen, Lange, Schwabe, Smetsers; public domain) with the RFC 8032 §5.1.7
 * strict checks: S must be below the group order L, the public key's y must be canonical
 * (below p = 2^255 - 19), and x = 0 with the sign bit set is rejected.
 */

/** Decision 2089 (iOS decision 1573): pure-Kotlin SHA-256, SHA-512 and Ed25519 verification. */
object TaiwanOverlayCrypto {
    // region SHA-256

    internal val k256: IntArray = intArrayOf(
        0x428a2f98, 0x71374491, 0xb5c0fbcfu.toInt(), 0xe9b5dba5u.toInt(),
        0x3956c25b, 0x59f111f1, 0x923f82a4u.toInt(), 0xab1c5ed5u.toInt(),
        0xd807aa98u.toInt(), 0x12835b01, 0x243185be, 0x550c7dc3,
        0x72be5d74, 0x80deb1feu.toInt(), 0x9bdc06a7u.toInt(), 0xc19bf174u.toInt(),
        0xe49b69c1u.toInt(), 0xefbe4786u.toInt(), 0x0fc19dc6, 0x240ca1cc,
        0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152u.toInt(), 0xa831c66du.toInt(), 0xb00327c8u.toInt(), 0xbf597fc7u.toInt(),
        0xc6e00bf3u.toInt(), 0xd5a79147u.toInt(), 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
        0x650a7354, 0x766a0abb, 0x81c2c92eu.toInt(), 0x92722c85u.toInt(),
        0xa2bfe8a1u.toInt(), 0xa81a664bu.toInt(), 0xc24b8b70u.toInt(), 0xc76c51a3u.toInt(),
        0xd192e819u.toInt(), 0xd6990624u.toInt(), 0xf40e3585u.toInt(), 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
        0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814u.toInt(), 0x8cc70208u.toInt(),
        0x90befffau.toInt(), 0xa4506cebu.toInt(), 0xbef9a3f7u.toInt(), 0xc67178f2u.toInt(),
    )

    /** The SHA-256 digest of [message] (32 bytes). */
    fun sha256(message: ByteArray): ByteArray = sha256(message, 0, message.size)

    /** The SHA-256 digest of `message[offset until offset + length]` (32 bytes), streaming without copying the payload. */
    internal fun sha256(message: ByteArray, offset: Int, length: Int): ByteArray {
        require(offset >= 0 && length >= 0 && offset <= message.size - length) {
            "Range [$offset, ${offset.toLong() + length}) out of bounds for size ${message.size}"
        }
        val h = intArrayOf(
            0x6a09e667, 0xbb67ae85u.toInt(), 0x3c6ef372, 0xa54ff53au.toInt(),
            0x510e527f, 0x9b05688cu.toInt(), 0x1f83d9ab, 0x5be0cd19,
        )
        val w = IntArray(64)
        var pos = offset
        val end = offset + length
        while (pos + 64 <= end) {
            compress256(h, w, message, pos)
            pos += 64
        }
        val remaining = end - pos
        val tail = ByteArray(if (remaining < 56) 64 else 128)
        if (remaining > 0) {
            message.copyInto(tail, 0, pos, end)
        }
        tail[remaining] = 0x80.toByte()
        val bits = length.toLong() shl 3
        val lengthAt = tail.size - 8
        for (j in 0 until 8) {
            tail[lengthAt + j] = (bits ushr (56 - 8 * j)).toByte()
        }
        compress256(h, w, tail, 0)
        if (tail.size == 128) {
            compress256(h, w, tail, 64)
        }
        val out = ByteArray(32)
        for (i in 0 until 8) {
            val v = h[i]
            out[4 * i] = (v ushr 24).toByte()
            out[4 * i + 1] = (v ushr 16).toByte()
            out[4 * i + 2] = (v ushr 8).toByte()
            out[4 * i + 3] = v.toByte()
        }
        return out
    }

    private fun compress256(h: IntArray, w: IntArray, block: ByteArray, start: Int) {
        for (t in 0 until 16) {
            val i = start + 4 * t
            w[t] = ((block[i].toInt() and 0xFF) shl 24) or
                ((block[i + 1].toInt() and 0xFF) shl 16) or
                ((block[i + 2].toInt() and 0xFF) shl 8) or
                (block[i + 3].toInt() and 0xFF)
        }
        for (t in 16 until 64) {
            val w15 = w[t - 15]
            val w2 = w[t - 2]
            val s0 = rotr32(w15, 7) xor rotr32(w15, 18) xor (w15 ushr 3)
            val s1 = rotr32(w2, 17) xor rotr32(w2, 19) xor (w2 ushr 10)
            w[t] = w[t - 16] + s0 + w[t - 7] + s1
        }
        var a = h[0]
        var b = h[1]
        var c = h[2]
        var d = h[3]
        var e = h[4]
        var f = h[5]
        var g = h[6]
        var hh = h[7]
        for (t in 0 until 64) {
            val s1 = rotr32(e, 6) xor rotr32(e, 11) xor rotr32(e, 25)
            val ch = (e and f) xor (e.inv() and g)
            val t1 = hh + s1 + ch + k256[t] + w[t]
            val s0 = rotr32(a, 2) xor rotr32(a, 13) xor rotr32(a, 22)
            val maj = (a and b) xor (a and c) xor (b and c)
            val t2 = s0 + maj
            hh = g
            g = f
            f = e
            e = d + t1
            d = c
            c = b
            b = a
            a = t1 + t2
        }
        h[0] += a
        h[1] += b
        h[2] += c
        h[3] += d
        h[4] += e
        h[5] += f
        h[6] += g
        h[7] += hh
    }

    // endregion

    // region SHA-512

    internal val k512: LongArray = longArrayOf(
        0x428a2f98d728ae22L, 0x7137449123ef65cdL, 0xb5c0fbcfec4d3b2fuL.toLong(), 0xe9b5dba58189dbbcuL.toLong(),
        0x3956c25bf348b538L, 0x59f111f1b605d019L, 0x923f82a4af194f9buL.toLong(), 0xab1c5ed5da6d8118uL.toLong(),
        0xd807aa98a3030242uL.toLong(), 0x12835b0145706fbeL, 0x243185be4ee4b28cL, 0x550c7dc3d5ffb4e2L,
        0x72be5d74f27b896fL, 0x80deb1fe3b1696b1uL.toLong(), 0x9bdc06a725c71235uL.toLong(), 0xc19bf174cf692694uL.toLong(),
        0xe49b69c19ef14ad2uL.toLong(), 0xefbe4786384f25e3uL.toLong(), 0x0fc19dc68b8cd5b5L, 0x240ca1cc77ac9c65L,
        0x2de92c6f592b0275L, 0x4a7484aa6ea6e483L, 0x5cb0a9dcbd41fbd4L, 0x76f988da831153b5L,
        0x983e5152ee66dfabuL.toLong(), 0xa831c66d2db43210uL.toLong(), 0xb00327c898fb213fuL.toLong(), 0xbf597fc7beef0ee4uL.toLong(),
        0xc6e00bf33da88fc2uL.toLong(), 0xd5a79147930aa725uL.toLong(), 0x06ca6351e003826fL, 0x142929670a0e6e70L,
        0x27b70a8546d22ffcL, 0x2e1b21385c26c926L, 0x4d2c6dfc5ac42aedL, 0x53380d139d95b3dfL,
        0x650a73548baf63deL, 0x766a0abb3c77b2a8L, 0x81c2c92e47edaee6uL.toLong(), 0x92722c851482353buL.toLong(),
        0xa2bfe8a14cf10364uL.toLong(), 0xa81a664bbc423001uL.toLong(), 0xc24b8b70d0f89791uL.toLong(), 0xc76c51a30654be30uL.toLong(),
        0xd192e819d6ef5218uL.toLong(), 0xd69906245565a910uL.toLong(), 0xf40e35855771202auL.toLong(), 0x106aa07032bbd1b8L,
        0x19a4c116b8d2d0c8L, 0x1e376c085141ab53L, 0x2748774cdf8eeb99L, 0x34b0bcb5e19b48a8L,
        0x391c0cb3c5c95a63L, 0x4ed8aa4ae3418acbL, 0x5b9cca4f7763e373L, 0x682e6ff3d6b2b8a3L,
        0x748f82ee5defb2fcL, 0x78a5636f43172f60L, 0x84c87814a1f0ab72uL.toLong(), 0x8cc702081a6439ecuL.toLong(),
        0x90befffa23631e28uL.toLong(), 0xa4506cebde82bde9uL.toLong(), 0xbef9a3f7b2c67915uL.toLong(), 0xc67178f2e372532buL.toLong(),
        0xca273eceea26619cuL.toLong(), 0xd186b8c721c0c207uL.toLong(), 0xeada7dd6cde0eb1euL.toLong(), 0xf57d4f7fee6ed178uL.toLong(),
        0x06f067aa72176fbaL, 0x0a637dc5a2c898a6L, 0x113f9804bef90daeL, 0x1b710b35131c471bL,
        0x28db77f523047d84L, 0x32caab7b40c72493L, 0x3c9ebe0a15c9bebcL, 0x431d67c49c100d4cL,
        0x4cc5d4becb3e42b6L, 0x597f299cfc657e2aL, 0x5fcb6fab3ad6faecL, 0x6c44198c4a475817L,
    )

    /** The SHA-512 digest of [message] (64 bytes). */
    fun sha512(message: ByteArray): ByteArray = sha512Parts(message)

    /** Streams multiple slices through SHA-512 without concatenating large messages in memory. */
    private fun sha512Parts(vararg parts: ByteArray): ByteArray {
        val h = longArrayOf(
            0x6a09e667f3bcc908L, 0xbb67ae8584caa73buL.toLong(),
            0x3c6ef372fe94f82bL, 0xa54ff53a5f1d36f1uL.toLong(),
            0x510e527fade682d1L, 0x9b05688c2b3e6c1fuL.toLong(),
            0x1f83d9abfb41bd6bL, 0x5be0cd19137e2179L,
        )
        val w = LongArray(80)
        val block = ByteArray(128)
        var buffered = 0
        var totalBytes = 0L
        for (part in parts) {
            totalBytes += part.size.toLong()
            var offset = 0
            if (buffered > 0) {
                val take = minOf(128 - buffered, part.size)
                part.copyInto(block, buffered, 0, take)
                buffered += take
                offset += take
                if (buffered == 128) {
                    compress512(h, w, block, 0)
                    buffered = 0
                }
            }
            while (offset + 128 <= part.size) {
                compress512(h, w, part, offset)
                offset += 128
            }
            val remaining = part.size - offset
            if (remaining > 0) {
                part.copyInto(block, 0, offset, part.size)
                buffered = remaining
            }
        }
        block[buffered] = 0x80.toByte()
        buffered += 1
        if (buffered > 112) {
            block.fill(0, buffered, 128)
            compress512(h, w, block, 0)
            block.fill(0, 0, 112)
        } else {
            block.fill(0, buffered, 112)
        }
        val highBits = totalBytes ushr 61
        val lowBits = totalBytes shl 3
        for (j in 0 until 8) {
            block[112 + j] = (highBits ushr (56 - 8 * j)).toByte()
            block[120 + j] = (lowBits ushr (56 - 8 * j)).toByte()
        }
        compress512(h, w, block, 0)
        val out = ByteArray(64)
        for (i in 0 until 8) {
            val v = h[i]
            for (j in 0 until 8) {
                out[8 * i + j] = (v ushr (56 - 8 * j)).toByte()
            }
        }
        return out
    }

    private fun compress512(h: LongArray, w: LongArray, block: ByteArray, start: Int) {
        for (t in 0 until 16) {
            var v = 0L
            val base = start + 8 * t
            for (j in 0 until 8) {
                v = (v shl 8) or (block[base + j].toLong() and 0xFFL)
            }
            w[t] = v
        }
        for (t in 16 until 80) {
            val w15 = w[t - 15]
            val w2 = w[t - 2]
            val s0 = rotr64(w15, 1) xor rotr64(w15, 8) xor (w15 ushr 7)
            val s1 = rotr64(w2, 19) xor rotr64(w2, 61) xor (w2 ushr 6)
            w[t] = w[t - 16] + s0 + w[t - 7] + s1
        }
        var a = h[0]
        var b = h[1]
        var c = h[2]
        var d = h[3]
        var e = h[4]
        var f = h[5]
        var g = h[6]
        var hh = h[7]
        for (t in 0 until 80) {
            val s1 = rotr64(e, 14) xor rotr64(e, 18) xor rotr64(e, 41)
            val ch = (e and f) xor (e.inv() and g)
            val t1 = hh + s1 + ch + k512[t] + w[t]
            val s0 = rotr64(a, 28) xor rotr64(a, 34) xor rotr64(a, 39)
            val maj = (a and b) xor (a and c) xor (b and c)
            val t2 = s0 + maj
            hh = g
            g = f
            f = e
            e = d + t1
            d = c
            c = b
            b = a
            a = t1 + t2
        }
        h[0] += a
        h[1] += b
        h[2] += c
        h[3] += d
        h[4] += e
        h[5] += f
        h[6] += g
        h[7] += hh
    }

    private fun rotr32(x: Int, n: Int): Int = (x ushr n) or (x shl (32 - n))
    private fun rotr64(x: Long, n: Int): Long = (x ushr n) or (x shl (64 - n))

    // endregion

    // region Ed25519 (RFC 8032), verification only

    /**
     * Whether [signature] (64 bytes) is [publicKey]'s (32 bytes) Ed25519 signature of [message].
     * Any malformed input is simply `false`.
     */
    fun ed25519Verify(signature: ByteArray, message: ByteArray, publicKey: ByteArray): Boolean {
        if (signature.size != 64 || publicKey.size != 32) return false
        val r = signature.copyOfRange(0, 32)
        val s = signature.copyOfRange(32, 64)
        if (!isBelowOrder(s)) return false
        val q = Field.unpackNegated(publicKey) ?: return false
        val h = Field.reduced(sha512Parts(r, publicKey, message))
        val p = Field.scalarMult(q, h)
        val sb = Field.scalarBase(s)
        Field.add(p, sb)
        return Field.pack(p).contentEquals(r)
    }

    /** The group order L, little-endian. */
    internal val order: ByteArray = byteArrayOf(
        0xed.toByte(), 0xd3.toByte(), 0xf5.toByte(), 0x5c, 0x1a, 0x63, 0x12, 0x58,
        0xd6.toByte(), 0x9c.toByte(), 0xf7.toByte(), 0xa2.toByte(), 0xde.toByte(), 0xf9.toByte(), 0xde.toByte(), 0x14,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10,
    )

    /** RFC 8032 §5.1.7: S (little-endian) must be strictly below L. */
    private fun isBelowOrder(s: ByteArray): Boolean {
        for (i in 31 downTo 0) {
            val sb = s[i].toInt() and 0xFF
            val ob = order[i].toInt() and 0xFF
            if (sb != ob) return sb < ob
        }
        return false
    }

    /**
     * GF(2^255 - 19) in sixteen 16-bit limbs (TweetNaCl's `gf`), and twisted Edwards points
     * in extended coordinates over it.
     */
    internal object Field {
        private val zero: LongArray = LongArray(16)
        private val one: LongArray = LongArray(16) { if (it == 0) 1L else 0L }
        internal val d: LongArray = longArrayOf(
            0x78a3, 0x1359, 0x4dca, 0x75eb, 0xd8ab, 0x4141, 0x0a4d, 0x0070,
            0xe898, 0x7779, 0x4079, 0x8cc7, 0xfe73, 0x2b6f, 0x6cee, 0x5203,
        )
        internal val d2: LongArray = longArrayOf(
            0xf159, 0x26b2, 0x9b94, 0xebd6, 0xb156, 0x8283, 0x149a, 0x00e0,
            0xd130, 0xeef3, 0x80f2, 0x198e, 0xfce7, 0x56df, 0xd9dc, 0x2406,
        )
        internal val baseX: LongArray = longArrayOf(
            0xd51a, 0x8f25, 0x2d60, 0xc956, 0xa7b2, 0x9525, 0xc760, 0x692c,
            0xdc5c, 0xfdd6, 0xe231, 0xc0a4, 0x53fe, 0xcd6e, 0x36d3, 0x2169,
        )
        internal val baseY: LongArray = longArrayOf(
            0x6658, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666,
            0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666,
        )
        internal val sqrtMinusOne: LongArray = longArrayOf(
            0xa0b0, 0x4a0e, 0x1b27, 0xc4ee, 0xe478, 0xad2f, 0x1806, 0x2f43,
            0xd7a7, 0x3dfb, 0x0099, 0x2b4d, 0xdf0b, 0x4fc1, 0x2480, 0x2b83,
        )

        private fun carry(o: LongArray) {
            for (i in 0 until 16) {
                o[i] += 1L shl 16
                val c = o[i] shr 16
                if (i < 15) {
                    o[i + 1] += c - 1L
                } else {
                    o[0] += 38L * (c - 1L)
                }
                o[i] -= c shl 16
            }
        }

        private fun select(p: LongArray, q: LongArray, bit: Long) {
            val mask = (bit - 1L).inv()
            for (i in 0 until 16) {
                val t = mask and (p[i] xor q[i])
                p[i] = p[i] xor t
                q[i] = q[i] xor t
            }
        }

        private fun packed(n: LongArray): ByteArray {
            val t = n.copyOf()
            carry(t)
            carry(t)
            carry(t)
            val m = LongArray(16)
            repeat(2) {
                m[0] = t[0] - 0xffedL
                for (i in 1 until 15) {
                    m[i] = t[i] - 0xffffL - ((m[i - 1] shr 16) and 1L)
                    m[i - 1] = m[i - 1] and 0xffffL
                }
                m[15] = t[15] - 0x7fffL - ((m[14] shr 16) and 1L)
                val b = (m[15] shr 16) and 1L
                m[14] = m[14] and 0xffffL
                select(t, m, 1L - b)
            }
            val out = ByteArray(32)
            for (i in 0 until 16) {
                out[2 * i] = (t[i] and 0xFFL).toByte()
                out[2 * i + 1] = ((t[i] shr 8) and 0xFFL).toByte()
            }
            return out
        }

        private fun parity(a: LongArray): Int = packed(a)[0].toInt() and 1

        private fun unpacked(n: ByteArray): LongArray {
            val o = LongArray(16)
            for (i in 0 until 16) {
                o[i] = (n[2 * i].toLong() and 0xFFL) + ((n[2 * i + 1].toLong() and 0xFFL) shl 8)
            }
            o[15] = o[15] and 0x7fffL
            return o
        }

        private fun sum(a: LongArray, b: LongArray): LongArray = LongArray(16) { a[it] + b[it] }
        private fun difference(a: LongArray, b: LongArray): LongArray = LongArray(16) { a[it] - b[it] }

        private fun product(a: LongArray, b: LongArray): LongArray {
            val t = LongArray(31)
            for (i in 0 until 16) {
                val ai = a[i]
                for (j in 0 until 16) {
                    t[i + j] += ai * b[j]
                }
            }
            for (i in 0 until 15) {
                t[i] += 38L * t[i + 16]
            }
            val o = t.copyOfRange(0, 16)
            carry(o)
            carry(o)
            return o
        }

        private fun square(a: LongArray): LongArray = product(a, a)

        private fun inverse(i: LongArray): LongArray {
            var c = i
            for (a in 253 downTo 0) {
                c = square(c)
                if (a != 2 && a != 4) c = product(c, i)
            }
            return c
        }

        private fun pow2523(i: LongArray): LongArray {
            var c = i
            for (a in 250 downTo 0) {
                c = square(c)
                if (a != 1) c = product(c, i)
            }
            return c
        }

        fun add(p: Array<LongArray>, q: Array<LongArray>) {
            val a = product(difference(p[1], p[0]), difference(q[1], q[0]))
            val b = product(sum(p[0], p[1]), sum(q[0], q[1]))
            val c = product(product(p[3], q[3]), d2)
            var dd = product(p[2], q[2])
            dd = sum(dd, dd)
            val e = difference(b, a)
            val f = difference(dd, c)
            val g = sum(dd, c)
            val h = sum(b, a)
            p[0] = product(e, f)
            p[1] = product(h, g)
            p[2] = product(g, f)
            p[3] = product(e, h)
        }

        private fun swap(p: Array<LongArray>, q: Array<LongArray>, bit: Long) {
            for (i in 0 until 4) {
                select(p[i], q[i], bit)
            }
        }

        fun pack(p: Array<LongArray>): ByteArray {
            val zi = inverse(p[2])
            val tx = product(p[0], zi)
            val ty = product(p[1], zi)
            val r = packed(ty)
            r[31] = ((r[31].toInt() and 0xFF) xor (parity(tx) shl 7)).toByte()
            return r
        }

        /** [s] (32 bytes, little-endian) times [q]. */
        fun scalarMult(q: Array<LongArray>, s: ByteArray): Array<LongArray> {
            val p = arrayOf(zero.copyOf(), one.copyOf(), one.copyOf(), zero.copyOf())
            for (i in 255 downTo 0) {
                val bit = (((s[i / 8].toInt() and 0xFF) ushr (i and 7)) and 1).toLong()
                swap(p, q, bit)
                add(q, p)
                add(p, p.copyOf())
                swap(p, q, bit)
            }
            return p
        }

        fun scalarBase(s: ByteArray): Array<LongArray> {
            val q = arrayOf(baseX.copyOf(), baseY.copyOf(), one.copyOf(), product(baseX, baseY))
            return scalarMult(q, s)
        }

        /** A 64-byte little-endian number modulo L (TweetNaCl's `reduce`). */
        fun reduced(r: ByteArray): ByteArray {
            val x = LongArray(64) { r[it].toLong() and 0xFFL }
            val l = LongArray(32) { order[it].toLong() and 0xFFL }
            for (i in 63 downTo 32) {
                var c = 0L
                var j = i - 32
                while (j < i - 12) {
                    x[j] += c - 16L * x[i] * l[j - (i - 32)]
                    c = (x[j] + 128L) shr 8
                    x[j] -= c shl 8
                    j += 1
                }
                x[j] += c
                x[i] = 0L
            }
            var c = 0L
            for (j in 0 until 32) {
                x[j] += c - (x[31] shr 4) * l[j]
                c = x[j] shr 8
                x[j] = x[j] and 255L
            }
            for (j in 0 until 32) {
                x[j] -= c * l[j]
            }
            val out = ByteArray(32)
            for (i in 0 until 32) {
                x[i + 1] += x[i] shr 8
                out[i] = (x[i] and 255L).toByte()
            }
            return out
        }

        /**
         * The point -A for the encoded public key A, or `null` when it is not a canonical
         * encoding of a curve point (RFC 8032 §5.1.3).
         */
        fun unpackNegated(key: ByteArray): Array<LongArray>? {
            val masked = key.copyOf()
            masked[31] = (masked[31].toInt() and 0x7f).toByte()
            val y = unpacked(key)
            if (!packed(y).contentEquals(masked)) return null
            val z = one.copyOf()
            var num = square(y)
            var den = product(num, d)
            num = difference(num, z)
            den = sum(z, den)
            val den2 = square(den)
            val den4 = square(den2)
            val den6 = product(den4, den2)
            var t = product(product(den6, num), den)
            t = pow2523(t)
            t = product(product(product(t, num), den), den)
            var x = product(t, den)
            var check = product(square(x), den)
            if (!packed(check).contentEquals(packed(num))) {
                x = product(x, sqrtMinusOne)
            }
            check = product(square(x), den)
            if (!packed(check).contentEquals(packed(num))) return null
            val sign = (key[31].toInt() and 0xFF) ushr 7
            if (packed(x).contentEquals(packed(zero)) && sign == 1) return null
            if (parity(x) == sign) {
                x = difference(zero, x)
            }
            return arrayOf(x, y, z, product(x, y))
        }
    }

    // endregion
}
