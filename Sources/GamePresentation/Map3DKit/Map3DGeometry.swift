// The native 3D map's geometry (ARCHITECTURE decision 229): plain arrays of
// vertices and triangles worked out from the world, which the app hands to
// Metal as they are. Nothing here draws or touches a GPU, so it runs and is
// tested on Linux; nothing is saved or written back.
//
// Space: metres, x east, y up, z south (the world's y), measured from an
// origin the scene picks (``Map3DScene/origin``) so a map 500 km wide keeps
// its precision in `Float`. Right-handed: x × y = z.

/// One corner of a triangle: where it is, which way its face looks, its
/// colour and its texture. Laid out as Metal reads it: 40 bytes, three
/// floats of position at 0, three of normal at 12, four bytes of colour
/// (red first) at 24, and three floats of texture at 28: where in its
/// layer (`u`, `v`, in repeats) and the layer (decision 231).
public struct Map3DVertex: Hashable, Sendable, Codable {
    public var x: Float
    public var y: Float
    public var z: Float
    public var nx: Float
    public var ny: Float
    public var nz: Float
    /// Red in the low byte, then green, blue and alpha.
    public var color: UInt32
    public var u: Float
    public var v: Float
    /// The ``Map3DSurface`` layer, or ``Map3DVertex/plain`` for the
    /// colour alone. Decision 242: plus 64 × (its material's layer + 1)
    /// when the face has a material (``Map3DPaint/detail``).
    public var layer: Float

    /// No texture: the colour alone.
    public static let plain: Float = -1
    /// No texture, and lit from within at night (a street light's head):
    /// the shader adds its colour as light, as much as the city's lights
    /// are on (``Map3DLighting/lights``).
    public static let glowing: Float = -2
    /// Decision 356 (2259: `u` how near the shore, 0 for water nobody
    /// marked): no texture, and water: the shader tilts it with
    /// ripples and mirrors the sky in it (``Map3DReflection``).
    public static let water: Float = -3
    /// Decision 833: water frozen over (a map under snow,
    /// ``Map3DSnowGround/ice``): drawn as ``plain``, matte, with no
    /// ripples and no sky in it, but still water to whatever asks where
    /// the water is (a ferry's quay, a coach's stand).
    public static let ice: Float = -4
    /// Decision 370: no texture, and a road's carriageway: the shader lights
    /// it with its street lights once the sky is dark (``Map3DLook``).
    public static let road: Float = -11
    /// Decision 370 (step 2): the landmarks' line patterns, drawn by the
    /// shader along the vertex's `u`, `v` (in metres): a curtain wall's
    /// mullions and floors,
    public static let curtainGlass: Float = -5
    /// a roof's tile rows,
    public static let roofTiles: Float = -8
    /// and a wall's floor lines (none on a roof).
    public static let floorLines: Float = -9
    /// Taipei 101's glass: floor lines as ``floorLines`` by day; after
    /// dark an even glow, brighter up to the top of each section, its `v`
    /// the metres below that top (none of the city's random windows).
    public static let towerGlass: Float = -10
    /// No texture, and lit warm after dark as a floodlit ledge is.
    public static let floodlit: Float = -12
    /// Decision 450: a train's window glass, which mirrors the sky and
    /// glints in the sun (``Map3DTrainMaterial``); its `u` the shade
    /// decision 439 baked into it (a shut-in pane mirrors less).
    public static let trainGlass: Float = -13
    /// Decision 450: a stainless train's body, its sheen and a soft mirror
    /// of the sky tinted by its own colour; `u` as ``trainGlass``.
    public static let trainSteel: Float = -14
    /// Decision 450: a train's window glass that is also lit from within at
    /// night (``glowing`` and ``trainGlass`` at once).
    public static let trainGlassLit: Float = -15

    /// Opt-in translucent native glass, drawn after opaque geometry. `u`
    /// is per-surface opacity and `v` the baked reflection shade. Colour
    /// alpha retains its stripe meaning. Existing train glass is unchanged.
    public static let transparentGlass: Float = -16
    public static let transparentGlassLit: Float = -17
    public var isTransparentGlass: Bool { layer == Self.transparentGlass || layer == Self.transparentGlassLit }

    /// Decision 721: no texture, and the player's line after dark: the
    /// night does not dim it and it is lit a little more (``Map3DNight``).
    /// A slab track's bed, a platform's edge line.
    public static let nightLit: Float = -20
    /// Decision 1299: plain-geometry road paint (centre lines, lane dashes,
    /// stop lines, boxes, kerbs, walkways, give-way triangles): gets the
    /// road-marking depth bias, distant anti-shimmer fade back into asphalt,
    /// night street-light pools and wet/snow weathering.
    public static let roadMarking: Float = -21

    /// Whether the vertex is lit from within at night.
    public var glows: Bool {
        (layer < -1.5 && layer > -2.5) || (layer < -14.5 && layer > -15.5) || layer == Self.transparentGlassLit
    }
    /// Decision 450: whether the vertex is a train's glass or stainless body.
    public var isTrainMaterial: Bool { layer < -12.5 && layer > -15.5 }
    /// Decision 356: whether the vertex is water.
    public var isWater: Bool { layer < -2.5 && layer > -3.5 }

    @inlinable public init(_ position: Map3DPoint, normal: Map3DPoint, color: UInt32, u: Float = 0, v: Float = 0, layer: Float = Map3DVertex.plain) {
        x = position.x
        y = position.y
        z = position.z
        nx = normal.x
        ny = normal.y
        nz = normal.z
        self.color = color
        self.u = u
        self.v = v
        self.layer = layer
    }

    @inlinable public var position: Map3DPoint { Map3DPoint(x, y, z) }

    /// The surface it is painted with, or `nil` for the colour alone.
    public var surface: Map3DSurface? { layer < 0 ? nil : Map3DSurface(rawValue: Int(layer) % Map3DPaint.detailStep) }

    /// Decision 242: the material under its surface, or `nil`.
    public var detail: Map3DSurface? {
        layer < 0 ? nil : Map3DSurface(rawValue: Int(layer) / Map3DPaint.detailStep - 1)
    }
}

/// Track 4a GPU vertex packing: 32 bytes per scene chunk vertex (down from
/// 40 bytes, -20%, power-of-2 cache-line aligned: 2 vertices per 64 B line).
/// - offset  0 (12 B): `x, y, z` (`Float32 × 3`) — exact scene metres
/// - offset 12 ( 4 B): `octX, octY` (`Int16 × 2`, `.short2Normalized`) — 16-bit octahedral unit normal
/// - offset 16 ( 4 B): `color` (`UInt32`, `.uchar4Normalized`) — RGBA8
/// - offset 20 ( 8 B): `u, v` (`Float32 × 2`, `.float2`) — exact Float32 UVs even 500 km from origin
/// - offset 28 ( 4 B): `layer` (`Int16`, `.short`) + `pad` (`Int16`) — exact integer surface/material layer
public struct Map3DPackedVertex: Hashable, Sendable {
    public var x: Float
    public var y: Float
    public var z: Float
    public var octX: Int16
    public var octY: Int16
    public var color: UInt32
    public var u: Float
    public var v: Float
    public var layer: Int16
    public var pad: Int16

