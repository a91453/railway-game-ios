import Foundation
import GameCore

// Decision 1245 (KANSAI-DAY1-REGION-PORTAL-CONTRACTS): the region of the
// game (``RegionID``, GameCore) each map outside Taiwan is, both ways, with
// nothing lost: every ``OverseasMap`` is one region and is that region's
// map; Taiwan's map is not an ``OverseasMap``, and the regions of Japan not
// open yet have no map.

extension OverseasMap {
    /// The region this map is.
    public var regionID: RegionID {
        switch self {
        case .hongKong: .hongKong
        case .rovaniemi: .rovaniemi
        case .fukuoka: .fukuoka
        // Decision 1262: Kansai's map, not open yet.
        case .kansai: .jpKansai
        // Decision 1855: Tokyo's map, not open yet.
        case .tokyo: .jpTokyo
        }
    }
}

extension RegionID {
    /// The map outside Taiwan this region is played on: `nil` for Taiwan,
    /// whose map is the game's own, and for a region with no map yet.
    public var overseasMap: OverseasMap? {
        switch self {
        case .taiwan: nil
        case .hongKong: .hongKong
        case .rovaniemi: .rovaniemi
        case .fukuoka: .fukuoka
        case .jpKansai: .kansai
        case .jpTokyo: .tokyo
        case .jpNagoya, .jpSanyo, .jpHokuriku: nil
        }
    }
}

extension MapPack {
    /// Decision 1245: how a region's map joins the regions next to it, from
    /// its `pack.json`: the portals its railways leave it by
    /// (`borderPortals`) and the regions a railway reaches from it
    /// (`connectedRegionIDs`). Both may be left out, and are empty then:
    /// every pack made before them has neither.
    ///
    /// Read apart from the map's extent (``Layout``), so a pack whose
    /// portals cannot be read still opens.
    public struct RegionLinks: Equatable, Sendable {
        public let borderPortals: [BorderPortalSpec]
        public let connectedRegionIDs: [RegionID]

        /// No portals and no regions next to it.
        public static let empty = RegionLinks(borderPortals: [], connectedRegionIDs: [])

        public init(borderPortals: [BorderPortalSpec], connectedRegionIDs: [RegionID]) {
            self.borderPortals = borderPortals
            self.connectedRegionIDs = connectedRegionIDs
        }

        /// The links `manifest`, a `pack.json`, gives, empty where it has
        /// none. Throws when it is not JSON, or when a portal or a region
        /// in it is out of shape or unknown (``BorderPortalSpec``'s
        /// decoding).
        public init(manifest: Data) throws {
            struct Manifest: Decodable {
                let borderPortals: [BorderPortalSpec]?
                let connectedRegionIDs: [RegionID]?
            }
            let read = try JSONDecoder().decode(Manifest.self, from: manifest)
            self.init(borderPortals: read.borderPortals ?? [], connectedRegionIDs: read.connectedRegionIDs ?? [])
        }
    }

    /// Decision 1245: the pack's ``RegionLinks``, ``RegionLinks/empty`` when
    /// its `pack.json` cannot be read or its links are out of shape.
    public var regionLinks: RegionLinks {
        (try? file("pack", "json")).flatMap { try? RegionLinks(manifest: $0) } ?? .empty
    }

    /// Decision 1245: the ``RegionLinks`` of the `pack.json` the app
    /// carries for `city` (``carriedManifest(_:)``), ``RegionLinks/empty``
    /// without one.
    public static func carriedRegionLinks(_ city: OverseasMap) -> RegionLinks {
        carriedManifest(city).flatMap { try? RegionLinks(manifest: $0) } ?? .empty
    }
}
