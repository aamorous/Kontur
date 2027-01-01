// jni.c — what a NativeActivity can only ask Java for, through JNI: the
// vibrator, the cutout, the network, the model, the battery. The window
// looper stays attached while running. Calls on other threads attach only
// for the duration of the operation when necessary.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <android/configuration.h>
#include <android/looper.h>
#include <android/native_activity.h>
#include <android/sensor.h>
/* NDK r27 uses C++ tag shorthand inside this C API. */
#ifndef __cplusplus
typedef enum AThermalStatus AThermalStatus;
typedef struct AThermalHeadroomThreshold AThermalHeadroomThreshold;
#endif
#include <android/thermal.h>
#include <dlfcn.h>
#include <jni.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "jni.h"

// The render thread can read the IME, cover height and insets several
// times per frame. Attaching for every call creates a Java Thread and
// waits for ART even when there is no new input. Keep a single attachment.
// Native pthreads have no Java caller to clear temporary JNI references,
// so each looper iteration owns a new local frame.
void engine_android_begin_turn(ANativeActivity *activity, EngineAndroidLoop *loop) {
    JavaVM *vm = activity->vm;
    JNIEnv *env = loop->env;
    if (env) {
        (*env)->PopLocalFrame(env, NULL);
    } else {
        jint status = (*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6);
        if (status == JNI_EDETACHED) {
            JavaVMAttachArgs args = { JNI_VERSION_1_6, "KonturRender", NULL };
            if ((*vm)->AttachCurrentThread(vm, &env, &args) != JNI_OK)
                return;
            loop->attached = 1;
        } else if (status != JNI_OK) {
            return;
        }
    }
    if ((*env)->PushLocalFrame(env, 64) != JNI_OK) {
        (*env)->ExceptionClear(env);
        if (loop->attached)
            (*vm)->DetachCurrentThread(vm);
        *loop = (EngineAndroidLoop){0};
        return;
    }
    loop->env = env;
}

void engine_android_end_loop(ANativeActivity *activity, EngineAndroidLoop *loop) {
    JNIEnv *env = loop->env;
    if (env)
        (*env)->PopLocalFrame(env, NULL);
    if (loop->attached)
        (*activity->vm)->DetachCurrentThread(activity->vm);
    *loop = (EngineAndroidLoop){0};
}

// Activity callbacks already run on the Java UI thread. Query the actual
// window rather than assuming that a resumed Activity owns the input focus.
int engine_android_ui_window_focus(ANativeActivity *activity) {
    JNIEnv *env = activity->env;
    if (!env || !activity->clazz || (*env)->ExceptionCheck(env))
        return 0;
    jclass cls = (*env)->GetObjectClass(env, activity->clazz);
    jmethodID method = cls ? (*env)->GetMethodID(env, cls, "hasWindowFocus", "()Z") : NULL;
    jboolean focused = method ? (*env)->CallBooleanMethod(env, activity->clazz, method) : JNI_FALSE;
    if (cls)
        (*env)->DeleteLocalRef(env, cls);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        return 0;
    }
    return focused == JNI_TRUE;
}

// Context.getSystemService("vibrator").vibrate(VibrationEffect.createOneShot(ms,
// DEFAULT_AMPLITUDE)) — VibrationEffect is Android 8+, and the APK is 10+.
void engine_android_vibrate(ANativeActivity *activity, int ms) {
    if (!activity || ms < 0 || ms > 60000)
        return;
    JavaVM *vm = activity->vm;
    JNIEnv *env = 0;
    int attached = 0;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) {
        if ((*vm)->AttachCurrentThread(vm, &env, 0) != JNI_OK)
            return;
        attached = 1;
    }
    if ((*env)->PushLocalFrame(env, 16) < 0) {
        if ((*env)->ExceptionCheck(env))
            (*env)->ExceptionClear(env);
        if (attached)
            (*vm)->DetachCurrentThread(vm);
        return;
    }
    jclass context_class = (*env)->GetObjectClass(env, activity->clazz);
    jmethodID get_service = context_class ? (*env)->GetMethodID(env, context_class, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;") : 0;
    jstring name = get_service ? (*env)->NewStringUTF(env, "vibrator") : 0;
    jobject vibrator = name ? (*env)->CallObjectMethod(env, activity->clazz, get_service, name) : 0;
    if (vibrator && !(*env)->ExceptionCheck(env)) {
        jclass cls = (*env)->GetObjectClass(env, vibrator);
        if (ms == 0) {
            jmethodID cancel = (*env)->GetMethodID(env, cls, "cancel", "()V");
            if (cancel)
                (*env)->CallVoidMethod(env, vibrator, cancel);
        } else {
            jclass effect_class = (*env)->FindClass(env, "android/os/VibrationEffect");
            if (!effect_class) { // Android 24/25: the long-duration overload.
                if ((*env)->ExceptionCheck(env))
                    (*env)->ExceptionClear(env);
                jmethodID legacy = (*env)->GetMethodID(env, cls, "vibrate", "(J)V");
                if (legacy)
                    (*env)->CallVoidMethod(env, vibrator, legacy, (jlong)ms);
            } else {
                jmethodID one_shot = (*env)->GetStaticMethodID(env, effect_class, "createOneShot", "(JI)Landroid/os/VibrationEffect;");
                jobject effect = one_shot ? (*env)->CallStaticObjectMethod(env, effect_class, one_shot, (jlong)ms, (jint)-1) : 0;
                jmethodID vibrate = effect && !(*env)->ExceptionCheck(env) ? (*env)->GetMethodID(env, cls, "vibrate", "(Landroid/os/VibrationEffect;)V") : 0;
                if (vibrate)
                    (*env)->CallVoidMethod(env, vibrator, vibrate, effect);
            }
        }
    }
    if ((*env)->ExceptionCheck(env))
        (*env)->ExceptionClear(env);
    (*env)->PopLocalFrame(env, 0);
    if (attached)
        (*vm)->DetachCurrentThread(vm);
}

// The display cutout's safe insets (the camera hole or notch), window pixels:
// top, right, bottom, left — the window reaches under the cutout
// (res/values/styles.xml, shortEdges). 1 when known (zeros: no cutout), 0
// while the window isn't laid out yet (ask again later).
// Activity.getWindow().getDecorView().getRootWindowInsets().getDisplayCutout()
int engine_android_safe_area(ANativeActivity *activity, int *out) {
    JavaVM *vm = activity->vm;
    JNIEnv *env = 0;
    int attached = 0, known = 0;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) {
        if ((*vm)->AttachCurrentThread(vm, &env, 0) != JNI_OK)
            return 0;
        attached = 1;
    }
    out[0] = out[1] = out[2] = out[3] = 0;
    jobject act = activity->clazz;
    jclass act_class = (*env)->GetObjectClass(env, act);
    jobject window = (*env)->CallObjectMethod(env, act, (*env)->GetMethodID(env, act_class, "getWindow", "()Landroid/view/Window;"));
    if (window && !(*env)->ExceptionCheck(env)) {
        jclass window_class = (*env)->GetObjectClass(env, window);
        jobject decor = (*env)->CallObjectMethod(env, window, (*env)->GetMethodID(env, window_class, "getDecorView", "()Landroid/view/View;"));
        if (decor && !(*env)->ExceptionCheck(env)) {
            jclass view_class = (*env)->GetObjectClass(env, decor);
            jobject insets = (*env)->CallObjectMethod(env, decor, (*env)->GetMethodID(env, view_class, "getRootWindowInsets", "()Landroid/view/WindowInsets;"));
            if (insets && !(*env)->ExceptionCheck(env)) {
                known = 1;
                jclass insets_class = (*env)->GetObjectClass(env, insets);
                jobject cutout = (*env)->CallObjectMethod(env, insets, (*env)->GetMethodID(env, insets_class, "getDisplayCutout", "()Landroid/view/DisplayCutout;"));
                if (cutout && !(*env)->ExceptionCheck(env)) {
                    jclass cutout_class = (*env)->GetObjectClass(env, cutout);
                    const char *names[4] = {"getSafeInsetTop", "getSafeInsetRight", "getSafeInsetBottom", "getSafeInsetLeft"};
                    for (int i = 0; i < 4; i++)
                        out[i] = (*env)->CallIntMethod(env, cutout, (*env)->GetMethodID(env, cutout_class, names[i], "()I"));
                }
            }
        }
    }
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        known = 0;
    }
    if (attached)
        (*vm)->DetachCurrentThread(vm);
    return known;
}

// The JNIEnv for this thread, attached to the VM if it wasn't (then
// *attached = 1: detach after).
static JNIEnv *engine_env(ANativeActivity *activity, int *attached) {
    JavaVM *vm = activity->vm;
    JNIEnv *env = 0;
    *attached = 0;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) == JNI_OK)
        return env;
    if ((*vm)->AttachCurrentThread(vm, &env, 0) != JNI_OK)
        return 0;
    *attached = 1;
    return env;
}

static void engine_env_done(ANativeActivity *activity, JNIEnv *env, int attached) {
    if ((*env)->ExceptionCheck(env))
        (*env)->ExceptionClear(env);
    if (attached)
        (*activity->vm)->DetachCurrentThread(activity->vm);
}

