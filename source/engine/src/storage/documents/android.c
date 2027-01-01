#include "android.h"

#ifdef __ANDROID__
#include <android/native_activity.h>
#include <jni.h>
#include <stdlib.h>

extern const void *wnd_android_get_native_activity(void);

static jclass load_service(JNIEnv *env, jobject activity) {
    jclass activity_class = (*env)->GetObjectClass(env, activity);
    if (!activity_class) return NULL;
    jmethodID get_loader = (*env)->GetMethodID(env, activity_class, "getClassLoader",
        "()Ljava/lang/ClassLoader;");
    if (!get_loader) return NULL;
    jobject loader = (*env)->CallObjectMethod(env, activity, get_loader);
    if (!loader || (*env)->ExceptionCheck(env)) return NULL;
    jclass loader_class = (*env)->GetObjectClass(env, loader);
    if (!loader_class) return NULL;
    jmethodID load = (*env)->GetMethodID(env, loader_class, "loadClass",
        "(Ljava/lang/String;)Ljava/lang/Class;");
    if (!load) return NULL;
    jstring name = (*env)->NewStringUTF(env, "engine.Documents");
    if (!name) return NULL;
    return (jclass)(*env)->CallObjectMethod(env, loader, load, name);
}

static unsigned char *call(JNIEnv *env, jobject activity, const unsigned char *request,
        int length, int *out_length) {
    jclass service = load_service(env, activity);
    if (!service || (*env)->ExceptionCheck(env)) return NULL;
    jmethodID method = (*env)->GetStaticMethodID(env, service, "request",
        "(Landroid/app/Activity;[B)[B");
    if (!method) return NULL;
    jbyteArray input = (*env)->NewByteArray(env, length);
    if (!input) return NULL;
    (*env)->SetByteArrayRegion(env, input, 0, length, (const jbyte *)request);
    if ((*env)->ExceptionCheck(env)) return NULL;
    jbyteArray output = (jbyteArray)(*env)->CallStaticObjectMethod(env, service, method, activity, input);
    if (!output || (*env)->ExceptionCheck(env)) return NULL;
    jsize n = (*env)->GetArrayLength(env, output);
    if (n <= 0 || n > 24 * 1024 * 1024) return NULL;
    unsigned char *data = malloc((size_t)n);
    if (!data) return NULL;
    (*env)->GetByteArrayRegion(env, output, 0, n, (jbyte *)data);
    if ((*env)->ExceptionCheck(env)) {
        free(data);
        return NULL;
    }
    *out_length = n;
    return data;
}

unsigned char *ke_documents_request(const unsigned char *request, int length, int *out_length) {
    *out_length = 0;
    const ANativeActivity *activity = wnd_android_get_native_activity();
    if (!activity || !activity->vm || !activity->clazz || !request || length <= 0 ||
        length > 1024 * 1024) return NULL;
    JavaVM *vm = activity->vm;
    JNIEnv *env = NULL;
    jint status = (*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6);
    int attached = status == JNI_EDETACHED;
    if (attached && (*vm)->AttachCurrentThread(vm, &env, NULL) != JNI_OK) return NULL;
    if (!env) return NULL;
    unsigned char *data = NULL;
    if ((*env)->PushLocalFrame(env, 16) == JNI_OK) {
        data = call(env, activity->clazz, request, length, out_length);
        if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
        (*env)->PopLocalFrame(env, NULL);
    } else if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
    }
    if (attached) (*vm)->DetachCurrentThread(vm);
    return data;
}

void ke_documents_free(unsigned char *data) {
    free(data);
}
#endif
