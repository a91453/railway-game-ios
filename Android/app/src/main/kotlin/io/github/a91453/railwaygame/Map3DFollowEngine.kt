package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage

/*
 * Decision 2213 (Android 1:1 port of `Sources/GamePresentation/Map3DFollow.swift`,
 * 1,503 lines, Swift 6.4.4): the 3D map's camera following a train, a bus, a
 * cabin, a boat, a real timetable's train or an aircraft; the guard that keeps
 * it out of the hill at a tunnel; the flight from one camera to another; and
 * which stop the station view watches from.
 *
 * With it, only as far as these rules read them: `Map3DPoint`, `Map3DMatrix`,
 * `Map3DCamera`, `Map3DPick.Space`, `Map3DSpeedSense.cabLens`,
 * `Map3DNextDeparture`'s platform and, for a seat in a car (decision 2258),
 * `Map3DWindowSeatConsist`'s place of it.
 *
 * Parts of the Swift file are translated from Mini Tokyo 3D
 * (https://github.com/nagix/mini-tokyo-3d, commit 220adf8, `src/map.js`
 * `_jumpTo`, `updateTrackingParams` and `startViewAnimation`), used under the
 * MIT License:
 *
 * The MIT License (MIT)
 *
 * Copyright (c) 2019-2026 Akihiko Kusanagi
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 * THE SOFTWARE.
 *
 * View state only: nothing here changes a world. Nothing in the app reads this
 * yet. Every type lives inside the object. Change iOS first: the tests lock the
 * Swift source.
 */
internal object Map3DFollowEngine {
    // region Swift's numbers

    /**
     * Swift's `Float.pi`, which is rounded toward zero: one step under
     * `Math.PI.toFloat()`. Every angle here starts from it.
     */
    const val PI_FLOAT: Float = 3.1415925f

    /** Swift's `min(_:_:)`, which keeps [x] when either is not a number. */
    internal fun least(x: Float, y: Float): Float = if (y < x) y else x

    /** Swift's `max(_:_:)`: [y] when they are equal, [x] when either is not a number. */
    internal fun most(x: Float, y: Float): Float = if (y >= x) y else x

    internal fun least(x: Double, y: Double): Double = if (y < x) y else x

    internal fun most(x: Double, y: Double): Double = if (y >= x) y else x

    /** Swift's `rounded()`: halves away from zero. */
    internal fun rounded(value: Float): Float = DisplayTextEngine.swiftRounded(value.toDouble()).toFloat()

    /** Swift's `Int(_:)` of a floating-point number, which stops the program where this throws. */
    internal fun whole(value: Double): Long {
        require(value > -9_223_372_036_854_777_856.0 && value < 9_223_372_036_854_775_808.0) { "$value is no whole number of 64 bits" }
        return value.toLong()
    }

    internal fun sinf(x: Float): Float = StrictMath.sin(x.toDouble()).toFloat()

    internal fun cosf(x: Float): Float = StrictMath.cos(x.toDouble()).toFloat()

    internal fun tanf(x: Float): Float = StrictMath.tan(x.toDouble()).toFloat()

    internal fun atanf(x: Float): Float = StrictMath.atan(x.toDouble()).toFloat()

    internal fun atan2f(y: Float, x: Float): Float = StrictMath.atan2(y.toDouble(), x.toDouble()).toFloat()

    internal fun logf(x: Float): Float = StrictMath.log(x.toDouble()).toFloat()

    internal fun log2f(x: Float): Float = (StrictMath.log(x.toDouble()) / LOG_OF_TWO).toFloat()

    internal fun powf(x: Float, y: Float): Float = StrictMath.pow(x.toDouble(), y.toDouble()).toFloat()

    internal fun expf(x: Float): Float = StrictMath.exp(x.toDouble()).toFloat()

    internal fun tanhf(x: Float): Float = StrictMath.tanh(x.toDouble()).toFloat()

    internal fun sqrtf(x: Float): Float = StrictMath.sqrt(x.toDouble()).toFloat()

    private val LOG_OF_TWO: Double = StrictMath.log(2.0)

    private fun abs(x: Float): Float = kotlin.math.abs(x)

    // endregion

    // region Space (`Map3DGeometry.swift`, `Map3DPick.Space`)

    /** A point or direction in the 3D map's space, in metres: x east, y up, z south (`Map3DPoint`). */
    data class Point(val x: Float, val y: Float, val z: Float) {
        operator fun plus(b: Point): Point = Point(x + b.x, y + b.y, z + b.z)

        operator fun minus(b: Point): Point = Point(x - b.x, y - b.y, z - b.z)

        operator fun times(s: Float): Point = Point(x * s, y * s, z * s)

        operator fun unaryMinus(): Point = Point(-x, -y, -z)

        fun dot(b: Point): Float = x * b.x + y * b.y + z * b.z

        fun cross(b: Point): Point = Point(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x)

        val length: Float get() = sqrtf(dot(this))

        /** The same direction one metre long, or `null` for no direction. */
        val normalized: Point?
            get() {
                val size = length
                return if (size > 0f && size.isFinite()) this * (1f / size) else null
            }

        companion object {
            val ZERO = Point(0f, 0f, 0f)
        }
    }

    /** Four by four, column by column (`Map3DMatrix`). */
    class Matrix(val columns: FloatArray) {
        init {
            require(columns.size == 16) { "A matrix has 16 numbers" }
        }

        operator fun times(b: Matrix): Matrix {
            val result = FloatArray(16)
            for (column in 0 until 4) {
                for (row in 0 until 4) {
                    var sum = 0f
                    for (k in 0 until 4) sum += columns[k * 4 + row] * b.columns[column * 4 + k]
                    result[column * 4 + row] = sum
                }
            }
            return Matrix(result)
        }

        /** [point] taken through the matrix, divided by its w; `null` behind the eye. */
        fun project(point: Point): Point? {
            val v = floatArrayOf(point.x, point.y, point.z, 1f)
            val out = FloatArray(4)
            for (row in 0 until 4) {
                for (k in 0 until 4) out[row] += columns[k * 4 + row] * v[k]
            }
            if (!(out[3] > 0f)) return null
            return Point(out[0] / out[3], out[1] / out[3], out[2] / out[3])
        }
    }

    /** Where the scene's metres are in the world: its origin, in world units (`Map3DPick.Space`). */
    data class Space(val originX: Double, val originY: Double) {
        fun point(coordinate: WorldCoordinate): Point = Point(
            ((coordinate.x.toDouble() - originX) / METRE).toFloat(),
            (coordinate.z.toDouble() / METRE).toFloat(),
            ((coordinate.y.toDouble() - originY) / METRE).toFloat(),
        )
    }

    /** World units in a metre. */
    internal const val METRE: Double = 64.0

    // endregion

    // region The camera (`Map3DCamera.swift`)

    /** The view's size in points. */
    data class Viewport(val width: Float, val height: Float)

    /** How far the picture moves aside on the screen, in the view's -1 to 1 (`CameraFramingShift`). */
    data class FramingShift(val x: Double, val y: Double) {
        companion object {
            val NONE = FramingShift(0.0, 0.0)
        }
    }

    /** What the view draws between, in metres from the eye. */
    data class DepthRange(val near: Float, val far: Float)

