package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.cosf
import io.github.a91453.railwaygame.Map3DRealGroundEngine.rgb
import io.github.a91453.railwaygame.Map3DRealGroundEngine.sinf
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.SpecialKind
import io.github.a91453.railwaygame.StreetVehicleMeshes.Shape

/**
 * Decision 2343: each region's own lorry (大型貨車), one cab and chassis under
 * four bodies, and Japan's and Finland's taxis: the saloon every region has with
 * Japan's lit roof lamp and green commercial plates, or Finland's yellow TAKSI
 * light. A 1:1 port of iOS's `Map3DRegionalVehicles` (decision 2336), built of
 * closed prisms, a few hundred triangles near and far fewer from afar.
 *
 * In iOS's space: x ahead, y left, z up, the wheels on z = 0, metres.
 */
internal object StreetRegionalVehicles {
    // region Paints (`Map3DPalette`)

    /** The green of a Japanese commercial vehicle's plate (緑ナンバー). */
    val COMMERCIAL_PLATE = rgb(0x3C8A5Au).toInt()

    /** The yellow of Finland's taxi light. */
    val TAKSI_YELLOW = rgb(0xF2C94Cu).toInt()
    val TAKSI_LETTERS = rgb(0x2B2F36u).toInt()
    val WHITE = rgb(0xEDEFF0u).toInt()

    /** Where the vehicle's own paint shows (alpha 0). */
    val OWN_PAINT = WHITE and 0x00FF_FFFF
    private val ROOF_LAMP = rgb(0xF4F1E6u).toInt()
    private val STEEL = rgb(0x8A9099u).toInt()
    private val SLATE = rgb(0x4F5660u).toInt()
    private val GLASS = rgb(0x7A93A6u).toInt()
    private val TARPAULIN = rgb(0x6D8E82u).toInt()
    private val BLUE = rgb(0x2F6DB5u).toInt()
    private val HEADLAMP = rgb(0xFFE2A6u).toInt()
    private val TAIL_LAMP = rgb(0xD37566u).toInt()
    private val TYRE = rgb(0x464B51u).toInt()

    // endregion

    /** [kind] near or [isFar]; the taxis stand on [saloon], the car's near or far mesh. */
    fun shape(kind: SpecialKind, isFar: Boolean, saloon: Shape): Shape {
        val solid = Solid()
        val name = kind.meshKey + if (isFar) "-far" else ""
        when (kind) {
            SpecialKind.JAPAN_TAXI -> {
                solid.add(saloon)
                solid.addJapanSigns(isFar)
            }
            SpecialKind.FINLAND_TAXI -> {
                solid.add(saloon)
                solid.addTaksiLight(hasLetters = !isFar)
            }
            else -> LORRIES.getValue(kind).let { if (isFar) it.addFar(solid) else it.addNear(solid) }
        }
        return solid.shape(name)
    }

    // region Taxis

    /** The saloon's roof, its front bumper and its boot lid, metres. */
    private const val ROOF = 1.424f
    private const val BUMPER = 2.315f
    private const val BOOT = 2.224f

    /** The lit lamp across its roof (行灯) and, near, a green plate at each end with its number in white. */
    private fun Solid.addJapanSigns(isFar: Boolean) {
        addSide(listOf(-0.17f to ROOF - 0.03f, 0.15f to ROOF - 0.03f, 0.09f to 1.58f, -0.11f to 1.58f), 0.27f, ROOF_LAMP, isLamp = true)
        if (isFar) return
        for ((end, low) in listOf(BUMPER to 0.175f, -BOOT to 0.565f)) {
            val out = if (end > 0) 1f else -1f
            addBox(end - 0.02f * out, end + 0.01f * out, -0.165f, 0.165f, low, low + 0.165f, COMMERCIAL_PLATE)
            addBox(end - 0.01f * out, end + 0.0125f * out, -0.125f, 0.125f, low + 0.045f, low + 0.105f, WHITE)
        }
    }

