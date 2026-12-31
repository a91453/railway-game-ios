package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.Signature
import java.security.interfaces.EdECPublicKey

/**
 * Decision 2089: Android tests for `TWX1` container parsing, pure-Kotlin SHA-256 / SHA-512 /
 * Ed25519 verification, L1–L5 round-trips, hostile-buffer refusals, binary search boundaries,
 * and direct anti-drift verification against iOS's `TaiwanOverlayReader.swift`,
 * `TaiwanOverlayCrypto.swift`, `Map3DPalette.swift`, `Map3DFootprints.swift`, and Swift tests.
 *
 * Every coordinate, box, name, polyline and signature key below is synthetic or a public RFC 8032
 * test vector.
 */
class TaiwanOverlayReaderTest {
    // region Helpers & synthetic fixtures (matching iOS TaiwanOverlay*Tests.swift)

    private fun hex(text: String): ByteArray {
        require(text.length % 2 == 0) { "Odd hex length: ${text.length}" }
        return ByteArray(text.length / 2) { index ->
            text.substring(index * 2, index * 2 + 2).toInt(16).toByte()
        }
    }

    private fun hexText(bytes: ByteArray): String {
        val digits = "0123456789abcdef"
        val sb = StringBuilder(bytes.size * 2)
        for (byte in bytes) {
            val v = byte.toInt() and 0xFF
            sb.append(digits[v ushr 4])
            sb.append(digits[v and 0x0F])
        }
        return sb.toString()
    }

    private fun assertRefused(bytes: ByteArray, expected: TaiwanOverlayError) {
        try {
            TaiwanOverlayReader.readUnsigned(bytes)
            fail("Expected $expected but read succeeded")
        } catch (actual: TaiwanOverlayError) {
            assertEquals(expected, actual)
        }
    }

    private fun assertThrowsOverlayError(expected: TaiwanOverlayError, block: () -> Unit) {
        try {
            block()
            fail("Expected $expected but block succeeded")
        } catch (actual: TaiwanOverlayError) {
            assertEquals(expected, actual)
        }
    }

    private val concreteColor = TaiwanOverlaySpec.packRgb(0xCFCBC2u)
    private val roofColor = TaiwanOverlaySpec.packRgb(0xC4C8D6u)
    private val paneSkyColor = TaiwanOverlaySpec.packRgb(0x7A93A6u)

    /** 20 x 20 x 30 m synthetic box in cm: walls palette 0, roof palette 1. */
    private val boxMeshBytes: ByteArray by lazy {
        val corners = listOf(
            (-1000).toShort() to (-1000).toShort(),
            1000.toShort() to (-1000).toShort(),
            1000.toShort() to 1000.toShort(),
            (-1000).toShort() to 1000.toShort(),
        )
        val vertices = corners.map { (x, y) -> TaiwanOverlayWriter.MeshVertex(x, y, 0u) } +
            corners.map { (x, y) -> TaiwanOverlayWriter.MeshVertex(x, y, 3000u) }
        val triangles = buildList {
            for (side in 0 until 4) {
                val a = side.toUShort()
                val b = ((side + 1) % 4).toUShort()
                add(TaiwanOverlayWriter.MeshTriangle(a, b, (b + 4u).toUShort(), 0u))
                add(TaiwanOverlayWriter.MeshTriangle(a, (b + 4u).toUShort(), (a + 4u).toUShort(), 0u))
            }
            add(TaiwanOverlayWriter.MeshTriangle(4u, 5u, 6u, 1u))
            add(TaiwanOverlayWriter.MeshTriangle(4u, 6u, 7u, 1u))
        }
        TaiwanOverlayWriter.mesh(vertices = vertices, triangles = triangles)
    }

    /** 4-sided pyramid on the same plan (far version). */
    private val pyramidMeshBytes: ByteArray by lazy {
        TaiwanOverlayWriter.mesh(
            vertices = listOf(
                TaiwanOverlayWriter.MeshVertex(-1000, -1000, 0u),
                TaiwanOverlayWriter.MeshVertex(1000, -1000, 0u),
                TaiwanOverlayWriter.MeshVertex(1000, 1000, 0u),
                TaiwanOverlayWriter.MeshVertex(-1000, 1000, 0u),
                TaiwanOverlayWriter.MeshVertex(0, 0, 3000u),
            ),
            triangles = listOf(
                TaiwanOverlayWriter.MeshTriangle(0u, 1u, 4u, 0u),
                TaiwanOverlayWriter.MeshTriangle(1u, 2u, 4u, 0u),
                TaiwanOverlayWriter.MeshTriangle(2u, 3u, 4u, 1u),
                TaiwanOverlayWriter.MeshTriangle(3u, 0u, 4u, 1u),
            ),
        )
    }

    private val samplePalette = listOf(concreteColor, roofColor)

    private fun boxMesh(
        id: UInt,
        station: UInt? = null,
        far: ByteArray? = pyramidMeshBytes,
        latitudeE6: Int = 25_000_000,
        longitudeE6: Int = 121_500_000,
    ): TaiwanOverlayMesh = TaiwanOverlayMesh(
        recordID = id,
        latitudeE6 = latitudeE6,
        longitudeE6 = longitudeE6,
        stationKey = station,
        palette = samplePalette,
        near = boxMeshBytes,
        far = far,
    )

    private val heightEntries: List<TaiwanOverlayWriter.HeightEntry> = listOf(
        TaiwanOverlayWriter.HeightEntry(TaiwanOverlayHeights.key(54_000u, 28_000u, 1u), 12u),
        TaiwanOverlayWriter.HeightEntry(TaiwanOverlayHeights.key(54_000u, 28_000u, 2u), 25u),
        TaiwanOverlayWriter.HeightEntry(TaiwanOverlayHeights.key(54_000u, 28_001u, 0u), 7u),
    )

