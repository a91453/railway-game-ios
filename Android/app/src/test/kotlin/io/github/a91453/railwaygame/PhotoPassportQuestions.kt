package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.Viewport
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import kotlin.math.abs
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight

/**
 * Decision 2320: random questions for the photo mode's and the passport's rules, and what iOS's own
 * code answered. The Swift files of decisions 2315 and 2318 were compiled as they are and asked the
 * same questions, drawn by the same generator from the same seed; a row here is the answer to the
 * question of that number. A number with a point is written as the hexadecimal bits of its `Float`.
 *
 * After a rule changes on iOS, ask it again and replace the rows.
 */
internal object PhotoPassportQuestions {
    fun fnv1a64(text: String): String {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        return hash.toString(16)
    }

    /** The FNV-1a of Swift code without its comments and white space. */
    fun lock(code: String): String = fnv1a64(code.replace(Regex("//.*"), "").replace(Regex("\\s+"), ""))

    private class Random {
        private var state = 2_320uL

        fun next(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }

        fun span(low: Int, high: Int): Float = (low + next(high - low + 1)).toFloat()

        fun <T> pick(list: List<T>): T = list[next(list.size)]
    }

    private fun hex(value: Float) = value.toRawBits().toUInt().toString(16)

    private fun text(point: Point) = "${hex(point.x)},${hex(point.y)},${hex(point.z)}"

    private fun text(obstruction: Sight.Obstruction?): String {
        if (obstruction == null) return "clear"
        val step = obstruction.sidestep ?: return "${obstruction.occluder} none"
        return "${obstruction.occluder} ${step.side.name.lowercase()} ${hex(step.degrees)} ${text(step.eye)}"
    }

    private fun box(r: Random, name: String): Sight.Occluder {
        val x = r.span(-60, 60) * 5f
        val z = r.span(-60, 60) * 5f
        val wide = r.span(1, 20) * 5f
        val deep = r.span(1, 20) * 5f
        val tall = r.span(1, 40) * 5f
        return Sight.Occluder.of(name, Point(x, 0f, z), Point(x + wide, tall, z + deep))
    }

    private fun sight(r: Random): String {
        val foot = Point(r.span(-4, 4) * 5f, r.span(-2, 2), r.span(-4, 4) * 5f)
        val mark = Sight.Landmark.of("mark", foot, r.span(-1, 300), r.span(-1, 200))
        val eye = Point(r.span(-60, 60) * 5f, r.span(-20, 120), r.span(-60, 60) * 5f)
        val place = r.pick(Sight.Place.entries)
        val aspect = r.span(0, 12) / 4f
        val boxes = List(r.next(5)) { box(r, r.pick(listOf("a", "b", "c", "mark"))) }
        val plan = Sight.plan(mark, Sight.Viewpoint(eye, place), aspect, boxes)
        val lens = r.pick(PhotoLensPreset.entries)
        return "${hex(plan.distance)} ${hex(plan.bearing)} ${hex(plan.idealFocalLength)} ${plan.lens.focalLength} ${hex(plan.share)} " +
            "${plan.mode.rawValue} ${hex(Sight.distanceFor(lens, mark, aspect))} ${text(plan.obstruction)}"
    }

    private fun verdict(r: Random): String {
        val id = r.pick(listOf("fukuoka-tower", "kansai-abeno-harukas", "jp-station-kyoto", "nowhere"))
        val mark = Sight.Landmark.of(id, Point.ZERO, r.span(1, 300), r.span(1, 200))
        val scale = if (r.next(4) == 0) 50f else 3f
        val eye = Point(r.span(-60, 60) * scale, r.span(-20, 120), r.span(-60, 60) * scale)
        val place = when {
            r.next(8) == 0 -> Sight.Place.UNDERGROUND_TRACK
            r.next(2) == 0 -> Sight.Place.TRACK
            else -> Sight.Place.FREE
        }
        val heading = if (r.next(3) == 0) r.span(-720, 720) else Sight.bearing(eye, mark) + r.span(-20, 20)
        val lens = r.pick(PhotoLensPreset.entries)
        val aspect = r.span(1, 12) / 4f
        val boxes = if (r.next(3) == 0) listOf(box(r, "a")) else emptyList()
        return when (val verdict = RailPassportEngine.verdict(PostcardShot(mark, Sight.Viewpoint(eye, place), heading, lens, aspect, boxes))) {
            PostcardVerdict.Accepted -> "accepted"
            PostcardVerdict.NoPostcard -> "noPostcard"
            PostcardVerdict.Underground -> "underground"
            PostcardVerdict.TooFar -> "tooFar"
            PostcardVerdict.NotInPicture -> "notInPicture"
            PostcardVerdict.TooSmall -> "tooSmall"
            PostcardVerdict.CutOff -> "cutOff"
            is PostcardVerdict.Hidden -> "hidden ${text(verdict.obstruction)}"
        }
    }

