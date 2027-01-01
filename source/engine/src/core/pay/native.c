#include "native.h"
#include <string.h>
#if defined(__ANDROID__)
#include "../../../platform/android/jni.h"
#include "../../../platform/window/window.h"

static ANativeActivity *kp_activity(void) {
    return (ANativeActivity *)wnd_android_get_native_activity();
}

int kp_start(int store) {
    const char *name = store == 2 ? "GOOGLE" : store == 3 ? "RUSTORE"
                                           : store == 4   ? "HUAWEI"
                                                          : NULL;
    ANativeActivity *a = kp_activity();
    return name && a && engine_android_pay(a, 0, (const unsigned char *)name, (int)strlen(name), 0, NULL, 0) >= 0;
}

int kp_call(int op, const unsigned char *arg, int length, int consume) {
    ANativeActivity *a = kp_activity();
    return a ? engine_android_pay(a, op, arg, length, consume, NULL, 0) : -1;
}

int kp_next(unsigned char *out, int capacity) {
    ANativeActivity *a = kp_activity();
    return a ? engine_android_pay(a, 5, NULL, 0, 0, (char *)out, capacity) : -1;
}
#elif defined(__EMSCRIPTEN__)
#include "web.c"
#elif defined(__APPLE__)
/* native.m */
#else
int kp_start(int store) {
    (void)store;
    return 0;
}

int kp_call(int op, const unsigned char *arg, int length, int consume) {
    (void)op;
    (void)arg;
    (void)length;
    (void)consume;
    return -1;
}

int kp_next(unsigned char *out, int capacity) {
    (void)out;
    (void)capacity;
    return -1;
}
#endif
