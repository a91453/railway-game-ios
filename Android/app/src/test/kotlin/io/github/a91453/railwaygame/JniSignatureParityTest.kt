package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1741: `GameCoreC.h`, `GameCoreJNI.c`'s `methods[]` and
 * `GameCoreNative.kt` name the same functions with the same types. A JNI
 * descriptor that does not match Kotlin fails `RegisterNatives` when the
 * library loads, on a device only; this reads the three files as text so a
 * JVM run finds it first.
 */
class JniSignatureParityTest {
    private val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
    private val jni = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/GameCoreJNI.c").readText()
    private val native = StringsAndWiringTestSources.source("GameCoreNative.kt")

    /** `{"name", "descriptor", (void *)function}` rows of `methods[]`. */
    private val registered: List<Triple<String, String, String>> by lazy {
        val table = jni.substring(jni.indexOf("static const JNINativeMethod methods[] = {"), jni.indexOf("JNIEXPORT jint JNI_OnLoad"))
        Regex("""\{"(\w+)", "([^"]+)", \(void \*\)(\w+)\}""").findAll(table)
            .map { Triple(it.groupValues[1], it.groupValues[2], it.groupValues[3]) }.toList()
    }

    /** `@JvmStatic external fun name(params): Return` of GameCoreNative, parameters' types in order. */
    private val externals: Map<String, Pair<List<String>, String>> by lazy {
        Regex("""@JvmStatic external fun (\w+)\(([^)]*)\)(?:\s*:\s*([\w?.<>]+))?""").findAll(native).associate { match ->
            val params = match.groupValues[2].split(',').map { it.trim() }.filter { it.isNotEmpty() }
                .map { it.substringAfter(':').trim() }
            match.groupValues[1] to (params to match.groupValues[3].ifEmpty { "Unit" })
        }
    }

    private fun descriptorOf(type: String): String = when (type.removeSuffix("?")) {
        "Long" -> "J"
        "Int" -> "I"
        "Boolean" -> "Z"
        "Float" -> "F"
        "Double" -> "D"
        "Unit" -> "V"
        "String" -> "Ljava/lang/String;"
        "ByteBuffer" -> "Ljava/nio/ByteBuffer;"
        "ByteArray" -> "[B"
        "IntArray" -> "[I"
        "LongArray" -> "[J"
        "FloatArray" -> "[F"
        "DoubleArray" -> "[D"
        else -> error("no JNI type for $type")
    }

    @Test
    fun everyRegisteredMethod_matchesItsKotlinDeclaration() {
        assertTrue(registered.size >= 47)
        assertEquals("one row per Kotlin name", registered.size, registered.map { it.first }.toSet().size)
        assertEquals("every external is registered", externals.keys, registered.map { it.first }.toSet())
        for ((name, descriptor, _) in registered) {
            val (params, result) = externals.getValue(name)
            val expected = "(" + params.joinToString("") { descriptorOf(it) } + ")" + descriptorOf(result)
            assertEquals(name, expected, descriptor)
        }
    }

    @Test
    fun everyRegisteredFunction_isDefinedWithTheParametersItsDescriptorGives() {
        for ((name, descriptor, function) in registered) {
            val definition = Regex("""static \w+ $function\(([^)]*)\)""").find(jni)
            assertTrue("$function ($name) is not defined", definition != null)
            val params = definition!!.groupValues[1].split(',').map { it.trim() }
            assertEquals("$function starts with env and class", listOf("JNIEnv *env", "jclass type"), params.take(2))
            // One C parameter per Kotlin parameter.
            val kotlinCount = externals.getValue(name).first.size
            assertEquals(function, kotlinCount, params.size - 2)
        }
    }

    private val decision1741 = listOf(
        Triple("lineCapacityJson", "(JI)[B", "rg_world_line_capacity_json"),
        Triple("stationDwellJson", "(JI)[B", "rg_world_station_dwell_json"),
        Triple("busRoutesJson", "(J)[B", "rg_world_bus_routes_json"),
        Triple("airFreightJson", "(J)[B", "rg_world_air_freight_json"),
        Triple("createRegionNewWorld", "(Ljava/lang/String;Z)J", "rg_world_create_region_new"),
        Triple("supportedRegionsJson", "()[B", "rg_world_supported_regions_json"),
    )

