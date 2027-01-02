// The JNI side of GameCore's C interface (decision 1117, Android Spike 2):
// what Kotlin's `GameCoreNative` calls (Android/app/.../GameCoreNative.kt).
// Each function only turns Java's arrays and buffers into pointers and
// calls the `rg_` function of the same name. Registered in JNI_OnLoad, so a
// signature that does not match Kotlin's fails when the library loads, not
// at the first call.
#include "GameCoreC.h"
#include <stddef.h>

// Verify the C record layouts match Swift's RGCarPoseHeaderV1 (48 B) and
// RGCarPose3DV1 (36 B) on every host and target ABI.
#if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 201112L
_Static_assert(sizeof(rg_car_pose_header_v1_t) == RG_CAR_POSE_HEADER_V1_BYTES, "rg_car_pose_header_v1_t must be 48 bytes");
_Static_assert(offsetof(rg_car_pose_header_v1_t, version) == 0, "header.version offset");
_Static_assert(offsetof(rg_car_pose_header_v1_t, car_count) == 4, "header.car_count offset");
_Static_assert(offsetof(rg_car_pose_header_v1_t, snapshot_seq) == 8, "header.snapshot_seq offset");
_Static_assert(offsetof(rg_car_pose_header_v1_t, origin_x) == 16, "header.origin_x offset");
_Static_assert(offsetof(rg_car_pose_header_v1_t, origin_y) == 24, "header.origin_y offset");
_Static_assert(offsetof(rg_car_pose_header_v1_t, world_seconds) == 32, "header.world_seconds offset");
_Static_assert(offsetof(rg_car_pose_header_v1_t, flags) == 40, "header.flags offset");
_Static_assert(offsetof(rg_car_pose_header_v1_t, reserved) == 44, "header.reserved offset");

_Static_assert(sizeof(rg_car_pose_3d_v1_t) == RG_CAR_POSE_3D_V1_BYTES, "rg_car_pose_3d_v1_t must be 36 bytes");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, train_id) == 0, "pose.train_id offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, car_index) == 4, "pose.car_index offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, car_role) == 6, "pose.car_role offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, tunnel_visibility) == 7, "pose.tunnel_visibility offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, model_class) == 8, "pose.model_class offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, flags) == 10, "pose.flags offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, front_x) == 12, "pose.front_x offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, front_y) == 16, "pose.front_y offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, front_z) == 20, "pose.front_z offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, back_x) == 24, "pose.back_x offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, back_y) == 28, "pose.back_y offset");
_Static_assert(offsetof(rg_car_pose_3d_v1_t, back_z) == 32, "pose.back_z offset");
#endif

#ifdef __ANDROID__

#include <jni.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>

#if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 201112L
_Static_assert(sizeof(jint) == sizeof(int32_t), "jint must match int32_t");
#endif

#define CLASS_NAME "io/github/a91453/railwaygame/GameCoreNative"

static void *world_of(jlong handle) { return (void *)(intptr_t)handle; }

// Throws IllegalArgumentException with `error`, GameCore's UTF-8 reason.
// ThrowNew wants modified UTF-8, which spells a character past U+FFFF (an
// emoji in a station's name) another way: CheckJNI aborts the process on it,
// and a release build may show a broken reason (decision 2606). Java's own
// decoder reads the bytes instead, with U+FFFD where they are not UTF-8.
static void throw_utf8_iae(JNIEnv *env, const char *error) {
    (*env)->ExceptionClear(env);
    jclass failure = (*env)->FindClass(env, "java/lang/IllegalArgumentException");
    if (failure == NULL) return; // NoClassDefFoundError is waiting
    jsize length = (jsize)strlen(error);
    jclass string = (*env)->FindClass(env, "java/lang/String");
    jmethodID decode = string == NULL ? NULL : (*env)->GetMethodID(env, string, "<init>", "([BLjava/lang/String;)V");
    jmethodID make = decode == NULL ? NULL : (*env)->GetMethodID(env, failure, "<init>", "(Ljava/lang/String;)V");
    jbyteArray bytes = make == NULL ? NULL : (*env)->NewByteArray(env, length);
    if (bytes != NULL) (*env)->SetByteArrayRegion(env, bytes, 0, length, (const jbyte *)error);
    jstring charset = bytes == NULL ? NULL : (*env)->NewStringUTF(env, "UTF-8");
    jobject reason = charset == NULL ? NULL : (*env)->NewObject(env, string, decode, bytes, charset);
    jthrowable thrown = reason == NULL || (*env)->ExceptionCheck(env)
        ? NULL : (jthrowable)(*env)->NewObject(env, failure, make, reason);
    if (thrown != NULL && (*env)->Throw(env, thrown) == 0) return;
    // Java could not make the reason (out of memory): only its ASCII, which
    // both spellings of UTF-8 write alike.
    (*env)->ExceptionClear(env);
    char plain[512];
    size_t count = 0;
    for (const char *at = error; *at != 0 && count + 1 < sizeof plain; at++) {
        unsigned char byte = (unsigned char)*at;
        if (byte < 0x80) plain[count++] = (char)byte;
        else if (byte >= 0xC0) plain[count++] = '?'; // one for each character
    }
    plain[count] = 0;
    (*env)->ThrowNew(env, failure, plain);
}

static jlong load(JNIEnv *env, jclass type, jbyteArray save) {
    (void)type;
    if (save == NULL) return 0;
    jsize length = (*env)->GetArrayLength(env, save);
    jbyte *bytes = (*env)->GetByteArrayElements(env, save, NULL);
    if (bytes == NULL) return 0;
    char error[512] = "";
    void *world = rg_world_load((const uint8_t *)bytes, length, error, sizeof error);
    (*env)->ReleaseByteArrayElements(env, save, bytes, JNI_ABORT);
    if (world == NULL) throw_utf8_iae(env, error);
    return (jlong)(intptr_t)world;
}

static void release(JNIEnv *env, jclass type, jlong world) {
    (void)env; (void)type;
    rg_world_free(world_of(world));
}

static jboolean set_speed(JNIEnv *env, jclass type, jlong world, jint tenths_per_tick) {
    (void)env; (void)type;
    return rg_world_set_speed(world_of(world), tenths_per_tick) != 0;
}

static jboolean advance(JNIEnv *env, jclass type, jlong world, jint ticks) {
    (void)env; (void)type;
    return rg_world_advance(world_of(world), ticks) != 0;
}

static jlong seconds(JNIEnv *env, jclass type, jlong world) {
    (void)env; (void)type;
    return rg_world_seconds(world_of(world));
}

static jdouble time_of_day(JNIEnv *env, jclass type, jlong world) {
    (void)env; (void)type;
    return rg_world_time_of_day(world_of(world));
}

static jboolean lighting_3d(JNIEnv *env, jclass type, jlong world, jfloatArray out) {
    (void)type;
    if (out == NULL || (*env)->GetArrayLength(env, out) < RG_LIGHTING_3D_FLOATS) return JNI_FALSE;
    jfloat buf[RG_LIGHTING_3D_FLOATS];
    if (!rg_world_lighting_3d(world_of(world), buf)) return JNI_FALSE;
    (*env)->SetFloatArrayRegion(env, out, 0, RG_LIGHTING_3D_FLOATS, buf);
    return JNI_TRUE;
}

static jdoubleArray anchor(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    jdouble place[2];
    if (!rg_world_anchor(world_of(world), &place[0], &place[1])) return NULL;
    jdoubleArray result = (*env)->NewDoubleArray(env, 2);
    if (result != NULL) (*env)->SetDoubleArrayRegion(env, result, 0, 2, place);
    return result;
}

