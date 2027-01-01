#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#include "bootstrap.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

/* Local civil time follows the device's zone and its current DST rules. */
int ke_local_day_seconds(void) {
    time_t now = time(NULL);
    struct tm local;
    if (now == (time_t)-1) return -1;
#if defined(_WIN32)
    if (localtime_s(&local, &now) != 0) return -1;
#else
    if (localtime_r(&now, &local) == NULL) return -1;
#endif
    return local.tm_hour * 3600 + local.tm_min * 60 + (local.tm_sec > 59 ? 59 : local.tm_sec);
}
#if defined(__linux__) && !defined(__ANDROID__)
#include <signal.h>
static volatile sig_atomic_t ke_dev_reload;

static void ke_reload_signal(int value) {
    (void)value;
    ke_dev_reload = 1;
}

static void ke_dev_watch(void) {
    const char *enabled = getenv("KONTUR_DEV_WATCH");
    if (enabled && !strcmp(enabled, "1")) {
        struct sigaction action;
        memset(&action, 0, sizeof action);
        action.sa_handler = ke_reload_signal;
        sigemptyset(&action.sa_mask);
        sigaction(SIGUSR1, &action, NULL);
    }
}

int ke_take_dev_reload(void) {
    int value = ke_dev_reload;
    ke_dev_reload = 0;
    return value;
}
#else
static void ke_dev_watch(void) {
}

int ke_take_dev_reload(void) {
    return 0;
}
#endif
#include "../../../platform/window/window.h"
#include "../../input/textinput/native.h"

static void ke_keyboard(int on) {
    wnd_show_keyboard(on != 0);
}
#ifdef __ANDROID__
#include <string.h>
#include <stdlib.h>
#include <android/input.h>
#include <android/native_activity.h>
#include <android/log.h>
#include "../../../platform/android/jni.h"
#include "libpack.c"

const char *ke_storage_path(void) {
    const ANativeActivity *a = wnd_android_get_native_activity();
    return a ? a->internalDataPath : ".";
}