    public init(_ vertex: Map3DVertex) {
        x = vertex.x
        y = vertex.y
        z = vertex.z
        let oct = Self.encodeOctNormal(nx: vertex.nx, ny: vertex.ny, nz: vertex.nz)
        octX = oct.x
        octY = oct.y
        color = vertex.color
        u = vertex.u
        v = vertex.v
        let clampedLayer = max(-32768.0, min(32767.0, Double(vertex.layer).rounded()))
        layer = Int16(clampedLayer)
        pad = 0
    }

    /// Unpacks this 32-byte GPU vertex back into a 40-byte CPU vertex.
    public var unpacked: Map3DVertex {
        Map3DVertex(
            Map3DPoint(x, y, z),
            normal: Self.decodeOctNormal(x: octX, y: octY),
            color: color,
            u: u,
            v: v,
            layer: Float(layer)
        )
    }

    /// Packs a chunk's vertices into 32-byte GPU vertices.
    public static func pack(_ vertices: [Map3DVertex]) -> [Map3DPackedVertex] {
        var out: [Map3DPackedVertex] = []
        out.reserveCapacity(vertices.count)
        for vertex in vertices {
            out.append(Map3DPackedVertex(vertex))
        }
        return out
    }

    /// Unpacks 32-byte GPU vertices back into 40-byte CPU vertices.
    public static func unpack(_ vertices: [Map3DPackedVertex]) -> [Map3DVertex] {
        var out: [Map3DVertex] = []
        out.reserveCapacity(vertices.count)
        for vertex in vertices {
            out.append(vertex.unpacked)
        }
        return out
    }

    /// Encodes a unit normal into 16-bit signed-normalized octahedral
    /// coordinates (`[-32767, 32767]`), matching `map3dDecodeOctNormal` in Metal.
    public static func encodeOctNormal(nx: Float, ny: Float, nz: Float) -> (x: Int16, y: Int16) {
        let len = (nx * nx + ny * ny + nz * nz).squareRoot()
        guard len > 1e-6 else { return (0, 32767) }
        let x = nx / len, y = ny / len, z = nz / len
        let l1 = abs(x) + abs(y) + abs(z)
        var ox = x / l1
        var oy = y / l1
        if z < 0 {
            let sx: Float = ox >= 0 ? 1 : -1
            let sy: Float = oy >= 0 ? 1 : -1
            let fx = (1 - abs(oy)) * sx
            let fy = (1 - abs(ox)) * sy
            ox = fx
            oy = fy
        }
        let qx = Int16(max(-32767, min(32767, (ox * 32767).rounded())))
        let qy = Int16(max(-32767, min(32767, (oy * 32767).rounded())))
        return (qx, qy)
    }

    /// Decodes a 16-bit octahedral normal back to a unit vector (for tests & validation).
    public static func decodeOctNormal(x: Int16, y: Int16) -> Map3DPoint {
        decodeOctNormal(max(-1.0, Float(x) / 32767.0), max(-1.0, Float(y) / 32767.0))
    }

    /// Decodes octahedral coordinates, each -1 to 1, to a unit vector.
    public static func decodeOctNormal(_ ex: Float, _ ey: Float) -> Map3DPoint {
        var nx = ex, ny = ey
        let nz = 1.0 - abs(ex) - abs(ey)
        if nz < 0 {
            let sx: Float = nx >= 0 ? 1 : -1
            let sy: Float = ny >= 0 ? 1 : -1
            let fx = (1 - abs(ny)) * sx
            let fy = (1 - abs(nx)) * sy
            nx = fx
            ny = fy
        }
        let len = (nx * nx + ny * ny + nz * nz).squareRoot()
        guard len > 1e-6 else { return Map3DPoint(0, 1, 0) }
        return Map3DPoint(nx / len, ny / len, nz / len)
    }

    /// Whether a mesh's index buffer fits in 16-bit unsigned indices (-50% RAM).
    public static func canUseUInt16Indices(vertexCount: Int) -> Bool {
        vertexCount <= Int(UInt16.max)
    }

    /// Converts 32-bit triangle indices into 16-bit indices when `vertexCount <= 65_535`.
    public static func packUInt16Indices(_ indices: [UInt32]) -> [UInt16] {
        var out: [UInt16] = []
        out.reserveCapacity(indices.count)
        for index in indices {
            out.append(UInt16(truncatingIfNeeded: index))
        }
        return out
    }
}

/// Decision 231: the textures of the 3D map, one layer each of the app's
/// `Map3DSurfaces.png`, in this order. Each is made from the reference
/// asset library's images, changed and mixed (the owner, 2026-10-15), and
/// tints with the vertex's colour where its mask says so: walls keep the
/// palette's colours, glass and shutters keep their own.
public enum Map3DSurface: Int, CaseIterable, Sendable {
    /// Soft spots on the ground and in parks.
    case grass
    /// Platforms and plazas: square pavers.
    case paving
    /// Track bed: gravel, a concrete sleeper every 0.6 m, made for a 5 m
    /// bed (the sleepers 2.1 m long in its middle).
    case ballast
    /// Viaducts, piers, portals, platform walls: formwork joints.
    case concrete
    /// Flat roofs.
    case roof
    /// Blank walls: the sides of row houses.
    case plaster
    /// A 透天厝 floor: a window behind an iron grille, an awning, an air
    /// conditioner.
    case homeWindows
    /// A 透天厝 floor with a balcony.
    case homeBalcony
    /// A shop's ground floor: signboard, glass, goods.
    case shopfront
    /// A ground floor closed by a rolling shutter (鐵捲門).
    case shutter
    /// A bay of a block of flats: one window.
    case flatWindows
    /// A bay of an office's curtain wall.
    case officeGlass
    /// Corrugated metal: sheds and canopies.
    case metalSheet
    /// Shops of four trades (decision 231, continued, the library's second
    /// batch): a glasses shop, a phone shop, an eatery, a tea shop, each
    /// with its own interior and awning.
    case shopOptical
    case shopPhone
    case shopEatery
    case shopTea
    /// A bay of a block of flats with its blinds half down.
    case flatBlinds
    /// Decision 242: the materials, each a fine pattern in grey around
    /// mid grey that the shader lays over a wall in the scene's metres
    /// (``Map3DSurface/detailRepeat``) and fades out with distance.
    /// 清水模: fair-faced concrete, 1.8 × 0.9 m panels with six tie holes.
    case formConcrete
    /// 二丁掛: Taiwan's long facing tiles in running bond.
    case brickTile
    /// 馬賽克磚: small square tiles, each its own shade.
    case mosaicTile
    /// 洗石子: washed grit, a dividing groove every 0.9 m.
    case terrazzo
    /// Decision 355: the road's paint, on asphalt that takes the road's
    /// colour. A zebra crossing (斑馬線): one bar and its gap, as wide
    /// as each other, across `u`, the bars running along the traffic
    /// (`v`); decision 447 lays a repeat on 0.8 m (355: 0.9 m).
    case crosswalk
    /// Decision 355: two lane arrows on 1.7 × 5 m, the far end (the way
    /// the traffic goes) at `v` 0: through in `u` 0–0.5, through and left
    /// in 0.5–1.
    case laneArrows
    /// Decision 817: a tower's windows of five more kinds
    /// (``Map3DFacadeStyle``, `tools/map3d-facades/layers.py`). A tower of
    /// flats' bay: full-height glass doors behind a balcony's parapet, an
    /// air conditioner on it, the slab of the one above.
    case flatBalconies
    /// An office's ribbon of windows the bay wide between spandrels.
    case officeRibbon
    /// A curtain wall's bay: glass, and the pale spandrel band at the slab.
    case curtainSpandrel
    /// An office's two tall windows a bay between the piers its sun fins
    /// stand out of.
    case officeFins
    /// A Hong Kong flat's bay: a bay window, a narrow window over a window
    /// air conditioner.
    case hkWindows

