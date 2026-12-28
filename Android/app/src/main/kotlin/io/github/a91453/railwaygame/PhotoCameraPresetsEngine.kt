package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.PI_FLOAT
import io.github.a91453.railwaygame.Map3DFollowEngine.atanf
import io.github.a91453.railwaygame.Map3DFollowEngine.expf
import io.github.a91453.railwaygame.Map3DFollowEngine.least
import io.github.a91453.railwaygame.Map3DFollowEngine.most
import io.github.a91453.railwaygame.Map3DFollowEngine.powf
import io.github.a91453.railwaygame.Map3DFollowEngine.rounded
import io.github.a91453.railwaygame.Map3DFollowEngine.tanf

/*
 * Decision 2320: the photo mode's seven lenses and its ±2 EV exposure compensation, rule by
 * rule the same as iOS's decision 2315 (`Sources/GamePresentation/PhotoCameraPresets.swift`
 * and `PhotoExposureBias.swift`). Plain values: no Android, no renderer, no world.
 *
 * Left out, because Android has nothing yet that would read it: what each light draws at a
 * place's own sunrise and sunset, and the photo mode's memory of the camera it was opened with
 * (`PhotoComposition`). No screen reads this file yet. Change iOS first: the tests lock its source.
 */

/** A lens by its 35 mm equivalent focal length, the widest first. */
internal enum class PhotoLensPreset(val focalLength: Int) {
    /** Wider than the eye takes in, the sky and all. */
    ULTRA_WIDE(14),
    WIDE(24),
    STREET(35),

    /** About what the eye sees. */
    STANDARD(50),
    TELEPHOTO(85),
    MEDIUM_TELEPHOTO(135),
    SUPER_TELEPHOTO(200),
    ;

    /** The view's height as an angle, radians: a full frame is 24 mm tall. */
    val verticalFieldOfView: Float get() = 2f * atanf(12f / focalLength.toFloat())

    /** The view's width as an angle, radians, on a screen [aspect] wide for 1 tall. */
    fun horizontalFieldOfView(aspect: Float): Float = 2f * atanf(tanf(verticalFieldOfView / 2f) * most(aspect, 0.01f))

    /** The view's width as an angle on [camera]'s screen. */
    fun horizontalFieldOfView(camera: Camera): Float =
        horizontalFieldOfView(most(camera.viewport.width, 1f) / most(camera.viewport.height, 1f))

    /**
     * How much farther the eye stands than with the map's own lens for what it looks at to fill
     * the same share of the picture: under 1 for the wide lenses, over 1 for the long ones.
     */
    val framingDistanceScale: Float get() = framingDistanceScale(Camera.FIELD_OF_VIEW, verticalFieldOfView)

    /**
     * How far over the ground under it the eye stands, metres, so the nearest ground in the
     * picture is as far off as with the map's own lens [SKYLINE_CLEARANCE] up.
     */
    val eyeClearance: Float
        get() {
            val nearestGround = SKYLINE_CLEARANCE / tanf(LOWEST_LOOK + Camera.FIELD_OF_VIEW / 2f)
            return nearestGround * tanf(LOWEST_LOOK + verticalFieldOfView / 2f)
        }

    /**
     * The clearance [framing] keeps: [eyeClearance], but for the 14 mm lens the 24 mm lens's. Its
     * own, 70 m, is higher than the nearest eye ever stands ([Camera.NEAREST]), so every close
     * view would be turned to look straight down.
     */
    val framingClearance: Float get() = if (this == ULTRA_WIDE) WIDE.eyeClearance else eyeClearance

    /**
     * [camera] with this lens: farther or nearer so what it looks at stays the same size (within
     * [Camera.NEAREST] and [Camera.FARTHEST]), at the tilt it has now, then tilted toward straight
     * down, two degrees at a time, until the eye is [framingClearance] over [ground] (the height at
     * a scene x and z). Where it looks and the way it faces do not change.
     */
    fun framing(camera: Camera, ground: (x: Float, z: Float) -> Float): Camera {
        // The tilt is kept as it is, not left to follow the new distance.
        var tilt = camera.tilt
        val scale = framingDistanceScale(camera.fieldOfViewTall, verticalFieldOfView)
        var goal = camera.copy(
            distance = least(most(camera.distance * scale, Camera.NEAREST), Camera.FARTHEST),
            pitch = tilt,
            lens = verticalFieldOfView,
        )
        while (tilt > 0f) {
            val eye = goal.eye
            if (eye.y >= ground(eye.x, eye.z) + framingClearance) break
            tilt = most(tilt - TILT_STEP, 0f)
            goal = goal.copy(pitch = tilt)
        }
        return goal
    }

