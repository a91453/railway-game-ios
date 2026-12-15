// Decision 1573: the hashes and the signature check the Taiwan overlay
// container (`TWX1`, ``TaiwanOverlayReader``) needs, in plain Swift with
// no dependency, so the same code builds on Linux CI (no CryptoKit there)
// and on iOS. Only verification lives here: the signing key never leaves
// the owner's own machine, and the app only ever checks.
//
// SHA-256 and SHA-512 follow FIPS 180-4; their round constants were
// generated with exact integer roots (the fractional parts of the cube
// and square roots of the first primes). The Ed25519 check is a port of
// TweetNaCl's `crypto_sign_open` (Bernstein, van Gastel, Janssen, Lange,
// Schwabe, Smetsers; public domain) with the RFC 8032 §5.1.7 checks it
// leaves out: S must be below the group order L, the public key's y must
// be canonical (below p), and x = 0 with the sign bit set is rejected.
// Speed is not a goal (a pack carries one signature); constant time is not
// needed either, since nothing secret is ever handled here.

/// Decision 1573: SHA-256, SHA-512 and Ed25519 verification.
public enum TaiwanOverlayCrypto {
    // MARK: SHA-256

    private static let k256: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    /// The SHA-256 digest of `message` (32 bytes).
    public static func sha256(_ message: [UInt8]) -> [UInt8] {
        var h: [UInt32] = [
            0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
        ]
        let padded = padded(message, block: 64, lengthBytes: 8)
        var w = [UInt32](repeating: 0, count: 64)
        for start in stride(from: 0, to: padded.count, by: 64) {
            for t in 0..<16 {
                let i = start + 4 * t
                w[t] = UInt32(padded[i]) << 24 | UInt32(padded[i + 1]) << 16 | UInt32(padded[i + 2]) << 8 | UInt32(padded[i + 3])
            }
            for t in 16..<64 {
                let s0 = rotr(w[t - 15], 7) ^ rotr(w[t - 15], 18) ^ (w[t - 15] >> 3)
                let s1 = rotr(w[t - 2], 17) ^ rotr(w[t - 2], 19) ^ (w[t - 2] >> 10)
                w[t] = w[t - 16] &+ s0 &+ w[t - 7] &+ s1
            }
            var (a, b, c, d, e, f, g, hh) = (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7])
            for t in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ ch &+ k256[t] &+ w[t]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                (hh, g, f, e, d, c, b, a) = (g, f, e, d &+ t1, c, b, a, t1 &+ t2)
            }
            for (i, v) in [a, b, c, d, e, f, g, hh].enumerated() { h[i] = h[i] &+ v }
        }
        return h.flatMap { v in (0..<4).map { UInt8(truncatingIfNeeded: v >> (24 - 8 * $0)) } }
    }

    // MARK: SHA-512

    private static let k512: [UInt64] = [
        0x428a2f98d728ae22, 0x7137449123ef65cd, 0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc,
        0x3956c25bf348b538, 0x59f111f1b605d019, 0x923f82a4af194f9b, 0xab1c5ed5da6d8118,
        0xd807aa98a3030242, 0x12835b0145706fbe, 0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2,
        0x72be5d74f27b896f, 0x80deb1fe3b1696b1, 0x9bdc06a725c71235, 0xc19bf174cf692694,
        0xe49b69c19ef14ad2, 0xefbe4786384f25e3, 0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65,
        0x2de92c6f592b0275, 0x4a7484aa6ea6e483, 0x5cb0a9dcbd41fbd4, 0x76f988da831153b5,
        0x983e5152ee66dfab, 0xa831c66d2db43210, 0xb00327c898fb213f, 0xbf597fc7beef0ee4,
        0xc6e00bf33da88fc2, 0xd5a79147930aa725, 0x06ca6351e003826f, 0x142929670a0e6e70,
        0x27b70a8546d22ffc, 0x2e1b21385c26c926, 0x4d2c6dfc5ac42aed, 0x53380d139d95b3df,
        0x650a73548baf63de, 0x766a0abb3c77b2a8, 0x81c2c92e47edaee6, 0x92722c851482353b,
        0xa2bfe8a14cf10364, 0xa81a664bbc423001, 0xc24b8b70d0f89791, 0xc76c51a30654be30,
        0xd192e819d6ef5218, 0xd69906245565a910, 0xf40e35855771202a, 0x106aa07032bbd1b8,
        0x19a4c116b8d2d0c8, 0x1e376c085141ab53, 0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8,
        0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb, 0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3,
        0x748f82ee5defb2fc, 0x78a5636f43172f60, 0x84c87814a1f0ab72, 0x8cc702081a6439ec,
        0x90befffa23631e28, 0xa4506cebde82bde9, 0xbef9a3f7b2c67915, 0xc67178f2e372532b,
        0xca273eceea26619c, 0xd186b8c721c0c207, 0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178,
        0x06f067aa72176fba, 0x0a637dc5a2c898a6, 0x113f9804bef90dae, 0x1b710b35131c471b,
        0x28db77f523047d84, 0x32caab7b40c72493, 0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c,
        0x4cc5d4becb3e42b6, 0x597f299cfc657e2a, 0x5fcb6fab3ad6faec, 0x6c44198c4a475817,
    ]

    /// The SHA-512 digest of `message` (64 bytes).
    public static func sha512(_ message: [UInt8]) -> [UInt8] {
        var h: [UInt64] = [
            0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
            0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179,
        ]
        let padded = padded(message, block: 128, lengthBytes: 16)
        var w = [UInt64](repeating: 0, count: 80)
        for start in stride(from: 0, to: padded.count, by: 128) {
            for t in 0..<16 {
                var v: UInt64 = 0
                for j in 0..<8 { v = v << 8 | UInt64(padded[start + 8 * t + j]) }
                w[t] = v
            }
            for t in 16..<80 {
                let s0 = rotr(w[t - 15], 1) ^ rotr(w[t - 15], 8) ^ (w[t - 15] >> 7)
                let s1 = rotr(w[t - 2], 19) ^ rotr(w[t - 2], 61) ^ (w[t - 2] >> 6)
                w[t] = w[t - 16] &+ s0 &+ w[t - 7] &+ s1
            }
            var (a, b, c, d, e, f, g, hh) = (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7])
            for t in 0..<80 {
                let s1 = rotr(e, 14) ^ rotr(e, 18) ^ rotr(e, 41)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ ch &+ k512[t] &+ w[t]
                let s0 = rotr(a, 28) ^ rotr(a, 34) ^ rotr(a, 39)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                (hh, g, f, e, d, c, b, a) = (g, f, e, d &+ t1, c, b, a, t1 &+ t2)
            }
            for (i, v) in [a, b, c, d, e, f, g, hh].enumerated() { h[i] = h[i] &+ v }
        }
        return h.flatMap { v in (0..<8).map { UInt8(truncatingIfNeeded: v >> (56 - 8 * $0)) } }
    }

    /// FIPS 180-4 §5.1: a 1 bit, zeros, then the bit length big-endian in
    /// `lengthBytes` bytes, to a whole number of blocks.
    private static func padded(_ message: [UInt8], block: Int, lengthBytes: Int) -> [UInt8] {
        var out = message
        out.append(0x80)
        while out.count % block != block - lengthBytes { out.append(0) }
        let bits = UInt64(message.count) &* 8
        out.append(contentsOf: [UInt8](repeating: 0, count: lengthBytes - 8))
        for j in 0..<8 { out.append(UInt8(truncatingIfNeeded: bits >> (56 - 8 * j))) }
        return out
    }

    private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { x >> n | x << (32 - n) }
    private static func rotr(_ x: UInt64, _ n: UInt64) -> UInt64 { x >> n | x << (64 - n) }

    // MARK: Ed25519 (RFC 8032), verification only

    /// Whether `signature` (64 bytes) is `publicKey`'s (32 bytes) Ed25519
    /// signature of `message`. Any malformed input is simply `false`.
    public static func ed25519Verify(signature: [UInt8], message: [UInt8], publicKey: [UInt8]) -> Bool {
        guard signature.count == 64, publicKey.count == 32 else { return false }
        let r = Array(signature[0..<32])
        let s = Array(signature[32..<64])
        guard isBelowOrder(s), var q = Field.unpackNegated(publicKey) else { return false }
        var h = sha512(r + publicKey + message)
        h = Field.reduced(h)
        var p = Field.scalarMult(&q, h)
        var sb = Field.scalarBase(s)
        Field.add(&p, &sb)
        return Field.pack(p) == r
    }

    /// The group order L, little-endian.
    private static let order: [UInt8] = [
        0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10,
    ]

    /// RFC 8032 §5.1.7: S (little-endian) must be below L.
    private static func isBelowOrder(_ s: [UInt8]) -> Bool {
        for i in stride(from: 31, through: 0, by: -1) where s[i] != order[i] {
            return s[i] < order[i]
        }
        return false
    }

    /// GF(2^255 − 19) in sixteen 16-bit limbs (TweetNaCl's `gf`), and the
    /// twisted Edwards points in extended coordinates over it.
    private enum Field {
        typealias FE = [Int64]
        typealias Point = [FE]

        static let zero: FE = [Int64](repeating: 0, count: 16)
        static let one: FE = [1] + [Int64](repeating: 0, count: 15)
        static let d: FE = [
            0x78a3, 0x1359, 0x4dca, 0x75eb, 0xd8ab, 0x4141, 0x0a4d, 0x0070, 0xe898, 0x7779, 0x4079, 0x8cc7, 0xfe73, 0x2b6f, 0x6cee, 0x5203
        ]
        static let d2: FE = [
            0xf159, 0x26b2, 0x9b94, 0xebd6, 0xb156, 0x8283, 0x149a, 0x00e0, 0xd130, 0xeef3, 0x80f2, 0x198e, 0xfce7, 0x56df, 0xd9dc, 0x2406
        ]
        static let baseX: FE = [
            0xd51a, 0x8f25, 0x2d60, 0xc956, 0xa7b2, 0x9525, 0xc760, 0x692c, 0xdc5c, 0xfdd6, 0xe231, 0xc0a4, 0x53fe, 0xcd6e, 0x36d3, 0x2169
        ]
        static let baseY: FE = [
            0x6658, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666
        ]
        static let sqrtMinusOne: FE = [
            0xa0b0, 0x4a0e, 0x1b27, 0xc4ee, 0xe478, 0xad2f, 0x1806, 0x2f43, 0xd7a7, 0x3dfb, 0x0099, 0x2b4d, 0xdf0b, 0x4fc1, 0x2480, 0x2b83
        ]

        static func carry(_ o: inout FE) {
            for i in 0..<16 {
                o[i] += 1 << 16
                let c = o[i] >> 16
                if i < 15 {
                    o[i + 1] += c - 1
                } else {
                    o[0] += 38 * (c - 1)
                }
                o[i] -= c << 16
            }
        }

        static func select(_ p: inout FE, _ q: inout FE, _ bit: Int64) {
            let mask = ~(bit - 1)
            for i in 0..<16 {
                let t = mask & (p[i] ^ q[i])
                p[i] ^= t
                q[i] ^= t
            }
        }

        static func packed(_ n: FE) -> [UInt8] {
            var t = n
            carry(&t)
            carry(&t)
            carry(&t)
            var m = zero
            for _ in 0..<2 {
                m[0] = t[0] - 0xffed
                for i in 1..<15 {
                    m[i] = t[i] - 0xffff - ((m[i - 1] >> 16) & 1)
                    m[i - 1] &= 0xffff
                }
                m[15] = t[15] - 0x7fff - ((m[14] >> 16) & 1)
                let b = (m[15] >> 16) & 1
                m[14] &= 0xffff
                select(&t, &m, 1 - b)
            }
            var out = [UInt8](repeating: 0, count: 32)
            for i in 0..<16 {
                out[2 * i] = UInt8(truncatingIfNeeded: t[i])
                out[2 * i + 1] = UInt8(truncatingIfNeeded: t[i] >> 8)
            }
            return out
        }

        static func parity(_ a: FE) -> UInt8 { packed(a)[0] & 1 }

        static func unpacked(_ n: [UInt8]) -> FE {
            var o = zero
            for i in 0..<16 { o[i] = Int64(n[2 * i]) + Int64(n[2 * i + 1]) << 8 }
            o[15] &= 0x7fff
            return o
        }

        static func sum(_ a: FE, _ b: FE) -> FE { (0..<16).map { a[$0] + b[$0] } }
        static func difference(_ a: FE, _ b: FE) -> FE { (0..<16).map { a[$0] - b[$0] } }

        static func product(_ a: FE, _ b: FE) -> FE {
            var t = [Int64](repeating: 0, count: 31)
            for i in 0..<16 {
                for j in 0..<16 { t[i + j] += a[i] * b[j] }
            }
            for i in 0..<15 { t[i] += 38 * t[i + 16] }
            var o = Array(t[0..<16])
            carry(&o)
            carry(&o)
            return o
        }

        static func square(_ a: FE) -> FE { product(a, a) }

        static func inverse(_ i: FE) -> FE {
            var c = i
            for a in stride(from: 253, through: 0, by: -1) {
                c = square(c)
                if a != 2 && a != 4 { c = product(c, i) }
            }
            return c
        }

        static func pow2523(_ i: FE) -> FE {
            var c = i
            for a in stride(from: 250, through: 0, by: -1) {
                c = square(c)
                if a != 1 { c = product(c, i) }
            }
            return c
        }

        static func add(_ p: inout Point, _ q: inout Point) {
            let a = product(difference(p[1], p[0]), difference(q[1], q[0]))
            let b = product(sum(p[0], p[1]), sum(q[0], q[1]))
            let c = product(product(p[3], q[3]), d2)
            var dd = product(p[2], q[2])
            dd = sum(dd, dd)
            let e = difference(b, a)
            let f = difference(dd, c)
            let g = sum(dd, c)
            let h = sum(b, a)
            p[0] = product(e, f)
            p[1] = product(h, g)
            p[2] = product(g, f)
            p[3] = product(e, h)
        }

        static func swap(_ p: inout Point, _ q: inout Point, _ bit: Int64) {
            for i in 0..<4 { select(&p[i], &q[i], bit) }
        }

        static func pack(_ p: Point) -> [UInt8] {
            let zi = inverse(p[2])
            let tx = product(p[0], zi)
            let ty = product(p[1], zi)
            var r = packed(ty)
            r[31] ^= parity(tx) << 7
            return r
        }

        /// `s` (32 bytes, little-endian) times `q`.
        static func scalarMult(_ q: inout Point, _ s: [UInt8]) -> Point {
            var p: Point = [zero, one, one, zero]
            for i in stride(from: 255, through: 0, by: -1) {
                let bit = Int64((s[i / 8] >> UInt8(i & 7)) & 1)
                swap(&p, &q, bit)
                add(&q, &p)
                var pp = p
                add(&p, &pp)
                swap(&p, &q, bit)
            }
            return p
        }

        static func scalarBase(_ s: [UInt8]) -> Point {
            var q: Point = [baseX, baseY, one, product(baseX, baseY)]
            return scalarMult(&q, s)
        }

        /// A 64-byte little-endian number modulo L (TweetNaCl's `reduce`).
        static func reduced(_ r: [UInt8]) -> [UInt8] {
            var x = r.map { Int64($0) }
            let l = order.map { Int64($0) }
            for i in stride(from: 63, through: 32, by: -1) {
                var c: Int64 = 0
                var j = i - 32
                while j < i - 12 {
                    x[j] += c - 16 * x[i] * l[j - (i - 32)]
                    c = (x[j] + 128) >> 8
                    x[j] -= c << 8
                    j += 1
                }
                x[j] += c
                x[i] = 0
            }
            var c: Int64 = 0
            for j in 0..<32 {
                x[j] += c - (x[31] >> 4) * l[j]
                c = x[j] >> 8
                x[j] &= 255
            }
            for j in 0..<32 { x[j] -= c * l[j] }
            var out = [UInt8](repeating: 0, count: 32)
            for i in 0..<32 {
                x[i + 1] += x[i] >> 8
                out[i] = UInt8(truncatingIfNeeded: x[i] & 255)
            }
            return out
        }

        /// The point −A for the encoded public key A, or `nil` when it is
        /// not a canonical encoding of a curve point (RFC 8032 §5.1.3).
        static func unpackNegated(_ key: [UInt8]) -> Point? {
            var masked = key
            masked[31] &= 0x7f
            let y = unpacked(key)
            guard packed(y) == masked else { return nil }
            let z = one
            var num = square(y)
            var den = product(num, d)
            num = difference(num, z)
            den = sum(z, den)
            let den2 = square(den)
            let den4 = square(den2)
            let den6 = product(den4, den2)
            var t = product(product(den6, num), den)
            t = pow2523(t)
            t = product(product(product(t, num), den), den)
            var x = product(t, den)
            var check = product(square(x), den)
            if packed(check) != packed(num) { x = product(x, sqrtMinusOne) }
            check = product(square(x), den)
            guard packed(check) == packed(num) else { return nil }
            let sign = key[31] >> 7
            if packed(x) == packed(zero) && sign == 1 { return nil }
            if parity(x) == sign { x = difference(zero, x) }
            return [x, y, z, product(x, y)]
        }
    }
}