// Context.getSystemService(name), or 0.
static jobject engine_service(JNIEnv *env, ANativeActivity *activity, const char *name) {
    jobject context = activity->clazz;
    jclass context_class = (*env)->GetObjectClass(env, context);
    jmethodID get_service = (*env)->GetMethodID(env, context_class, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;");
    jstring jname = (*env)->NewStringUTF(env, name);
    jobject service = (*env)->CallObjectMethod(env, context, get_service, jname);
    (*env)->DeleteLocalRef(env, jname);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        return 0;
    }
    return service;
}

// engine:system's system.online: ConnectivityManager.getActiveNetwork() != null
// (Android 6+; needs ACCESS_NETWORK_STATE, AndroidManifest.xml). 1, 0, or -1
// when it can't ask.
int engine_android_online(ANativeActivity *activity) {
    int attached, result = -1;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return -1;
    jobject cm = engine_service(env, activity, "connectivity");
    if (cm) {
        jclass cm_class = (*env)->GetObjectClass(env, cm);
        jmethodID active = (*env)->GetMethodID(env, cm_class, "getActiveNetwork", "()Landroid/net/Network;");
        jobject network = active ? (*env)->CallObjectMethod(env, cm, active) : 0;
        if (!(*env)->ExceptionCheck(env))
            result = network ? 1 : 0;
    }
    engine_env_done(activity, env, attached);
    return result;
}

// Build.MANUFACTURER + " " + Build.MODEL ("Google Pixel 7") into buf; its length.
int engine_android_model(ANativeActivity *activity, char *buf, int size) {
    int attached, n = 0;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env || size <= 0)
        return 0;
    jclass build = (*env)->FindClass(env, "android/os/Build");
    const char *fields[2] = {"MANUFACTURER", "MODEL"};
    for (int i = 0; build && i < 2; i++) {
        jfieldID id = (*env)->GetStaticFieldID(env, build, fields[i], "Ljava/lang/String;");
        if (!id || (*env)->ExceptionCheck(env))
            break;
        jstring s = (jstring)(*env)->GetStaticObjectField(env, build, id);
        if (!s)
            continue;
        const char *chars = (*env)->GetStringUTFChars(env, s, 0);
        if (chars) {
            if (n > 0 && n < size)
                buf[n++] = ' ';
            for (const char *c = chars; *c && n < size; c++)
                buf[n++] = *c;
            (*env)->ReleaseStringUTFChars(env, s, chars);
        }
        (*env)->DeleteLocalRef(env, s);
    }
    engine_env_done(activity, env, attached);
    return n;
}

// BatteryManager.getIntProperty(BATTERY_PROPERTY_CAPACITY) and isCharging()
// (Android 6+). 1 when known.
int engine_android_battery(ANativeActivity *activity, float *level, int *charging) {
    int attached, known = 0;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return 0;
    jobject bm = engine_service(env, activity, "batterymanager");
    if (bm) {
        jclass bm_class = (*env)->GetObjectClass(env, bm);
        jmethodID get_int = (*env)->GetMethodID(env, bm_class, "getIntProperty", "(I)I");
        jmethodID is_charging = (*env)->GetMethodID(env, bm_class, "isCharging", "()Z");
        if (get_int && is_charging && !(*env)->ExceptionCheck(env)) {
            jint percent = (*env)->CallIntMethod(env, bm, get_int, 4); // BATTERY_PROPERTY_CAPACITY
            jboolean ch = (*env)->CallBooleanMethod(env, bm, is_charging);
            if (!(*env)->ExceptionCheck(env) && percent >= 0 && percent <= 100) {
                *level = percent / 100.0f;
                *charging = ch ? 1 : 0;
                known = 1;
            }
        }
    }
    engine_env_done(activity, env, attached);
    return known;
}

// ---------------------------------------------------------------------------
// Typing: engine.TextBox (TextBox.java, in the APK's classes.dex) holds an
// invisible EditText that takes the keyboard. Its class comes from the
// activity's class loader (FindClass on this thread sees only Android's).
// Text crosses as UTF-16 both ways, converted here: JNI's own "UTF" is a
// modified UTF-8 that mangles emoji.
// ---------------------------------------------------------------------------

static jclass engine_class(JNIEnv *env, ANativeActivity *activity, const char *class_name, jclass *cache);

extern void ke_notify_update(void);

static void engine_text_changed(JNIEnv *env, jclass cls) {
    (void)env;
    (void)cls;
    ke_notify_update();
}

static jclass engine_text_class(JNIEnv *env, ANativeActivity *activity) {
    static jclass cls = 0;
    static int registered;
    jclass result = engine_class(env, activity, "engine.TextBox", &cls);
    if (result && !registered) {
        /* NativeActivity dlopen does not register the library with Java's
           class loader. Bind the wake callback explicitly before making a Field. */
        union {
            void *data;
            void (*function)(JNIEnv *, jclass);
        } callback;

        callback.function = engine_text_changed;
        JNINativeMethod method = {"nativeChanged", "()V", callback.data};
        if ((*env)->RegisterNatives(env, result, &method, 1) != JNI_OK)
            return 0;
        registered = 1;
    }
    return result;
}

