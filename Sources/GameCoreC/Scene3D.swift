import GameCore
import Map3DTrackLayout

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// Decision 1184 (Android Spike 3): compact 3D scene bridge for Google
// Filament, using only GameCore and C math (no full Foundation / ICU) so
// `libGameCoreC.so` stays lean (~24 MB per ABI).
//
// Coordinate space matches `Map3DScene` (ARCHITECTURE decision 229): right-
// handed metres, x east, y up, z south, relative to the scene origin (station
// 0 — Taipei Main Station on the demo save — or the map centre).

/// How many floats ``rg_world_trains_3d`` writes per train: id, x, y, z,
/// yaw (radians, +X east toward +Z south), state, cars, carPitch (metres).
public let train3DStride = 8

/// Procedural surface class encoded in `RGVertex3D.meta` byte 0 (`custom0.x`
/// in `Android/materials/map3d_vertex.mat`). Keep numeric values aligned with
/// `SURF_*` constants in `map3d_vertex.mat`.
public enum RGVertexSurface: UInt8, Sendable {
    case plain = 0
    case water = 1
    case road = 2
    case nightLit = 3
    case glowing = 4
    case floodlit = 5
    case curtainGlass = 6
    case floorLines = 7
    case roofTiles = 8
    case towerGlass = 9
    case urbanFloorWall = 10
    case urbanCurtainWall = 11
    case trainGlass = 12
    case trainBody = 13
    case concrete = 14
    /// Decision 1702: a lit passenger window (`Map3DVertex.trainGlassLit`,
    /// `transparentGlassLit`), warm at night; `trainGlass` (12) stays dark.
    case trainGlassLit = 15
    /// Decision 1702: road paint (`Map3DVertex.roadMarking`).
    case roadMarking = 16
    /// Decision 1702: winter ice (`Map3DVertex.ice`).
    case ice = 17
}

/// Decision 1982: what repeats along a track bed's top, in `RGVertex3D.meta`
/// byte 2 (`custom0.z` in `map3d_vertex.mat`, `Map3DSpeedSense.TrackBeat` on
/// iOS). Such a face's `u` is the metres along its track and its `v` the metres
/// across; every other face is ``none`` and keeps its own.
public enum RGTrackBeat: UInt8, Sendable {
    case none = 0
    /// Sleepers in ballast, every 0.6 m.
    case sleepers = 1
    /// The joints of a slab or a viaduct's deck, every 5 m.
    case slabs = 2
    /// The rings of a tunnel's lining, every 6 m. The lining is made round the followed
    /// train (`Tunnels3D.kt`); the scene's mesh has the tunnels' mouths (``Scene3DTunnelMouths``).
    case rings = 3
}

/// One Filament-ready vertex: 36 bytes, zero padding, matching `RGVertex3D`
/// in `Sources/GameCoreJNI/include/GameCoreC.h`.
/// - offset  0 (12 B): `x, y, z` (`FLOAT3`) — metres (x east, y up, z south)
/// - offset 12 ( 8 B): `tx, ty, tz, tw` (`SHORT4` normalized) — tangent-frame
///   quaternion whose Z column is the outward unit normal
/// - offset 20 ( 4 B): `color` (`UBYTE4` normalized) — RGBA8 sRGB (R low byte)
/// - offset 24 ( 8 B): `u, v` (`FLOAT2`) — surface coordinates in metres
/// - offset 32 ( 4 B): `meta` (`UBYTE4` normalized) — `(surface, seed, param, flags)`
@frozen
public struct RGVertex3D: Equatable, Sendable {
    public var x: Float
    public var y: Float
    public var z: Float
    public var tx: Int16
    public var ty: Int16
    public var tz: Int16
    public var tw: Int16
    public var color: UInt32
    public var u: Float
    public var v: Float
    public var meta: UInt32

    public static func packMeta(
        surface: RGVertexSurface,
        seed: UInt8 = 0,
        param: UInt8 = 0,
        flags: UInt8 = 0
    ) -> UInt32 {
        UInt32(surface.rawValue) | (UInt32(seed) << 8) | (UInt32(param) << 16) | (UInt32(flags) << 24)
    }

    public var surface: RGVertexSurface? {
        RGVertexSurface(rawValue: UInt8(truncatingIfNeeded: meta & 0xFF))
    }

    public init(
        x: Float, y: Float, z: Float,
        tx: Int16, ty: Int16, tz: Int16, tw: Int16,
        color: UInt32,
        u: Float = 0, v: Float = 0, meta: UInt32 = 0
    ) {
        self.x = x
        self.y = y
        self.z = z
        self.tx = tx
        self.ty = ty
        self.tz = tz
        self.tw = tw
        self.color = color
        self.u = u
        self.v = v
        self.meta = meta
    }
}

/// Encodes a surface normal into Filament's `TANGENTS` `SHORT4` normalized
/// quaternion `(tx, ty, tz, tw)` so rotating `(0, 0, 1)` by the quaternion
/// reproduces the unit normal `(nx, ny, nz)`.
public func encodeTangentQuaternion(nx: Float, ny: Float, nz: Float) -> (tx: Int16, ty: Int16, tz: Int16, tw: Int16) {
    let len = (nx * nx + ny * ny + nz * nz).squareRoot()
    let ux: Float, uy: Float, uz: Float
    if len > 1e-6 {
        ux = nx / len
        uy = ny / len
        uz = nz / len
    } else {
        ux = 0
        uy = 1
        uz = 0
    }
    let qx: Float, qy: Float, qz: Float, qw: Float
    if uz > -0.9999 {
        let s = 1.0 / (2.0 * (1.0 + uz)).squareRoot()
        qx = -uy * s
        qy = ux * s
        qz = 0
        qw = (1.0 + uz) * s
    } else {
        qx = 1
        qy = 0
        qz = 0
        qw = 0
    }
    func quantize(_ v: Float) -> Int16 {
        let scaled = (v * 32767.0).rounded()
        if scaled >= 32767.0 { return 32767 }
        if scaled <= -32767.0 { return -32767 }
        return Int16(scaled)
    }
    return (quantize(qx), quantize(qy), quantize(qz), quantize(qw))
}

/// Decodes the unit normal (column 2 of the rotation matrix) from a Filament
/// tangent quaternion, for unit tests.
public func decodeTangentNormal(tx: Int16, ty: Int16, tz: Int16, tw: Int16) -> (nx: Float, ny: Float, nz: Float) {
    let x = Float(tx) / 32767.0
    let y = Float(ty) / 32767.0
    let z = Float(tz) / 32767.0
    let w = Float(tw) / 32767.0
    return (
        2.0 * (x * z + w * y),
        2.0 * (y * z - w * x),
        1.0 - 2.0 * (x * x + y * y)
    )
}

/// Exact `Map3DPalette` ("F 台灣版＋") RGBA8 colours (red in the low byte).
enum Scene3DPalette {
    static func rgb(_ hex: UInt32) -> UInt32 {
        let r = (hex >> 16) & 0xFF
        let g = (hex >> 8) & 0xFF
        let b = hex & 0xFF
        return r | (g << 8) | (b << 16) | 0xFF00_0000
    }

    static let ground = rgb(0xECEEF6)
    static let yard = rgb(0xDEEACF)
    static let paved = rgb(0xE4E3DF)
    static let forestFloor = rgb(0xD4E8DA)
    static let water = rgb(0x86D3E3)
    static let park = rgb(0xC8DFC0)
    static let ballast = rgb(0x7E786D)
    static let embankment = rgb(0x9DB07E)
    static let rail = rgb(0x6E7379)
    static let railTop = rgb(0xC9CED4)
    static let concrete = rgb(0xCFCBC2)
    static let parapet = rgb(0xDDD9D0)
    static let pier = rgb(0xB8B5AE)
    static let platform = rgb(0xDCD6C8)
    static let platformEdge = rgb(0xF2C94C)
    static let canopy = rgb(0x2F6DB5)
    static let steel = rgb(0x8A9099)
    static let cityRoof = rgb(0xBABDC8)
    static let terrazzo = rgb(0xE3DCCB)
    static let redBrick = rgb(0xB07A62)
    static let cream = rgb(0xF2EAD8)
    static let paleWarm = rgb(0xEDE6D8)
    static let paleBlue = rgb(0xDCE5EE)
    static let paleTerracotta = rgb(0xE2C4B6)
    static let windowBand = rgb(0xB8CEDC)
    static let roadAsphalt = rgb(0xD5D8E2)
    static let noiseBarrier = rgb(0xC2BEB5)
    static let noiseBarrierRib = rgb(0xA19E96)
    static let portal = rgb(0x8B9096)
}

/// Cached static 3D scene mesh built from a `GameWorld`.
public struct Scene3DMesh: Sendable {
    public var vertices: [RGVertex3D] = []
    public var indices: [UInt32] = []

    public init() {}

    mutating func addTri(
        _ ax: Float, _ ay: Float, _ az: Float,
        _ bx: Float, _ by: Float, _ bz: Float,
        _ cx: Float, _ cy: Float, _ cz: Float,
        color: UInt32,
        u0: Float = 0, v0: Float = 0,
        u1: Float = 0, v1: Float = 0,
        u2: Float = 0, v2: Float = 0,
        meta: UInt32 = 0
    ) {
        let e1x = bx - ax, e1y = by - ay, e1z = bz - az
        let e2x = cx - ax, e2y = cy - ay, e2z = cz - az
        let nx = e1y * e2z - e1z * e2y
        let ny = e1z * e2x - e1x * e2z
        let nz = e1x * e2y - e1y * e2x
        let lenSq = nx * nx + ny * ny + nz * nz
        guard lenSq > 1e-10 else { return }
        let q = encodeTangentQuaternion(nx: nx, ny: ny, nz: nz)
        let base = UInt32(vertices.count)
        vertices.append(RGVertex3D(x: ax, y: ay, z: az, tx: q.tx, ty: q.ty, tz: q.tz, tw: q.tw, color: color, u: u0, v: v0, meta: meta))
        vertices.append(RGVertex3D(x: bx, y: by, z: bz, tx: q.tx, ty: q.ty, tz: q.tz, tw: q.tw, color: color, u: u1, v: v1, meta: meta))
        vertices.append(RGVertex3D(x: cx, y: cy, z: cz, tx: q.tx, ty: q.ty, tz: q.tz, tw: q.tw, color: color, u: u2, v: v2, meta: meta))
        indices.append(base)
        indices.append(base + 1)
        indices.append(base + 2)
    }

    /// Counter-clockwise quad (a, b, c, d) seen from outside.
    mutating func addQuad(
        _ ax: Float, _ ay: Float, _ az: Float,
        _ bx: Float, _ by: Float, _ bz: Float,
        _ cx: Float, _ cy: Float, _ cz: Float,
        _ dx: Float, _ dy: Float, _ dz: Float,
        color: UInt32,
        u0: Float = 0, v0: Float = 0,
        u1: Float = 0, v1: Float = 0,
        u2: Float = 0, v2: Float = 0,
        u3: Float = 0, v3: Float = 0,
        meta: UInt32 = 0
    ) {
        let e1x = bx - ax, e1y = by - ay, e1z = bz - az
        let e2x = cx - ax, e2y = cy - ay, e2z = cz - az
        let nx = e1y * e2z - e1z * e2y
        let ny = e1z * e2x - e1x * e2z
        let nz = e1x * e2y - e1y * e2x
        let lenSq = nx * nx + ny * ny + nz * nz
        guard lenSq > 1e-10 else { return }
        let q = encodeTangentQuaternion(nx: nx, ny: ny, nz: nz)
        let base = UInt32(vertices.count)
        vertices.append(RGVertex3D(x: ax, y: ay, z: az, tx: q.tx, ty: q.ty, tz: q.tz, tw: q.tw, color: color, u: u0, v: v0, meta: meta))
        vertices.append(RGVertex3D(x: bx, y: by, z: bz, tx: q.tx, ty: q.ty, tz: q.tz, tw: q.tw, color: color, u: u1, v: v1, meta: meta))
        vertices.append(RGVertex3D(x: cx, y: cy, z: cz, tx: q.tx, ty: q.ty, tz: q.tz, tw: q.tw, color: color, u: u2, v: v2, meta: meta))
        vertices.append(RGVertex3D(x: dx, y: dy, z: dz, tx: q.tx, ty: q.ty, tz: q.tz, tw: q.tw, color: color, u: u3, v: v3, meta: meta))
        indices.append(base)
        indices.append(base + 1)
        indices.append(base + 2)
        indices.append(base)
        indices.append(base + 2)
        indices.append(base + 3)
    }

    /// Decision 2512: a square of the ground, counter-clockwise from above, each
    /// corner lit as facing its own `way`; laid out as ``addQuad`` lays one.
    mutating func addGroundQuad(
        _ ax: Float, _ ay: Float, _ az: Float,
        _ bx: Float, _ by: Float, _ bz: Float,
        _ cx: Float, _ cy: Float, _ cz: Float,
        _ dx: Float, _ dy: Float, _ dz: Float,
        ways: (Tangent, Tangent, Tangent, Tangent), color: UInt32, meta: UInt32
    ) {
        let base = UInt32(vertices.count)
        for (x, y, z, q) in [(ax, ay, az, ways.0), (bx, by, bz, ways.1), (cx, cy, cz, ways.2), (dx, dy, dz, ways.3)] {
            vertices.append(RGVertex3D(x: x, y: y, z: z, tx: q.tx, ty: q.ty, tz: q.tz, tw: q.tw, color: color, u: x, v: z, meta: meta))
        }
        indices += [base, base + 1, base + 2, base, base + 2, base + 3]
    }

    typealias Tangent = (tx: Int16, ty: Int16, tz: Int16, tw: Int16)

    /// Axis-aligned box from `y0` to `y1`, rotated by `yaw` (0 = axis-aligned),
    /// with separate roof and wall colours, procedural surface tags, and per-wall
    /// metre UVs (`u` along wall width, `v` height from `y0`).
    mutating func addBox(
        cx: Float, cz: Float, halfW: Float, halfD: Float,
        y0: Float, y1: Float, yaw: Float = 0,
        wallColor: UInt32, roofColor: UInt32,
        wallSurface: RGVertexSurface = .plain,
        roofSurface: RGVertexSurface = .plain,
        seed: UInt8 = 0
    ) {
        let c = cos(yaw), s = sin(yaw)
        func pt(_ lx: Float, _ lz: Float) -> (Float, Float) {
            (cx + lx * c - lz * s, cz + lx * s + lz * c)
        }
        // Corners in XZ: 0=(-w,-d) NW, 1=(+w,-d) NE, 2=(+w,+d) SE, 3=(-w,+d) SW
        // In right-handed (x east, y up, z south), top face CCW looking from +Y is 0 -> 3 -> 2 -> 1.
        let p0 = pt(-halfW, -halfD)
        let p1 = pt(halfW, -halfD)
        let p2 = pt(halfW, halfD)
        let p3 = pt(-halfW, halfD)
        let h = max(0, y1 - y0)
        let w = 2 * halfW
        let d = 2 * halfD
        let roofMeta = RGVertex3D.packMeta(surface: roofSurface, seed: seed)
        let wallMeta = RGVertex3D.packMeta(surface: wallSurface, seed: seed)
        // Top (+Y)
        addQuad(p0.0, y1, p0.1, p3.0, y1, p3.1, p2.0, y1, p2.1, p1.0, y1, p1.1, color: roofColor,
                u0: p0.0, v0: p0.1, u1: p3.0, v1: p3.1, u2: p2.0, v2: p2.1, u3: p1.0, v3: p1.1, meta: roofMeta)
        // North (-Z): 1 -> 0 -> 0top -> 1top (CCW seen from -Z, outward normal -Z)
        addQuad(p1.0, y0, p1.1, p0.0, y0, p0.1, p0.0, y1, p0.1, p1.0, y1, p1.1, color: wallColor,
                u0: 0, v0: 0, u1: w, v1: 0, u2: w, v2: h, u3: 0, v3: h, meta: wallMeta)
        // East (+X): 2 -> 1 -> 1top -> 2top (CCW seen from +X, outward normal +X)
        addQuad(p2.0, y0, p2.1, p1.0, y0, p1.1, p1.0, y1, p1.1, p2.0, y1, p2.1, color: wallColor,
                u0: 0, v0: 0, u1: d, v1: 0, u2: d, v2: h, u3: 0, v3: h, meta: wallMeta)
        // South (+Z): 3 -> 2 -> 2top -> 3top (CCW seen from +Z, outward normal +Z)
        addQuad(p3.0, y0, p3.1, p2.0, y0, p2.1, p2.0, y1, p2.1, p3.0, y1, p3.1, color: wallColor,
                u0: 0, v0: 0, u1: w, v1: 0, u2: w, v2: h, u3: 0, v3: h, meta: wallMeta)
        // West (-X): 0 -> 3 -> 3top -> 0top (CCW seen from -X, outward normal -X)
        addQuad(p0.0, y0, p0.1, p3.0, y0, p3.1, p3.0, y1, p3.1, p0.0, y1, p0.1, color: wallColor,
                u0: 0, v0: 0, u1: d, v1: 0, u2: d, v2: h, u3: 0, v3: h, meta: wallMeta)
    }