    /** The yellow light on its roof, lit, and TAKSI on its front and its back. */
    private fun Solid.addTaksiLight(hasLetters: Boolean) {
        val front = 0.09f
        addBox(-front, front, -0.34f, 0.34f, ROOF - 0.03f, 1.63f, TAKSI_YELLOW, isLamp = true)
        if (!hasLetters) return
        for (out in floatArrayOf(1f, -1f)) {
            TAKSI.forEachIndexed { number, letter ->
                // Read left to right by who looks at that end: from its left (+y) at the back, from its right at the front.
                val from = (number - 2) * 0.125f - 0.045f
                for (stroke in letter) {
                    val outline = stroke.map { (across, up) -> Point(front * out - 0.01f * out, (from + across * 0.09f) * out, 1.455f + up * 0.13f) }
                    addPrism(outline, Point(0.015f * out, 0f, 0f), TAKSI_LETTERS)
                }
            }
        }
    }

    private fun bar(x0: Float, x1: Float, z0: Float, z1: Float) = listOf(x0 to z0, x1 to z0, x1 to z1, x0 to z1)

    /** T, A, K, S and I as strokes, each a convex outline in a box 1 wide and 1 high. No two strokes of a letter share an edge. */
    private val TAKSI = listOf(
        listOf(bar(0f, 1f, 0.8f, 1f), bar(0.39f, 0.61f, 0f, 0.85f)),
        listOf(
            listOf(0f to 0f, 0.24f to 0f, 0.6f to 1f, 0.36f to 1f), listOf(0.76f to 0f, 1f to 0f, 0.62f to 0.99f, 0.38f to 0.99f),
            bar(0.22f, 0.78f, 0.25f, 0.42f),
        ),
        listOf(
            bar(0f, 0.22f, 0f, 1f), listOf(0.15f to 0.42f, 0.36f to 0.42f, 1f to 0.99f, 0.72f to 0.99f),
            listOf(0.3f to 0.55f, 0.72f to 0.01f, 1f to 0.01f, 0.46f to 0.7f),
        ),
        listOf(
            bar(0f, 1f, 0.8f, 1f), bar(0.01f, 0.23f, 0.45f, 0.85f), bar(0.02f, 0.98f, 0.4f, 0.6f), bar(0.77f, 0.99f, 0.15f, 0.55f),
            bar(0f, 1f, 0f, 0.2f),
        ),
        listOf(bar(0.39f, 0.61f, 0f, 1f)),
    )

    // endregion

    // region Lorries

    private enum class Body {
        /** Japan's aluminium van body, in the vehicle's white or silver. */
        VAN,

        /** Taiwan's dropside bed, its load under a tarpaulin. */
        TARPAULIN,

        /** Hong Kong's box with a tail lift. */
        TAIL_LIFT,

        /** Finland's long box behind a wind deflector, a bar of driving lamps over the cab. */
        LONG,
    }

    private val LORRIES = mapOf(
        SpecialKind.HEAVY_TRUCK_TAIWAN to Lorry(9f, 2.5f, 3.3f, floatArrayOf(1.45f, 6.7f), 2.85f, Body.TARPAULIN),
        SpecialKind.HEAVY_TRUCK_JAPAN to Lorry(8.2f, 2.35f, 3.35f, floatArrayOf(1.35f, 6f), 2.6f, Body.VAN),
        SpecialKind.HEAVY_TRUCK_HONG_KONG to Lorry(10f, 2.5f, 3.75f, floatArrayOf(1.45f, 6.8f, 8.1f), 2.95f, Body.TAIL_LIFT),
        SpecialKind.HEAVY_TRUCK_FINLAND to Lorry(12f, 2.55f, 4.1f, floatArrayOf(1.45f, 7.6f, 8.9f, 10.2f), 3.1f, Body.LONG),
    )