    /// The shops a ground floor may be, and the windows a block of flats
    /// may have; one is picked by where it stands.
    public static let shops: [Map3DSurface] = [.shopfront, .shopOptical, .shopPhone, .shopEatery, .shopTea]
    public static let flats: [Map3DSurface] = [.flatWindows, .flatBlinds]

    /// The side of each layer in the texture, in pixels.
    public static let side = 256

    /// Decision 242: the materials, in the order the shader's
    /// `detailRepeat` lists them.
    public static let materials: [Map3DSurface] = [.formConcrete, .brickTile, .mosaicTile, .terrazzo]

    /// How many metres one repeat of a material covers: the concrete's
    /// panels 1.8 × 0.9 m, the tiles at their real size.
    public var detailRepeat: Float {
        self == .formConcrete ? 3.6 : 1.8
    }
}

/// How a face takes its ``Map3DSurface``: how many metres one repeat
/// covers, or how many whole bays and floors the face holds.
public struct Map3DPaint: Hashable, Sendable {
    public enum Fit: Hashable, Sendable {
        /// One repeat every `width` metres across and `height` up. A face
        /// looking up repeats over the map's east and south, so tops side
        /// by side run on without a seam.
        case tile(width: Float, height: Float)
        /// Whole bays across the face, as many `bay`-metre bays as fit and
        /// at least one, and `floors` up it: windows meet the corners and
        /// the floors.
        case bays(bay: Float, floors: Int)
    }

    public var surface: Map3DSurface
    public var fit: Fit
    /// Decision 242: the material the wall is made of, under its windows
    /// and doors (where the surface's mask tints), or `nil`.
    public var detail: Map3DSurface?

    public init(_ surface: Map3DSurface, _ fit: Fit, detail: Map3DSurface? = nil) {
        self.surface = surface
        self.fit = fit
        self.detail = detail
    }

    /// The same paint over `material`.
    public func on(_ material: Map3DSurface?) -> Map3DPaint {
        Map3DPaint(surface, fit, detail: material)
    }

    /// What a vertex's ``Map3DVertex/layer`` holds: the surface, and the
    /// material in steps of ``detailStep``.
    public var layer: Float {
        Float(surface.rawValue + (detail.map { ($0.rawValue + 1) * Self.detailStep } ?? 0))
    }

    /// Decision 242: the material's place in a vertex's layer.
    public static let detailStep = 64

    public static func tile(_ surface: Map3DSurface, _ size: Float) -> Map3DPaint {
        Map3DPaint(surface, .tile(width: size, height: size))
    }

    public static func bays(_ surface: Map3DSurface, bay: Float, floors: Int) -> Map3DPaint {
        Map3DPaint(surface, .bays(bay: bay, floors: max(1, floors)))
    }

    /// Where each of `corners` (one flat face, facing `normal`) falls in
    /// the layer.
    func coordinates(_ corners: [Map3DPoint], normal: Map3DPoint) -> [(u: Float, v: Float)] {
        if abs(normal.y) > 0.7 {
            let (width, height): (Float, Float)
            switch fit {
            case let .tile(w, h): (width, height) = (w, h)
            case let .bays(bay, _): (width, height) = (bay, bay)
            }
            return corners.map { ($0.x / width, $0.z / height) }
        }
        // A wall: across it to the right as seen from outside, and up.
        let right = Map3DPoint.up.cross(normal).normalized ?? Map3DPoint(1, 0, 0)
        let across = corners.map { $0.dot(right) }
        let low = across.min() ?? 0, bottom = corners.map(\.y).min() ?? 0
        switch fit {
        case let .tile(width, height):
            return zip(across, corners).map { (($0 - low) / width, ($1.y - bottom) / height) }
        case let .bays(bay, floors):
            let wide = (across.max() ?? 0) - low, high = (corners.map(\.y).max() ?? 0) - bottom
            let count = max(1, (wide / bay).rounded())
            return zip(across, corners).map {
                (wide > 0 ? ($0 - low) / wide * count : 0, high > 0 ? ($1.y - bottom) / high * Float(floors) : 0)
            }
        }
    }
}

/// A point or direction in the 3D map's space, in metres.
/// Decision 2508: its arithmetic (and ``Map3DVertex``'s) is `@inlinable`:
/// GamePresentation, another module, does it for every vertex of a scene.
public struct Map3DPoint: Hashable, Sendable, Codable {
    public var x: Float
    public var y: Float
    public var z: Float

    @inlinable public init(_ x: Float, _ y: Float, _ z: Float) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = Map3DPoint(0, 0, 0)
    public static let up = Map3DPoint(0, 1, 0)

    @inlinable public static func + (a: Map3DPoint, b: Map3DPoint) -> Map3DPoint { Map3DPoint(a.x + b.x, a.y + b.y, a.z + b.z) }
    @inlinable public static func - (a: Map3DPoint, b: Map3DPoint) -> Map3DPoint { Map3DPoint(a.x - b.x, a.y - b.y, a.z - b.z) }
    @inlinable public static func * (a: Map3DPoint, s: Float) -> Map3DPoint { Map3DPoint(a.x * s, a.y * s, a.z * s) }
    @inlinable public static prefix func - (a: Map3DPoint) -> Map3DPoint { Map3DPoint(-a.x, -a.y, -a.z) }

    @inlinable public func dot(_ b: Map3DPoint) -> Float { x * b.x + y * b.y + z * b.z }

    @inlinable public func cross(_ b: Map3DPoint) -> Map3DPoint {
        Map3DPoint(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x)
    }

    @inlinable public var length: Float { dot(self).squareRoot() }

    /// The same direction one metre long, or `nil` for no direction.
    @inlinable public var normalized: Map3DPoint? {
        let size = length
        return size > 0 && size.isFinite ? self * (1 / size) : nil
    }
}

