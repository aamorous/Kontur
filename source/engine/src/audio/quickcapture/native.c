#include "native.h"

#include <stdlib.h>

enum { QUICK_OK, QUICK_UNSUPPORTED, QUICK_BUSY, QUICK_OPEN_SAVED, QUICK_LOCKED,
    QUICK_NO_MIC_PERMISSION, QUICK_NO_NOTIFICATIONS, QUICK_FOREGROUND,
    QUICK_MIC, QUICK_NO_AUDIO, QUICK_STORAGE, QUICK_INTERRUPTED, QUICK_TILE_FAILED };
enum { QUICK_IDLE, QUICK_WAITING, QUICK_RECORDING, QUICK_RESULT, QUICK_ERROR, QUICK_RESTORING, QUICK_FINISHING };

void kquick_release(KQuickReply *result) {
    free(result->samples);
    *result = (KQuickReply){0};
}

#ifdef __ANDROID__
#include <android/native_activity.h>
#include <jni.h>
#include <pthread.h>

extern const void *wnd_android_get_native_activity(void);

typedef struct {
    const ANativeActivity *activity;
    KQuickReply *result;
    int operation;
} Request;

static jclass load_service(JNIEnv *env, jobject activity) {
    jclass host = (*env)->GetObjectClass(env, activity);
    if (!host) return NULL;
    jmethodID get_loader = (*env)->GetMethodID(env, host, "getClassLoader", "()Ljava/lang/ClassLoader;");
    if (!get_loader) return NULL;
    jobject loader = (*env)->CallObjectMethod(env, activity, get_loader);
    if (!loader || (*env)->ExceptionCheck(env)) return NULL;
    jclass type = (*env)->GetObjectClass(env, loader);
    if (!type) return NULL;
    jmethodID load = (*env)->GetMethodID(env, type, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");
    if (!load) return NULL;
    jstring name = (*env)->NewStringUTF(env, "engine.AudioQuick");
    if (!name) return NULL;
    return (jclass)(*env)->CallObjectMethod(env, loader, load, name);
}

static int number(JNIEnv *env, jobject response, jclass row, const char *name, int *out, int max) {
    jfieldID field = (*env)->GetFieldID(env, row, name, "I");
    if (!field) return 0;
    int value = (*env)->GetIntField(env, response, field);
    if (value < 0 || value > max) return 0;
    *out = value;
    return 1;
}

static int read_pcm(JNIEnv *env, jobject response, jclass row, KQuickReply *result) {
    if (!number(env, response, row, "rate", &result->rate, 48000) ||
        !number(env, response, row, "count", &result->count, result->rate * 30) ||
        !result->rate || !result->count) return 0;
    jfieldID samples = (*env)->GetFieldID(env, row, "samples", "[S");
    if (!samples) return 0;
    jshortArray pcm = (jshortArray)(*env)->GetObjectField(env, response, samples);
    if (!pcm || (*env)->GetArrayLength(env, pcm) < result->count) return 0;
    int16_t *copy = malloc((size_t)result->count * sizeof(*copy));
    if (!copy) return 0;
    (*env)->GetShortArrayRegion(env, pcm, 0, result->count, copy);
    if ((*env)->ExceptionCheck(env)) {
        free(copy);
        return 0;
    }
    result->samples = copy;
    return 1;
}

static void request(JNIEnv *env, const Request *call) {
    jobject activity = call->activity->clazz;
    KQuickReply *result = call->result;
    jclass klass = load_service(env, activity);
    if (!klass || (*env)->ExceptionCheck(env)) return;
    jmethodID invoke = (*env)->GetStaticMethodID(env, klass, "request",
        "(Landroid/app/Activity;I)Lengine/AudioQuick$Reply;");
    if (!invoke) return;
    jobject response = (*env)->CallStaticObjectMethod(env, klass, invoke, activity, (jint)call->operation);
    if (!response || (*env)->ExceptionCheck(env)) return;
    jclass row = (*env)->GetObjectClass(env, response);
    if (!row || !number(env, response, row, "code", &result->code, QUICK_TILE_FAILED) ||
        result->code != QUICK_OK) return;
    if (!number(env, response, row, "state", &result->state, QUICK_FINISHING) ||
        !number(env, response, row, "error", &result->error, QUICK_TILE_FAILED) ||
        !number(env, response, row, "tile", &result->tile, 5) ||
        !number(env, response, row, "pinned", &result->pinned, 1)) {
        result->code = QUICK_INTERRUPTED;
        return;
    }
    jfieldID elapsed = (*env)->GetFieldID(env, row, "elapsed", "J");
    if (!elapsed) return;
    jlong span = (*env)->GetLongField(env, response, elapsed);
    result->elapsed = span < 0 ? 0 : span > 30000 ? 30000 : (int)span;
    if (result->state != QUICK_RESULT) return;

    jfieldID token_id = (*env)->GetFieldID(env, row, "token", "J");
    if (!token_id) return;
    jlong token = (*env)->GetLongField(env, response, token_id);
    jmethodID ack = (*env)->GetStaticMethodID(env, klass, "acknowledge", "(Landroid/app/Activity;JZ)Z");
    if (!ack) return;
    int copied = read_pcm(env, response, row, result);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    jboolean accepted = (*env)->CallStaticBooleanMethod(env, klass, ack, activity, token,
        copied ? JNI_TRUE : JNI_FALSE);
    if (!copied || !accepted || (*env)->ExceptionCheck(env)) {
        free(result->samples);
        result->samples = NULL;
        result->rate = 0;
        result->count = 0;
        result->state = copied ? QUICK_IDLE : QUICK_ERROR;
        result->error = copied ? QUICK_OK : QUICK_STORAGE;
    }
}

static void *native_worker(void *parameter) {
    Request *call = parameter;
    JavaVM *vm = call->activity->vm;
    JNIEnv *env = NULL;
    if ((*vm)->AttachCurrentThread(vm, &env, NULL) != JNI_OK || !env) return NULL;
    request(env, call);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        kquick_release(call->result);
        call->result->code = QUICK_INTERRUPTED;
    }
    (*vm)->DetachCurrentThread(vm);
    return NULL;
}

void kquick_request(int operation, KQuickReply *result) {
    *result = (KQuickReply){.code = QUICK_UNSUPPORTED};
    const ANativeActivity *activity = wnd_android_get_native_activity();
    if (!activity || !activity->clazz || !activity->vm) return;

    // JNI attachment needs an OS stack even when invoked by a Kontur task.
    Request call = {activity, result, operation};
    pthread_t worker;
    if (pthread_create(&worker, NULL, native_worker, &call) == 0)
        pthread_join(worker, NULL);
}

#else

void kquick_request(int operation, KQuickReply *result) {
    (void)operation;
    *result = (KQuickReply){.code = QUICK_UNSUPPORTED};
}
#endif
