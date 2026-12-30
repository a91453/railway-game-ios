/// Decision 2429: which trees grow where, by latitude and elevation, and one
/// species for a whole stretch of avenue.
///
/// Until then a street drew each tree's species on its own (palm, ginkgo and
/// cypress in turn every 14 m), and the woods knew neither latitude nor
/// elevation (palms at 1,500 m in Taiwan, no conifer round Rovaniemi). Here a
/// place's warmth is one number, ``effectiveLatitude(latitude:elevation:)``,
/// and every rule reads it.
///
/// Pure rules: nothing but + − × ÷, `floor` and comparisons, so
/// `Map3DBiomeTreesEngine.kt` gives the same bits. Change both together:
/// `Map3DBiomeTreesTests` and `Map3DBiomeTreesEngineTest` pin one hash.
public enum Map3DBiomeTrees {
    // MARK: - Warmth

    /// The latitude a map with no place on the Earth is planted as.
    public static func defaultLatitude(for region: Map3DStreetRegion) -> Double {
        switch region {
        case .hongKong: 22.3
        case .taiwan: 24.0
        case .japan: 34.0
        case .finland: 66.5
        }
    }

    /// Metres of climb as cold as one degree toward the pole.
    public static let metresPerDegree: Double = 145

    /// The latitude at sea level as cold as `latitude` at `elevation` metres.
    public static func effectiveLatitude(latitude: Double, elevation: Float) -> Double {
        abs(latitude) + max(0.0, Double(elevation)) / metresPerDegree
    }

    // MARK: - The alpine timberline

    /// Where the woods begin to thin out, metres: 3,200 m in Taiwan, some
    /// 2,540 m in Kansai, 565 m on the Arctic Circle.
    public static func timberlineStart(latitude: Double) -> Float {
        let start: Double = 3_200 - max(0.0, abs(latitude) - 24) * 62
        return Float(min(max(start, 420), 3_400))
    }

    /// How many of a wood's trees still stand at `elevation`: all below the
    /// timberline, 0.15 of them (scattered dwarf conifers) from 450 m above.
    public static func timberlineDensity(latitude: Double, elevation: Float) -> Float {
        let above = Double(elevation) - Double(timberlineStart(latitude: latitude))
        guard above > 0 else { return 1 }
        return Float(1 - 0.85 * min(above / 450, 1))
    }

    /// How tall they stand against the lowland's: whole up to 200 m below the
    /// timberline, easing to 0.62 at 400 m above it.
    public static func timberlineScale(latitude: Double, elevation: Float) -> Float {
        let above = Double(elevation) - (Double(timberlineStart(latitude: latitude)) - 200)
        guard above > 0 else { return 1 }
        let t = min(above / 600, 1)
        return Float(1 - 0.38 * (t * t * (3 - 2 * t)))
    }

    // MARK: - The woods

    /// The share of a wood's trees that are conifers, by warmth: 0.05 in the
    /// subtropical lowlands, 0.30 at 32°, 0.78 at 42° (Taiwan's 2,600 m),
    /// 0.82 from 56° (the taiga).
    public static func coniferShare(latitude: Double, elevation: Float) -> Float {
        let eff = effectiveLatitude(latitude: latitude, elevation: elevation)
        func ramp(_ from: Double, _ to: Double, _ low: Double, _ high: Double) -> Float {
            Float(low + (high - low) * ((eff - from) / (to - from)))
        }
        if eff <= 24.5 { return 0.05 }
        if eff <= 32 { return ramp(24.5, 32, 0.05, 0.30) }
        if eff <= 42 { return ramp(32, 42, 0.30, 0.78) }
        if eff <= 56 { return ramp(42, 56, 0.78, 0.82) }
        return 0.82
    }

    /// The species of a wood's broadleaf spot, or `nil` for the classic
    /// ``Map3DProp/tree``. Palms only in Taiwan's and Hong Kong's warm
    /// lowlands; no cherry or ginkgo high up. Always `nil` on a snow map,
    /// whose trees ``Map3DSnowTrees`` frosts.
    static func forestBroadleafSpecies(region: Map3DStreetRegion, latitude: Double, elevation: Float, snow: Bool,
                                       random: Float) -> Map3DNatureTrees.Unit? {
        guard !snow else { return nil }
        let eff = effectiveLatitude(latitude: latitude, elevation: elevation)
        if region == .finland || eff >= 55 {
            if random < 0.55 { return nil }
            if random < 0.85 { return .spruce }
            return .broadleaf
        }
        if elevation >= 900 || eff >= 36 {
            if random < 0.40 { return nil }
            if random < 0.72 { return .broadleaf }
            if random < 0.88 { return .cypress }
            return .spruce
        }
        switch region {
        case .taiwan where eff < 27.5 && elevation < 300:
            // More than half classic trees, as the lowland woods have been.
            if random < 0.56 { return nil }
            if random < 0.82 { return .broadleaf }
            if random < 0.90 { return .palm }
            if random < 0.95 { return .cypress }
            return .sakura
        case .hongKong where eff < 27.5 && elevation < 300:
            if random < 0.50 { return nil }
            if random < 0.86 { return .broadleaf }
            if random < 0.96 { return .palm }
            return .cypress
        case .japan:
            if random < 0.24 { return nil }
            if random < 0.58 { return .broadleaf }
            if random < 0.78 { return .cypress }
            if random < 0.90 { return .sakura }
            if random < 0.95 { return .icho }
            return .spruce
        case .taiwan, .hongKong, .finland:
            if random < 0.52 { return nil }
            if random < 0.84 { return .broadleaf }
            if random < 0.94 { return .cypress }
            return .sakura
        }
    }