/// A colour as the vertices carry it.
public enum Map3DColor {
    /// `0xRRGGBB`, opaque.
    public static func rgb(_ hex: UInt32) -> UInt32 {
        let red = (hex >> 16) & 0xFF, green = (hex >> 8) & 0xFF, blue = hex & 0xFF
        return red | green << 8 | blue << 16 | 0xFF << 24
    }

    /// The same of three 8-bit channels (``rgb(_:)`` of a `PopTravel.RGB`,
    /// `Map3DCamera.swift`).
    package static func rgb(_ color: (red: UInt8, green: UInt8, blue: UInt8)) -> UInt32 {
        UInt32(color.red) | UInt32(color.green) << 8 | UInt32(color.blue) << 16 | 0xFF << 24
    }

    /// `color` with each channel times `factor` (0–1): a darker side.
    public static func shaded(_ color: UInt32, _ factor: Float) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let value = Float((color >> shift) & 0xFF) * min(max(factor, 0), 1)
            return UInt32(value.rounded()) << shift
        }
        return channel(0) | channel(8) | channel(16) | (color & 0xFF00_0000)
    }
}

/// One box of the simplified city, as ``Map3DMesh/addBox(base:forward:length:width:height:top:side:topPaint:frontPaint:flankPaint:capped:)``
/// would lay it. Laid out as the app's shader reads it (`Map3DBoxInstance`
/// in `Map3DShaders.metal`): fourteen floats, five colours, six shorts,
/// 88 bytes.
public struct Map3DBoxInstance: Hashable, Sendable {
    /// The middle of its floor.
    public var x: Float
    public var y: Float
    public var z: Float
    /// The level way its front faces, one metre long.
    public var alongX: Float
    public var alongZ: Float
    /// Along its front's way, across it and up, in metres.
    public var length: Float
    public var width: Float
    public var height: Float
    /// The metres one repeat of its top's paint covers east and south;
    /// 0 with no paint (its texture places all 0).
    public var topWidth: Float
    public var topHeight: Float
    /// Where the right-hand corners (`u`) and the top corners (`v`) of
    /// its front and back fall in their layer; the left-hand and the
    /// ground corners at 0.
    public var frontU: Float
    public var frontV: Float
    /// The same of its two flanks.
    public var flankU: Float
    public var flankV: Float
    /// Each face's colour, in the look (decision 370) once its chunk is
    /// built: its top, then the sides in `addBox`'s order (front, right
    /// flank, back, left flank), each side shaded by the way it faces.
    public var topColor: UInt32
    public var frontColor: UInt32
    public var rightColor: UInt32
    public var backColor: UInt32
    public var leftColor: UInt32
    /// Each face's ``Map3DVertex/layer``, in the same order.
    public var topLayer: Int16
    public var frontLayer: Int16
    public var rightLayer: Int16
    public var backLayer: Int16
    public var leftLayer: Int16
    /// 1 when it has a top, 0 when another box stands on it.
    public var capped: Int16

    /// How much each side is shaded, in `addBox`'s order.
    package static let shades: [Float] = [0.92, 0.80, 0.70, 0.86]

    /// The box `addBox` lays with these arguments (`along` its level front
    /// way, one metre long), or `nil` where it would lay none or where its
    /// front and back (or its flanks) would not take the same texture
    /// places (a count of bays rounding apart): that box stays vertices.
    package init?(base: Map3DPoint, along: Map3DPoint, length: Float, width: Float, height: Float, top: UInt32, side: UInt32,
          topPaint: Map3DPaint?, frontPaint: Map3DPaint?, flankPaint: Map3DPaint?, capped: Bool, shaded: Bool = true) {
        guard length > 0, width > 0, height > 0, along.y == 0 else { return nil }
        let (corners, up) = Self.corners(base: base, along: along, length: length, width: width, height: height)
        // Each side's texture places as addQuad works them out: (0, 0) at
        // its first corner, (u, 0) at its second, (u, v) and (0, v) above.
        func places(_ from: Int, _ to: Int, _ paint: Map3DPaint?) -> (u: Float, v: Float)? {
            guard let paint else { return (0, 0) }
            let quad = [corners[from], corners[to], up[to], up[from]]
            guard let normal = Map3DMesh.normal(of: quad) else { return nil }
            let texture = paint.coordinates(quad, normal: normal)
            let (u, v) = (texture[1].u, texture[2].v)
            guard texture[0] == (0, 0), texture[1].v == 0, texture[2].u == u, texture[3] == (0, v) else { return nil }
            return (u, v)
        }
        func alike(_ a: (u: Float, v: Float), _ b: (u: Float, v: Float)) -> Bool {
            abs(a.u - b.u) <= 1e-4 * max(1, abs(a.u)) && abs(a.v - b.v) <= 1e-4 * max(1, abs(a.v))
        }
        guard let front = places(1, 0, frontPaint), let back = places(3, 2, frontPaint), alike(front, back),
              let right = places(2, 1, flankPaint), let left = places(0, 3, flankPaint), alike(right, left) else { return nil }
        x = base.x
        y = base.y
        z = base.z
        alongX = along.x
        alongZ = along.z
        self.length = length
        self.width = width
        self.height = height
        switch topPaint?.fit {
        case let .tile(width, height): (topWidth, topHeight) = (width, height)
        case let .bays(bay, _): (topWidth, topHeight) = (bay, bay)
        case nil: (topWidth, topHeight) = (0, 0)
        }
        (frontU, frontV) = front
        (flankU, flankV) = right
        topColor = top
        let shades = shaded ? Self.shades : [1, 1, 1, 1]
        frontColor = Map3DColor.shaded(side, shades[0])
        rightColor = Map3DColor.shaded(side, shades[1])
        backColor = Map3DColor.shaded(side, shades[2])
        leftColor = Map3DColor.shaded(side, shades[3])
        func layer(_ paint: Map3DPaint?) -> Int16 { Int16(paint?.layer ?? Map3DVertex.plain) }
        topLayer = layer(topPaint)
        frontLayer = layer(frontPaint)
        rightLayer = layer(flankPaint)
        backLayer = layer(frontPaint)
        leftLayer = layer(flankPaint)
        self.capped = capped ? 1 : 0
    }

    public var base: Map3DPoint { Map3DPoint(x, y, z) }
    public var along: Map3DPoint { Map3DPoint(alongX, 0, alongZ) }

    /// Its floor's corners and its top's, as `addBox` works them out: front
    /// left, front right, back right, back left.
    package static func corners(base: Map3DPoint, along: Map3DPoint, length: Float, width: Float, height: Float)
        -> (ground: [Map3DPoint], up: [Map3DPoint]) {
        let across = Map3DPoint(-along.z, 0, along.x)
        let f = along * (length / 2), r = across * (width / 2), h = Map3DPoint(0, height, 0)
        let ground = [base + f - r, base + f + r, base - f + r, base - f - r]
        return (ground, ground.map { $0 + h })
    }