    private fun lens(r: Random): String {
        val lens = r.pick(PhotoLensPreset.entries)
        var camera = Camera.of(
            Point(r.span(-50, 50), r.span(0, 20), r.span(-50, 50)), r.span(6, 1300) * 10f, r.span(-31, 31) / 10f,
            Viewport(r.span(1, 1200), r.span(1, 1200)),
        )
        if (r.next(2) == 0) camera = camera.copy(pitch = r.span(0, 14) / 10f)
        if (r.next(2) == 0) camera = camera.copy(lens = r.pick(PhotoLensPreset.entries).verticalFieldOfView)
        if (r.next(3) == 0) camera = camera.copy(lean = r.span(0, 14) / 10f)
        val height = r.span(0, 400)
        val slope = r.span(-4, 4) / 8f
        val out = lens.framing(camera) { x, z -> height + slope * (x - z) }
        return "${hex(lens.verticalFieldOfView)} ${hex(lens.horizontalFieldOfView(camera))} ${hex(lens.framingDistanceScale)} " +
            "${hex(lens.eyeClearance)} ${hex(lens.framingClearance)} ${hex(out.distance)} ${hex(out.pitch ?: -1f)} ${hex(out.lens ?: -1f)}"
    }

    private fun exposure(r: Random): String {
        fun rgb() = PhotoExposureBias.Rgb(r.next(256), r.next(256), r.next(256))
        fun text(colour: PhotoExposureBias.Rgb) = "${colour.red},${colour.green},${colour.blue}"
        val bias = PhotoExposureBias.of(r.next(17) - 8)
        val light = PhotoExposureBias.Light(rgb(), rgb(), rgb(), rgb(), r.span(0, 20) / 10f, r.span(0, 40) / 10f)
        val out = bias.exposed(light)
        return "${bias.steps} ${bias.text.replace(" ", "_")} ${hex(bias.gain)} ${hex(bias.appliedGain(light))} " +
            "${text(out.zenith)} ${text(out.sky)} ${text(out.sun)} ${text(out.ground)} ${hex(out.ambient)} ${hex(out.sunStrength)}"
    }

    /** The first [count] answers of this side to the questions of [kind]. */
    fun answers(kind: String, count: Int): List<String> {
        val random = Random()
        return List(count) {
            when (kind) {
                "sight" -> sight(random)
                "verdict" -> verdict(random)
                "lens" -> lens(random)
                else -> exposure(random)
            }
        }
    }

    /**
     * Words, lenses and colours the same; a number with a point (eight hexadecimal digits, or 0) as
     * near as the last places the two platforms' sines and logarithms may differ in.
     */
    fun assertSame(name: String, expected: String, actual: String) {
        val theirs = expected.split(' ', ',')
        val ours = actual.split(' ', ',')
        assertEquals(name, theirs.size, ours.size)
        for ((a, b) in theirs.zip(ours)) {
            if (a == b) continue
            assertTrue("$name: $expected is not $actual", isNumber(a) && isNumber(b))
            val x = number(a)
            val y = number(b)
            assertTrue("$name: $x is not $y in $expected", abs(x - y) <= maxOf(1e-4f, abs(x) * 2e-6f))
        }
    }

    private fun isNumber(text: String) = text == "0" || Regex("[0-9a-f]{8}").matches(text)

    private fun number(text: String) = Float.fromBits(text.toUInt(16).toInt())