// `buffer` is a direct ByteBuffer in the machine's byte order: the trains
// are written straight into its memory.
static jint trains(JNIEnv *env, jclass type, jlong world, jobject buffer) {
    (void)type;
    if (buffer == NULL) return 0;
    double *out = (*env)->GetDirectBufferAddress(env, buffer);
    jlong capacity = (*env)->GetDirectBufferCapacity(env, buffer);
    if ((*env)->ExceptionCheck(env) || out == NULL || capacity < 0) return 0;
    if (((uintptr_t)out % _Alignof(double)) != 0) return 0;
    jlong slots = capacity / (jlong)(RG_TRAIN_STRIDE * sizeof(double));
    int32_t train_capacity = slots > (jlong)INT32_MAX ? INT32_MAX : (int32_t)slots;
    return rg_world_trains(world_of(world), out, train_capacity);
}

static jdoubleArray tracks(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int64_t needed = rg_world_tracks(world_of(world), NULL, 0);
    if (needed < 0 || needed > INT32_MAX || (uint64_t)needed > SIZE_MAX / sizeof(double)) {
        return (*env)->NewDoubleArray(env, 0);
    }
    if (needed == 0) return (*env)->NewDoubleArray(env, 0);
    double *values = malloc((size_t)needed * sizeof(double));
    if (values == NULL) return (*env)->NewDoubleArray(env, 0);
    int64_t written = rg_world_tracks(world_of(world), values, needed);
    jdoubleArray result = NULL;
    if (written >= 0 && written <= needed) {
        result = (*env)->NewDoubleArray(env, (jsize)written);
        if (result != NULL && written > 0) {
            (*env)->SetDoubleArrayRegion(env, result, 0, (jsize)written, values);
        }
    } else {
        result = (*env)->NewDoubleArray(env, 0);
    }
    free(values);
    return result;
}

static jint station_count(JNIEnv *env, jclass type, jlong world) {
    (void)env; (void)type;
    return rg_world_station_count(world_of(world));
}

// Fills `place` with the longitude, the latitude and the kind (1 station,
// 2 depot) and gives the name's UTF-8 bytes; NULL when there is no station
// at `index`.
static jbyteArray station(JNIEnv *env, jclass type, jlong world, jint index, jdoubleArray place) {
    (void)type;
    char name[256] = "";
    jdouble values[3] = {0, 0, 0};
    int32_t kind = rg_world_station(world_of(world), index, &values[0], &values[1], name, sizeof name);
    if (kind == 0 || place == NULL || (*env)->GetArrayLength(env, place) < 3) return NULL;
    values[2] = kind;
    (*env)->SetDoubleArrayRegion(env, place, 0, 3, values);
    jsize length = 0;
    while (name[length] != 0) length++;
    jbyteArray result = (*env)->NewByteArray(env, length);
    if (result != NULL) (*env)->SetByteArrayRegion(env, result, 0, length, (const jbyte *)name);
    return result;
}

static jint trains_3d(JNIEnv *env, jclass type, jlong world, jobject buffer) {
    (void)type;
    if (buffer == NULL) return 0;
    float *out = (*env)->GetDirectBufferAddress(env, buffer);
    jlong capacity = (*env)->GetDirectBufferCapacity(env, buffer);
    if ((*env)->ExceptionCheck(env) || out == NULL || capacity < 0) return 0;
    if (((uintptr_t)out % _Alignof(float)) != 0) return 0;
    jlong slots = capacity / (jlong)(RG_TRAIN_3D_STRIDE * sizeof(float));
    int32_t train_capacity = slots > (jlong)INT32_MAX ? INT32_MAX : (int32_t)slots;
    return rg_world_trains_3d(world_of(world), out, train_capacity);
}

static jintArray scene_mesh_counts(JNIEnv *env, jclass type, jlong world, jfloat center_x, jfloat center_z, jfloat radius) {
    (void)type;
    int32_t counts[2] = {0, 0};
    if (!rg_world_scene_mesh(world_of(world), center_x, center_z, radius, NULL, 0, NULL, 0, &counts[0], &counts[1])) {
        return NULL;
    }
    jintArray result = (*env)->NewIntArray(env, 2);
    if (result != NULL) (*env)->SetIntArrayRegion(env, result, 0, 2, (const jint *)counts);
    return result;
}

static jboolean scene_mesh_copy(
    JNIEnv *env, jclass type, jlong world, jfloat center_x, jfloat center_z, jfloat radius,
    jobject vertex_buffer, jobject index_buffer
) {
    (void)type;
    if (vertex_buffer == NULL || index_buffer == NULL) return JNI_FALSE;
    void *verts = (*env)->GetDirectBufferAddress(env, vertex_buffer);
    jlong vert_bytes = (*env)->GetDirectBufferCapacity(env, vertex_buffer);
    if ((*env)->ExceptionCheck(env) || verts == NULL || vert_bytes < 0) return JNI_FALSE;
    if (((uintptr_t)verts % _Alignof(float)) != 0) return JNI_FALSE;
    uint32_t *inds = (*env)->GetDirectBufferAddress(env, index_buffer);
    jlong ind_bytes = (*env)->GetDirectBufferCapacity(env, index_buffer);
    if ((*env)->ExceptionCheck(env) || inds == NULL || ind_bytes < 0) return JNI_FALSE;
    if (((uintptr_t)inds % _Alignof(uint32_t)) != 0) return JNI_FALSE;
    jlong vert_slots = vert_bytes / (jlong)RG_VERTEX_3D_BYTES;
    int32_t vert_cap = vert_slots > (jlong)INT32_MAX ? INT32_MAX : (int32_t)vert_slots;
    jlong ind_slots = ind_bytes / (jlong)sizeof(uint32_t);
    int32_t ind_cap = ind_slots > (jlong)INT32_MAX ? INT32_MAX : (int32_t)ind_slots;
    int32_t vc = 0, ic = 0;
    int32_t ok = rg_world_scene_mesh(
        world_of(world), center_x, center_z, radius,
        verts, vert_cap,
        inds, ind_cap,
        &vc, &ic
    );
    return (ok != 0 && vc >= 0 && ic >= 0 && vc <= vert_cap && ic <= ind_cap) ? JNI_TRUE : JNI_FALSE;
}

static jfloatArray tunnels_3d(JNIEnv *env, jclass type, jlong world, jfloat center_x, jfloat center_z, jfloat radius) {
    (void)type;
    int64_t count = rg_world_tunnels_3d(world_of(world), center_x, center_z, radius, NULL, 0);
    if (count < 0 || count > INT32_MAX || (uint64_t)count > SIZE_MAX / sizeof(float)) return NULL;
    if (count == 0) return (*env)->NewFloatArray(env, 0);
    float *numbers = malloc((size_t)count * sizeof(float));
    if (numbers == NULL) return NULL;
    int64_t written = rg_world_tunnels_3d(world_of(world), center_x, center_z, radius, numbers, count);
    jfloatArray result = NULL;
    if (written >= 0 && written <= count) {
        result = (*env)->NewFloatArray(env, (jsize)written);
        if (result != NULL && written > 0) {
            (*env)->SetFloatArrayRegion(env, result, 0, (jsize)written, numbers);
        }
    }
    free(numbers);
    return result;
}

static jfloatArray tunnel_openings(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int64_t count = rg_world_tunnel_openings(world_of(world), NULL, 0);
    if (count < 0 || count > INT32_MAX || (uint64_t)count > SIZE_MAX / sizeof(float)) return NULL;
    if (count == 0) return (*env)->NewFloatArray(env, 0);
    float *numbers = malloc((size_t)count * sizeof(float));
    if (numbers == NULL) return NULL;
    int64_t written = rg_world_tunnel_openings(world_of(world), numbers, count);
    jfloatArray result = NULL;
    if (written >= 0 && written <= count) {
        result = (*env)->NewFloatArray(env, (jsize)written);
        if (result != NULL && written > 0) {
            (*env)->SetFloatArrayRegion(env, result, 0, (jsize)written, numbers);
        }
    }
    free(numbers);
    return result;
}