    /** One region's lorry: its size, where its [axles] are from the front, how high its cab is, and its body. */
    private class Lorry(length: Float, width: Float, val height: Float, val axles: FloatArray, val cabHeight: Float, val body: Body) {
        private val half = width / 2
        private val front = length / 2
        private val back = -front

        /** The cab's back, and the front of the body behind it. */
        private val cabBack = front - 2.05f
        private val bodyFront = cabBack - 0.14f

        /** Japan's is white: its body takes the vehicle's paint. */
        private val cabPaint = if (body == Body.VAN) WHITE else OWN_PAINT

        /** The windscreen, standing out of the cab's sloping front. */
        private fun windscreen(): List<Pair<Float, Float>> {
            val low = front - 0.08f to SILL - 0.05f
            val high = front - 0.26f to cabHeight - 0.08f
            fun on(t: Float, out: Float) = low.first + (high.first - low.first) * t + out to low.second + (high.second - low.second) * t
            return listOf(on(0.08f, -0.06f), on(0.08f, 0.02f), on(0.9f, 0.02f), on(0.9f, -0.06f))
        }

        fun addNear(solid: Solid) {
            solid.addBox(back + 0.2f, front - 0.5f, -0.45f, 0.45f, 0.62f, 0.97f, SLATE)
            axles.forEachIndexed { number, axle ->
                // Single wheels in front, twin ones behind.
                for (side in SIDES) {
                    val outer = half - 0.03f
                    val inner = outer - if (number == 0) 0.3f else 0.52f
                    solid.addWheel(front - axle, inner * side, outer * side, sides = 8)
                }
            }
            // The cab: its shell, glass, grille, bumper and lamps.
            solid.addSide(
                listOf(
                    cabBack to 0.6f, front - 0.08f to 0.6f, front - 0.08f to SILL - 0.05f, front - 0.26f to cabHeight - 0.08f,
                    front - 0.38f to cabHeight, cabBack to cabHeight,
                ),
                half - 0.06f, cabPaint,
            )
            solid.addSide(windscreen(), half - 0.2f, GLASS)
            solid.addBox(front - 1.35f, front - 0.5f, -half + 0.04f, half - 0.04f, SILL, cabHeight - 0.35f, GLASS)
            solid.addBox(front - 0.3f, front - 0.055f, -0.7f, 0.7f, 0.9f, 1.35f, SLATE)
            solid.addBox(front - 0.4f, front - 0.02f, -half + 0.01f, half - 0.01f, 0.36f, 0.76f, STEEL)
            for (side in SIDES) {
                solid.addBox(front - 0.1f, front, side * (half - 0.48f), side * (half - 0.14f), 0.48f, 0.65f, HEADLAMP, isLamp = true)
                solid.addBox(back, back + 0.08f, side * (half - 0.42f), side * (half - 0.12f), 0.78f, 0.94f, TAIL_LAMP, isLamp = true)
            }
            solid.addBox(back + 0.03f, back + 0.24f, -half + 0.1f, half - 0.1f, 0.5f, 0.66f, STEEL)
            addBody(solid, isNear = true)
        }

        fun addFar(solid: Solid) {
            for (axle in axles) solid.addWheel(front - axle, -half + 0.03f, half - 0.03f, sides = 6)
            solid.addSide(
                listOf(cabBack to 0.4f, front - 0.08f to 0.4f, front - 0.3f to cabHeight, cabBack to cabHeight), half - 0.06f, cabPaint,
            )
            solid.addBox(front - 1.35f, front - 0.14f, -half + 0.04f, half - 0.04f, SILL, cabHeight - 0.35f, GLASS)
            solid.addBox(front - 0.2f, front, -half + 0.14f, half - 0.14f, 0.48f, 0.65f, HEADLAMP, isLamp = true)
            solid.addBox(back, back + 0.2f, -half + 0.12f, half - 0.12f, 0.78f, 0.94f, TAIL_LAMP, isLamp = true)
            addBody(solid, isNear = false)
        }