    /** The 3D map's camera (`Map3DCamera`); [of] makes one within [NEAREST] and [FARTHEST], as Swift's `init`. */
    data class Camera(
        val target: Point,
        val distance: Float,
        /** The way the view faces, in radians clockwise from north. */
        val heading: Float,
        val viewport: Viewport,
        val tiltsFrom: Float = FLAT_FROM,
        /** A tilt set outright, from straight down; `null` tilts by the distance. */
        val pitch: Float? = null,
        /** The view's height as an angle; `null` is [FIELD_OF_VIEW]. */
        val lens: Float? = null,
        val lean: Float = 0f,
        val roll: Float = 0f,
        val framingShift: FramingShift = FramingShift.NONE,
        val skyReach: Float = 0f,
    ) {
        val tilt: Float get() = pitch ?: tilt(distance, tiltsFrom, lean)

        val fieldOfViewTall: Float get() = lens ?: FIELD_OF_VIEW

        /** The level way the view faces, and the way to its right. */
        val forward: Point get() = Point(sinf(heading), 0f, -cosf(heading))
        val right: Point get() = Point(cosf(heading), 0f, sinf(heading))

        val eye: Point get() = target - forward * (distance * sinf(tilt)) + Point(0f, distance * cosf(tilt), 0f)

        val view: Matrix
            get() {
                val eye = eye
                val look = (target - eye).normalized ?: Point(0f, -1f, 0f)
                val back = -look
                var side = right
                var up = back.cross(side).normalized ?: forward
                if (roll != 0f && roll.isFinite()) {
                    val c = cosf(roll)
                    val s = sinf(roll)
                    val level = side
                    val upright = up
                    side = level * c - upright * s
                    up = level * s + upright * c
                }
                return Matrix(
                    floatArrayOf(
                        side.x, up.x, back.x, 0f,
                        side.y, up.y, back.y, 0f,
                        side.z, up.z, back.z, 0f,
                        -side.dot(eye), -up.dot(eye), -back.dot(eye), 1f,
                    ),
                )
            }

        val depthRange: DepthRange get() = DepthRange(most(1f, distance * 0.02f), distance * 6f + 4_000f + skyReach)

        /** Depth runs from 1 at the near plane to 0 at the far one. */
        val projection: Matrix
            get() {
                val aspect = most(viewport.width, 1f) / most(viewport.height, 1f)
                val f = 1f / tanf(fieldOfViewTall / 2f)
                val (near, far) = depthRange
                return Matrix(
                    floatArrayOf(
                        f / aspect, 0f, 0f, 0f,
                        0f, f, 0f, 0f,
                        -framingShift.x.toFloat(), -framingShift.y.toFloat(), near / (far - near), -1f,
                        0f, 0f, near * far / (far - near), 0f,
                    ),
                )
            }

        val viewProjection: Matrix get() = projection * view

        /** Where [point] is drawn through [matrix], from the view's top left; `null` behind the eye or outside the drawn depth. */
        fun screenPoint(point: Point, matrix: Matrix = viewProjection): ScreenPoint? {
            val clip = matrix.project(point) ?: return null
            if (!(clip.z >= 0f && clip.z <= 1f)) return null
            return ScreenPoint((clip.x + 1f) / 2f * viewport.width, (1f - clip.y) / 2f * viewport.height)
        }

        companion object {
            const val NEAREST: Float = 60f
            const val FARTHEST: Float = 12_000f
            const val FIELD_OF_VIEW: Float = 35f * PI_FLOAT / 180f
            const val FLAT_FROM: Float = 800f
            const val TILTED_FROM: Float = 120f
            const val MOST_TILT: Float = 42f * PI_FLOAT / 180f
            const val MOST_LEAN: Float = 80f * PI_FLOAT / 180f
            const val LEAN_HOLDS_TO: Float = 1_200f
            const val LEAN_GONE_FROM: Float = 2_400f

            fun of(
                target: Point = Point.ZERO,
                distance: Float = 1_200f,
                heading: Float = 0f,
                viewport: Viewport = Viewport(390f, 844f),
            ): Camera = Camera(target, least(most(distance, NEAREST), FARTHEST), heading, viewport)

            /** The tilt from straight down at [distance], flat from [flat] out. */
            fun tilt(distance: Float, flat: Float = FLAT_FROM): Float {
                val most = least(TILTED_FROM, most(NEAREST, flat * 0.45f))
                if (!(distance < flat)) return 0f
                if (!(distance > most)) return MOST_TILT
                val t = (logf(flat) - logf(distance)) / (logf(flat) - logf(most))
                return MOST_TILT * t * t * (3f - 2f * t)
            }

            fun leanShare(distance: Float): Float {
                if (!(distance > LEAN_HOLDS_TO)) return 1f
                if (!(distance < LEAN_GONE_FROM)) return 0f
                val t = (LEAN_GONE_FROM - distance) / (LEAN_GONE_FROM - LEAN_HOLDS_TO)
                return t * t * (3f - 2f * t)
            }

            fun tilt(distance: Float, flat: Float, lean: Float): Float {
                val own = tilt(distance, flat)
                if (!(lean > 0f)) return own
                return least(own + least(lean, MOST_LEAN) * leanShare(distance), most(own, MOST_LEAN))
            }

            /** Whether any of the box may be in view through [matrix]: false only when all its corners lie beyond one side. */
            fun sees(minimum: Point, maximum: Point, matrix: Matrix): Boolean {
                val m = matrix.columns
                var left = true
                var right = true
                var bottom = true
                var top = true
                var near = true
                var far = true
                for (corner in 0 until 8) {
                    val px = if (corner and 1 == 0) minimum.x else maximum.x
                    val py = if (corner and 2 == 0) minimum.y else maximum.y
                    val pz = if (corner and 4 == 0) minimum.z else maximum.z
                    val x = m[0] * px + m[4] * py + m[8] * pz + m[12]
                    val y = m[1] * px + m[5] * py + m[9] * pz + m[13]
                    val z = m[2] * px + m[6] * py + m[10] * pz + m[14]
                    val w = m[3] * px + m[7] * py + m[11] * pz + m[15]
                    if (!(x < -w)) left = false
                    if (!(x > w)) right = false
                    if (!(y < -w)) bottom = false
                    if (!(y > w)) top = false
                    if (!(z < 0f)) near = false
                    if (!(z > w)) far = false
                }
                return !(left || right || bottom || top || near || far)
            }

            /** [heading] as a turn from north, more than -π and at most π. */
            fun turnFromNorth(heading: Float): Float {
                var turn = heading % (2f * PI_FLOAT)
                if (turn > PI_FLOAT) turn -= 2f * PI_FLOAT else if (turn <= -PI_FLOAT) turn += 2f * PI_FLOAT
                return turn
            }
        }
    }

    data class ScreenPoint(val x: Float, val y: Float)

    // endregion

    // region The cab's lens (`Map3DSpeedSense.swift`)

    const val REFERENCE_TOP_SPEED: Float = 300f / 3.6f
    const val DEFAULT_TOP_SPEED: Float = 130f / 3.6f
    const val ABSOLUTE_SHARE: Float = 0.6f
    const val RELATIVE_SHARE: Float = 0.4f
    const val LENS_START_SPEED: Float = 50f / 3.6f
    const val WIDEST_LENS_LANDSCAPE: Float = 84f * PI_FLOAT / 180f
    const val WIDEST_LENS_PORTRAIT: Float = 90f * PI_FLOAT / 180f

    /** How fast [speed] feels on a train that runs at most [maxSpeed], 0 at [from] and below to 1. */
    fun blendedSpeed(speed: Float, maxSpeed: Float?, from: Float): Float {
        if (!(speed.isFinite() && speed > from)) return 0f
        val own = maxSpeed?.takeIf { it.isFinite() && it > 0f } ?: DEFAULT_TOP_SPEED
        val cap = most(own, from + 5f)
        val absolute = least((speed - from) / (REFERENCE_TOP_SPEED - from), 1f)
        val relative = least((speed - from) / (cap - from), 1f)
        return ABSOLUTE_SHARE * absolute + RELATIVE_SHARE * relative
    }

    /** The cab's lens (radians, top to bottom) at [speed]: wider the faster it runs, past 50 km/h (decision 1966). */
    fun cabLens(speed: Float, maxSpeed: Float?, viewport: Viewport, reduceMotion: Boolean): Float {
        if (reduceMotion || !(speed > LENS_START_SPEED)) return CAB_LENS
        val widest = if (viewport.height > viewport.width) WIDEST_LENS_PORTRAIT else WIDEST_LENS_LANDSCAPE
        return CAB_LENS + (widest - CAB_LENS) * smoothstep(0f, 1f, blendedSpeed(speed, maxSpeed, LENS_START_SPEED))
    }

    private fun smoothstep(low: Float, high: Float, x: Float): Float {
        if (!(high > low)) return if (x < low) 0f else 1f
        val t = least(most((x - low) / (high - low), 0f), 1f)
        return t * t * (3f - 2f * t)
    }

    // endregion

    // region What is followed, and from where

    /** Where the camera stands (`Map3DFollow.View`). */
    enum class View(val rawValue: String) {
        /** Low behind the train. */
        BACK("back"),

        /** Above and behind it. */
        ABOVE_BACK("aboveBack"),

        /** From the cab, looking ahead down the line (decision 337). */
        CAB("cab"),

        /** In a car by its window (decision 578). */
        WINDOW("window"),

        /** Beside the train, the whole of it in view (decision 403). */
        SIDE("side"),

        /** On the platform of the stop ahead ([Lookout]). */
        STATION("station"),
        ;

        /** The tilt from straight down, in radians. */
        val tilt: Float
            get() = when (this) {
                BACK -> 85f * PI_FLOAT / 180f
                ABOVE_BACK -> 60f * PI_FLOAT / 180f
                CAB -> PI_FLOAT / 2f - CAB_LOOK_DOWN
                WINDOW -> PI_FLOAT / 2f - WINDOW_LOOK_DOWN
                SIDE -> atan2f(SIDE_AWAY, SIDE_UP)
                STATION -> PI_FLOAT / 2f
            }

        fun text(language: DisplayLanguage): String = when (this) {
            BACK -> language.pick("Behind", "後方", "後方")
            ABOVE_BACK -> language.pick("Above", "上後方", "後方上空")
            CAB -> language.pick("Cab", "駕駛室", "運転台")
            WINDOW -> language.pick("Window", "車窗", "窓側")
            SIDE -> language.pick("Side", "旁邊", "側")
            STATION -> language.pick("Station", "從車站看", "駅")
        }

        /** What the button does, for a screen reader. */
        fun hint(language: DisplayLanguage): String = when (this) {
            BACK -> language.pick("Follows the train from behind.", "從列車後方跟著看。", "列車を後ろから追います。")
            ABOVE_BACK -> language.pick(
                "Follows the train from above and behind.",
                "從列車後上方跟著看。",
                "列車を後ろ上方から追います。",
            )
            CAB -> language.pick("Looks ahead from the driver's seat.", "從駕駛座看前方。", "運転席から前方を見ます。")
            WINDOW -> language.pick(
                "Sits in a car and looks out of the window.",
                "坐在車廂裡看窗外。",
                "車内に座って窓の外を眺めます。",
            )
            SIDE -> language.pick(
                "Moves alongside the train, showing all of it.",
                "在列車旁邊一起移動，看得到整列。",
                "列車と並んで動き、全体を映します。",
            )
            STATION -> language.pick(
                "Watches the train arrive from the platform of its next stop.",
                "站在下一站的月台，看列車進站。",
                "次の停車駅のホームから列車の到着を見ます。",
            )
        }

        /** The button's name on a boat's follow bar ([FERRY_VIEWS]). */
        fun ferryText(language: DisplayLanguage): String = when (this) {
            CAB -> language.pick("Bridge", "駕駛台", "ブリッジ")
            WINDOW -> language.pick("Window", "船艙窗", "窓側")
            else -> text(language)
        }

        /** What a boat's button does, for a screen reader. */
        fun ferryHint(language: DisplayLanguage): String = when (this) {
            CAB -> language.pick("Looks ahead from the bridge.", "從駕駛台看前方。", "ブリッジから前方を見ます。")
            WINDOW -> language.pick(
                "Sits in the cabin and looks out of the window.",
                "坐在船艙裡看窗外。",
                "客室に座り、窓の外を眺めます。",
            )
            SIDE -> language.pick(
                "Moves alongside the boat, showing all of it.",
                "在船旁邊一起移動，看得到整艘船。",
                "船と並んで動き、全体を映します。",
            )
            else -> language.pick(
                "Follows the boat from above and behind.",
                "從船的後上方跟著看。",
                "船を後ろ上方から追います。",
            )
        }
    }