static jint set_suppressed_stations(JNIEnv *env, jclass type, jlong world, jdoubleArray values) {
    (void)type;
    if (values == NULL) return -1;
    jsize count = (*env)->GetArrayLength(env, values);
    jdouble *numbers = (*env)->GetDoubleArrayElements(env, values, NULL);
    if (numbers == NULL) return -1;
    jint result = rg_world_set_suppressed_stations(world_of(world), numbers, count);
    (*env)->ReleaseDoubleArrayElements(env, values, numbers, JNI_ABORT);
    return result;
}

static jfloatArray suppressed_station_rails(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int32_t count = rg_world_suppressed_station_rails(world_of(world), NULL, 0);
    if (count < 0 || (size_t)count > SIZE_MAX / sizeof(float)) return NULL;
    if (count == 0) return (*env)->NewFloatArray(env, 0);
    float *heights = malloc((size_t)count * sizeof(float));
    if (heights == NULL) return NULL;
    int32_t written = rg_world_suppressed_station_rails(world_of(world), heights, count);
    jfloatArray result = NULL;
    if (written >= 0 && written <= count) {
        result = (*env)->NewFloatArray(env, (jsize)written);
        if (result != NULL && written > 0) {
            (*env)->SetFloatArrayRegion(env, result, 0, (jsize)written, heights);
        }
    }
    free(heights);
    return result;
}

static jlongArray economy_summary(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int64_t raw[RG_ECONOMY_SUMMARY_STRIDE] = {0};
    int32_t n = rg_world_economy_summary(world_of(world), raw, RG_ECONOMY_SUMMARY_STRIDE);
    if (n <= 0) return NULL;
    jlong values[RG_ECONOMY_SUMMARY_STRIDE];
    for (int32_t i = 0; i < n; i++) values[i] = (jlong)raw[i];
    jlongArray result = (*env)->NewLongArray(env, (jsize)n);
    if (result != NULL) (*env)->SetLongArrayRegion(env, result, 0, (jsize)n, values);
    return result;
}

static jfloatArray stations_scene_pos(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int32_t count = rg_world_station_count(world_of(world));
    if (count < 0 || count > INT32_MAX / 3) return NULL;
    if (count == 0) return (*env)->NewFloatArray(env, 0);
    int32_t floats_needed = count * 3;
    if ((size_t)floats_needed > SIZE_MAX / sizeof(float)) return NULL;
    float *raw = malloc((size_t)floats_needed * sizeof(float));
    if (raw == NULL) return NULL;
    int32_t written = rg_world_stations_scene_pos(world_of(world), raw, floats_needed);
    jfloatArray result = NULL;
    if (written >= 0 && written <= count) {
        int32_t actual_floats = written * 3;
        result = (*env)->NewFloatArray(env, (jsize)actual_floats);
        if (result != NULL && actual_floats > 0) {
            (*env)->SetFloatArrayRegion(env, result, 0, (jsize)actual_floats, raw);
        }
    }
    free(raw);
    return result;
}

static jint line_count(JNIEnv *env, jclass type, jlong world) {
    (void)env; (void)type;
    return rg_world_line_count(world_of(world));
}

static jbyteArray line_info(JNIEnv *env, jclass type, jlong world, jint index, jlongArray out_metrics) {
    (void)type;
    if (out_metrics == NULL || (*env)->GetArrayLength(env, out_metrics) < RG_LINE_INFO_STRIDE) return NULL;
    int64_t raw[RG_LINE_INFO_STRIDE] = {0};
    char name[256] = "";
    char code[32] = "";
    int32_t name_len = rg_world_line_info(
        world_of(world), index, raw, RG_LINE_INFO_STRIDE,
        name, sizeof name, code, sizeof code
    );
    if (name_len < 0) return NULL;
    jlong metrics[RG_LINE_INFO_STRIDE];
    for (int32_t i = 0; i < RG_LINE_INFO_STRIDE; i++) metrics[i] = (jlong)raw[i];
    (*env)->SetLongArrayRegion(env, out_metrics, 0, RG_LINE_INFO_STRIDE, metrics);

    jsize nlen = 0;
    while (name[nlen] != 0) nlen++;
    jsize clen = 0;
    while (code[clen] != 0) clen++;

    jsize total_len = nlen + 1 + clen;
    jbyte packed[288];
    for (jsize i = 0; i < nlen; i++) packed[i] = (jbyte)name[i];
    packed[nlen] = 0;
    for (jsize i = 0; i < clen; i++) packed[nlen + 1 + i] = (jbyte)code[i];

    jbyteArray result = (*env)->NewByteArray(env, total_len);
    if (result != NULL) (*env)->SetByteArrayRegion(env, result, 0, total_len, packed);
    return result;
}

static jlongArray line_stops(JNIEnv *env, jclass type, jlong world, jint line_index) {
    (void)type;
    int64_t meta[RG_LINE_INFO_STRIDE] = {0};
    if (rg_world_line_info(world_of(world), line_index, meta, RG_LINE_INFO_STRIDE, NULL, 0, NULL, 0) < 0) {
        return NULL;
    }
    int64_t raw_stops = meta[3];
    if (raw_stops < 0 || raw_stops > INT32_MAX / RG_LINE_STOP_STRIDE) return NULL;
    int32_t stop_count = (int32_t)raw_stops;
    if (stop_count == 0) return (*env)->NewLongArray(env, 0);
    int32_t cap = stop_count * RG_LINE_STOP_STRIDE;
    if ((size_t)cap > SIZE_MAX / sizeof(int64_t)) return NULL;
    int64_t *raw = calloc((size_t)cap, sizeof(int64_t));
    if (raw == NULL) return NULL;
    int32_t written = rg_world_line_stops(world_of(world), line_index, raw, cap, stop_count);
    jlongArray result = NULL;
    if (written >= 0 && written <= stop_count) {
        int32_t total = written * RG_LINE_STOP_STRIDE;
        jlong *vals = total > 0 ? malloc((size_t)total * sizeof(jlong)) : NULL;
        if (total == 0 || vals != NULL) {
            for (int32_t i = 0; i < total; i++) vals[i] = (jlong)raw[i];
            result = (*env)->NewLongArray(env, (jsize)total);
            if (result != NULL && total > 0) {
                (*env)->SetLongArrayRegion(env, result, 0, (jsize)total, vals);
            }
            free(vals);
        }
    }
    free(raw);
    return result;
}

static jboolean station_detail(
    JNIEnv *env, jclass type, jlong world, jint station_index,
    jlongArray out_metrics, jfloatArray out_scene_xyz
) {
    (void)type;
    if (out_metrics == NULL || (*env)->GetArrayLength(env, out_metrics) < RG_STATION_DETAIL_STRIDE) {
        return JNI_FALSE;
    }
    int64_t raw[RG_STATION_DETAIL_STRIDE] = {0};
    float xyz[3] = {0, 0, 0};
    int32_t ok = rg_world_station_detail(
        world_of(world), station_index, raw, RG_STATION_DETAIL_STRIDE, xyz
    );
    if (ok == 0) return JNI_FALSE;
    jlong metrics[RG_STATION_DETAIL_STRIDE];
    for (int32_t i = 0; i < RG_STATION_DETAIL_STRIDE; i++) metrics[i] = (jlong)raw[i];
    (*env)->SetLongArrayRegion(env, out_metrics, 0, RG_STATION_DETAIL_STRIDE, metrics);
    if (out_scene_xyz != NULL && (*env)->GetArrayLength(env, out_scene_xyz) >= 3) {
        (*env)->SetFloatArrayRegion(env, out_scene_xyz, 0, 3, xyz);
    }
    return JNI_TRUE;
}