// One of the APK's own classes (classes.dex), kept in *cache once found.
static jclass engine_class(JNIEnv *env, ANativeActivity *activity, const char *class_name, jclass *cache) {
    if (*cache)
        return *cache;
    jobject act = activity->clazz;
    jclass act_class = (*env)->GetObjectClass(env, act);
    jobject loader = (*env)->CallObjectMethod(env, act, (*env)->GetMethodID(env, act_class, "getClassLoader", "()Ljava/lang/ClassLoader;"));
    if (!loader || (*env)->ExceptionCheck(env))
        return 0;
    jclass loader_class = (*env)->GetObjectClass(env, loader);
    jmethodID load = (*env)->GetMethodID(env, loader_class, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");
    jstring name = (*env)->NewStringUTF(env, class_name);
    jobject c = (*env)->CallObjectMethod(env, loader, load, name);
    (*env)->DeleteLocalRef(env, name);
    if (!c || (*env)->ExceptionCheck(env))
        return 0;
    *cache = (jclass)(*env)->NewGlobalRef(env, c);
    return *cache;
}

static jmethodID engine_android_method(JNIEnv *env, jobject instance, const char *name, const char *signature) {
    if (!instance || (*env)->ExceptionCheck(env))
        return 0;
    jclass type = (*env)->GetObjectClass(env, instance);
    return type ? (*env)->GetMethodID(env, type, name, signature) : 0;
}

static jstring engine_jstring(JNIEnv *env, const unsigned char *s, int len);

static jobject engine_android_uri(JNIEnv *env, const char *text) {
    jclass type = (*env)->FindClass(env, "android/net/Uri");
    jmethodID parse = type ? (*env)->GetStaticMethodID(env, type, "parse", "(Ljava/lang/String;)Landroid/net/Uri;") : 0;
    jstring value = parse ? engine_jstring(env, (const unsigned char *)text, (int)strlen(text)) : 0;
    return value ? (*env)->CallStaticObjectMethod(env, type, parse, value) : 0;
}

static int engine_android_start_intent(JNIEnv *env, ANativeActivity *activity, jobject intent) {
    if (!intent)
        return 0;
    jmethodID start = engine_android_method(env, activity->clazz, "startActivity", "(Landroid/content/Intent;)V");
    if (!start)
        return 0;
    (*env)->CallVoidMethod(env, activity->clazz, start, intent);
    return !(*env)->ExceptionCheck(env);
}

static int engine_android_start_action(JNIEnv *env, ANativeActivity *activity, const char *action, const char *url) {
    jclass intent = (*env)->FindClass(env, "android/content/Intent");
    jmethodID constructor = intent ? (*env)->GetMethodID(env, intent, "<init>", "(Ljava/lang/String;Landroid/net/Uri;)V") : 0;
    jstring name = constructor ? (*env)->NewStringUTF(env, action) : 0;
    jobject uri = name && url && !(*env)->ExceptionCheck(env) ? engine_android_uri(env, url) : 0;
    if (!name || (url && !uri) || (*env)->ExceptionCheck(env))
        return 0;
    return engine_android_start_intent(env, activity, (*env)->NewObject(env, intent, constructor, name, uri));
}

int engine_android_open_https(ANativeActivity *activity, const char *url, int size) {
    if (!activity || !activity->vm || !activity->clazz || !url || size <= 0 || size > 8192)
        return 0;
    int attached, opened = 0;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return 0;
    if ((*env)->PushLocalFrame(env, 16) < 0) {
        engine_env_done(activity, env, attached);
        return 0;
    }

    // Preserve an app's custom handler and the default engine.Device behavior.
    jclass main = (*env)->GetObjectClass(env, activity->clazz);
    jmethodID custom = main ? (*env)->GetMethodID(env, main, "requestOpenUrl", "(Ljava/lang/String;)V") : 0;
    if (custom) {
        jstring text = (*env)->NewStringUTF(env, url);
        if (text) {
            (*env)->CallVoidMethod(env, activity->clazz, custom, text);
            opened = !(*env)->ExceptionCheck(env);
        }
    } else {
        if ((*env)->ExceptionCheck(env))
            (*env)->ExceptionClear(env);
        static jclass cached;
        jclass device = engine_class(env, activity, "engine.Device", &cached);
        jmethodID method = device ? (*env)->GetStaticMethodID(env, device, "openHttps", "(Landroid/app/Activity;[B)Z") : 0;
        jbyteArray text = method ? (*env)->NewByteArray(env, size) : 0;
        if (text) {
            (*env)->SetByteArrayRegion(env, text, 0, size, (const jbyte *)url);
            if (!(*env)->ExceptionCheck(env))
                opened = (*env)->CallStaticBooleanMethod(env, device, method, activity->clazz, text);
            if ((*env)->ExceptionCheck(env))
                opened = 0;
        }
        if (!device) {
            if ((*env)->ExceptionCheck(env))
                (*env)->ExceptionClear(env);
            opened = engine_android_start_action(env, activity, "android.intent.action.VIEW", url);
        }
    }

    (*env)->PopLocalFrame(env, 0);
    engine_env_done(activity, env, attached);
    return opened;
}

static JNIEnv *engine_android_begin_service(ANativeActivity *activity, int *attached) {
    if (!activity)
        return 0;
    JNIEnv *env = engine_env(activity, attached);
    if (!env)
        return 0;
    if ((*env)->PushLocalFrame(env, 16) == JNI_OK)
        return env;
    engine_env_done(activity, env, *attached);
    return 0;
}

static void engine_android_end_service(ANativeActivity *activity, JNIEnv *env, int attached) {
    (*env)->PopLocalFrame(env, 0);
    engine_env_done(activity, env, attached);
}

int engine_android_glyph(ANativeActivity *activity, int code, int side, unsigned char *rgba, int capacity) {
    if (!rgba || side < 8 || side > 128 || capacity < side * side * 4)
        return 0;
    int attached, result = 0;
    JNIEnv *env = engine_android_begin_service(activity, &attached);
    if (!env)
        return 0;
    static jclass cached;
    jclass cls = engine_class(env, activity, "engine.Device", &cached);
    jmethodID method = cls ? (*env)->GetStaticMethodID(env, cls, "glyph", "(II)[I") : NULL;
    jintArray pixels = method ? (*env)->CallStaticObjectMethod(env, cls, method, code, side) : NULL;
    if (!(*env)->ExceptionCheck(env) && pixels && (*env)->GetArrayLength(env, pixels) == side * side) {
        jint *argb = (*env)->GetIntArrayElements(env, pixels, NULL);
        if (argb) {
            for (int i = 0; i < side * side; ++i) {
                uint32_t color = (uint32_t)argb[i];
                unsigned char *p = rgba + 4 * i;
                p[0] = (unsigned char)(color >> 16);
                p[1] = (unsigned char)(color >> 8);
                p[2] = (unsigned char)color;
                p[3] = (unsigned char)(color >> 24);
                if (p[3] && !result) result = 1;
                if (p[3] > 32 && (p[0] != p[1] || p[0] != p[2])) result = 2;
            }
            (*env)->ReleaseIntArrayElements(env, pixels, argb, JNI_ABORT);
        }
    }
    engine_android_end_service(activity, env, attached);
    return result;
}

int engine_android_open_downloads(ANativeActivity *activity) {
    int attached;
    JNIEnv *env = engine_android_begin_service(activity, &attached);
    if (!env)
        return 0;
    int opened = engine_android_start_action(env, activity, "android.intent.action.VIEW_DOWNLOADS", 0);
    engine_android_end_service(activity, env, attached);
    return opened;
}

int engine_android_launch_package(ANativeActivity *activity, const char *name) {
    if (!name || !name[0])
        return 0;
    int attached;
    JNIEnv *env = engine_android_begin_service(activity, &attached);
    if (!env)
        return 0;
    jmethodID get_pm = engine_android_method(env, activity->clazz, "getPackageManager", "()Landroid/content/pm/PackageManager;");
    jobject pm = get_pm ? (*env)->CallObjectMethod(env, activity->clazz, get_pm) : 0;
    jmethodID launch = engine_android_method(env, pm, "getLaunchIntentForPackage", "(Ljava/lang/String;)Landroid/content/Intent;");
    jstring pkg = launch ? (*env)->NewStringUTF(env, name) : 0;
    jobject intent = pkg ? (*env)->CallObjectMethod(env, pm, launch, pkg) : 0;
    int opened = engine_android_start_intent(env, activity, intent);
    engine_android_end_service(activity, env, attached);
    return opened;
}

// Install observers once. Geometry is pushed to the runtime when Android's
// window insets/layout change, rather than queried through JNI every frame.
void engine_android_watch_screen(ANativeActivity *activity) {
    if (!activity)
        return;
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    if ((*env)->PushLocalFrame(env, 16) < 0) {
        engine_env_done(activity, env, attached);
        return;
    }
    static jclass cached;
    jclass cls = engine_class(env, activity, "engine.Device", &cached);
    jmethodID method = cls ? (*env)->GetStaticMethodID(env, cls, "watchScreen", "(Landroid/app/Activity;)V") : 0;
    if (method)
        (*env)->CallStaticVoidMethod(env, cls, method, activity->clazz);
    (*env)->PopLocalFrame(env, 0);
    engine_env_done(activity, env, attached);
}

void engine_android_window_palette(ANativeActivity *activity, unsigned background, unsigned navigation) {
    if (!activity)
        return;
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    if ((*env)->PushLocalFrame(env, 16) < 0) {
        engine_env_done(activity, env, attached);
        return;
    }
    static jclass cached;
    jclass cls = engine_class(env, activity, "engine.Device", &cached);
    jmethodID method = cls ? (*env)->GetStaticMethodID(env, cls, "setWindowPalette", "(Landroid/app/Activity;II)V") : 0;
    if (method)
        (*env)->CallStaticVoidMethod(env, cls, method, activity->clazz, (jint)background, (jint)navigation);
    (*env)->PopLocalFrame(env, 0);
    engine_env_done(activity, env, attached);
}

void engine_android_system_bar_icons(ANativeActivity *activity, int dark_status, int dark_navigation) {
    int attached;
    JNIEnv *env = engine_android_begin_service(activity, &attached);
    if (!env)
        return;
    static jclass cached;
    jclass cls = engine_class(env, activity, "engine.Device", &cached);
    jmethodID method = cls ? (*env)->GetStaticMethodID(env, cls, "setSystemBarIcons", "(Landroid/app/Activity;ZZ)V") : 0;
    if (method)
        (*env)->CallStaticVoidMethod(env, cls, method, activity->clazz, (jboolean)dark_status, (jboolean)dark_navigation);
    engine_android_end_service(activity, env, attached);
}

// Only the app's thread reads actions. Android's UI thread queues ids and never
// enters an application callback. The Activity epoch rejects delayed actions.
enum { ACCESSIBILITY_ACTIONS = 16, ACCESSIBILITY_FIELDS = 8, ACCESSIBILITY_NODES = 256 };
static pthread_mutex_t accessibility_lock = PTHREAD_MUTEX_INITIALIZER;
static struct {
    ANativeActivity *activity;
    int64_t epoch;
    int32_t context;
    int32_t ids[ACCESSIBILITY_ACTIONS];
    int32_t enabled[ACCESSIBILITY_NODES];
    unsigned enabled_count;
    unsigned head, size;
} accessibility;
static int accessibility_pending;

static void engine_accessibility_clear(void) {
    accessibility.head = accessibility.size = 0;
    __atomic_store_n(&accessibility_pending, 0, __ATOMIC_RELEASE);
}

int engine_android_accessibility_pending(void) {
    return __atomic_load_n(&accessibility_pending, __ATOMIC_ACQUIRE);
}

static int engine_accessibility_enabled(int32_t id) {
    for (unsigned i = 0; i < accessibility.enabled_count; ++i) {
        if (accessibility.enabled[i] == id)
            return 1;
    }
    return 0;
}

int engine_android_take_accessibility_click(int32_t *id, int32_t *context) {
    if (!engine_android_accessibility_pending())
        return 0;
    pthread_mutex_lock(&accessibility_lock);
    int ready = 0;
    while (accessibility.size > 0 && !ready) {
        int32_t candidate = accessibility.ids[accessibility.head];
        accessibility.head = (accessibility.head + 1) % ACCESSIBILITY_ACTIONS;
        accessibility.size--;
        if (engine_accessibility_enabled(candidate)) {
            *id = candidate;
            *context = accessibility.context;
            ready = 1;
        }
    }
    if (accessibility.size == 0)
        __atomic_store_n(&accessibility_pending, 0, __ATOMIC_RELEASE);
    pthread_mutex_unlock(&accessibility_lock);
    return ready;
}

JNIEXPORT jboolean JNICALL Java_engine_CanvasAccessibility_nativeClick(JNIEnv *env, jclass cls,
        jlong epoch, jint context, jint id) {
    (void)env;
    (void)cls;
    pthread_mutex_lock(&accessibility_lock);
    int accepted = epoch == accessibility.epoch && context == accessibility.context &&
        accessibility.size < ACCESSIBILITY_ACTIONS && engine_accessibility_enabled(id);
    if (accepted) {
        accessibility.ids[(accessibility.head + accessibility.size) % ACCESSIBILITY_ACTIONS] = id;
        accessibility.size++;
        __atomic_store_n(&accessibility_pending, 1, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&accessibility_lock);
    return (jboolean)accepted;
}

JNIEXPORT void JNICALL Java_engine_CanvasAccessibility_nativeClear(JNIEnv *env, jclass cls, jlong epoch) {
    (void)env;
    (void)cls;
    pthread_mutex_lock(&accessibility_lock);
    if (epoch == accessibility.epoch)
        engine_accessibility_clear();
    pthread_mutex_unlock(&accessibility_lock);
}

static jclass engine_accessibility_class(JNIEnv *env, ANativeActivity *activity) {
    static jclass cached;
    return engine_class(env, activity, "engine.CanvasAccessibility", &cached);
}

void engine_android_publish_accessibility(ANativeActivity *activity, int context, int width, int height,
        const int32_t *records, int count, const unsigned char *labels, int labels_len) {
    if (!activity || count < 0 || count > ACCESSIBILITY_NODES || labels_len < 0 || labels_len > 65536 ||
        (count > 0 && !records) || (labels_len > 0 && !labels))
        return;
    pthread_mutex_lock(&accessibility_lock);
    if (accessibility.activity != activity) {
        accessibility.activity = activity;
        accessibility.epoch++;
        engine_accessibility_clear();
    }
    if (accessibility.context != context || count == 0)
        engine_accessibility_clear();
    accessibility.context = context;
    accessibility.enabled_count = 0;
    for (int i = 0; i < count; ++i) {
        const int32_t *record = &records[i * ACCESSIBILITY_FIELDS];
        if (record[0] > 0 && (record[5] & 1))
            accessibility.enabled[accessibility.enabled_count++] = record[0];
    }
    jlong epoch = accessibility.epoch;
    pthread_mutex_unlock(&accessibility_lock);

    int attached;
    JNIEnv *env = engine_android_begin_service(activity, &attached);
    if (!env)
        return;
    jclass cls = engine_accessibility_class(env, activity);
    jmethodID method = cls ? (*env)->GetStaticMethodID(env, cls, "publish", "(Landroid/app/Activity;JIII[I[B)V") : 0;
    if (method) {
        jintArray fields = (*env)->NewIntArray(env, count * ACCESSIBILITY_FIELDS);
        if (fields) {
            jbyteArray strings = (*env)->NewByteArray(env, labels_len);
            if (strings) {
                if (count)
                    (*env)->SetIntArrayRegion(env, fields, 0, count * ACCESSIBILITY_FIELDS, (const jint *)records);
                if (labels_len && !(*env)->ExceptionCheck(env))
                    (*env)->SetByteArrayRegion(env, strings, 0, labels_len, (const jbyte *)labels);
                if (!(*env)->ExceptionCheck(env))
                    (*env)->CallStaticVoidMethod(env, cls, method, activity->clazz, epoch,
                        (jint)context, (jint)width, (jint)height, fields, strings);
            }
        }
    }
    engine_android_end_service(activity, env, attached);
}

static void engine_accessibility_release(ANativeActivity *activity) {
    pthread_mutex_lock(&accessibility_lock);
    int owned = activity && accessibility.activity == activity;
    jlong epoch = accessibility.epoch;
    if (owned) {
        accessibility.activity = NULL;
        accessibility.epoch++;
        accessibility.enabled_count = 0;
        engine_accessibility_clear();
    }
    pthread_mutex_unlock(&accessibility_lock);
    if (!owned)
        return;
    int attached;
    JNIEnv *env = engine_android_begin_service(activity, &attached);
    if (!env)
        return;
    jclass cls = engine_accessibility_class(env, activity);
    jmethodID method = cls ? (*env)->GetStaticMethodID(env, cls, "release", "(Landroid/app/Activity;J)V") : 0;
    if (method)
        (*env)->CallStaticVoidMethod(env, cls, method, activity->clazz, epoch);
    engine_android_end_service(activity, env, attached);
}

// UTF-8 -> a Java string.
static jstring engine_jstring(JNIEnv *env, const unsigned char *s, int len) {
    if (len < 0 || (!s && len != 0))
        return NULL;
    // A UTF-8 byte contributes at most one UTF-16 unit. Allocate for
    // the whole field so Java and the renderer use the same offsets.
    jchar local[512];
    jchar *buf = len <= (int)(sizeof local / sizeof *local) ? local : malloc((size_t)len * sizeof *buf);
    if (!buf)
        return NULL;
    buf[0] = 0;
    int n = 0;
    for (int i = 0; i < len;) {
        unsigned c = s[i], cp, k = c >= 0xF0 ? 4 : c >= 0xE0 ? 3
                                               : c >= 0xC0   ? 2
                                                             : 1;
        if ((int)k > len - i)
            break;
        cp = k == 1 ? c : k == 2 ? c & 0x1F
                      : k == 3   ? c & 0x0F
                                 : c & 0x07;
        for (unsigned j = 1; j < k; j++)
            cp = (cp << 6) | (s[i + j] & 0x3F);
        i += k;
        if (cp >= 0x10000) {
            cp -= 0x10000;
            buf[n++] = (jchar)(0xD800 + (cp >> 10));
            buf[n++] = (jchar)(0xDC00 + (cp & 0x3FF));
        } else {
            buf[n++] = (jchar)cp;
        }
    }
    jstring result = (*env)->NewString(env, buf, n);
    if (buf != local)
        free(buf);
    return result;
}

// A Java string from `from` (UTF-16 units) on -> UTF-8 into buf (cut to fit,
// never mid-character); its length, or -1 if the buffer cannot be acquired.
static int engine_utf8(JNIEnv *env, jstring s, int from, char *buf, int size) {
    if (!buf || size <= 0)
        return -1;
    buf[0] = 0;
    if (!s || from < 0)
        return -1;
    const jchar *u = (*env)->GetStringChars(env, s, 0);
    if (!u)
        return -1;
    int len = (*env)->GetStringLength(env, s), n = 0;
    for (int i = from; i < len;) {
        unsigned cp = u[i++];
        if (cp >= 0xD800 && cp < 0xDC00) {
            if (i < len && u[i] >= 0xDC00 && u[i] <= 0xDFFF)
                cp = 0x10000 + ((cp - 0xD800) << 10) + (u[i++] - 0xDC00);
            else
                cp = 0xFFFD;
        } else if (cp >= 0xDC00 && cp <= 0xDFFF) {
            cp = 0xFFFD;
        }
        int k = cp < 0x80 ? 1 : cp < 0x800 ? 2
                            : cp < 0x10000 ? 3
                                           : 4;
        if (k >= size - n)
            break;
        if (k == 1)
            buf[n++] = (char)cp;
        else if (k == 2) {
            buf[n++] = (char)(0xC0 | (cp >> 6));
            buf[n++] = (char)(0x80 | (cp & 0x3F));
        } else if (k == 3) {
            buf[n++] = (char)(0xE0 | (cp >> 12));
            buf[n++] = (char)(0x80 | ((cp >> 6) & 0x3F));
            buf[n++] = (char)(0x80 | (cp & 0x3F));
        } else {
            buf[n++] = (char)(0xF0 | (cp >> 18));
            buf[n++] = (char)(0x80 | ((cp >> 12) & 0x3F));
            buf[n++] = (char)(0x80 | ((cp >> 6) & 0x3F));
            buf[n++] = (char)(0x80 | (cp & 0x3F));
        }
    }
    buf[n] = 0;
    (*env)->ReleaseStringChars(env, s, u);
    return n;
}

int engine_android_download_directory(ANativeActivity *activity, char *path, int capacity) {
    if (!path || capacity <= 0)
        return 0;
    path[0] = 0;
    int attached;
    JNIEnv *env = engine_android_begin_service(activity, &attached);
    if (!env)
        return 0;
    jmethodID get_dir = engine_android_method(env, activity->clazz, "getExternalFilesDir", "(Ljava/lang/String;)Ljava/io/File;");
    jstring downloads = get_dir ? (*env)->NewStringUTF(env, "Download") : 0;
    jobject dir = downloads ? (*env)->CallObjectMethod(env, activity->clazz, get_dir, downloads) : 0;
    jmethodID get_path = engine_android_method(env, dir, "getAbsolutePath", "()Ljava/lang/String;");
    jstring value = get_path ? (*env)->CallObjectMethod(env, dir, get_path) : 0;
    int length = value && !(*env)->ExceptionCheck(env) ? engine_utf8(env, value, 0, path, capacity) : 0;
    engine_android_end_service(activity, env, attached);
    return length > 0 && length < capacity - 1;
}

int64_t engine_android_download(ANativeActivity *activity, const char *url, const char *filename) {
    if (!url || strncmp(url, "https://", 8) || !filename || !filename[0] ||
        strchr(filename, '/') || strchr(filename, '\\') || !strcmp(filename, ".") || !strcmp(filename, ".."))
        return 0;
    int attached;
    JNIEnv *env = engine_android_begin_service(activity, &attached);
    if (!env)
        return 0;
    jlong id = 0;
    jobject manager = engine_service(env, activity, "download");
    jmethodID enqueue = engine_android_method(env, manager, "enqueue", "(Landroid/app/DownloadManager$Request;)J");
    jclass request_class = enqueue ? (*env)->FindClass(env, "android/app/DownloadManager$Request") : 0;
    jmethodID construct = request_class ? (*env)->GetMethodID(env, request_class, "<init>", "(Landroid/net/Uri;)V") : 0;
    jobject uri = construct ? engine_android_uri(env, url) : 0;
    jobject request = uri && !(*env)->ExceptionCheck(env) ? (*env)->NewObject(env, request_class, construct, uri) : 0;
    jmethodID destination = engine_android_method(env, request, "setDestinationInExternalFilesDir",
        "(Landroid/content/Context;Ljava/lang/String;Ljava/lang/String;)Landroid/app/DownloadManager$Request;");
    jstring directory = destination ? (*env)->NewStringUTF(env, "Download") : 0;
    jstring name = directory ? (*env)->NewStringUTF(env, filename) : 0;
    if (name && !(*env)->ExceptionCheck(env)) {
        (*env)->CallObjectMethod(env, request, destination, activity->clazz, directory, name);
        if (!(*env)->ExceptionCheck(env))
            id = (*env)->CallLongMethod(env, manager, enqueue, request);
    }
    if ((*env)->ExceptionCheck(env))
        id = 0;
    engine_android_end_service(activity, env, attached);
    return id;
}

int engine_android_download_status(ANativeActivity *activity, int64_t download_id) {
    int attached, status = -1;
    JNIEnv *env = engine_android_begin_service(activity, &attached);
    if (!env)
        return -1;
    jobject manager = engine_service(env, activity, "download");
    jmethodID query = engine_android_method(env, manager, "query", "(Landroid/app/DownloadManager$Query;)Landroid/database/Cursor;");
    jclass type = query ? (*env)->FindClass(env, "android/app/DownloadManager$Query") : 0;
    jmethodID ctor = type ? (*env)->GetMethodID(env, type, "<init>", "()V") : 0;
    jobject spec = ctor ? (*env)->NewObject(env, type, ctor) : 0;
    jmethodID filter = engine_android_method(env, spec, "setFilterById", "([J)Landroid/app/DownloadManager$Query;");
    jlongArray ids = filter ? (*env)->NewLongArray(env, 1) : 0;
    jobject cursor = 0;
    if (ids) {
        jlong id = download_id;
        (*env)->SetLongArrayRegion(env, ids, 0, 1, &id);
        if (!(*env)->ExceptionCheck(env))
            (*env)->CallObjectMethod(env, spec, filter, ids);
        if (!(*env)->ExceptionCheck(env))
            cursor = (*env)->CallObjectMethod(env, manager, query, spec);
    }
    if (cursor && !(*env)->ExceptionCheck(env)) {
        jmethodID close_cursor = engine_android_method(env, cursor, "close", "()V");
        jmethodID first = engine_android_method(env, cursor, "moveToFirst", "()Z");
        jmethodID column = engine_android_method(env, cursor, "getColumnIndex", "(Ljava/lang/String;)I");
        jmethodID value = engine_android_method(env, cursor, "getInt", "(I)I");
        jstring key = value ? (*env)->NewStringUTF(env, "status") : 0;
        if (first && column && key && (*env)->CallBooleanMethod(env, cursor, first) && !(*env)->ExceptionCheck(env)) {
            jint index = (*env)->CallIntMethod(env, cursor, column, key);
            if (index >= 0 && !(*env)->ExceptionCheck(env)) {
                jint raw = (*env)->CallIntMethod(env, cursor, value, index);
                if (!(*env)->ExceptionCheck(env))
                    status = raw == 8 ? 1 : raw == 16 ? -1 : 0;
            }
        }
        if ((*env)->ExceptionCheck(env))
            (*env)->ExceptionClear(env);
        if (close_cursor)
            (*env)->CallVoidMethod(env, cursor, close_cursor);
    }
    engine_android_end_service(activity, env, attached);
    return status;
}

static int engine_android_memory_info(ANativeActivity *activity, int64_t *memory) {
    int low = 0;
    int attached;
    JNIEnv *env = engine_android_begin_service(activity, &attached);
    if (!env)
        return 0;
    jobject manager = engine_service(env, activity, "activity");
    jmethodID get_info = engine_android_method(env, manager, "getMemoryInfo", "(Landroid/app/ActivityManager$MemoryInfo;)V");
    jclass type = get_info ? (*env)->FindClass(env, "android/app/ActivityManager$MemoryInfo") : 0;
    jmethodID ctor = type ? (*env)->GetMethodID(env, type, "<init>", "()V") : 0;
    jobject info = ctor ? (*env)->NewObject(env, type, ctor) : 0;
    if (info && !(*env)->ExceptionCheck(env)) {
        (*env)->CallVoidMethod(env, manager, get_info, info);
        const char *fields[] = {"availMem", "totalMem"};
        for (int i = 0; memory && i < 2 && !(*env)->ExceptionCheck(env); ++i) {
            jfieldID field = (*env)->GetFieldID(env, type, fields[i], "J");
            if (field)
                memory[i] = (*env)->GetLongField(env, info, field);
        }
        if (!memory && !(*env)->ExceptionCheck(env)) {
            jfieldID field = (*env)->GetFieldID(env, type, "lowMemory", "Z");
            if (field)
                low = (*env)->GetBooleanField(env, info, field) == JNI_TRUE;
        }
    }
    if ((*env)->ExceptionCheck(env))
        (*env)->ExceptionClear(env);
    engine_android_end_service(activity, env, attached);
    return low;
}

int engine_android_resource_info(ANativeActivity *activity, int64_t *memory) {
    cpu_set_t mask;
    memory[0] = memory[1] = 0;
    engine_android_memory_info(activity, memory);
    return sched_getaffinity(0, sizeof mask, &mask) == 0 ? CPU_COUNT(&mask) : 0;
}

/* Keep API 26 support. Registration and the initial Binder call happen at
 * startup only. The callback never references window or Kontur storage. */
static AThermalManager *thermal_manager;
static int thermal_status = -1;
static void (*thermal_release)(AThermalManager *);
static int (*thermal_unregister)(AThermalManager *, AThermal_StatusCallback, void *);

static void thermal_changed(void *unused, AThermalStatus status) {
    (void)unused;
    __atomic_store_n(&thermal_status, (int)status, __ATOMIC_RELAXED);
}

void engine_android_thermal_stop(void) {
    if (thermal_manager) {
        thermal_unregister(thermal_manager, thermal_changed, NULL);
        thermal_release(thermal_manager);
        thermal_manager = NULL;
    }
    __atomic_store_n(&thermal_status, -1, __ATOMIC_RELAXED);
}

void engine_android_thermal_start(void) {
    if (thermal_manager) return;
    AThermalManager *(*acquire)(void) = (AThermalManager *(*)(void))
        dlsym(RTLD_DEFAULT, "AThermal_acquireManager");
    AThermalStatus (*current)(AThermalManager *) = (AThermalStatus (*)(AThermalManager *))
        dlsym(RTLD_DEFAULT, "AThermal_getCurrentThermalStatus");
    int (*subscribe)(AThermalManager *, AThermal_StatusCallback, void *) =
        (int (*)(AThermalManager *, AThermal_StatusCallback, void *))
        dlsym(RTLD_DEFAULT, "AThermal_registerThermalStatusListener");
    thermal_release = (void (*)(AThermalManager *))dlsym(RTLD_DEFAULT, "AThermal_releaseManager");
    thermal_unregister = (int (*)(AThermalManager *, AThermal_StatusCallback, void *))
        dlsym(RTLD_DEFAULT, "AThermal_unregisterThermalStatusListener");
    if (!acquire || !thermal_release || !current || !subscribe || !thermal_unregister) return;
    AThermalManager *m = acquire();
    if (!m) return;
    if (subscribe(m, thermal_changed, NULL) != 0) {
        thermal_release(m);
        return;
    }
    thermal_manager = m;
    int missing = -1;
    int status = (int)current(m);
    /* Do not overwrite a newer sample delivered during registration. */
    __atomic_compare_exchange_n(&thermal_status, &missing, status, 0, __ATOMIC_RELAXED, __ATOMIC_RELAXED);
}

int engine_android_thermal_status(void) {
    return __atomic_load_n(&thermal_status, __ATOMIC_RELAXED);
}

int engine_android_low_memory(ANativeActivity *activity) {
    return engine_android_memory_info(activity, NULL);
}

static jstring engine_android_clipboard_text(JNIEnv *env, ANativeActivity *activity) {
    jobject manager = engine_service(env, activity, "clipboard");
    jmethodID primary = engine_android_method(env, manager, "getPrimaryClip", "()Landroid/content/ClipData;");
    jobject clip = primary ? (*env)->CallObjectMethod(env, manager, primary) : 0;
    jmethodID item_at = engine_android_method(env, clip, "getItemAt", "(I)Landroid/content/ClipData$Item;");
    jobject item = item_at ? (*env)->CallObjectMethod(env, clip, item_at, 0) : 0;
    jmethodID get_text = engine_android_method(env, item, "getText", "()Ljava/lang/CharSequence;");
    jobject text = get_text ? (*env)->CallObjectMethod(env, item, get_text) : 0;
    jmethodID as_string = engine_android_method(env, text, "toString", "()Ljava/lang/String;");
    return as_string ? (*env)->CallObjectMethod(env, text, as_string) : 0;
}

int engine_android_set_clipboard(ANativeActivity *activity, const char *text, int size) {
    if (!activity)
        return 0;
    int attached, copied = 0;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return 0;
    if ((*env)->PushLocalFrame(env, 8) == JNI_OK) {
        static jclass cached;
        jclass cls = engine_class(env, activity, "engine.Device", &cached);
        jmethodID method = cls ? (*env)->GetStaticMethodID(env, cls, "setClipboard", "(Landroid/app/Activity;[B)Z") : 0;
        jbyteArray bytes = method ? (*env)->NewByteArray(env, size) : 0;
        if (bytes) {
            if (size)
                (*env)->SetByteArrayRegion(env, bytes, 0, size, (const jbyte *)text);
            if (!(*env)->ExceptionCheck(env))
                copied = (*env)->CallStaticBooleanMethod(env, cls, method, activity->clazz, bytes);
            if ((*env)->ExceptionCheck(env))
                copied = 0;
        }
        (*env)->PopLocalFrame(env, 0);
    }
    engine_env_done(activity, env, attached);
    return copied;
}

void engine_android_get_clipboard(ANativeActivity *activity, char *buf, int size) {
    if (size <= 0)
        return;
    buf[0] = 0;
    if (!activity)
        return;
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    if ((*env)->PushLocalFrame(env, 8) == JNI_OK) {
        static jclass cached;
        jclass cls = engine_class(env, activity, "engine.Device", &cached);
        jmethodID method = cls ? (*env)->GetStaticMethodID(env, cls, "getClipboard", "(Landroid/app/Activity;)Ljava/lang/String;") : 0;
        if (method) {
            jstring text = (*env)->CallStaticObjectMethod(env, cls, method, activity->clazz);
            if (!(*env)->ExceptionCheck(env) && text)
                engine_utf8(env, text, 0, buf, size);
        } else if (!cls) {
            if ((*env)->ExceptionCheck(env))
                (*env)->ExceptionClear(env);
            jstring text = engine_android_clipboard_text(env, activity);
            if (text && !(*env)->ExceptionCheck(env))
                engine_utf8(env, text, 0, buf, size);
        }
        (*env)->PopLocalFrame(env, 0);
    }
    engine_env_done(activity, env, attached);
}

// TextBox.show supplies the system keyboard and text input connection.
int engine_android_text_show(ANativeActivity *activity, const unsigned char *text, int len, int caret, int anchor, int limit, int readonly, int multiline, int secret, int auto_indent) {
    int attached, shown = 0;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return 0;
    jclass cls = engine_text_class(env, activity);
    jmethodID m = cls ? (*env)->GetStaticMethodID(env, cls, "show", "(Landroid/app/Activity;Ljava/lang/String;IIIZZZZ)V") : 0;
    jstring s = m ? engine_jstring(env, text, len) : NULL;
    if (s && !(*env)->ExceptionCheck(env)) {
        (*env)->CallStaticVoidMethod(env, cls, m, activity->clazz, s, caret, anchor, limit,
            readonly ? JNI_TRUE : JNI_FALSE, multiline ? JNI_TRUE : JNI_FALSE, secret ? JNI_TRUE : JNI_FALSE,
            auto_indent ? JNI_TRUE : JNI_FALSE);
        shown = !(*env)->ExceptionCheck(env);
    }
    if (s)
        (*env)->DeleteLocalRef(env, s);
    engine_env_done(activity, env, attached);
    return shown;
}

void engine_android_text_hide(ANativeActivity *activity) {
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    jclass cls = engine_text_class(env, activity);
    jmethodID m = cls ? (*env)->GetStaticMethodID(env, cls, "hide", "(Landroid/app/Activity;)V") : 0;
    if (m)
        (*env)->CallStaticVoidMethod(env, cls, m, activity->clazz);
    engine_env_done(activity, env, attached);
}

void engine_android_text_relay(ANativeActivity *activity, int multiline, int secret) {
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env) return;
    jclass cls = engine_text_class(env, activity);
    jmethodID method = cls ? (*env)->GetStaticMethodID(env, cls, "showRelay", "(Landroid/app/Activity;ZZ)V") : 0;
    if (method) (*env)->CallStaticVoidMethod(env, cls, method, activity->clazz,
        multiline ? JNI_TRUE : JNI_FALSE, secret ? JNI_TRUE : JNI_FALSE);
    engine_env_done(activity, env, attached);
}

void engine_android_text_caret(ANativeActivity *activity, int caret, int anchor) {
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    jclass cls = engine_text_class(env, activity);
    jmethodID m = cls ? (*env)->GetStaticMethodID(env, cls, "setCaret", "(Landroid/app/Activity;II)V") : 0;
    if (m)
        (*env)->CallStaticVoidMethod(env, cls, m, activity->clazz, caret, anchor);
    engine_env_done(activity, env, attached);
}

// The screen's density, dots per inch (160: one pixel a dp), 0 if unknown.
int engine_android_density(ANativeActivity *activity) {
    static int density = -1; // (asked once: it doesn't change while running)
    if (density >= 0)
        return density;
    density = 0;
    if (!activity || !activity->assetManager)
        return 0;
    AConfiguration *config = AConfiguration_new();
    if (!config)
        return 0;
    AConfiguration_fromAssetManager(config, activity->assetManager);
    density = AConfiguration_getDensity(config);
    AConfiguration_delete(config);
    if (density == ACONFIGURATION_DENSITY_DEFAULT || density == ACONFIGURATION_DENSITY_NONE || density == ACONFIGURATION_DENSITY_ANY)
        density = 0;
    return density;
}

// TextBox.keyboard(): window pixels the on-screen keyboard covers at the bottom.
int engine_android_keyboard(ANativeActivity *activity) {
    int attached, h = 0;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return 0;
    jclass cls = engine_text_class(env, activity);
    jmethodID m = cls ? (*env)->GetStaticMethodID(env, cls, "keyboard", "()I") : 0;
    if (m)
        h = (*env)->CallStaticIntMethod(env, cls, m);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        h = 0;
    }
    engine_env_done(activity, env, attached);
    return h;
}