    /** The side of a train the window view looks out of (`Map3DFollow.WindowSide`, decision 1142). */
    enum class WindowSide(val rawValue: String) {
        LEFT("left"),
        RIGHT("right"),
        ;

        val other: WindowSide get() = if (this == LEFT) RIGHT else LEFT

        /** The window button's name while the window view is chosen. */
        fun text(language: DisplayLanguage): String = when (this) {
            LEFT -> language.pick("Left Window", "左車窗", "左側の車窓")
            RIGHT -> language.pick("Right Window", "右車窗", "右側の車窓")
        }

        /** What the window button does while it is chosen, for a screen reader. */
        fun hint(language: DisplayLanguage): String = when (this) {
            LEFT -> language.pick(
                "Looking out of the left window. Tap again for the right.",
                "正在看左側窗外。再點一次換右側。",
                "左側の窓の外を見ています。もう一度タップすると右側に切り替わります。",
            )
            RIGHT -> language.pick(
                "Looking out of the right window. Tap again for the left.",
                "正在看右側窗外。再點一次換左側。",
                "右側の窓の外を見ています。もう一度タップすると左側に切り替わります。",
            )
        }

        /** The drive menu's item that turns to the other side. */
        fun switchText(language: DisplayLanguage): String = when (this) {
            LEFT -> language.pick("Look Out of the Right Window", "改看右車窗", "右側の車窓を見る")
            RIGHT -> language.pick("Look Out of the Left Window", "改看左車窗", "左側の車窓を見る")
        }

        companion object {
            /** Where the app keeps the side last chosen. */
            const val STORAGE_KEY: String = "map3DFollowWindowSide"
        }
    }

    /** Where the station view stands: a person's eye over the platform (`Map3DFollow.Lookout`). */
    data class Lookout(
        val station: StationID,
        /** In the scene's space. */
        val eye: Point,
        /** Whether the train has left this stop and is still near it. */
        val left: Boolean = false,
    )

    data class BusID(val route: Long, val run: Int)

    data class CabinID(val cableway: Long, val number: Int)

    data class FerryBoatID(val route: Long, val number: Int)

    data class RealTrainID(val system: String, val line: String, val place: String)

    /** A company route's flight leg, by what tells it from the others (`Map3DAircraft.Leg`). */
    data class FlightLeg(val key: String)

    /** `Map3DAircraft.FlightID`. */
    data class FlightID(
        val field: Int = 0,
        val hours: Long = 0L,
        val landing: Boolean,
        val index: Int = 0,
        val leg: FlightLeg? = null,
        /** Santa's sleigh's pass; `null` for an aircraft. */
        val santa: Int? = null,
    )

    /** What the camera follows (`Map3DFollow.Subject`). */
    sealed interface Subject {
        data class Train(val id: TrainID) : Subject

        data class Bus(val id: BusID) : Subject

        data class Cabin(val id: CabinID) : Subject

        data class Ferry(val id: FerryBoatID) : Subject

        /** A real timetable's train, which only the idle mode follows. */
        data class RealTrain(val id: RealTrainID) : Subject

        data class Aircraft(val id: FlightID) : Subject
    }

    /** Which cab is drawn round the eye (`Map3DCabVariant`). */
    enum class CabVariant(val rawValue: String) {
        STANDARD("cab"),
        SLIM("cab_slim"),
        AIRPORT("cab_airport"),
        MAGLEV("cab_maglev"),
        MEIJI("cab_meiji"),
        STEAM("cab_steam"),
    }

    /** Where a followed vehicle is and which way it faces, in the scene's space (`Map3DFollow.Pose`). */
    data class Pose(
        /** The way the front faces, level, one metre long. */
        val forward: Point,
        /** The front of the vehicle on its way, where the cab view looks out from. */
        val nose: Point,
        /** The way under the vehicle, where the following camera looks. */
        val rail: Point,
        /** The middle of the vehicle on the way, and its length in metres. */
        val middle: Point? = null,
        val length: Float = 0f,
        /** The drawn ground at [nose] the camera stays over; `null` off the player's track. */
        val ground: Float? = null,
        val inTunnel: Boolean = false,
        /** The driver's eye over [nose]; `null` for the train's. */
        val eyeHeight: Float? = null,
        val bodyHeight: Float = CAR_HEIGHT,
        /** The window view's eye when it is not a train's. */
        val window: Window? = null,
        /** How far under level the cab view looks; `null` for the train's. */
        val cabLookDown: Float? = null,
        /** Drawn forward speed, metres a second. */
        val speed: Float = 0f,
        val cabVariant: CabVariant? = null,
        /** Radians a metre, positive to the right; `null` reads it from the heading's change. */
        val curvature: Float? = null,
        /** Whether the heading locks at once onto the vehicle's. */
        val tightFollow: Boolean = false,
        /** How far under level the view from behind looks; `null` for the view's own tilt. */
        val lookDown: Float? = null,
        val skyReach: Float = 0f,
        /** The camera set outright, whatever the view. */
        val rig: Rig? = null,
        /** The fastest this train runs, metres a second; `null` where not known. */
        val maxSpeed: Float? = null,
        /** The train's cars, front to back, and its seats, for a seat in one of them ([Follow.windowSeat], decision 2258). */
        val cars: List<Car> = emptyList(),
        val seats: SeatConsist? = null,
    ) {
        /** One car on the rail: its two ends, and the drawn ground over its middle. */
        data class Car(
            val front: Point,
            val back: Point,
            val ground: Float? = null,
            val inTunnel: Boolean = false,
            /** Decision 2349: how it leans with the track of a curve, looking to its front; `null` standing level. */
            val lean: Map3DTrackCantEngine.Pose? = null,
        ) {
            companion object {
                /**
                 * Decision 2349: from its middle on the rail to a place [across] out to [out]
                 * (level, square to it) and [height] over the rail, moved as the car leans, so
                 * an eye just outside its side stays there.
                 */
                fun place(across: Float, out: Point, height: Float, way: Point, lean: Map3DTrackCantEngine.Pose?): Point {
                    val right = if (lean == null) null else Point(-way.z, 0f, way.x).normalized
                    if (lean == null || right == null) return out * across + Point(0f, height, 0f)
                    val side = if (out.x * right.x + out.y * right.y + out.z * right.z < 0f) -1f else 1f
                    val to = lean.placing(Map3DTrackCantEngine.CrossSection((side * across).toDouble(), height.toDouble()))
                    return right * to.lateral.toFloat() + Point(0f, to.height.toFloat(), 0f)
                }
            }
        }

        /** A camera a vehicle places itself: [offset] from [anchor], facing [heading], [lookDown] under level. */
        data class Rig(
            val anchor: Point,
            val offset: Point,
            val heading: Float,
            val lookDown: Float,
            val lens: Float,
            val zooms: Boolean,
        )

        /** Where the window view sits: out to the left, over and ahead of the middle. */
        data class Window(val across: Float, val height: Float, val lookDown: Float, val ahead: Float = 0f)
    }

    /**
     * A train's cars as its seats need them (`Map3DWindowSeatConsist`), as far
     * as the camera reads it: where a seat is in the train as it runs now.
     */
    data class SeatConsist(
        val layout: Map3DPassengerSeatLayout,
        val carCount: Long,
        val carLengthMm: Long,
        val carWidthMm: Long,
        /** Whether car 1 runs last. */
        val isReversed: Boolean = false,
        /** Locomotives at the front and the back as it runs, where nobody sits. */
        val locomotivesAhead: Long = 0L,
        val locomotivesBehind: Long = 0L,
    ) {
        /** The place of physical car [index] in the train as it runs, and back. */
        fun travelIndex(index: Long): Long = if (isReversed) carCount - 1L - index else index

        /** [selection] in this train: the nearest car with seats, and a row that car has. */
        fun fitted(selection: Map3DPassengerWindowSeatSelection): Map3DPassengerWindowSeatSelection {
            val car = travelIndex(minOf(maxOf(selection.carIndex, 0L), carCount - 1L))
            val place = minOf(maxOf(car, locomotivesAhead), carCount - 1L - locomotivesBehind)
            val bays = Map3DPassengerWindowSeatEngine.baysPerSide(layout, carLengthMm)
            return Map3DPassengerWindowSeatSelection(travelIndex(place), minOf(maxOf(selection.bayIndex, 0L), bays - 1L), selection.side)
        }

        /** Where [selection] looks out of the train: its car from the leading one, and the seat in that car, in metres. */
        fun place(selection: Map3DPassengerWindowSeatSelection): SeatPlace {
            val seat = fitted(selection)
            val along = Map3DPassengerWindowSeatEngine.bayLocalLongitudinalMm(
                layout = layout,
                carLengthMm = carLengthMm,
                bayCount = Map3DPassengerWindowSeatEngine.baysPerSide(layout, carLengthMm),
                bayIndex = seat.bayIndex,
            )
            return SeatPlace(
                car = travelIndex(seat.carIndex).toInt(),
                ahead = (if (isReversed) -along else along).toFloat() / 1_000f,
                across = (carWidthMm / 2L + Map3DPassengerWindowSeatRegistry.WINDOW_BODY_CLEARANCE_MM).toFloat() / 1_000f,
                height = Map3DPassengerWindowSeatRegistry.DEFAULT_WINDOW_EYE_HEIGHT_MM.toFloat() / 1_000f,
                lookDown = Map3DPassengerWindowSeatRegistry.DEFAULT_WINDOW_LOOK_DOWN_DECIDEG.toFloat() / 10f * PI_FLOAT / 180f,
                side = if (isReversed) seat.side.opposite else seat.side,
            )
        }
    }

    /** A seat's window in the train as it runs now (`Map3DWindowSeatConsist.Place`). */
    data class SeatPlace(
        val car: Int,
        val ahead: Float,
        val across: Float,
        val height: Float,
        val lookDown: Float,
        val side: Map3DWindowSide,
    )