    /// The smallest box holding it.
    package var bounds: (min: Map3DPoint, max: Map3DPoint) {
        let (ground, up) = Self.corners(base: base, along: along, length: length, width: width, height: height)
        let all = ground + up
        return (all.dropFirst().reduce(all[0]) { Map3DPoint(min($0.x, $1.x), min($0.y, $1.y), min($0.z, $1.z)) },
                all.dropFirst().reduce(all[0]) { Map3DPoint(max($0.x, $1.x), max($0.y, $1.y), max($0.z, $1.z)) })
    }
}

/// Triangles in one buffer: what one draw call draws.
public struct Map3DMesh: Sendable {
    public private(set) var vertices: [Map3DVertex] = []
    /// Three to a triangle, counter-clockwise seen from outside.
    public private(set) var indices: [UInt32] = []
    /// Decision 455: the boxes ``addBox(base:forward:length:width:height:top:side:topPaint:frontPaint:flankPaint:capped:)``
    /// kept as instances of one box instead of as vertices, while
    /// ``collectsBoxes`` (the simplified city's, ``Map3DScene/Chunk/farBoxes``).
    package var boxes: [Map3DBoxInstance] = []
    package var collectsBoxes = false

    public init() {}

    /// The vertices and their triangles as they are (decision 370's
    /// landmarks, built in their own metres and then stood in place).
    package init(vertices: [Map3DVertex], indices: [UInt32]) {
        precondition(indices.allSatisfy { Int($0) < vertices.count })
        self.vertices = vertices
        self.indices = indices
    }

    public var triangleCount: Int { indices.count / 3 }
    public var isEmpty: Bool { indices.isEmpty }

    /// Decision 709: how far the vertices from `fromVertex` on and the
    /// boxes from `fromBox` on reach, in metres: the longest of their
    /// box's three sides, the height counted at `heightShare` of itself
    /// (``Map3DFarDetail/heightSeen``); 0 with none.
    package func extent(fromVertex: Int, fromBox: Int, heightShare: Float = 1) -> Float {
        var low = Map3DPoint(.infinity, .infinity, .infinity), high = Map3DPoint(-.infinity, -.infinity, -.infinity)
        for vertex in vertices[fromVertex...] {
            low = Map3DPoint(min(low.x, vertex.x), min(low.y, vertex.y), min(low.z, vertex.z))
            high = Map3DPoint(max(high.x, vertex.x), max(high.y, vertex.y), max(high.z, vertex.z))
        }
        for box in boxes[fromBox...] {
            let bounds = box.bounds
            low = Map3DPoint(min(low.x, bounds.min.x), min(low.y, bounds.min.y), min(low.z, bounds.min.z))
            high = Map3DPoint(max(high.x, bounds.max.x), max(high.y, bounds.max.y), max(high.z, bounds.max.z))
        }
        guard low.x <= high.x else { return 0 }
        return max(high.x - low.x, (high.y - low.y) * heightShare, high.z - low.z)
    }

    /// Decision 709: the same triangles and boxes in another order
    /// (``Map3DFarDetail/order(_:parts:from:)``).
    package mutating func reorder(indices ordered: [UInt32], boxes orderedBoxes: [Map3DBoxInstance]) {
        precondition(ordered.count == indices.count && orderedBoxes.count == boxes.count)
        indices = ordered
        boxes = orderedBoxes
    }

    /// The smallest box holding every vertex, or `nil` when empty.
    public var bounds: (min: Map3DPoint, max: Map3DPoint)? {
        guard let first = vertices.first else { return nil }
        var low = first.position, high = first.position
        for vertex in vertices {
            low = Map3DPoint(min(low.x, vertex.x), min(low.y, vertex.y), min(low.z, vertex.z))
            high = Map3DPoint(max(high.x, vertex.x), max(high.y, vertex.y), max(high.z, vertex.z))
        }
        return (low, high)
    }

    /// One triangle of the three vertices as they are, each keeping its own
    /// colour.
    public mutating func appendTriangle(_ corners: [Map3DVertex]) {
        precondition(corners.count == 3)
        let base = UInt32(vertices.count)
        vertices += corners
        indices += [base, base + 1, base + 2]
    }

    /// Decision 370: each vertex changed in place by `change`, the
    /// triangles as they are (``Map3DLook``).
    /// Decision 720: the vertices from `start` on each in the colour
    /// `colour` gives its place among them and its position.
    package mutating func recolour(from start: Int, _ colour: (Int, Map3DPoint) -> UInt32) {
        for index in start..<vertices.count { vertices[index].color = colour(index - start, vertices[index].position) }
    }

    package mutating func restyleVertices(from start: Int = 0, _ change: (inout Map3DVertex) -> Void) {
        for index in start..<vertices.count { change(&vertices[index]) }
    }

    public mutating func append(_ other: Map3DMesh) {
        let base = UInt32(vertices.count)
        vertices += other.vertices
        indices += other.indices.map { $0 + base }
        boxes += other.boxes
    }

    /// Decision 2348: `more` and the triangles of them, three `indices` of
    /// `more` each.
    package mutating func append(vertices more: [Map3DVertex], indices triangles: [UInt32]) {
        precondition(triangles.count % 3 == 0 && triangles.allSatisfy { $0 < more.count })
        let base = UInt32(vertices.count)
        vertices += more
        indices += triangles.map { $0 + base }
    }

    /// Decision 1408: `other` added as ``append(_:)`` adds it, for the one
    /// time a chunk's meshes are put together (``Map3DScene/Builder/takeChunks(keeping:)``):
    /// the room for both asked for exactly, where growing as an array
    /// grows took twice what the mesh already held (a ground mesh a little
    /// over its capacity with a few buildings added was given double), and
    /// the indices written in place, not through a second array of them.
    /// Never for the many small additions a mesh is built from, which
    /// asking for exact room each time would copy over and over.
    package mutating func appendOnce(_ other: Map3DMesh) {
        let base = UInt32(vertices.count)
        vertices.reserveCapacity(vertices.count + other.vertices.count)
        vertices += other.vertices
        indices.reserveCapacity(indices.count + other.indices.count)
        for index in other.indices { indices.append(index + base) }
        boxes += other.boxes
    }

    /// Decision 1408: the least spare room worth a copy to give back, in
    /// bytes: under it the allocator's own rounding is as large.
    static let spareWorthTrimming = 16 << 10

    /// Decision 1408: gives back the room the vertices and indices were
    /// given past what they hold, when it is over an eighth of them and
    /// over ``spareWorthTrimming``: a mesh is built by adding to it, so its
    /// arrays stand at up to twice their count, and a chunk's meshes are
    /// kept as built (the scene's for as long as it is shown, a streamed
    /// block's until its buffers are made). Nothing of what is drawn
    /// changes.
    package mutating func trimSpareCapacity() {
        vertices = Self.trimmed(vertices)
        indices = Self.trimmed(indices)
    }

