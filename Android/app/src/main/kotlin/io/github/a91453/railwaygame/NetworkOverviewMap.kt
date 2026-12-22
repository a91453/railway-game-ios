package io.github.a91453.railwaygame

import kotlin.math.hypot

// Decision 1842: what the network overview draws that does not move: the land
// (from the asset [NETWORK_OVERVIEW_WATER_ASSET]), the track and the station
// dots, in scene metres. Pure Kotlin; read off the main thread when the
// overview opens, and again only when the map changes.

/** The launch maps' water; made by `Android/overview/build_overview_water.py`, which documents the format. */
const val NETWORK_OVERVIEW_WATER_ASSET: String = "overview/water.txt"

/** A map's water in degrees: what is inside the box and in no ring (even-odd) is land. */
class NetworkOverviewWater(
    val name: String,
    val west: Double,
    val south: Double,
    val east: Double,
    val north: Double,
    /** Each ring as longitude, latitude pairs. */
    val rings: List<DoubleArray>,
) {
    fun contains(longitude: Double, latitude: Double): Boolean = longitude in west..east && latitude in south..north

    companion object {
        private const val UNITS_PER_DEGREE = 10_000.0

        /** The map of [lines] that holds the place, `null` when none does. A line it cannot read is skipped. */
        fun at(longitude: Double, latitude: Double, lines: Sequence<String>): NetworkOverviewWater? {
            var box: DoubleArray? = null
            var name = ""
            val rings = ArrayList<DoubleArray>()
            for (line in lines) {
                if (line.startsWith("region ")) {
                    if (box != null) break
                    val fields = line.split(' ')
                    val edges = fields.drop(2).mapNotNull { it.toIntOrNull() }
                    if (edges.size != 4) continue
                    val here = DoubleArray(4) { edges[it] / UNITS_PER_DEGREE }
                    if (longitude in here[0]..here[2] && latitude in here[1]..here[3]) {
                        box = here
                        name = fields[1]
                    }
                } else if (box != null && line.startsWith("ring ")) {
                    ring(line)?.let(rings::add)
                }
            }
            return box?.let { NetworkOverviewWater(name, it[0], it[1], it[2], it[3], rings) }
        }

        private fun ring(line: String): DoubleArray? {
            val numbers = line.substring(5).split(' ')
            if (numbers.size < 6 || numbers.size % 2 != 0) return null
            val out = DoubleArray(numbers.size)
            var lon = 0L
            var lat = 0L
            for (i in numbers.indices step 2) {
                lon += numbers[i].toIntOrNull() ?: return null
                lat += numbers[i + 1].toIntOrNull() ?: return null
                out[i] = lon / UNITS_PER_DEGREE
                out[i + 1] = lat / UNITS_PER_DEGREE
            }
            return out
        }
    }
}

/** The part of the overview that stands still, in scene metres. */
class NetworkOverviewMap(
    val region: MiniMapBounds,
    /** Each track piece as x, y pairs. */
    val tracks: List<DoubleArray>,
    val stations: List<NetworkOverviewStation>,
    /** Where the land is known; `null` for a map with no place on the Earth or none of the launch maps. */
    val land: MiniMapBounds?,
    /** The sea, lakes and rivers on [land] as closed rings of x, y pairs, filled even-odd. */
    val water: List<DoubleArray>,
) {
    companion object {
        /**
         * [map] as the overview draws it; `null` for one with nothing built.
         * With [geo] ([SceneGeoFrame]) track and water are laid by the
         * scene's own projection, so a station's dot stays on its track however
         * close the player looks; without one the track goes by
         * [LonLatToScene.fit] and there is no land.
         */
        fun from(map: WorldMap, geo: SceneGeoFrame?, water: NetworkOverviewWater?): NetworkOverviewMap? {
            val stations = networkOverviewStations(map.stations)
            val tracks = if (geo != null) {
                trackPieces(map.tracks) { lon, lat -> MiniMapPoint(geo.sceneX(lon), geo.sceneZ(lat)) }
            } else {
                MiniMap3DContent.from(map.tracks, map.stations)?.tracks.orEmpty()
            }
            if (stations.isEmpty() && tracks.isEmpty()) return null
            val points = sequence {
                for (s in stations) yield(MiniMapPoint(s.x, s.y))
                for (piece in tracks) for (i in piece.indices step 2) yield(MiniMapPoint(piece[i], piece[i + 1]))
            }
            val region = MiniMapBounds.enclosing(points.asIterable()) ?: return null
            if (geo == null || water == null) return NetworkOverviewMap(region, tracks, stations, null, emptyList())
            return NetworkOverviewMap(
                region = region,
                tracks = tracks,
                stations = stations,
                land = MiniMapBounds(geo.sceneX(water.west), geo.sceneZ(water.north), geo.sceneX(water.east), geo.sceneZ(water.south)),
                water = water.rings.map { ring ->
                    DoubleArray(ring.size) { i -> if (i % 2 == 0) geo.sceneX(ring[i]) else geo.sceneZ(ring[i]) }
                },
            )
        }

        /** [GameCoreNative.tracks]' pieces (`count, lon, lat, lon, lat, …`), each point through [toScene]; points that are not finite are left out. */
        private fun trackPieces(tracks: DoubleArray, toScene: (Double, Double) -> MiniMapPoint): List<DoubleArray> {
            val pieces = ArrayList<DoubleArray>()
            var index = 0
            while (index < tracks.size) {
                val count = tracks[index].toInt()
                index += 1
                if (count < 0 || index + count * 2 > tracks.size) break
                val piece = DoubleArray(count * 2)
                var used = 0
                repeat(count) {
                    val p = toScene(tracks[index], tracks[index + 1])
                    index += 2
                    if (p.x.isFinite() && p.y.isFinite()) {
                        piece[used] = p.x
                        piece[used + 1] = p.y
                        used += 2
                    }
                }
                if (used >= 4) pieces.add(if (used == piece.size) piece else piece.copyOf(used))
            }
            return pieces
        }
    }
}

/**
 * [points] (x, y pairs) without those nearer than [gap] to the last one kept,
 * for a map seen whole, where they would fall on one dot; the two ends stay.
 */
fun thinnedPolyline(points: DoubleArray, gap: Double): DoubleArray {
    if (points.size <= 4 || !(gap > 0.0)) return points
    val out = DoubleArray(points.size)
    var used = 0
    for (i in points.indices step 2) {
        val near = used > 0 && hypot(points[i] - out[used - 2], points[i + 1] - out[used - 1]) < gap
        if (near && i < points.size - 2) continue
        out[used] = points[i]
        out[used + 1] = points[i + 1]
        used += 2
    }
    return out.copyOf(used)
}