const char *ke_native_library_dir(void) {
    static _Thread_local char path[4096];
    path[0] = 0;
    const ANativeActivity *activity = wnd_android_get_native_activity();
    if (!activity)
        return path;
    JNIEnv *env = NULL;
    int attached = 0;
    if ((*activity->vm)->GetEnv(activity->vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) {
        if ((*activity->vm)->AttachCurrentThread(activity->vm, &env, NULL) != JNI_OK)
            return path;
        attached = 1;
    }
    if ((*env)->PushLocalFrame(env, 6) == JNI_OK) {
        jclass activity_class = (*env)->GetObjectClass(env, activity->clazz);
        jmethodID get_info = activity_class ? (*env)->GetMethodID(env, activity_class, "getApplicationInfo", "()Landroid/content/pm/ApplicationInfo;") : NULL;
        jobject info = get_info ? (*env)->CallObjectMethod(env, activity->clazz, get_info) : NULL;
        if (info && !(*env)->ExceptionCheck(env)) {
            jclass info_class = (*env)->GetObjectClass(env, info);
            jfieldID field = info_class ? (*env)->GetFieldID(env, info_class, "nativeLibraryDir", "Ljava/lang/String;") : NULL;
            jstring dir = field ? (*env)->GetObjectField(env, info, field) : NULL;
            if (dir && (*env)->GetStringUTFLength(env, dir) < (jsize)sizeof path) {
                const char *chars = (*env)->GetStringUTFChars(env, dir, NULL);
                if (chars) {
                    strcpy(path, chars);
                    (*env)->ReleaseStringUTFChars(env, dir, chars);
                }
            }
        }
        (*env)->PopLocalFrame(env, NULL);
    }
    if ((*env)->ExceptionCheck(env))
        (*env)->ExceptionClear(env);
    if (attached)
        (*activity->vm)->DetachCurrentThread(activity->vm);
    return path;
}

static wnd_desc ke_description;
static int (*ke_filters[8])(const void *);
static int ke_filter_count;
static bool (*ke_original_filter)(const void *);
static void (*ke_original_cleanup)(void);

static void ke_android_cleanup(void) {
    if (ke_original_cleanup)
        ke_original_cleanup();
    engine_android_release((ANativeActivity *)wnd_android_get_native_activity());
}

int ke_add_input_filter(int (*filter)(const void *)) {
    if (!filter)
        return 0;
    for (int i = 0; i < ke_filter_count; i++)
        if (ke_filters[i] == filter)
            return 1;
    if (ke_filter_count == 8)
        return 0;
    ke_filters[ke_filter_count++] = filter;
    return 1;
}

static bool ke_filter_input(const void *event) {
    if (ke_original_filter && ke_original_filter(event))
        return true;
    for (int i = 0; i < ke_filter_count; i++)
        if (ke_filters[i](event))
            return true;
    return false;
}

extern void kengine_main(void);

void ke_run(const void *description) {
    kt_text_bind(wnd_get_clipboard_string, wnd_set_clipboard_string, ke_keyboard);
    ke_description = *(const wnd_desc *)description;
    ke_original_filter = ke_description.android_native_event_cb;
    ke_description.android_native_event_cb = ke_filter_input;
    /* Built-in filters handle keys and gamepads only. A caller supplying
       its own raw filter must still see the original AInputEvent first. */
    ke_description.android_buffer_touches = !ke_original_filter && ke_description.event_cb;
    ke_original_cleanup = ke_description.cleanup_cb;
    ke_description.cleanup_cb = ke_android_cleanup;
    ke_description.android_startup_aborted_cb = ke_android_cleanup;
    engine_android_watch_screen((ANativeActivity *)wnd_android_get_native_activity());
}

wnd_desc wnd_main(int argc, char *argv[]) {
    (void)argc;
    (void)argv;
    memset(&ke_description, 0, sizeof ke_description);
    /* Android processes need not have HOME/XDG_CACHE_HOME. Set the default
       once, before graphics initialization; an explicit empty value disables it. */
    const ANativeActivity *activity = wnd_android_get_native_activity();
    if (activity && activity->internalDataPath)
        setenv("TMPDIR", activity->internalDataPath, 0);
    if (!getenv("KONTUR_PIPELINE_CACHE") && activity && activity->internalDataPath) {
        char path[4096];
        int n = snprintf(path, sizeof path, "%s/.pipeline-cache", activity->internalDataPath);
        if (n > 0 && (size_t)n < sizeof path)
            setenv("KONTUR_PIPELINE_CACHE", path, 0);
    }
    __android_log_print(ANDROID_LOG_INFO, "Kontur", "NativeActivity entry");
    kengine_main();
    __android_log_print(ANDROID_LOG_INFO, "Kontur", "Window descriptor ready");
    return ke_description;
}
#else
const char *ke_storage_path(void) {
    return ".";
}

void ke_run(const void *description) {
    ke_dev_watch();
    kt_text_bind(wnd_get_clipboard_string, wnd_set_clipboard_string, ke_keyboard);
    wnd_run((const wnd_desc *)description);
}

int ke_add_input_filter(int (*filter)(const void *)) {
    (void)filter;
    return 0;
}

void ke_notify_update(void) {
}
#endif

#ifdef __EMSCRIPTEN__
#include <emscripten/emscripten.h>
const char *ke_page_origin(void) {
    return emscripten_run_script_string("globalThis.location && globalThis.location.origin || ''");
}
EM_JS(int, ke_flush_storage, (void), { return window.qetPersistLibrary ? window.qetPersistLibrary() : 0; });
#else
const char *ke_page_origin(void) { return ""; }
int ke_flush_storage(void) {
    return 1;
}
#endif

#if defined(__linux__) && !defined(__ANDROID__)
#include <X11/Xlib.h>
#include <poll.h>
#include <stdint.h>

int ke_pointer_state(float *x, float *y) {
    Display *display = wnd_native_display();
    Window window = (Window)(uintptr_t)wnd_native_window(), root, child, focus;
    int root_x, root_y, window_x, window_y, revert;
    unsigned mask;
    if (!display || !window || !XQueryPointer(display, window, &root, &child, &root_x, &root_y, &window_x, &window_y, &mask))
        return -1;
    XGetInputFocus(display, &focus, &revert);
    *x = (float)window_x;
    *y = (float)window_y;
    return ((mask & Button1Mask) ? 1 : 0) | ((mask & Button3Mask) ? 2 : 0) |
           ((mask & Button2Mask) ? 4 : 0) | (focus == window ? 8 : 0);
}

void ke_idle_wait(int milliseconds) {
    Display *display = wnd_native_display();
    if (!display || XPending(display))
        return;
    struct pollfd fd = {ConnectionNumber(display), POLLIN, 0};
    poll(&fd, 1, milliseconds);
}
#elif defined(_WIN32)
#include <windows.h>

int ke_pointer_state(float *x, float *y) {
    (void)x;
    (void)y;
    return -1;
}

void ke_idle_wait(int milliseconds) {
    MsgWaitForMultipleObjects(0, NULL, FALSE, milliseconds, QS_ALLINPUT);
}
#else
int ke_pointer_state(float *x, float *y) {
    (void)x;
    (void)y;
    return -1;
}

void ke_idle_wait(int milliseconds) {
    (void)milliseconds;
}
#endif

#if defined(__ANDROID__)
#include <android/configuration.h>

float ke_ui_scale(void) {
    const ANativeActivity *a = wnd_android_get_native_activity();
    AConfiguration *c = AConfiguration_new();
    if (!a || !c) {
        if (c)
            AConfiguration_delete(c);
        return 1;
    }
    AConfiguration_fromAssetManager(c, a->assetManager);
    int density = AConfiguration_getDensity(c);
    AConfiguration_delete(c);
    return density > 0 && density < 1000 ? (float)density / 160.0f : 1.0f;
}
#else
float ke_ui_scale(void) {
    return wnd_dpi_scale();
}
#endif

#ifdef __ANDROID__
#include <jni.h>
#include <pthread.h>
#include <android/log.h>
static pthread_mutex_t ke_commands_lock = PTHREAD_MUTEX_INITIALIZER;
static float ke_edges[29] = {[6] = 1};
static int ke_edges_changed;

void ke_screen_edges(float *out) {
    if (!out)
        return;
    pthread_mutex_lock(&ke_commands_lock);
    memcpy(out, ke_edges, sizeof ke_edges);
    pthread_mutex_unlock(&ke_commands_lock);
}

JNIEXPORT void JNICALL Java_engine_Device_nativeScreenEdges(JNIEnv *env, jclass cls, jfloatArray values) {
    (void)cls;
    const jsize count = sizeof ke_edges / sizeof ke_edges[0];
    if (!values || (*env)->GetArrayLength(env, values) != count)
        return;
    float next[sizeof ke_edges / sizeof ke_edges[0]];
    (*env)->GetFloatArrayRegion(env, values, 0, count, next);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        return;
    }
    pthread_mutex_lock(&ke_commands_lock);
    if (memcmp(next, ke_edges, sizeof next)) {
        memcpy(ke_edges, next, sizeof next);
        __atomic_store_n(&ke_edges_changed, 1, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&ke_commands_lock);
}

void ke_android_window_palette(unsigned background, unsigned navigation) {
    engine_android_window_palette((ANativeActivity *)wnd_android_get_native_activity(), background, navigation);
}

static unsigned ke_commands;

void ke_post_android_back(void) {
    pthread_mutex_lock(&ke_commands_lock);
    ke_commands |= 64u;
    pthread_mutex_unlock(&ke_commands_lock);
}

static int ke_back_input(const void *native_event) {
    const AInputEvent *event = native_event;
    if (AInputEvent_getType(event) != AINPUT_EVENT_TYPE_KEY || AKeyEvent_getKeyCode(event) != AKEYCODE_BACK)
        return 0;
    if (AKeyEvent_getAction(event) == AKEY_EVENT_ACTION_UP && !(AKeyEvent_getFlags(event) & AKEY_EVENT_FLAG_CANCELED))
        ke_post_android_back();
    return 1;
}

void ke_enable_android_back(void) {
    ke_add_input_filter(ke_back_input);
}

int ke_take_android_back(void) {
    pthread_mutex_lock(&ke_commands_lock);
    int pending = (ke_commands & 64u) != 0;
    ke_commands &= ~64u;
    pthread_mutex_unlock(&ke_commands_lock);
    return pending;
}

JNIEXPORT void JNICALL Java_org_kontur_qet_kengine_Main_nativeBack(JNIEnv *env, jobject self) {
    (void)env;
    (void)self;
    ke_post_android_back();
}
static int ke_save_result, ke_export_result, ke_folder_export_result, ke_folder_export_pending;
static char ke_save_name[4096] = "project.kntr", ke_pending_saved_name[4096], ke_received_saved_name[4096];

void ke_set_save_name(const char *name) {
    pthread_mutex_lock(&ke_commands_lock);
    snprintf(ke_save_name, sizeof ke_save_name, "%s", name ? name : "project.kntr");
    pthread_mutex_unlock(&ke_commands_lock);
}

const char *ke_saved_name(void) {
    return ke_received_saved_name;
}

static void ke_post_exported(int success) {
    pthread_mutex_lock(&ke_commands_lock);
    ke_export_result = success ? 1 : -1;
    ke_commands |= 8;
    pthread_mutex_unlock(&ke_commands_lock);
}

static void ke_post_saved(int success) {
    pthread_mutex_lock(&ke_commands_lock);
    ke_pending_saved_name[0] = 0;
    ke_save_result = success ? 1 : -1;
    ke_commands |= 4;
    pthread_mutex_unlock(&ke_commands_lock);
}

static char ke_open_path[4096], ke_input_text[4096], ke_received_path[4096], ke_received_text[4096];

static int ke_call_activity(const char *method) {
    ANativeActivity *a = (ANativeActivity *)wnd_android_get_native_activity();
    if (!a)
        return 0;
    JNIEnv *env = NULL;
    int attached = 0;
    if ((*a->vm)->GetEnv(a->vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) {
        if ((*a->vm)->AttachCurrentThread(a->vm, &env, NULL) != JNI_OK)
            return 0;
        attached = 1;
    }
    jclass cls = (*env)->GetObjectClass(env, a->clazz);
    jmethodID mid = cls ? (*env)->GetMethodID(env, cls, method, "()V") : NULL;
    int ok = mid != NULL;
    if (mid)
        (*env)->CallVoidMethod(env, a->clazz, mid);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionDescribe(env);
        (*env)->ExceptionClear(env);
        ok = 0;
    }
    if (cls)
        (*env)->DeleteLocalRef(env, cls);
    if (attached)
        (*a->vm)->DetachCurrentThread(a->vm);
    return ok;
}

void ke_open_attachment(void) {
    ke_call_activity("requestAttachment");
}

void ke_open_document(void) {
    ke_call_activity("requestOpen");
}

int ke_copy_android_keyboard_report(void) {
    return ke_call_activity("copyKeyboardReport");
}

void ke_report_error(const char *message) {
    if (!message)
        message = "Unknown startup error";
    __android_log_print(ANDROID_LOG_ERROR, "Kontur", "%s", message);
    ANativeActivity *a = (ANativeActivity *)wnd_android_get_native_activity();
    if (!a)
        return;
    JNIEnv *env = NULL;
    int attached = 0;
    if ((*a->vm)->GetEnv(a->vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) {
        if ((*a->vm)->AttachCurrentThread(a->vm, &env, NULL) != JNI_OK)
            return;
        attached = 1;
    }
    jclass cls = (*env)->GetObjectClass(env, a->clazz);
    jmethodID method = cls ? (*env)->GetMethodID(env, cls, "showStartupError", "([B)V") : NULL;
    size_t length = strlen(message);
    if (length > 16384)
        length = 16384;
    jbyteArray text = (*env)->NewByteArray(env, (jsize)length);
    if (method && text && !(*env)->ExceptionCheck(env)) {
        (*env)->SetByteArrayRegion(env, text, 0, (jsize)length, (const jbyte *)message);
        if (!(*env)->ExceptionCheck(env))
            (*env)->CallVoidMethod(env, a->clazz, method, text);
    }
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionDescribe(env);
        (*env)->ExceptionClear(env);
    }
    if (text)
        (*env)->DeleteLocalRef(env, text);
    if (cls)
        (*env)->DeleteLocalRef(env, cls);
    if (attached)
        (*a->vm)->DetachCurrentThread(a->vm);
}

void ke_first_frame(void) {
    __android_log_print(ANDROID_LOG_INFO, "Kontur", "First frame presented");
    ke_call_activity("startupComplete");
}

void ke_report_fully_drawn(void) {
    ke_call_activity("reportFullyDrawn");
}

void ke_startup_stage(const char *message) {
    __android_log_print(ANDROID_LOG_INFO, "Kontur", "%s", message);
}

void ke_save_document(void) {
    if (!ke_call_activity("requestSave"))
        ke_post_saved(0);
}

int ke_export_document(int format) {
    if (format < 0 || format > 14)
        return 0;
    return ke_call_activity(format == 0 ? "requestExportPdf" : format == 1 ? "requestExportPng"
                                                           : format == 2   ? "requestExportDxf"
                                                           : format == 4   ? "requestExportGlb"
                                                           : format == 5   ? "requestExportStl"
                                                           : format == 6   ? "requestExportStep"
                                                           : format == 7   ? "requestExport3mf"
                                                           : format == 8   ? "requestExportGcode"
                                                           : format == 9   ? "requestExportFdmGcode"
                                                           : format == 10  ? "requestExportShcm"
                                                           : format == 11  ? "requestExportIfc"
                                                           : format == 12  ? "requestExportObj"
                                                           : format == 13  ? "requestExportPly"
                                                           : format == 14  ? "requestExportPcbManufacturing"
                                                                           : "requestExportQet");
}

JNIEXPORT void JNICALL Java_org_kontur_qet_kengine_Main_nativeExported(JNIEnv *env, jobject self, jboolean success) {
    (void)env;
    (void)self;
    ke_post_exported(success == JNI_TRUE);
}

int ke_take_export_result(void) {
    pthread_mutex_lock(&ke_commands_lock);
    int result = ke_export_result;
    ke_export_result = 0;
    ke_commands &= ~8u;
    pthread_mutex_unlock(&ke_commands_lock);
    return result;
}

int ke_export_folder(const char *source, const char *name) {
    if (!source || !source[0] || !name || !name[0] || strlen(source) >= 4096 || strlen(name) >= 1024)
        return 0;
    ANativeActivity *a = (ANativeActivity *)wnd_android_get_native_activity();
    if (!a) return 0;
    pthread_mutex_lock(&ke_commands_lock);
    if (ke_folder_export_pending) {
        pthread_mutex_unlock(&ke_commands_lock);
        return 0;
    }
    ke_folder_export_pending = 1;
    ke_folder_export_result = 0;
    ke_commands &= ~16u;
    pthread_mutex_unlock(&ke_commands_lock);
    JNIEnv *env = NULL;
    int attached = 0, ok = 0;
    if ((*a->vm)->GetEnv(a->vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) {
        if ((*a->vm)->AttachCurrentThread(a->vm, &env, NULL) != JNI_OK) goto failed;
        attached = 1;
    }
    jclass cls = (*env)->GetObjectClass(env, a->clazz);
    jmethodID method = cls ? (*env)->GetMethodID(env, cls, "requestExportFolder", "([B[B)V") : NULL;
    jbyteArray path = NULL, title = NULL;
    if (method && !(*env)->ExceptionCheck(env)) {
        path = (*env)->NewByteArray(env, (jsize)strlen(source));
        title = (*env)->NewByteArray(env, (jsize)strlen(name));
    }
    if (method && path && title && !(*env)->ExceptionCheck(env)) {
        (*env)->SetByteArrayRegion(env, path, 0, (jsize)strlen(source), (const jbyte *)source);
        (*env)->SetByteArrayRegion(env, title, 0, (jsize)strlen(name), (const jbyte *)name);
        if (!(*env)->ExceptionCheck(env)) {
            (*env)->CallVoidMethod(env, a->clazz, method, path, title);
            ok = !(*env)->ExceptionCheck(env);
        }
    }
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    if (path) (*env)->DeleteLocalRef(env, path);
    if (title) (*env)->DeleteLocalRef(env, title);
    if (cls) (*env)->DeleteLocalRef(env, cls);
    if (attached) (*a->vm)->DetachCurrentThread(a->vm);
failed:
    if (!ok) {
        pthread_mutex_lock(&ke_commands_lock);
        ke_folder_export_pending = 0;
        pthread_mutex_unlock(&ke_commands_lock);
    }
    return ok;
}

JNIEXPORT void JNICALL Java_org_kontur_qet_kengine_Main_nativeFolderExported(JNIEnv *env, jobject self, jint result) {
    (void)env; (void)self;
    pthread_mutex_lock(&ke_commands_lock);
    ke_folder_export_result = result == 1 ? 1 : result == -1 ? -1 : -2;
    ke_folder_export_pending = 0;
    ke_commands |= 16;
    pthread_mutex_unlock(&ke_commands_lock);
}

int ke_take_folder_export_result(void) {
    pthread_mutex_lock(&ke_commands_lock);
    int result = ke_folder_export_result;
    ke_folder_export_result = 0;
    ke_commands &= ~16u;
    pthread_mutex_unlock(&ke_commands_lock);
    return result;
}

void ke_edit_text(void) {
    ke_call_activity("requestText");
}

#define KE_EDIT_VALUE_MAX 65536
static int ke_edit_request, ke_edit_limit, ke_edit_result_request, ke_edit_accepted;
static char ke_edit_result[KE_EDIT_VALUE_MAX + 1], ke_edit_received[KE_EDIT_VALUE_MAX + 1];

static void ke_post_edit(int request, int accepted, const char *value, int length) {
    pthread_mutex_lock(&ke_commands_lock);
    if (request == ke_edit_request && !(ke_commands & 32u)) {
        ke_edit_result_request = request;
        ke_edit_accepted = accepted;
        if (accepted && value && length > 0) memcpy(ke_edit_result, value, (size_t)length);
        ke_edit_result[accepted ? length : 0] = 0;
        ke_commands |= 32u;
    }
    pthread_mutex_unlock(&ke_commands_lock);
}

void ke_edit_value(const char *value, const char *caption, int flags, int limit, int request) {
    if (request <= 0) return;
    if (!value || !caption || limit < 1 || limit > KE_EDIT_VALUE_MAX || strlen(value) > KE_EDIT_VALUE_MAX) {
        pthread_mutex_lock(&ke_commands_lock);ke_edit_request=request;ke_commands &= ~32u;pthread_mutex_unlock(&ke_commands_lock);
        ke_post_edit(request,0,NULL,0);return;
    }
    pthread_mutex_lock(&ke_commands_lock);
    ke_edit_request = request; ke_edit_limit = limit; ke_commands &= ~32u;
    pthread_mutex_unlock(&ke_commands_lock);
    ANativeActivity *a = (ANativeActivity *)wnd_android_get_native_activity();
    JNIEnv *env = NULL; int attached = 0, ok = 0;
    if (!a) {ke_post_edit(request,0,NULL,0);return;}
    if ((*a->vm)->GetEnv(a->vm,(void **)&env,JNI_VERSION_1_6)!=JNI_OK) {
        if ((*a->vm)->AttachCurrentThread(a->vm,&env,NULL)!=JNI_OK) {ke_post_edit(request,0,NULL,0);return;}
        attached = 1;
    }
    if ((*env)->PushLocalFrame(env,8)>=0) {
        jclass cls=(*env)->GetObjectClass(env,a->clazz);
        jmethodID method=cls?(*env)->GetMethodID(env,cls,"requestValue","([B[BIII)V"):NULL;
        jsize n=(jsize)strlen(value), k=(jsize)strlen(caption);
        jbyteArray text=(*env)->NewByteArray(env,n),label=(*env)->NewByteArray(env,k);
        if (method && text && label && !(*env)->ExceptionCheck(env)) {
            (*env)->SetByteArrayRegion(env,text,0,n,(const jbyte *)value);
            (*env)->SetByteArrayRegion(env,label,0,k,(const jbyte *)caption);
            if (!(*env)->ExceptionCheck(env)) {
                (*env)->CallVoidMethod(env,a->clazz,method,text,label,(jint)flags,(jint)limit,(jint)request);
                ok=!(*env)->ExceptionCheck(env);
            }
        }
        (*env)->PopLocalFrame(env,NULL);
    }
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    if (attached) (*a->vm)->DetachCurrentThread(a->vm);
    if (!ok) ke_post_edit(request,0,NULL,0);
}

JNIEXPORT void JNICALL Java_org_kontur_qet_kengine_Main_nativeEdited(JNIEnv *env,jobject self,jint request,jboolean accepted,jbyteArray bytes) {
    (void)self;
    jsize n=bytes?(*env)->GetArrayLength(env,bytes):0;
    pthread_mutex_lock(&ke_commands_lock);
    int valid=request==ke_edit_request && n>=0 && n<=ke_edit_limit && n<=KE_EDIT_VALUE_MAX;
    pthread_mutex_unlock(&ke_commands_lock);
    if (!valid) return;
    char *text=accepted?(char *)malloc((size_t)n+1):NULL;
    if (accepted && !text) {ke_post_edit(request,0,NULL,0);return;}
    if (accepted) {
        if (n) (*env)->GetByteArrayRegion(env,bytes,0,n,(jbyte *)text);
        if ((*env)->ExceptionCheck(env)) {(*env)->ExceptionClear(env);free(text);ke_post_edit(request,0,NULL,0);return;}
        text[n]=0;
        if (memchr(text,0,(size_t)n)) {free(text);ke_post_edit(request,0,NULL,0);return;}
    }
    ke_post_edit(request,accepted?1:0,text,(int)n);free(text);
}

const char *ke_take_edit_value(int *request,int *accepted) {
    pthread_mutex_lock(&ke_commands_lock);
    const char *out=NULL;
    if (ke_commands & 32u) {
        memcpy(ke_edit_received,ke_edit_result,sizeof ke_edit_received);
        *request=ke_edit_result_request;*accepted=ke_edit_accepted;
        ke_commands &= ~32u;ke_edit_request=0;out=ke_edit_received;
    }
    pthread_mutex_unlock(&ke_commands_lock);return out;
}

static void ke_receive(JNIEnv *env, jbyteArray bytes, char *out, unsigned flag) {
    jsize length = (*env)->GetArrayLength(env, bytes);
    if (length < 0 || length >= 4096)
        return;
    pthread_mutex_lock(&ke_commands_lock);
    (*env)->GetByteArrayRegion(env, bytes, 0, length, (jbyte *)out);
    if (!(*env)->ExceptionCheck(env)) {
        out[length] = 0;
        ke_commands |= flag;
    }
    pthread_mutex_unlock(&ke_commands_lock);
}

JNIEXPORT void JNICALL Java_org_kontur_qet_kengine_Main_nativeOpened(JNIEnv *env, jobject self, jbyteArray bytes) {
    (void)self;
    ke_receive(env, bytes, ke_open_path, 1);
}

JNIEXPORT void JNICALL Java_org_kontur_qet_kengine_Main_nativeText(JNIEnv *env, jobject self, jbyteArray bytes) {
    (void)self;
    ke_receive(env, bytes, ke_input_text, 2);
}

JNIEXPORT jbyteArray JNICALL Java_org_kontur_qet_kengine_Main_nativeSuggestedSaveName(JNIEnv *env, jobject self) {
    (void)self;
    char name[4096];
    pthread_mutex_lock(&ke_commands_lock);
    memcpy(name, ke_save_name, sizeof name);
    pthread_mutex_unlock(&ke_commands_lock);
    jsize length = (jsize)strlen(name);
    jbyteArray bytes = (*env)->NewByteArray(env, length);
    if (bytes)
        (*env)->SetByteArrayRegion(env, bytes, 0, length, (const jbyte *)name);
    return bytes;
}

JNIEXPORT void JNICALL Java_org_kontur_qet_kengine_Main_nativeSaved(JNIEnv *env, jobject self, jboolean success, jbyteArray name) {
    (void)self;
    char received[4096] = {0};
    jsize length = name ? (*env)->GetArrayLength(env, name) : 0;
    if (length > 0 && length < (jsize)sizeof received) {
        (*env)->GetByteArrayRegion(env, name, 0, length, (jbyte *)received);
        if ((*env)->ExceptionCheck(env))
            return;
    }
    pthread_mutex_lock(&ke_commands_lock);
    memcpy(ke_pending_saved_name, received, sizeof received);
    ke_save_result = success == JNI_TRUE ? 1 : -1;
    ke_commands |= 4;
    pthread_mutex_unlock(&ke_commands_lock);
}

int ke_take_save_result(void) {
    pthread_mutex_lock(&ke_commands_lock);
    int result = ke_save_result;
    memcpy(ke_received_saved_name, ke_pending_saved_name, sizeof ke_received_saved_name);
    ke_save_result = 0;
    ke_commands &= ~4u;
    pthread_mutex_unlock(&ke_commands_lock);
    return result;
}

static int ke_update_pending;

void ke_notify_update(void) {
    __atomic_store_n(&ke_update_pending, 1, __ATOMIC_RELEASE);
}

int ke_pending_events(void) {
    pthread_mutex_lock(&ke_commands_lock);
    int flags = (int)ke_commands;
    pthread_mutex_unlock(&ke_commands_lock);
    return flags | engine_android_accessibility_pending() | __atomic_exchange_n(&ke_update_pending, 0, __ATOMIC_ACQ_REL) |
           __atomic_exchange_n(&ke_edges_changed, 0, __ATOMIC_ACQ_REL);
}

const char *ke_take_open(void) {
    pthread_mutex_lock(&ke_commands_lock);
    const char *path = NULL;
    if (ke_commands & 1) {
        memcpy(ke_received_path, ke_open_path, sizeof ke_received_path);
        ke_commands &= ~1u;
        path = ke_received_path;
    }
    pthread_mutex_unlock(&ke_commands_lock);
    return path;
}

const char *ke_take_text(void) {
    pthread_mutex_lock(&ke_commands_lock);
    const char *text = NULL;
    if (ke_commands & 2) {
        memcpy(ke_received_text, ke_input_text, sizeof ke_received_text);
        ke_commands &= ~2u;
        text = ke_received_text;
    }
    pthread_mutex_unlock(&ke_commands_lock);
    return text;
}
#else
void ke_report_error(const char *message) {
    fprintf(stderr, "kengine: %s\n", message ? message : "unknown error");
}
#ifdef __EMSCRIPTEN__
EM_JS(void, ke_first_frame, (void), { if (globalThis.engineStoreReady) globalThis.engineStoreReady(); });
#else
void ke_first_frame(void) {
}
#endif
void ke_report_fully_drawn(void) {
}
void ke_startup_stage(const char *message) {
    (void)message;
}
#ifdef __EMSCRIPTEN__
#include <emscripten.h>
EM_JS(void, ke_open_attachment, (void), { if (window.konturPickAttachment) window.konturPickAttachment(); });
EM_JS(void, ke_open_document, (void), { document.getElementById('open-file').click(); });
EM_JS(void, ke_set_save_name, (const char *name), { window.qetSaveName = UTF8ToString(name); });
EM_JS(void, ke_save_document, (void), { if (window.qetDownloadPrepared) window.qetDownloadPrepared(); });
EM_JS(int, ke_export_document, (int format), { return window.qetExport ? window.qetExport(format) : 0; });
EM_JS(void, ke_edit_text, (void), { if(window.qetEditText) window.qetEditText(); });
EM_JS(void, ke_edit_value, (const char *value,const char *caption,int flags,int limit,int request), {
    if(window.qetEditText) window.qetEditText({value:UTF8ToString(value),caption:UTF8ToString(caption),flags,limit,request});
});
#else
void ke_open_attachment(void) {
}

void ke_open_document(void) {
}

void ke_set_save_name(const char *name) {
    (void)name;
}

void ke_save_document(void) {
}

int ke_export_document(int format) {
    (void)format;
    return 0;
}

void ke_edit_text(void) {
}
void ke_edit_value(const char *value,const char *caption,int flags,int limit,int request) {
    (void)value;(void)caption;(void)flags;(void)limit;(void)request;
}
#endif
const char *ke_take_edit_value(int *request,int *accepted) {(void)request;(void)accepted;return NULL;}
#ifdef __EMSCRIPTEN__
EM_JS(int, ke_pending_events, (void), { return window.qetStateStorageResult || 0; });
#else
int ke_pending_events(void) {
    return 0;
}
#endif
const char *ke_saved_name(void) {
    return "";
}

int ke_take_save_result(void) {
    return 0;
}

int ke_take_export_result(void) {
    return 0;
}

int ke_export_folder(const char *source, const char *name) {
    (void)source; (void)name;
    return 0;
}

int ke_take_folder_export_result(void) {
    return 0;
}

const char *ke_take_open(void) {
    return NULL;
}

const char *ke_take_text(void) {
    return NULL;
}
#endif

#ifdef KENGINE_ALLOC_CHECK
#include <stddef.h>
static int ke_count_allocations, ke_allocation_calls;
void *__real_malloc(size_t);
void *__real_calloc(size_t, size_t);
void *__real_realloc(void *, size_t);

void *__wrap_malloc(size_t n) {
    if (ke_count_allocations)
        ++ke_allocation_calls;
    return __real_malloc(n);
}

void *__wrap_calloc(size_t n, size_t s) {
    if (ke_count_allocations)
        ++ke_allocation_calls;
    return __real_calloc(n, s);
}

void *__wrap_realloc(void *p, size_t n) {
    if (ke_count_allocations)
        ++ke_allocation_calls;
    return __real_realloc(p, n);
}

int ke_allocation_probe(int begin) {
    if (begin) {
        ke_allocation_calls = 0;
        ke_count_allocations = 1;
        return 0;
    }
    ke_count_allocations = 0;
    return ke_allocation_calls;
}
#else
int ke_allocation_probe(int begin) {
    (void)begin;
    return -1;
}
#endif

#ifdef __EMSCRIPTEN__
EM_JS(int, ke_state_storage_ready, (void), { return window.qetStateRestoreError ? 0 : 1; });
EM_JS(void, ke_flush_state_storage, (void), { if (window.qetPersistState) window.qetPersistState(); });
EM_JS(int, ke_flush_state_storage_ticket, (void), { return window.qetPersistState ? window.qetPersistState() : -1; });
EM_JS(int, ke_state_storage_status, (int ticket), { return window.qetStateStorageStatus ? window.qetStateStorageStatus(ticket) : -1; });
EM_JS(int, ke_take_state_storage_result, (void), { const result = window.qetStateStorageResult || 0; window.qetStateStorageResult = 0; return result; });
#else
int ke_state_storage_ready(void) {
    return 1;
}

void ke_flush_state_storage(void) {
}

int ke_flush_state_storage_ticket(void) {
    return 1;
}

int ke_state_storage_status(int ticket) {
    return ticket > 0 ? 1 : -1;
}

int ke_take_state_storage_result(void) {
    return 0;
}
#endif

#if defined(__EMSCRIPTEN__)
/* CSS exposes safe insets, but not camera rectangles. Android reports exact
 * rectangles; the browser supports explicit cutout= QA geometry and a centred
 * conservative fallback for a nonzero top inset in standalone/mobile pages. */
EM_JS(void, ke_screen_edges, (float *out), {
    if (typeof document === 'undefined') { HEAPF32.fill(0, out >> 2, (out >> 2) + 24); return; }
    var width = innerWidth, height = innerHeight, dots = devicePixelRatio || 1;
    var visualHeight = globalThis.visualViewport ? visualViewport.height : 0;
    var search = location.search, cache = globalThis.keScreenEdges;
    if (!cache || cache.width !== width || cache.height !== height || cache.dots !== dots || cache.visualHeight !== visualHeight || cache.search !== search) {
        var probe = document.getElementById('ke-safe-probe');
        if (!probe) {
            probe = document.createElement('div'); probe.id = 'ke-safe-probe';
            probe.style.cssText = 'position:fixed;visibility:hidden;pointer-events:none;padding:env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left)';
            document.body.appendChild(probe);
        }
        var style = getComputedStyle(probe), query = new URLSearchParams(location.search);
        var data = new Float32Array(24), ratio = devicePixelRatio || 1;
        // CSS millimetres use the standard96dpi; keep physical pixels here so
        // the logical UI zoom is removed once by system.screen_edges().
        data[7] = (96 / 25.4) * ratio;
        var safe = query.has('safe') ? query.get('safe').split(',').map(Number) :
            [parseFloat(style.paddingTop), parseFloat(style.paddingRight), parseFloat(style.paddingBottom), parseFloat(style.paddingLeft)];
        for (var i = 0; i < 4; i++) data[i] = Math.max(0, Number.isFinite(safe[i]) ? safe[i] : 0) * ratio;
        data[6] = (navigator.maxTouchPoints > 0 || query.has('safe') || query.has('cutout')) ? 1 : 0;
        var radius = Number(query.get('corner'));
        data[4] = Number.isFinite(radius) && radius > 0 ? radius * ratio : 0;
        var cuts = query.has('cutout') ? query.get('cutout').split(';') : [];
        if (!cuts.length && data[0] > 0) {
            var notchWidth = Math.min(210, innerWidth * 0.55);
            cuts = [[(innerWidth - notchWidth) / 2, 0, notchWidth, data[0] / ratio].join(',')];
        }
        for (var c = 0; c < cuts.length && data[5] < 4; c++) {
            var rect = cuts[c].split(',').map(Number);
            if (rect.length !== 4 || !rect.every(Number.isFinite) || rect[2] <= 0 || rect[3] <= 0) continue;
            var index = 8 + data[5] * 4;
            for (var j = 0; j < 4; j++) data[index + j] = rect[j] * ratio;
            data[5]++;
        }
        cache = globalThis.keScreenEdges = {width: width, height: height, dots: dots, visualHeight: visualHeight, search: search, data: data};
    }
    HEAPF32.set(cache.data, out >> 2);
});
#elif !defined(__ANDROID__)
void ke_screen_edges(float *out) {
    wnd_screen_edges(out);
}
#endif
