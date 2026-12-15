import Foundation

// Decision 1463: the HK1980 Grid (EPSG:2326), which Hong Kong's footbridges
// (`footbridges.dat`) and man-made slopes (`slopes.dat`) are written on, to
// and from WGS 84 as `tools/hk-map` takes it: the Lands Department's
// simplified shift of the datum (HK1980 = WGS 84 + 5.5″ in latitude and
// −8.8″ in longitude) and the grid's transverse Mercator on the
// International 1924 ellipsoid, scale 1 on its central meridian. The
// constants and the forward series are `build_hk_road_levels.py`'s
// (`hk80`, and `build_hk_footbridges.py`'s `hk80_point`, one point at a
// time); the way back is Snyder's inverse series (Map Projections: A
// Working Manual, USGS Professional Paper 1395, 1987, equations 3-26 and
// 8-18 to 8-25), which over Hong Kong's 60 km returns the forward series'
// point to well under a millimetre (`HKFootbridgesAndSlopesTests`).

/// Decision 1463: the HK1980 Grid to and from WGS 84.
enum HK1980Grid {
    static let semiMajorAxis = 6_378_388.0
    static let flattening = 1.0 / 297.0
    static let originLatitude = (22 + 18.0 / 60 + 43.68 / 3600) * Double.pi / 180
    static let originLongitude = (114 + 10.0 / 60 + 42.80 / 3600) * Double.pi / 180
    static let falseEasting = 836_694.05
    static let falseNorthing = 819_069.80
    /// The datum shift, degrees: HK1980 = WGS 84 + these.
    static let latitudeShift = 5.5 / 3600
    static let longitudeShift = -8.8 / 3600

    private static let e2 = flattening * (2 - flattening)
    private static let ep2 = e2 / (1 - e2)

    /// The meridian's length from the equator to latitude `phi` (radians).
    private static func meridian(_ phi: Double) -> Double {
        let e4 = e2 * e2, e6 = e4 * e2
        return semiMajorAxis * ((1 - e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * phi
            - (3 * e2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * sin(2 * phi)
            + (15 * e4 / 256 + 45 * e6 / 1024) * sin(4 * phi) - (35 * e6 / 3072) * sin(6 * phi))
    }

    /// WGS 84 degrees to the grid's easting and northing, metres
    /// (`build_hk_footbridges.hk80_point`).
    static func grid(latitude: Double, longitude: Double) -> (easting: Double, northing: Double) {
        let phi = (latitude + latitudeShift) * Double.pi / 180, lambda = (longitude + longitudeShift) * Double.pi / 180
        let n = semiMajorAxis / (1 - e2 * sin(phi) * sin(phi)).squareRoot()
        let t = tan(phi) * tan(phi), c = ep2 * cos(phi) * cos(phi), a = (lambda - originLongitude) * cos(phi)
        let a2 = a * a, a3 = a2 * a, a4 = a3 * a, a5 = a4 * a, a6 = a5 * a
        let x = n * (a + (1 - t + c) * a3 / 6 + (5 - 18 * t + t * t + 72 * c - 58 * ep2) * a5 / 120)
        let y = meridian(phi) - meridian(originLatitude) + n * tan(phi) * (
            a2 / 2 + (5 - t + 9 * c + 4 * c * c) * a4 / 24 + (61 - 58 * t + t * t + 600 * c - 330 * ep2) * a6 / 720)
        return (falseEasting + x, falseNorthing + y)
    }

    /// The grid's easting and northing, metres, to WGS 84 degrees.
    static func coordinate(easting: Double, northing: Double) -> (latitude: Double, longitude: Double) {
        let e4 = e2 * e2, e6 = e4 * e2
        let m = meridian(originLatitude) + (northing - falseNorthing)
        let mu = m / (semiMajorAxis * (1 - e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256))
        let root = (1 - e2).squareRoot()
        let e1 = (1 - root) / (1 + root)
        let e1Squared = e1 * e1, e1Cubed = e1Squared * e1
        let phi1 = mu + (3 * e1 / 2 - 27 * e1Cubed / 32) * sin(2 * mu) + (21 * e1Squared / 16 - 55 * e1Squared * e1Squared / 32) * sin(4 * mu)
            + (151 * e1Cubed / 96) * sin(6 * mu) + (1097 * e1Squared * e1Squared / 512) * sin(8 * mu)
        let sinPhi1 = sin(phi1), cosPhi1 = cos(phi1), tanPhi1 = tan(phi1)
        let c1 = ep2 * cosPhi1 * cosPhi1, t1 = tanPhi1 * tanPhi1
        let along = 1 - e2 * sinPhi1 * sinPhi1
        let n1 = semiMajorAxis / along.squareRoot(), r1 = semiMajorAxis * (1 - e2) / (along * along.squareRoot())
        let d = (easting - falseEasting) / n1
        let d2 = d * d, d3 = d2 * d, d4 = d3 * d, d5 = d4 * d, d6 = d5 * d
        let phi = phi1 - (n1 * tanPhi1 / r1) * (d2 / 2 - (5 + 3 * t1 + 10 * c1 - 4 * c1 * c1 - 9 * ep2) * d4 / 24
            + (61 + 90 * t1 + 298 * c1 + 45 * t1 * t1 - 252 * ep2 - 3 * c1 * c1) * d6 / 720)
        let lambda = originLongitude + (d - (1 + 2 * t1 + c1) * d3 / 6
            + (5 - 2 * c1 + 28 * t1 - 3 * c1 * c1 + 8 * ep2 + 24 * t1 * t1) * d5 / 120) / cosPhi1
        return (phi * 180 / Double.pi - latitudeShift, lambda * 180 / Double.pi - longitudeShift)
    }

    /// The box on the grid, metres, that holds the box of WGS 84 degrees
    /// (`south`...`north`, `west`...`east`), `margin` metres round it: its
    /// corners and the middles of its edges taken to the grid (the grid's
    /// north turns from true north by well under a degree over Hong Kong).
    static func box(south: Double, west: Double, north: Double, east: Double, margin: Double)
        -> (minE: Double, minN: Double, maxE: Double, maxN: Double) {
        var minE = Double.infinity, minN = Double.infinity, maxE = -Double.infinity, maxN = -Double.infinity
        for latitude in [south, (south + north) / 2, north] {
            for longitude in [west, (west + east) / 2, east] {
                let at = grid(latitude: latitude, longitude: longitude)
                minE = min(minE, at.easting)
                maxE = max(maxE, at.easting)
                minN = min(minN, at.northing)
                maxN = max(maxN, at.northing)
            }
        }
        return (minE - margin, minN - margin, maxE + margin, maxN + margin)
    }
}