    /// `array` with no more room than it needs when its spare room is
    /// worth giving back (``trimSpareCapacity()``), else as it is.
    package static func trimmed<Element>(_ array: [Element]) -> [Element] {
        let spare = array.capacity - array.count
        guard spare > array.count / 8, spare * MemoryLayout<Element>.stride > spareWorthTrimming else { return array }
        var exact: [Element] = []
        exact.reserveCapacity(array.count)
        exact.append(contentsOf: array)
        return exact
    }

    /// Decision 321: `other` built with +x its front, +y up and +z its
    /// right, stood on `base` with its front along level `forward`.
    package mutating func append(_ other: Map3DMesh, at base: Map3DPoint, forward: Map3DPoint) {
        let along = Map3DPoint(forward.x, 0, forward.z).normalized ?? Map3DPoint(1, 0, 0)
        let right = along.cross(.up)
        func turned(_ p: Map3DPoint) -> Map3DPoint { along * p.x + Map3DPoint(0, p.y, 0) + right * p.z }
        let start = UInt32(vertices.count)
        vertices += other.vertices.map { v in
            Map3DVertex(base + turned(v.position), normal: turned(Map3DPoint(v.nx, v.ny, v.nz)), color: v.color, u: v.u, v: v.v, layer: v.layer)
        }
        indices += other.indices.map { $0 + start }
    }

    /// A flat four-cornered face, `a b c d` counter-clockwise seen from
    /// the side it faces, painted with `paint` when there is one.
    public mutating func addQuad(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint, color: UInt32, paint: Map3DPaint? = nil) {
        let corners = [a, b, c, d]
        guard let normal = Self.normal(of: corners) else { return }
        addQuad(corners, normal: normal, color: color, layer: paint.map { $0.layer },
                texture: paint?.coordinates(corners, normal: normal))
    }

    /// Decision 375: a convex polygon as a fan round its first corner,
    /// lit as facing `normal`.
    public mutating func addFan(_ corners: [Map3DPoint], normal: Map3DPoint, color: UInt32) {
        addFan(corners, normals: corners.map { _ in normal }, color: color)
    }

    /// Decision 965: the same fan, each corner lit as facing its own of
    /// `normals`.
    package mutating func addFan(_ corners: [Map3DPoint], normals: [Map3DPoint], color: UInt32) {
        guard corners.count >= 3 else { return }
        precondition(normals.count == corners.count)
        let base = UInt32(vertices.count)
        for (corner, normal) in zip(corners, normals) {
            vertices.append(Map3DVertex(corner, normal: normal, color: color, u: 0, v: 0, layer: Map3DVertex.plain))
        }
        for index in 1..<UInt32(corners.count - 1) { indices += [base, base + index, base + index + 1] }
    }

    /// Triangles lying on the ground (decision 234): `triangles` index
    /// `points`, three to a triangle in either turn, each turned to face up
    /// and painted with `paint` as a top is.
    /// Decision 965: each point lit as facing its own of `normals` when
    /// they are given (one a point: the ground's smoothed way up under
    /// it), as its triangle faces otherwise; the paint is laid by the
    /// triangle's own face either way.
    public mutating func addFlat(_ points: [Map3DPoint], triangles: [Int], color: UInt32, paint: Map3DPaint? = nil,
                                 normals: [Map3DPoint]? = nil) {
        precondition(normals == nil || normals?.count == points.count)
        let layer = paint.map { $0.layer } ?? Map3DVertex.plain
        vertices.reserveCapacity(vertices.count + triangles.count)
        indices.reserveCapacity(indices.count + triangles.count)
        var index = 0
        while index + 2 < triangles.count {
            let i0 = triangles[index]
            var i1 = triangles[index + 1]
            var i2 = triangles[index + 2]
            index += 3
            let a = points[i0]
            var b = points[i1]
            var c = points[i2]
            guard var normal = (b - a).cross(c - a).normalized else { continue }
            if normal.y < 0 {
                swap(&i1, &i2)
                swap(&b, &c)
                normal = normal * -1
            }
            let base = UInt32(vertices.count)
            if let paint {
                let texture = paint.coordinates([a, b, c], normal: normal)
                vertices.append(Map3DVertex(a, normal: normals?[i0] ?? normal, color: color, u: texture[0].u, v: texture[0].v, layer: layer))
                vertices.append(Map3DVertex(b, normal: normals?[i1] ?? normal, color: color, u: texture[1].u, v: texture[1].v, layer: layer))
                vertices.append(Map3DVertex(c, normal: normals?[i2] ?? normal, color: color, u: texture[2].u, v: texture[2].v, layer: layer))
            } else {
                vertices.append(Map3DVertex(a, normal: normals?[i0] ?? normal, color: color, u: 0, v: 0, layer: layer))
                vertices.append(Map3DVertex(b, normal: normals?[i1] ?? normal, color: color, u: 0, v: 0, layer: layer))
                vertices.append(Map3DVertex(c, normal: normals?[i2] ?? normal, color: color, u: 0, v: 0, layer: layer))
            }
            indices.append(base)
            indices.append(base + 1)
            indices.append(base + 2)
        }
    }

    /// Decision 965: the ground's square `a b c d` (counter-clockwise
    /// seen from above, split `a c` as ``addQuad(_:_:_:_:color:paint:)``
    /// splits it), each corner lit as facing its own of `normals`.
    package mutating func addGroundQuad(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint,
                                normals: [Map3DPoint], color: UInt32) {
        precondition(normals.count == 4)
        let base = UInt32(vertices.count)
        for (corner, normal) in zip([a, b, c, d], normals) {
            vertices.append(Map3DVertex(corner, normal: normal, color: color, u: 0, v: 0, layer: Map3DVertex.plain))
        }
        indices += [base, base + 1, base + 2, base, base + 2, base + 3]
    }

