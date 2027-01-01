#include <android/native_activity.h>
#include <jni.h>
#include <pthread.h>

extern const void *wnd_android_get_native_activity(void);

typedef struct {
    KmfResult *answer;
    const ANativeActivity *activity;
    const char *locator;
    int operation, length;
    int64_t start, duration;
    int status;
} KmfCall;

static jclass service_class(JNIEnv *env, jobject activity) {
    jclass activity_class = (*env)->GetObjectClass(env, activity);
    if (!activity_class) return NULL;
    jmethodID get_loader = (*env)->GetMethodID(env, activity_class, "getClassLoader", "()Ljava/lang/ClassLoader;");
    if (!get_loader) return NULL;
    jobject loader = (*env)->CallObjectMethod(env, activity, get_loader);
    if (!loader || (*env)->ExceptionCheck(env)) return NULL;
    jclass loader_class = (*env)->GetObjectClass(env, loader);
    if (!loader_class) return NULL;
    jmethodID load = (*env)->GetMethodID(env, loader_class, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");
    if (!load) return NULL;
    jstring name = (*env)->NewStringUTF(env, "engine.MusicFile");
    if (!name) return NULL;
    return (jclass)(*env)->CallObjectMethod(env, loader, load, name);
}

static jobject reply(JNIEnv *env, const KmfCall *call) {
    jobject activity = call->activity->clazz;
    jclass klass = service_class(env, activity);
    if (!klass || (*env)->ExceptionCheck(env)) return NULL;
    jmethodID method = (*env)->GetStaticMethodID(env, klass, "request",
        "(Landroid/app/Activity;I[BJJ)Lengine/MusicFile$Reply;");
    if (!method) return NULL;
    jbyteArray path = (*env)->NewByteArray(env, call->length);
    if (!path) return NULL;
    if (call->length) {
        (*env)->SetByteArrayRegion(env, path, 0, call->length, (const jbyte *)call->locator);
        if ((*env)->ExceptionCheck(env)) return NULL;
    }
    return (*env)->CallStaticObjectMethod(env, klass, method, activity,
        (jint)call->operation, path, (jlong)call->start, (jlong)call->duration);
}

static int read_bytes(JNIEnv *env, jobject object, jclass klass, const char *name,
        KmfResult *result, int field, int max) {
    jfieldID id = (*env)->GetFieldID(env, klass, name, "[B");
    if (!id) return KMF_DECODE;
    jbyteArray array = (jbyteArray)(*env)->GetObjectField(env, object, id);
    if (!array) return KMF_OK;
    int length = (*env)->GetArrayLength(env, array);
    if (!length) return KMF_OK;
    if (length > max) return KMF_LIMIT;
    unsigned char *data = malloc((size_t)length);
    if (!data) return KMF_LIMIT;
    (*env)->GetByteArrayRegion(env, array, 0, length, (jbyte *)data);
    if ((*env)->ExceptionCheck(env)) {
        free(data);
        return KMF_DECODE;
    }
    result->bytes[field] = (KmfBytes){data, length};
    return KMF_OK;
}

static int read_samples(JNIEnv *env, jobject object, jclass klass, KmfResult *out) {
    jfieldID rate_id = (*env)->GetFieldID(env, klass, "rate", "I");
    if (!rate_id) return KMF_DECODE;
    jfieldID count_id = (*env)->GetFieldID(env, klass, "count", "I");
    if (!count_id) return KMF_DECODE;
    jfieldID samples_id = (*env)->GetFieldID(env, klass, "samples", "[F");
    if (!samples_id) return KMF_DECODE;
    int rate = (*env)->GetIntField(env, object, rate_id);
    int count = (*env)->GetIntField(env, object, count_id);
    jfloatArray samples = (jfloatArray)(*env)->GetObjectField(env, object, samples_id);
    if (!samples || rate < 1 || rate > KMF_MAX_RATE || count < 1 || count > KMF_MAX_SAMPLES ||
        count > rate * 30 || count > (*env)->GetArrayLength(env, samples)) return KMF_DECODE;
    out->samples = malloc((size_t)count * sizeof(float));
    if (!out->samples) return KMF_LIMIT;
    (*env)->GetFloatArrayRegion(env, samples, 0, count, out->samples);
    if ((*env)->ExceptionCheck(env)) return KMF_DECODE;
    out->rate = rate;
    out->count = count;
    return KMF_OK;
}

static int read_reply(JNIEnv *env, KmfCall *call) {
    jobject object = reply(env, call);
    if (!object || (*env)->ExceptionCheck(env)) return KMF_UNAVAILABLE;
    jclass klass = (*env)->GetObjectClass(env, object);
    if (!klass) return KMF_UNAVAILABLE;
    jfieldID status_id = (*env)->GetFieldID(env, klass, "status", "I");
    if (!status_id) return KMF_UNAVAILABLE;
    int status = (*env)->GetIntField(env, object, status_id);
    if (status < KMF_OK || status > KMF_LIMIT) return KMF_DECODE;
    if (status != KMF_OK) return status;
    KmfResult *answer = call->answer;
    switch (call->operation) {
        case KMF_POLL: {
            status = read_bytes(env, object, klass, "locator", answer, KMF_LOCATION, KMF_MAX_TEXT);
            if (status != KMF_OK) return status;
            if (answer->bytes[KMF_LOCATION].length == 0) return KMF_INVALID;
            return read_bytes(env, object, klass, "title", answer, KMF_TITLE, KMF_MAX_TEXT);
        }
        case KMF_INFO: {
            jfieldID duration = (*env)->GetFieldID(env, klass, "duration", "J");
            if (!duration) return KMF_DECODE;
            answer->duration = (*env)->GetLongField(env, object, duration);
            return read_bytes(env, object, klass, "title", answer, KMF_TITLE, KMF_MAX_TEXT);
        }
        case KMF_COVER: return read_bytes(env, object, klass, "art", answer, KMF_ART, KMF_MAX_ART);
        case KMF_CLIP: return read_samples(env, object, klass, answer);
        default: return KMF_OK;
    }
}

static void *invoke(void *argument) {
    KmfCall *call = argument;
    JavaVM *vm = call->activity->vm;
    JNIEnv *env = NULL;
    if ((*vm)->AttachCurrentThread(vm, &env, NULL) != JNI_OK || !env) return NULL;
    call->status = read_reply(env, call);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        call->status = KMF_DECODE;
    }
    (*vm)->DetachCurrentThread(vm);
    return NULL;
}

int kmf_platform(KmfResult *result, int operation, const char *location,
        int length, int64_t start, int64_t duration) {
    const ANativeActivity *activity = wnd_android_get_native_activity();
    if (!activity || !activity->vm || !activity->clazz) return KMF_UNAVAILABLE;
    // ART reads the native thread's real stack boundary at attachment. A
    // language task may be running on a switched stack, so always dispatch JNI.
    KmfCall call = {result, activity, location, operation, length, start, duration, KMF_UNAVAILABLE};
    pthread_t worker;
    if (pthread_create(&worker, NULL, invoke, &call)) return KMF_UNAVAILABLE;
    pthread_join(worker, NULL);
    return call.status;
}