int engine_android_keyboard_active(ANativeActivity *activity) {
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return 0;
    jclass cls = engine_text_class(env, activity);
    jmethodID method = cls ? (*env)->GetStaticMethodID(env, cls, "keyboardActive", "()Z") : 0;
    int active = method && (*env)->CallStaticBooleanMethod(env, cls, method);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        active = 0;
    }
    engine_env_done(activity, env, attached);
    return active;
}

// TextBox.menu: Android's Copy / Paste menu over x, y, w, h (window pixels).
void engine_android_text_menu(ANativeActivity *activity, int x, int y, int w, int h) {
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    jclass cls = engine_text_class(env, activity);
    jmethodID m = cls ? (*env)->GetStaticMethodID(env, cls, "menu", "(Landroid/app/Activity;IIII)V") : 0;
    if (m)
        (*env)->CallStaticVoidMethod(env, cls, m, activity->clazz, x, y, w, h);
    engine_env_done(activity, env, attached);
}

// TextBox.handle: Android's selection handle `which` (0 start, 1 end) as RGBA
// into buf (up to max_w x max_h); its size into size, {0, 0} if there's none.
void engine_android_text_handle(ANativeActivity *activity, int which, unsigned char *buf, int max_w, int max_h, int *size) {
    int attached;
    size[0] = size[1] = 0;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    jclass cls = engine_text_class(env, activity);
    jmethodID m = cls ? (*env)->GetStaticMethodID(env, cls, "handle", "(Landroid/app/Activity;I)[I") : 0;
    jintArray arr = m ? (jintArray)(*env)->CallStaticObjectMethod(env, cls, m, activity->clazz, which) : 0;
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        arr = 0;
    }
    if (arr) {
        jsize len = (*env)->GetArrayLength(env, arr);
        jint *v = (*env)->GetIntArrayElements(env, arr, 0);
        if (v) {
            int w = len >= 2 ? v[0] : 0, h = len >= 2 ? v[1] : 0;
            if (w > 0 && h > 0 && w <= max_w && h <= max_h && w <= (len - 2) / h) {
                for (int i = 0; i < w * h; i++) {
                    unsigned c = (unsigned)v[2 + i]; // ARGB
                    size_t at = (size_t)i * 4;
                    buf[at + 0] = (unsigned char)(c >> 16);
                    buf[at + 1] = (unsigned char)(c >> 8);
                    buf[at + 2] = (unsigned char)c;
                    buf[at + 3] = (unsigned char)(c >> 24);
                }
                size[0] = w;
                size[1] = h;
            }
            (*env)->ReleaseIntArrayElements(env, arr, v, JNI_ABORT);
        }
        (*env)->DeleteLocalRef(env, arr);
    }
    engine_env_done(activity, env, attached);
}