    /** The preset's name: its focal length and what it is for. */
    fun title(language: DisplayLanguage): String = "$focalLength mm · ${purpose(language)}"

    /** What the focal length is for, in a word or two. */
    fun purpose(language: DisplayLanguage): String = when (this) {
        ULTRA_WIDE -> language.pick("Ultra-Wide", "超廣角", "超広角")
        WIDE -> language.pick("Wide Landscape", "廣角風景", "広角風景")
        STREET -> language.pick("Street", "街景紀實", "街角スナップ")
        STANDARD -> language.pick("Standard", "標準", "標準")
        TELEPHOTO -> language.pick("Telephoto Close-up", "長焦特寫", "望遠クローズアップ")
        MEDIUM_TELEPHOTO -> language.pick("Medium Telephoto", "中望遠", "中望遠")
        SUPER_TELEPHOTO -> language.pick("Super Telephoto", "超望遠", "超望遠")
    }

    /** What choosing it does, for TalkBack. */
    fun hint(language: DisplayLanguage): String = when (this) {
        ULTRA_WIDE -> language.pick(
            "Fits a wide sweep of land and sky into one picture.",
            "把大片地景和天空一次收進畫面。",
            "広い景色と空を1枚に収めます。",
        )
        WIDE -> language.pick(
            "Takes in the whole scene: the line, the town and the sky.",
            "把路線、街景和天空都收進畫面。",
            "路線、街並み、空まで景色全体を収めます。",
        )
        STREET -> language.pick(
            "Shows the train with the street around it, as a passer-by sees it.",
            "拍下列車和周圍的街景，像路人看到的樣子。",
            "通行人の目線で、列車と周りの街並みを写します。",
        )
        STANDARD -> language.pick(
            "Sees about as much as your eyes do.",
            "看到的範圍和眼睛差不多。",
            "人の目とほぼ同じ範囲が写ります。",
        )
        TELEPHOTO -> language.pick(
            "Brings a far train close and stacks the scenery behind it.",
            "把遠方的列車拉近，背景層層疊在後面。",
            "遠くの列車を引き寄せ、背景を重ねるように写します。",
        )
        MEDIUM_TELEPHOTO -> language.pick(
            "Picks one train or building out from the town around it.",
            "從街景中單獨突顯一列車或一棟建築。",
            "街並みの中から、列車や建物を1つ際立たせます。",
        )
        SUPER_TELEPHOTO -> language.pick(
            "Brings the far distance close, with the scenery pressed together.",
            "把很遠的景物拉到眼前，前後景緊緊相疊。",
            "はるか遠くを引き寄せ、前後の景色を密に重ねて写します。",
        )
    }

    companion object {
        /** The skyline spot's lowest tilt from straight down (`PhotoSpots.skylineTilts`). */
        private const val SKYLINE_TILT: Float = 80f * PI_FLOAT / 180f

        /** How far over the ground the skyline spot's eye stands, metres (`PhotoSpots.skylineClearance`). */
        const val SKYLINE_CLEARANCE: Float = 30f

        /** The lowest the frame's middle looks under the horizon, radians. */
        const val LOWEST_LOOK: Float = PI_FLOAT / 2f - SKYLINE_TILT
        private const val TILT_STEP: Float = 2f * PI_FLOAT / 180f

        /** The scale from a view [from] radians tall to one [to] tall. */
        fun framingDistanceScale(from: Float, to: Float): Float = tanf(from / 2f) / tanf(to / 2f)
    }
}

/** The photo mode's five lights, by iOS's names (decision 1414). */
internal enum class PhotoLightingOverride(val rawValue: String) {
    /** The game's own light. */
    FOLLOW_WORLD("followWorld"),
    DAWN("dawn"),
    NOON("noon"),
    DUSK("dusk"),
    NIGHT("night"),
}

/**
 * The photo mode's exposure compensation, −2 to +2 EV in thirds of a stop, as a camera's own
 * dial. [of] makes one, always on the dial.
 */