    /// Extruded beam along a 3D segment `(ax,ay,az) -> (bx,by,bz)` with flat
    /// top at `yTop` and bottom at `yBot` and total width `width`. With a
    /// `topBeat`, `along` is how many metres along the track it starts.
    mutating func addBeam(
        ax: Float, az: Float, ayTop: Float, ayBot: Float,
        bx: Float, bz: Float, byTop: Float, byBot: Float,
        halfWidth: Float, topColor: UInt32, sideColor: UInt32,
        topSurface: RGVertexSurface = .plain, sideSurface: RGVertexSurface = .plain,
        topBeat: RGTrackBeat = .none, along: Float = 0
    ) {
        let dx = bx - ax, dz = bz - az
        let segLen = (dx * dx + dz * dz).squareRoot()
        guard segLen > 0.05 else { return }
        // Right vector in XZ (x east, z south): forward (dx, dz) -> right (-dz, dx) / len
        let rx = -dz / segLen * halfWidth
        let rz = dx / segLen * halfWidth

        let alx = ax - rx, alz = az - rz
        let arx = ax + rx, arz = az + rz
        let blx = bx - rx, blz = bz - rz
        let brx = bx + rx, brz = bz + rz

        let topMeta = RGVertex3D.packMeta(surface: topSurface, param: topBeat.rawValue)
        let sideMeta = RGVertex3D.packMeta(surface: sideSurface)

        // Top (+Y): al -> ar -> br -> bl
        if topBeat == .none {
            addQuad(alx, ayTop, alz, arx, ayTop, arz, brx, byTop, brz, blx, byTop, blz, color: topColor,
                    u0: alx, v0: alz, u1: arx, v1: arz, u2: brx, v2: brz, u3: blx, v3: blz, meta: topMeta)
        } else {
            let end = along + segLen
            addQuad(alx, ayTop, alz, arx, ayTop, arz, brx, byTop, brz, blx, byTop, blz, color: topColor,
                    u0: along, v0: -halfWidth, u1: along, v1: halfWidth, u2: end, v2: halfWidth, u3: end, v3: -halfWidth, meta: topMeta)
        }
        // Right side (+R): arBot -> brBot -> brTop -> arTop
        addQuad(arx, ayBot, arz, brx, byBot, brz, brx, byTop, brz, arx, ayTop, arz, color: sideColor,
                u0: 0, v0: 0, u1: segLen, v1: 0, u2: segLen, v2: max(0, byTop - byBot), u3: 0, v3: max(0, ayTop - ayBot), meta: sideMeta)
        // Left side (-R): blBot -> alBot -> alTop -> blTop
        addQuad(blx, byBot, blz, alx, ayBot, alz, alx, ayTop, alz, blx, byTop, blz, color: sideColor,
                u0: 0, v0: 0, u1: segLen, v1: 0, u2: segLen, v2: max(0, ayTop - ayBot), u3: 0, v3: max(0, byTop - byBot), meta: sideMeta)
    }

    /// Decision 1366: variable-width ribbon along precomputed left/right
    /// cross-sections (used for co-structured quad decks, paired girders,
    /// outer barriers, rails, and explicit island/side platform slabs). With a
    /// `topBeat`, the top's `u` is the metres along the middle from the first.
    mutating func addQuadRibbon(
        sections: [(lx: Float, lz: Float, rx: Float, rz: Float, yTop: Float, yBot: Float)],
        topColor: UInt32,
        sideColor: UInt32,
        topSurface: RGVertexSurface = .plain,
        sideSurface: RGVertexSurface = .plain,
        topBeat: RGTrackBeat = .none,
        capStart: Bool = false,
        capEnd: Bool = false,
        capColor: UInt32? = nil
    ) {
        guard sections.count >= 2 else { return }
        let topMeta = RGVertex3D.packMeta(surface: topSurface, param: topBeat.rawValue)
        let sideMeta = RGVertex3D.packMeta(surface: sideSurface)
        func halfWidth(_ s: (lx: Float, lz: Float, rx: Float, rz: Float, yTop: Float, yBot: Float)) -> Float {
            0.5 * ((s.rx - s.lx) * (s.rx - s.lx) + (s.rz - s.lz) * (s.rz - s.lz)).squareRoot()
        }
        var along: Float = 0
        for idx in 0..<(sections.count - 1) {
            let a = sections[idx]
            let b = sections[idx + 1]
            let midAx = 0.5 * (a.lx + a.rx), midAz = 0.5 * (a.lz + a.rz)
            let midBx = 0.5 * (b.lx + b.rx), midBz = 0.5 * (b.lz + b.rz)
            let segLen = ((midBx - midAx) * (midBx - midAx) + (midBz - midAz) * (midBz - midAz)).squareRoot()
            guard segLen > 1e-4 else { continue }
            // Top (+Y): al -> ar -> br -> bl
            if topBeat == .none {
                addQuad(
                    a.lx, a.yTop, a.lz,
                    a.rx, a.yTop, a.rz,
                    b.rx, b.yTop, b.rz,
                    b.lx, b.yTop, b.lz,
                    color: topColor,
                    u0: a.lx, v0: a.lz, u1: a.rx, v1: a.rz, u2: b.rx, v2: b.rz, u3: b.lx, v3: b.lz,
                    meta: topMeta
                )
            } else {
                let start = along, halfA = halfWidth(a), halfB = halfWidth(b)
                along += segLen
                addQuad(
                    a.lx, a.yTop, a.lz,
                    a.rx, a.yTop, a.rz,
                    b.rx, b.yTop, b.rz,
                    b.lx, b.yTop, b.lz,
                    color: topColor,
                    u0: start, v0: -halfA, u1: start, v1: halfA, u2: along, v2: halfB, u3: along, v3: -halfB,
                    meta: topMeta
                )
            }
            // Right side (+R): arBot -> brBot -> brTop -> arTop
            if a.yTop - a.yBot > 1e-4 || b.yTop - b.yBot > 1e-4 {
                addQuad(
                    a.rx, a.yBot, a.rz,
                    b.rx, b.yBot, b.rz,
                    b.rx, b.yTop, b.rz,
                    a.rx, a.yTop, a.rz,
                    color: sideColor,
                    u0: 0, v0: 0, u1: segLen, v1: 0, u2: segLen, v2: max(0, b.yTop - b.yBot), u3: 0, v3: max(0, a.yTop - a.yBot),
                    meta: sideMeta
                )
                // Left side (-R): blBot -> alBot -> alTop -> blTop
                addQuad(
                    b.lx, b.yBot, b.lz,
                    a.lx, a.yBot, a.lz,
                    a.lx, a.yTop, a.lz,
                    b.lx, b.yTop, b.lz,
                    color: sideColor,
                    u0: 0, v0: 0, u1: segLen, v1: 0, u2: segLen, v2: max(0, a.yTop - a.yBot), u3: 0, v3: max(0, b.yTop - b.yBot),
                    meta: sideMeta
                )
            }
        }
        let endColor = capColor ?? sideColor
        if capStart, let first = sections.first, first.yTop - first.yBot > 1e-4 {
            let w = ((first.rx - first.lx) * (first.rx - first.lx) + (first.rz - first.lz) * (first.rz - first.lz)).squareRoot()
            addQuad(
                first.lx, first.yBot, first.lz,
                first.rx, first.yBot, first.rz,
                first.rx, first.yTop, first.rz,
                first.lx, first.yTop, first.lz,
                color: endColor,
                u0: 0, v0: 0, u1: w, v1: 0, u2: w, v2: first.yTop - first.yBot, u3: 0, v3: first.yTop - first.yBot,
                meta: sideMeta
            )
        }
        if capEnd, let last = sections.last, last.yTop - last.yBot > 1e-4 {
            let w = ((last.rx - last.lx) * (last.rx - last.lx) + (last.rz - last.lz) * (last.rz - last.lz)).squareRoot()
            addQuad(
                last.rx, last.yBot, last.rz,
                last.lx, last.yBot, last.lz,
                last.lx, last.yTop, last.lz,
                last.rx, last.yTop, last.rz,
                color: endColor,
                u0: 0, v0: 0, u1: w, v1: 0, u2: w, v2: last.yTop - last.yBot, u3: 0, v3: last.yTop - last.yBot,
                meta: sideMeta
            )
        }
    }

    /// Extrudes a uniform or variable-width ribbon along a 3D polyline.
    mutating func addPolylineRibbon(
        along line: [QuadSceneVec3],
        widths: [Float],
        offsets: [Float],
        topLift: Float,
        bottomLift: Float,
        topColor: UInt32,
        sideColor: UInt32,
        topSurface: RGVertexSurface = .plain,
        sideSurface: RGVertexSurface = .plain,
        topBeat: RGTrackBeat = .none,
        capStart: Bool = false,
        capEnd: Bool = false,
        capColor: UInt32? = nil
    ) {
        guard line.count >= 2, widths.count == line.count, offsets.count == line.count else { return }
        var sections: [(lx: Float, lz: Float, rx: Float, rz: Float, yTop: Float, yBot: Float)] = []
        sections.reserveCapacity(line.count)
        for idx in line.indices {
            let dir: QuadSceneVec3
            if idx == 0 {
                dir = (line[1] - line[0]).normalizedHorizontal ?? QuadSceneVec3(1, 0, 0)
            } else if idx == line.count - 1 {
                dir = (line[idx] - line[idx - 1]).normalizedHorizontal ?? QuadSceneVec3(1, 0, 0)
            } else {
                let d0 = (line[idx] - line[idx - 1]).normalizedHorizontal ?? QuadSceneVec3(1, 0, 0)
                let d1 = (line[idx + 1] - line[idx]).normalizedHorizontal ?? d0
                dir = (d0 + d1).normalizedHorizontal ?? d1
            }
            let right = dir.horizontalRight
            let pt = line[idx]
            let halfW = widths[idx] * 0.5
            let off = offsets[idx]
            let leftOff = off - halfW
            let rightOff = off + halfW
            sections.append((
                lx: pt.x + right.x * leftOff,
                lz: pt.z + right.z * leftOff,
                rx: pt.x + right.x * rightOff,
                rz: pt.z + right.z * rightOff,
                yTop: pt.y + topLift,
                yBot: pt.y + bottomLift
            ))
        }
        addQuadRibbon(
            sections: sections,
            topColor: topColor,
            sideColor: sideColor,
            topSurface: topSurface,
            sideSurface: sideSurface,
            topBeat: topBeat,
            capStart: capStart,
            capEnd: capEnd,
            capColor: capColor
        )
    }

    mutating func addPolylineRibbon(
        along line: [QuadSceneVec3],
        width: Float,
        offset: Float = 0,
        topLift: Float,
        bottomLift: Float,
        topColor: UInt32,
        sideColor: UInt32,
        topSurface: RGVertexSurface = .plain,
        sideSurface: RGVertexSurface = .plain,
        topBeat: RGTrackBeat = .none,
        capStart: Bool = false,
        capEnd: Bool = false,
        capColor: UInt32? = nil
    ) {
        addPolylineRibbon(
            along: line,
            widths: Array(repeating: width, count: line.count),
            offsets: Array(repeating: offset, count: line.count),
            topLift: topLift,
            bottomLift: bottomLift,
            topColor: topColor,
            sideColor: sideColor,
            topSurface: topSurface,
            sideSurface: sideSurface,
            topBeat: topBeat,
            capStart: capStart,
            capEnd: capEnd,
            capColor: capColor
        )
    }
}

/// Builds a compact, Filament-ready 3D Taipei & railway corridor mesh directly
/// from `GameWorld` (terrain, viaducts, piers, rails, stations, urban blocks).
public enum Scene3DBuilder {
    static let unitsPerMetre = Double(WorldCoordinate.unitsPerMetre)
    static let railLift: Float = 0.85

    public static func sceneOrigin(of world: GameWorld) -> (x: Double, y: Double) {
        if let first = world.stations.first {
            return (Double(first.point.x), Double(first.point.y))
        }
        // Keep fresh Taipei-Taoyuan games aligned with Taipei Main Station (x=0, z=0)
        // so bundled Taipei 3D landmarks match newly built rail lines immediately.
        if let frame = WorldFrame(world: world),
           (120.5...122.2).contains(frame.anchorLongitude),
           (24.5...25.6).contains(frame.anchorLatitude) {
            let taipeiMain = frame.planPoint(latitude: 25.048545, longitude: 121.514122)
            if world.bounds.contains(taipeiMain) {
                return (Double(taipeiMain.x), Double(taipeiMain.y))
            }
        }
        return (Double(world.bounds.width) / 2.0, Double(world.bounds.height) / 2.0)
    }

    static func isTaipeiWorld(_ world: GameWorld) -> Bool {
        guard let frame = WorldFrame(world: world) else { return false }
        return (120.5...122.2).contains(frame.anchorLongitude)
            && (24.5...25.6).contains(frame.anchorLatitude)
    }

    static func groundHeightMetres(world: GameWorld, worldX: Double, worldY: Double) -> Float {
        let px = Int64(worldX.rounded())
        let py = Int64(worldY.rounded())
        guard px >= 0, py >= 0, let raw = world.ground.height(at: PlanPoint(x: px, y: py)) else {
            return 6.0
        }
        return Float(Double(raw) / unitsPerMetre)
    }

    /// Ground elevation for quad-track worlds matching `Map3DScene`: flat 0 m
    /// when `world.ground` is unmapped, else the exact mapped terrain height.
    static func quadGroundHeightMetres(world: GameWorld, worldX: Double, worldY: Double) -> Float {
        guard world.ground.isMapped else { return 0.0 }
        let px = Int64(worldX.rounded())
        let py = Int64(worldY.rounded())
        guard px >= 0, py >= 0, let raw = world.ground.height(at: PlanPoint(x: px, y: py)) else {
            return 0.0
        }
        return Float(Double(raw) / unitsPerMetre)
    }