    /// Decision 235: a flat face through `corners` (three or more, counter-clockwise seen
    /// from the side it faces), cut as a fan from the first.
    public mutating func addFacet(_ corners: [Map3DPoint], color: UInt32, paint: Map3DPaint? = nil) {
        guard corners.count >= 3, let normal = (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized else { return }
        let layer = paint.map { $0.layer } ?? Map3DVertex.plain
        let texture = paint?.coordinates(corners, normal: normal)
        let base = UInt32(vertices.count)
        for (index, corner) in corners.enumerated() {
            let place: (u: Float, v: Float) = texture?[index] ?? (0, 0)
            vertices.append(Map3DVertex(corner, normal: normal, color: color, u: place.u, v: place.v, layer: layer))
        }
        for index in 1..<UInt32(corners.count - 1) {
            indices += [base, base + index, base + index + 1]
        }
    }

    /// The way a flat face `a b c d` (counter-clockwise seen from outside)
    /// looks, or `nil` when it has no area.
    package static func normal(of corners: [Map3DPoint]) -> Map3DPoint? {
        (corners[1] - corners[0]).cross(corners[3] - corners[0]).normalized
            ?? (corners[2] - corners[1]).cross(corners[0] - corners[1]).normalized
    }

    /// Not private: ``addRibbon(along:width:offset:lift:depth:top:side:topPaint:sidePaint:widths:offsets:drops:beat:)``
    /// lays its pieces with it (`Map3DRibbons.swift`).
    package mutating func addQuad(_ corners: [Map3DPoint], normal: Map3DPoint, color: UInt32, layer: Float?, texture: [(u: Float, v: Float)]?) {
        let base = UInt32(vertices.count)
        for (index, corner) in corners.enumerated() {
            let place: (u: Float, v: Float) = texture?[index] ?? (0, 0)
            vertices.append(Map3DVertex(corner, normal: normal, color: color, u: place.u, v: place.v, layer: layer ?? Map3DVertex.plain))
        }
        indices += [base, base + 1, base + 2, base, base + 2, base + 3]
    }

    /// A box standing on `base` (the middle of its floor), `length` along
    /// `forward` (a level direction), `width` across it and `height` up;
    /// the top in `top`, the sides in `side` shaded by the way they face.
    /// No floor: nothing looks at it from below; no top either when it is
    /// not `capped` (a lower part another box stands on). Decision 231:
    /// painted on top with `topPaint`, on the front and back (facing along
    /// `forward`) with `frontPaint`, and on the two flanks with
    /// `flankPaint`. Decision 455: every side in `side` itself when not
    /// `shaded` (a real building's walls).
    public mutating func addBox(
        base: Map3DPoint, forward: Map3DPoint = Map3DPoint(0, 0, -1), length: Float, width: Float, height: Float,
        top: UInt32, side: UInt32, topPaint: Map3DPaint? = nil, frontPaint: Map3DPaint? = nil, flankPaint: Map3DPaint? = nil,
        capped: Bool = true, shaded: Bool = true
    ) {
        guard length > 0, width > 0, height > 0,
              let along = Map3DPoint(forward.x, 0, forward.z).normalized else { return }
        if collectsBoxes, let box = Map3DBoxInstance(base: base, along: along, length: length, width: width, height: height, top: top, side: side,
                                                     topPaint: topPaint, frontPaint: frontPaint, flankPaint: flankPaint, capped: capped,
                                                     shaded: shaded) {
            boxes.append(box)
            return
        }
        let across = Map3DPoint(-along.z, 0, along.x) // to the right of `along`, seen from above
        let f = along * (length / 2), r = across * (width / 2), h = Map3DPoint(0, height, 0)
        let corners = [base + f - r, base + f + r, base - f + r, base - f - r] // front left, front right, back right, back left
        let up = corners.map { $0 + h }
        if capped { addQuad(up[0], up[3], up[2], up[1], color: top, paint: topPaint) }
        // Each side, counter-clockwise from outside: ground, ground, top, top.
        let sides: [(Int, Int, Float)] = [(1, 0, 0.92), (2, 1, 0.80), (3, 2, 0.70), (0, 3, 0.86)]
        for (index, (from, to, shade)) in sides.enumerated() {
            addQuad(corners[from], corners[to], up[to], up[from], color: shaded ? Map3DColor.shaded(side, shade) : side,
                    paint: index.isMultiple(of: 2) ? frontPaint : flankPaint)
        }
    }

    // MARK: Ground shadows (decision 232)

    /// The four corners, seen from above, of a footprint standing on
    /// `centre`, `length` along `forward` and `width` across it, in
    /// ``addBox(base:forward:length:width:height:top:side:topPaint:frontPaint:flankPaint:capped:)``'s
    /// order (front left, front right, back right, back left), at
    /// `centre`'s height.
    public static func footprint(centre: Map3DPoint, forward: Map3DPoint = Map3DPoint(0, 0, -1), length: Float, width: Float) -> [Map3DPoint] {
        let along = Map3DPoint(forward.x, 0, forward.z).normalized ?? Map3DPoint(0, 0, -1)
        let across = Map3DPoint(-along.z, 0, along.x)
        let f = along * (length / 2), r = across * (width / 2)
        return [centre + f - r, centre + f + r, centre - f + r, centre - f - r]
    }

    /// A soft shadow on the ground: `darkness` (0–1) over the four
    /// `inner` corners, fading to nothing at the four `outer` ones (the
    /// same corners pushed out). Black, its darkness in the colour's
    /// alpha: the app draws it over what is already drawn.
    public mutating func addShadow(inner: [Map3DPoint], outer: [Map3DPoint], darkness: Float) {
        precondition(inner.count == 4 && outer.count == 4)
        let base = UInt32(vertices.count)
        let dark = Map3DShadow.color(darkness), clear = Map3DShadow.color(0)
        for corner in inner { vertices.append(Map3DVertex(corner, normal: .up, color: dark)) }
        for corner in outer { vertices.append(Map3DVertex(corner, normal: .up, color: clear)) }
        indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        for i in UInt32(0)..<4 {
            let j = (i + 1) % 4
            indices += [base + i, base + 4 + i, base + 4 + j, base + i, base + 4 + j, base + j]
        }
    }

    /// The vertices added since `start` lit from within at night
    /// (``Map3DVertex/glowing``), keeping their colour.
    public mutating func makeGlowing(from start: Int) {
        for index in start..<vertices.count { vertices[index].layer = Map3DVertex.glowing }
    }

    /// Decision 721: the vertices added since `start` lit after dark
    /// (``Map3DVertex/nightLit``), keeping their colour.
    public mutating func makeNightLit(from start: Int) {
        for index in start..<vertices.count { vertices[index].layer = Map3DVertex.nightLit }
    }

    /// Decision 356: the vertices added since `start` water
    /// (``Map3DVertex/water``), keeping their colour.
    public mutating func makeWater(from start: Int) {
        for index in start..<vertices.count { vertices[index].layer = Map3DVertex.water }
    }

    /// Decision 2259: the same, each vertex's `u` how near the shore it is
    /// (``Map3DWaterAtmosphereOptical``), as `proximity` says of its x and z.
    package mutating func makeWater(from start: Int, proximity: (_ x: Float, _ z: Float) -> Float) {
        for index in start..<vertices.count {
            vertices[index].layer = Map3DVertex.water
            vertices[index].u = proximity(vertices[index].x, vertices[index].z)
        }
    }

    /// Decision 1299: marks plain road paint vertices added since `start`
    /// with ``Map3DVertex/roadMarking``.
    public mutating func makeRoadMarking(from start: Int) {
        for index in start..<vertices.count { vertices[index].layer = Map3DVertex.roadMarking }
    }

    /// Decision 1787: marks road carriageway vertices added since `start`
    /// with ``Map3DVertex/road`` so reversed-Z road depth bias and night
    /// lighting apply consistently.
    public mutating func makeRoad(from start: Int) {
        for index in start..<vertices.count { vertices[index].layer = Map3DVertex.road }
    }

    /// Night light on the ground (a street light's pool): `colour` at
    /// `strength` (0–1) at `centre`, fading to nothing at the `ring`
    /// round it. Drawn with the shadows: a colour in a shadow vertex is
    /// light, shown as much as the city's lights are on, where a shadow
    /// is black.
    public mutating func addPool(centre: Map3DPoint, ring: [Map3DPoint], colour: UInt32, strength: Float) {
        guard ring.count >= 3 else { return }
        let base = UInt32(vertices.count)
        let rgb = colour & 0x00FF_FFFF
        vertices.append(Map3DVertex(centre, normal: .up, color: rgb | UInt32((min(max(strength, 0), 1) * 255).rounded()) << 24))
        for point in ring { vertices.append(Map3DVertex(point, normal: .up, color: rgb)) }
        let count = UInt32(ring.count)
        for index in UInt32(0)..<count {
            indices += [base, base + 1 + (index + 1) % count, base + 1 + index]
        }
    }

    /// Decision 2419: one row across a band of light, its two ends and
    /// how strong it is there (0–1).
    public struct LightRow: Equatable, Sendable {
        public let left: Map3DPoint
        public let right: Map3DPoint
        public let strength: Float

        package init(left: Map3DPoint, right: Map3DPoint, strength: Float) {
            self.left = left
            self.right = right
            self.strength = strength
        }
    }

    /// Decision 2419: light along a strip (a platform's lamps on its top),
    /// `rows` from end to end; drawn with the shadows, as
    /// ``addPool(centre:ring:colour:strength:)``.
    public mutating func addLightBand(_ rows: [LightRow], colour: UInt32) {
        guard rows.count > 1 else { return }
        let base = UInt32(vertices.count), rgb = colour & 0x00FF_FFFF
        for row in rows {
            let color = rgb | UInt32((min(max(row.strength, 0), 1) * 255).rounded()) << 24
            vertices.append(Map3DVertex(row.left, normal: .up, color: color))
            vertices.append(Map3DVertex(row.right, normal: .up, color: color))
        }
        for row in UInt32(0)..<UInt32(rows.count - 1) {
            let a = base + 2 * row
            indices += [a, a + 1, a + 3, a, a + 3, a + 2]
        }
    }

    /// A soft shadow along a line: each of `rows` is four points across
    /// it (the outer left, the left, the right, the outer right), the
    /// middle two `darkness`, the outer two clear.
    public mutating func addShadowStrip(_ rows: [[Map3DPoint]], darkness: Float) {
        guard rows.count > 1 else { return }
        let dark = Map3DShadow.color(darkness), clear = Map3DShadow.color(0)
        let base = UInt32(vertices.count)
        for row in rows {
            precondition(row.count == 4)
            for (index, point) in row.enumerated() {
                vertices.append(Map3DVertex(point, normal: .up, color: index == 0 || index == 3 ? clear : dark))
            }
        }
        for row in UInt32(0)..<UInt32(rows.count - 1) {
            for strip in UInt32(0)..<3 {
                let a = base + row * 4 + strip, b = a + 1, c = a + 5, d = a + 4
                indices += [a, b, c, a, c, d]
            }
        }
    }

    /// The level direction to the right of `line` at each point, averaged
    /// over the pieces on either side (a mitre, without lengthening it).
    package static func acrossDirections(_ line: [Map3DPoint]) -> [Map3DPoint] {
        func level(_ a: Map3DPoint, _ b: Map3DPoint) -> Map3DPoint? {
            Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized
        }
        var pieces: [Map3DPoint?] = []
        for index in 0..<(line.count - 1) { pieces.append(level(line[index], line[index + 1])) }
        var fallback = pieces.compactMap { $0 }.first ?? Map3DPoint(0, 0, -1)
        return line.indices.map { index in
            let before = index > 0 ? pieces[index - 1] : nil, after = index < pieces.count ? pieces[index] : nil
            let direction = ((before ?? after ?? fallback) + (after ?? before ?? fallback)).normalized ?? fallback
            fallback = direction
            return Map3DPoint(-direction.z, 0, direction.x)
        }
    }
}

/// Decision 232: the soft shadows on the ground under what stands on it,
/// so buildings, trees, viaducts and trains sit on the map instead of
/// floating over it. They are drawn after everything else, darkening it
/// by their alpha; no shadow map, and the sun's way does not move them.
public enum Map3DShadow {
    /// How far over the ground a shadow lies, in metres: clear of the
    /// ground (and the plazas 0.03 over it) at the farthest the camera
    /// goes, and over the real map's cover and roads (0.04–0.36,
    /// decision 234), under the track's bed (``Map3DScene/railLift``).
    public static let lift: Float = 0.4