        private fun addBody(solid: Solid, isNear: Boolean) {
            when (body) {
                Body.VAN -> {
                    solid.addBox(back + 0.05f, bodyFront, -half + 0.02f, half - 0.02f, FLOOR, height - if (isNear) 0.03f else 0f, OWN_PAINT)
                    solid.addBox(back + 0.03f, bodyFront + 0.02f, -half, half, FLOOR - 0.09f, FLOOR + 0.08f, STEEL)
                    if (!isNear) return
                    // The frames round its doors and its front.
                    solid.addBox(back + 0.02f, back + 0.12f, -half + 0.005f, half - 0.005f, FLOOR - 0.05f, height, STEEL)
                    solid.addBox(bodyFront - 0.09f, bodyFront + 0.01f, -half + 0.005f, half - 0.005f, FLOOR - 0.05f, height, STEEL)
                }
                Body.TARPAULIN -> {
                    // The bed's sides, then the sheet over its load.
                    solid.addBox(back + 0.04f, bodyFront, -half, half, FLOOR - 0.08f, 1.72f, STEEL)
                    val sheet = listOf(
                        -half + 0.05f to 1.6f, half - 0.05f to 1.6f, half - 0.05f to height - 0.4f, half - 0.5f to height,
                        -half + 0.5f to height, -half + 0.05f to height - 0.4f,
                    )
                    solid.addPrism(sheet.map { (y, z) -> Point(back + 0.09f, y, z) }, Point(bodyFront - back - 0.16f, 0f, 0f), TARPAULIN)
                    if (!isNear) return
                    // Three posts down each side, one box across, and the guard behind the cab.
                    for (post in 1..3) {
                        val x = back + (bodyFront - back) * post / 4
                        solid.addBox(x - 0.05f, x + 0.05f, -half + 0.02f, half - 0.02f, 1.5f, height - 0.46f, SLATE)
                    }
                    solid.addBox(bodyFront - 0.05f, bodyFront + 0.03f, -half + 0.06f, half - 0.06f, 1.5f, height - 0.42f, STEEL)
                }
                Body.TAIL_LIFT -> {
                    solid.addBox(back + 0.16f, bodyFront, -half + 0.02f, half - 0.02f, FLOOR, height, WHITE)
                    solid.addBox(back + 0.14f, bodyFront + 0.02f, -half, half, FLOOR - 0.09f, FLOOR + 0.22f, BLUE)
                    // The lift's plate, folded up against the doors.
                    solid.addBox(back + 0.04f, back + 0.12f, -half + 0.15f, half - 0.15f, FLOOR - 0.12f, 2.55f, STEEL)
                }
                Body.LONG -> {
                    solid.addBox(back + 0.05f, bodyFront, -half + 0.02f, half - 0.02f, FLOOR, height, WHITE)
                    solid.addBox(back + 0.03f, bodyFront + 0.02f, -half, half, FLOOR - 0.09f, FLOOR + 0.12f, SLATE)
                    solid.addSide(
                        listOf(cabBack + 0.05f to cabHeight - 0.05f, front - 0.55f to cabHeight - 0.05f, cabBack + 0.05f to height - 0.12f),
                        half - 0.2f, cabPaint,
                    )
                    if (!isNear) return
                    // A stripe of the haulier's colour along the box, and the driving lamps on the cab's roof.
                    solid.addBox(back + 0.4f, bodyFront - 0.3f, -half + 0.008f, half - 0.008f, 2.1f, 2.55f, OWN_PAINT)
                    solid.addBox(front - 0.5f, front - 0.4f, -0.75f, 0.75f, cabHeight - 0.04f, cabHeight + 0.15f, HEADLAMP, isLamp = true)
                }
            }
        }

        private companion object {
            /** How high the cab's windscreen starts, and the body's floor is, metres. */
            const val SILL = 1.62f
            const val FLOOR = 1f
            val SIDES = floatArrayOf(-1f, 1f)
        }
    }

    // endregion