static jintArray station_lines(JNIEnv *env, jclass type, jlong world, jint station_index) {
    (void)type;
    int32_t total_lines = rg_world_line_count(world_of(world));
    if (total_lines < 0 || (size_t)total_lines > SIZE_MAX / sizeof(int32_t)) return NULL;
    if (total_lines == 0) return (*env)->NewIntArray(env, 0);
    int32_t *raw = calloc((size_t)total_lines, sizeof(int32_t));
    if (raw == NULL) return NULL;
    int32_t written = rg_world_station_lines(world_of(world), station_index, raw, total_lines);
    jintArray result = NULL;
    if (written >= 0 && written <= total_lines) {
        jint *vals = written > 0 ? malloc((size_t)written * sizeof(jint)) : NULL;
        if (written == 0 || vals != NULL) {
            for (int32_t i = 0; i < written; i++) vals[i] = (jint)raw[i];
            result = (*env)->NewIntArray(env, (jsize)written);
            if (result != NULL && written > 0) {
                (*env)->SetIntArrayRegion(env, result, 0, (jsize)written, vals);
            }
            free(vals);
        }
    }
    free(raw);
    return result;
}

static jlongArray station_arrivals(JNIEnv *env, jclass type, jlong world, jint station_index, jint max_arrivals) {
    (void)type;
    int32_t clamped = max_arrivals > 64 ? 64 : (max_arrivals < 1 ? 1 : max_arrivals);
    int32_t cap = clamped * RG_STATION_ARRIVAL_STRIDE;
    int64_t *raw = calloc((size_t)cap, sizeof(int64_t));
    if (raw == NULL) return NULL;
    int32_t written = rg_world_station_arrivals(world_of(world), station_index, raw, cap, clamped);
    jlongArray result = NULL;
    if (written >= 0 && written <= clamped) {
        int32_t total = written * RG_STATION_ARRIVAL_STRIDE;
        jlong *vals = total > 0 ? malloc((size_t)total * sizeof(jlong)) : NULL;
        if (total == 0 || vals != NULL) {
            for (int32_t i = 0; i < total; i++) vals[i] = (jlong)raw[i];
            result = (*env)->NewLongArray(env, (jsize)total);
            if (result != NULL && total > 0) {
                (*env)->SetLongArrayRegion(env, result, 0, (jsize)total, vals);
            }
            free(vals);
        }
    }
    free(raw);
    return result;
}

static jbyteArray save_world(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int64_t needed = rg_world_save(world_of(world), NULL, 0);
    if (needed <= 0 || needed > INT32_MAX) return NULL;
    uint8_t *buf = malloc((size_t)needed);
    if (buf == NULL) return NULL;
    int64_t written = rg_world_save(world_of(world), buf, needed);
    jbyteArray result = NULL;
    if (written > 0 && written <= needed && written <= INT32_MAX) {
        result = (*env)->NewByteArray(env, (jsize)written);
        if (result != NULL) {
            (*env)->SetByteArrayRegion(env, result, 0, (jsize)written, (const jbyte *)buf);
        }
    }
    free(buf);
    return result;
}

static jlong create_taiwan_new_world(JNIEnv *env, jclass type, jboolean management_mode) {
    (void)env; (void)type;
    void *world = rg_world_create_taiwan_new(management_mode ? 1 : 0);
    return (jlong)(intptr_t)world;
}

static jint catalog_count(JNIEnv *env, jclass type, jlong world) {
    (void)env; (void)type;
    return rg_world_catalog_count(world_of(world));
}

static jbyteArray catalog_info(JNIEnv *env, jclass type, jlong world, jint index, jlongArray out_metrics) {
    (void)type;
    if (out_metrics == NULL || (*env)->GetArrayLength(env, out_metrics) < RG_CATALOG_LINE_STRIDE) return NULL;
    int64_t raw[RG_CATALOG_LINE_STRIDE] = {0};
    char key[64] = "";
    char name[256] = "";
    char code[32] = "";
    int32_t key_len = rg_world_catalog_info(
        world_of(world), index, raw, RG_CATALOG_LINE_STRIDE,
        key, sizeof key, name, sizeof name, code, sizeof code
    );
    if (key_len < 0) return NULL;
    jlong metrics[RG_CATALOG_LINE_STRIDE];
    for (int32_t i = 0; i < RG_CATALOG_LINE_STRIDE; i++) metrics[i] = (jlong)raw[i];
    (*env)->SetLongArrayRegion(env, out_metrics, 0, RG_CATALOG_LINE_STRIDE, metrics);

    jsize klen = 0;
    while (key[klen] != 0) klen++;
    jsize nlen = 0;
    while (name[nlen] != 0) nlen++;
    jsize clen = 0;
    while (code[clen] != 0) clen++;

    jsize total_len = klen + 1 + nlen + 1 + clen;
    jbyte packed[360];
    jsize pos = 0;
    for (jsize i = 0; i < klen; i++) packed[pos++] = (jbyte)key[i];
    packed[pos++] = 0;
    for (jsize i = 0; i < nlen; i++) packed[pos++] = (jbyte)name[i];
    packed[pos++] = 0;
    for (jsize i = 0; i < clen; i++) packed[pos++] = (jbyte)code[i];

    jbyteArray result = (*env)->NewByteArray(env, total_len);
    if (result != NULL) (*env)->SetByteArrayRegion(env, result, 0, total_len, packed);
    return result;
}

static jlongArray buy_line(JNIEnv *env, jclass type, jlong world, jstring key_str) {
    (void)type;
    if (key_str == NULL) return NULL;
    const char *key = (*env)->GetStringUTFChars(env, key_str, NULL);
    if (key == NULL) return NULL;
    int64_t spent = 0;
    int32_t line_index = -1;
    int32_t status = rg_world_buy_line(world_of(world), key, &spent, &line_index);
    (*env)->ReleaseStringUTFChars(env, key_str, key);
    jlong out[3] = {(jlong)status, (jlong)spent, (jlong)line_index};
    jlongArray result = (*env)->NewLongArray(env, 3);
    if (result != NULL) (*env)->SetLongArrayRegion(env, result, 0, 3, out);
    return result;
}

static jlongArray line_dispatch_info(JNIEnv *env, jclass type, jlong world, jint line_index) {
    (void)type;
    int64_t raw[RG_LINE_DISPATCH_STRIDE] = {0};
    int32_t n = rg_world_line_dispatch_info(world_of(world), line_index, raw, RG_LINE_DISPATCH_STRIDE);
    if (n <= 0) return NULL;
    jlong vals[RG_LINE_DISPATCH_STRIDE];
    for (int32_t i = 0; i < n; i++) vals[i] = (jlong)raw[i];
    jlongArray result = (*env)->NewLongArray(env, (jsize)n);
    if (result != NULL) (*env)->SetLongArrayRegion(env, result, 0, (jsize)n, vals);
    return result;
}

static jint line_set_operating(JNIEnv *env, jclass type, jlong world, jint line_index, jboolean operating) {
    (void)env; (void)type;
    return rg_world_line_set_operating(world_of(world), line_index, operating ? 1 : 0);
}

static jlongArray line_add_train(JNIEnv *env, jclass type, jlong world, jint line_index) {
    (void)type;
    int64_t cost = 0;
    int32_t status = rg_world_line_add_train(world_of(world), line_index, &cost);
    jlong out[2] = {(jlong)status, (jlong)cost};
    jlongArray result = (*env)->NewLongArray(env, 2);
    if (result != NULL) (*env)->SetLongArrayRegion(env, result, 0, 2, out);
    return result;
}

static jlongArray line_remove_train(JNIEnv *env, jclass type, jlong world, jint line_index) {
    (void)type;
    int64_t refund = 0;
    int32_t status = rg_world_line_remove_train(world_of(world), line_index, &refund);
    jlong out[2] = {(jlong)status, (jlong)refund};
    jlongArray result = (*env)->NewLongArray(env, 2);
    if (result != NULL) (*env)->SetLongArrayRegion(env, result, 0, 2, out);
    return result;
}

static jint line_set_headway(JNIEnv *env, jclass type, jlong world, jint line_index, jint headway_minutes) {
    (void)env; (void)type;
    return rg_world_line_set_headway(world_of(world), line_index, headway_minutes);
}