    /// Black with `darkness` (0–1) as its alpha.
    public static func color(_ darkness: Float) -> UInt32 {
        UInt32((min(max(darkness, 0), 1) * 255).rounded()) << 24
    }
}

/// A 4 × 4 matrix in Metal's order: column by column.
public struct Map3DMatrix: Hashable, Sendable {
    public var columns: [Float]

    public init(columns: [Float]) {
        precondition(columns.count == 16)
        self.columns = columns
    }

    public static let identity = Map3DMatrix(columns: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])

    public subscript(row: Int, column: Int) -> Float {
        get { columns[column * 4 + row] }
        set { columns[column * 4 + row] = newValue }
    }

    public static func * (a: Map3DMatrix, b: Map3DMatrix) -> Map3DMatrix {
        var result = [Float](repeating: 0, count: 16)
        for column in 0..<4 {
            for row in 0..<4 {
                var sum: Float = 0
                for k in 0..<4 { sum += a[row, k] * b[k, column] }
                result[column * 4 + row] = sum
            }
        }
        return Map3DMatrix(columns: result)
    }

    /// `point` taken through the matrix, divided by its w: in clip space,
    /// x and y from −1 to 1 across the view and depth from 0 to 1. `nil`
    /// behind the eye.
    public func project(_ point: Map3DPoint) -> Map3DPoint? {
        let v = [point.x, point.y, point.z, 1]
        var out = [Float](repeating: 0, count: 4)
        for row in 0..<4 {
            for k in 0..<4 { out[row] += self[row, k] * v[k] }
        }
        guard out[3] > 0 else { return nil }
        return Map3DPoint(out[0] / out[3], out[1] / out[3], out[2] / out[3])
    }
}

/// `Railway/` rail-3d's `randomAt` (`geo.js`): the same 32-bit hash of a
/// whole-number point and a salt, from 0 up to 1. Decoration chosen by it
/// stays where it is from frame to frame and game to game, unlike the
/// references' `Math.random()`.
public func map3DRandom(_ x: Int32, _ y: Int32, salt: Int32 = 0) -> Float {
    var h = x &* 374_761_393 ^ y &* 668_265_263 ^ (salt &+ 1) &* 1_274_126_177
    h = (h ^ Int32(bitPattern: UInt32(bitPattern: h) >> 13)) &* 1_274_126_177
    let mixed = UInt32(bitPattern: h ^ Int32(bitPattern: UInt32(bitPattern: h) >> 16))
    return Float(Double(mixed) / 4_294_967_296)
}