// A key from the input queue while typing, handed to the field.
void engine_android_text_key(ANativeActivity *activity, int action, int code, int meta) {
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    jclass cls = engine_text_class(env, activity);
    jmethodID m = cls ? (*env)->GetStaticMethodID(env, cls, "key", "(Landroid/app/Activity;III)V") : 0;
    if (m)
        (*env)->CallStaticVoidMethod(env, cls, m, activity->clazz, action, code, meta);
    engine_env_done(activity, env, attached);
}

// TextBox.take(): edit = {where, how many went, the caret, the selection's
// other end} (characters; -1s: none), what came in into buf (UTF-8). Returns flags: 1 Enter, 2 closed;
// -1 when there's no TextBox (no classes.dex).
int engine_android_text_take(ANativeActivity *activity, char *buf, int size, int *edit) {
    int attached, flags = -1;
    edit[0] = -1;
    edit[1] = 0;
    edit[2] = -1;
    edit[3] = -1;
    buf[0] = 0;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return -1;
    jclass cls = engine_text_class(env, activity);
    jmethodID m = cls ? (*env)->GetStaticMethodID(env, cls, "take", "()Ljava/lang/String;") : 0;
    jstring s = m ? (jstring)(*env)->CallStaticObjectMethod(env, cls, m) : 0;
    if (s && !(*env)->ExceptionCheck(env)) {
        // "at,deleted,caret,anchor,flags,inserted": the numbers are ASCII
        const jchar *u = (*env)->GetStringChars(env, s, 0);
        if (!u) {
            (*env)->DeleteLocalRef(env, s);
            engine_env_done(activity, env, attached);
            return -1;
        }
        int len = (*env)->GetStringLength(env, s), i = 0, field = 0, v[5] = {0, 0, 0, 0, 0}, neg = 0;
        for (; i < len && field < 5; i++) {
            if (u[i] == ',') {
                if (neg)
                    v[field] = -v[field];
                field++;
                neg = 0;
                continue;
            }
            if (u[i] == '-')
                neg = 1;
            else
                v[field] = v[field] * 10 + (u[i] - '0');
        }
        (*env)->ReleaseStringChars(env, s, u);
        edit[0] = v[0];
        edit[1] = v[1];
        edit[2] = v[2];
        edit[3] = v[3];
        flags = v[4];
        if (engine_utf8(env, s, i, buf, size) < 0 || (*env)->ExceptionCheck(env)) {
            edit[0] = edit[2] = edit[3] = -1;
            edit[1] = 0;
            buf[0] = 0;
            flags = -1;
        }
        (*env)->DeleteLocalRef(env, s);
    }
    engine_env_done(activity, env, attached);
    return flags;
}

