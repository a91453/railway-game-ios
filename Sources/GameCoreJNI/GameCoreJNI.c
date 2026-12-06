// The JNI side of GameCore's C interface (decision 1117, Android Spike 2):
// what Kotlin's `GameCoreNative` calls (Android/app/.../GameCoreNative.kt).
// Each function only turns Java's arrays and buffers into pointers and
// calls the `rg_` function of the same name. Registered in JNI_OnLoad, so a
// signature that does not match Kotlin's fails when the library loads, not
// at the first call.
#include "GameCoreC.h"

#ifdef __ANDROID__

#include <jni.h>
#include <stdlib.h>

#define CLASS_NAME "io/github/a91453/railwaygame/GameCoreNative"

static void *world_of(jlong handle) { return (void *)(intptr_t)handle; }

static jlong load(JNIEnv *env, jclass type, jbyteArray save) {
    (void)type;
    jsize length = (*env)->GetArrayLength(env, save);
    jbyte *bytes = (*env)->GetByteArrayElements(env, save, NULL);
    if (bytes == NULL) return 0;
    char error[512] = "";
    void *world = rg_world_load((const uint8_t *)bytes, length, error, sizeof error);
    (*env)->ReleaseByteArrayElements(env, save, bytes, JNI_ABORT);
    if (world == NULL) {
        jclass failure = (*env)->FindClass(env, "java/lang/IllegalArgumentException");
        if (failure != NULL) (*env)->ThrowNew(env, failure, error);
    }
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
    double *out = (*env)->GetDirectBufferAddress(env, buffer);
    jlong capacity = (*env)->GetDirectBufferCapacity(env, buffer);
    if (out == NULL || capacity < 0) return 0;
    return rg_world_trains(world_of(world), out, (int32_t)(capacity / (jlong)(RG_TRAIN_STRIDE * sizeof(double))));
}

static jdoubleArray tracks(JNIEnv *env, jclass type, jlong world) {
    (void)type;
    int64_t needed = rg_world_tracks(world_of(world), NULL, 0);
    double *values = malloc((size_t)(needed > 0 ? needed : 1) * sizeof(double));
    if (values == NULL) return NULL;
    rg_world_tracks(world_of(world), values, needed);
    jdoubleArray result = (*env)->NewDoubleArray(env, (jsize)needed);
    if (result != NULL) (*env)->SetDoubleArrayRegion(env, result, 0, (jsize)needed, values);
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
    if (kind == 0 || (*env)->GetArrayLength(env, place) < 3) return NULL;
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
    float *out = (*env)->GetDirectBufferAddress(env, buffer);
    jlong capacity = (*env)->GetDirectBufferCapacity(env, buffer);
    if (out == NULL || capacity < 0) return 0;
    return rg_world_trains_3d(world_of(world), out, (int32_t)(capacity / (jlong)(RG_TRAIN_3D_STRIDE * sizeof(float))));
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
    void *verts = (*env)->GetDirectBufferAddress(env, vertex_buffer);
    jlong vert_bytes = (*env)->GetDirectBufferCapacity(env, vertex_buffer);
    uint32_t *inds = (*env)->GetDirectBufferAddress(env, index_buffer);
    jlong ind_bytes = (*env)->GetDirectBufferCapacity(env, index_buffer);
    if (verts == NULL || inds == NULL || vert_bytes < 0 || ind_bytes < 0) return JNI_FALSE;
    int32_t vc = 0, ic = 0;
    int32_t ok = rg_world_scene_mesh(
        world_of(world), center_x, center_z, radius,
        verts, (int32_t)(vert_bytes / RG_VERTEX_3D_BYTES),
        inds, (int32_t)(ind_bytes / (jlong)sizeof(uint32_t)),
        &vc, &ic
    );
    return ok != 0 && vc <= (int32_t)(vert_bytes / RG_VERTEX_3D_BYTES) && ic <= (int32_t)(ind_bytes / (jlong)sizeof(uint32_t));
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