    // MARK: - The streets

    /// The species of a street's trees, or `nil` for the classic
    /// ``Map3DProp/tree``: `random` is the avenue's
    /// (``streetAvenueRandom(worldX:worldZ:alongX:alongZ:kindRaw:roadName:)``),
    /// not the tree's. Always `nil` on a snow map.
    static func streetSpecies(region: Map3DStreetRegion, latitude: Double, elevation: Float, snow: Bool,
                              random: Float) -> Map3DNatureTrees.Unit? {
        guard !snow else { return nil }
        let north = abs(latitude)
        switch region {
        case .hongKong:
            if random < 0.45 { return nil }
            if random < 0.80 { return .broadleaf }
            return elevation < 250 ? .palm : .cypress
        case .taiwan:
            // A real map anywhere else on the Earth has Taiwan's streets too
            // (``Map3DRegionLook``), so the palms ask the latitude as well.
            if elevation >= 350 || north >= 27.5 {
                if random < 0.44 { return nil }
                if random < 0.68 { return .broadleaf }
                if random < 0.84 { return .sakura }
                if random < 0.94 { return .cypress }
                return .icho
            }
            if north < 23.5 {
                if random < 0.42 { return nil }
                if random < 0.62 { return .broadleaf }
                if random < 0.82 { return .palm }
                if random < 0.90 { return .sakura }
                if random < 0.95 { return .cypress }
                return .icho
            }
            if random < 0.46 { return nil }
            if random < 0.70 { return .broadleaf }
            if random < 0.79 { return .palm }
            if random < 0.89 { return .sakura }
            if random < 0.95 { return .cypress }
            return .icho
        case .japan:
            if random < 0.28 { return .broadleaf }
            if random < 0.50 { return .sakura }
            if random < 0.70 { return .icho }
            if random < 0.82 { return .cypress }
            // Kagoshima's and Miyazaki's seaside avenues alone.
            if random < 0.90, north < 32.5, elevation < 100 { return .palm }
            return nil
        case .finland:
            if random < 0.45 { return nil }
            if random < 0.75 { return .spruce }
            if random < 0.90 { return .broadleaf }
            return .cypress
        }
    }

    // MARK: - One species an avenue

    /// How wide the corridor is that shares a species, and how long the
    /// stretch is of a road without and with a name, metres.
    static let corridorWidth: Double = 48
    static let stretchLength: Double = 320
    static let namedStretchLength: Double = 512

    /// The four axes a road runs along, 0°, 45°, 90° and 135° from the east
    /// toward the south.
    static let axes: [(x: Double, z: Double)] = [
        (1, 0), (0.707_106_781_186_547_6, 0.707_106_781_186_547_6), (0, 1), (-0.707_106_781_186_547_6, 0.707_106_781_186_547_6),
    ]

    /// Which of ``axes`` a road running (`alongX`, `alongZ`) lies nearest,
    /// the same for both ways along it; the first for no direction at all.
    static func bearingBucket(alongX: Double, alongZ: Double) -> Int {
        let back = alongX < 0 || (alongX == 0 && alongZ < 0)
        let x = back ? -alongX : alongX, z = back ? -alongZ : alongZ
        var best = 0, most = -1.0
        for (index, axis) in axes.enumerated() {
            let reach = abs(x * axis.x + z * axis.z)
            if reach > most { (best, most) = (index, reach) }
        }
        return best
    }

    /// The whole number of `size` metres in `metres`, rounded down; held to
    /// what 32 bits hold, 0 for what is no number.
    static func step(_ metres: Double, _ size: Double) -> Int32 {
        let whole = (metres / size).rounded(.down)
        guard whole.isFinite else { return 0 }
        return Int32(min(max(whole, -2_147_483_648), 2_147_483_647))
    }

    /// FNV-1a 64 of `text`'s UTF-8.
    static func hash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        return hash
    }

    /// The number, 0 up to 1, that a stretch of avenue draws its species by:
    /// one for every tree of it, both sides and both ways along it. In
    /// metres of the world, x east and z south; ask at the middle of the
    /// road (of the median, on a divided one), so a corridor's edge does not
    /// fall between its two rows of trees.
    static func streetAvenueRandom(worldX: Double, worldZ: Double, alongX: Double, alongZ: Double, kindRaw: Int, roadName: String?) -> Float {
        let bucket = bearingBucket(alongX: alongX, alongZ: alongZ), axis = axes[bucket]
        let along = worldX * axis.x + worldZ * axis.z
        let random: Float
        if let roadName, !roadName.isEmpty {
            let name = hash(roadName)
            random = map3DRandom(Int32(truncatingIfNeeded: name ^ (name >> 32)), step(along, namedStretchLength), salt: 2_429)
        } else {
            let across = worldX * -axis.z + worldZ * axis.x
            random = map3DRandom(step(across, corridorWidth), step(along, stretchLength),
                                 salt: 2_430 &+ Int32(bucket) &+ Int32(truncatingIfNeeded: kindRaw) &* 4)
        }
        // The hash's last few values round up to 1 as a `Float`.
        return min(random, Float(1).nextDown)
    }
}