    fun assertAnswers(kind: String, rows: Map<Int, String>) {
        val answers = answers(kind, rows.keys.max() + 1)
        for ((index, expected) in rows) assertSame("$kind $index", expected, answers[index])
    }

    val sights: Map<Int, String> = mapOf(
        0 to "4322c9c8 439c4156 41b9acdf 24 3f1ed507 trainWindow 43285555 clear",
        1 to "43b2802e 43a17c1c 41b46131 24 3f237ec3 freeCamera 4545eaaa clear",
        2 to "437ecdc9 43240dfa 448f53c1 200 3dd655b6 freeCamera 40f8e38e clear",
        3 to "43820627 42b63413 41e83a9f 35 3f393250 trainWindow 439cc555 clear",
        4 to "43bc9489 421a2a2c 4282dec1 85 3f4786ab trainWindow 439018e3 clear",
        5 to "437b18fc 438d5387 3e44f22d 14 422eb31d trainWindow 482c1e80 clear",
        6 to "4321032e 4358287e 41bd4591 24 3f1bd067 freeCamera 436e31c6 clear",
        7 to "43ad82f3 4369ca61 41b91437 24 3f1f5809 trainWindow 443b8000 clear",
        8 to "4298f878 429d6151 4139c6bd 14 3f393410 freeCamera 43a4aeba clear",
        9 to "438d9918 439eee63 41f72726 35 3f2e0384 freeCamera 435bffff clear",
        15 to "4356b588 43183dd1 412cf7ed 14 3f46eacd freeCamera 45279400 a left 409f7804 c2b03c07,c1a00000,c354f7ef",
        22 to "436e2b8c 435b0917 424c2555 50 3f167b0d freeCamera 43695554 c right 41bc145f 4257009e,40400000,c3797ac3",
        66 to "43d0b760 423bc415 41b41b13 24 3f23be69 freeCamera 4381caaa c right 41bf6592 c314379c,42ae0000,43c299af",
        111 to "434f2ef9 42a35944 3ec15b77 14 41b1f12e trainWindow 46d64d1c c left 4106a9fa c3632ee8,41d80000,416abe6e",
        116 to "43c157a2 430bb85b 421df6fc 35 3f0821b0 trainWindow 43f4caaa b left 401e5acd c363080d,428c0000,c38ec246",
        124 to "4398d3d8 4337c070 4215337c 35 3f1020ac freeCamera 448a4800 b right 40b80e2a 408aa63c,42200000,c38ebc03",
        163 to "438a1128 4363ef88 420e0305 35 3f176c8e freeCamera 433aaaaa a right 409df10a 434b52ae,42cc0000,c34ef39f",
        166 to "436b0d9e 41ea54b7 4151e871 14 3f23e96e freeCamera 43d6ffff c right 411ad34a c2c5cfe8,42a60000,434e69cc",
        182 to "432f0000 42137ac7 4341d89e 200 3f1e79e8 trainWindow 42f3bfff b none",
        206 to "43948373 43990c94 423060ff 50 3f2e2ba7 freeCamera 4321aaaa c left 4071b572 4363f3af,42780000,432a6da6",
        231 to "439811ae 41db42b8 3f9bb7ff 14 40dcf3c6 freeCamera 46434fff c left 41829354 c3573ca7,42aa0000,4356c60c",
        232 to "43c017ff 430d5717 4143d568 14 3f2fb128 freeCamera 45c42e38 b right 4069dfec c378a204,423c0000,c38b8bf2",
        247 to "435c3a27 4385b2df 41e083c8 24 3f035af4 freeCamera 4426c0e3 a right 417e6dc6 4364d75f,42040000,c28bca3e",
        285 to "434a4c9e 4366035b 416c9906 14 3f116be8 trainWindow 442b01c7 a left 4189b1a8 434e86b8,42c40000,c2c4a05d",
        307 to "43491f32 4356e015 3e4466c8 14 422f2f1b freeCamera 480a3ea0 a right 41712ec6 42b043b8,41500000,c3423ae2",
        320 to "439043f0 42ebcb69 41c83bc1 24 3f1348bc freeCamera 44c287ff b left 408e4574 c373c481,41880000,c3065c74",
        402 to "4394c409 41c6bd38 42ba47d6 85 3f0c2cf5 freeCamera 42df9c71 a left 406e4018 c322443c,40a00000,4387a83f",
        495 to "4359d489 4353ddb1 41f149f2 35 3f323e28 freeCamera 437cc71c c none",
        1459 to "43610000 42137ac7 42445d18 50 3f1c71c7 trainWindow 43206aaa a none",
        2813 to "43ac35bc 43664d09 4237b0c9 50 3f273cdf trainWindow 43bb8000 b none",
    )

