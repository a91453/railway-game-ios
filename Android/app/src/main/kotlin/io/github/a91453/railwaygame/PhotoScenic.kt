package io.github.a91453.railwaygame

import kotlin.math.abs

/** Decision 2581: a scenic spot of the map ([Map3DScenicPreset]) and where it is in the 3D scene, metres east and south. */
internal data class PhotoScenicSpot(val preset: Map3DScenicPreset, val x: Double, val z: Double) {
    /** The light it looks best in, of the photo mode's own: no blue hour here, so dusk for it. */
    val light: PhotoLightingOverride
        get() = when (preset.suggestedTimeOfDay.photoLookLight) {
            Map3DScenicPhotoLight.NOON -> PhotoLightingOverride.NOON
            Map3DScenicPhotoLight.DAWN -> PhotoLightingOverride.DAWN
            Map3DScenicPhotoLight.DUSK, Map3DScenicPhotoLight.BLUE_HOUR -> PhotoLightingOverride.DUSK
            Map3DScenicPhotoLight.NIGHT -> PhotoLightingOverride.NIGHT
        }
}

/** Decision 2581: the scenic spots the photo mode flies to, as iOS's `PhotoSpots.scenicPresets(in:within:)`. */
internal object PhotoScenic {
    /** Those of the map [region] is that stand on it, in the catalog's order; none on a map of no real place. */
    fun spots(region: WorldRegionInfo?, frame: SceneGeoFrame?): List<PhotoScenicSpot> {
        if (region == null || frame == null) return emptyList()
        val latitude = region.anchorLatitudeE7 / 1e7
        val longitude = region.anchorLongitudeE7 / 1e7
        val map = Map3DScenicMapID.detect(latitude, longitude) ?: return emptyList()
        // The anchor is the middle of the map.
        val middleX = frame.sceneX(longitude)
        val middleZ = frame.sceneZ(latitude)
        val halfWidth = region.boundsWidth / Map3DFollowEngine.METRE / 2
        val halfHeight = region.boundsHeight / Map3DFollowEngine.METRE / 2
        return Map3DScenicPresetCatalog.presets(map)
            .map { PhotoScenicSpot(it, frame.sceneX(it.longitude), frame.sceneZ(it.latitude)) }
            .filter { abs(it.x - middleX) <= halfWidth && abs(it.z - middleZ) <= halfHeight }
    }
}