    // endregion

    // region The numbers

    /** `Map3DTrains.carWidth` and `carHeight`. */
    const val CAR_WIDTH: Float = 2.9f
    const val CAR_HEIGHT: Float = 3.65f

    /** `Map3DScene.reach`: how far the scene reaches from its middle, in metres. */
    const val SCENE_REACH: Double = 6_000.0

    /** The views each kind of vehicle offers, in the bar's order. */
    val REAL_TRAIN_VIEWS: List<View> = listOf(View.SIDE, View.BACK, View.ABOVE_BACK, View.CAB)
    val CABIN_VIEWS: List<View> = listOf(View.WINDOW, View.ABOVE_BACK, View.SIDE)
    val FERRY_VIEWS: List<View> = listOf(View.CAB, View.WINDOW, View.ABOVE_BACK, View.SIDE)
    val AIRCRAFT_VIEWS: List<View> = listOf(View.BACK, View.SIDE, View.WINDOW)

    /** How close the camera starts to a cabin and to a boat, of the train's distance. */
    const val CABIN_SCALE: Float = 0.5f
    const val FERRY_SCALE: Float = 0.5f

    /** The nearest and farthest a pinch takes [Follow.scale]. */
    const val LEAST_SCALE: Float = 0.4f
    const val MOST_SCALE: Float = 4f

    /** Mini Tokyo 3D's metres on the ground a pixel at zoom 18.5 at Tokyo Station: about 0.171. */
    val METRES_PER_POINT: Float = run {
        val latitude = 35.6814 * Math.PI / 180.0
        (2.0 * Math.PI * 6_378_137.0 * StrictMath.cos(latitude) / (512.0 * StrictMath.pow(2.0, 18.5))).toFloat()
    }

    /** Mini Tokyo 3D's share of the way to the train's heading a frame at 60 a second. */
    const val HEADING_SHARE_A_FRAME: Float = 0.02f

    val CAB_LOOK_DOWN: Float = atanf(0.04f / 2f)
    const val CAB_LENS: Float = 68f * PI_FLOAT / 180f
    const val CAB_EYE_HEIGHT: Float = 0.3f + (CAR_HEIGHT - 0.3f) / 2f - 0.04f
    const val CAB_LEAD: Float = 0.6f

    /** The eye in the low cab view, over the rails (decision 1966). */
    const val LOW_CAB_EYE_HEIGHT: Float = 1.04f

    const val WINDOW_EYE_HEIGHT: Float = 2f
    const val WINDOW_EYE_ACROSS: Float = CAR_WIDTH / 2f + 0.04f + 0.1f
    const val WINDOW_LOOK_DOWN: Float = 2f * PI_FLOAT / 180f

    /** How far ahead the stop of the station view can be for it to be offered, in metres. */
    const val STATION_REACH: Double = 2.0 * SCENE_REACH

    const val SIDE_ACROSS: Float = 33f
    const val SIDE_BACK: Float = 16f
    const val SIDE_UP: Float = 10f
    const val SIDE_TRAIN_LENGTH: Float = 27.75f
    const val WATCH_LENS: Float = 58f * PI_FLOAT / 180f

    /** How far out the eye beside the train stands, level, from the middle of the cars. */
    val SIDE_AWAY: Float = sqrtf(SIDE_ACROSS * SIDE_ACROSS + SIDE_BACK * SIDE_BACK)

    /** How far right of the train's heading the camera beside it faces. */
    val SIDE_BEARING: Float = atan2f(SIDE_ACROSS, SIDE_BACK)

    const val STATION_EYE_HEIGHT: Float = 1.15f + 1.6f
    const val STATION_EYE_ACROSS: Float = 1.6f + 3.2f / 2f

    /** Decision 1160: nearer through a wider lens the faster it runs, between these speeds (m/s), and the most of it. */
    const val SPEED_FEEL_START: Float = 5f
    const val SPEED_FEEL_FULL: Float = 30f
    const val SPEED_FEEL_BEHIND: Float = 2f
    const val SPEED_FEEL_SIDE: Float = 1.4f

    /** Decision 1096: the look ahead of the front along the way it runs. */
    const val LEAD_MIN_SPEED: Float = 0.5f
    const val LEAD_FULL_SPEED: Float = 22f
    const val MAX_LEAD_DISTANCE: Float = 16f
    const val LEAD_VIEWPORT_SHARE: Float = 0.18f
    const val LEAD_CURVE_START: Float = 8f * PI_FLOAT / 180f
    const val LEAD_CURVE_END: Float = 40f * PI_FLOAT / 180f

    /** Decision 1210: the camera banked through a curve. */
    const val MAX_CURVE_LEAN: Float = 2f * PI_FLOAT / 180f
    /** Decision 2421: how much of the track's own lean the cab and the windows take, and the most the cab banks with it. */
    const val CANT_SHARE: Float = 0.5f
    const val MOST_CAB_LEAN: Float = 4f * PI_FLOAT / 180f
    const val CURVE_LEAN_MIN_SPEED: Float = 2f
    const val CURVE_LEAN_FULL_SPEED: Float = 8f
    const val CURVE_LEAN_REFERENCE_ACCEL: Float = 1f
    const val CURVE_LEAN_TIME_CONSTANT: Float = 0.35f

    /** Decision 778: from behind through a narrower lens, the front on the lower third line. */
    const val FOLLOW_LENS: Float = 30f * PI_FLOAT / 180f
    const val AHEAD_SHARE: Float = 1f / 3f
    const val MOST_AHEAD_TILT: Float = 85f * PI_FLOAT / 180f

    // endregion

    // region The views of each vehicle

    /** The cabin view nearest [view]. */
    fun cabinView(view: View): View = when (view) {
        View.WINDOW, View.CAB -> View.WINDOW
        View.SIDE -> View.SIDE
        View.BACK, View.ABOVE_BACK, View.STATION -> View.ABOVE_BACK
    }

    /** The boat view nearest [view]. */
    fun ferryView(view: View): View = when (view) {
        View.CAB -> View.CAB
        View.WINDOW -> View.WINDOW
        View.SIDE -> View.SIDE
        View.BACK, View.ABOVE_BACK, View.STATION -> View.ABOVE_BACK
    }

    /** The aircraft view nearest [view]. */
    fun aircraftView(view: View): View = when (view) {
        View.WINDOW, View.CAB -> View.WINDOW
        View.SIDE -> View.SIDE
        View.BACK, View.ABOVE_BACK, View.STATION -> View.BACK
    }

    /** How far the camera starts from an aircraft [length] metres long, of the train's distance. */
    fun aircraftScale(length: Float): Float = least(most(length / 26f, LEAST_SCALE), 3f)

    /** How far the camera stands from the train in a view [viewportHeight] points tall. */
    fun distance(viewportHeight: Float): Float =
        METRES_PER_POINT * most(viewportHeight, 1f) / (2f * tanf(Camera.FIELD_OF_VIEW / 2f))

    /** The share of the way to the train's heading the camera turns in [elapsed] seconds, of four frames at most (decision 2421). */
    fun headingShare(elapsed: Double): Float {
        val frames = least(most(if (elapsed.isFinite()) elapsed else 0.0, 0.0) * 60.0, 4.0)
        return 1f - powf(1f - HEADING_SHARE_A_FRAME, frames.toFloat())
    }

    /** The way [forward] (level) faces, in radians clockwise from north. */
    fun heading(forward: Point): Float = atan2f(forward.x, -forward.z)

    /** Whether the station view is offered with [remainingMetres] of run to its stop (`null`: unknown). */
    fun stationViewIsOffered(remainingMetres: Double?): Boolean = remainingMetres == null || remainingMetres <= STATION_REACH

    /** What the station button says while the stop is too far. */
    fun stationTooFarText(language: DisplayLanguage): String =
        language.pick("The next stop is too far.", "下一站太遠。", "次の停車駅が遠すぎます。")

    /** The side view's offsets' scale for a train [length] metres long seen in [viewport]. */
    fun sideScale(length: Float, viewport: Viewport): Float {
        val aspect = most(viewport.width, 1f) / most(viewport.height, 1f)
        val narrow = most(1f, 0.92f / most(0.4f, aspect))
        return narrow * most(1f, length / SIDE_TRAIN_LENGTH)
    }

    /** How far past the stop it left the station view stays there, in metres. */
    fun stationLingerMetres(trainLength: Long): Long =
        Math.addExact(Math.multiplyExact(2L, maxOf(trainLength, 0L)) / WorldCoordinate.UNITS_PER_METRE, 100L)

    // endregion

    // region Cameras

    /** The camera at [eye] looking at [target] through [lens]; [from] itself where there is no such look. */
    internal fun cameraLooking(eye: Point, target: Point, lens: Float, from: Camera): Camera {
        val look = target - eye
        val level = Point(look.x, 0f, look.z).length
        val way = look.normalized
        if (way == null || !(level > 0.001f)) return from
        val distance = least(most(look.length, Camera.NEAREST), Camera.FARTHEST)
        return from.copy(
            heading = heading(look),
            pitch = atan2f(level, -look.y),
            lens = lens,
            distance = distance,
            target = eye + way * distance,
        )
    }

    /** The target [distance] from [eye] down the look a camera facing [forward] and tilted [tilt] has. */
    private fun targetFrom(eye: Point, forward: Point, distance: Float, tilt: Float): Point =
        eye + forward * (distance * sinf(tilt)) - Point(0f, distance * cosf(tilt), 0f)

    /** The camera a vehicle places itself ([Pose.Rig]), [scale] times as far from it, with a level horizon. */
    internal fun cameraOnRig(rig: Pose.Rig, scale: Float, from: Camera): Camera {
        val tilt = PI_FLOAT / 2f - rig.lookDown
        // An upright view shows less to its sides: from further off.
        val view = from.viewport
        val narrow = if (rig.zooms && view.width > 0f && view.height > view.width) least(view.height / view.width, 2f) else 1f
        val offset = rig.offset * (scale * narrow)
        val distance = least(most(offset.length, Camera.NEAREST), Camera.FARTHEST)
        val next = from.copy(heading = rig.heading, pitch = tilt, lens = rig.lens, roll = 0f, distance = distance)
        return next.copy(target = targetFrom(rig.anchor + offset, next.forward, distance, tilt))
    }