    val verdicts: Map<Int, String> = mapOf(
        0 to "notInPicture",
        1 to "notInPicture",
        2 to "cutOff",
        3 to "noPostcard",
        4 to "cutOff",
        5 to "cutOff",
        11 to "accepted",
        13 to "tooSmall",
        14 to "accepted",
        17 to "notInPicture",
        21 to "tooSmall",
        23 to "accepted",
        26 to "accepted",
        27 to "underground",
        30 to "underground",
        32 to "accepted",
        34 to "underground",
        45 to "tooSmall",
        622 to "hidden a left 416c35b5 42e0f079,42200000,43452b3d",
        806 to "tooFar",
        1064 to "tooFar",
        1102 to "tooFar",
        2782 to "hidden a right 40bcb3ea c313925e,41c80000,440179bc",
        5573 to "hidden a right 408430c4 c376dbfa,423c0000,c4a6f5fe",
        6179 to "hidden a right 40a220a7 c224cdd2,41900000,c31efb8e",
        6572 to "hidden a right 40b7679c 44fef811,41d80000,c34cb929",
    )

    val lenses: Map<Int, String> = mapOf(
        0 to "3f6d6338 3fcbb534 3f216ed7 422afac7 422afac7 455d1999 0 3f6d6338",
        1 to "3fb56888 3d25b9dc 3ebc56a5 428c5332 422afac7 4539a000 3f99999a 3fb56888",
        2 to "3f6d6338 3e4ecd05 3f216ed7 422afac7 422afac7 454dbb81 3f4ccccd 3f6d6338",
        3 to "3e8f9d99 3e372499 400eef78 41961e0b 41961e0b 463b8000 3f800000 3e8f9d99",
        4 to "3f6d6338 401df4df 3f216ed7 422afac7 422afac7 44617049 3e99999a 3f6d6338",
        5 to "3e359137 3efd043f 406303de 41787125 41787125 463b8000 0 3e359137",
        6 to "3e359137 3ee1c063 406303de 41787125 41787125 463b8000 0 3e359137",
        7 to "3fb56888 401e9ef0 3ebc56a5 428c5332 422afac7 44a1599a 0 3fb56888",
        8 to "3f6d6338 3f354270 3f216ed7 422afac7 422afac7 4609adb7 0 3f6d6338",
        9 to "3e359137 3d5e2283 406303de 41787125 41787125 463b8000 0 3e359137",
        10 to "3f6d6338 401899e5 3f216ed7 422afac7 422afac7 45ec795d 3f800000 3f6d6338",
        11 to "3e359137 3e0b29c7 406303de 41787125 41787125 463b8000 3f8ccccd 3e359137",
        12 to "3e359137 3f9074d5 406303de 41787125 41787125 45cbf9ff 0 3e359137",
        13 to "3fb56888 3f90ec8e 3ebc56a5 428c5332 422afac7 451a095d 3f8ccccd 3fb56888",
        14 to "3fb56888 404355cb 3ebc56a5 428c5332 422afac7 452b0cb1 3f4ccccd 3fb56888",
        15 to "3df57739 3e0e6778 40a828cb 415c3d8f 415c3d8f 44b68000 3fb33333 3df57739",
        16 to "3f6d6338 3d24096d 3f216ed7 422afac7 422afac7 45dbb94d 3f8ccccd 3f6d6338",
        17 to "3df57739 3e12963f 40a828cb 415c3d8f 415c3d8f 463b8000 3dcccccd 3df57739",
        18 to "3f6d6338 3f76cd5b 3f216ed7 422afac7 422afac7 43c73333 0 3f6d6338",
        19 to "3ef132b4 3d441798 3fa828cb 41c86c59 41c86c59 463b8000 0 3ef132b4",
    )