    @Test
    fun theSixNewFunctions_areDeclaredRegisteredAndCalled() {
        val declarations = mapOf(
            "rg_world_line_capacity_json" to "int32_t rg_world_line_capacity_json(void *world, int32_t line_index, char *out, int32_t capacity);",
            "rg_world_station_dwell_json" to "int32_t rg_world_station_dwell_json(void *world, int32_t station_index, char *out, int32_t capacity);",
            "rg_world_bus_routes_json" to "int32_t rg_world_bus_routes_json(void *world, char *out, int32_t capacity);",
            "rg_world_air_freight_json" to "int32_t rg_world_air_freight_json(void *world, char *out, int32_t capacity);",
            "rg_world_create_region_new" to "void *rg_world_create_region_new(const char *region_code, int32_t management_mode);",
            "rg_world_supported_regions_json" to "int32_t rg_world_supported_regions_json(char *out, int32_t capacity);",
        )
        for ((name, descriptor, cFunction) in decision1741) {
            assertTrue("$name is not registered as $descriptor", registered.any { it.first == name && it.second == descriptor })
            assertTrue("$cFunction is not declared", header.contains(declarations.getValue(cFunction)))
            assertTrue("$cFunction is not called", Regex("""$cFunction\(""").findAll(jni).count() >= 2 || cFunction == "rg_world_create_region_new")
        }
        assertTrue(jni.contains("rg_world_create_region_new(key, management_mode ? 1 : 0)"))
        // Kotlin's declarations, with the existing Taiwan one kept.
        assertTrue(native.contains("@JvmStatic external fun lineCapacityJson(world: Long, lineIndex: Int): ByteArray?"))
        assertTrue(native.contains("@JvmStatic external fun stationDwellJson(world: Long, stationIndex: Int): ByteArray?"))
        assertTrue(native.contains("@JvmStatic external fun busRoutesJson(world: Long): ByteArray?"))
        assertTrue(native.contains("@JvmStatic external fun airFreightJson(world: Long): ByteArray?"))
        assertTrue(native.contains("@JvmStatic external fun createRegionNewWorld(regionKey: String, managementMode: Boolean): Long"))
        assertTrue(native.contains("@JvmStatic external fun supportedRegionsJson(): ByteArray?"))
        assertTrue(native.contains("@JvmStatic external fun createTaiwanNewWorld(managementMode: Boolean): Long"))
    }

    @Test
    fun theSwiftExports_haveTheHeadersNames() {
        val telemetry = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/AdvisorTelemetryBridge.swift").readText()
        val regions = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/MultiRegionNewWorld.swift").readText()
        for ((_, _, cFunction) in decision1741) {
            assertTrue("$cFunction is not exported", (telemetry + regions).contains("@c($cFunction)"))
        }
        // Two index-taking snapshots, two whole-world ones, as the header says.
        assertTrue(telemetry.contains("_ handle: UnsafeMutableRawPointer?, _ lineIndex: Int32, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32"))
        assertTrue(telemetry.contains("_ handle: UnsafeMutableRawPointer?, _ stationIndex: Int32, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32"))
        assertTrue(regions.contains("func worldCreateRegionNew(_ regionCode: UnsafePointer<CChar>?, _ managementMode: Int32) -> UnsafeMutableRawPointer?"))
        assertTrue(regions.contains("func worldSupportedRegionsJSON(_ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32) -> Int32"))
    }

    @Test
    fun theJsonWrappers_askTheLengthThenTheWhole_andFreeTheirBuffer() {
        for (function in listOf("line_capacity_json", "station_dwell_json", "bus_routes_json", "air_freight_json", "supported_regions_json")) {
            val start = jni.indexOf("static jbyteArray $function(")
            assertTrue(function, start >= 0)
            val body = jni.substring(start, jni.indexOf("\n}\n", start))
            assertTrue(function, body.contains("NULL, 0)"))
            assertTrue(function, body.contains("char *buf = json_buffer(needed);"))
            assertTrue(function, body.contains("needed + 1)"))
            assertTrue(function, body.contains("jbyteArray result = json_bytes(env, buf, written, needed + 1);"))
            assertTrue(function, body.contains("free(buf);"))
        }
        val helper = jni.substring(jni.indexOf("static jbyteArray json_bytes("), jni.indexOf("static char *json_buffer("))
        // A cut or missing snapshot is never handed to Kotlin.
        assertTrue(helper.contains("if (written < 0 || written >= capacity) return NULL;"))
        assertTrue(jni.contains("if (needed < 0 || needed == INT32_MAX) return NULL;"))
        val create = jni.substring(jni.indexOf("static jlong create_region_new_world("), jni.indexOf("static jbyteArray supported_regions_json("))
        assertTrue(create.indexOf("GetStringUTFChars") < create.indexOf("rg_world_create_region_new"))
        assertTrue(create.indexOf("rg_world_create_region_new") < create.indexOf("ReleaseStringUTFChars"))
        // Everything JNI is still compiled only for Android.
        val android = jni.indexOf("#ifdef __ANDROID__")
        assertTrue(android in 0 until jni.indexOf("static jbyteArray json_bytes("))
        assertTrue(jni.lastIndexOf("#endif") > jni.indexOf("JNI_OnLoad"))
    }

