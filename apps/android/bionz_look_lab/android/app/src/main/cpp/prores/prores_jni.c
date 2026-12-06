/* JNI bridge for com.bionz.looklab.video.ProResWriter (libbionz_prores.so). */
#include <jni.h>
#include <stdint.h>

#include "prores_writer.h"

#define CLASS(name) Java_com_bionz_looklab_video_ProResWriter_##name

static void throw_named(JNIEnv *env, const char *cls, const char *msg) {
    jclass c = (*env)->FindClass(env, cls);
    if (c) (*env)->ThrowNew(env, c, msg && msg[0] ? msg : "ProRes writer error");
}

static void throw_prores(JNIEnv *env, const char *msg) {
    throw_named(env, "com/bionz/looklab/video/ProResException", msg);
}

/* Address of a direct ByteBuffer holding at least `need` bytes, or NULL after throwing. */
static const uint16_t *direct(JNIEnv *env, jobject buffer, jlong need, const char *what) {
    if (!buffer) { throw_named(env, "java/lang/IllegalArgumentException", what); return NULL; }
    void *addr = (*env)->GetDirectBufferAddress(env, buffer);
    jlong cap = (*env)->GetDirectBufferCapacity(env, buffer);
    if (!addr || cap < need || ((uintptr_t)addr & 1)) {
        throw_named(env, "java/lang/IllegalArgumentException", what);
        return NULL;
    }
    return (const uint16_t *)addr;
}

JNIEXPORT jlong JNICALL CLASS(nativeOpen)(JNIEnv *env, jclass cls, jstring jpath, jint fd,
                                         jint width, jint height, jint fps_num, jint fps_den,
                                         jint profile, jint threads, jint audio_rate, jint audio_channels) {
    (void)cls;
    PrwOptions o = {width, height, fps_num, fps_den, profile, threads, audio_rate, audio_channels};
    char err[256];
    const char *path = jpath ? (*env)->GetStringUTFChars(env, jpath, NULL) : NULL;
    if (jpath && !path) return 0; /* OutOfMemoryError pending */
    PrwWriter *w = prw_open(path, fd, &o, err, sizeof err);
    if (path) (*env)->ReleaseStringUTFChars(env, jpath, path);
    if (!w) { throw_prores(env, err); return 0; }
    return (jlong)(intptr_t)w;
}

JNIEXPORT void JNICALL CLASS(nativeAddRgb48)(JNIEnv *env, jclass cls, jlong handle,
                                            jobject frame, jint stride, jint height) {
    (void)cls;
    PrwWriter *w = (PrwWriter *)(intptr_t)handle;
    const uint16_t *rgb = direct(env, frame, (jlong)stride * height * 2,
                                 "RGB48 frame must be a direct ByteBuffer of stride * height 16-bit values");
    if (!rgb) return;
    if (prw_add_rgb48(w, rgb, (size_t)stride) != PRW_OK) throw_prores(env, prw_last_error(w));
}

JNIEXPORT void JNICALL CLASS(nativeAddYuv422p10)(JNIEnv *env, jclass cls, jlong handle,
                                                jobject y, jint y_stride, jobject cb, jint cb_stride,
                                                jobject cr, jint cr_stride, jint height) {
    (void)cls;
    PrwWriter *w = (PrwWriter *)(intptr_t)handle;
    const char *msg = "YUV planes must be direct ByteBuffers of stride * height 16-bit values";
    const uint16_t *py = direct(env, y, (jlong)y_stride * height * 2, msg);
    if (!py) return;
    const uint16_t *pcb = direct(env, cb, (jlong)cb_stride * height * 2, msg);
    if (!pcb) return;
    const uint16_t *pcr = direct(env, cr, (jlong)cr_stride * height * 2, msg);
    if (!pcr) return;
    if (prw_add_yuv422p10(w, py, (size_t)y_stride, pcb, (size_t)cb_stride, pcr, (size_t)cr_stride) != PRW_OK)
        throw_prores(env, prw_last_error(w));
}

JNIEXPORT void JNICALL CLASS(nativeAddPcm16)(JNIEnv *env, jclass cls, jlong handle, jshortArray samples,
                                            jint frames, jint channels) {
    (void)cls;
    PrwWriter *w = (PrwWriter *)(intptr_t)handle;
    if (!samples || frames < 0 || channels < 1 || (*env)->GetArrayLength(env, samples) < (jsize)((jlong)frames * channels)) {
        throw_named(env, "java/lang/IllegalArgumentException", "PCM array shorter than frames x channels");
        return;
    }
    jshort *p = (*env)->GetShortArrayElements(env, samples, NULL);
    if (!p) return; /* OutOfMemoryError pending */
    int r = prw_add_pcm16(w, (const int16_t *)p, (size_t)frames);
    (*env)->ReleaseShortArrayElements(env, samples, p, JNI_ABORT);
    if (r != PRW_OK) throw_prores(env, prw_last_error(w));
}

JNIEXPORT void JNICALL CLASS(nativeFinish)(JNIEnv *env, jclass cls, jlong handle) {
    (void)cls;
    PrwWriter *w = (PrwWriter *)(intptr_t)handle;
    if (prw_finish(w) != PRW_OK) throw_prores(env, prw_last_error(w));
}

JNIEXPORT void JNICALL CLASS(nativeAbort)(JNIEnv *env, jclass cls, jlong handle) {
    (void)env; (void)cls;
    prw_abort((PrwWriter *)(intptr_t)handle);
}

JNIEXPORT void JNICALL CLASS(nativeFree)(JNIEnv *env, jclass cls, jlong handle) {
    (void)env; (void)cls;
    prw_free((PrwWriter *)(intptr_t)handle);
}

JNIEXPORT jlong JNICALL CLASS(nativeFramesWritten)(JNIEnv *env, jclass cls, jlong handle) {
    (void)env; (void)cls;
    return prw_frames_written((PrwWriter *)(intptr_t)handle);
}

JNIEXPORT jlong JNICALL CLASS(nativeBytesWritten)(JNIEnv *env, jclass cls, jlong handle) {
    (void)env; (void)cls;
    return prw_bytes_written((PrwWriter *)(intptr_t)handle);
}