// ---------------------------------------------------------------------------
// engine:system's system.device: engine.Device (Device.java). lang: the
// language ("ru-RU"); out: {dark, inches, refresh Hz, power save, heat, RAM
// MB, low-RAM device, volume, silent, screen width, height}. 1 when Device answered.
// ---------------------------------------------------------------------------

int engine_android_device(ANativeActivity *activity, char *lang, int lang_size, float *out) {
    static jclass cls = 0;
    int attached, known = 0;
    lang[0] = 0;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return 0;
    jclass c = engine_class(env, activity, "engine.Device", &cls);
    jmethodID language = c ? (*env)->GetStaticMethodID(env, c, "language", "()Ljava/lang/String;") : 0;
    jmethodID info = c ? (*env)->GetStaticMethodID(env, c, "info", "(Landroid/app/Activity;)[F") : 0;
    if (language) {
        jstring s = (jstring)(*env)->CallStaticObjectMethod(env, c, language);
        if (s && !(*env)->ExceptionCheck(env))
            engine_utf8(env, s, 0, lang, lang_size);
        if (s)
            (*env)->DeleteLocalRef(env, s);
    }
    if (info && !(*env)->ExceptionCheck(env)) {
        jfloatArray v = (jfloatArray)(*env)->CallStaticObjectMethod(env, c, info, activity->clazz);
        if (v && !(*env)->ExceptionCheck(env) && (*env)->GetArrayLength(env, v) >= 11) {
            (*env)->GetFloatArrayRegion(env, v, 0, 11, out);
            known = 1;
        }
        if (v)
            (*env)->DeleteLocalRef(env, v);
    }
    engine_env_done(activity, env, attached);
    return known;
}