    private val heightsFile: ByteArray by lazy {
        TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.HEIGHTS,
            chunks = listOf(TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.heightsChunk(heightEntries))),
        )
    }

    private data class RfcVector(val key: String, val message: String, val signature: String)

    // RFC 8032 §7.1 TESTS 1–3 (public test vectors matching iOS TaiwanOverlayContainerTests).
    private val rfcVectors = listOf(
        RfcVector(
            key = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
            message = "",
            signature = "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155" +
                "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
        ),
        RfcVector(
            key = "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",
            message = "72",
            signature = "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da" +
                "085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00",
        ),
        RfcVector(
            key = "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025",
            message = "af82",
            signature = "6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac" +
                "18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a",
        ),
    )

    // Pinned RFC 8032 TEST 1 signature over `heightsFile` (identical to iOS TaiwanOverlayContainerTests).
    private val heightsFileSignature: ByteArray by lazy {
        hex(
            "ad559301e887dd87b76d3c5bfa10a0b68a3c7a64155b706f8962514c6ec0d4be" +
                "06cf39fd7485c84ccc82c0f139915248f173f83d98653cd8243c4cc7b543b80d",
        )
    }

    private val syntheticRoadSegments: List<TaiwanOverlayRoadSegment> = listOf(
        TaiwanOverlayRoadSegment(
            recordID = 4001u,
            lodTier = TaiwanOverlayRoadLODTier.ISLAND,
            roadClass = TaiwanOverlayRoadClass.FREEWAY,
            isElevated = true,
            points = listOf(
                TaiwanOverlayRoadPoint(24_998_000, 121_497_000),
                TaiwanOverlayRoadPoint(25_002_000, 121_503_000),
            ),
        ),
        TaiwanOverlayRoadSegment(
            recordID = 4002u,
            lodTier = TaiwanOverlayRoadLODTier.ISLAND,
            roadClass = TaiwanOverlayRoadClass.EXPRESSWAY,
            isElevated = false,
            points = listOf(
                TaiwanOverlayRoadPoint(24_999_000, 121_498_000),
                TaiwanOverlayRoadPoint(25_000_000, 121_500_000),
                TaiwanOverlayRoadPoint(25_001_500, 121_502_500),
            ),
        ),
        TaiwanOverlayRoadSegment(
            recordID = 3001u,
            lodTier = TaiwanOverlayRoadLODTier.REGIONAL,
            roadClass = TaiwanOverlayRoadClass.PROVINCIAL_HIGHWAY,
            isElevated = false,
            points = listOf(
                TaiwanOverlayRoadPoint(24_997_500, 121_500_000),
                TaiwanOverlayRoadPoint(25_000_000, 121_500_500),
                TaiwanOverlayRoadPoint(25_002_500, 121_502_000),
            ),
        ),
        TaiwanOverlayRoadSegment(
            recordID = 2001u,
            lodTier = TaiwanOverlayRoadLODTier.URBAN,
            roadClass = TaiwanOverlayRoadClass.URBAN_MAJOR,
            isElevated = false,
            points = listOf(
                TaiwanOverlayRoadPoint(24_999_200, 121_498_500),
                TaiwanOverlayRoadPoint(24_999_200, 121_501_500),
            ),
        ),
        TaiwanOverlayRoadSegment(
            recordID = 1001u,
            lodTier = TaiwanOverlayRoadLODTier.DETAIL,
            roadClass = TaiwanOverlayRoadClass.LOCAL_STREET,
            isElevated = false,
            points = listOf(
                TaiwanOverlayRoadPoint(25_000_400, 121_499_200),
                TaiwanOverlayRoadPoint(25_000_800, 121_500_800),
            ),
        ),
        TaiwanOverlayRoadSegment(
            recordID = 4999u,
            lodTier = TaiwanOverlayRoadLODTier.ISLAND,
            roadClass = TaiwanOverlayRoadClass.FREEWAY,
            isElevated = false,
            points = listOf(
                TaiwanOverlayRoadPoint(22_600_000, 120_300_000),
                TaiwanOverlayRoadPoint(22_620_000, 120_320_000),
            ),
        ),
    )

    private val roadLODFile: ByteArray by lazy {
        val chunks = listOf(
            TaiwanOverlayWriter.Chunk(
                TaiwanOverlaySpec.roadLODChunkID(TaiwanOverlayRoadLODTier.DETAIL, 100u, 200u),
                TaiwanOverlayWriter.roadLODChunk(syntheticRoadSegments.filter { it.lodTier == TaiwanOverlayRoadLODTier.DETAIL }),
            ),
            TaiwanOverlayWriter.Chunk(
                TaiwanOverlaySpec.roadLODChunkID(TaiwanOverlayRoadLODTier.URBAN, 100u, 200u),
                TaiwanOverlayWriter.roadLODChunk(syntheticRoadSegments.filter { it.lodTier == TaiwanOverlayRoadLODTier.URBAN }),
            ),
            TaiwanOverlayWriter.Chunk(
                TaiwanOverlaySpec.roadLODChunkID(TaiwanOverlayRoadLODTier.REGIONAL, 100u, 200u),
                TaiwanOverlayWriter.roadLODChunk(syntheticRoadSegments.filter { it.lodTier == TaiwanOverlayRoadLODTier.REGIONAL }),
            ),
            TaiwanOverlayWriter.Chunk(
                TaiwanOverlaySpec.roadLODChunkID(TaiwanOverlayRoadLODTier.ISLAND, 100u, 200u),
                TaiwanOverlayWriter.roadLODChunk(syntheticRoadSegments.filter { it.lodTier == TaiwanOverlayRoadLODTier.ISLAND }),
            ),
        )
        TaiwanOverlayWriter.container(layer = TaiwanOverlayLayer.ROAD_LOD, chunks = chunks)
    }

    // Pinned RFC 8032 TEST 1 signature over `roadLODFile` (identical to iOS TaiwanOverlayRoadLODTests).
    private val roadLODSignature: ByteArray by lazy {
        hex(
            "5a53162a7b0d18587bcc5de77c2d493847577f4514583d070b0091ded3bc980e" +
                "212877b6e82552a374441101f2997a21a749769e8efc933cff1814226bd88b0a",
        )
    }

    // endregion

    // region 1. SHA-256 & SHA-512

    @Test
    fun sha256AndSha512KnownAnswers() {
        assertEquals(
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            hexText(TaiwanOverlayCrypto.sha256("abc".encodeToByteArray())),
        )
        assertEquals(
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            hexText(TaiwanOverlayCrypto.sha256(ByteArray(0))),
        )
        assertEquals(
            "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a" +
                "2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f",
            hexText(TaiwanOverlayCrypto.sha512("abc".encodeToByteArray())),
        )
        assertEquals(
            "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce" +
                "47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e",
            hexText(TaiwanOverlayCrypto.sha512(ByteArray(0))),
        )
    }

    @Test
    fun sha256AndSha512MatchJvmMessageDigestAcrossBlockBoundaries() {
        val jdkSha256 = MessageDigest.getInstance("SHA-256")
        val jdkSha512 = MessageDigest.getInstance("SHA-512")
        val lengths = listOf(0, 1, 55, 56, 63, 64, 65, 111, 112, 113, 127, 128, 129, 255, 256, 1000)
        for (length in lengths) {
            val message = ByteArray(length) { index -> ((index * 31 + 7) and 0xFF).toByte() }
            assertArrayEquals("sha256 $length", jdkSha256.digest(message), TaiwanOverlayCrypto.sha256(message))
            assertArrayEquals("sha512 $length", jdkSha512.digest(message), TaiwanOverlayCrypto.sha512(message))
            // Also verify offset/length slice matches whole-array digest.
            val padded = byteArrayOf(0xAA.toByte(), 0x55) + message + byteArrayOf(0x11, 0x22, 0x33)
            assertArrayEquals("sha256 slice $length", jdkSha256.digest(message), TaiwanOverlayCrypto.sha256(padded, 2, length))
        }
    }

    // endregion

    // region 2. Ed25519 (RFC 8032 & JDK cross-check)

    @Test
    fun rfc8032VectorsVerify() {
        for (vector in rfcVectors) {
            assertTrue(
                vector.key,
                TaiwanOverlayCrypto.ed25519Verify(
                    signature = hex(vector.signature),
                    message = hex(vector.message),
                    publicKey = hex(vector.key),
                ),
            )
        }
        // RFC 8032 §7.1 TEST SHA(abc) (1024-byte multi-block message).
        val rfcTest4Key = hex("ec172b93ad5e563bf4932c70e1245034c35467ef2efd4d64ebf819683467e2bf")
        val rfcTest4Msg = hex(
            "616263", // TEST SHA(abc): verify RFC 8032 TEST 5 (2-byte 0x61.. -> use exact RFC 8032 §7.1 TEST SHA(abc))
        )
        // RFC 8032 §7.1 TEST SHA(abc): message is SHA-512("abc") (64 bytes, crosses 128 B block with R+A).
        val shaAbc = TaiwanOverlayCrypto.sha512(rfcTest4Msg)
        val rfcTestShaAbcSig = hex(
            "dc2a4459e7369633a52b1bf277839a00201009a3efbf3ecb69bea2186c26b589" +
                "09351fc9ac90b3ecfdfbc7c66431e0303dca179c138ac17ad9bef1177331a704",
        )
        assertTrue(
            "RFC 8032 §7.1 TEST SHA(abc)",
            TaiwanOverlayCrypto.ed25519Verify(signature = rfcTestShaAbcSig, message = shaAbc, publicKey = rfcTest4Key),
        )
    }

    @Test
    fun oneFlippedBitOrAnotherKeyFails() {
        val vector = rfcVectors[2]
        val key = hex(vector.key)
        val message = hex(vector.message)
        val signature = hex(vector.signature)
        for (bit in listOf(0, 7, 255, 256, 300, 511)) {
            val bad = signature.copyOf()
            bad[bit / 8] = (bad[bit / 8].toInt() xor (1 shl (bit % 8))).toByte()
            assertFalse("signature bit $bit", TaiwanOverlayCrypto.ed25519Verify(bad, message, key))
        }
        val badMessage = message.copyOf()
        badMessage[0] = (badMessage[0].toInt() xor 1).toByte()
        assertFalse(TaiwanOverlayCrypto.ed25519Verify(signature, badMessage, key))
        assertFalse(TaiwanOverlayCrypto.ed25519Verify(signature, message, hex(rfcVectors[0].key)))
        val badKey = key.copyOf()
        badKey[5] = (badKey[5].toInt() xor 0x10).toByte()
        assertFalse(TaiwanOverlayCrypto.ed25519Verify(signature, message, badKey))
        assertFalse(TaiwanOverlayCrypto.ed25519Verify(signature.copyOf(63), message, key))
        assertFalse(TaiwanOverlayCrypto.ed25519Verify(signature + byteArrayOf(0), message, key))
        assertFalse(TaiwanOverlayCrypto.ed25519Verify(signature, message, key.copyOf(31)))
        assertFalse(TaiwanOverlayCrypto.ed25519Verify(signature, message, key + byteArrayOf(0)))
    }

    @Test
    fun malleableSignatureAndNonCanonicalKeysFail() {
        // RFC 8032 §5.1.7: S + L is the same point but must be refused.
        val vector = rfcVectors[0]
        val signature = hex(vector.signature)
        val order = TaiwanOverlayCrypto.order
        var carry = 0
        for (i in 0 until 32) {
            val sum = (signature[32 + i].toInt() and 0xFF) + (order[i].toInt() and 0xFF) + carry
            signature[32 + i] = (sum and 0xFF).toByte()
            carry = sum ushr 8
        }
        assertFalse("S + L rejected", TaiwanOverlayCrypto.ed25519Verify(signature, ByteArray(0), hex(vector.key)))

        // S == L must be refused.
        val equalToOrder = hex(vector.signature)
        order.copyInto(equalToOrder, 32)
        assertFalse("S == L rejected", TaiwanOverlayCrypto.ed25519Verify(equalToOrder, ByteArray(0), hex(vector.key)))

        // Non-canonical public key y == p (2^255 - 19 = 0xED, 0xFF x 30, 0x7F).
        val keyAtP = ByteArray(32) { 0xFF.toByte() }.apply {
            this[0] = 0xED.toByte()
            this[31] = 0x7F.toByte()
        }
        assertFalse("y == p rejected", TaiwanOverlayCrypto.ed25519Verify(hex(vector.signature), ByteArray(0), keyAtP))

        // Non-canonical public key y == 2^255 - 1.
        val keyAllOnes = ByteArray(32) { 0xFF.toByte() }.apply { this[31] = 0x7F.toByte() }
        assertFalse("y == 2^255 - 1 rejected", TaiwanOverlayCrypto.ed25519Verify(hex(vector.signature), ByteArray(0), keyAllOnes))

        // x == 0 (y == 1) with sign bit 1 must be rejected (RFC 8032 §5.1.3).
        val zeroXSignOne = ByteArray(32).apply {
            this[0] = 1
            this[31] = 0x80.toByte()
        }
        assertFalse("x == 0, sign == 1 rejected", TaiwanOverlayCrypto.ed25519Verify(hex(vector.signature), ByteArray(0), zeroXSignOne))
    }

    @Test
    fun jdkEd25519AgreesAcrossMessageLengthsAndSignedPack() {
        val generator = KeyPairGenerator.getInstance("Ed25519")
        val pair = generator.generateKeyPair()
        val publicKey = rawEd25519PublicKey(pair.public as EdECPublicKey)
        assertEquals(32, publicKey.size)
        val signer = Signature.getInstance("Ed25519")

        for (length in listOf(0, 1, 55, 56, 63, 64, 111, 112, 127, 128, 129, 1000)) {
            val message = ByteArray(length) { index -> ((index * 31 + 7) and 0xFF).toByte() }
            signer.initSign(pair.private)
            signer.update(message)
            val sig = signer.sign()
            assertEquals(64, sig.size)
            assertTrue("length $length", TaiwanOverlayCrypto.ed25519Verify(sig, message, publicKey))
            val bad = sig.copyOf()
            bad[length % 64] = (bad[length % 64].toInt() xor 0x01).toByte()
            assertFalse("flipped length $length", TaiwanOverlayCrypto.ed25519Verify(bad, message, publicKey))
        }

        val city = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.CITY_LANDMARKS,
            chunks = listOf(TaiwanOverlayWriter.Chunk(7u, TaiwanOverlayWriter.meshChunk(listOf(boxMesh(1u))))),
        )
        signer.initSign(pair.private)
        signer.update(city)
        val packSig = signer.sign()
        val pack = TaiwanOverlayReader.read(city, signature = packSig, trustedKeys = listOf(publicKey))
        assertEquals(TaiwanOverlayLayer.CITY_LANDMARKS, pack.layer)
    }

    /** Encodes a JDK [EdECPublicKey] to the standard 32-byte RFC 8032 little-endian representation. */
    private fun rawEd25519PublicKey(key: EdECPublicKey): ByteArray {
        val bigEndian = key.point.y.toByteArray()
        val raw = ByteArray(32)
        for (i in 0 until bigEndian.size) {
            val littleIndex = bigEndian.size - 1 - i
            if (littleIndex < 32) {
                raw[littleIndex] = bigEndian[i]
            }
        }
        if (key.point.isXOdd) {
            raw[31] = (raw[31].toInt() or 0x80).toByte()
        }
        return raw
    }

    // endregion

    // region 3. Signed reading & cross-platform byte-for-byte parity with iOS pinned signatures

    @Test
    fun signedReadNeedsATrustedKeyAndMatchesIosPinnedSignatures() {
        val rfcKey = hex(rfcVectors[0].key)
        val pack = TaiwanOverlayReader.read(
            bytes = heightsFile,
            signature = heightsFileSignature,
            trustedKeys = listOf(hex(rfcVectors[1].key), rfcKey),
            expecting = TaiwanOverlayLayer.HEIGHTS,
        )
        assertEquals(TaiwanOverlayLayer.HEIGHTS, pack.layer)

        // Pinned L5 roadLOD signature from iOS verifies byte-for-byte on Kotlin-built roadLODFile.
        val roadPack = TaiwanOverlayReader.read(
            bytes = roadLODFile,
            signature = roadLODSignature,
            trustedKeys = listOf(hex(rfcVectors[1].key), rfcKey),
            expecting = TaiwanOverlayLayer.ROAD_LOD,
        )
        assertEquals(TaiwanOverlayLayer.ROAD_LOD, roadPack.layer)
        assertEquals(
            syntheticRoadSegments.sortedBy { it.lodTier.rawValue },
            (roadPack as TaiwanOverlayPack.RoadLOD).segments,
        )

        // No key shipped yet: nothing loads.
        assertTrue(TaiwanOverlayReader.trustedKeys.isEmpty())
        assertThrowsOverlayError(TaiwanOverlayError.BadSignature) {
            TaiwanOverlayReader.read(heightsFile, heightsFileSignature)
        }
        assertThrowsOverlayError(TaiwanOverlayError.BadSignature) {
            TaiwanOverlayReader.read(heightsFile, heightsFileSignature, trustedKeys = listOf(hex(rfcVectors[2].key)))
        }
        val tampered = heightsFile.copyOf()
        tampered[tampered.size - 40] = (tampered[tampered.size - 40].toInt() xor 0x01).toByte()
        assertThrowsOverlayError(TaiwanOverlayError.BadSignature) {
            TaiwanOverlayReader.read(tampered, heightsFileSignature, trustedKeys = listOf(rfcKey))
        }
        // Oversized buffer is refused with TooLarge before Ed25519 runs.
        assertThrowsOverlayError(TaiwanOverlayError.TooLarge(TaiwanOverlaySpec.MAXIMUM_BYTES + 1)) {
            TaiwanOverlayReader.read(ByteArray(TaiwanOverlaySpec.MAXIMUM_BYTES + 1), heightsFileSignature, trustedKeys = listOf(rfcKey))
        }
    }

    @Test
    fun kotlinWriterMatchesIosPinnedFourLayerManifestHashAndSignatureByteForByte() {
        // Reproduces TaiwanOverlayPackLoaderTests's exact 4-layer pack.json and checks its SHA-256
        // against iOS's pinned `goodManifestHash` and Ed25519 `goodSignature`. A single byte
        // difference in any L1–L4 container, palette colour, FNV-1a stationKey, mesh encoding,
        // UTF-8 encoding, or SHA-256 would break this hash.
        val studioStation = TaiwanOverlaySpec.stationKey("station-tra_sched-7d7ee06e") // yuli
        val freshStation = TaiwanOverlaySpec.stationKey("station-test-0001")
        val railMeshes = listOf(
            boxMesh(10u, far = null),
            boxMesh(11u, station = studioStation, far = null),
            boxMesh(12u, station = freshStation),
        )
        val cityMeshes = listOf(
            boxMesh(4u),
            boxMesh(5u).copy(palette = listOf(paneSkyColor, roofColor), glass = setOf(0)),
        )
        val places = listOf(
            TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.SIGHT, 25_000_000, 121_500_000, "合成景點甲"),
            TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.TEMPLE, 25_001_000, 121_500_000, "Test Temple B"),
            TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.SCHOOL, 25_010_000, 121_510_000, "測試學校"),
        )
        val files = sortedMapOf(
            "heights.twx" to heightsFile,
            "meshes-city.twx" to TaiwanOverlayWriter.container(
                TaiwanOverlayLayer.CITY_LANDMARKS,
                listOf(TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.meshChunk(cityMeshes))),
            ),
            "meshes-rail-corridor.twx" to TaiwanOverlayWriter.container(
                TaiwanOverlayLayer.RAIL_CORRIDOR,
                listOf(TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.meshChunk(railMeshes))),
            ),
            "names.twx" to TaiwanOverlayWriter.container(
                TaiwanOverlayLayer.PLACE_NAMES,
                listOf(TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.placesChunk(places))),
            ),
        )
        val records = sortedMapOf(
            "heights.twx" to 3,
            "meshes-city.twx" to 2,
            "meshes-rail-corridor.twx" to 3,
            "names.twx" to 3,
        )
        fun <V> jsonObject(map: Map<String, V>, format: (V) -> String): String =
            map.keys.sorted().joinToString(",", "{", "}") { k -> "\"$k\":${format(map.getValue(k))}" }

        val manifestText = "{\"built\":\"2026-12-15\",\"bytes\":" +
            jsonObject(files) { it.size.toString() } +
            ",\"formatVersion\":1,\"id\":\"taiwan-plus\",\"records\":" +
            jsonObject(records) { it.toString() } +
            ",\"sha256\":" +
            jsonObject(files) { "\"${hexText(TaiwanOverlayCrypto.sha256(it))}\"" } +
            "}"
        val manifestBytes = manifestText.encodeToByteArray()

        assertEquals(
            "c23a3321f72f4f3c0c4187d6610db2d1b815d167346251f2deb7411fd332b360",
            hexText(TaiwanOverlayCrypto.sha256(manifestBytes)),
        )
        val pinnedGoodSig = hex(
            "2458db7de54e11042c647b6e4894b8962f0637683b114ddd58f82a166ab685de" +
                "2ac7aaf6753fcf9bc6161556453a8dee24db6dfe7387ae419b89ee8513d08704",
        )
        assertTrue(TaiwanOverlayCrypto.ed25519Verify(pinnedGoodSig, manifestBytes, hex(rfcVectors[0].key)))
    }

    @Test
    fun kotlinWriterMatchesIosPinnedFiveLayerAndLegacyRoadLODManifestSignatures() {
        val oneHeightFile = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.HEIGHTS,
            chunks = listOf(
                TaiwanOverlayWriter.Chunk(
                    1u,
                    TaiwanOverlayWriter.heightsChunk(
                        listOf(TaiwanOverlayWriter.HeightEntry(TaiwanOverlayHeights.key(54_000u, 28_000u, 1u), 10u)),
                    ),
                ),
            ),
        )
        fun <V> jsonObject(map: Map<String, V>, format: (V) -> String): String =
            map.keys.sorted().joinToString(",", "{", "}") { k -> "\"$k\":${format(map.getValue(k))}" }

        fun manifest(files: Map<String, ByteArray>, records: Map<String, Int>, roadLOD: String?): ByteArray {
            val parts = mutableListOf(
                "\"built\":\"2026-12-22\"",
                "\"bytes\":" + jsonObject(files) { it.size.toString() },
                "\"formatVersion\":1",
                "\"id\":\"taiwan-plus\"",
                "\"records\":" + jsonObject(records) { it.toString() },
            )
            if (roadLOD != null) parts.add("\"roadLOD\":\"$roadLOD\"")
            parts.add("\"sha256\":" + jsonObject(files) { "\"${hexText(TaiwanOverlayCrypto.sha256(it))}\"" })
            return parts.joinToString(",", "{", "}").encodeToByteArray()
        }

        val testKey = hex(rfcVectors[0].key)
        val fiveLayerManifest = manifest(
            files = mapOf("heights.twx" to oneHeightFile, "roads-lod.twx" to roadLODFile),
            records = mapOf("heights.twx" to 1, "roads-lod.twx" to syntheticRoadSegments.size),
            roadLOD = "roads-lod.twx",
        )
        val pinnedFiveLayerSig = hex(
            "61b94ef8237da417d68a98db4e1af3c4a49453ee5cf8f8fd4151d1f8f9832f40" +
                "3a044b21395dd48175892e7c0b2afa75f41806176b2af170554e11be12c26608",
        )
        assertTrue(TaiwanOverlayCrypto.ed25519Verify(pinnedFiveLayerSig, fiveLayerManifest, testKey))

        val legacyManifest = manifest(
            files = mapOf("heights.twx" to oneHeightFile),
            records = mapOf("heights.twx" to 1),
            roadLOD = null,
        )
        val pinnedLegacySig = hex(
            "edc97036a6f13a1a18e9aaf4b50e830738d46dfc2ddb29eb7487c862642bbc1a" +
                "8317bf8deb5f10aa24a4a281c7c288425546007da3096f97f67927b650dc5a00",
        )
        assertTrue(TaiwanOverlayCrypto.ed25519Verify(pinnedLegacySig, legacyManifest, testKey))
    }

    // endregion

    // region 4. L1 heights round-trip, binary search boundaries, & override rules

    @Test
    fun heightsRoundTripAndOfficialHeightsAreKept() {
        val pack = TaiwanOverlayReader.readUnsigned(heightsFile, expecting = TaiwanOverlayLayer.HEIGHTS)
        assertTrue(pack is TaiwanOverlayPack.Heights)
        val heights = (pack as TaiwanOverlayPack.Heights).heights
        assertEquals(heightEntries.map { it.key }, heights.keys)
        assertEquals(heightEntries.map { it.storeys.toInt() }, heights.storeys)
        assertEquals(3, heights.size)
        assertFalse(heights.isEmpty())

        val key = heightEntries[1].key
        assertEquals(25, heights.storeysForKey(key))
        assertNull(heights.storeysForKey(key + 1_000uL))

        // Only a guess or an OSM tag gives way; official / measured heights stay untouched.
        assertTrue(TaiwanOverlayHeights.overrides(TaiwanOverlayStoreysFrom.GUESS))
        assertTrue(TaiwanOverlayHeights.overrides(TaiwanOverlayStoreysFrom.TAGS))
        assertEquals(25, heights.storeysForKey(key, current = 3, from = TaiwanOverlayStoreysFrom.GUESS))
        assertEquals(25, heights.storeysForKey(key, current = 3, from = TaiwanOverlayStoreysFrom.TAGS))
        val officialSources = listOf(
            TaiwanOverlayStoreysFrom.PERMITS,
            TaiwanOverlayStoreysFrom.CITY_MAP,
            TaiwanOverlayStoreysFrom.NLSC,
            TaiwanOverlayStoreysFrom.LANDSD,
            TaiwanOverlayStoreysFrom.MML,
        )
        for (official in officialSources) {
            assertFalse("$official", TaiwanOverlayHeights.overrides(official))
            assertEquals("$official", 3, heights.storeysForKey(key, current = 3, from = official))
        }
        assertEquals(3, heights.storeysForKey(key + 1_000uL, current = 3, from = TaiwanOverlayStoreysFrom.GUESS))
    }

    @Test
    fun heightsBinarySearchHandlesBoundariesAndHighBitUnsignedKeys() {
        // Empty
        val emptyPack = TaiwanOverlayReader.readUnsigned(
            TaiwanOverlayWriter.container(TaiwanOverlayLayer.HEIGHTS, emptyList()),
            expecting = TaiwanOverlayLayer.HEIGHTS,
        ) as TaiwanOverlayPack.Heights
        assertTrue(emptyPack.heights.isEmpty())
        assertNull(emptyPack.heights.storeysForKey(0uL))
        assertNull(emptyPack.heights.storeysForKey(ULong.MAX_VALUE))

        // Single element
        val singleKey = TaiwanOverlayHeights.key(65_535u, 65_535u, UInt.MAX_VALUE)
        assertEquals(ULong.MAX_VALUE, singleKey)
        val single = TaiwanOverlayHeights(listOf(singleKey), listOf(200))
        assertEquals(200, single.storeysForKey(singleKey))
        assertNull(single.storeysForKey(singleKey - 1uL))
        assertNull(single.storeysForKey(0uL))

        // Multi-chunk spanning signed/unsigned 64-bit boundary (tileX = 0, 32767, 32768, 54000, 65535).
        val boundaryEntries = listOf(
            TaiwanOverlayWriter.HeightEntry(TaiwanOverlayHeights.key(0u, 0u, 0u), 1u),
            TaiwanOverlayWriter.HeightEntry(TaiwanOverlayHeights.key(32_767u, 65_535u, UInt.MAX_VALUE), 42u),
            TaiwanOverlayWriter.HeightEntry(TaiwanOverlayHeights.key(32_768u, 0u, 0u), 88u),
            TaiwanOverlayWriter.HeightEntry(TaiwanOverlayHeights.key(54_000u, 28_000u, 10u), 120u),
            TaiwanOverlayWriter.HeightEntry(TaiwanOverlayHeights.key(65_535u, 65_535u, UInt.MAX_VALUE), 200u),
        )
        val multiChunk = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.HEIGHTS,
            chunks = listOf(
                TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.heightsChunk(boundaryEntries.subList(0, 2))),
                TaiwanOverlayWriter.Chunk(2u, TaiwanOverlayWriter.heightsChunk(boundaryEntries.subList(2, 5))),
            ),
        )
        val parsed = (TaiwanOverlayReader.readUnsigned(multiChunk) as TaiwanOverlayPack.Heights).heights
        for (entry in boundaryEntries) {
            assertEquals("key ${entry.key}", entry.storeys.toInt(), parsed.storeysForKey(entry.key))
        }
        assertNull(parsed.storeysForKey(1uL))
        assertNull(parsed.storeysForKey(TaiwanOverlayHeights.key(32_768u, 0u, 1u)))
        assertNull(parsed.storeysForKey(ULong.MAX_VALUE - 1uL))

        // Non-ascending key across chunk boundary must fail.
        val crossChunkBadOrder = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.HEIGHTS,
            chunks = listOf(
                TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.heightsChunk(listOf(boundaryEntries[2]))),
                TaiwanOverlayWriter.Chunk(2u, TaiwanOverlayWriter.heightsChunk(listOf(boundaryEntries[1]))),
            ),
        )
        assertRefused(crossChunkBadOrder, TaiwanOverlayError.BadRecord(1, 0, TaiwanOverlayError.Reason.KeyOrder))

        // Storeys > 200 must fail.
        val over200 = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.HEIGHTS,
            chunks = listOf(
                TaiwanOverlayWriter.Chunk(
                    1u,
                    TaiwanOverlayWriter.heightsChunk(listOf(TaiwanOverlayWriter.HeightEntry(10uL, 201u))),
                ),
            ),
        )
        assertRefused(over200, TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Storeys))
    }

    // endregion

    // region 5. L2 railCorridor, L3 cityLandmarks, & L4 placeNames

    @Test
    fun railCorridorRoundTripAndStudioStationsWin() {
        val studio = TaiwanOverlaySpec.stationKey("station-tra_sched-7d7ee06e") // yuli
        val fresh = TaiwanOverlaySpec.stationKey("station-test-0001")
        val meshes = listOf(
            boxMesh(10u),
            boxMesh(11u, station = studio, far = null),
            boxMesh(12u, station = fresh),
        )
        val file = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.RAIL_CORRIDOR,
            chunks = listOf(
                TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.meshChunk(meshes.subList(0, 2))),
                TaiwanOverlayWriter.Chunk(2u, TaiwanOverlayWriter.meshChunk(listOf(meshes[2]))),
            ),
        )
        val pack = TaiwanOverlayReader.readUnsigned(file, expecting = TaiwanOverlayLayer.RAIL_CORRIDOR)
        assertTrue(pack is TaiwanOverlayPack.RailCorridor)
        val read = (pack as TaiwanOverlayPack.RailCorridor).meshes
        assertEquals(meshes, read)

        val drawn = TaiwanOverlayRailCorridor.drawable(read, studioStations = setOf(studio))
        assertEquals(listOf(10u, 12u), drawn.map { it.recordID })
        assertEquals(listOf(10u), TaiwanOverlayRailCorridor.drawable(read, studioStations = setOf(studio, fresh)).map { it.recordID })

        // Duplicate station in same chunk is refused.
        val twice = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.RAIL_CORRIDOR,
            chunks = listOf(
                TaiwanOverlayWriter.Chunk(
                    1u,
                    TaiwanOverlayWriter.meshChunk(listOf(boxMesh(1u, station = fresh), boxMesh(2u, station = fresh))),
                ),
            ),
        )
        assertRefused(twice, TaiwanOverlayError.BadRecord(0, 1, TaiwanOverlayError.Reason.DuplicateStation))

        // Duplicate station across chunks is also refused.
        val twiceAcrossChunks = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.RAIL_CORRIDOR,
            chunks = listOf(
                TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.meshChunk(listOf(boxMesh(1u, station = fresh)))),
                TaiwanOverlayWriter.Chunk(2u, TaiwanOverlayWriter.meshChunk(listOf(boxMesh(2u, station = fresh)))),
            ),
        )
        assertRefused(twiceAcrossChunks, TaiwanOverlayError.BadRecord(1, 0, TaiwanOverlayError.Reason.DuplicateStation))
    }

    @Test
    fun cityLandmarksRoundTripAndWrongLayerRefused() {
        val glassy = boxMesh(5u).copy(palette = listOf(paneSkyColor, roofColor), glass = setOf(0))
        val file = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.CITY_LANDMARKS,
            chunks = listOf(TaiwanOverlayWriter.Chunk(3u, TaiwanOverlayWriter.meshChunk(listOf(boxMesh(4u), glassy)))),
        )
        val pack = TaiwanOverlayReader.readUnsigned(file, expecting = TaiwanOverlayLayer.CITY_LANDMARKS)
        assertTrue(pack is TaiwanOverlayPack.CityLandmarks)
        assertEquals(listOf(boxMesh(4u), glassy), (pack as TaiwanOverlayPack.CityLandmarks).meshes)

        assertThrowsOverlayError(TaiwanOverlayError.WrongLayer(TaiwanOverlayLayer.CITY_LANDMARKS)) {
            TaiwanOverlayReader.readUnsigned(file, expecting = TaiwanOverlayLayer.RAIL_CORRIDOR)
        }
    }

    @Test
    fun allOverlayLayersAreEnumerated() {
        assertEquals(listOf(1, 2, 3, 4, 5), TaiwanOverlayLayer.entries.map { it.rawValue })
        assertEquals(TaiwanOverlayLayer.ROAD_LOD, TaiwanOverlayLayer.fromRawValue(5))
        assertNull(TaiwanOverlayLayer.fromRawValue(0))
        assertNull(TaiwanOverlayLayer.fromRawValue(6))
    }

    @Test
    fun placeNamesRoundTripAndLookup() {
        val places = listOf(
            TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.SIGHT, 25_000_000, 121_500_000, "合成景點甲"),
            TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.TEMPLE, 25_001_000, 121_500_000, "Test Temple B"),
            TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.SCHOOL, 25_010_000, 121_510_000, "測試學校"),
        )
        val file = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.PLACE_NAMES,
            chunks = listOf(TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.placesChunk(places))),
        )
        val pack = TaiwanOverlayReader.readUnsigned(file, expecting = TaiwanOverlayLayer.PLACE_NAMES)
        assertTrue(pack is TaiwanOverlayPack.PlaceNames)
        val read = (pack as TaiwanOverlayPack.PlaceNames).places
        assertEquals(places, read)
        assertEquals("Test Temple B", TaiwanOverlayPlaces.nearest(read, 25.0009, 121.5, withinMetres = 50.0)?.name)
        assertNull(TaiwanOverlayPlaces.nearest(read, 24.9, 121.5, withinMetres = 500.0))
    }

    // endregion

    // region 6. L5 roadLOD round-trip, chunk IDs, LOD truth table, & refusals

    @Test
    fun roadLODChunkIDRoundTripAndOrdering() {
        val ids = listOf(
            TaiwanOverlaySpec.roadLODChunkID(TaiwanOverlayRoadLODTier.DETAIL, 10u, 20u),
            TaiwanOverlaySpec.roadLODChunkID(TaiwanOverlayRoadLODTier.URBAN, 10u, 20u),
            TaiwanOverlaySpec.roadLODChunkID(TaiwanOverlayRoadLODTier.REGIONAL, 10u, 20u),
            TaiwanOverlaySpec.roadLODChunkID(TaiwanOverlayRoadLODTier.ISLAND, 10u, 20u),
            TaiwanOverlaySpec.roadLODChunkID(TaiwanOverlayRoadLODTier.ISLAND, 10u, 21u),
            TaiwanOverlaySpec.roadLODChunkID(TaiwanOverlayRoadLODTier.ISLAND, 11u, 0u),
        )
        for (i in 0 until ids.size - 1) {
            assertTrue("ids[$i] < ids[${i + 1}]", ids[i] < ids[i + 1])
        }
        val decoded = TaiwanOverlaySpec.decodeRoadLODChunkID(ids[3])
        assertNotNull(decoded)
        assertEquals(TaiwanOverlayRoadLODTier.ISLAND, decoded?.tier)
        assertEquals(10u.toUShort(), decoded?.row)
        assertEquals(20u.toUShort(), decoded?.column)
        assertNull(TaiwanOverlaySpec.decodeRoadLODChunkID(0u))
        assertNull(TaiwanOverlaySpec.decodeRoadLODChunkID(5u shl 28))
    }

    @Test
    fun roadLODRoundTripAllTiersAndAllRoadClasses() {
        val allClasses = TaiwanOverlayRoadClass.entries.mapIndexed { index, roadClass ->
            val tier = TaiwanOverlayRoadLODTier.entries[index % TaiwanOverlayRoadLODTier.entries.size]
            val baseLat = 24_500_000 + index * 10_000
            val baseLon = 121_000_000 + index * 10_000
            TaiwanOverlayRoadSegment(
                recordID = (index + 1).toUInt(),
                lodTier = tier,
                roadClass = roadClass,
                isElevated = index % 2 == 0,
                points = listOf(
                    TaiwanOverlayRoadPoint(baseLat, baseLon),
                    TaiwanOverlayRoadPoint(baseLat + 500, baseLon + 500),
                    TaiwanOverlayRoadPoint(baseLat + 1_000, baseLon + 1_200),
                ),
            )
        }
        val file = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.ROAD_LOD,
            chunks = listOf(
                TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.roadLODChunk(allClasses.take(6))),
                TaiwanOverlayWriter.Chunk(2u, TaiwanOverlayWriter.roadLODChunk(allClasses.drop(6))),
            ),
        )
        val pack = TaiwanOverlayReader.readUnsigned(file, expecting = TaiwanOverlayLayer.ROAD_LOD)
        assertTrue(pack is TaiwanOverlayPack.RoadLOD)
        assertEquals(allClasses, (pack as TaiwanOverlayPack.RoadLOD).segments)
        assertThrowsOverlayError(TaiwanOverlayError.WrongLayer(TaiwanOverlayLayer.ROAD_LOD)) {
            TaiwanOverlayReader.readUnsigned(file, expecting = TaiwanOverlayLayer.HEIGHTS)
        }
    }

    @Test
    fun roadLODRejectsInvalidRecordsAndTampering() {
        fun pack(payload: ByteArray): ByteArray = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.ROAD_LOD,
            chunks = listOf(TaiwanOverlayWriter.Chunk(1u, payload)),
        )

        val validSegment = TaiwanOverlayRoadSegment(
            recordID = 1u,
            lodTier = TaiwanOverlayRoadLODTier.ISLAND,
            roadClass = TaiwanOverlayRoadClass.FREEWAY,
            isElevated = true,
            points = listOf(
                TaiwanOverlayRoadPoint(25_000_000, 121_500_000),
                TaiwanOverlayRoadPoint(25_001_000, 121_501_000),
            ),
        )
        val basePayload = TaiwanOverlayWriter.roadLODChunk(listOf(validSegment))

        // 1. Invalid lodTier (offset 4 recordCount + 4 id = 8).
        for (badTier in listOf(0, 5, 0xFF)) {
            val payload = basePayload.copyOf().apply { this[8] = badTier.toByte() }
            assertRefused(pack(payload), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.RoadLODTier))
        }

        // 2. Invalid roadClass (offset 9).
        for (badClass in listOf(12, 99, 0xFF)) {
            val payload = basePayload.copyOf().apply { this[9] = badClass.toByte() }
            assertRefused(pack(payload), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.RoadClass))
        }

        // 3. Reserved flag bits (offset 10).
        for (badFlags in listOf(0x02, 0x03, 0x80, 0xFF)) {
            val payload = basePayload.copyOf().apply { this[10] = badFlags.toByte() }
            assertRefused(pack(payload), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Flags))
        }

        // 4. Invalid vertexCount (< 2 or > 256, offset 11..12).
        for (badCount in listOf(0, 1, 257)) {
            val payload = basePayload.copyOf().apply {
                this[11] = (badCount and 0xFF).toByte()
                this[12] = ((badCount ushr 8) and 0xFF).toByte()
            }
            assertRefused(pack(payload), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.VertexCount))
        }

        // 5. Coordinates outside Taiwan box.
        val outOfBounds = listOf(
            21_499_999 to 121_000_000,
            26_500_001 to 121_000_000,
            25_000_000 to 117_999_999,
            25_000_000 to 122_500_001,
            35_680_000 to 139_760_000,
            22_300_000 to 114_170_000,
        )
        for ((lat, lon) in outOfBounds) {
            val badSeg = validSegment.copy(
                points = listOf(TaiwanOverlayRoadPoint(25_000_000, 121_500_000), TaiwanOverlayRoadPoint(lat, lon)),
            )
            assertRefused(
                pack(TaiwanOverlayWriter.roadLODChunk(listOf(badSeg))),
                TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Coordinate),
            )
        }

        // 6. Duplicate recordID within chunk and across chunks.
        assertRefused(
            pack(TaiwanOverlayWriter.roadLODChunk(listOf(validSegment, validSegment))),
            TaiwanOverlayError.BadRecord(0, 1, TaiwanOverlayError.Reason.DuplicateRecordID),
        )
        val dupCrossChunk = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.ROAD_LOD,
            chunks = listOf(
                TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.roadLODChunk(listOf(validSegment))),
                TaiwanOverlayWriter.Chunk(2u, TaiwanOverlayWriter.roadLODChunk(listOf(validSegment))),
            ),
        )
        assertRefused(dupCrossChunk, TaiwanOverlayError.BadRecord(1, 0, TaiwanOverlayError.Reason.DuplicateRecordID))

        // 7. Tampered byte breaks checksum.
        val good = pack(basePayload)
        val tampered = good.copyOf()
        tampered[tampered.size - 40] = (tampered[tampered.size - 40].toInt() xor 0x01).toByte()
        assertRefused(tampered, TaiwanOverlayError.ChecksumMismatch)

        // 8. Every truncation and every single-byte flip is cleanly refused without trapping.
        TaiwanOverlayReader.readUnsigned(good)
        for (length in 0 until good.size) {
            try {
                TaiwanOverlayReader.readUnsigned(good.copyOf(length))
                fail("Expected error on roadLOD cut at $length")
            } catch (_: TaiwanOverlayError) {
                // expected
            }
        }
        for (index in good.indices) {
            val flipped = good.copyOf()
            flipped[index] = (flipped[index].toInt() xor 0x5A).toByte()
            try {
                TaiwanOverlayReader.readUnsigned(flipped)
                fail("Expected error on roadLOD flip at $index")
            } catch (_: TaiwanOverlayError) {
                // expected
            }
        }
    }

    @Test
    fun cameraHeightLODTierTruthTableAndGeoBounds() {
        assertEquals(TaiwanOverlayRoadLODTier.ISLAND, TaiwanOverlayRoadLODTier.tierForCameraHeightMetres(12_000.0))
        assertEquals(TaiwanOverlayRoadLODTier.ISLAND, TaiwanOverlayRoadLODTier.tierForCameraHeightMetres(6_000.0))
        assertEquals(TaiwanOverlayRoadLODTier.REGIONAL, TaiwanOverlayRoadLODTier.tierForCameraHeightMetres(5_999.9))
        assertEquals(TaiwanOverlayRoadLODTier.REGIONAL, TaiwanOverlayRoadLODTier.tierForCameraHeightMetres(2_000.0))
        assertEquals(TaiwanOverlayRoadLODTier.URBAN, TaiwanOverlayRoadLODTier.tierForCameraHeightMetres(1_999.9))
        assertEquals(TaiwanOverlayRoadLODTier.URBAN, TaiwanOverlayRoadLODTier.tierForCameraHeightMetres(700.0))
        assertEquals(TaiwanOverlayRoadLODTier.DETAIL, TaiwanOverlayRoadLODTier.tierForCameraHeightMetres(699.9))
        assertEquals(TaiwanOverlayRoadLODTier.DETAIL, TaiwanOverlayRoadLODTier.tierForCameraHeightMetres(100.0))

        assertEquals(setOf(TaiwanOverlayRoadLODTier.ISLAND), TaiwanOverlayRoadLODTier.activeTiers(8_000.0))
        assertEquals(
            setOf(TaiwanOverlayRoadLODTier.ISLAND, TaiwanOverlayRoadLODTier.REGIONAL),
            TaiwanOverlayRoadLODTier.activeTiers(3_500.0),
        )
        assertEquals(
            setOf(TaiwanOverlayRoadLODTier.ISLAND, TaiwanOverlayRoadLODTier.REGIONAL, TaiwanOverlayRoadLODTier.URBAN),
            TaiwanOverlayRoadLODTier.activeTiers(1_200.0),
        )
        assertEquals(TaiwanOverlayRoadLODTier.entries.toSet(), TaiwanOverlayRoadLODTier.activeTiers(350.0))

        assertEquals(setOf(TaiwanOverlayRoadLODTier.ISLAND), TaiwanOverlayRoadLODTier.activeTiers(8_000.0, false))
        assertEquals(setOf(TaiwanOverlayRoadLODTier.REGIONAL), TaiwanOverlayRoadLODTier.activeTiers(3_500.0, false))
        assertEquals(setOf(TaiwanOverlayRoadLODTier.URBAN), TaiwanOverlayRoadLODTier.activeTiers(1_200.0, false))
        assertEquals(setOf(TaiwanOverlayRoadLODTier.DETAIL), TaiwanOverlayRoadLODTier.activeTiers(350.0, false))

        // GeoBounds normalizes swapped min/max and computes E6 floor/ceil bounds.
        val bounds = TaiwanOverlayGeoBounds(25.005, 24.995, 121.505, 121.495)
        assertEquals(24_995_000, bounds.minLatitudeE6)
        assertEquals(25_005_000, bounds.maxLatitudeE6)
        assertEquals(121_495_000, bounds.minLongitudeE6)
        assertEquals(121_505_000, bounds.maxLongitudeE6)

        // Segment boundsE6.
        assertEquals(
            TaiwanOverlayRoadSegment.BoundsE6(24_998_000, 25_002_000, 121_497_000, 121_503_000),
            syntheticRoadSegments.first().boundsE6,
        )
        assertNull(
            TaiwanOverlayRoadSegment(1u, TaiwanOverlayRoadLODTier.DETAIL, TaiwanOverlayRoadClass.ALLEY, false, emptyList()).boundsE6,
        )
    }

    // endregion

    // region 7. Framing errors, record errors, memory limits, & fuzzing

    @Test
    fun framingErrors() {
        val good = heightsFile
        assertRefused(good.copyOf(good.size - 1), TaiwanOverlayError.Truncated(good.size - 1))
        assertRefused(good + byteArrayOf(0), TaiwanOverlayError.TrailingBytes(1))
        assertRefused(ByteArray(0), TaiwanOverlayError.Truncated(0))

        assertRefused(good.copyOf().apply { this[0] = 'X'.code.toByte() }, TaiwanOverlayError.BadMagic)
        assertRefused(
            TaiwanOverlayWriter.container(TaiwanOverlayLayer.HEIGHTS, emptyList(), version = 2),
            TaiwanOverlayError.UnsupportedVersion(2),
        )
        assertRefused(good.copyOf().apply { this[6] = 9 }, TaiwanOverlayError.UnknownLayer(9))
        assertRefused(good.copyOf().apply { this[7] = 1 }, TaiwanOverlayError.ReservedBits(7))
        assertRefused(good.copyOf().apply { this[24] = 1 }, TaiwanOverlayError.UnsupportedCompression(1))
        assertRefused(good.copyOf().apply { this[25] = 1 }, TaiwanOverlayError.ReservedBits(25))
        assertRefused(
            good.copyOf().apply { this[30] = (this[30].toInt() xor 0x01).toByte() },
            TaiwanOverlayError.ChecksumMismatch,
        )
        assertRefused(
            good.copyOf().apply {
                this[8] = 0xFF.toByte()
                this[11] = 0x7F
            },
            TaiwanOverlayError.Truncated(good.size),
        )
        // High-bit chunkCount (0x8000_0000 and 0xFFFF_FFFF) must not wrap to negative Int!
        for (highByte in listOf(0x80, 0xFF)) {
            val highBitCount = good.copyOf().apply {
                this[8] = 0xFF.toByte()
                this[9] = 0xFF.toByte()
                this[10] = 0xFF.toByte()
                this[11] = highByte.toByte()
            }
            assertRefused(highBitCount, TaiwanOverlayError.Truncated(good.size))
        }

        val disordered = TaiwanOverlayWriter.container(
            TaiwanOverlayLayer.HEIGHTS,
            listOf(
                TaiwanOverlayWriter.Chunk(2u, byteArrayOf(0, 0, 0, 0)),
                TaiwanOverlayWriter.Chunk(2u, byteArrayOf(0, 0, 0, 0)),
            ),
        )
        assertRefused(disordered, TaiwanOverlayError.ChunkOutOfOrder(1))

        val gap = TaiwanOverlayWriter.container(
            TaiwanOverlayLayer.HEIGHTS,
            listOf(TaiwanOverlayWriter.Chunk(1u, byteArrayOf(0, 0, 0, 0))),
        ).apply { this[16] = 99 }
        assertRefused(gap, TaiwanOverlayError.ChunkOutOfOrder(0))

        // High-bit chunk offset (0x8000_0000) and chunk length (0x8000_0000) must not wrap.
        val highOffset = good.copyOf().apply { this[19] = 0x80.toByte() }
        assertRefused(highOffset, TaiwanOverlayError.ChunkOutOfOrder(0))
        val highLength = good.copyOf().apply { this[23] = 0x80.toByte() }
        assertRefused(highLength, TaiwanOverlayError.Truncated(good.size))

        val tooMany = TaiwanOverlayWriter.container(
            TaiwanOverlayLayer.HEIGHTS,
            listOf(TaiwanOverlayWriter.Chunk(1u, byteArrayOf(0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte(), 0x0F))),
        )
        assertRefused(tooMany, TaiwanOverlayError.Truncated(tooMany.size - TaiwanOverlaySpec.CHECKSUM_BYTES))

        val leftOver = TaiwanOverlayWriter.container(
            TaiwanOverlayLayer.HEIGHTS,
            listOf(TaiwanOverlayWriter.Chunk(1u, byteArrayOf(0, 0, 0, 0, 9))),
        )
        assertRefused(leftOver, TaiwanOverlayError.TrailingBytes(1))

        assertRefused(
            ByteArray(TaiwanOverlaySpec.MAXIMUM_BYTES + 1),
            TaiwanOverlayError.TooLarge(TaiwanOverlaySpec.MAXIMUM_BYTES + 1),
        )

        // Unsigned chunkIDs crossing 0x7FFF_FFFF -> 0x8000_0000 -> 0xFFFF_FFFF succeed.
        val highChunkIDs = TaiwanOverlayWriter.container(
            TaiwanOverlayLayer.HEIGHTS,
            listOf(
                TaiwanOverlayWriter.Chunk(0x7FFF_FFFFu, byteArrayOf(0, 0, 0, 0)),
                TaiwanOverlayWriter.Chunk(0x8000_0000u, byteArrayOf(0, 0, 0, 0)),
                TaiwanOverlayWriter.Chunk(0xFFFF_FFFFu, byteArrayOf(0, 0, 0, 0)),
            ),
        )
        assertEquals(TaiwanOverlayLayer.HEIGHTS, TaiwanOverlayReader.readUnsigned(highChunkIDs).layer)
    }

    @Test
    fun recordErrors() {
        fun city(meshes: List<TaiwanOverlayMesh>): ByteArray = TaiwanOverlayWriter.container(
            TaiwanOverlayLayer.CITY_LANDMARKS,
            listOf(TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.meshChunk(meshes))),
        )

        val outOfRange = boxMesh(1u).copy(
            near = TaiwanOverlayWriter.mesh(
                vertices = listOf(
                    TaiwanOverlayWriter.MeshVertex(0, 0, 0u),
                    TaiwanOverlayWriter.MeshVertex(100, 0, 0u),
                    TaiwanOverlayWriter.MeshVertex(0, 100, 0u),
                ),
                triangles = listOf(TaiwanOverlayWriter.MeshTriangle(0u, 1u, 3u, 0u)),
            ),
        )
        assertRefused(city(listOf(outOfRange)), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.VertexIndex))

        val badPaint = boxMesh(1u).copy(
            near = TaiwanOverlayWriter.mesh(
                vertices = listOf(
                    TaiwanOverlayWriter.MeshVertex(0, 0, 0u),
                    TaiwanOverlayWriter.MeshVertex(100, 0, 0u),
                    TaiwanOverlayWriter.MeshVertex(0, 100, 0u),
                ),
                triangles = listOf(TaiwanOverlayWriter.MeshTriangle(0u, 1u, 2u, 2u)),
            ),
        )
        assertRefused(city(listOf(badPaint)), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.PaletteIndex))

        val emptyVerts = boxMesh(1u).copy(
            near = TaiwanOverlayWriter.mesh(
                vertices = listOf(
                    TaiwanOverlayWriter.MeshVertex(0, 0, 0u),
                    TaiwanOverlayWriter.MeshVertex(100, 0, 0u),
                ),
                triangles = listOf(TaiwanOverlayWriter.MeshTriangle(0u, 1u, 0u, 0u)),
            ),
        )
        assertRefused(city(listOf(emptyVerts)), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.EmptyMesh))

        val emptyTris = boxMesh(1u).copy(
            near = TaiwanOverlayWriter.mesh(
                vertices = listOf(
                    TaiwanOverlayWriter.MeshVertex(0, 0, 0u),
                    TaiwanOverlayWriter.MeshVertex(100, 0, 0u),
                    TaiwanOverlayWriter.MeshVertex(0, 100, 0u),
                ),
                triangles = emptyList(),
            ),
        )
        assertRefused(city(listOf(emptyTris)), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.EmptyMesh))

        val shortMesh = boxMesh(1u).copy(near = boxMeshBytes.copyOf(boxMeshBytes.size - 1))
        assertRefused(city(listOf(shortMesh)), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.MeshLength))

        val trailingMesh = boxMesh(1u).copy(near = boxMeshBytes + byteArrayOf(0))
        assertRefused(city(listOf(trailingMesh)), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.MeshLength))

        val badColour = boxMesh(1u).copy(palette = listOf(concreteColor, 0xFF00_FF00u))
        assertRefused(
            city(listOf(badColour)),
            TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.ColourNotAllowed(0xFF00_FF00u)),
        )

        val tooManyColours = boxMesh(1u).copy(palette = List(7) { concreteColor })
        assertRefused(city(listOf(tooManyColours)), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.PaletteSize))

        val emptyColours = boxMesh(1u).copy(palette = emptyList())
        assertRefused(city(listOf(emptyColours)), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.PaletteSize))

        // Invalid glassMask: glass index outside paletteCount, or glass flag mismatch.
        val badGlassBit = boxMesh(1u).copy(glass = setOf(2))
        assertRefused(city(listOf(badGlassBit)), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.GlassMask))
        val mismatchedGlassPayload = TaiwanOverlayWriter.meshChunk(listOf(boxMesh(1u))).apply {
            // flags is at offset 4 (count) + 4 (id) + 8 (lat/lon) = 16; set glass bit 0b10 while glassMask stays 0.
            this[16] = 0b10
        }
        assertRefused(
            TaiwanOverlayWriter.container(TaiwanOverlayLayer.CITY_LANDMARKS, listOf(TaiwanOverlayWriter.Chunk(1u, mismatchedGlassPayload))),
            TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.GlassMask),
        )

        assertRefused(city(listOf(boxMesh(1u, far = null))), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.MissingFar))

        // Far wider than near on each of the four plan sides (-x, +x, -y, +y).
        val widerCases = listOf(
            TaiwanOverlayWriter.MeshVertex(-2000, 0, 0u),
            TaiwanOverlayWriter.MeshVertex(2000, 0, 0u),
            TaiwanOverlayWriter.MeshVertex(0, -2000, 0u),
            TaiwanOverlayWriter.MeshVertex(0, 2000, 0u),
        )
        for (outside in widerCases) {
            val widerFar = TaiwanOverlayWriter.mesh(
                vertices = listOf(
                    outside,
                    TaiwanOverlayWriter.MeshVertex(0, 0, 0u),
                    TaiwanOverlayWriter.MeshVertex(100, 100, 0u),
                ),
                triangles = listOf(TaiwanOverlayWriter.MeshTriangle(0u, 1u, 2u, 0u)),
            )
            assertRefused(city(listOf(boxMesh(1u, far = widerFar))), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.FarWiderThanNear))
        }

        // Far with more triangles than near (11 vs 10).
        val busierFar = boxMeshBytes.copyOf() + byteArrayOf(0, 0, 1, 0, 2, 0, 0)
        busierFar[2 + 8 * 6] = 11
        assertRefused(city(listOf(boxMesh(1u, far = busierFar))), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.FarNotSimpler))

        assertRefused(city(listOf(boxMesh(1u), boxMesh(1u))), TaiwanOverlayError.BadRecord(0, 1, TaiwanOverlayError.Reason.DuplicateRecordID))
        assertRefused(city(listOf(boxMesh(1u, latitudeE6 = 91_000_000))), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Coordinate))
        assertRefused(city(listOf(boxMesh(1u, longitudeE6 = -180_000_001))), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Coordinate))
        assertRefused(city(listOf(boxMesh(1u, station = 42u))), TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Flags))

        // Heights order & storeys.
        val unsorted = TaiwanOverlayWriter.container(
            TaiwanOverlayLayer.HEIGHTS,
            listOf(
                TaiwanOverlayWriter.Chunk(
                    1u,
                    TaiwanOverlayWriter.heightsChunk(
                        listOf(TaiwanOverlayWriter.HeightEntry(5uL, 3u), TaiwanOverlayWriter.HeightEntry(5uL, 4u)),
                    ),
                ),
            ),
        )
        assertRefused(unsorted, TaiwanOverlayError.BadRecord(0, 1, TaiwanOverlayError.Reason.KeyOrder))
        val zeroStoreys = TaiwanOverlayWriter.container(
            TaiwanOverlayLayer.HEIGHTS,
            listOf(
                TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.heightsChunk(listOf(TaiwanOverlayWriter.HeightEntry(5uL, 0u)))),
            ),
        )
        assertRefused(zeroStoreys, TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Storeys))

        // Place names: invalid UTF-8, overlong UTF-8, control chars, empty, >96 bytes, bad kind.
        val basePlace = TaiwanOverlayWriter.placesChunk(listOf(TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.SIGHT, 0, 0, "ab")))
        val badUtf8 = basePlace.copyOf().apply { this[size - 1] = 0xFF.toByte() }
        assertRefused(
            TaiwanOverlayWriter.container(TaiwanOverlayLayer.PLACE_NAMES, listOf(TaiwanOverlayWriter.Chunk(1u, badUtf8))),
            TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Name),
        )
        val overlongUtf8 = basePlace.copyOf().apply {
            this[size - 2] = 0xC0.toByte()
            this[size - 1] = 0xAF.toByte()
        }
        assertRefused(
            TaiwanOverlayWriter.container(TaiwanOverlayLayer.PLACE_NAMES, listOf(TaiwanOverlayWriter.Chunk(1u, overlongUtf8))),
            TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Name),
        )
        for (ctrl in listOf(0x00, 0x1F, 0x7F)) {
            val badCtrl = basePlace.copyOf().apply { this[size - 1] = ctrl.toByte() }
            assertRefused(
                TaiwanOverlayWriter.container(TaiwanOverlayLayer.PLACE_NAMES, listOf(TaiwanOverlayWriter.Chunk(1u, badCtrl))),
                TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Name),
            )
        }
        // Single empty-name record is only 10 B (< minimumRecordBytes 11 B), so count guard catches Truncated first.
        val emptyNameSingle = TaiwanOverlayWriter.placesChunk(listOf(TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.SIGHT, 0, 0, "")))
        val emptyNameSingleContainer = TaiwanOverlayWriter.container(
            TaiwanOverlayLayer.PLACE_NAMES,
            listOf(TaiwanOverlayWriter.Chunk(1u, emptyNameSingle)),
        )
        assertRefused(
            emptyNameSingleContainer,
            TaiwanOverlayError.Truncated(emptyNameSingleContainer.size - TaiwanOverlaySpec.CHECKSUM_BYTES),
        )
        // With a second valid record so chunk bytes >= 2 * minimumRecordBytes, empty name reaches Reason.Name.
        val emptyNameTwoRecords = TaiwanOverlayWriter.placesChunk(
            listOf(
                TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.SIGHT, 0, 0, ""),
                TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.SIGHT, 0, 0, "abc"),
            ),
        )
        assertRefused(
            TaiwanOverlayWriter.container(TaiwanOverlayLayer.PLACE_NAMES, listOf(TaiwanOverlayWriter.Chunk(1u, emptyNameTwoRecords))),
            TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Name),
        )
        val longName = TaiwanOverlayWriter.placesChunk(listOf(TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.SIGHT, 0, 0, "a".repeat(97))))
        assertRefused(
            TaiwanOverlayWriter.container(TaiwanOverlayLayer.PLACE_NAMES, listOf(TaiwanOverlayWriter.Chunk(1u, longName))),
            TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.Name),
        )
        val maxName = TaiwanOverlayWriter.placesChunk(listOf(TaiwanOverlayPlace(TaiwanOverlayPlace.Kind.SIGHT, 0, 0, "a".repeat(96))))
        assertEquals(
            TaiwanOverlayLayer.PLACE_NAMES,
            TaiwanOverlayReader.readUnsigned(
                TaiwanOverlayWriter.container(TaiwanOverlayLayer.PLACE_NAMES, listOf(TaiwanOverlayWriter.Chunk(1u, maxName))),
            ).layer,
        )
        val badKind = basePlace.copyOf().apply { this[12] = 9 }
        assertRefused(
            TaiwanOverlayWriter.container(TaiwanOverlayLayer.PLACE_NAMES, listOf(TaiwanOverlayWriter.Chunk(1u, badKind))),
            TaiwanOverlayError.BadRecord(0, 0, TaiwanOverlayError.Reason.PlaceKind),
        )
    }

    @Test
    fun claimedCountsAreHeldToTheBytes() {
        // Decision 1851: huge declared record/chunk counts (0xFFFF_FFFF) are refused before allocation.
        val claim = byteArrayOf(0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte())
        for (layer in TaiwanOverlayLayer.entries) {
            for (body in listOf(0, 1, 40, 200)) {
                val file = TaiwanOverlayWriter.container(
                    layer = layer,
                    chunks = listOf(TaiwanOverlayWriter.Chunk(1u, claim + ByteArray(body))),
                )
                assertRefused(file, TaiwanOverlayError.Truncated(file.size - TaiwanOverlaySpec.CHECKSUM_BYTES))
            }
            val firstFault = TaiwanOverlayWriter.container(
                layer = layer,
                chunks = listOf(
                    TaiwanOverlayWriter.Chunk(1u, byteArrayOf(0, 0, 0, 0, 9)),
                    TaiwanOverlayWriter.Chunk(2u, claim),
                ),
            )
            assertRefused(firstFault, TaiwanOverlayError.TrailingBytes(1))

            val shortChunk = TaiwanOverlayWriter.container(
                layer = layer,
                chunks = listOf(TaiwanOverlayWriter.Chunk(1u, byteArrayOf(0, 0))),
            )
            assertRefused(shortChunk, TaiwanOverlayError.Truncated(shortChunk.size - TaiwanOverlaySpec.CHECKSUM_BYTES))
        }
        val badIndex = heightsFile.copyOf().apply { claim.copyInto(this, 8) }
        assertRefused(badIndex, TaiwanOverlayError.Truncated(badIndex.size))
    }

    @Test
    fun everyCutAndFlipIsHandled() {
        val file = TaiwanOverlayWriter.container(
            layer = TaiwanOverlayLayer.RAIL_CORRIDOR,
            chunks = listOf(TaiwanOverlayWriter.Chunk(1u, TaiwanOverlayWriter.meshChunk(listOf(boxMesh(1u, station = 3u))))),
        )
        TaiwanOverlayReader.readUnsigned(file)
        for (length in 0 until file.size) {
            try {
                TaiwanOverlayReader.readUnsigned(file.copyOf(length))
                fail("Expected refusal on cut at $length")
            } catch (_: TaiwanOverlayError) {
                // expected
            }
        }
        for (index in file.indices) {
            val flipped = file.copyOf()
            flipped[index] = (flipped[index].toInt() xor 0xA5).toByte()
            try {
                TaiwanOverlayReader.readUnsigned(flipped)
                fail("Expected refusal on flip at $index")
            } catch (_: TaiwanOverlayError) {
                // expected
            }
        }
    }

    // endregion

    // region 8. Direct iOS Swift source anti-drift contract locks

    private val readerSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/TaiwanOverlayReader.swift").readText()
    }
    private val cryptoSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/TaiwanOverlayCrypto.swift").readText()
    }
    private val paletteSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DKit/Map3DPalette.swift").readText()
    }
    private val footprintsSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DFootprints.swift").readText()
    }

    private fun extractBlock(source: String, headerPattern: String): String {
        val match = Regex(headerPattern, RegexOption.MULTILINE).find(source)
            ?: error("Could not find block matching `$headerPattern`")
        var depth = 0
        var index = source.indexOf('{', match.range.first)
        val start = index
        while (index < source.length) {
            when (source[index]) {
                '{' -> depth++
                '}' -> {
                    depth--
                    if (depth == 0) return source.substring(start, index + 1)
                }
            }
            index++
        }
        error("Unbalanced braces for `$headerPattern`")
    }

    private fun swiftInt(text: String): Int = text.replace("_", "").trim().toInt()
    private fun swiftDouble(text: String): Double = text.replace("_", "").trim().toDouble()

    @Test
    fun iosSpecMagicVersionLimitsFlagsAndLayersDoNotDrift() {
        val specBlock = extractBlock(readerSwift, """^public enum TaiwanOverlaySpec\b""")

        // Magic string
        val magicMatch = Regex("""public static let magic: \[UInt8\] = Array\("([^"]+)"\.utf8\)""").find(specBlock)
            ?: error("magic not found in TaiwanOverlaySpec")
        assertArrayEquals(magicMatch.groupValues[1].encodeToByteArray(), TaiwanOverlaySpec.MAGIC)

        // Version
        val versionMatch = Regex("""public static let version: UInt16 = (\d+)""").find(specBlock)
            ?: error("version not found")
        assertEquals(swiftInt(versionMatch.groupValues[1]), TaiwanOverlaySpec.VERSION)

        // maximumBytes = 12 * 1024 * 1024
        val maxBytesMatch = Regex("""public static let maximumBytes = (\d+) \* (\d+) \* (\d+)""").find(specBlock)
            ?: error("maximumBytes not found")
        val iosMaxBytes = swiftInt(maxBytesMatch.groupValues[1]) *
            swiftInt(maxBytesMatch.groupValues[2]) *
            swiftInt(maxBytesMatch.groupValues[3])
        assertEquals(iosMaxBytes, TaiwanOverlaySpec.MAXIMUM_BYTES)

        // Scalar integer constants
        val scalarPairs = listOf(
            "headerBytes" to TaiwanOverlaySpec.HEADER_BYTES,
            "indexEntryBytes" to TaiwanOverlaySpec.INDEX_ENTRY_BYTES,
            "checksumBytes" to TaiwanOverlaySpec.CHECKSUM_BYTES,
            "maximumMaterials" to TaiwanOverlaySpec.MAXIMUM_MATERIALS,
            "maximumStoreys" to TaiwanOverlaySpec.MAXIMUM_STOREYS,
            "maximumNameBytes" to TaiwanOverlaySpec.MAXIMUM_NAME_BYTES,
            "minimumRoadVertices" to TaiwanOverlaySpec.MINIMUM_ROAD_VERTICES,
            "maximumRoadVertices" to TaiwanOverlaySpec.MAXIMUM_ROAD_VERTICES,
        )
        for ((swiftName, kotlinValue) in scalarPairs) {
            val m = Regex("""public static let $swiftName(?:: \w+)? = ([0-9_]+)""").find(specBlock)
                ?: error("$swiftName not found in TaiwanOverlaySpec")
            assertEquals(swiftName, swiftInt(m.groupValues[1]), kotlinValue)
        }

        // Taiwan coordinate bounds
        val latMatch = Regex("""taiwanLatitudeE6Range: ClosedRange<Int32> = ([0-9_]+)\.\.\.([0-9_]+)""").find(specBlock)
            ?: error("taiwanLatitudeE6Range not found")
        assertEquals(
            swiftInt(latMatch.groupValues[1])..swiftInt(latMatch.groupValues[2]),
            TaiwanOverlaySpec.TAIWAN_LATITUDE_E6_RANGE,
        )
        val lonMatch = Regex("""taiwanLongitudeE6Range: ClosedRange<Int32> = ([0-9_]+)\.\.\.([0-9_]+)""").find(specBlock)
            ?: error("taiwanLongitudeE6Range not found")
        assertEquals(
            swiftInt(lonMatch.groupValues[1])..swiftInt(lonMatch.groupValues[2]),
            TaiwanOverlaySpec.TAIWAN_LONGITUDE_E6_RANGE,
        )

        // Layers enum (names & rawValues)
        val layerBlock = extractBlock(readerSwift, """^public enum TaiwanOverlayLayer\b""")
        val iosLayers = Regex("""case (\w+) = (\d+)""").findAll(layerBlock)
            .map { it.groupValues[1] to it.groupValues[2].toInt() }
            .toList()
        assertEquals(iosLayers, TaiwanOverlayLayer.entries.map { it.swiftName to it.rawValue })

        // Place Kind enum
        val placeKindBlock = extractBlock(readerSwift, """^\s*public enum Kind: UInt8""")
        val iosPlaceKinds = Regex("""case (\w+) = (\d+)""").findAll(placeKindBlock)
            .map { it.groupValues[1] to it.groupValues[2].toInt() }
            .toList()
        assertEquals(iosPlaceKinds, TaiwanOverlayPlace.Kind.entries.map { it.swiftName to it.rawValue })

        // Road LOD tier enum + thresholds
        val tierBlock = extractBlock(readerSwift, """^public enum TaiwanOverlayRoadLODTier\b""")
        val iosTiers = Regex("""case (\w+) = (\d+)""").findAll(tierBlock)
            .map { it.groupValues[1] to it.groupValues[2].toInt() }
            .toList()
        assertEquals(iosTiers, TaiwanOverlayRoadLODTier.entries.map { it.swiftName to it.rawValue })
        val tierThresholds = listOf(
            "islandThresholdMetres" to TaiwanOverlayRoadLODTier.ISLAND_THRESHOLD_METRES,
            "regionalThresholdMetres" to TaiwanOverlayRoadLODTier.REGIONAL_THRESHOLD_METRES,
            "urbanThresholdMetres" to TaiwanOverlayRoadLODTier.URBAN_THRESHOLD_METRES,
        )
        for ((swiftName, kotlinValue) in tierThresholds) {
            val m = Regex("""public static let $swiftName: Double = ([0-9_.]+)""").find(tierBlock)
                ?: error("$swiftName not found")
            assertEquals(swiftName, swiftDouble(m.groupValues[1]), kotlinValue, 0.0)
        }

        // Road class enum (0..11)
        val classBlock = extractBlock(readerSwift, """^public enum TaiwanOverlayRoadClass\b""")
        val iosClasses = Regex("""case (\w+) = (\d+)""").findAll(classBlock)
            .map { it.groupValues[1] to it.groupValues[2].toInt() }
            .toList()
        assertEquals(iosClasses, TaiwanOverlayRoadClass.entries.map { it.swiftName to it.rawValue })

        // Road segment flags
        val segBlock = extractBlock(readerSwift, """^public struct TaiwanOverlayRoadSegment\b""")
        val elevatedMatch = Regex("""public static let elevatedFlag: UInt8 = 1 << (\d+)""").find(segBlock)
            ?: error("elevatedFlag not found")
        assertEquals(1 shl elevatedMatch.groupValues[1].toInt(), TaiwanOverlayRoadSegment.ELEVATED_FLAG)
        assertTrue(segBlock.contains("public static let allowedFlagsMask: UInt8 = elevatedFlag"))
        assertEquals(TaiwanOverlayRoadSegment.ELEVATED_FLAG, TaiwanOverlayRoadSegment.ALLOWED_FLAGS_MASK)

        // trustedKeys on iOS matches Android (both empty until keys ship).
        val readerBlock = extractBlock(readerSwift, """^public enum TaiwanOverlayReader\b""")
        val trustedKeysLine = Regex("""public static let trustedKeys: \[\[UInt8\]\] = \[([^\]]*)\]""").find(readerBlock)
            ?: error("trustedKeys not found in TaiwanOverlayReader.swift")
        assertEquals(
            "iOS TaiwanOverlayReader.trustedKeys changed — mirror keys to Android!",
            "",
            trustedKeysLine.groupValues[1].trim(),
        )
        assertTrue(TaiwanOverlayReader.trustedKeys.isEmpty())
    }

    @Test
    fun iosErrorsAndReasonsDoNotDrift() {
        val errorBlock = extractBlock(readerSwift, """^public enum TaiwanOverlayError\b""")
        val reasonBlock = extractBlock(errorBlock, """^\s*public enum Reason\b""")
        val outerOnly = errorBlock.replace(reasonBlock, "")

        val iosOuterCases = Regex("""^\s*case (\w+)""", RegexOption.MULTILINE).findAll(outerOnly)
            .map { it.groupValues[1] }
            .toList()
        val kotlinOuterCases = listOf(
            "tooLarge", "truncated", "badMagic", "unsupportedVersion", "unknownLayer",
            "wrongLayer", "reservedBits", "unsupportedCompression", "chunkOutOfOrder",
            "trailingBytes", "checksumMismatch", "badSignature", "badRecord",
        )
        assertEquals(13, iosOuterCases.size)
        assertEquals(iosOuterCases, kotlinOuterCases)
        val kotlinOuterSubclasses = TaiwanOverlayError::class.java.declaredClasses
            .filter { TaiwanOverlayError::class.java.isAssignableFrom(it) }
        assertEquals(iosOuterCases.size, kotlinOuterSubclasses.size)

        val iosReasons = Regex("""^\s*case (\w+)""", RegexOption.MULTILINE).findAll(reasonBlock)
            .map { it.groupValues[1] }
            .toList()
        val kotlinReasons = listOf(
            TaiwanOverlayError.Reason.Coordinate,
            TaiwanOverlayError.Reason.Flags,
            TaiwanOverlayError.Reason.Storeys,
            TaiwanOverlayError.Reason.KeyOrder,
            TaiwanOverlayError.Reason.DuplicateRecordID,
            TaiwanOverlayError.Reason.DuplicateStation,
            TaiwanOverlayError.Reason.PaletteSize,
            TaiwanOverlayError.Reason.ColourNotAllowed(0u),
            TaiwanOverlayError.Reason.GlassMask,
            TaiwanOverlayError.Reason.EmptyMesh,
            TaiwanOverlayError.Reason.VertexIndex,
            TaiwanOverlayError.Reason.PaletteIndex,
            TaiwanOverlayError.Reason.MeshLength,
            TaiwanOverlayError.Reason.MissingFar,
            TaiwanOverlayError.Reason.FarNotSimpler,
            TaiwanOverlayError.Reason.FarWiderThanNear,
            TaiwanOverlayError.Reason.PlaceKind,
            TaiwanOverlayError.Reason.Name,
            TaiwanOverlayError.Reason.RoadLODTier,
            TaiwanOverlayError.Reason.RoadClass,
            TaiwanOverlayError.Reason.VertexCount,
        ).map { it.swiftName }
        assertEquals(21, iosReasons.size)
        assertEquals(iosReasons, kotlinReasons)
        val kotlinReasonSubclasses = TaiwanOverlayError.Reason::class.java.declaredClasses
            .filter { TaiwanOverlayError.Reason::class.java.isAssignableFrom(it) }
        assertEquals(iosReasons.size, kotlinReasonSubclasses.size)
    }

    @Test
    fun iosAllowedColoursAndStoreysFromDoNotDrift() {
        // Parse Map3DPalette.swift named colour constants.
        val paletteColours = mutableMapOf<String, UInt>()
        for (match in Regex("""static let (\w+)\s*=\s*(?:Map3DColor\.)?rgb\(0x([0-9A-Fa-f_]+)\)""").findAll(paletteSwift)) {
            val hex = match.groupValues[2].replace("_", "").toUInt(16)
            paletteColours[match.groupValues[1]] = TaiwanOverlaySpec.packRgb(hex)
        }
        fun parseHexList(name: String): List<UInt> {
            val line = Regex("""static let $name:\s*\[UInt32\]\s*=\s*(.+)""").find(paletteSwift)?.groupValues?.get(1)
                ?: error("Palette list $name not found")
            val out = mutableListOf<UInt>()
            Regex("""^(\w+)\s*\+""").find(line)?.let { base -> out += parseHexList(base.groupValues[1]) }
            for (m in Regex("""rgb\(0x([0-9A-Fa-f_]+)\)""").findAll(line)) {
                out += TaiwanOverlaySpec.packRgb(m.groupValues[1].replace("_", "").toUInt(16))
            }
            return out
        }
        val cityRoofsBlock = paletteSwift.substringAfter("static let cityRoofs:").substringBefore("/// Offices:")
        val cityRoofColours = buildList {
            if (Regex("""\(roof\s*,""").containsMatchIn(cityRoofsBlock)) {
                add(paletteColours.getValue("roof"))
            }
            for (m in Regex("""rgb\(0x([0-9A-Fa-f_]+)\)""").findAll(cityRoofsBlock)) {
                add(TaiwanOverlaySpec.packRgb(m.groupValues[1].replace("_", "").toUInt(16)))
            }
        }

        // Parse TaiwanOverlaySpec.allowedColours directly from TaiwanOverlayReader.swift.
        val allowedBlock = readerSwift.substringAfter("public static let allowedColours").substringBefore("return colours")
        val iosAllowed = linkedSetOf<UInt>()
        for (m in Regex("""Map3DPalette\.(\w+)""").findAll(allowedBlock)) {
            when (val slot = m.groupValues[1]) {
                "cityConcreteWalls" -> iosAllowed += parseHexList("cityConcreteWalls")
                "cityOfficeWalls" -> iosAllowed += parseHexList("cityOfficeWalls")
                "cityRoofs" -> iosAllowed += cityRoofColours
                else -> iosAllowed += paletteColours.getValue(slot)
            }
        }
        assertEquals(27, iosAllowed.size)
        assertEquals(iosAllowed, TaiwanOverlaySpec.allowedColours)

        // Parse Map3DFootprints.StoreysFrom and verify exact cases & override rule.
        val storeysBlock = extractBlock(footprintsSwift, """^\s*enum StoreysFrom: Int""")
        val iosStoreysFrom = Regex("""^\s*case (\w+)""", RegexOption.MULTILINE).findAll(storeysBlock)
            .map { it.groupValues[1] }
            .toList()
        assertEquals(iosStoreysFrom, TaiwanOverlayStoreysFrom.entries.map { it.swiftName })
        assertTrue(readerSwift.contains("from == .guess || from == .tags"))
    }

    @Test
    fun iosCryptoConstantsAndTestVectorsDoNotDrift() {
        fun parseU32Array(name: String): IntArray {
            val slice = cryptoSwift.substringAfter("private static let $name: [UInt32] = [").substringBefore("]")
            return Regex("""0x([0-9a-fA-F]+)""").findAll(slice).map { it.groupValues[1].toUInt(16).toInt() }.toList().toIntArray()
        }
        fun parseU64Array(name: String): LongArray {
            val slice = cryptoSwift.substringAfter("private static let $name: [UInt64] = [").substringBefore("]")
            return Regex("""0x([0-9a-fA-F]+)""").findAll(slice).map { it.groupValues[1].toULong(16).toLong() }.toList().toLongArray()
        }
        fun parseU8Array(name: String): ByteArray {
            val slice = cryptoSwift.substringAfter("private static let $name: [UInt8] = [").substringBefore("]")
            return Regex("""0x([0-9a-fA-F]+)""").findAll(slice).map { it.groupValues[1].toInt(16).toByte() }.toList().toByteArray()
        }
        fun parseFE(name: String): LongArray {
            val slice = cryptoSwift.substringAfter("static let $name: FE = [").substringBefore("]")
            return Regex("""0x([0-9a-fA-F]+)""").findAll(slice).map { it.groupValues[1].toLong(16) }.toList().toLongArray()
        }

        assertArrayEquals("k256", parseU32Array("k256"), TaiwanOverlayCrypto.k256)
        assertArrayEquals("k512", parseU64Array("k512"), TaiwanOverlayCrypto.k512)
        assertArrayEquals("order", parseU8Array("order"), TaiwanOverlayCrypto.order)
        assertArrayEquals("d", parseFE("d"), TaiwanOverlayCrypto.Field.d)
        assertArrayEquals("d2", parseFE("d2"), TaiwanOverlayCrypto.Field.d2)
        assertArrayEquals("baseX", parseFE("baseX"), TaiwanOverlayCrypto.Field.baseX)
        assertArrayEquals("baseY", parseFE("baseY"), TaiwanOverlayCrypto.Field.baseY)
        assertArrayEquals("sqrtMinusOne", parseFE("sqrtMinusOne"), TaiwanOverlayCrypto.Field.sqrtMinusOne)

        // Read RFC 8032 vectors directly out of iOS TaiwanOverlayContainerTests.swift and verify every single one.
        val containerTestsSwift = StringsAndWiringTestSources
            .repositoryFile("Tests/GamePresentationTests/TaiwanOverlayContainerTests.swift").readText()
        val rfcBlock = containerTestsSwift.substringAfter("private static let rfcVectors").substringAfter("= [").substringBefore("]")
        val swiftRfc = Regex("""\("([0-9a-f]{64})",\s*"([0-9a-f]*)",\s*"([0-9a-f]{128})"\)""")
            .findAll(rfcBlock)
            .toList()
        assertEquals(3, swiftRfc.size)
        for (match in swiftRfc) {
            assertTrue(
                "iOS test vector ${match.groupValues[1]}",
                TaiwanOverlayCrypto.ed25519Verify(
                    signature = hex(match.groupValues[3]),
                    message = hex(match.groupValues[2]),
                    publicKey = hex(match.groupValues[1]),
                ),
            )
        }

        // Verify iOS pinned heightsFileSignature & roadLODSignature strings match our Kotlin fixtures verbatim.
        assertTrue(containerTestsSwift.contains(hexText(heightsFileSignature)))
        val roadTestsSwift = StringsAndWiringTestSources
            .repositoryFile("Tests/GamePresentationStandaloneTests/TaiwanOverlayRoadLODTests.swift").readText()
        assertTrue(roadTestsSwift.contains(hexText(roadLODSignature)))
        val packLoaderTestsSwift = StringsAndWiringTestSources
            .repositoryFile("Tests/GamePresentationTests/TaiwanOverlayPackLoaderTests.swift").readText()
        assertTrue(packLoaderTestsSwift.contains("c23a3321f72f4f3c0c4187d6610db2d1b815d167346251f2deb7411fd332b360"))
    }

    /**
     * Locks iOS `TaiwanOverlayReader.swift` and `TaiwanOverlayCrypto.swift` (stripped of `//` comments
     * and whitespace) so any algorithmic change on iOS immediately flags Android to port in lockstep.
     */
    @Test
    fun iosSourceCodeHashesDoNotDrift() {
        fun normalizedFnv64(swift: String): String {
            val stripped = swift.lines().joinToString("") { line ->
                line.substringBefore("//").filterNot(Char::isWhitespace)
            }
            var hash = 0xCBF29CE484222325uL
            for (byte in stripped.encodeToByteArray()) {
                hash = (hash xor byte.toUByte().toULong()) * 0x100000001B3uL
            }
            return hash.toString(16)
        }

        assertEquals("TaiwanOverlayReader.swift", "feb861d01b0d1b53", normalizedFnv64(readerSwift))
        assertEquals("TaiwanOverlayCrypto.swift", "cb03e94fdb920025", normalizedFnv64(cryptoSwift))
    }

    @Test
    fun productionFilesArePureKotlinWithNoPlatformDepsOrPrivateLeaks() {
        val cryptoSource = StringsAndWiringTestSources.source("TaiwanOverlayCrypto.kt")
        val readerSource = StringsAndWiringTestSources.source("TaiwanOverlayReader.kt")
        for ((name, source) in listOf("TaiwanOverlayCrypto.kt" to cryptoSource, "TaiwanOverlayReader.kt" to readerSource)) {
            val codeOnly = source.replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "")
            val imports = Regex("""(?m)^import (\S+)""").findAll(codeOnly).map { it.groupValues[1] }.toList()
            assertEquals(name, emptyList<String>(), imports.filterNot { it.startsWith("kotlin.") })
            assertFalse(name, Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(codeOnly))
        }

        // Guard against leaking private paths, repository names, legacy names, or bot mentions.
        val forbidden = listOf(
            "Swift" + "RailMac",
            "/" + "Users" + "/",
            "chien" + "linyeh",
            "railway-assets-" + "private",
            "railway-reference-" + "private",
            "duet-" + "ultra",
            "@" + "claude",
        )
        val decisionText = StringsAndWiringTestSources.repositoryFile("docs/decisions/2089.md").readText()
        for ((label, text) in listOf(
            "TaiwanOverlayCrypto.kt" to cryptoSource,
            "TaiwanOverlayReader.kt" to readerSource,
            "docs/decisions/2089.md" to decisionText,
        )) {
            for (word in forbidden) {
                assertFalse("$label must not contain forbidden term", text.contains(word))
            }
        }
    }

    // endregion
}