    /** How much the lens's tangent widens at [speed]: 1 at [SPEED_FEEL_START] to [most] at [SPEED_FEEL_FULL]. */
    fun speedFeel(speed: Float, most: Float): Float {
        if (!(speed.isFinite() && most > 1f)) return 1f
        return 1f + (most - 1f) * smoothstep(SPEED_FEEL_START, SPEED_FEEL_FULL, speed)
    }

    /** [lens] with its tangent [by] times as large. */
    fun widened(lens: Float, by: Float): Float {
        if (!(by.isFinite() && by > 1f)) return lens
        return 2f * atanf(tanf(lens / 2f) * by)
    }

    /** How far ahead of the front the camera looks along the way it runs, in metres (decision 1096). */
    fun leadingHeadroom(speed: Float, headingDelta: Float, distance: Float, tilt: Float, viewport: Viewport): Float {
        if (!(speed.isFinite() && speed > LEAD_MIN_SPEED && distance.isFinite() && distance > 0f && tilt.isFinite())) return 0f
        val speedBlend = smoothstep(LEAD_MIN_SPEED, LEAD_FULL_SPEED, speed)
        if (!(speedBlend > 0f)) return 0f

        val turn = abs(Camera.turnFromNorth(headingDelta))
        val curveFactor = 1f - smoothstep(LEAD_CURVE_START, LEAD_CURVE_END, turn)
        if (!(curveFactor > 0f)) return 0f

        val halfHeight = distance * tanf(FOLLOW_LENS / 2f)
        val aspect = most(viewport.width, 1f) / most(viewport.height, 1f)
        val halfWidth = halfHeight * aspect
        val cosTilt = most(cosf(least(most(tilt, 0f), PI_FLOAT / 2f - 0.01f)), 0.08f)
        val verticalCap = (halfHeight * LEAD_VIEWPORT_SHARE) / most(cosTilt, 0.25f)
        val lateralCap = (halfWidth * 0.25f) / most(abs(sinf(turn)), 0.15f)
        val viewportCap = least(least(verticalCap, lateralCap), distance * 0.22f)

        return most(0f, least(MAX_LEAD_DISTANCE, viewportCap) * speedBlend * curveFactor)
    }

    /** The bank wanted on track of signed [curvature] (rad/m) at [speed] (m/s), within [MAX_CURVE_LEAN] (decision 1210). */
    fun targetCurveLean(curvature: Float, speed: Float): Float {
        if (!(curvature.isFinite() && speed.isFinite() && speed > CURVE_LEAN_MIN_SPEED)) return 0f
        val speedGate = smoothstep(CURVE_LEAN_MIN_SPEED, CURVE_LEAN_FULL_SPEED, speed)
        if (!(speedGate > 0f)) return 0f
        val lateralAccel = curvature * speed * speed
        return MAX_CURVE_LEAN * tanhf(lateralAccel / CURVE_LEAN_REFERENCE_ACCEL) * speedGate
    }

    /** The bank after [elapsed] seconds on its way from [current] to [target], within [limit]; none with [reduceMotion]. */
    fun smoothedCurveLean(
        current: Float,
        target: Float,
        elapsed: Double,
        snap: Boolean = false,
        reduceMotion: Boolean = false,
        limit: Float = MAX_CURVE_LEAN,
    ): Float {
        if (reduceMotion) return 0f
        val clampedTarget = if (target.isFinite()) least(most(target, -limit), limit) else 0f
        if (snap) return clampedTarget
        val clampedCurrent = if (current.isFinite()) least(most(current, -limit), limit) else 0f
        if (!(elapsed.isFinite() && elapsed > 0.0)) return clampedCurrent
        val dt = least(elapsed, 0.25).toFloat()
        val alpha = 1f - expf(-dt / CURVE_LEAN_TIME_CONSTANT)
        return clampedCurrent + (clampedTarget - clampedCurrent) * alpha
    }

    /**
     * The cab's bank on a curve (decision 2421): [CANT_SHARE] of the lean of
     * the track under the front car ([cant], positive to the left), or the
     * speed's ([curve], decision 1210) where that is more, never the two together.
     */
    fun cabLean(curve: Float, cant: Map3DTrackCantEngine.Pose?): Float {
        if (cant == null) return curve
        val lean = -cant.rollRadians.toFloat() * CANT_SHARE
        return if (abs(lean) > abs(curve)) lean else curve
    }

    /**
     * How much further under level a window looks in a car leaning with its
     * track, in radians (decision 2421): out of its side the horizon stays
     * level and moves up on the inside of the curve, down on the outside.
     */
    fun cantLookDown(cant: Map3DTrackCantEngine.Pose?, toLeft: Boolean, reduceMotion: Boolean): Float {
        if (cant == null || reduceMotion) return 0f
        return cant.rollRadians.toFloat() * CANT_SHARE * (if (toLeft) 1f else -1f)
    }

    /**
     * [behind], the camera looking at the train's front, turned to look
     * further ahead through [lens]: the front [AHEAD_SHARE] under the middle,
     * from the same distance (decision 778).
     */
    internal fun lookingAhead(behind: Camera, lens: Float = FOLLOW_LENS): Camera {
        val below = atanf(tanf(lens / 2f) * AHEAD_SHARE)
        val tilt = least(behind.tilt + below, most(behind.tilt, MOST_AHEAD_TILT))
        // The front is `below` under the look, from the same distance.
        val dip = PI_FLOAT / 2f - tilt + below
        val way = behind.forward
        val height = behind.distance * sinf(dip)
        val eye = behind.target - way * (behind.distance * cosf(dip)) + Point(0f, height, 0f)
        return behind.copy(lens = lens, pitch = tilt, target = targetFrom(eye, way, behind.distance, tilt))
    }

    // endregion

    // region Following