    /// Approximate centre X of the Tamsui River channel west of Taipei Main
    /// Station (scene metres, x east, z south).
    static func tamsuiRiverCenterX(atZ z: Float) -> Float {
        // Flows roughly SSW -> NNE around x = -1480 m at z = 0 (Zhongxiao Bridge).
        -1480.0 + z * 0.14 + sin(z * 0.00055) * 140.0
    }

    static func isInRiver(x: Float, z: Float) -> Bool {
        guard x > -2400 && x < -700 && z > -6000 && z < 6000 else { return false }
        let center = tamsuiRiverCenterX(atZ: z)
        return abs(x - center) < 235.0
    }

    static func isInTaipeiPark(x: Float, z: Float) -> Bool {
        // 228 Peace Park (~(-50, +720)), CKS Liberty Square (~(560, +1540)), Daan Park (~(2200, +1850)), Riverside parks
        let in228 = x > -260 && x < 240 && z > 520 && z < 960
        let inLiberty = x > 260 && x < 980 && z > 1220 && z < 1840
        let inDaan = x > 1800 && x < 2550 && z > 1450 && z < 2350
        let riverC = tamsuiRiverCenterX(atZ: z)
        let inRiverside = abs(x - riverC) >= 235.0 && abs(x - riverC) < 350.0 && z > -5000 && z < 5000
        return in228 || inLiberty || inDaan || inRiverside
    }

    /// Deterministic integer hash (no Foundation RNG needed).
    static func hash2D(_ ix: Int, _ iz: Int, salt: UInt64 = 0) -> UInt64 {
        var h = UInt64(bitPattern: Int64(ix)) &* 0x9E37_79B9_7F4A_7C15
        h ^= UInt64(bitPattern: Int64(iz)) &* 0xBF58_476D_1CE4_E5B9
        h ^= salt &* 0x94D0_49BB_1331_11EB
        h ^= h >> 30
        h &*= 0xBF58_476D_1CE4_E5B9
        h ^= h >> 27
        h &*= 0x94D0_49BB_1331_11EB
        return h ^ (h >> 31)
    }

    /// Builds the 3D scene mesh centred near `(centerX, centerZ)` with detail
    /// within `radiusMetres` (clamped to `[500, 12000]`). Decision 2289: the
    /// stations under `stationLandmarks` keep what those leave them.
    /// Decision 2349: its curves lean as `cant` says, worked out from
    /// `world` without one. Decision 2461: its tunnels open as `tunnels` says,
    /// likewise. Decision 2606: counted from `origin`, or from
    /// ``sceneOrigin(of:)`` without one: a world behind a handle keeps the
    /// origin it was opened with, which its trains, stations and tunnels are
    /// counted from too, when its first station is built.
    public static func build(world: GameWorld, centerX: Float, centerZ: Float, radiusMetres: Float,
                             origin given: (x: Double, y: Double)? = nil,
                             stationLandmarks: [StationLandmarkSite] = [], cant: Map3DTrackCantField? = nil,
                             tunnels: Scene3DTunnelNetwork? = nil) -> Scene3DMesh {
        let origin = given ?? sceneOrigin(of: world)
        let radius = max(500.0, min(12_000.0, radiusMetres))
        var mesh = Scene3DMesh()
        mesh.vertices.reserveCapacity(90_000)
        mesh.indices.reserveCapacity(140_000)

        let quadSpecs = QuadSceneLayoutRegistry.activeSpecs(in: world)
        let applyTaipeiDecor = isTaipeiWorld(world)
        let isTaipeiFocus = (centerX * centerX + centerZ * centerZ) < 7_000.0 * 7_000.0

        // 1. Terrain mesh: crisp 120 m grid over active region + wide horizon skirt.
        let terrain = addTerrain(
            world: world, origin: origin, centerX: centerX, centerZ: centerZ, radius: radius,
            applyTaipeiDecor: applyTaipeiDecor, mesh: &mesh
        )

        // 2. Major Taipei avenues & riverside boulevards (ground ribbons).
        //    Suppressed on non-Taipei worlds (decision 1682).
        if isTaipeiFocus && applyTaipeiDecor {
            addTaipeiAvenues(world: world, origin: origin, mesh: &mesh)
        }

        // 3. Real GameCore railway tracks, viaducts, piers, ballast & rails.
        //    Decision 2461: and where their tunnels open, with the ground cut away there.
        let network = tunnels ?? Scene3DTunnelNetwork(world: world)
        var mouths = Scene3DTunnelMouths(network: network, terrain: terrain, origin: origin, centerX: centerX, centerZ: centerZ, reach: radius + 600)
        let trackBoxes = addTracks(
            world: world, origin: origin, centerX: centerX, centerZ: centerZ, radius: radius,
            quadSpecs: quadSpecs, applyTaipeiDecor: applyTaipeiDecor, cant: cant ?? Map3DTrackCantField(world: world),
            network: network, mouths: mouths, mesh: &mesh
        )
        mouths.draw(into: &mesh, centerX: centerX, centerZ: centerZ, reach: radius + 600)

        // 4. Real GameCore stations (explicit quad-track platforms when covered,
        //    otherwise standard platforms, yellow safety edge, Taiwanese blue canopies).
        addStations(
            world: world, origin: origin, centerX: centerX, centerZ: centerZ, radius: radius,
            quadSpecs: quadSpecs, underLandmarks: stationsUnderLandmarks(stationLandmarks, in: world), mesh: &mesh
        )

        // 5. Taipei urban fabric & GameCore city buildings (strictly cleared of landmarks, river, parks & tracks).
        addBuildings(
            world: world, origin: origin, centerX: centerX, centerZ: centerZ, radius: radius,
            trackClearBoxes: trackBoxes, applyTaipeiDecor: applyTaipeiDecor, terrain: terrain, mesh: &mesh
        )

        return mesh
    }

    /// Decision 2512: the ground's smoothed way up at each corner of a grid of
    /// `count` squares each way, `step` metres apart, `heights` by row (south) and
    /// then column (east): from the corners either side of it (iOS's
    /// `groundCornerNormal`, decision 965), so a slope is lit as one surface. The
    /// land's edge has a corner on one side only, and that far to it.
    static func groundCornerNormals(heights: [Float], count: Int, step: Float) -> [SIMD3<Float>] {
        let stride = count + 1
        guard count > 0, step > 0, heights.count == stride * stride else {
            return [SIMD3<Float>](repeating: SIMD3(0, 1, 0), count: heights.count)
        }
        var normals: [SIMD3<Float>] = []
        normals.reserveCapacity(heights.count)
        for row in 0...count {
            let north = max(row - 1, 0), south = min(row + 1, count)
            for column in 0...count {
                let west = max(column - 1, 0), east = min(column + 1, count)
                let alongX = (heights[row * stride + east] - heights[row * stride + west]) / (Float(east - west) * step)
                let alongZ = (heights[south * stride + column] - heights[north * stride + column]) / (Float(south - north) * step)
                let length = (alongX * alongX + 1 + alongZ * alongZ).squareRoot()
                normals.append(length.isFinite ? SIMD3(-alongX, 1, -alongZ) / length : SIMD3(0, 1, 0))
            }
        }
        return normals
    }

    private static func addTerrain(
        world: GameWorld, origin: (x: Double, y: Double),
        centerX: Float, centerZ: Float, radius: Float,
        applyTaipeiDecor: Bool, mesh: inout Scene3DMesh
    ) -> Scene3DTerrain {
        // Detail grid around camera focus (step = 120 m, covering +/- 4.8 km = 80x80 cells = 6400 cells).
        let step: Float = 120.0
        let halfCells = 42
        let baseX = (centerX / step).rounded() * step
        let baseZ = (centerZ / step).rounded() * step
        let minX = baseX - Float(halfCells) * step
        let minZ = baseZ - Float(halfCells) * step
        let count = halfCells * 2

        // Precompute corner heights.
        let stride = count + 1
        var heights = [Float](repeating: applyTaipeiDecor ? 6.0 : 0.0, count: stride * stride)
        for iz in 0...count {
            let z = minZ + Float(iz) * step
            let wy = origin.y + Double(z) * unitsPerMetre
            for ix in 0...count {
                let x = minX + Float(ix) * step
                let wx = origin.x + Double(x) * unitsPerMetre
                var h = applyTaipeiDecor
                    ? groundHeightMetres(world: world, worldX: wx, worldY: wy)
                    : quadGroundHeightMetres(world: world, worldX: wx, worldY: wy)
                if applyTaipeiDecor && isInRiver(x: x, z: z) {
                    h = min(h, 2.2)
                }
                heights[iz * stride + ix] = h
            }
        }

        // Decision 2512: land lit at each corner by the slope round it; water flat, as it lies.
        let ways = groundCornerNormals(heights: heights, count: count, step: step).map { encodeTangentQuaternion(nx: $0.x, ny: $0.y, nz: $0.z) }
        let up = encodeTangentQuaternion(nx: 0, ny: 1, nz: 0)

        for iz in 0..<count {
            let z0 = minZ + Float(iz) * step
            let z1 = z0 + step
            let zMid = 0.5 * (z0 + z1)
            for ix in 0..<count {
                let x0 = minX + Float(ix) * step
                let x1 = x0 + step
                let xMid = 0.5 * (x0 + x1)

                let h00 = heights[iz * stride + ix]
                let h10 = heights[iz * stride + ix + 1]
                let h01 = heights[(iz + 1) * stride + ix]
                let h11 = heights[(iz + 1) * stride + ix + 1]
                let hAvg = 0.25 * (h00 + h10 + h01 + h11)

                let color: UInt32
                var surface: RGVertexSurface = .plain
                if applyTaipeiDecor && isInRiver(x: xMid, z: zMid) {
                    color = Scene3DPalette.water
                    surface = .water
                } else if applyTaipeiDecor && isInTaipeiPark(x: xMid, z: zMid) {
                    color = Scene3DPalette.park
                } else if hAvg > 55.0 {
                    color = Scene3DPalette.forestFloor
                } else if hAvg > 28.0 {
                    color = Scene3DPalette.yard
                } else if applyTaipeiDecor && abs(xMid - 300.0) < 1600.0 && abs(zMid - 400.0) < 1800.0 {
                    color = Scene3DPalette.paved
                } else if applyTaipeiDecor && abs(xMid - 5080.0) < 1000.0 && abs(zMid - 1650.0) < 1000.0 {
                    color = Scene3DPalette.paved
                } else {
                    color = Scene3DPalette.ground
                }

                // Counter-clockwise from +Y: (x0,z0) -> (x0,z1) -> (x1,z1) -> (x1,z0).
                let northWest = iz * stride + ix, southWest = northWest + stride
                mesh.addGroundQuad(
                    x0, h00, z0,
                    x0, h01, z1,
                    x1, h11, z1,
                    x1, h10, z0,
                    ways: surface == .water ? (up, up, up, up) : (ways[northWest], ways[southWest], ways[southWest + 1], ways[northWest + 1]),
                    color: color,
                    meta: RGVertex3D.packMeta(surface: surface)
                )
            }
        }

        // Wide horizon skirt out to +/- 22 km so no sky void shows beneath the basin.
        let skirtY: Float = applyTaipeiDecor ? 4.0 : 0.0
        let outer: Float = 22_000.0
        let innerMinX = minX, innerMaxX = minX + Float(count) * step
        let innerMinZ = minZ, innerMaxZ = minZ + Float(count) * step
        let c = Scene3DPalette.ground
        mesh.addQuad(baseX - outer, skirtY, baseZ - outer, baseX - outer, skirtY, innerMinZ, baseX + outer, skirtY, innerMinZ, baseX + outer, skirtY, baseZ - outer, color: c)
        mesh.addQuad(baseX - outer, skirtY, innerMaxZ, baseX - outer, skirtY, baseZ + outer, baseX + outer, skirtY, baseZ + outer, baseX + outer, skirtY, innerMaxZ, color: c)
        mesh.addQuad(baseX - outer, skirtY, innerMinZ, baseX - outer, skirtY, innerMaxZ, innerMinX, skirtY, innerMaxZ, innerMinX, skirtY, innerMinZ, color: c)
        mesh.addQuad(innerMaxX, skirtY, innerMinZ, innerMaxX, skirtY, innerMaxZ, baseX + outer, skirtY, innerMaxZ, baseX + outer, skirtY, innerMinZ, color: c)
        return Scene3DTerrain(minX: minX, minZ: minZ, step: step, count: count, heights: heights)
    }

    private static func addTaipeiAvenues(
        world: GameWorld, origin: (x: Double, y: Double), mesh: inout Scene3DMesh
    ) {
        // Zhongxiao West / East Rd (E-W), Civic Blvd (E-W), Zhongshan North/South Rd (N-S),
        // Zhonghua Rd (N-S) — subtle pale grey ribbons slightly above ground.
        let yLift: Float = 0.28
        func ribbon(x0: Float, z0: Float, x1: Float, z1: Float, halfWidth: Float) {
            let g0 = groundHeightMetres(world: world, worldX: origin.x + Double(x0) * unitsPerMetre, worldY: origin.y + Double(z0) * unitsPerMetre) + yLift
            let g1 = groundHeightMetres(world: world, worldX: origin.x + Double(x1) * unitsPerMetre, worldY: origin.y + Double(z1) * unitsPerMetre) + yLift
            mesh.addBeam(ax: x0, az: z0, ayTop: g0, ayBot: g0 - 0.25, bx: x1, bz: z1, byTop: g1, byBot: g1 - 0.25, halfWidth: halfWidth, topColor: Scene3DPalette.roadAsphalt, sideColor: Scene3DPalette.paved, topSurface: .road, sideSurface: .plain)
        }
        // Zhongxiao W/E Rd (just south of Taipei Main Station, z ~ +215 m)
        ribbon(x0: -1100, z0: 215, x1: 5400, z1: 215, halfWidth: 18)
        // Civic Blvd (just north of Taipei Main Station, z ~ -15 m)
        ribbon(x0: -1100, z0: -15, x1: 5400, z1: -15, halfWidth: 16)
        // Zhongshan N/S Rd (just east of Taipei Main Station, x ~ +560 m)
        ribbon(x0: 560, z0: -1600, x1: 560, z1: 2600, halfWidth: 16)
        // Zhonghua Rd (near North Gate & Ximen, x ~ -370 m)
        ribbon(x0: -370, z0: -400, x1: -370, z1: 2000, halfWidth: 16)
        // Ren'ai / Xinyi Blvd toward Taipei 101
        ribbon(x0: 560, z0: 1580, x1: 5600, z1: 1580, halfWidth: 16)
    }

    private struct ClearBox {
        let minX: Float, maxX: Float, minZ: Float, maxZ: Float
    }