// Decision 1283: the paused lines' file beside a save, and a followed
// train's and the region's read-only state.
static jbyteArray suspended_export(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int64_t needed = rg_world_suspended_export(world_of(world), NULL, 0);
    if (needed <= 0 || needed > INT32_MAX) return NULL;
    uint8_t *buf = malloc((size_t)needed);
    if (buf == NULL) return NULL;
    int64_t written = rg_world_suspended_export(world_of(world), buf, needed);
    jbyteArray result = NULL;
    if (written > 0 && written <= needed && written <= INT32_MAX) {
        result = (*env)->NewByteArray(env, (jsize)written);
        if (result != NULL) {
            (*env)->SetByteArrayRegion(env, result, 0, (jsize)written, (const jbyte *)buf);
        }
    }
    free(buf);
    return result;
}

static jint suspended_import(JNIEnv *env, jclass type, jlong world, jbyteArray json) {
    (void)type;
    if (json == NULL) return RG_SUSPENDED_UNREADABLE;
    jsize length = (*env)->GetArrayLength(env, json);
    jbyte *bytes = (*env)->GetByteArrayElements(env, json, NULL);
    if (bytes == NULL) return RG_SUSPENDED_UNREADABLE;
    int32_t status = rg_world_suspended_import(world_of(world), (const uint8_t *)bytes, length);
    (*env)->ReleaseByteArrayElements(env, json, bytes, JNI_ABORT);
    return status;
}

static jint suspended_count(JNIEnv *env, jclass type, jlong world) {
    (void)env; (void)type;
    return rg_world_suspended_count(world_of(world));
}

static jboolean line_suspended(JNIEnv *env, jclass type, jlong world, jint line_index) {
    (void)env; (void)type;
    return rg_world_line_suspended(world_of(world), line_index) != 0;
}

// Decision 1980: an array with room for the turnouts crossed follows the train
// and counts them; a shorter one reads any train's state and counts nothing.
static jint train_follow(JNIEnv *env, jclass type, jlong world, jlong train_id, jdoubleArray out) {
    (void)type;
    if (out == NULL) return 0;
    jsize room = (*env)->GetArrayLength(env, out);
    if (room < RG_TRAIN_FOLLOW_STRIDE) return 0;
    double raw[RG_TRAIN_FOLLOW_COUNTED_STRIDE] = {0};
    int32_t count = room < RG_TRAIN_FOLLOW_COUNTED_STRIDE ? RG_TRAIN_FOLLOW_STRIDE : RG_TRAIN_FOLLOW_COUNTED_STRIDE;
    int32_t n = rg_world_train_follow(world_of(world), train_id, raw, count);
    if (n > 0) (*env)->SetDoubleArrayRegion(env, out, 0, (jsize)n, raw);
    return n;
}

static jbyteArray region(JNIEnv *env, jclass type, jlong world, jlongArray out) {
    (void)type;
    if (out == NULL || (*env)->GetArrayLength(env, out) < RG_REGION_INFO_STRIDE) return NULL;
    int64_t raw[RG_REGION_INFO_STRIDE] = {0};
    char id[64] = "";
    int32_t n = rg_world_region(world_of(world), raw, RG_REGION_INFO_STRIDE, id, sizeof id);
    if (n <= 0) return NULL;
    jlong vals[RG_REGION_INFO_STRIDE];
    for (int32_t i = 0; i < n; i++) vals[i] = (jlong)raw[i];
    (*env)->SetLongArrayRegion(env, out, 0, (jsize)n, vals);
    jsize len = 0;
    while (id[len] != 0) len++;
    jbyteArray result = (*env)->NewByteArray(env, len);
    if (result != NULL && len > 0) (*env)->SetByteArrayRegion(env, result, 0, len, (const jbyte *)id);
    return result;
}

// The portal's id and the region it leads to, as "id\0region".
static jbyteArray region_portal(JNIEnv *env, jclass type, jlong world, jint index, jdoubleArray out) {
    (void)type;
    if (out == NULL || (*env)->GetArrayLength(env, out) < RG_REGION_PORTAL_STRIDE) return NULL;
    double raw[RG_REGION_PORTAL_STRIDE] = {0};
    char id[128] = "";
    char to[64] = "";
    int32_t n = rg_world_region_portal(world_of(world), index, raw, RG_REGION_PORTAL_STRIDE, id, sizeof id, to, sizeof to);
    if (n <= 0) return NULL;
    (*env)->SetDoubleArrayRegion(env, out, 0, (jsize)n, raw);
    jsize ilen = 0;
    while (id[ilen] != 0) ilen++;
    jsize tlen = 0;
    while (to[tlen] != 0) tlen++;
    jbyte packed[sizeof id + sizeof to];
    jsize pos = 0;
    for (jsize i = 0; i < ilen; i++) packed[pos++] = (jbyte)id[i];
    packed[pos++] = 0;
    for (jsize i = 0; i < tlen; i++) packed[pos++] = (jbyte)to[i];
    jbyteArray result = (*env)->NewByteArray(env, pos);
    if (result != NULL) (*env)->SetByteArrayRegion(env, result, 0, pos, packed);
    return result;
}

// Decision 1378 + Decision 1670: two-phase count + copy per-car 3D poses via
// direct ByteBuffers (zero-copy for poses). Writes [requiredCarCount, snapshotSeq]
// into `out_meta` when provided and returns RG_CAR_POSES_STATUS_*.
static jint car_poses_3d_v1(
    JNIEnv *env,
    jclass type,
    jlong world,
    jintArray quad_train_ids,
    jint region,
    jlong expected_snapshot_seq,
    jobject header_buffer,
    jobject poses_buffer,
    jlongArray out_meta
) {
    (void)type;
    void *world_ptr = world_of(world);
    if (world_ptr == NULL) return RG_CAR_POSES_STATUS_INVALID;

    if (out_meta != NULL) {
        jsize meta_len = (*env)->GetArrayLength(env, out_meta);
        if ((*env)->ExceptionCheck(env) || meta_len < RG_CAR_POSES_META_STRIDE) {
            return RG_CAR_POSES_STATUS_INVALID;
        }
    }

    void *header_ptr = NULL;
    if (header_buffer != NULL) {
        header_ptr = (*env)->GetDirectBufferAddress(env, header_buffer);
        jlong header_bytes = (*env)->GetDirectBufferCapacity(env, header_buffer);
        if ((*env)->ExceptionCheck(env) || header_ptr == NULL || header_bytes < (jlong)RG_CAR_POSE_HEADER_V1_BYTES) {
            return RG_CAR_POSES_STATUS_INVALID;
        }
    }

    void *poses_ptr = NULL;
    int32_t pose_capacity = 0;
    if (poses_buffer != NULL) {
        poses_ptr = (*env)->GetDirectBufferAddress(env, poses_buffer);
        jlong poses_bytes = (*env)->GetDirectBufferCapacity(env, poses_buffer);
        if ((*env)->ExceptionCheck(env) || poses_ptr == NULL || poses_bytes < 0) {
            return RG_CAR_POSES_STATUS_INVALID;
        }
        if (((uintptr_t)poses_ptr % _Alignof(rg_car_pose_3d_v1_t)) != 0) {
            return RG_CAR_POSES_STATUS_INVALID;
        }
        jlong pose_slots = poses_bytes / (jlong)RG_CAR_POSE_3D_V1_BYTES;
        pose_capacity = pose_slots > (jlong)INT32_MAX ? INT32_MAX : (int32_t)pose_slots;
    }

    jint *id_elements = NULL;
    int32_t id_count = 0;
    if (quad_train_ids != NULL) {
        jsize raw_count = (*env)->GetArrayLength(env, quad_train_ids);
        if ((*env)->ExceptionCheck(env) || raw_count < 0) {
            return RG_CAR_POSES_STATUS_INVALID;
        }
        if (raw_count > 0) {
            id_elements = (*env)->GetIntArrayElements(env, quad_train_ids, NULL);
            if (id_elements == NULL) {
                return RG_CAR_POSES_STATUS_INVALID;
            }
            id_count = (int32_t)raw_count;
        }
    }

    // Write into an aligned stack header first, then copy out only on statuses
    // where the header is populated so unaligned sliced direct buffers stay safe.
    rg_car_pose_header_v1_t header_tmp;
    memset(&header_tmp, 0, sizeof header_tmp);
    int32_t required = -1;
    uint64_t snapshot_seq = 0;
    int32_t status = rg_world_car_poses_3d_v1(
        world_ptr,
        (const int32_t *)id_elements,
        id_count,
        (int32_t)region,
        (uint64_t)expected_snapshot_seq,
        header_ptr != NULL ? &header_tmp : NULL,
        poses_ptr,
        pose_capacity,
        &required,
        &snapshot_seq
    );

    if (id_elements != NULL) {
        (*env)->ReleaseIntArrayElements(env, quad_train_ids, id_elements, JNI_ABORT);
    }

    if (header_ptr != NULL &&
        (status == RG_CAR_POSES_STATUS_OK || status == RG_CAR_POSES_STATUS_INSUFFICIENT_CAPACITY)) {
        memcpy(header_ptr, &header_tmp, sizeof header_tmp);
    }

    if (out_meta != NULL && status != RG_CAR_POSES_STATUS_INVALID) {
        jlong meta[RG_CAR_POSES_META_STRIDE] = {(jlong)required, (jlong)snapshot_seq};
        (*env)->SetLongArrayRegion(env, out_meta, 0, RG_CAR_POSES_META_STRIDE, meta);
    }

    return (jint)status;
}