    /** The camera following a vehicle (`Map3DFollow`); view state only. */
    @ConsistentCopyVisibility
    data class Follow private constructor(
        val subject: Subject,
        val view: View,
        /** Which side of a train the window view looks out of. */
        val windowSide: WindowSide = WindowSide.LEFT,
        /** A train's cab view from low over the rails; no other view or vehicle heeds it. */
        val lowCab: Boolean = false,
        /** Where the station view stands; `null` follows from behind instead. */
        val lookout: Lookout? = null,
        /** How far the camera stands, as a share of [distance]: a pinch moves it. */
        val scale: Float = 1f,
        /** The distance of this one look from beside, in [scale]'s place while it lasts. */
        val lookScale: Float? = null,
        /** The seat of a train the window view looks out from; `null` looks out of the train's middle on [windowSide]. */
        val windowSeat: Map3DPassengerWindowSeatSelection? = null,
    ) {
        val train: TrainID? get() = (subject as? Subject.Train)?.id
        val bus: BusID? get() = (subject as? Subject.Bus)?.id
        val cabin: CabinID? get() = (subject as? Subject.Cabin)?.id
        val ferry: FerryBoatID? get() = (subject as? Subject.Ferry)?.id
        val realTrain: RealTrainID? get() = (subject as? Subject.RealTrain)?.id
        val aircraft: FlightID? get() = (subject as? Subject.Aircraft)?.id

        /** What Swift's `var`s allow: the view, the window's side, the low cab, the lookout, the distance and the seat changed. */
        fun with(
            view: View = this.view,
            windowSide: WindowSide = this.windowSide,
            lowCab: Boolean = this.lowCab,
            lookout: Lookout? = this.lookout,
            scale: Float = this.scale,
            lookScale: Float? = this.lookScale,
            windowSeat: Map3DPassengerWindowSeatSelection? = this.windowSeat,
        ): Follow = Follow(subject, view, windowSide, lowCab, lookout, scale, lookScale, windowSeat)

        /** Whether a train is followed, the player's or a real timetable's. */
        val isOnRails: Boolean get() = subject is Subject.Train || subject is Subject.RealTrain

        /** Whether the cab's eye is the low one now. */
        val standsLow: Boolean get() = lowCab && view == View.CAB && isOnRails

        /** The follow camera [factor] times closer (more than 1 comes in). */
        fun zoomed(factor: Float): Follow {
            if (!(factor > 0f && factor.isFinite())) return this
            return with(scale = least(most(scale / factor, LEAST_SCALE), MOST_SCALE))
        }

        /** Whether the marker posts beside the track are worked out (decision 1976). */
        fun wantsMarkerPosts(reduceMotion: Boolean): Boolean = view == View.CAB && isOnRails && !reduceMotion

        /**
         * The camera following the vehicle at [head], [elapsed] seconds after
         * [from], turned after it from where [from] faced (at once when
         * [turnsAtOnce]). The cab's lens opens by [lensSpeed] where given,
         * else by the pose's own speed.
         */
        fun camera(
            head: Pose,
            from: Camera,
            elapsed: Double,
            turnsAtOnce: Boolean = false,
            reduceMotion: Boolean = false,
            lensSpeed: Float? = null,
        ): Camera {
            val next = from.copy(skyReach = head.skyReach)
            if (head.rig != null) return cameraOnRig(head.rig, if (head.rig.zooms) scale else 1f, next)
            if (view == View.SIDE) return besideCamera(head, from, next, elapsed, turnsAtOnce, reduceMotion)
            if (view == View.STATION && lookout != null) {
                // At the front of the train, half way up it; a pinch does
                // nothing. As in Swift, from `from`: its sky reach stays.
                return cameraLooking(lookout.eye, head.nose + Point(0f, CAR_HEIGHT / 2f, 0f), WATCH_LENS, from).copy(roll = 0f)
            }
            if (view == View.WINDOW) return windowCamera(head, next, reduceMotion)
            if (view == View.CAB) return cabCamera(head, from, next, elapsed, turnsAtOnce, reduceMotion, lensSpeed)
            return behindCamera(head, from, next, elapsed, turnsAtOnce, reduceMotion)
        }

        private fun besideCamera(
            head: Pose,
            from: Camera,
            next: Camera,
            elapsed: Double,
            turnsAtOnce: Boolean,
            reduceMotion: Boolean,
        ): Camera {
            // Turned after the train as from behind, its heading read back
            // from the way the camera faces.
            val wanted = heading(head.forward)
            val was = from.heading - SIDE_BEARING
            val share = if (turnsAtOnce || head.tightFollow) 1f else headingShare(elapsed)
            val turned = was + Camera.turnFromNorth(wanted - was) * share
            val forward = Point(sinf(turned), 0f, -cosf(turned))
            val left = Point(forward.z, 0f, -forward.x)
            var target = (head.middle ?: head.rail) + Point(0f, head.bodyHeight / 2f, 0f)
            if (head.ground != null) target = target.copy(y = most(target.y, head.ground))
            // Nearer through a wider lens the faster it runs, the train as large.
            val widen = if (reduceMotion) 1f else speedFeel(head.speed, SPEED_FEEL_SIDE)
            val k = sideScale(head.length, from.viewport) * (lookScale ?: scale) / widen
            val eye = target + left * (SIDE_ACROSS * k) - forward * (SIDE_BACK * k) + Point(0f, SIDE_UP * k, 0f)
            return cameraLooking(eye, target, widened(WATCH_LENS, widen), next).copy(roll = 0f)
        }

        /** The camera from [windowSeat], along its own car's rails and square to them; `null` with no seat or no cars drawn. */
        private fun seatCamera(head: Pose, from: Camera, reduceMotion: Boolean): Camera? {
            if (windowSeat == null || train == null || head.seats == null || head.cars.isEmpty()) return null
            val place = head.seats.place(windowSeat)
            val car = head.cars[minOf(place.car, head.cars.size - 1)]
            val along = car.front - car.back
            val way = along.normalized ?: return from
            val level = Point(along.x, 0f, along.z).normalized ?: return from
            val out = Point(level.z, 0f, -level.x) * (if (place.side == Map3DWindowSide.LEFT) 1f else -1f)
            val tilt = PI_FLOAT / 2f - place.lookDown - cantLookDown(car.lean, place.side == Map3DWindowSide.LEFT, reduceMotion)
            val next = from.copy(heading = heading(out), pitch = tilt, lens = CAB_LENS, distance = Camera.NEAREST, roll = 0f)
            // A car drawn shorter than its seats were laid out for keeps them off its ends.
            val end = most(0f, along.length / 2f - Map3DPassengerWindowSeatRegistry.END_CLEARANCE_GUARD_MM.toFloat() / 1_000f)
            var eye = (car.front + car.back) * 0.5f + way * least(most(place.ahead, -end), end)
            eye = eye + Pose.Car.place(place.across, out, place.height, along, car.lean)
            if (car.ground != null && !car.inTunnel) eye = eye.copy(y = most(eye.y, car.ground + place.height))
            return next.copy(target = targetFrom(eye, next.forward, next.distance, tilt))
        }

        private fun windowCamera(head: Pose, from: Camera, reduceMotion: Boolean): Camera {
            seatCamera(head, from, reduceMotion)?.let { return it }
            // Fixed to the car, turned with it at once. A bus keeps right, so
            // its window is the right one; a train's is the side chosen.
            val forward = head.forward
            val toLeft = if (bus != null) -1f else if (windowSide == WindowSide.LEFT) 1f else -1f
            val left = Point(forward.z, 0f, -forward.x) * toLeft
            val seat = head.window ?: Pose.Window(WINDOW_EYE_ACROSS, WINDOW_EYE_HEIGHT, WINDOW_LOOK_DOWN)
            // Decision 2349: leaning with the train's middle car.
            val lean = head.cars.getOrNull(head.cars.size / 2)?.lean
            val tilt = PI_FLOAT / 2f - seat.lookDown - cantLookDown(lean, toLeft > 0f, reduceMotion)
            val next = from.copy(heading = heading(left), pitch = tilt, lens = CAB_LENS, distance = Camera.NEAREST, roll = 0f)
            var eye = (head.middle ?: head.rail) + Pose.Car.place(seat.across, left, seat.height, forward, lean) + forward * seat.ahead
            if (head.ground != null && !head.inTunnel) eye = eye.copy(y = most(eye.y, head.ground + seat.height))
            return next.copy(target = targetFrom(eye, next.forward, next.distance, tilt))
        }

        private fun cabCamera(
            head: Pose,
            from: Camera,
            start: Camera,
            elapsed: Double,
            turnsAtOnce: Boolean,
            reduceMotion: Boolean,
            lensSpeed: Float?,
        ): Camera {
            // From the eye, the target the nearest distance ahead down the
            // look; the eye stays at any distance, so a pinch does nothing.
            val wanted = heading(head.forward)
            val tilt = if (head.cabLookDown != null) PI_FLOAT / 2f - head.cabLookDown else view.tilt
            var lens = CAB_LENS
            var roll = 0f
            if (isOnRails) {
                lens = cabLens(lensSpeed ?: head.speed, head.maxSpeed, from.viewport, reduceMotion)
                val curvature = when {
                    head.curvature != null -> head.curvature
                    !turnsAtOnce && elapsed.isFinite() && elapsed > 0.0 && head.speed > CURVE_LEAN_MIN_SPEED -> {
                        val dt = most(elapsed, 1.0 / 120.0).toFloat()
                        Camera.turnFromNorth(wanted - from.heading) / (dt * head.speed)
                    }
                    else -> 0f
                }
                roll = smoothedCurveLean(
                    current = from.roll,
                    target = cabLean(targetCurveLean(curvature, head.speed), head.cars.firstOrNull()?.lean),
                    elapsed = elapsed,
                    snap = turnsAtOnce && head.curvature != null,
                    reduceMotion = reduceMotion,
                    limit = MOST_CAB_LEAN,
                )
            }
            val next = start.copy(heading = wanted, pitch = tilt, lens = lens, distance = Camera.NEAREST, roll = roll)
            val height = if (standsLow) LOW_CAB_EYE_HEIGHT else head.eyeHeight ?: CAB_EYE_HEIGHT
            var eye = head.nose + head.forward * CAB_LEAD + Point(0f, height, 0f)
            // Over the ground where it covers the track, not in it; in a
            // tunnel, in its bore.
            if (head.ground != null && !head.inTunnel) eye = eye.copy(y = most(eye.y, head.ground + height))
            return next.copy(target = targetFrom(eye, next.forward, next.distance, tilt))
        }

        private fun behindCamera(
            head: Pose,
            from: Camera,
            start: Camera,
            elapsed: Double,
            turnsAtOnce: Boolean,
            reduceMotion: Boolean,
        ): Camera {
            var target = head.rail
            // The ground over the train where it covers it, so the camera does
            // not go under the ground with it.
            if (head.ground != null) target = target.copy(y = most(target.y, head.ground))
            // From the station with no platform to stand on: from above behind.
            var pitch = (if (view == View.STATION) View.ABOVE_BACK else view).tilt
            if (view == View.BACK && head.lookDown != null) pitch = PI_FLOAT / 2f - head.lookDown
            val wanted = heading(head.forward)
            val share = if (turnsAtOnce || head.tightFollow) 1f else headingShare(elapsed)
            val next = start.copy(
                lens = null,
                target = target,
                distance = least(most(distance(from.viewport.height) * scale, Camera.NEAREST), Camera.FARTHEST),
                pitch = pitch,
                heading = Camera.turnFromNorth(from.heading + Camera.turnFromNorth(wanted - from.heading) * share),
            )
            if (!isOnRails) return next.copy(roll = 0f)
            // A little ahead of the front along the way it runs.
            val lead = leadingHeadroom(
                speed = head.speed,
                headingDelta = Camera.turnFromNorth(wanted - next.heading),
                distance = next.distance,
                tilt = next.tilt,
                viewport = from.viewport,
            )
            if (lead > 0f) {
                val tangent = Point(head.forward.x, 0f, head.forward.z).normalized
                if (tangent != null) target = target + tangent * lead
            }
            val curvature = when {
                head.curvature != null -> head.curvature
                !turnsAtOnce && elapsed.isFinite() && elapsed > 0.0 && head.speed > CURVE_LEAN_MIN_SPEED -> {
                    val lagBefore = Camera.turnFromNorth(wanted - from.heading)
                    (lagBefore * HEADING_SHARE_A_FRAME * 60f) / head.speed
                }
                else -> 0f
            }
            val roll = smoothedCurveLean(
                current = from.roll,
                target = targetCurveLean(curvature, head.speed),
                elapsed = elapsed,
                snap = turnsAtOnce && head.curvature != null,
                reduceMotion = reduceMotion,
            )
            // Nearer through a wider lens the faster it runs, no nearer than
            // the map's nearest, the train as large.
            val feel = if (reduceMotion) 1f else speedFeel(head.speed, SPEED_FEEL_BEHIND)
            val widen = most(1f, least(feel, next.distance / Camera.NEAREST))
            return lookingAhead(
                next.copy(target = target, roll = roll, distance = next.distance / widen),
                widened(FOLLOW_LENS, widen),
            )
        }

        /** Whether this view is one the tunnel guard draws in: a train on the player's track, seen from outside. */
        val guardsTunnels: Boolean
            get() = subject is Subject.Train && when (view) {
                View.BACK, View.ABOVE_BACK, View.SIDE -> true
                View.STATION -> lookout == null
                View.CAB, View.WINDOW -> false
            }

        /**
         * [camera] (this view's, in the open) with its eye drawn [enclosure] of
         * the way into the bore's corridor and its look down the bore; itself
         * when the view is not guarded, with no enclosure, or drawn back over
         * the map ([OVERVIEW_LOW] to [OVERVIEW_HIGH]).
         */
        fun guarded(camera: Camera, head: Pose, enclosure: Float): Camera {
            if (!(guardsTunnels && enclosure.isFinite() && enclosure > 0f)) return camera
            val forward = Point(head.forward.x, 0f, head.forward.z).normalized ?: return camera
            val eye = camera.eye
            val cover = most(head.rail.y, head.ground ?: head.rail.y)
            val overview = smoothstep(OVERVIEW_LOW, OVERVIEW_HIGH, eye.y - cover)
            val share = least(enclosure, 1f) * (1f - overview)
            if (!(share > 0f)) return camera
            val inside = corridorPoint(eye, head)
            val aim = head.rail + forward * CORRIDOR_AIM_AHEAD + Point(0f, head.bodyHeight / 2f, 0f)
            return cameraLooking(
                eye = eye + (inside - eye) * share,
                target = camera.target + (aim - camera.target) * share,
                lens = camera.fieldOfViewTall,
                from = camera,
            ).copy(lens = camera.lens, roll = camera.roll)
        }

        companion object {
            fun train(id: TrainID, view: View = View.BACK): Follow = Follow(Subject.Train(id), view)

            fun bus(id: BusID, view: View = View.BACK): Follow = Follow(Subject.Bus(id), view)

            /** A real timetable's train; a view it does not have is taken as from beside it. */
            fun realTrain(id: RealTrainID, view: View = View.SIDE): Follow =
                Follow(Subject.RealTrain(id), if (view in REAL_TRAIN_VIEWS) view else View.SIDE)

            fun cabin(id: CabinID, view: View = View.ABOVE_BACK): Follow =
                Follow(Subject.Cabin(id), cabinView(view), scale = CABIN_SCALE)

            fun ferry(id: FerryBoatID, view: View = View.ABOVE_BACK): Follow =
                Follow(Subject.Ferry(id), ferryView(view), scale = FERRY_SCALE)

            /** An aircraft [length] metres long. */
            fun aircraft(id: FlightID, view: View = View.BACK, length: Float): Follow =
                Follow(Subject.Aircraft(id), aircraftView(view), scale = aircraftScale(length))
        }
    }