    /** Decision 2592 (AUD-05): JNI array/buffer wrappers guard bounds, multiplication overflow, NULL buffers, and pending exceptions. */
    @Test
    fun nativeBufferAndArrayWrappers_guardBoundsOverflowAndExceptions() {
        fun bodyOf(signaturePrefix: String): String {
            val start = jni.indexOf(signaturePrefix)
            assertTrue("missing $signaturePrefix", start >= 0)
            val end = jni.indexOf("\n}\n", start)
            assertTrue("unclosed $signaturePrefix", end > start)
            return jni.substring(start, end)
        }

        val saveWorld = bodyOf("static jbyteArray save_world(")
        assertTrue("save_world guards needed <= 0 || needed > INT32_MAX", saveWorld.contains("needed <= 0 || needed > INT32_MAX"))
        assertTrue(
            "save_world guards written bounds against heap over-read",
            saveWorld.contains("written > 0 && written <= needed && written <= INT32_MAX"),
        )

        val suspendedExport = bodyOf("static jbyteArray suspended_export(")
        assertTrue("suspended_export guards needed <= 0 || needed > INT32_MAX", suspendedExport.contains("needed <= 0 || needed > INT32_MAX"))
        assertTrue(
            "suspended_export guards written <= INT32_MAX",
            suspendedExport.contains("written > 0 && written <= needed && written <= INT32_MAX"),
        )

        val tracks = bodyOf("static jdoubleArray tracks(")
        assertTrue("tracks guards needed < 0 || needed > INT32_MAX", tracks.contains("needed < 0 || needed > INT32_MAX"))
        assertTrue("tracks guards malloc multiplication overflow", tracks.contains("SIZE_MAX / sizeof(double)"))
        assertTrue("tracks validates second-call written count", tracks.contains("written >= 0 && written <= needed"))

        val suppressed = bodyOf("static jfloatArray suppressed_station_rails(")
        assertTrue("suppressed_station_rails guards count < 0", suppressed.contains("count < 0"))
        assertTrue("suppressed_station_rails guards malloc multiplication overflow", suppressed.contains("SIZE_MAX / sizeof(float)"))
        assertTrue("suppressed_station_rails validates second-call written count", suppressed.contains("written >= 0 && written <= count"))

        val stationsPos = bodyOf("static jfloatArray stations_scene_pos(")
        assertTrue("stations_scene_pos guards count * 3 overflow", stationsPos.contains("count < 0 || count > INT32_MAX / 3"))
        assertTrue("stations_scene_pos validates written count", stationsPos.contains("written >= 0 && written <= count"))

        for (prefix in listOf("static jint trains(", "static jint trains_3d(")) {
            val fn = bodyOf(prefix)
            assertTrue("$prefix guards buffer == NULL", fn.contains("if (buffer == NULL) return 0;"))
            assertTrue("$prefix checks JNI exception", fn.contains("(*env)->ExceptionCheck(env)"))
            assertTrue("$prefix clamps slot capacity to INT32_MAX", fn.contains("slots > (jlong)INT32_MAX ? INT32_MAX : (int32_t)slots"))
        }

        val meshCopy = bodyOf("static jboolean scene_mesh_copy(")
        assertTrue("scene_mesh_copy guards NULL buffers", meshCopy.contains("if (vertex_buffer == NULL || index_buffer == NULL) return JNI_FALSE;"))
        assertEquals("scene_mesh_copy checks JNI exception after each buffer lookup", 2, Regex("""\(\*env\)->ExceptionCheck\(env\)""").findAll(meshCopy).count())
        assertTrue("scene_mesh_copy clamps vertex slots to INT32_MAX", meshCopy.contains("vert_slots > (jlong)INT32_MAX ? INT32_MAX : (int32_t)vert_slots"))
        assertTrue("scene_mesh_copy clamps index slots to INT32_MAX", meshCopy.contains("ind_slots > (jlong)INT32_MAX ? INT32_MAX : (int32_t)ind_slots"))
    }

    /**
     * Decision 2606: a direct buffer sliced off its element's alignment is
     * refused, never written through; and GameCore's reason, UTF-8 with any
     * character in it, reaches Java by its own decoder, not `ThrowNew`'s
     * modified UTF-8.
     */
    @Test
    fun buffersAreAlignedAndReasonsAreUtf8() {
        fun body(name: String): String {
            val start = checkNotNull(Regex("""(?m)^static \w+ $name\(""").find(jni)) { name }.range.first
            return jni.substring(start, jni.indexOf("\n}\n", start))
        }
        for ((name, guards) in mapOf(
            "trains" to listOf("out % _Alignof(double)"),
            "trains_3d" to listOf("out % _Alignof(float)"),
            "scene_mesh_copy" to listOf("verts % _Alignof(float)", "inds % _Alignof(uint32_t)"),
            "car_poses_3d_v1" to listOf("poses_ptr % _Alignof(rg_car_pose_3d_v1_t)"),
        )) {
            for (guard in guards) assertTrue("$name: $guard", "if (((uintptr_t)$guard) != 0)" in body(name))
        }
        assertTrue("throw_utf8_iae(env, error);" in body("load"))
        assertFalse("ThrowNew" in body("load"))
        assertTrue("\"([BLjava/lang/String;)V\"" in body("throw_utf8_iae"))
        assertEquals("the ASCII fallback alone", 1, Regex("->ThrowNew\\(").findAll(jni).count())
    }
}