@JvmInline
internal value class PhotoExposureBias private constructor(
    /** Thirds of a stop from 0 EV. */
    val steps: Int,
) {
    val ev: Float get() = steps.toFloat() / 3f

    /** How many times the light: twice for each stop. */
    val gain: Float get() = powf(2f, ev)

    /** [change] thirds of a stop brighter (or, under 0, darker), held at the dial's ends. */
    fun adjusted(change: Int): PhotoExposureBias {
        // Held first, so no change overflows.
        val most = MAXIMUM_STEPS - MINIMUM_STEPS
        return of(steps + change.coerceIn(-most, most))
    }

    /** The dial's figure, the same in every language: "+0.7 EV", "0 EV", "-1.3 EV". */
    val text: String
        get() {
            if (steps == 0) return "0 EV"
            val tenths = (kotlin.math.abs(steps) * 10 + 1) / 3
            return "${if (steps < 0) "-" else "+"}${tenths / 10}.${tenths % 10} EV"
        }

    /** A colour, 0 to 255 a channel. */
    data class Rgb(val red: Int, val green: Int, val blue: Int)

    /** As much of the 3D map's light (`Map3DLighting`) as the dial reads and changes. */
    data class Light(
        val zenith: Rgb,
        val sky: Rgb,
        val sun: Rgb,
        val ground: Rgb,
        val ambient: Float,
        val sunStrength: Float,
    )

    /**
     * How many times brighter [light] is drawn: [gain], bent over from [SHOULDER] toward [CEILING]
     * as film does, so each third of a stop still adds a little.
     */
    fun appliedGain(light: Light): Float {
        val roof = light.sunStrength * 0.16f + light.ambient * 0.5f
        val wanted = roof * gain
        if (!(gain > 1f && roof > 0f && wanted > SHOULDER)) return gain
        val bend = most(SHOULDER, roof)
        val room = CEILING - bend
        if (!(room > 0f)) return 1f
        return (bend + room * (1f - expf((bend - wanted) / room))) / roof
    }

    /**
     * [light] as this exposure draws it: the sun, the light from the sky and the ground, and the
     * sky's own colours. A sky colour stops where its brightest channel is full, all three
     * together, so its hue stays. [ZERO] gives [light] itself.
     */
    fun exposed(light: Light): Light {
        if (this == ZERO) return light
        val gain = appliedGain(light)
        val sky = scaled(light.sky, gain)
        // The sky's colour also tints its light: the ambient light makes up for the change, and
        // the ground's colour for that, so both lights change by the gain alone.
        val share = tint(channels(light.sky)) / tint(sky)
        val ground = channels(light.ground).map { least(most((it + 255f) / share - 255f, 0f), 255f) }
        return Light(
            zenith = rgb(scaled(light.zenith, gain)),
            sky = rgb(sky),
            sun = light.sun,
            ground = rgb(ground),
            ambient = light.ambient * gain * share,
            sunStrength = light.sunStrength * gain,
        )
    }

    companion object {
        /** The dial's ends, in thirds of a stop. */
        const val MINIMUM_STEPS = -6
        const val MAXIMUM_STEPS = 6

        /** The light on a white roof up to which the dial is exact. */
        const val SHOULDER: Float = 1.3f

        /** What that light comes near and never passes. */
        const val CEILING: Float = 2.6f

        /** [steps] thirds of a stop, held at the dial's ends. */
        fun of(steps: Int): PhotoExposureBias = PhotoExposureBias(steps.coerceIn(MINIMUM_STEPS, MAXIMUM_STEPS))

        /** The light as it is. */
        val ZERO: PhotoExposureBias = of(0)

        /** Every stop of the dial, the darkest first. */
        val all: List<PhotoExposureBias> = (MINIMUM_STEPS..MAXIMUM_STEPS).map(::of)

        private fun channels(colour: Rgb): List<Float> =
            listOf(colour.red, colour.green, colour.blue).map { it.toFloat() / 255f * 255f }

        private fun scaled(colour: Rgb, gain: Float): List<Float> {
            val own = channels(colour)
            val by = least(gain, 255f / most(own.max(), 1f))
            return own.map { it * by }
        }

        /** The brightness of white tinted three tenths of the way toward [colour]. */
        private fun tint(colour: List<Float>): Float = 1f + ((colour[0] + colour[1] + colour[2]) / (3f * 255f) - 1f) * 0.3f

        private fun rgb(colour: List<Float>): Rgb {
            val (red, green, blue) = colour.map { rounded(it).toInt() }
            return Rgb(red, green, blue)
        }
    }
}
