/// `atan2` and `asin` for `Float` built only from `+ - * /` and
/// `squareRoot()`, which IEEE 754 rounds the same way everywhere, so a model
/// recipe that uses them gives bit-identical vertices on Linux (glibc), iOS
/// (Darwin libm) and Android (bionic).
///
/// Decision 1103 (Android Spike 1): bionic's `atan2f` and `asinf` differ from
/// glibc's in the last bit for some inputs, which changed all 18 EMU3000
/// meshes under the model hash lock (`ANDROID_PORT_STUDY_2026-11.md` §4.2).
/// The polynomials are the single-precision Cephes ones (`atanf.c`,
/// `asinf.c`, Stephen L. Moshier, free to use), accurate to about 2 ulp over
/// the whole range; that is far below anything a mesh can show.
///
/// Use these in model recipes whose output is hash-locked. Camera, lighting
/// and other run-time code may keep using the C library.
public enum Map3DPortableMath {
    /// `atan(x)` for any finite `x`, in `-π/2 ... π/2`.
    public static func atan(_ x: Float) -> Float {
        let sign: Float = x < 0 ? -1 : 1
        var x = x < 0 ? -x : x
        var y: Float
        if x > 2.414213562373095 {         // tan(3π/8)
            y = .pi / 2
            x = -1 / x
        } else if x > 0.4142135623730950 { // tan(π/8)
            y = .pi / 4
            x = (x - 1) / (x + 1)
        } else {
            y = 0
        }
        let z = x * x
        let p: Float = ((8.05374449538e-2 * z - 1.38776856032e-1) * z
                        + 1.99777106478e-1) * z - 3.33329491539e-1
        y = y + (p * z * x + x)
        return sign * y
    }

    /// `atan2(y, x)` in `-π ... π`, with the C library's conventions for
    /// zeros (`atan2(0, -1) == π`, `atan2(±1, 0) == ±π/2`, `atan2(0, 0) == 0`).
    public static func atan2(_ y: Float, _ x: Float) -> Float {
        if x == 0 {
            if y == 0 { return 0 }
            return y < 0 ? -.pi / 2 : .pi / 2
        }
        if y == 0 {
            return x < 0 ? .pi : 0
        }
        let base = atan(y / x)
        if x > 0 { return base }
        return y < 0 ? base - .pi : base + .pi
    }

    /// `asin(x)` for `x` in `-1 ... 1` (clamped outside it).
    public static func asin(_ x: Float) -> Float {
        let sign: Float = x < 0 ? -1 : 1
        let a = min(x < 0 ? -x : x, 1)
        if a < 1.0e-4 { return sign * a }
        var t: Float, z: Float
        let wide = a > 0.5
        if wide {
            z = 0.5 * (1 - a)
            t = z.squareRoot()
        } else {
            z = a * a
            t = a
        }
        var r: Float = (((4.2163199048e-2 * z + 2.4181311049e-2) * z
                         + 4.5470025998e-2) * z + 7.4953002686e-2) * z
                         + 1.6666752422e-1
        r = r * z * t + t
        if wide {
            r = .pi / 2 - (r + r)
        }
        return sign * r
    }
}