    val exposures: Map<Int, String> = mapOf(
        0 to "4 +1.3_EV 40214518 3ff68760 48,16,255 255,138,225 62,58,24 108,210,79 404514a8 406a33ce",
        1 to "-6 -2.0_EV 3e800000 3e800000 44,21,49 59,34,40 138,65,58 164,162,20 3e397f56 3f800000",
        2 to "6 +2.0_EV 40800000 401f3eed 255,217,96 169,255,168 222,43,21 255,176,77 405f0212 405ef1b2",
        3 to "-3 -1.0_EV 3f000000 3f000000 1,93,98 50,73,1 173,73,90 73,92,20 3f5a00a5 3f266666",
        4 to "6 +2.0_EV 40800000 4079e1b8 17,255,221 57,209,255 142,89,228 138,106,165 3fc2f1c1 40a26c51",
        5 to "6 +2.0_EV 40800000 40198689 65,255,2 255,2,23 164,114,19 169,181,45 4055e853 40998689",
        6 to "3 +1.0_EV 40000000 40000000 32,226,255 234,22,192 149,186,87 92,255,153 0 40e66666",
        7 to "4 +1.3_EV 40214518 402053b0 255,5,176 255,169,173 142,6,31 51,86,41 0 41104b51",
        9 to "-4 -1.3_EV 3ecb2ff5 3ecb2ff5 78,101,33 21,15,10 64,8,109 98,101,61 3ebddb2d 3f9863f8",
        12 to "-1 -0.3_EV 3f4b2ff5 3f4b2ff5 131,163,17 199,33,48 243,196,18 87,87,177 3f3d5129 3fc10729",
        14 to "1 +0.3_EV 3fa14518 3fa14518 51,255,161 45,115,54 94,88,228 154,255,198 4015d1f8 3f010413",
        15 to "0 0_EV 3f800000 3f800000 4,245,136 242,76,73 162,152,253 75,151,150 3dcccccd 40466666",
        20 to "5 +1.7_EV 404b2ff5 40182cb7 180,255,90 9,212,255 141,169,83 255,172,172 4002be20 40ebdee8",
        23 to "1 +0.3_EV 3fa14518 3fa14518 128,104,255 199,86,13 3,84,179 247,128,21 3ebbd2b5 40912495",
        26 to "1 +0.3_EV 3fa14518 3fa14518 11,197,3 183,246,213 209,200,159 208,239,89 3fb6f8b6 3f214518",
        28 to "2 +0.7_EV 3fcb2ff5 3fcaf866 26,255,153 178,255,183 107,32,89 156,44,110 400124ea 4003ee42",
        30 to "-2 -0.7_EV 3f214518 3f214518 154,103,77 112,120,159 90,212,102 124,79,110 3fb246cc 3fb975db",
        34 to "3 +1.0_EV 40000000 3fffe7c6 87,206,255 61,15,255 239,51,72 251,249,202 3f9972ef 40932545",
        36 to "-5 -1.7_EV 3ea14518 3ea14518 3,67,33 41,4,57 227,135,26 84,53,163 3f10475b 3f9d3cf8",
        37 to "4 +1.3_EV 40214518 40081e4e 254,255,117 23,66,132 157,178,143 63,213,224 4019cce5 409c8940",
        38 to "2 +0.7_EV 3fcb2ff5 3fcb2ff5 255,83,151 255,50,170 104,158,214 56,78,156 3fd4127c 3fdf818e",
        40 to "2 +0.7_EV 3fcb2ff5 3fc04f23 201,39,251 46,84,255 131,127,34 107,53,131 40384a4f 3fc04f23",
        45 to "3 +1.0_EV 40000000 3fe9c540 255,162,194 217,255,136 212,82,255 179,230,138 40282b07 4046b477",
        52 to "5 +1.7_EV 404b2ff5 404ae6b5 69,255,53 142,198,255 224,131,95 87,255,147 0 4108f554",
        94 to "5 +1.7_EV 404b2ff5 401352da 229,218,255 255,7,10 62,32,125 25,43,18 4079260b 4004975e",
    )
}