    private static func addTracks(
        world: GameWorld, origin: (x: Double, y: Double),
        centerX: Float, centerZ: Float, radius: Float,
        quadSpecs: [QuadSceneLayoutSpec], applyTaipeiDecor: Bool,
        cant: Map3DTrackCantField, network: Scene3DTunnelNetwork, mouths: Scene3DTunnelMouths,
        mesh: inout Scene3DMesh
    ) -> [ClearBox] {
        var clearBoxes: [ClearBox] = []
        let rLimit = radius + 600.0

        var quadMemberByEdge: [TrackEdgeID: (spec: QuadSceneLayoutSpec, slotIndex: Int)] = [:]
        var quadAuxByEdge: [TrackEdgeID: QuadSceneLayoutSpec] = [:]
        var baselineWidths: [String: Float] = [:]
        if !quadSpecs.isEmpty {
            for spec in quadSpecs {
                baselineWidths[spec.id] = spec.baselineDeckWidth
                for (slotIndex, slot) in spec.tracks.enumerated() {
                    for edgeID in slot.edges {
                        quadMemberByEdge[edgeID] = (spec: spec, slotIndex: slotIndex)
                    }
                }
                for edgeID in spec.auxiliaryEdges where quadMemberByEdge[edgeID] == nil {
                    quadAuxByEdge[edgeID] = spec
                }
            }
        }

        var quadSpans: [QuadSceneSpan] = []
        var lowerTracks: [[QuadSceneVec3]] = []

        // Decision 2407: read once a viaduct asks for a pier.
        lazy var pierTracks = pierTracks(world: world, origin: origin, centerX: centerX, centerZ: centerZ, reach: rLimit + 600)

        for edge in world.network.edges {
            guard let geom = world.trackGeometry(of: edge.id), geom.points.count >= 2 else { continue }
            // Quick bounding check against first & last points.
            let first = geom.points[0]
            let last = geom.points[geom.points.count - 1]
            let fx = Float((Double(first.x) - origin.x) / unitsPerMetre)
            let fz = Float((Double(first.y) - origin.y) / unitsPerMetre)
            let lx = Float((Double(last.x) - origin.x) / unitsPerMetre)
            let lz = Float((Double(last.y) - origin.y) / unitsPerMetre)
            let midX = 0.5 * (fx + lx), midZ = 0.5 * (fz + lz)
            if abs(midX - centerX) > rLimit && abs(fx - centerX) > rLimit && abs(lx - centerX) > rLimit { continue }
            if abs(midZ - centerZ) > rLimit && abs(fz - centerZ) > rLimit && abs(lz - centerZ) > rLimit { continue }

            // Decision 1366: quad-track member & auxiliary edges bypass the
            // legacy single-track halfWidth 2.8 viaduct, dual inner parapets,
            // 38 m single pier and forced ground+0.45 rail lift.
            if let member = quadMemberByEdge[edge.id] {
                addQuadTrackEdge(
                    edge: edge,
                    geometry: geom,
                    spec: member.spec,
                    slotIndex: member.slotIndex,
                    stretches: network.stretches(of: edge),
                    world: world,
                    origin: origin,
                    cant: cant,
                    quadSpans: &quadSpans,
                    lowerTracks: &lowerTracks,
                    clearBoxes: &clearBoxes,
                    mesh: &mesh
                )
                continue
            }
            if let auxSpec = quadAuxByEdge[edge.id] {
                addQuadTrackEdge(
                    edge: edge,
                    geometry: geom,
                    spec: auxSpec,
                    slotIndex: nil,
                    stretches: network.stretches(of: edge),
                    world: world,
                    origin: origin,
                    cant: cant,
                    quadSpans: &quadSpans,
                    lowerTracks: &lowerTracks,
                    clearBoxes: &clearBoxes,
                    mesh: &mesh
                )
                continue
            }

            let spans = network.stretches(of: edge)
            func sectionKind(at distance: Int64) -> TrackSectionKind {
                for span in spans where distance >= span.start && distance <= span.end {
                    return span.kind
                }
                return spans.first?.kind ?? .surface
            }

            // Subsample long curves to ~24 m segments to stay crisp & lean.
            var pts = geom.points
            var dists = geom.distances
            // Decision 2461: parted exactly where a tunnel opens and where its cutting ends.
            let breaks = mouths.breaks(of: edge)
            for distance in breaks {
                guard let next = dists.firstIndex(where: { $0 >= distance }), dists[next] != distance else { continue }
                pts.insert(geom.location(at: distance).position, at: next)
                dists.insert(distance, at: next)
            }
            var prevIdx = 0
            var pierAccum: Float = 18.0
            var nonQuadTrackLine: [QuadSceneVec3] = []
            // Decision 1982: how far along the edge a segment ends, in metres.
            var alongEnd: Float = 0
            for idx in 1..<pts.count {
                let isEnd = idx == pts.count - 1
                let dStep = Float(Double(dists[idx] - dists[prevIdx]) / unitsPerMetre)
                if !isEnd && dStep < 22.0 && !breaks.contains(dists[idx]) { continue }

                let pA = pts[prevIdx], pB = pts[idx]
                let ax = Float((Double(pA.x) - origin.x) / unitsPerMetre)
                let az = Float((Double(pA.y) - origin.y) / unitsPerMetre)
                let bx = Float((Double(pB.x) - origin.x) / unitsPerMetre)
                let bz = Float((Double(pB.y) - origin.y) / unitsPerMetre)

                let midDist = (dists[prevIdx] + dists[idx]) / 2
                let kind = sectionKind(at: midDist)
                let firstIdx = prevIdx
                prevIdx = idx
                let along = alongEnd
                alongEnd += ((bx - ax) * (bx - ax) + (bz - az) * (bz - az)).squareRoot()

                // The track in a tunnel is made with its bore, round the followed train.
                if kind == .tunnel { continue }
                // Decision 2461: in a cutting that is dug, where its trains run; else on the ground.
                let isLowered = mouths.isLowered(edge.id, at: midDist)

                let gA = groundHeightMetres(world: world, worldX: Double(pA.x), worldY: Double(pA.y))
                let gB = groundHeightMetres(world: world, worldX: Double(pB.x), worldY: Double(pB.y))
                let railA = Float(Double(pA.z) / unitsPerMetre) + railLift, railB = Float(Double(pB.z) / unitsPerMetre) + railLift
                let ay = isLowered ? railA : max(railA, gA + 0.45)
                let by = isLowered ? railB : max(railB, gB + 0.45)

                if !quadSpecs.isEmpty {
                    if nonQuadTrackLine.isEmpty {
                        nonQuadTrackLine.append(QuadSceneVec3(ax, ay, az))
                    }
                    nonQuadTrackLine.append(QuadSceneVec3(bx, by, bz))
                }

                clearBoxes.append(ClearBox(minX: min(ax, bx) - 18, maxX: max(ax, bx) + 18, minZ: min(az, bz) - 18, maxZ: max(az, bz) + 18))

                let elevated = kind == .viaduct || kind == .bridge || (ay - gA > 3.5) || (by - gB > 3.5)
                if elevated {
                    // Concrete box-girder viaduct deck
                    let deckColor = kind == .bridge ? Scene3DPalette.steel : Scene3DPalette.concrete
                    mesh.addBeam(
                        ax: ax, az: az, ayTop: ay - 0.15, ayBot: ay - 1.95,
                        bx: bx, bz: bz, byTop: by - 0.15, byBot: by - 1.95,
                        halfWidth: 2.8, topColor: Scene3DPalette.ballast, sideColor: deckColor,
                        topSurface: .nightLit, sideSurface: kind == .bridge ? .plain : .concrete,
                        topBeat: .slabs, along: along
                    )
                    // Left & right low parapet walls
                    let dx = bx - ax, dz = bz - az
                    let len = (dx * dx + dz * dz).squareRoot()
                    if len > 0.1 {
                        let rx = -dz / len, rz = dx / len
                        for side: Float in [-2.6, 2.6] {
                            mesh.addBeam(
                                ax: ax + rx * side, az: az + rz * side, ayTop: ay + 0.75, ayBot: ay - 0.15,
                                bx: bx + rx * side, bz: bz + rz * side, byTop: by + 0.75, byBot: by - 0.15,
                                halfWidth: 0.22, topColor: Scene3DPalette.parapet, sideColor: Scene3DPalette.parapet,
                                topSurface: .concrete, sideSurface: .concrete
                            )
                        }
                        // Concrete piers every ~38 m
                        pierAccum += len
                        if pierAccum >= 38.0 {
                            pierAccum = 0
                            // Decision 2407: off the track under it.
                            let midX = 0.5 * (ax + bx), midZ = 0.5 * (az + bz), midTop = 0.5 * (ay + by) - 1.90
                            let place = pierTracks.place(x: midX, z: midZ, top: midTop, forward: (dx / len, dz / len), room: len / 2)
                            let px = midX + dx / len * place.moved, pz = midZ + dz / len * place.moved
                            let pyTop = midTop + (by - ay) / len * place.moved
                            let pyBot = min(gA, gB) - 2.0
                            let yaw = atan2(dz, dx)
                            if pyTop > pyBot + 1.0, let legs = place.legs {
                                mesh.addPierPortal(x: px, z: pz, top: pyTop, bottom: pyBot, forward: (dx / len, dz / len), yaw: yaw, legs: legs)
                            } else if pyTop > pyBot + 1.0 {
                                mesh.addBox(
                                    cx: px, cz: pz, halfW: Scene3DPierTracks.pier.along, halfD: Scene3DPierTracks.pier.across,
                                    y0: pyBot, y1: pyTop, yaw: yaw,
                                    wallColor: Scene3DPalette.pier, roofColor: Scene3DPalette.concrete,
                                    wallSurface: .concrete, roofSurface: .concrete
                                )
                            }
                        }
                    }
                } else {
                    // Surface / embankment ballast bed
                    let floor = Scene3DTunnelMouths.floorDrop
                    let botA = isLowered ? min(max(gA - 0.3, ay - 2.2), ay - floor) : max(gA - 0.3, ay - 2.2)
                    let botB = isLowered ? min(max(gB - 0.3, by - 2.2), by - floor) : max(gB - 0.3, by - 2.2)
                    mesh.addBeam(
                        ax: ax, az: az, ayTop: ay - 0.15, ayBot: botA,
                        bx: bx, bz: bz, byTop: by - 0.15, byBot: botB,
                        halfWidth: 2.5, topColor: Scene3DPalette.ballast, sideColor: Scene3DPalette.embankment,
                        topSurface: .nightLit, sideSurface: .plain,
                        topBeat: .sleepers, along: along
                    )
                }

                // Decision 2349: where the track leans, its rails along its
                // own points and ballast banked up under the outer one, on
                // the bed or the deck above as it is.
                if addLeaningTrack(points: pts, distances: dists, from: firstIdx, to: idx, startY: ay, endY: by, along: along, alongEnd: alongEnd,
                                   beat: elevated ? .slabs : .sleepers, origin: origin, cant: cant, mesh: &mesh) { continue }

                // Twin steel rails (standard 1.435 m gauge)
                let dx = bx - ax, dz = bz - az
                let len = (dx * dx + dz * dz).squareRoot()
                if len > 0.1 {
                    let rx = -dz / len * 0.72, rz = dx / len * 0.72
                    mesh.addBeam(
                        ax: ax - rx, az: az - rz, ayTop: ay, ayBot: ay - 0.16,
                        bx: bx - rx, bz: bz - rz, byTop: by, byBot: by - 0.16,
                        halfWidth: 0.10, topColor: Scene3DPalette.railTop, sideColor: Scene3DPalette.rail,
                        topSurface: .nightLit, sideSurface: .nightLit
                    )
                    mesh.addBeam(
                        ax: ax + rx, az: az + rz, ayTop: ay, ayBot: ay - 0.16,
                        bx: bx + rx, bz: bz + rz, byTop: by, byBot: by - 0.16,
                        halfWidth: 0.10, topColor: Scene3DPalette.railTop, sideColor: Scene3DPalette.rail,
                        topSurface: .nightLit, sideSurface: .nightLit
                    )
                }
            }
            if nonQuadTrackLine.count >= 2 {
                lowerTracks.append(nonQuadTrackLine)
            }
        }

        // Emit co-structured wide decks, paired girders, strictly 2 outer
        // barriers/noise walls (0 inner walls) and 32 m clearance-aware piers
        // using the shared pure-Swift solver in `Map3DTrackLayout`.
        if !quadSpans.isEmpty {
            let runs = QuadSceneDeckSolver.solveRuns(
                spans: quadSpans,
                baselineWidths: baselineWidths,
                lowerTracks: lowerTracks,
                groundHeight: { sx, sz in
                    let wx = origin.x + Double(sx) * unitsPerMetre
                    let wy = origin.y + Double(sz) * unitsPerMetre
                    return quadGroundHeightMetres(world: world, worldX: wx, worldY: wy)
                }
            )
            emitQuadDeckRuns(runs, clearBoxes: &clearBoxes, mesh: &mesh)
        }

        // Showcase elevated mainline viaduct passing just north of Taipei Main Station
        // (Civic Blvd / Tamsui River rail corridor) when focusing on Taipei so the
        // first 3D Taipei picture displays elevated tracks + live trains right beside
        // Taipei Main Station & Shin Kong Life Tower.
        // Suppressed on non-Taipei worlds (decision 1682).
        if applyTaipeiDecor && (centerX * centerX + centerZ * centerZ) < 6_000.0 * 6_000.0 {
            let yRail: Float = 16.2
            let zLine: Float = -58.0
            let xs: [Float] = stride(from: -1800.0, through: 1400.0, by: 40.0).map { $0 }
            for i in 0..<(xs.count - 1) {
                let ax = xs[i], bx = xs[i + 1]
                // Double-track concrete viaduct deck
                mesh.addBeam(
                    ax: ax, az: zLine, ayTop: yRail - 0.15, ayBot: yRail - 2.1,
                    bx: bx, bz: zLine, byTop: yRail - 0.15, byBot: yRail - 2.1,
                    halfWidth: 5.4, topColor: Scene3DPalette.ballast, sideColor: Scene3DPalette.concrete,
                    topSurface: .nightLit, sideSurface: .concrete,
                    topBeat: .slabs, along: ax - xs[0]
                )
                for side: Float in [-5.1, 5.1] {
                    mesh.addBeam(
                        ax: ax, az: zLine + side, ayTop: yRail + 0.8, ayBot: yRail - 0.15,
                        bx: bx, bz: zLine + side, byTop: yRail + 0.8, byBot: yRail - 0.15,
                        halfWidth: 0.25, topColor: Scene3DPalette.parapet, sideColor: Scene3DPalette.parapet,
                        topSurface: .concrete, sideSurface: .concrete
                    )
                }
                // Four rails (double track)
                for trackOff: Float in [-2.2, 2.2] {
                    for rOff: Float in [-0.72, 0.72] {
                        mesh.addBeam(
                            ax: ax, az: zLine + trackOff + rOff, ayTop: yRail, ayBot: yRail - 0.16,
                            bx: bx, bz: zLine + trackOff + rOff, byTop: yRail, byBot: yRail - 0.16,
                            halfWidth: 0.10, topColor: Scene3DPalette.railTop, sideColor: Scene3DPalette.rail,
                            topSurface: .nightLit, sideSurface: .nightLit
                        )
                    }
                }
                // Piers every 40 m
                let px = ax
                let g = groundHeightMetres(world: world, worldX: origin.x + Double(px) * unitsPerMetre, worldY: origin.y + Double(zLine) * unitsPerMetre)
                mesh.addBox(
                    cx: px, cz: zLine, halfW: 1.1, halfD: 2.6,
                    y0: g - 2.0, y1: yRail - 2.0, yaw: 0,
                    wallColor: Scene3DPalette.pier, roofColor: Scene3DPalette.concrete,
                    wallSurface: .concrete, roofSurface: .concrete
                )
            }
            clearBoxes.append(ClearBox(minX: -1820, maxX: 1420, minZ: zLine - 28, maxZ: zLine + 28))
        }

        return clearBoxes
    }