    // region Solids

    private class Point(val x: Float, val y: Float, val z: Float) {
        operator fun plus(o: Point) = Point(x + o.x, y + o.y, z + o.z)
        operator fun minus(o: Point) = Point(x - o.x, y - o.y, z - o.z)
        fun cross(o: Point) = Point(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x)
        fun dot(o: Point): Float = x * o.x + y * o.y + z * o.z
    }

    /** Closed convex prisms, each face turned outward, so the renderer may leave out those turned away. */
    private class Solid {
        private val points = ArrayList<Float>()
        private val faces = ArrayList<Int>()
        private val paints = LinkedHashMap<Pair<Int, Boolean>, Int>()

        private fun paint(colour: Int, isLamp: Boolean): Int = paints.getOrPut(colour to isLamp) { paints.size }

        /** All of [shape], as it is. */
        fun add(shape: Shape) {
            val first = points.size / 3
            shape.points.forEach(points::add)
            val own = IntArray(shape.paints.size) { paint(shape.paints[it], shape.lamps[it]) }
            for (at in shape.faces.indices) faces += if (at % 4 == 3) own[shape.faces[at]] else first + shape.faces[at]
        }

        /** The prism from the flat convex [outline] to the same moved [by]. */
        fun addPrism(outline: List<Point>, by: Point, colour: Int, isLamp: Boolean = false) {
            val facing = (outline[1] - outline[0]).cross(outline[2] - outline[0]).dot(by)
            // Its near end looks back, away from the way it runs.
            val near = if (facing > 0) outline.reversed() else outline
            val first = points.size / 3
            for (point in near + near.map { it + by }) {
                // As drawn: x ahead, y up, z right.
                points += point.x
                points += point.z
                points += -point.y
            }
            val paint = paint(colour, isLamp)
            fun face(a: Int, b: Int, c: Int) {
                for (corner in intArrayOf(first + a, first + b, first + c, paint)) faces += corner
            }
            val count = near.size
            for (index in 1 until count - 1) {
                face(0, index, index + 1)
                face(count, count + index + 1, count + index)
            }
            for (index in 0 until count) {
                val next = (index + 1) % count
                face(index, count + index, count + next)
                face(index, count + next, next)
            }
        }

        /** The prism across the vehicle of an [outline] seen from its side (along it, up), [halfWidth] each way. */
        fun addSide(outline: List<Pair<Float, Float>>, halfWidth: Float, colour: Int, isLamp: Boolean = false) =
            addPrism(outline.map { (x, z) -> Point(x, -halfWidth, z) }, Point(0f, 2 * halfWidth, 0f), colour, isLamp)

        fun addBox(x0: Float, x1: Float, y0: Float, y1: Float, z0: Float, z1: Float, colour: Int, isLamp: Boolean = false) =
            addPrism(listOf(Point(x0, y0, z0), Point(x1, y0, z0), Point(x1, y0, z1), Point(x0, y0, z1)), Point(0f, y1 - y0, 0f), colour, isLamp)

        /** A wheel standing on the ground, one flat of its [sides] down. */
        fun addWheel(x: Float, y0: Float, y1: Float, sides: Int) {
            val turn = 2 * PI / sides
            val hub = WHEEL * cosf(turn / 2)
            val outline = List(sides) { side ->
                val angle = -PI / 2 + turn * (side + 0.5f)
                Point(x + WHEEL * cosf(angle), y0, hub + WHEEL * sinf(angle))
            }
            addPrism(outline, Point(0f, y1 - y0, 0f), TYRE)
        }

        fun shape(name: String) = Shape(
            name, IntArray(paints.size) { paints.keys.elementAt(it).first }, BooleanArray(paints.size) { paints.keys.elementAt(it).second },
            points.toFloatArray(), faces.toIntArray(),
        )

        private companion object {
            const val WHEEL = 0.5f
            const val PI = Math.PI.toFloat()
        }
    }

    // endregion
}