    // endregion

    // region The tunnel guard (decision 1233)

    const val CORRIDOR_HALF_WIDTH: Float = 0.6f
    const val CORRIDOR_ROOF_CLEARANCE: Float = 0.85f
    const val CORRIDOR_TOP: Float = 4.6f

    /** How far behind the front along the track the guarded eye stands, in metres. */
    const val CORRIDOR_TRAIL_LEAST: Float = 8f
    const val CORRIDOR_TRAIL_MOST: Float = 12f
    const val CORRIDOR_AIM_AHEAD: Float = 30f
    const val ENCLOSURE_APPROACH: Float = 40f
    const val ENCLOSURE_LEAD_SECONDS: Float = 1.5f
    const val ENCLOSURE_HOLD: Float = 6f
    const val ENCLOSURE_RELEASE: Float = 30f
    const val ENCLOSURE_RELEASE_SECONDS: Float = 1f
    const val ENCLOSURE_ACROSS: Float = 4.5f
    const val ENCLOSURE_SPREAD: Float = 0.2f
    const val ENCLOSURE_RISE: Float = 8f
    const val ENCLOSURE_SECONDS: Float = 0.45f

    /** How high the open camera's eye stands for the guard to begin leaving it be, and to leave it be, in metres. */
    const val OVERVIEW_LOW: Float = 160f
    const val OVERVIEW_HIGH: Float = 240f

    /** Whether the trees right by the eye are cleared in [view] (`null`: nothing followed). */
    fun clearsNearTrees(view: View?): Boolean = view != View.CAB && view != View.WINDOW

    /** How far into the bore the eye is drawn, 0 in the open to 1 in, [openings] where the tunnels open. */
    fun enclosure(head: Pose, openings: List<Point>): Float {
        if (head.inTunnel) return 1f
        if (openings.isEmpty()) return 0f
        val forward = Point(head.forward.x, 0f, head.forward.z).normalized ?: return 0f
        val speed = if (head.speed.isFinite()) most(head.speed, 0f) else 0f
        val approach = most(ENCLOSURE_APPROACH, speed * ENCLOSURE_LEAD_SECONDS)
        val held = CORRIDOR_TRAIL_MOST + ENCLOSURE_HOLD
        val release = most(ENCLOSURE_RELEASE, speed * ENCLOSURE_RELEASE_SECONDS)
        val reach = most(approach, held + release)
        var share = 0f
        for (opening in openings) {
            val dx = opening.x - head.rail.x
            val dz = opening.z - head.rail.z
            if (!(abs(dx) <= reach && abs(dz) <= reach && abs(opening.y - head.rail.y) <= ENCLOSURE_RISE)) continue
            val along = dx * forward.x + dz * forward.z
            val across = abs(dx * forward.z - dz * forward.x)
            if (!(across <= ENCLOSURE_ACROSS + abs(along) * ENCLOSURE_SPREAD)) continue
            val here = if (along >= 0f) 1f - smoothstep(0f, approach, along) else 1f - smoothstep(held, held + release, -along)
            share = most(share, here)
        }
        return share
    }

    /** The share a frame of [elapsed] seconds after [share] on its way to [toward]: a move, never a cut. */
    fun enclosure(share: Float?, toward: Float, elapsed: Double): Float {
        val wanted = least(most(if (toward.isFinite()) toward else 0f, 0f), 1f)
        if (share == null || !(share.isFinite() && elapsed.isFinite() && elapsed > 0.0)) return wanted
        val step = least(elapsed, 0.1).toFloat() / ENCLOSURE_SECONDS
        return share + least(most(wanted - share, -step), step)
    }

    /** The point of the bore's safe corridor nearest [eye], for the train whose front is at [head]. */
    fun corridorPoint(eye: Point, head: Pose): Point {
        val forward = Point(head.forward.x, 0f, head.forward.z).normalized ?: return eye
        val left = Point(forward.z, 0f, -forward.x)
        val off = eye - head.rail
        val back = least(most(-(off.x * forward.x + off.z * forward.z), CORRIDOR_TRAIL_LEAST), CORRIDOR_TRAIL_MOST)
        val across = least(most(off.x * left.x + off.z * left.z, -CORRIDOR_HALF_WIDTH), CORRIDOR_HALF_WIDTH)
        val floor = head.bodyHeight + CORRIDOR_ROOF_CLEARANCE
        val up = least(most(off.y, floor), most(floor, CORRIDOR_TOP))
        // The middle line `back` behind the front: straight, or round the
        // circle the front turns on.
        val curvature = head.curvature?.takeIf { it.isFinite() } ?: 0f
        val angle = curvature * back
        val along: Float
        val aside: Float
        if (abs(angle) > 1e-4f) {
            along = sinf(angle) / curvature
            aside = (1f - cosf(angle)) / curvature
        } else {
            along = back
            aside = curvature * back * back / 2f
        }
        return head.rail - forward * along - left * aside + left * across + Point(0f, up, 0f)
    }

    // endregion

    // region Flying (`Map3DFlight`)

    /** `MotionRule.cameraFlight`'s seconds; with Reduce Motion there is no rule, and the flight is there at once. */
    const val CAMERA_FLIGHT_SECONDS: Double = 1.2

    /** How far a flight is through its turn and through its tilt. */
    data class Stages(val turn: Float, val tilt: Float)

    /** The camera flying from where it was to where it is going; [seconds] 0 is there at once. */
    data class Flight(val start: Camera, val began: Double, val seconds: Double) {
        /** How far through it is at [now], 0 to 1. */
        fun progress(now: Double): Float {
            if (!(seconds > 0.0)) return 1f
            return least(most((now - began) / seconds, 0.0), 1.0).toFloat()
        }

        fun isOver(now: Double): Boolean = progress(now) >= 1f

        /** The camera at [now] on the way to [goal]; [goal] itself once over. */
        fun camera(goal: Camera, now: Double): Camera {
            val t = progress(now)
            if (!(t < 1f)) return if (goal.pitch == null) goal.copy(roll = 0f, skyReach = 0f) else goal
            val e = t * t * (3f - 2f * t)
            // A long flight turns first and tilts after.
            val stage = stages(t, staged(start, goal))
            val goalRoll = if (goal.pitch == null) 0f else goal.roll
            val goalReach = if (goal.pitch == null) 0f else goal.skyReach
            // The distance by its logarithm, rising by `dip` over the middle.
            val from = log2f(start.distance)
            val to = log2f(goal.distance)
            val rise = sinf(PI_FLOAT * t)
            val level = from + (to - from) * e + dip(start, goal) * rise * rise
            return goal.copy(
                target = start.target + (goal.target - start.target) * e,
                heading = Camera.turnFromNorth(start.heading + Camera.turnFromNorth(goal.heading - start.heading) * stage.turn),
                pitch = start.tilt + (goal.tilt - start.tilt) * stage.tilt,
                roll = start.roll + (goalRoll - start.roll) * e,
                skyReach = start.skyReach + (goalReach - start.skyReach) * e,
                lens = if (start.lens != null || goal.lens != null) {
                    start.fieldOfViewTall + (goal.fieldOfViewTall - start.fieldOfViewTall) * e
                } else {
                    goal.lens
                },
                distance = least(most(powf(2f, level), Camera.NEAREST), Camera.FARTHEST),
            )
        }
    }

    /** The share of a long flight's time in which it turns. */
    const val TURN_SHARE: Float = 0.4f

    /** How far a flight rises, in doublings of the distance, to begin being flown in two stages, and to be wholly. */
    const val STAGED_DIP_LOW: Float = 1f
    const val STAGED_DIP_HIGH: Float = 3f