    /// Decision 2349: the rails of an edge from its point `first` to `last`,
    /// whose heads are `startY` and `endY` high there, and the ballast banked
    /// up under them; `false`, and nothing laid, where all of it is level.
    private static func addLeaningTrack(
        points: [WorldCoordinate], distances: [Int64], from first: Int, to last: Int, startY: Float, endY: Float,
        along: Float, alongEnd: Float, beat: RGTrackBeat, origin: (x: Double, y: Double),
        cant: Map3DTrackCantField, mesh: inout Scene3DMesh
    ) -> Bool {
        guard !cant.isLevel else { return false }
        let reach = Double(distances[last] - distances[first])
        guard reach > 0 else { return false }
        // Its own points, as many as keep the rails within 3 cm of the curve:
        // a tight curve's are under a metre apart.
        let ax = Double(points[first].x), ay = Double(points[first].y)
        let wx = Double(points[last].x) - ax, wy = Double(points[last].y) - ay, chord = (wx * wx + wy * wy).squareRoot()
        guard chord > 0 else { return false }
        let bow = (first...last).map { abs((Double(points[$0].x) - ax) * wy - (Double(points[$0].y) - ay) * wx) / chord }.max() ?? 0
        let spacing = reach / max(1, (bow / unitsPerMetre / 0.03).squareRoot().rounded(.up))
        var kept = [first]
        for index in first + 1..<last where Double(distances[index] - distances[kept[kept.count - 1]]) >= spacing - 0.01 { kept.append(index) }
        kept.append(last)
        func share(_ index: Int) -> Float { Float(Double(distances[index] - distances[first]) / reach) }
        let scene = kept.map { index in
            QuadSceneVec3(Float((Double(points[index].x) - origin.x) / unitsPerMetre), startY + (endY - startY) * share(index),
                          Float((Double(points[index].y) - origin.y) / unitsPerMetre))
        }
        guard let line = Scene3DLeaningLine(scene, at: kept.map { (Double(points[$0].x), Double(points[$0].y), Double(points[$0].z)) }, in: cant) else { return false }
        let metres = line.places.map { place -> Float in
            let index = min(Int(place), kept.count - 1), next = min(index + 1, kept.count - 1), rest = Float(place - Double(index))
            return along + (alongEnd - along) * (share(kept[index]) + (share(kept[next]) - share(kept[index])) * rest)
        }
        // The least over the bed, so the two never flicker.
        mesh.addBankedBallast(along: line, lift: -0.145, beat: beat, metres: metres)
        for side: Float in [-1, 1] {
            mesh.addLeaningRibbon(along: line, width: 0.2, offset: side * 0.72, topLift: 0, bottomLift: -0.16, isTurnedWhole: true,
                                  topColor: Scene3DPalette.railTop, sideColor: Scene3DPalette.rail, topSurface: .nightLit, sideSurface: .nightLit)
        }
        return true
    }

    // MARK: - Shared Quad-Track Geometry Emission (Decision 1366)

    private static func addQuadTrackEdge(
        edge: TrackEdge,
        geometry: TrackGeometry,
        spec: QuadSceneLayoutSpec,
        slotIndex: Int?,
        stretches: [Map3DTunnelLayout.Stretch],
        world: GameWorld,
        origin: (x: Double, y: Double),
        cant: Map3DTrackCantField,
        quadSpans: inout [QuadSceneSpan],
        lowerTracks: inout [[QuadSceneVec3]],
        clearBoxes: inout [ClearBox],
        mesh: inout Scene3DMesh
    ) {
        let gauges = edge.gauge.rails.sorted { $0.millimetres > $1.millimetres }
        let effectiveGauges = gauges.isEmpty ? [spec.gauge] : gauges
        let railWidth = Float(Map3DTrackLayout.railWidthMetres)
        let railHeight = Float(Map3DTrackLayout.railHeightMetres)
        let bedTopWidth = Float(Map3DTrackLayout.bedTopWidthMetres)
        let quadBallastTop = Float(Map3DTrackLayout.quadBallastLiftMetres)
        let quadBallastBot = Float(Map3DTrackLayout.quadBallastLiftMetres - Map3DTrackLayout.quadBallastDepthMetres)
        let isSlab = spec.isSlab(edge: edge.id)
        let bedBeat: RGTrackBeat = isSlab ? .slabs : .sleepers

        for span in stretches {
            guard span.kind != .tunnel else { continue }
            let pts = QuadSceneTrackSampler.sample(
                geometry, from: span.start, to: span.end,
                originX: origin.x, originY: origin.y, railLift: railLift
            )
            guard pts.count >= 2 else { continue }
            lowerTracks.append(pts)
            // Decision 2349: where the track leans, its bed and rails with it.
            let leaning = Scene3DLeaningLine(pts, at: pts.map {
                (origin.x + Double($0.x) * unitsPerMetre, origin.y + Double($0.z) * unitsPerMetre, Double($0.y - railLift) * unitsPerMetre)
            }, in: cant)

            var minX = Float.infinity, maxX = -Float.infinity
            var minZ = Float.infinity, maxZ = -Float.infinity
            for pt in pts {
                minX = min(minX, pt.x)
                maxX = max(maxX, pt.x)
                minZ = min(minZ, pt.z)
                maxZ = max(maxZ, pt.z)
            }
            clearBoxes.append(ClearBox(minX: minX - 18, maxX: maxX + 18, minZ: minZ - 18, maxZ: maxZ + 18))

            let elevated = span.kind == .viaduct || span.kind == .bridge
            if elevated {
                let bedTopColor = isSlab ? Scene3DPalette.concrete : Scene3DPalette.ballast
                let bedSurface: RGVertexSurface = isSlab ? .concrete : .nightLit
                if let leaning {
                    mesh.addLeaningRibbon(along: leaning, width: bedTopWidth, topLift: quadBallastTop, bottomLift: quadBallastBot, isTurnedWhole: false,
                                          topColor: bedTopColor, sideColor: bedTopColor, topSurface: bedSurface, sideSurface: .concrete, topBeat: bedBeat)
                } else {
                    mesh.addPolylineRibbon(
                        along: pts,
                        width: bedTopWidth,
                        topLift: quadBallastTop,
                        bottomLift: quadBallastBot,
                        topColor: bedTopColor,
                        sideColor: bedTopColor,
                        topSurface: bedSurface,
                        sideSurface: .concrete,
                        topBeat: bedBeat
                    )
                }
                if let slotIndex {
                    let grounds = pts.map { pt -> Float in
                        let wx = origin.x + Double(pt.x) * unitsPerMetre
                        let wy = origin.y + Double(pt.z) * unitsPerMetre
                        return quadGroundHeightMetres(world: world, worldX: wx, worldY: wy)
                    }
                    quadSpans.append(QuadSceneSpan(
                        groupID: spec.id,
                        slotIndex: slotIndex,
                        edgeID: edge.id,
                        points: pts,
                        grounds: grounds,
                        kind: span.kind,
                        barrier: spec.barrierKind(for: edge.id)
                    ))
                }
            } else {
                let bedTopColor = isSlab ? Scene3DPalette.concrete : Scene3DPalette.ballast
                let bedSideColor = isSlab ? Scene3DPalette.concrete : Scene3DPalette.embankment
                let bedFoot = -Float(Map3DTrackLayout.bedDropMetres)
                if let leaning {
                    mesh.addLeaningRibbon(along: leaning, width: bedTopWidth, topLift: -railHeight, bottomLift: bedFoot, isTurnedWhole: false,
                                          topColor: bedTopColor, sideColor: bedSideColor, topSurface: isSlab ? .concrete : .nightLit, topBeat: bedBeat)
                } else {
                    mesh.addPolylineRibbon(
                        along: pts,
                        width: bedTopWidth,
                        topLift: -railHeight,
                        bottomLift: bedFoot,
                        topColor: bedTopColor,
                        sideColor: bedSideColor,
                        topSurface: isSlab ? .concrete : .nightLit,
                        sideSurface: .plain,
                        topBeat: bedBeat
                    )
                }
            }

            // Two steel rails per gauge at exact `Map3DTrackLayout.railHalfSpan(gauge:)`.
            for railGauge in effectiveGauges {
                let halfSpan = Float(Map3DTrackLayout.railHalfSpan(gauge: railGauge))
                for side: Float in [-1, 1] {
                    if let leaning {
                        mesh.addLeaningRibbon(along: leaning, width: railWidth, offset: side * halfSpan, topLift: 0, bottomLift: -railHeight, isTurnedWhole: true,
                                              topColor: Scene3DPalette.railTop, sideColor: Scene3DPalette.rail, topSurface: .nightLit, sideSurface: .nightLit)
                        continue
                    }
                    mesh.addPolylineRibbon(
                        along: pts,
                        width: railWidth,
                        offset: side * halfSpan,
                        topLift: 0,
                        bottomLift: -railHeight,
                        topColor: Scene3DPalette.railTop,
                        sideColor: Scene3DPalette.rail,
                        topSurface: .nightLit,
                        sideSurface: .nightLit
                    )
                }
            }
        }
    }

    private static func emitQuadDeckRuns(
        _ runs: [QuadSceneDeckRun],
        clearBoxes: inout [ClearBox],
        mesh: inout Scene3DMesh
    ) {
        let bedDrop = Float(Map3DTrackLayout.bedDropMetres)
        let slabDepth = Float(Map3DTrackLayout.slabDepthMetres)
        let girderWidth = Float(Map3DTrackLayout.girderWidthMetres)
        let girderDepth = Float(Map3DTrackLayout.girderDepthMetres)

        for run in runs where run.sections.count >= 2 {
            let concrete = run.kind == .bridge ? Scene3DPalette.steel : Scene3DPalette.concrete
            let sideSurface: RGVertexSurface = run.kind == .bridge ? .plain : .concrete

            // 1. Co-structured wide concrete deck slab with closed end caps.
            var deckRibbon: [(lx: Float, lz: Float, rx: Float, rz: Float, yTop: Float, yBot: Float)] = []
            deckRibbon.reserveCapacity(run.sections.count)
            var minX = Float.infinity, maxX = -Float.infinity
            var minZ = Float.infinity, maxZ = -Float.infinity
            for sec in run.sections {
                let lx = sec.spine.x + sec.right.x * sec.leftEdge
                let lz = sec.spine.z + sec.right.z * sec.leftEdge
                let rx = sec.spine.x + sec.right.x * sec.rightEdge
                let rz = sec.spine.z + sec.right.z * sec.rightEdge
                let yTop = sec.railY - bedDrop
                let yBot = yTop - slabDepth
                deckRibbon.append((lx: lx, lz: lz, rx: rx, rz: rz, yTop: yTop, yBot: yBot))
                minX = min(minX, min(lx, rx))
                maxX = max(maxX, max(lx, rx))
                minZ = min(minZ, min(lz, rz))
                maxZ = max(maxZ, max(lz, rz))
            }
            clearBoxes.append(ClearBox(minX: minX - 12, maxX: maxX + 12, minZ: minZ - 12, maxZ: maxZ + 12))
            mesh.addQuadRibbon(
                sections: deckRibbon,
                topColor: concrete,
                sideColor: concrete,
                topSurface: sideSurface,
                sideSurface: sideSurface,
                capStart: true,
                capEnd: true,
                capColor: Scene3DPalette.pier
            )

            // 2. Paired main girders beneath deck slab (2 for 3–4 tracks, 1 for 1–2 detached).
            let halfGirder = girderWidth * 0.5
            for gIdx in 0..<run.girderCount {
                var girderRibbon: [(lx: Float, lz: Float, rx: Float, rz: Float, yTop: Float, yBot: Float)] = []
                girderRibbon.reserveCapacity(run.sections.count)
                for sec in run.sections {
                    let gOff = gIdx < sec.girderOffsets.count ? sec.girderOffsets[gIdx] : sec.deckMid
                    let lOff = gOff - halfGirder
                    let rOff = gOff + halfGirder
                    let yTop = sec.railY - bedDrop - slabDepth
                    let yBot = sec.railY - bedDrop - girderDepth
                    girderRibbon.append((
                        lx: sec.spine.x + sec.right.x * lOff,
                        lz: sec.spine.z + sec.right.z * lOff,
                        rx: sec.spine.x + sec.right.x * rOff,
                        rz: sec.spine.z + sec.right.z * rOff,
                        yTop: yTop,
                        yBot: yBot
                    ))
                }
                mesh.addQuadRibbon(
                    sections: girderRibbon,
                    topColor: concrete,
                    sideColor: concrete,
                    topSurface: sideSurface,
                    sideSurface: sideSurface
                )
            }

            // 3. Strictly TWO outermost exposed barriers / 2.0 m noise walls (0 inner walls).
            let barrierW = run.barrier.width
            let barrierH = run.barrier.height
            let barrierColor = run.barrier == .noiseBarrier ? Scene3DPalette.noiseBarrier : Scene3DPalette.parapet
            for isRight in [false, true] {
                var wallRibbon: [(lx: Float, lz: Float, rx: Float, rz: Float, yTop: Float, yBot: Float)] = []
                wallRibbon.reserveCapacity(run.sections.count)
                for sec in run.sections {
                    let centerOff = isRight ? (sec.rightEdge - barrierW * 0.5) : (sec.leftEdge + barrierW * 0.5)
                    let lOff = centerOff - barrierW * 0.5
                    let rOff = centerOff + barrierW * 0.5
                    let yBot = sec.railY - bedDrop
                    let yTop = yBot + barrierH
                    wallRibbon.append((
                        lx: sec.spine.x + sec.right.x * lOff,
                        lz: sec.spine.z + sec.right.z * lOff,
                        rx: sec.spine.x + sec.right.x * rOff,
                        rz: sec.spine.z + sec.right.z * rOff,
                        yTop: yTop,
                        yBot: yBot
                    ))
                }
                mesh.addQuadRibbon(
                    sections: wallRibbon,
                    topColor: barrierColor,
                    sideColor: barrierColor,
                    topSurface: .concrete,
                    sideSurface: .concrete,
                    capStart: true,
                    capEnd: true
                )
            }

            // 4 m bay panel ribs for 2.0 m urban noise barriers on the two exposed edges only.
            if run.barrier == .noiseBarrier, let firstS = run.sections.first?.s, let lastS = run.sections.last?.s {
                let bay = QuadSceneBarrier.panelSpacing
                var postS = (firstS / bay).rounded(.up) * bay
                while postS <= lastS {
                    if let at = QuadSceneDeckSolver.interpolateSection(run.sections, at: postS) {
                        let baseY = at.railY - bedDrop
                        let yaw = atan2(at.forward.z, at.forward.x)
                        for edgeOff in [at.leftEdge + barrierW * 0.5, at.rightEdge - barrierW * 0.5] {
                            mesh.addBox(
                                cx: at.spine.x + at.right.x * edgeOff,
                                cz: at.spine.z + at.right.z * edgeOff,
                                halfW: 0.07,
                                halfD: (barrierW + 0.06) * 0.5,
                                y0: baseY,
                                y1: baseY + barrierH,
                                yaw: yaw,
                                wallColor: Scene3DPalette.noiseBarrierRib,
                                roofColor: Scene3DPalette.noiseBarrierRib,
                                wallSurface: .concrete,
                                roofSurface: .concrete
                            )
                        }
                    }
                    postS += bay
                }
            }

            // 4. Shared 32 m two-leg piers (or single / portal piers) clear of lower tracks.
            for pier in run.piers {
                let yaw = atan2(pier.forward.z, pier.forward.x)
                for foot in pier.legFeet {
                    let legTop = max(pier.capFootY, foot.y + 0.1)
                    mesh.addBox(
                        cx: foot.x,
                        cz: foot.z,
                        halfW: pier.pierAlong * 0.5,
                        halfD: pier.pierAcross * 0.5,
                        y0: foot.y,
                        y1: legTop,
                        yaw: yaw,
                        wallColor: Scene3DPalette.pier,
                        roofColor: concrete,
                        wallSurface: .concrete,
                        roofSurface: .concrete
                    )
                }
                mesh.addBox(
                    cx: pier.capCenter.x,
                    cz: pier.capCenter.z,
                    halfW: pier.capAlong * 0.5,
                    halfD: pier.capWidth * 0.5,
                    y0: pier.capFootY,
                    y1: pier.topY,
                    yaw: yaw,
                    wallColor: Scene3DPalette.pier,
                    roofColor: concrete,
                    wallSurface: .concrete,
                    roofSurface: .concrete
                )
            }
        }
    }

