// NativeActivity requires an installed library in lib/<abi>. Forward its entry
// point to the verified module loaded by the same Java class loader.
#include <android/asset_manager_jni.h>
#include <android/native_activity.h>
#include <dlfcn.h>
#include <sys/mman.h>
#include <unistd.h>
#include <jni.h>
#include "../../src/internal/platform/libpack.h"

static ANativeActivity_createFunc *create_activity;

JNIEXPORT jboolean JNICALL Java_engine_PackedMain_unpack(JNIEnv *env, jclass cls,
                                                         jobject manager, jint fd) {
    (void)cls;
    AAssetManager *assets = AAssetManager_fromJava(env, manager);
    if (!assets || fd < 0) return JNI_FALSE;
    AAsset *asset = AAssetManager_open(assets, "lib/runtime.so.kxz", AASSET_MODE_BUFFER);
    if (!asset) return JNI_FALSE;
    const void *packed = AAsset_getBuffer(asset);
    size_t length = AAsset_getLength64(asset);
    size_t size = ke_kxz_size(packed, length);
    int ok = 0;
    if (size && !ftruncate(fd, size)) {
        void *out = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        if (out != MAP_FAILED) {
            ok = !ke_kxz_decode(packed, length, out, size);
            munmap(out, size);
        }
    }
    AAsset_close(asset);
    return ok ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jboolean JNICALL Java_engine_PackedMain_bind(JNIEnv *env, jclass cls, jstring path) {
    (void)cls;
    const char *file = (*env)->GetStringUTFChars(env, path, NULL);
    if (!file) return JNI_FALSE;
    void *handle = dlopen(file, RTLD_NOW | RTLD_LOCAL);
    (*env)->ReleaseStringUTFChars(env, path, file);
    if (!handle) return JNI_FALSE;
    create_activity = (ANativeActivity_createFunc *)dlsym(handle, "ANativeActivity_onCreate");
    return create_activity && create_activity != ANativeActivity_onCreate;
}

__attribute__((visibility("default")))
void ANativeActivity_onCreate(ANativeActivity *activity, void *state, size_t length) {
    if (create_activity) create_activity(activity, state, length);
    else ANativeActivity_finish(activity);
}