    /** How much of the flight from [a] to [b] is flown in two stages, 0 to 1. */
    fun staged(a: Camera, b: Camera): Float {
        val x = least(most((dip(a, b) - STAGED_DIP_LOW) / (STAGED_DIP_HIGH - STAGED_DIP_LOW), 0f), 1f)
        return x * x * (3f - 2f * x)
    }

    /** How far through its turn and its tilt a flight is at [at] of its time, [staged] of it in two stages. */
    fun stages(at: Float, staged: Float): Stages {
        fun ease(value: Float): Float {
            val x = least(most(value, 0f), 1f)
            return x * x * (3f - 2f * x)
        }
        val t = least(most(if (at.isFinite()) at else 1f, 0f), 1f)
        val share = least(most(if (staged.isFinite()) staged else 0f, 0f), 1f)
        val whole = ease(t)
        val turn = ease(t / TURN_SHARE)
        val tilt = ease((t - TURN_SHARE) / (1f - TURN_SHARE))
        return Stages(whole + (turn - whole) * share, whole + (tilt - whole) * share)
    }

    /** How much farther out, in doublings of the distance, the middle of a flight from [a] to [b] stands. */
    fun dip(a: Camera, b: Camera): Float {
        val way = most(100f, Point(b.target.x - a.target.x, 0f, b.target.z - a.target.z).length) * 1.4f
        val aspect = most(b.viewport.width, 1f) / most(b.viewport.height, 1f)
        val seesWay = way / (2f * tanf(Camera.FIELD_OF_VIEW / 2f) * aspect)
        return most(0f, log2f(seesWay) - (log2f(a.distance) + log2f(b.distance)) / 2f)
    }

    // endregion

    // region The stop the station view watches from

    data class LookoutStop(val station: StationID, val left: Boolean)

    /** Where a platform's middle is in the scene, the way it runs (level, one metre long), and its metres. */
    data class PlatformMiddle(val point: Point, val along: Point, val length: Float)

    /** What of the built scene the station view reads: where it lies, and its tunnels (`Map3DTrackCover.isInTunnel`). */
    interface TrackScene {
        val space: Space

        fun isInTunnel(point: Point): Boolean
    }

    /** How far a train has run of its run now, or `null` when it is on none or its curve cannot be read. */
    private fun done(world: GameWorldEngine.GameWorld, train: Train): Long? {
        val run = train.times?.run ?: return null
        val curve = RunSpacingEngine.curve(run, train.performance) ?: return null
        val elapsed = maxOf(0L, Math.subtractExact(world.clock.now.seconds, run.start.seconds))
        return if (elapsed >= run.seconds) run.length else curve.distance(Math.multiplyExact(elapsed, 1_000L))
    }

    /**
     * The stop the station view watches train [id] from (`map3DLookoutStop(of:)`):
     * the one it stands at or runs to; just after leaving one, that one.
     */
    fun lookoutStop(world: GameWorldEngine.GameWorld, id: TrainID): LookoutStop? {
        val train = GameWorldEngine.train(world, id) ?: return null
        val execution = train.execution ?: return null
        if (execution.stop !in train.timetable.indices) return null
        val here = train.timetable[execution.stop].station
        if (execution is ServiceDwellExecution.WaitingAtStop) return LookoutStop(here, false)
        // The stop before: the last of the cycle before, for the first.
        val previous = when {
            execution.stop > 0 -> execution.stop - 1
            execution.cycle > 0L -> train.timetable.size - 1
            else -> null
        }
        val run = train.times?.run
        val done = done(world, train)
        if (previous != null && run != null && done != null) {
            // No farther than half the run, so a stop close ahead is watched
            // before the train stands there.
            val linger = minOf(
                Math.multiplyExact(stationLingerMetres(train.length), WorldCoordinate.UNITS_PER_METRE),
                run.length / 2L,
            )
            if (done < linger) return LookoutStop(train.timetable[previous].station, true)
        }
        return LookoutStop(here, false)
    }

    /** The stop train [id] runs to, or, standing at one, the next of another station (`map3DStopAhead(of:)`). */
    fun stopAhead(world: GameWorldEngine.GameWorld, id: TrainID): StationID? {
        val train = GameWorldEngine.train(world, id) ?: return null
        val execution = train.execution ?: return null
        if (execution.stop !in train.timetable.indices) return null
        val here = train.timetable[execution.stop].station
        if (execution is ServiceDwellExecution.TravellingToStop) return here
        val count = train.timetable.size
        return (1 until count).map { train.timetable[(execution.stop + it) % count].station }.firstOrNull { it != here }
    }

    /** How many metres off the stop the station view watches from is: 0 at a stop (`map3DMetresToLookoutStop(of:)`). */
    fun metresToLookoutStop(world: GameWorldEngine.GameWorld, id: TrainID): Double? {
        if (GameWorldEngine.train(world, id)?.execution is ServiceDwellExecution.WaitingAtStop) return 0.0
        return metresToStopAhead(world, id)
    }

    /** How many metres train [id] has to go to [stopAhead] (`map3DMetresToStopAhead(of:)`). */
    fun metresToStopAhead(world: GameWorldEngine.GameWorld, id: TrainID): Double? {
        val ahead = stopAhead(world, id) ?: return null
        val train = GameWorldEngine.train(world, id) ?: return null
        val execution = train.execution ?: return null
        val run = train.times?.run
        if (execution is ServiceDwellExecution.TravellingToStop) {
            val done = done(world, train)
            if (run == null || done == null) return null
            return maxOf(Math.subtractExact(run.length, done), 0L).toDouble() / METRE
        }
        val from = GameWorldEngine.station(world, train.timetable[execution.stop].station) ?: return null
        val to = GameWorldEngine.station(world, ahead) ?: return null
        val dx = Math.subtractExact(to.point.x, from.point.x).toDouble()
        val dy = Math.subtractExact(to.point.y, from.point.y).toDouble()
        return StrictMath.sqrt(dx * dx + dy * dy) / METRE
    }

    /** The platform of [station] train [train] stops at (`Map3DNextDeparture.platform(of:at:in:)`). */
    fun platform(world: GameWorldEngine.GameWorld, train: TrainID, station: StationID): TrackPlatform? {
        val platforms = GameWorldEngine.trackPlatforms(world, station)
        if (platforms.isEmpty()) return null
        return routedPlatform(world, train, station) ?: platforms.first()
    }

    /** The one it stands along now, else the first on the track it is routed over; `null` when not routed that far. */
    fun routedPlatform(world: GameWorldEngine.GameWorld, train: TrainID, station: StationID): TrackPlatform? {
        val moving = GameWorldEngine.train(world, train) ?: return null
        val position = moving.position ?: return null
        alongWholeTrain(world, moving, position).firstOrNull { it.station == station.rawValue }?.let { return it }
        for (edge in listOf(position.traversal.edge) + moving.movement.remainingEdges) {
            world.network.platformsOn(edge).firstOrNull { it.station == station.rawValue }?.let { return it }
        }
        return null
    }

    /** `GameWorld.trackPlatformsAlongWholeTrain(_:)`. */
    private fun alongWholeTrain(world: GameWorldEngine.GameWorld, train: Train, position: TrainCorePosition): List<TrackPlatform> {
        if (train.trailEdges.isNotEmpty()) return emptyList()
        val edge = world.network.edge(position.traversal.edge) ?: return emptyList()
        val tail: Long
        val head: Long
        if (position.traversal.direction == TrackEdgeDirection.FORWARD) {
            tail = Math.subtractExact(position.offset, train.length)
            head = position.offset
        } else {
            tail = Math.subtractExact(edge.length, position.offset)
            head = Math.addExact(tail, train.length)
        }
        return world.network.platformsOn(edge.id).filter { it.start <= minOf(tail, head) && maxOf(tail, head) <= it.end }
    }

    /** `Map3DNextDeparture.middle(of:in:scene:)`. */
    fun middle(world: GameWorldEngine.GameWorld, platform: TrackPlatform, space: Space): PlatformMiddle? {
        val geometry = world.network.geometry(of = platform.edge) ?: return null
        if (!(platform.start >= 0L && platform.end <= geometry.length && platform.start < platform.end)) return null
        val middle = geometry.location((platform.start + platform.end) / 2L)
        val along = Point(middle.direction.dx.toFloat(), 0f, middle.direction.dy.toFloat()).normalized ?: Point(0f, 0f, -1f)
        return PlatformMiddle(space.point(middle.position), along, platform.length.toFloat() / METRE.toFloat())
    }

    /** Where the station view of [train] stands in [scene] (`Map3DFollow.lookout(of:in:scene:)`). */
    fun lookout(world: GameWorldEngine.GameWorld, train: TrainID, scene: TrackScene): Lookout? {
        val stop = lookoutStop(world, train) ?: return null
        return lookout(world, train, stop.station, stop.left, scene)
    }

    /**
     * The same at [station]: on the platform it stops at, at its middle,
     * towards its island partner across the next track within 15 m, else on the
     * left. `null` with no platform, or one in a tunnel.
     */
    fun lookout(
        world: GameWorldEngine.GameWorld,
        train: TrainID,
        station: StationID,
        left: Boolean = false,
        scene: TrackScene,
    ): Lookout? {
        val platform = platform(world, train, station) ?: return null
        val middle = middle(world, platform, scene.space) ?: return null
        if (scene.isInTunnel(middle.point)) return null
        val right = Point(-middle.along.z, 0f, middle.along.x)
        val partner = GameWorldEngine.trackPlatforms(world, station)
            .filter { it.edge != platform.edge }
            .mapNotNull { other -> middle(world, other, scene.space)?.let { (it.point - middle.point).dot(right) } }
            .filter { abs(it) < 15f }
            .minByOrNull { abs(it) }
        val side = if ((partner ?: -1f) >= 0f) 1f else -1f
        val eye = middle.point + right * (side * STATION_EYE_ACROSS) + Point(0f, STATION_EYE_HEIGHT, 0f)
        return Lookout(station, eye, left)
    }

    // endregion
}