    private static func addStations(
        world: GameWorld, origin: (x: Double, y: Double),
        centerX: Float, centerZ: Float, radius: Float,
        quadSpecs: [QuadSceneLayoutSpec], underLandmarks: [StationID: StationLandmarkSite.Platforms],
        mesh: inout Scene3DMesh
    ) {
        let coveredStations = Set(quadSpecs.flatMap(\.coveredStations))
        for station in world.stations where !station.isDepot {
            if coveredStations.contains(station.id) { continue }
            let sx = Float((Double(station.point.x) - origin.x) / unitsPerMetre)
            let sz = Float((Double(station.point.y) - origin.y) / unitsPerMetre)
            if abs(sx - centerX) > radius + 300 || abs(sz - centerZ) > radius + 300 { continue }

            let groundY = groundHeightMetres(world: world, worldX: Double(station.point.x), worldY: Double(station.point.y))
            var bestElev = groundY
            var bestYaw: Float = 0
            let platforms = platformPlaces(of: station.id, in: world)
            if platforms.isEmpty {
                // Find nearest track elevation & orientation near the station.
                (bestElev, bestYaw) = nearestTrack(to: (sx, sz), world: world, origin: origin) ?? (groundY, 0)
                if bestElev < groundY - 2.0 { continue }
            } else {
                // Decision 2289: its own platforms, not another line's track passing nearer. One
                // whose platforms are all in tunnels has nothing on the ground, as no tunnel is
                // drawn; nor has one all of whose others a station landmark takes the place of.
                func away(_ platform: StationPlatformPlace) -> Double {
                    let dx = Double(platform.middle.x - station.point.x), dy = Double(platform.middle.y - station.point.y)
                    return dx * dx + dy * dy
                }
                let landmark = underLandmarks[station.id] ?? .none
                guard let platform = platforms.filter({ $0.structure != .tunnel && !landmark.suppresses($0.structure) })
                    .min(by: { away($0) < away($1) }) else { continue }
                bestElev = Float(Double(platform.middle.z) / unitsPerMetre) + railLift
                bestYaw = Float(atan2(Double(platform.direction.dy), Double(platform.direction.dx)))
            }

            // In a cutting, on the ground's top like its track (the land is not cut).
            let platY = bestElev < groundY - 2.0 ? groundY : bestElev
            // Platform slab
            mesh.addBox(
                cx: sx, cz: sz, halfW: 48.0, halfD: 6.2,
                y0: platY - 1.2, y1: platY + 0.9, yaw: bestYaw,
                wallColor: Scene3DPalette.concrete, roofColor: Scene3DPalette.platform,
                wallSurface: .concrete, roofSurface: .concrete
            )
            // Yellow safety edge strips (kept readable at night like Map3DVertex.nightLit)
            let c = cos(bestYaw), s = sin(bestYaw)
            for side: Float in [-5.7, 5.7] {
                mesh.addBox(
                    cx: sx - side * s, cz: sz + side * c, halfW: 47.0, halfD: 0.35,
                    y0: platY + 0.85, y1: platY + 0.96, yaw: bestYaw,
                    wallColor: Scene3DPalette.platformEdge, roofColor: Scene3DPalette.platformEdge,
                    wallSurface: .nightLit, roofSurface: .nightLit
                )
            }
            // Decision 2289: under a station landmark's own roof, no canopy.
            if underLandmarks[station.id] != nil { continue }
            // Taiwanese blue station canopy roof
            mesh.addBox(
                cx: sx, cz: sz, halfW: 42.0, halfD: 7.0,
                y0: platY + 5.6, y1: platY + 6.3, yaw: bestYaw,
                wallColor: Scene3DPalette.canopy, roofColor: Scene3DPalette.canopy,
                wallSurface: .concrete, roofSurface: .concrete
            )
            // Steel canopy columns
            for offset: Float in [-30.0, -10.0, 10.0, 30.0] {
                mesh.addBox(
                    cx: sx + offset * c, cz: sz + offset * s, halfW: 0.45, halfD: 0.45,
                    y0: platY + 0.9, y1: platY + 5.6, yaw: bestYaw,
                    wallColor: Scene3DPalette.steel, roofColor: Scene3DPalette.steel,
                    wallSurface: .concrete, roofSurface: .concrete
                )
            }
        }

        if !quadSpecs.isEmpty {
            addQuadPlatforms(
                specs: quadSpecs, world: world, origin: origin,
                centerX: centerX, centerZ: centerZ, radius: radius, underLandmarks: underLandmarks, mesh: &mesh
            )
        }
    }

    /// The height of the rails and the way of the track nearest `place`
    /// (scene metres), within 160 m.
    private static func nearestTrack(to place: (x: Float, z: Float), world: GameWorld, origin: (x: Double, y: Double)) -> (height: Float, yaw: Float)? {
        var best: (height: Float, yaw: Float)?
        var bestDistSq: Float = 160.0 * 160.0
        for edge in world.network.edges {
            guard let geom = world.trackGeometry(of: edge.id), geom.points.count >= 2 else { continue }
            for i in 0..<(geom.points.count - 1) {
                let p = geom.points[i]
                let px = Float((Double(p.x) - origin.x) / unitsPerMetre)
                let pz = Float((Double(p.y) - origin.y) / unitsPerMetre)
                let dSq = (px - place.x) * (px - place.x) + (pz - place.z) * (pz - place.z)
                if dSq < bestDistSq {
                    bestDistSq = dSq
                    let q = geom.points[i + 1]
                    let qx = Float((Double(q.x) - origin.x) / unitsPerMetre)
                    let qz = Float((Double(q.y) - origin.y) / unitsPerMetre)
                    best = (Float(Double(p.z) / unitsPerMetre) + railLift, atan2(qz - pz, qx - px))
                }
            }
        }
        return best
    }

    private static func addQuadPlatforms(
        specs: [QuadSceneLayoutSpec],
        world: GameWorld,
        origin: (x: Double, y: Double),
        centerX: Float,
        centerZ: Float,
        radius: Float,
        underLandmarks: [StationID: StationLandmarkSite.Platforms],
        mesh: inout Scene3DMesh
    ) {
        let segments = QuadScenePlatformSolver.solvePlatforms(
            specs: specs, world: world, originX: origin.x, originY: origin.y, railLift: railLift
        )
        let rLimit = radius + 600.0
        let yellowWidth = Float(Map3DTrackLayout.platformYellowStripWidthMetres)
        let fenceH = Float(Map3DTrackLayout.closedFenceHeightMetres)
        let postSpacing = Float(Map3DTrackLayout.closedFencePostSpacingMetres)

        for seg in segments where seg.spine.count >= 2 {
            let mid = seg.spine[seg.spine.count / 2]
            if abs(mid.x - centerX) > rLimit || abs(mid.z - centerZ) > rLimit { continue }
            // Decision 2289.
            if underLandmarks[seg.station]?.suppresses(seg.structure) == true { continue }

            // 1. Single explicit platform slab with closed ends.
            mesh.addPolylineRibbon(
                along: seg.spine,
                widths: seg.widths,
                offsets: seg.slabOffsets,
                topLift: seg.platformHeight,
                bottomLift: seg.platformHeight - seg.slabDepth,
                topColor: Scene3DPalette.platform,
                sideColor: Scene3DPalette.concrete,
                topSurface: .concrete,
                sideSurface: .concrete,
                capStart: true,
                capEnd: true,
                capColor: Scene3DPalette.concrete
            )

            // 2. Open faces: yellow tactile safety strip (`nightLit`).
            for open in seg.openEdges where open.line.count >= 2 {
                mesh.addPolylineRibbon(
                    along: open.line,
                    width: yellowWidth,
                    offset: open.offset,
                    topLift: open.platformHeight + 0.01,
                    bottomLift: open.platformHeight - 0.01,
                    topColor: Scene3DPalette.platformEdge,
                    sideColor: Scene3DPalette.platformEdge,
                    topSurface: .nightLit,
                    sideSurface: .nightLit
                )
            }

            // 3. Closed faces: 1.15 m steel safety fence ONLY (zero yellow strip).
            for closed in seg.closedFences where closed.line.count >= 2 {
                mesh.addPolylineRibbon(
                    along: closed.line,
                    width: 0.08,
                    offset: closed.offset,
                    topLift: closed.platformHeight + fenceH,
                    bottomLift: closed.platformHeight + fenceH - 0.08,
                    topColor: Scene3DPalette.steel,
                    sideColor: Scene3DPalette.steel,
                    topSurface: .plain,
                    sideSurface: .plain
                )
                mesh.addPolylineRibbon(
                    along: closed.line,
                    width: 0.06,
                    offset: closed.offset,
                    topLift: closed.platformHeight + fenceH * 0.54,
                    bottomLift: closed.platformHeight + fenceH * 0.54 - 0.06,
                    topColor: Scene3DPalette.steel,
                    sideColor: Scene3DPalette.steel,
                    topSurface: .plain,
                    sideSurface: .plain
                )
                // Vertical posts every 2.5 m along the closed face.
                var dists: [Float] = [0]
                for idx in 1..<closed.line.count {
                    dists.append(dists[idx - 1] + (closed.line[idx] - closed.line[idx - 1]).horizontalLength)
                }
                let totalLen = dists.last ?? 0
                if totalLen > 0.1 {
                    let count = max(1, Int((totalLen / postSpacing).rounded(.up)))
                    for step in 0...count {
                        let targetD = min(totalLen, totalLen * Float(step) / Float(count))
                        var segIdx = 1
                        while segIdx < closed.line.count - 1, dists[segIdx] < targetD { segIdx += 1 }
                        let a = closed.line[segIdx - 1], b = closed.line[segIdx]
                        let span = dists[segIdx] - dists[segIdx - 1]
                        let t = span > 1e-5 ? min(max((targetD - dists[segIdx - 1]) / span, 0), 1) : 0
                        let pt = a + (b - a) * t
                        let fwd = (b - a).normalizedHorizontal ?? QuadSceneVec3(1, 0, 0)
                        let right = fwd.horizontalRight
                        let yaw = atan2(fwd.z, fwd.x)
                        mesh.addBox(
                            cx: pt.x + right.x * closed.offset,
                            cz: pt.z + right.z * closed.offset,
                            halfW: 0.04,
                            halfD: 0.04,
                            y0: pt.y + closed.platformHeight,
                            y1: pt.y + closed.platformHeight + fenceH,
                            yaw: yaw,
                            wallColor: Scene3DPalette.rail,
                            roofColor: Scene3DPalette.rail,
                            wallSurface: .plain,
                            roofSurface: .plain
                        )
                    }
                }
            }
        }
    }