// Decision 1736 / 1738: a JSON snapshot under decision 1736's buffer
// convention, asked twice: its length first, then the whole of it into a
// buffer one byte longer. NULL when GameCore has none, it grew between the
// two calls, or memory ran out.
static jbyteArray json_bytes(JNIEnv *env, const char *buf, int32_t written, int32_t capacity) {
    if (written < 0 || written >= capacity) return NULL;
    jbyteArray result = (*env)->NewByteArray(env, (jsize)written);
    if (result != NULL && written > 0) {
        (*env)->SetByteArrayRegion(env, result, 0, (jsize)written, (const jbyte *)buf);
    }
    return result;
}

static char *json_buffer(int32_t needed) {
    if (needed < 0 || needed == INT32_MAX) return NULL;
    return malloc((size_t)needed + 1);
}

static jbyteArray line_capacity_json(JNIEnv *env, jclass type, jlong world, jint line_index) {
    (void)type;
    int32_t needed = rg_world_line_capacity_json(world_of(world), line_index, NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_world_line_capacity_json(world_of(world), line_index, buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

static jbyteArray station_dwell_json(JNIEnv *env, jclass type, jlong world, jint station_index) {
    (void)type;
    int32_t needed = rg_world_station_dwell_json(world_of(world), station_index, NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_world_station_dwell_json(world_of(world), station_index, buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

static jbyteArray bus_routes_json(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int32_t needed = rg_world_bus_routes_json(world_of(world), NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_world_bus_routes_json(world_of(world), buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

static jbyteArray air_freight_json(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int32_t needed = rg_world_air_freight_json(world_of(world), NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_world_air_freight_json(world_of(world), buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

// 0 for no code, a map the game does not sell, or a world GameCore refused,
// as create_taiwan_new_world.
static jlong create_region_new_world(JNIEnv *env, jclass type, jstring region_key, jboolean management_mode) {
    (void)type;
    if (region_key == NULL) return 0;
    const char *key = (*env)->GetStringUTFChars(env, region_key, NULL);
    if (key == NULL) return 0;
    void *world = rg_world_create_region_new(key, management_mode ? 1 : 0);
    (*env)->ReleaseStringUTFChars(env, region_key, key);
    return (jlong)(intptr_t)world;
}

static jbyteArray supported_regions_json(JNIEnv *env, jclass type) {
    (void)type;
    int32_t needed = rg_world_supported_regions_json(NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_world_supported_regions_json(buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

// Decision 1870: a line's timetable by time of day, and its headway in each period.
static jbyteArray line_timetable_json(JNIEnv *env, jclass type, jlong world, jint line_index) {
    (void)type;
    int32_t needed = rg_world_line_timetable_json(world_of(world), line_index, NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_world_line_timetable_json(world_of(world), line_index, buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

static jint line_set_period_headways(JNIEnv *env, jclass type, jlong world, jint line_index, jint peak, jint off_peak, jint low) {
    (void)env; (void)type;
    return rg_world_line_set_period_headways(world_of(world), line_index, peak, off_peak, low);
}

// Decision 2441: a station's shops.
static jlongArray station_commerce_offer(JNIEnv *env, jclass type, jlong world, jlong station_id) {
    (void)type;
    int64_t raw[RG_STATION_COMMERCE_OFFER_STRIDE] = {0};
    int32_t n = rg_world_station_commerce_offer(world_of(world), station_id, raw, RG_STATION_COMMERCE_OFFER_STRIDE);
    if (n != RG_STATION_COMMERCE_OFFER_STRIDE) return NULL;
    jlong vals[RG_STATION_COMMERCE_OFFER_STRIDE];
    for (int32_t i = 0; i < n; i++) vals[i] = (jlong)raw[i];
    jlongArray result = (*env)->NewLongArray(env, (jsize)n);
    if (result != NULL) (*env)->SetLongArrayRegion(env, result, 0, (jsize)n, vals);
    return result;
}

// [status, price paid].
static jlongArray commerce_result(JNIEnv *env, int32_t status, int64_t price) {
    jlong out[2] = {(jlong)status, (jlong)price};
    jlongArray result = (*env)->NewLongArray(env, 2);
    if (result != NULL) (*env)->SetLongArrayRegion(env, result, 0, 2, out);
    return result;
}

static jlongArray build_station_commerce(JNIEnv *env, jclass type, jlong world, jlong station_id) {
    (void)type;
    int64_t price = 0;
    int32_t status = rg_world_build_station_commerce(world_of(world), station_id, &price);
    return commerce_result(env, status, price);
}

static jlongArray upgrade_station_commerce(JNIEnv *env, jclass type, jlong world, jlong station_id) {
    (void)type;
    int64_t price = 0;
    int32_t status = rg_world_upgrade_station_commerce(world_of(world), station_id, &price);
    return commerce_result(env, status, price);
}

static jint demolish_station_commerce(JNIEnv *env, jclass type, jlong world, jlong station_id) {
    (void)env; (void)type;
    return rg_world_demolish_station_commerce(world_of(world), station_id);
}

// Decision 2515: a station's room to wait.
static jlongArray station_expansion_offer(JNIEnv *env, jclass type, jlong world, jlong station_id) {
    (void)type;
    int64_t raw[RG_STATION_EXPANSION_OFFER_STRIDE] = {0};
    int32_t n = rg_world_station_expansion_offer(world_of(world), station_id, raw, RG_STATION_EXPANSION_OFFER_STRIDE);
    if (n != RG_STATION_EXPANSION_OFFER_STRIDE) return NULL;
    jlong vals[RG_STATION_EXPANSION_OFFER_STRIDE];
    for (int32_t i = 0; i < n; i++) vals[i] = (jlong)raw[i];
    jlongArray result = (*env)->NewLongArray(env, (jsize)n);
    if (result != NULL) (*env)->SetLongArrayRegion(env, result, 0, (jsize)n, vals);
    return result;
}

// [status, new level, price paid].
static jlongArray expand_station(JNIEnv *env, jclass type, jlong world, jlong station_id) {
    (void)type;
    int64_t level = 0, price = 0;
    int32_t status = rg_world_expand_station(world_of(world), station_id, &level, &price);
    jlong out[3] = {(jlong)status, (jlong)level, (jlong)price};
    jlongArray result = (*env)->NewLongArray(env, 3);
    if (result != NULL) (*env)->SetLongArrayRegion(env, result, 0, 3, out);
    return result;
}

// Decision 2451: driving a train by hand.
static jboolean can_manual_drive(JNIEnv *env, jclass type, jlong world, jlong train_id) {
    (void)env; (void)type;
    return rg_can_manual_drive(world_of(world), train_id) != 0 ? JNI_TRUE : JNI_FALSE;
}

static jbyteArray manual_drive_take_over_json(JNIEnv *env, jclass type, jlong world, jlong train_id, jboolean assists, jboolean protects) {
    (void)type;
    int32_t needed = rg_manual_drive_take_over(world_of(world), train_id, assists ? 1 : 0, protects ? 1 : 0, NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_manual_drive_take_over(world_of(world), train_id, assists ? 1 : 0, protects ? 1 : 0, buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

static jdouble manual_drive_clear_end(JNIEnv *env, jclass type, jlong world, jlong train_id, jint stop, jlong cycle) {
    (void)env; (void)type;
    return rg_manual_drive_clear_end(world_of(world), train_id, stop, cycle);
}

// Called once: it changes the world, so its length is never asked first.
static jbyteArray settle_driven_run_json(JNIEnv *env, jclass type, jlong world, jbyteArray run_json) {
    (void)type;
    if (run_json == NULL) return NULL;
    jsize length = (*env)->GetArrayLength(env, run_json);
    jbyte *bytes = (*env)->GetByteArrayElements(env, run_json, NULL);
    if (bytes == NULL) return NULL;
    char buf[RG_DRIVEN_RUN_SETTLEMENT_CAPACITY];
    int32_t written = rg_settle_driven_run(world_of(world), (const uint8_t *)bytes, length, buf, sizeof buf);
    (*env)->ReleaseByteArrayElements(env, run_json, bytes, JNI_ABORT);
    return json_bytes(env, buf, written, sizeof buf);
}

static jbyteArray driver_hud_json(JNIEnv *env, jclass type, jlong world, jlong train_id, jstring language) {
    (void)type;
    if (language == NULL) return NULL;
    const char *name = (*env)->GetStringUTFChars(env, language, NULL);
    if (name == NULL) return NULL;
    jbyteArray result = NULL;
    int32_t needed = rg_driver_hud(world_of(world), train_id, name, NULL, 0);
    char *buf = json_buffer(needed);
    if (buf != NULL) {
        int32_t written = rg_driver_hud(world_of(world), train_id, name, buf, needed + 1);
        result = json_bytes(env, buf, written, needed + 1);
        free(buf);
    }
    (*env)->ReleaseStringUTFChars(env, language, name);
    return result;
}

// Decision 2475: the economy panel.
static jbyteArray economy_detail_json(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int32_t needed = rg_world_economy_detail_json(world_of(world), NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_world_economy_detail_json(world_of(world), buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

static jbyteArray term_loan_quotes_json(JNIEnv *env, jclass type, jlong world, jlong principal) {
    (void)type;
    int32_t needed = rg_world_term_loan_quotes_json(world_of(world), principal, NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_world_term_loan_quotes_json(world_of(world), principal, buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

static jint set_flat_fare(JNIEnv *env, jclass type, jlong world, jlong fare) {
    (void)env; (void)type;
    return rg_world_set_flat_fare(world_of(world), fare);
}

static jint set_distance_fares(JNIEnv *env, jclass type, jlong world, jlongArray bands) {
    (void)type;
    if (bands == NULL) return RG_STATUS_INVALID_AMOUNT;
    jsize length = (*env)->GetArrayLength(env, bands);
    if (length % RG_FARE_BAND_STRIDE != 0) return RG_STATUS_INVALID_AMOUNT;
    jlong *values = (*env)->GetLongArrayElements(env, bands, NULL);
    if (values == NULL) return RG_STATUS_FAILED;
    int32_t status = rg_world_set_distance_fares(world_of(world), (const int64_t *)values, length / RG_FARE_BAND_STRIDE);
    (*env)->ReleaseLongArrayElements(env, bands, values, JNI_ABORT);
    return status;
}

static jint set_day_pass(JNIEnv *env, jclass type, jlong world, jboolean on_sale, jlong price) {
    (void)env; (void)type;
    return rg_world_set_day_pass(world_of(world), on_sale ? 1 : 0, price);
}

static jint borrow_loan(JNIEnv *env, jclass type, jlong world, jlong amount, jlong shown_owed, jlong shown_interest) {
    (void)env; (void)type;
    return rg_world_borrow(world_of(world), amount, shown_owed, shown_interest);
}

static jint repay_loan(JNIEnv *env, jclass type, jlong world, jlong amount, jlong shown_owed) {
    (void)env; (void)type;
    return rg_world_repay_loan(world_of(world), amount, shown_owed);
}

static jint take_term_loan(JNIEnv *env, jclass type, jlong world, jlong principal, jlong years, jlong shown_id, jlong shown_rate, jlong shown_interest, jlong shown_due_day) {
    (void)env; (void)type;
    return rg_world_take_term_loan(world_of(world), principal, years, shown_id, shown_rate, shown_interest, shown_due_day);
}

static jint repay_term_loan(JNIEnv *env, jclass type, jlong world, jlong id, jlong shown_elapsed_days, jlong shown_interest) {
    (void)env; (void)type;
    return rg_world_repay_term_loan(world_of(world), id, shown_elapsed_days, shown_interest);
}

// Decision 2484: real-time signal waits, deadlocks and held departures.
static jbyteArray signal_alerts_json(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int32_t needed = rg_world_signal_alerts_json(world_of(world), NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_world_signal_alerts_json(world_of(world), buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

static jbyteArray contracts_freight_json(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int32_t needed = rg_world_contracts_freight_json(world_of(world), NULL, 0);
    char *buf = json_buffer(needed);
    if (buf == NULL) return NULL;
    int32_t written = rg_world_contracts_freight_json(world_of(world), buf, needed + 1);
    jbyteArray result = json_bytes(env, buf, written, needed + 1);
    free(buf);
    return result;
}

static jint set_rule_modifiers(JNIEnv *env, jclass type, jlong world, jboolean no_costs, jboolean no_vehicle_retirement, jlong revenue, jlong construction, jlong maintenance, jlong refund_window, jlong refund) {
    (void)env;
    (void)type;
    return rg_world_set_rule_modifiers(world_of(world), no_costs != JNI_FALSE, no_vehicle_retirement != JNI_FALSE, revenue, construction, maintenance, refund_window, refund);
}

static jint accept_government_contract(JNIEnv *env, jclass type, jlong world, jlong contract_id) {
    (void)env;
    (void)type;
    return rg_world_accept_government_contract(world_of(world), contract_id);
}

static jint decline_government_contract(JNIEnv *env, jclass type, jlong world, jlong contract_id) {
    (void)env;
    (void)type;
    return rg_world_decline_government_contract(world_of(world), contract_id);
}

static jint set_station_freight_express(JNIEnv *env, jclass type, jlong world, jlong station_id, jboolean enabled) {
    (void)env;
    (void)type;
    return rg_world_set_station_freight_express(world_of(world), station_id, enabled != JNI_FALSE);
}

static jint set_line_freight(JNIEnv *env, jclass type, jlong world, jlong line_id, jboolean is_freight) {
    (void)env;
    (void)type;
    return rg_world_set_line_freight(world_of(world), line_id, is_freight != JNI_FALSE);
}

static jint set_economy_depth(JNIEnv *env, jclass type, jlong world, jboolean enabled) {
    (void)env;
    (void)type;
    return rg_world_set_economy_depth(world_of(world), enabled != JNI_FALSE);
}

static jint build_freight_facility(JNIEnv *env, jclass type, jlong world, jlong station_id) {
    (void)env;
    (void)type;
    return rg_world_build_freight_facility(world_of(world), station_id);
}

static jint remove_freight_facility(JNIEnv *env, jclass type, jlong world, jlong station_id) {
    (void)env;
    (void)type;
    return rg_world_remove_freight_facility(world_of(world), station_id);
}

static jint set_station_freight_product(JNIEnv *env, jclass type, jlong world, jlong station_id, jint product) {
    (void)env;
    (void)type;
    return rg_world_set_station_freight_product(world_of(world), station_id, product);
}

static const JNINativeMethod methods[] = {
    {"load", "([B)J", (void *)load},
    {"free", "(J)V", (void *)release},
    {"setSpeed", "(JI)Z", (void *)set_speed},
    {"advance", "(JI)Z", (void *)advance},
    {"seconds", "(J)J", (void *)seconds},
    {"timeOfDay", "(J)D", (void *)time_of_day},
    {"lighting3d", "(J[F)Z", (void *)lighting_3d},
    {"anchor", "(J)[D", (void *)anchor},
    {"trains", "(JLjava/nio/ByteBuffer;)I", (void *)trains},
    {"tracks", "(J)[D", (void *)tracks},
    {"stationCount", "(J)I", (void *)station_count},
    {"station", "(JI[D)[B", (void *)station},
    {"trains3d", "(JLjava/nio/ByteBuffer;)I", (void *)trains_3d},
    {"sceneMeshCounts", "(JFFF)[I", (void *)scene_mesh_counts},
    {"sceneMeshCopy", "(JFFFLjava/nio/ByteBuffer;Ljava/nio/ByteBuffer;)Z", (void *)scene_mesh_copy},
    {"tunnels3D", "(JFFF)[F", (void *)tunnels_3d},
    {"tunnelOpenings", "(J)[F", (void *)tunnel_openings},
    {"setSuppressedStations", "(J[D)I", (void *)set_suppressed_stations},
    {"suppressedStationRails", "(J)[F", (void *)suppressed_station_rails},
    {"economySummary", "(J)[J", (void *)economy_summary},
    {"stationsScenePos", "(J)[F", (void *)stations_scene_pos},
    {"lineCount", "(J)I", (void *)line_count},
    {"lineInfo", "(JI[J)[B", (void *)line_info},
    {"lineStops", "(JI)[J", (void *)line_stops},
    {"stationDetail", "(JI[J[F)Z", (void *)station_detail},
    {"stationLines", "(JI)[I", (void *)station_lines},
    {"stationArrivals", "(JII)[J", (void *)station_arrivals},
    {"saveWorld", "(J)[B", (void *)save_world},
    {"createTaiwanNewWorld", "(Z)J", (void *)create_taiwan_new_world},
    {"catalogCount", "(J)I", (void *)catalog_count},
    {"catalogInfo", "(JI[J)[B", (void *)catalog_info},
    {"buyLine", "(JLjava/lang/String;)[J", (void *)buy_line},
    {"lineDispatchInfo", "(JI)[J", (void *)line_dispatch_info},
    {"lineSetOperating", "(JIZ)I", (void *)line_set_operating},
    {"lineAddTrain", "(JI)[J", (void *)line_add_train},
    {"lineRemoveTrain", "(JI)[J", (void *)line_remove_train},
    {"lineSetHeadway", "(JII)I", (void *)line_set_headway},
    {"suspendedExport", "(J)[B", (void *)suspended_export},
    {"suspendedImport", "(J[B)I", (void *)suspended_import},
    {"suspendedCount", "(J)I", (void *)suspended_count},
    {"lineSuspended", "(JI)Z", (void *)line_suspended},
    {"trainFollow", "(JJ[D)I", (void *)train_follow},
    {"region", "(J[J)[B", (void *)region},
    {"regionPortal", "(JI[D)[B", (void *)region_portal},
    {"carPoses3DV1", "(J[IIJLjava/nio/ByteBuffer;Ljava/nio/ByteBuffer;[J)I", (void *)car_poses_3d_v1},
    {"lineCapacityJson", "(JI)[B", (void *)line_capacity_json},
    {"stationDwellJson", "(JI)[B", (void *)station_dwell_json},
    {"busRoutesJson", "(J)[B", (void *)bus_routes_json},
    {"airFreightJson", "(J)[B", (void *)air_freight_json},
    {"createRegionNewWorld", "(Ljava/lang/String;Z)J", (void *)create_region_new_world},
    {"supportedRegionsJson", "()[B", (void *)supported_regions_json},
    {"lineTimetableJson", "(JI)[B", (void *)line_timetable_json},
    {"lineSetPeriodHeadways", "(JIIII)I", (void *)line_set_period_headways},
    {"stationCommerceOffer", "(JJ)[J", (void *)station_commerce_offer},
    {"buildStationCommerce", "(JJ)[J", (void *)build_station_commerce},
    {"upgradeStationCommerce", "(JJ)[J", (void *)upgrade_station_commerce},
    {"demolishStationCommerce", "(JJ)I", (void *)demolish_station_commerce},
    {"stationExpansionOffer", "(JJ)[J", (void *)station_expansion_offer},
    {"expandStation", "(JJ)[J", (void *)expand_station},
    {"canManualDrive", "(JJ)Z", (void *)can_manual_drive},
    {"manualDriveTakeOverJson", "(JJZZ)[B", (void *)manual_drive_take_over_json},
    {"manualDriveClearEnd", "(JJIJ)D", (void *)manual_drive_clear_end},
    {"settleDrivenRunJson", "(J[B)[B", (void *)settle_driven_run_json},
    {"driverHudJson", "(JJLjava/lang/String;)[B", (void *)driver_hud_json},
    {"economyDetailJson", "(J)[B", (void *)economy_detail_json},
    {"termLoanQuotesJson", "(JJ)[B", (void *)term_loan_quotes_json},
    {"setFlatFare", "(JJ)I", (void *)set_flat_fare},
    {"setDistanceFares", "(J[J)I", (void *)set_distance_fares},
    {"setDayPass", "(JZJ)I", (void *)set_day_pass},
    {"borrowLoan", "(JJJJ)I", (void *)borrow_loan},
    {"repayLoan", "(JJJ)I", (void *)repay_loan},
    {"takeTermLoan", "(JJJJJJJ)I", (void *)take_term_loan},
    {"repayTermLoan", "(JJJJ)I", (void *)repay_term_loan},
    {"signalAlertsJson", "(J)[B", (void *)signal_alerts_json},
    {"contractsFreightJson", "(J)[B", (void *)contracts_freight_json},
    {"setRuleModifiers", "(JZZJJJJJ)I", (void *)set_rule_modifiers},
    {"acceptGovernmentContract", "(JJ)I", (void *)accept_government_contract},
    {"declineGovernmentContract", "(JJ)I", (void *)decline_government_contract},
    {"setStationFreightExpress", "(JJZ)I", (void *)set_station_freight_express},
    {"setLineFreight", "(JJZ)I", (void *)set_line_freight},
    {"setEconomyDepth", "(JZ)I", (void *)set_economy_depth},
    {"buildFreightFacility", "(JJ)I", (void *)build_freight_facility},
    {"removeFreightFacility", "(JJ)I", (void *)remove_freight_facility},
    {"setStationFreightProduct", "(JJI)I", (void *)set_station_freight_product},
};

JNIEXPORT jint JNI_OnLoad(JavaVM *vm, void *reserved) {
    (void)reserved;
    JNIEnv *env;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) return JNI_ERR;
    jclass type = (*env)->FindClass(env, CLASS_NAME);
    if (type == NULL) return JNI_ERR;
    if ((*env)->RegisterNatives(env, type, methods, sizeof methods / sizeof methods[0]) != JNI_OK) return JNI_ERR;
    return JNI_VERSION_1_6;
}

#endif