// ---------------------------------------------------------------------------
// engine:system's notifications: engine.Notify (Notify.java).
// ---------------------------------------------------------------------------

int engine_android_mic_permission(ANativeActivity *activity, int ask) {
    if (!activity) return -1;
    static jclass cache = 0;
    int attached, result = -1;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env) return -1;
    jclass cls = engine_class(env, activity, "engine.Device", &cache);
    jmethodID m = cls ? (*env)->GetStaticMethodID(env, cls, "microphonePermission", "(Landroid/app/Activity;Z)I") : 0;
    if (m) {
        int status = (*env)->CallStaticIntMethod(env, cls, m, activity->clazz, ask ? JNI_TRUE : JNI_FALSE);
        if (!(*env)->ExceptionCheck(env)) result = status;
    }
    engine_env_done(activity, env, attached);
    return result;
}

static jclass engine_notify_class(JNIEnv *env, ANativeActivity *activity) {
    static jclass cls = 0;
    return engine_class(env, activity, "engine.Notify", &cls);
}

// 1 allowed, 0 not, -1 no Notify (no classes.dex).
int engine_android_notify_allowed(ANativeActivity *activity) {
    int attached, result = -1;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return -1;
    jclass c = engine_notify_class(env, activity);
    jmethodID m = c ? (*env)->GetStaticMethodID(env, c, "allowed", "(Landroid/app/Activity;)I") : 0;
    if (m) {
        int r = (*env)->CallStaticIntMethod(env, c, m, activity->clazz);
        if (!(*env)->ExceptionCheck(env))
            result = r;
    }
    engine_env_done(activity, env, attached);
    return result;
}

void engine_android_notify_ask(ANativeActivity *activity) {
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    jclass c = engine_notify_class(env, activity);
    jmethodID m = c ? (*env)->GetStaticMethodID(env, c, "ask", "(Landroid/app/Activity;)V") : 0;
    if (m)
        (*env)->CallStaticVoidMethod(env, c, m, activity->clazz);
    engine_env_done(activity, env, attached);
}

// Notification id in `seconds`: title, text (UTF-8). 1 when it's set.
int engine_android_notify(ANativeActivity *activity, int id, const unsigned char *title, int title_len, const unsigned char *text, int text_len, float seconds) {
    int attached, result = 0;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return 0;
    jclass c = engine_notify_class(env, activity);
    jmethodID m = c ? (*env)->GetStaticMethodID(env, c, "schedule", "(Landroid/app/Activity;ILjava/lang/String;Ljava/lang/String;F)Z") : 0;
    if (m) {
        jstring t = engine_jstring(env, title, title_len);
        jstring b = t ? engine_jstring(env, text, text_len) : NULL;
        if (t && b && !(*env)->ExceptionCheck(env)) {
            jboolean ok = (*env)->CallStaticBooleanMethod(env, c, m, activity->clazz, id, t, b, seconds);
            if (!(*env)->ExceptionCheck(env))
                result = ok ? 1 : 0;
        }
        (*env)->DeleteLocalRef(env, t);
        (*env)->DeleteLocalRef(env, b);
    }
    engine_env_done(activity, env, attached);
    return result;
}

void engine_android_notify_cancel(ANativeActivity *activity, int id) {
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    jclass c = engine_notify_class(env, activity);
    jmethodID m = c ? (*env)->GetStaticMethodID(env, c, "cancel", "(Landroid/app/Activity;I)V") : 0;
    if (m)
        (*env)->CallStaticVoidMethod(env, c, m, activity->clazz, id);
    engine_env_done(activity, env, attached);
}

// ---------------------------------------------------------------------------
// engine:pay's purchases: engine.Pay (pay/Pay.java, and the store's own
// class beside it: PayGoogle or PayRuStore). One call for everything —
// op 0 connect (arg: the store), 1 products (ids, one per line), 2 buy (id),
// 3 finish (a token; flag: consume), 4 restore, 5 the next line the store
// queued, into out: its length, -1 none (or no Pay in the APK).
// ---------------------------------------------------------------------------

static jclass engine_pay_class(JNIEnv *env, ANativeActivity *activity) {
    static jclass cls = 0;
    return engine_class(env, activity, "engine.Pay", &cls);
}

int engine_android_pay(ANativeActivity *activity, int op, const unsigned char *arg, int arg_len, int flag, char *out, int out_size) {
    int attached, result = -1;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return -1;
    jclass c = engine_pay_class(env, activity);
    jmethodID m = c ? (*env)->GetStaticMethodID(env, c, "call", "(Landroid/app/Activity;ILjava/lang/String;Z)Ljava/lang/String;") : 0;
    if (m) {
        jstring a = engine_jstring(env, arg, arg_len);
        jstring r = a && !(*env)->ExceptionCheck(env)
            ? (jstring)(*env)->CallStaticObjectMethod(env, c, m, activity->clazz, op, a, flag ? JNI_TRUE : JNI_FALSE)
            : NULL;
        if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
        } else if (r) {
            if (out && out_size > 0) {
                // Modified UTF-8 is an upper bound (NUL/surrogates may use more).
                // Reject conservatively rather than return a truncated receipt.
                jsize bytes = (*env)->GetStringUTFLength(env, r);
                result = bytes >= out_size ? out_size : engine_utf8(env, r, 0, out, out_size);
            } else
                result = 0;
            (*env)->DeleteLocalRef(env, r);
        }
        (*env)->DeleteLocalRef(env, a);
    } else if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
    }
    engine_env_done(activity, env, attached);
    return result;
}