    private static func addBuildings(
        world: GameWorld, origin: (x: Double, y: Double),
        centerX: Float, centerZ: Float, radius: Float,
        trackClearBoxes: [ClearBox], applyTaipeiDecor: Bool, terrain: Scene3DTerrain, mesh: inout Scene3DMesh
    ) {
        let walls: [UInt32] = [
            Scene3DPalette.terrazzo,
            Scene3DPalette.cream,
            Scene3DPalette.paleWarm,
            Scene3DPalette.paleBlue,
            Scene3DPalette.paleTerracotta,
            Scene3DPalette.redBrick,
        ]
        let roofs: [UInt32] = [
            Scene3DPalette.cityRoof,
            Scene3DPalette.concrete,
            Scene3DPalette.parapet,
        ]

        // Landmark exclusion circles (scene metres relative to Station 0):
        // Taipei Main Station, Shin Kong Life Tower, North Gate, Presidential Office,
        // Ximen Red House, CKS Memorial / Liberty Square, East/South Gates, Taipei 101, SYS Hall.
        let landmarkClears: [(x: Float, z: Float, r: Float)] = [
            (0.0, 0.0, 80.0),          // A1 Airport MRT Station
            (297.2, 112.4, 115.0),     // Taipei Main Station
            (115.3, 305.1, 75.0),      // Shin Kong Life Tower
            (-297.0, 111.1, 55.0),     // North Gate
            (-220.2, 972.5, 115.0),    // Presidential Office
            (-770.0, 740.0, 65.0),     // Ximen Red House
            (761.3, 1563.1, 130.0),    // CKS Memorial Hall
            (360.0, 1345.0, 90.0),     // Liberty Square Gate
            (410.0, 1495.0, 95.0),     // National Theater
            (510.0, 1305.0, 95.0),     // National Concert Hall
            (355.0, 1080.0, 50.0),     // East Gate
            (85.0, 1510.0, 50.0),      // South Gate
            (-615.0, 1315.0, 45.0),    // Small South Gate
            (5081.8, 1645.4, 125.0),   // Taipei 101
            (4652.0, 972.0, 115.0),    // Sun Yat-sen Memorial Hall
        ]

        func isCleared(x: Float, z: Float) -> Bool {
            // Decision 2606: Taipei's river, parks, avenues and landmarks are
            // in Taipei alone: elsewhere they left the houses out.
            if applyTaipeiDecor {
                if isInRiver(x: x, z: z) || isInTaipeiPark(x: x, z: z) { return true }
                // Keep major avenues clear
                if abs(z - 215.0) < 32.0 && x > -1100 && x < 5400 { return true }
                if abs(z + 15.0) < 28.0 && x > -1100 && x < 5400 { return true }
                if abs(x - 560.0) < 28.0 && z > -1600 && z < 2600 { return true }
                if abs(x + 370.0) < 28.0 && z > -400 && z < 2000 { return true }
                for lm in landmarkClears {
                    let dx = x - lm.x, dz = z - lm.z
                    if dx * dx + dz * dz < lm.r * lm.r { return true }
                }
            }
            for box in trackClearBoxes {
                if x >= box.minX && x <= box.maxX && z >= box.minZ && z <= box.maxZ { return true }
            }
            return false
        }

        /// Decision 2606: the ground at the lowest of a building's four
        /// corners, where its walls begin: on a slope they began a metre under
        /// its middle, over the ground at the corner lowest down. The ground is
        /// drawn in squares of 120 m, which may lie lower than it is.
        func footing(x: Float, z: Float, halfW: Float, halfD: Float) -> Float {
            func ground(_ x: Float, _ z: Float) -> Float {
                min(groundHeightMetres(world: world, worldX: origin.x + Double(x) * unitsPerMetre, worldY: origin.y + Double(z) * unitsPerMetre),
                    terrain.height(x: x, z: z))
            }
            return min(ground(x - halfW, z - halfD), ground(x + halfW, z - halfD), ground(x - halfW, z + halfD), ground(x + halfW, z + halfD)) - 0.5
        }

        // 5a. Real GameCore buildings within radius
        let cellMetres = Float(Double(Land.cellLength) / unitsPerMetre)
        for building in world.buildings.all {
            guard let cell = building.cells.first else { continue }
            let wx = (Double(cell.column) + 0.5) * Double(Land.cellLength)
            let wy = (Double(cell.row) + 0.5) * Double(Land.cellLength)
            let bx = Float((wx - origin.x) / unitsPerMetre)
            let bz = Float((wy - origin.y) / unitsPerMetre)
            if abs(bx - centerX) > radius || abs(bz - centerZ) > radius { continue }
            if isCleared(x: bx, z: bz) { continue }
            let g = groundHeightMetres(world: world, worldX: wx, worldY: wy)
            let hHash = hash2D(cell.column, cell.row, salt: 11)
            let stories = Float(2 + Int(building.density.rawValue) * 2 + Int(hHash % 4))
            let height = stories * 3.4
            let hw = min(cellMetres * 0.34, 14.0 + Float((hHash >> 8) % 9))
            let hd = min(cellMetres * 0.34, 14.0 + Float((hHash >> 16) % 9))
            let wall = walls[Int((hHash >> 24) % UInt64(walls.count))]
            let roof = roofs[Int((hHash >> 32) % UInt64(roofs.count))]
            let seed = UInt8(truncatingIfNeeded: hHash)
            let isCurtain = building.density >= .d3 || (wall == Scene3DPalette.paleBlue && stories >= 6)
            mesh.addBox(
                cx: bx, cz: bz, halfW: hw, halfD: hd, y0: min(g, footing(x: bx, z: bz, halfW: hw, halfD: hd)), y1: g + height,
                wallColor: wall, roofColor: roof,
                wallSurface: isCurtain ? .urbanCurtainWall : .urbanFloorWall,
                roofSurface: .concrete,
                seed: seed
            )
        }

        // 5b. Deterministic low-poly Taipei urban blocks around Taipei Main Station
        //     and Xinyi / Taipei 101 so the Taipei 3D vista has authentic urban density
        //     around the real GamePresentation landmarks.
        //     Skipped on non-Taipei worlds (decision 1682).
        guard applyTaipeiDecor else { return }
        struct District {
            let cx: Float, cz: Float, halfSpanX: Float, halfSpanZ: Float, step: Float, maxHeight: Float
        }
        let districts: [District] = [
            // Central Taipei around Taipei Main Station / Zhongxiao W Rd / Ximending / CKS
            District(cx: 180, cz: 320, halfSpanX: 1450, halfSpanZ: 1250, step: 78, maxHeight: 54),
            // Xinyi CBD around Taipei 101
            District(cx: 5020, cz: 1580, halfSpanX: 760, halfSpanZ: 760, step: 86, maxHeight: 105),
            // Sanchong side west of Tamsui River
            District(cx: -2600, cz: -450, halfSpanX: 720, halfSpanZ: 720, step: 92, maxHeight: 38),
        ]

        for (dIdx, dist) in districts.enumerated() {
            if abs(dist.cx - centerX) > radius + dist.halfSpanX { continue }
            if abs(dist.cz - centerZ) > radius + dist.halfSpanZ { continue }
            let cols = Int((dist.halfSpanX * 2) / dist.step)
            let rows = Int((dist.halfSpanZ * 2) / dist.step)
            for rz in 0...rows {
                let bz = dist.cz - dist.halfSpanZ + Float(rz) * dist.step
                for cxIdx in 0...cols {
                    let bx = dist.cx - dist.halfSpanX + Float(cxIdx) * dist.step
                    let h = hash2D(cxIdx + dIdx * 997, rz, salt: 1184)
                    // Leave ~25% breathing space for side streets & courtyards
                    if (h & 3) == 0 { continue }
                    let jx = Float(Int((h >> 4) % 17) - 8)
                    let jz = Float(Int((h >> 9) % 17) - 8)
                    let px = bx + jx
                    let pz = bz + jz
                    if isCleared(x: px, z: pz) { continue }

                    let wx = origin.x + Double(px) * unitsPerMetre
                    let wy = origin.y + Double(pz) * unitsPerMetre
                    let g = groundHeightMetres(world: world, worldX: wx, worldY: wy)

                    // Height tapers gracefully with distance from district core
                    let dCore = ((px - dist.cx) * (px - dist.cx) + (pz - dist.cz) * (pz - dist.cz)).squareRoot()
                    let falloff = max(0.32, 1.0 - dCore / (dist.halfSpanX * 1.25))
                    let rawH = 12.0 + Float((h >> 14) % 100) / 100.0 * (dist.maxHeight - 12.0)
                    let height = max(10.0, rawH * falloff)
                    let hw = 13.0 + Float((h >> 22) % 14)
                    let hd = 13.0 + Float((h >> 27) % 14)
                    let wall = walls[Int((h >> 32) % UInt64(walls.count))]
                    let roof = roofs[Int((h >> 37) % UInt64(roofs.count))]
                    let seed = UInt8(truncatingIfNeeded: h >> 41)
                    let isCurtain = (dIdx == 1 && height > 30.0)
                        || (wall == Scene3DPalette.paleBlue && height > 24.0)
                        || ((h & 7) == 5 && height > 34.0)

                    mesh.addBox(
                        cx: px, cz: pz, halfW: hw, halfD: hd, y0: min(g, footing(x: px, z: pz, halfW: hw, halfD: hd)), y1: g + height,
                        wallColor: wall, roofColor: roof,
                        wallSurface: isCurtain ? .urbanCurtainWall : .urbanFloorWall,
                        roofSurface: .concrete,
                        seed: seed
                    )
                    // Stepped rooftop mechanical penthouse on taller towers
                    if height > 26.0 {
                        mesh.addBox(
                            cx: px, cz: pz, halfW: hw * 0.52, halfD: hd * 0.52,
                            y0: g + height, y1: g + height + 4.2,
                            wallColor: roof, roofColor: Scene3DPalette.concrete,
                            wallSurface: .concrete, roofSurface: .concrete, seed: seed
                        )
                    }
                }
            }
        }
    }
}

// MARK: - C ABI exports (Decision 1184, Android Spike 3)

/// The 3D scene origin in world units (`1/64 m`): Station 0 when present, else
/// the map centre. Returns 1 on success, 0 for a null handle.
@c(rg_world_scene_origin)
public func worldSceneOrigin(
    _ handle: UnsafeMutableRawPointer?,
    _ originX: UnsafeMutablePointer<Double>?,
    _ originY: UnsafeMutablePointer<Double>?
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return 0 }
    originX?.pointee = box.sceneOrigin.x
    originY?.pointee = box.sceneOrigin.y
    return 1
}

/// Writes every placed train in 3D scene metres (`RG_TRAIN_3D_STRIDE = 8` floats
/// per train: id, x, y, z, yawRadians, state, cars, carPitchMetres). Writes at
/// most `capacity` trains and returns total placed train count.
@c(rg_world_trains_3d)
public func worldTrains3D(
    _ handle: UnsafeMutableRawPointer?,
    _ out: UnsafeMutablePointer<Float>?,
    _ capacity: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return 0 }
    let ox = box.sceneOrigin.x
    let oy = box.sceneOrigin.y
    let upm = Double(WorldCoordinate.unitsPerMetre)
    var count = 0
    for train in box.world.trains {
        guard let position = train.position, let location = box.world.location(of: position) else { continue }
        if let out, count < Int(capacity) {
            let x = Float((Double(location.position.x) - ox) / upm)
            let y = Float(Double(location.position.z) / upm) + Scene3DBuilder.railLift
            let z = Float((Double(location.position.y) - oy) / upm)
            let yaw = Float(atan2(Double(location.direction.dy), Double(location.direction.dx)))
            let at = out + count * train3DStride
            at[0] = Float(train.id.rawValue)
            at[1] = x
            at[2] = y
            at[3] = z
            at[4] = yaw
            at[5] = Float(trainState(train))
            at[6] = Float(train.cars)
            at[7] = Float(Double(train.carPitch) / upm)
        }
        count += 1
    }
    return Int32(count)
}

/// Builds (or reuses cached) static 3D Taipei/corridor scene mesh centred near
/// `(centerX, centerZ)` with detail radius `radiusMetres`. Always writes total
/// vertex & index counts to `outVertexCount` and `outIndexCount`. Copies data
/// only when `outVertices != nil && outIndices != nil` and capacities suffice.
/// Returns 1 on success, 0 on invalid handle.
@c(rg_world_scene_mesh)
public func worldSceneMesh(
    _ handle: UnsafeMutableRawPointer?,
    _ centerX: Float,
    _ centerZ: Float,
    _ radiusMetres: Float,
    _ outVertices: UnsafeMutableRawPointer?,
    _ vertexCapacity: Int32,
    _ outIndices: UnsafeMutablePointer<UInt32>?,
    _ indexCapacity: Int32,
    _ outVertexCount: UnsafeMutablePointer<Int32>?,
    _ outIndexCount: UnsafeMutablePointer<Int32>?
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return 0 }
    let quadSignature = QuadSceneLayoutRegistry.signature(in: box.world)
    let key = WorldBox.Scene3DCacheKey(
        centerX: centerX, centerZ: centerZ, radius: radiusMetres, quadSignature: quadSignature,
        cantSignature: Map3DTrackCantSignature(world: box.world)
    )
    let mesh: Scene3DMesh
    if let cached = box.cachedScene3D, box.cachedScene3DKey == key {
        mesh = cached
    } else {
        // Decision 2349: kept, so the trains stand as these rails do.
        box.drawnTrackCant = Map3DTrackCantField(world: box.world)
        mesh = Scene3DBuilder.build(world: box.world, centerX: centerX, centerZ: centerZ, radiusMetres: radiusMetres, origin: box.sceneOrigin,
                                    stationLandmarks: box.stationLandmarks, cant: box.drawnTrackCant, tunnels: box.tunnels)
        box.cachedScene3D = mesh
        box.cachedScene3DKey = key
    }
    let vCount = Int32(mesh.vertices.count)
    let iCount = Int32(mesh.indices.count)
    outVertexCount?.pointee = vCount
    outIndexCount?.pointee = iCount
    if let outVertices, let outIndices, vertexCapacity >= vCount, indexCapacity >= iCount {
        mesh.vertices.withUnsafeBytes { src in
            if let base = src.baseAddress {
                outVertices.copyMemory(from: base, byteCount: src.count)
            }
        }
        mesh.indices.withUnsafeBufferPointer { src in
            if let base = src.baseAddress {
                outIndices.update(from: base, count: src.count)
            }
        }
        // Decision 2606: kept only between being counted and being copied out:
        // the caller has it now, and asks again only for another.
        box.cachedScene3D = nil
        box.cachedScene3DKey = nil
    }
    return 1
}

// MARK: - Day-night lighting bridge (Decision 1185)

/// Total `Float` values written by ``rg_world_lighting_3d(_:_:)``, matching
/// `RG_LIGHTING_3D_FLOATS` in `GameCoreC.h`.
public let lighting3DFloats = 32

/// Decision 2512: the place a world's sky is worked out for, and its clock
/// (`Map3DSunPlace`, decision 813).
public struct Scene3DSunPlace: Equatable, Sendable {
    /// Degrees, north and east positive.
    public let latitude: Double
    public let longitude: Double
    /// The clock's offset from UTC, minutes, out of and in summer time.
    public let standardOffset: Int
    public let summerOffset: Int

    public init(latitude: Double, longitude: Double, standardOffset: Int, summerOffset: Int? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.standardOffset = standardOffset
        self.summerOffset = summerOffset ?? standardOffset
    }

    /// Taipei Main Station, for a world that lies nowhere on the Earth.
    public static let taipei = Scene3DSunPlace(latitude: 25.0478, longitude: 121.5170, standardOffset: 480)

    /// The middle of `world`'s map.
    public init(world: GameWorld) {
        self = world.geoAnchor.map(Self.init(anchor:)) ?? .taipei
    }

    /// UTC+8 in Taiwan and Hong Kong, Finland's UTC+2 with summer time, and
    /// elsewhere the nearest whole hour of the longitude.
    public init(anchor: GeoAnchor) {
        let latitude = Double(anchor.latitude) / 10_000_000, longitude = Double(anchor.longitude) / 10_000_000
        let finland = 59.5...70.2 ~= latitude && 19.0...31.6 ~= longitude
        let chinaCoast = 21.5...26.5 ~= latitude && 113.8...122.5 ~= longitude
        let offset = chinaCoast ? 480 : finland ? 120 : Int((longitude / 15).rounded()) * 60
        self.init(latitude: latitude, longitude: longitude, standardOffset: offset, summerOffset: finland ? 180 : nil)
    }

    /// The clock's offset on `day` (1 to 365): Europe's summer time runs from
    /// 29 March to 25 October, 2026's dates.
    public func utcOffsetMinutes(onDay day: Int) -> Int {
        88..<298 ~= day ? summerOffset : standardOffset
    }
}

/// Decision 2512: where the sun stands over a place on the game's day: the NOAA
/// Solar Calculator's sums, as `Map3DSunPath` (decision 813) has them, without
/// Foundation. `Scene3DSunPathTests` holds the two to each other.
public enum Scene3DSunPath {
    public struct Position: Equatable, Sendable {
        /// Degrees above the horizon (no refraction), and round from the north through the east.
        public let elevation: Double
        public let azimuth: Double
        /// Degrees from the true noon, negative in the morning.
        public let hourAngle: Double
        public let declination: Double

        /// The true noon's elevation at `latitude`.
        public func highest(atLatitude latitude: Double) -> Double { 90 - abs(latitude - declination) }
    }

    static let rad = Double.pi / 180
    /// 1 January 2026, 00:00 UTC, as a Julian day: every game year's sun is 2026's.
    static let yearStart = 2_461_041.5

    /// The day of 2026 (1 to 365) with game day `day`'s month and date; 29 February is its 28th.
    public static func realDayOfYear(gameDay day: Int64) -> Int {
        let date = GameCalendar.date(ofDay: day)
        let lengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return lengths[..<(date.month - 1)].reduce(0, +) + min(date.day, lengths[date.month - 1])
    }

    /// Where the sun stands at `minute` of the place's clock on `day` (1 to 365).
    public static func position(day: Int, minute: Double, at place: Scene3DSunPlace) -> Position {
        let utcMinutes = minute - Double(place.utcOffsetMinutes(onDay: day))
        let jd = yearStart + Double(day - 1) + utcMinutes / 1_440
        let sun = Self.sun(julianDay: jd)
        var ofDay = (jd + 0.5).truncatingRemainder(dividingBy: 1) * 1_440
        if ofDay < 0 { ofDay += 1_440 }
        var trueSolar = (ofDay + sun.equationOfTime + 4 * place.longitude + 1_440).truncatingRemainder(dividingBy: 1_440)
        if trueSolar < 0 { trueSolar += 1_440 }
        let hourAngle = trueSolar / 4 - 180
        let lat = place.latitude * rad, dec = sun.declination * rad
        let cosZenith = sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(hourAngle * rad)
        // Held within ±1: rounding takes them past it at the poles, at noon and at midnight.
        let zenith = acos(min(max(cosZenith, -1), 1))
        let denominator = cos(lat) * sin(zenith)
        var azimuth: Double = place.latitude > 0 ? 180 : 0
        if abs(denominator) > 1e-9 {
            let turn = acos(min(max((sin(lat) * cos(zenith) - sin(dec)) / denominator, -1), 1)) / rad
            azimuth = (hourAngle > 0 ? turn + 180 : 540 - turn).truncatingRemainder(dividingBy: 360)
        }
        return Position(elevation: 90 - zenith / rad, azimuth: azimuth, hourAngle: hourAngle, declination: sun.declination)
    }

