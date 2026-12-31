package io.github.a91453.railwaygame

/*
 * Decision 2503: which side the doors open on at the stop a run driven by hand goes to or stands at, as
 * `Sources/GamePresentation/ManualDriveDoorSides.swift` has it. Change iOS first. The only source is
 * [TrainDoorSideEngine], on the platforms the 3D map has drawn: where it has none there is no side, and none is guessed.
 *
 * Left and right are the driver's, facing the way the train runs.
 */
internal object ManualDriveDoorSides {
    /** `Map3DDriverHUD.approachMetres`: how near the stop the side is told. */
    const val APPROACH_METRES: Double = 1_000.0

    /** One car on the rails, in scene metres: its end towards the way the train runs, and its other end. */
    data class Car(val front: ScenePoint3D, val back: ScenePoint3D) {
        companion object {
            fun of(pose: CarPose3DV1): Car =
                Car(ScenePoint3D(pose.frontX, pose.frontY, pose.frontZ), ScenePoint3D(pose.backX, pose.backY, pose.backZ))
        }
    }

    /** The driver's sides that any of [cars] opens its doors on. */
    fun sides(cars: List<Car>, guides: List<PlatformGuideGeometry>): TrainDoorSides {
        var sides = TrainDoorSides.NONE
        if (guides.isEmpty()) return sides
        for (car in cars) {
            // As the drawn trains: no car this short is laid.
            if (!((car.front - car.back).length > 1f)) continue
            sides = sides.union(
                TrainDoorSideEngine.sidesFromEndpoints(base = (car.front + car.back) * 0.5f, back = car.back, front = car.front, guides = guides),
            )
        }
        return sides
    }

    /**
     * The platforms of [sites], whose screen doors the map draws, as the engine takes them. GameCoreC's scene has no
     * `PlatformGuide` yet, so a platform without screen doors is not among them.
     */
    fun guides(sites: List<ScreenDoorSite>): List<PlatformGuideGeometry> = sites.map { site ->
        PlatformGuideGeometry(
            // A site's line is at its paving's height; the engine's is at the rails'.
            line = site.line.map { ScenePoint3D(it.x, it.y - ScreenDoorSite.PAVING_OVER_RAILS, it.z) },
            offset = site.side * ScreenDoorSite.PLATFORM_EDGE,
        )
    }
}

/** This run's cars with the head at [head] along its track, as [ManualDriveTakeOver.stand] stands the drawn ones. */
internal fun ManualDriveTakeOver.carsAt(head: Double): List<ManualDriveDoorSides.Car> {
    fun scene(place: QuadVehiclePoseEngine.Point3D) = ScenePoint3D(scene.x(place).toFloat(), scene.y(place).toFloat(), scene.z(place).toFloat())
    return (0 until cars).map { index ->
        val (front, back) = ends(index, head)
        ManualDriveDoorSides.Car(front = scene(track.at(front)), back = scene(track.at(back)))
    }
}