// ---------------------------------------------------------------------------
// The accelerometer and gyroscope (Input.accel / gyro): the NDK's sensor
// queue on the game thread's looper (the window layer's), so its callback runs
// between frames on the same thread; each frame takes the latest values.
// Android's axes are the engine's; acceleration comes in m/s^2.
// ---------------------------------------------------------------------------

static struct {
    ASensorManager *manager;
    ASensorEventQueue *queue;
    const ASensor *accel;
    const ASensor *gyro;
    int on, known, gyro_hz;
    float a[3], g[3];
    // Only collected after an explicit gyro rate request. The NDK event
    // callback and the reader both run on the window thread's looper.
    int gyro_next, gyro_count;
    int64_t gyro_time;
    float samples[32][4];
    void (*ready)(void);
} engine_motion;

void engine_android_watch_gyro(void (*callback)(void)) {
    engine_motion.ready = callback;
}

static int engine_motion_events(int fd, int events, void *data) {
    (void)fd;
    (void)events;
    (void)data;
    ASensorEvent e[16];
    int collected = 0;
    ssize_t n;
    while ((n = ASensorEventQueue_getEvents(engine_motion.queue, e, 16)) > 0) {
        for (ssize_t i = 0; i < n; i++) {
            if (e[i].type == ASENSOR_TYPE_ACCELEROMETER) {
                for (int k = 0; k < 3; k++)
                    engine_motion.a[k] = e[i].data[k] / 9.80665f;
                engine_motion.known = 1;
            } else if (e[i].type == ASENSOR_TYPE_GYROSCOPE) {
                for (int k = 0; k < 3; k++)
                    engine_motion.g[k] = e[i].data[k];
                engine_motion.known = 1;
                if (engine_motion.on && engine_motion.gyro_hz) {
                    int64_t previous = engine_motion.gyro_time;
                    engine_motion.gyro_time = e[i].timestamp;
                    if (previous <= 0 || e[i].timestamp <= previous)
                        continue;
                    float *sample = engine_motion.samples[engine_motion.gyro_next];
                    for (int k = 0; k < 3; k++)
                        sample[k] = e[i].data[k];
                    sample[3] = (float)(e[i].timestamp - previous) * 1.0e-9f;
                    collected = 1;
                    engine_motion.gyro_next = (engine_motion.gyro_next + 1) % 32;
                    if (engine_motion.gyro_count < 32)
                        engine_motion.gyro_count++;
                }
            }
        }
    }
    if (collected && engine_motion.ready)
        engine_motion.ready();
    return 1; // (keep listening)
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// Optional high-rate gyro sampling for interactive input. Leave the
// accelerometer at its normal rate. No high-sampling permission required.
int engine_android_gyro_rate(int hz) {
    if (hz < 1 || hz > 200 || !engine_motion.gyro || !engine_motion.on)
        return 0;
    int interval = (1000000 + hz / 2) / hz;
    int minimum = ASensor_getMinDelay(engine_motion.gyro);
    if (interval < minimum)
        interval = minimum;
    if (ASensorEventQueue_setEventRate(engine_motion.queue, engine_motion.gyro, interval) < 0)
        return 0;
    engine_motion.gyro_hz = hz;
    return 1;
}

int engine_android_gyro_samples(float *out, int capacity) {
    if (!out || capacity < 1 || !engine_motion.on)
        return 0;
    int take = engine_motion.gyro_count;
    if (take > capacity)
        take = capacity;
    int start = (engine_motion.gyro_next + 32 - take) % 32;
    for (int i = 0; i < take; i++)
        memcpy(out + i * 4, engine_motion.samples[(start + i) % 32], 4 * sizeof(float));
    engine_motion.gyro_count = 0;
    return take;
}

void engine_android_motion(int on) {
    if (!engine_motion.queue && on) {
        ASensorManager *sm = ASensorManager_getInstance();
        ALooper *looper = ALooper_forThread();
        if (!sm || !looper)
            return;
        engine_motion.accel = ASensorManager_getDefaultSensor(sm, ASENSOR_TYPE_ACCELEROMETER);
        engine_motion.gyro = ASensorManager_getDefaultSensor(sm, ASENSOR_TYPE_GYROSCOPE);
        engine_motion.queue = ASensorManager_createEventQueue(sm, looper, ALOOPER_POLL_CALLBACK, engine_motion_events, 0);
        if (!engine_motion.queue)
            return;
        engine_motion.manager = sm;
    }
    if (!engine_motion.queue || on == engine_motion.on)
        return;
    engine_motion.on = on;
    engine_motion.known = 0;
    engine_motion.gyro_time = 0;
    engine_motion.gyro_next = engine_motion.gyro_count = 0;
    memset(engine_motion.g, 0, sizeof engine_motion.g);
    const ASensor *sensors[2] = {engine_motion.accel, engine_motion.gyro};
    for (int i = 0; i < 2; i++) {
        if (!sensors[i])
            continue;
        if (on) {
            ASensorEventQueue_enableSensor(engine_motion.queue, sensors[i]);
            if (i != 1 || !engine_android_gyro_rate(engine_motion.gyro_hz))
                ASensorEventQueue_setEventRate(engine_motion.queue, sensors[i], 16667);
        } else {
            ASensorEventQueue_disableSensor(engine_motion.queue, sensors[i]);
        }
    }
}

static void engine_motion_close(void) {
    engine_motion.ready = NULL;
    if (engine_motion.queue) {
        engine_android_motion(0);
        ASensorManager_destroyEventQueue(engine_motion.manager, engine_motion.queue);
    }
    engine_motion.queue = NULL;
    engine_motion.manager = NULL;
    engine_motion.accel = engine_motion.gyro = NULL;
    engine_motion.on = engine_motion.known = 0;
    engine_motion.gyro_hz = 0;
    for (int i = 0; i < 3; i++)
        engine_motion.a[i] = engine_motion.g[i] = 0;
}

#pragma clang diagnostic pop

void engine_android_release(ANativeActivity *activity) {
    /* Sensor callbacks belong to this thread's looper. Destroy the queue before
       the thread exits so a later Activity cannot reuse its dead queue. */
    engine_motion_close();
    engine_accessibility_release(activity);
    if (!activity)
        return;
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return;
    if ((*env)->PushLocalFrame(env, 16) < 0) {
        engine_env_done(activity, env, attached);
        return;
    }
    jclass cls = engine_text_class(env, activity);
    jmethodID release = cls ? (*env)->GetStaticMethodID(env, cls, "release", "(Landroid/app/Activity;)V") : NULL;
    if (release)
        (*env)->CallStaticVoidMethod(env, cls, release, activity->clazz);
    (*env)->PopLocalFrame(env, NULL);
    engine_env_done(activity, env, attached);
}

// out: accel x y z (g), gyro x y z (rad/s); 1 once the sensors answered.
int engine_android_motion_read(float *out) {
    if (!engine_motion.on || !engine_motion.known)
        return 0;
    for (int k = 0; k < 3; k++) {
        out[k] = engine_motion.a[k];
        out[3 + k] = engine_motion.g[k];
    }
    return 1;
}

// ---------------------------------------------------------------------------
// Files: engine.Files (Files.java) runs the system's picker in an activity of
// its own and copies the document in or out of the app's folder (api.file_pick).
// ---------------------------------------------------------------------------

int engine_android_pick(ANativeActivity *activity, int mode, const unsigned char *name, int name_len, const unsigned char *title, int title_len, int max_bytes) {
    static jclass cache = 0;
    if (!activity || !name || name_len <= 0 || (mode != 0 && mode != 1))
        return 0;
    int attached;
    JNIEnv *env = engine_env(activity, &attached);
    if (!env)
        return 0;
    int started = 0;
    jclass cls = engine_class(env, activity, "engine.Files", &cache);
    if (cls) {
        jmethodID m = (*env)->GetStaticMethodID(env, cls, "start", "(Landroid/app/Activity;ILjava/lang/String;Ljava/lang/String;I)V");
        jstring n = m ? engine_jstring(env, name, name_len) : 0;
        jstring t = n && !(*env)->ExceptionCheck(env) ? engine_jstring(env, title, title_len) : 0;
        if (m && n && t && !(*env)->ExceptionCheck(env)) {
            (*env)->CallStaticVoidMethod(env, cls, m, activity->clazz, mode, n, t, max_bytes);
            started = !(*env)->ExceptionCheck(env);
        }
        if ((*env)->ExceptionCheck(env))
            (*env)->ExceptionClear(env);
        (*env)->DeleteLocalRef(env, n);
        (*env)->DeleteLocalRef(env, t);
    }
    engine_env_done(activity, env, attached);
    return started;
}

void engine_android_files(ANativeActivity *activity, int mode, const unsigned char *name, int name_len, const unsigned char *title, int title_len) {
    (void)engine_android_pick(activity, mode, name, name_len, title, title_len, 0);
}