    /// The sun's declination (degrees) and the equation of time (minutes).
    private static func sun(julianDay jd: Double) -> (declination: Double, equationOfTime: Double) {
        let t = (jd - 2_451_545) / 36_525
        let l0 = (280.46646 + t * (36_000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let m = 357.52911 + t * (35_999.05029 - 0.0001537 * t)
        let e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let c = sin(m * rad) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(2 * m * rad) * (0.019993 - 0.000101 * t) + sin(3 * m * rad) * 0.000289
        let omega = 125.04 - 1_934.136 * t
        let apparentLongitude = l0 + c - 0.00569 - 0.00478 * sin(omega * rad)
        let seconds = 21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))
        let obliquity = 23 + (26 + seconds / 60) / 60 + 0.00256 * cos(omega * rad)
        let declination = asin(sin(obliquity * rad) * sin(apparentLongitude * rad)) / rad
        let half = tan(obliquity / 2 * rad), y = half * half
        let a = y * sin(2 * l0 * rad) - 2 * e * sin(m * rad) + 4 * e * y * sin(m * rad) * cos(2 * l0 * rad)
        let b = 0.5 * y * y * sin(4 * l0 * rad) + 1.25 * e * e * sin(2 * m * rad)
        return (declination, 4 * (a - b) / rad)
    }
}

/// Pure-GameCore + C math port of `Map3DLighting` (`minute:`) and
/// `Map3DNightGlow` (Decision 1083) so Android Filament receives the exact
/// solar arc, hemisphere colours, night factor, and colour-temperature grade
/// without pulling `Foundation` / ICU into `libGameCoreC.so`.
public enum Scene3DLighting {
    private struct Key {
        let hour: Float
        let zenith: UInt32
        let sky: UInt32
        let sun: UInt32
        let ground: UInt32
        let ambient: Float
        let sunStrength: Float
        let night: Float
    }

    private static let keys: [Key] = [
        Key(hour: 0,    zenith: 0x06141C, sky: 0x163742, sun: 0x9FD0D8, ground: 0x2C4A52, ambient: 0.75, sunStrength: 1.0,  night: 1.0),
        Key(hour: 5,    zenith: 0x0E1C2A, sky: 0x2C4553, sun: 0xF4BD92, ground: 0x3E5560, ambient: 0.75, sunStrength: 1.0,  night: 1.0),
        Key(hour: 6.5,  zenith: 0x6F89B3, sky: 0xF0C1A0, sun: 0xFFB98A, ground: 0x958071, ambient: 1.0,  sunStrength: 1.0,  night: 0.35),
        Key(hour: 8,    zenith: 0x86ACD6, sky: 0xE4E3D8, sun: 0xFFE2BC, ground: 0xA69986, ambient: 1.2,  sunStrength: 2.3,  night: 0.0),
        Key(hour: 12,   zenith: 0x78A5D6, sky: 0xDDE6E8, sun: 0xFFF1DC, ground: 0xA79987, ambient: 1.3,  sunStrength: 2.6,  night: 0.0),
        Key(hour: 15.5, zenith: 0x86A9CF, sky: 0xF4D4AC, sun: 0xFFBF78, ground: 0xC39F80, ambient: 1.2,  sunStrength: 2.85, night: 0.0),
        Key(hour: 17.5, zenith: 0x8494B8, sky: 0xF6BB8C, sun: 0xFFB276, ground: 0xA47C63, ambient: 1.0,  sunStrength: 1.9,  night: 0.12),
        Key(hour: 18.5, zenith: 0x38466E, sky: 0xD88A74, sun: 0xFF9C78, ground: 0x5F5F74, ambient: 1.0,  sunStrength: 0.35, night: 0.7),
        Key(hour: 20,   zenith: 0x0A1824, sky: 0x1E3F4B, sun: 0x9FD0D8, ground: 0x2F4D56, ambient: 0.75, sunStrength: 1.0,  night: 1.0),
        Key(hour: 24,   zenith: 0x06141C, sky: 0x163742, sun: 0x9FD0D8, ground: 0x2C4A52, ambient: 0.75, sunStrength: 1.0,  night: 1.0),
    ]

    private static func smoothstep(_ lo: Float, _ hi: Float, _ x: Float) -> Float {
        let t = min(max((x - lo) / (hi - lo), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func normalize(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
        let len = (x * x + y * y + z * z).squareRoot()
        return len > 1e-6 ? SIMD3(x / len, y / len, z / len) : SIMD3(0, 1, 0)
    }

    private static func rgb(_ hex: UInt32) -> SIMD3<Float> {
        SIMD3(Float((hex >> 16) & 0xFF), Float((hex >> 8) & 0xFF), Float(hex & 0xFF)) / 255.0
    }

    private static func tinted(_ colour: SIMD3<Float>, share: Float, scale: Float) -> SIMD3<Float> {
        (SIMD3<Float>(repeating: 1) + (colour - SIMD3<Float>(repeating: 1)) * share) * scale
    }

    /// The keyframes at an hour, or mixed of several.
    private struct Keyed {
        var zenith: SIMD3<Float>, sky: SIMD3<Float>, sun: SIMD3<Float>, ground: SIMD3<Float>
        var ambient: Float, sunStrength: Float, night: Float

        func mixed(with other: Keyed, _ share: Float) -> Keyed {
            Keyed(
                zenith: zenith + (other.zenith - zenith) * share, sky: sky + (other.sky - sky) * share,
                sun: sun + (other.sun - sun) * share, ground: ground + (other.ground - ground) * share,
                ambient: ambient + (other.ambient - ambient) * share,
                sunStrength: sunStrength + (other.sunStrength - sunStrength) * share, night: night + (other.night - night) * share
            )
        }
    }

    private static func keyed(hour: Float) -> Keyed {
        var idx = 1
        while idx < keys.count - 1 && keys[idx].hour <= hour { idx += 1 }
        let a = keys[idx - 1], b = keys[idx]
        func alone(_ k: Key) -> Keyed {
            Keyed(zenith: rgb(k.zenith), sky: rgb(k.sky), sun: rgb(k.sun), ground: rgb(k.ground),
                  ambient: k.ambient, sunStrength: k.sunStrength, night: k.night)
        }
        return alone(a).mixed(with: alone(b), b.hour > a.hour ? min(max((hour - a.hour) / (b.hour - a.hour), 0), 1) : 0)
    }

    private static let moonLight = normalize(0.2, 1.0, 0.3)

    /// The 32 lighting floats of `Map3DLighting(minute:)` + `Map3DNightGlow`: the sun
    /// up at 06:00 and down at 18:00 whatever the day and the place.
    public static func computeFloats(secondsInDay: Double) -> [Float] {
        let hour = Float(wrapped(secondsInDay) / 3600.0)

        // Solar & moon light direction (matching Map3DLighting.init(minute:)).
        let dayShare = (hour - 6.0) / 12.0
        let angle = Float.pi * min(max(dayShare, 0), 1)
        let elevation = max(sinf(angle), 0.08) * 1.15
        let sunLightVec = normalize(cosf(angle), elevation, 0.45 * sinf(angle))
        let fromEdge = min(abs(hour - 6.0), abs(hour - 18.0)) / 0.5
        let isDay = dayShare > 0 && dayShare < 1
        let sunShare = fromEdge >= 1 ? (isDay ? 1 : 0) : 0.5 + (isDay ? 0.5 : -0.5) * fromEdge
        let sunDir = normalize(
            sunLightVec.x * sunShare + moonLight.x * (1 - sunShare),
            sunLightVec.y * sunShare + moonLight.y * (1 - sunShare),
            sunLightVec.z * sunShare + moonLight.z * (1 - sunShare)
        )

        // Unclamped solar elevation on sky arc (Map3DSky.path(at: dayShare, rise: 1.15)).
        let skyAngle = Float.pi * dayShare
        let skySun = normalize(cosf(skyAngle), 1.15 * sinf(skyAngle), 0.45 * sinf(skyAngle))
        return floats(keyed(hour: hour), hour: hour, sunDir: sunDir, skySunY: skySun.y)
    }

    /// Decision 2512: the same 32 floats at `secondsInDay` of `place`'s clock on `day`
    /// (1 to 365) of the year, the sun where it stands there then (`Map3DLighting(at:place:)`,
    /// decision 813).
    ///
    /// The keyframes are the hours of a day at 25° N in March; the sun's height now is
    /// read as the hour it stood that high on that day. The night's light stays the full
    /// moon's: the moon's phase (decision 942) is not worked out here.
    public static func computeFloats(secondsInDay: Double, day: Int, place: Scene3DSunPlace) -> [Float] {
        let seconds = wrapped(secondsInDay)
        let sun = Scene3DSunPath.position(day: day, minute: seconds / 60, at: place)
        let share = min(max(sin(sun.elevation * Scene3DSunPath.rad) / cos(25 * Scene3DSunPath.rad), -1), 1)
        let hours = Float(asin(share) / Scene3DSunPath.rad / 15)
        let light = keyed(hour: 6 + hours).mixed(with: keyed(hour: 18 - hours), eveningShare(hourAngle: sun.hourAngle))
            .mixed(with: polarNoon, polarNoonShare(elevation: sun.elevation, highest: sun.highest(atLatitude: place.latitude)))
        // Never lower than about 5°, so no shadow lies across the whole map; within
        // 6.8° of the horizon it turns from the sun to the moon.
        let lit = direction(elevation: max(sun.elevation, 5.3), azimuth: sun.azimuth)
        let sunShare = Float(min(max(0.5 + 0.5 * sun.elevation / 6.8, 0), 1))
        let way = lit * sunShare + moonLight * (1 - sunShare)
        return floats(light, hour: Float(seconds / 3600.0), sunDir: normalize(way.x, way.y, way.z),
                      skySunY: direction(elevation: sun.elevation, azimuth: sun.azimuth).y)
    }

    private static func wrapped(_ secondsInDay: Double) -> Double {
        let day = Double(GameTime.secondsPerDay), rest = secondsInDay.truncatingRemainder(dividingBy: day)
        return rest < 0 ? rest + day : rest
    }

    /// The long blue twilight round noon of a day whose sun hardly rises (`Map3DLighting.polarNoon`).
    private static let polarNoon = Keyed(
        zenith: rgb(0x4F6E9E), sky: rgb(0xC4B4C8), sun: rgb(0xFFB8A0), ground: rgb(0x7082A6), ambient: 1.05, sunStrength: 0.45, night: 0.3
    )

    /// How much of ``polarNoon`` the light takes: all of it on a day whose sun climbs no
    /// higher than 4°, none at 14°, while the sun is less than some 9° under the horizon.
    private static func polarNoonShare(elevation: Double, highest: Double) -> Float {
        Float((1 - smooth(4, 14, highest)) * smooth(-9, -3, elevation))
    }

    /// How much of the evening's keys the light takes: none in the morning, all of them in
    /// the afternoon, turning over two hours either side of the true noon and midnight.
    private static func eveningShare(hourAngle: Double) -> Float {
        if hourAngle > 150 { return Float(1 - 0.5 * smooth(150, 180, hourAngle)) }
        if hourAngle < -150 { return Float(0.5 * (1 - smooth(-180, -150, hourAngle))) }
        return Float(smooth(-30, 30, hourAngle))
    }

    private static func smooth(_ low: Double, _ high: Double, _ x: Double) -> Double {
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// East is +x, south +z.
    private static func direction(elevation: Double, azimuth: Double) -> SIMD3<Float> {
        let e = elevation * Scene3DSunPath.rad, a = azimuth * Scene3DSunPath.rad
        return SIMD3(Float(cos(e) * sin(a)), Float(sin(e)), Float(-cos(e) * cos(a)))
    }

    private static func floats(_ light: Keyed, hour: Float, sunDir: SIMD3<Float>, skySunY: Float) -> [Float] {
        let zenithRgb = light.zenith, skyRgb = light.sky, sunRgb = light.sun, groundRgb = light.ground
        let ambient = light.ambient, sunStrength = light.sunStrength, night = light.night
        let sunElevationDeg = asinf(min(max(skySunY, -1), 1)) * (180.0 / Float.pi)
        let daylight = 1.0 - min(max(night, 0), 1)
        let dayBoost = 1.0 + 0.12 * daylight
        let sunLight = sunRgb * (sunStrength * 0.16 * dayBoost)
        let skyLight = tinted(skyRgb, share: 0.3, scale: ambient * 0.5 * dayBoost)
        let groundLight = tinted(groundRgb, share: 0.5, scale: ambient * 0.5 * 0.8 * dayBoost)
        let lights = min(max(night * 1.4, 0), 1)

        // Decision 1083 colour temperature grade & warm ground glow.
        let warm = (1.0 - smoothstep(2.0, 14.0, sunElevationDeg)) * smoothstep(-8.0, 2.0, sunElevationDeg)
        let cool = 1.0 - smoothstep(-10.0, 0.0, sunElevationDeg)
        let one = SIMD3<Float>(repeating: 1)
        let warmTint = SIMD3<Float>(1.08, 0.98, 0.86)
        let coolTint = SIMD3<Float>(0.84, 0.94, 1.14)
        let grade = one + (warmTint - one) * warm + (coolTint - one) * cool
        let nightDepth = 1.0 - smoothstep(-8.0, 4.0, sunElevationDeg)
        let warmGlow = lights * (0.35 + 0.65 * nightDepth)

        let sunShown = smoothstep(-0.08, 0.04, skySunY)
        let sunTint = sunRgb * sunShown

        return [
            sunDir.x, sunDir.y, sunDir.z, lights,
            sunLight.x, sunLight.y, sunLight.z, night,
            skyLight.x, skyLight.y, skyLight.z, hour,
            groundLight.x, groundLight.y, groundLight.z, sunStrength,
            skyRgb.x, skyRgb.y, skyRgb.z, ambient,
            zenithRgb.x, zenithRgb.y, zenithRgb.z, sunElevationDeg,
            grade.x, grade.y, grade.z, warmGlow,
            sunTint.x, sunTint.y, sunTint.z, daylight,
        ]
    }
}

/// Time of day in simulation seconds since midnight (`0..<86400`), including
/// sub-second `pendingTenths` for smooth solar/ripple motion at any clock speed.
@c(rg_world_time_of_day)
public func worldTimeOfDay(_ handle: UnsafeMutableRawPointer?) -> Double {
    guard let clock = WorldBox.from(handle)?.world.clock else { return 12.0 * 3600.0 }
    let spd = GameTime.secondsPerDay
    let rem = clock.now.seconds % spd
    let secInDay = rem < 0 ? rem + spd : rem
    return Double(secInDay) + Double(clock.pendingTenths) * 0.1
}

/// Writes `RG_LIGHTING_3D_FLOATS` (32 floats) describing the sun, ambient
/// hemisphere, sky/fog colours, night intensity, and colour-temperature grade
/// for `world`'s simulation clock, its date and where its map lies on the Earth
/// (decision 2512). Returns 1 on success, 0 on null handle.
@c(rg_world_lighting_3d)
public func worldLighting3D(_ handle: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<Float>?) -> Int32 {
    guard let world = WorldBox.from(handle)?.world, let out else { return 0 }
    let now = world.clock.now.seconds, perDay = GameTime.secondsPerDay
    let gameDay = now / perDay - (now % perDay < 0 ? 1 : 0)
    let vals = Scene3DLighting.computeFloats(
        secondsInDay: worldTimeOfDay(handle), day: Scene3DSunPath.realDayOfYear(gameDay: gameDay), place: Scene3DSunPlace(world: world)
    )
    for i in 0..<vals.count {
        out[i] = vals[i]
    }
    return 1
}
