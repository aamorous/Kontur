#ifndef KONTUR_ANDROID_JNI_H
#define KONTUR_ANDROID_JNI_H
#include <stdint.h>
#include <android/native_activity.h>
void engine_android_vibrate(ANativeActivity *activity, int ms);
/* Only on the UI thread, inside a NativeActivity callback. */
int engine_android_ui_window_focus(ANativeActivity *activity);
/* Owned by one window looper, never shared across Activity lifetimes. */
typedef struct {
    JNIEnv *env;
    int attached;
} EngineAndroidLoop;
void engine_android_begin_turn(ANativeActivity *activity, EngineAndroidLoop *loop);
void engine_android_end_loop(ANativeActivity *activity, EngineAndroidLoop *loop);
int engine_android_safe_area(ANativeActivity *activity, int *out);
void engine_android_watch_screen(ANativeActivity *activity);
void engine_android_window_palette(ANativeActivity *activity, unsigned background, unsigned navigation);
void engine_android_system_bar_icons(ANativeActivity *activity, int dark_status, int dark_navigation);
/* Per node: id, left, top, right, bottom, flags, UTF-8 offset, UTF-8 length. */
void engine_android_publish_accessibility(ANativeActivity *activity, int context, int width, int height,
    const int32_t *records, int count, const unsigned char *labels, int labels_len);
int engine_android_accessibility_pending(void);
int engine_android_take_accessibility_click(int32_t *id, int32_t *context);
/* Game-thread teardown before its looper exits; safe to call repeatedly. */
void engine_android_release(ANativeActivity *activity);
int engine_android_open_https(ANativeActivity *activity, const char *url, int size);
int engine_android_open_downloads(ANativeActivity *activity);
int engine_android_launch_package(ANativeActivity *activity, const char *name);
int engine_android_download_directory(ANativeActivity *activity, char *path, int capacity);
int64_t engine_android_download(ANativeActivity *activity, const char *url, const char *filename);
int engine_android_download_status(ANativeActivity *activity, int64_t download_id);
int engine_android_resource_info(ANativeActivity *activity, int64_t *memory);
int engine_android_low_memory(ANativeActivity *activity);
void engine_android_thermal_start(void);
int engine_android_thermal_status(void);
void engine_android_thermal_stop(void);
/* Return 0 if unavailable, 1 for a tintable mask or 2 for a color glyph. */
int engine_android_glyph(ANativeActivity *activity, int code, int side, unsigned char *rgba, int capacity);
int engine_android_set_clipboard(ANativeActivity *activity, const char *text, int size);
void engine_android_get_clipboard(ANativeActivity *activity, char *buf, int size);
int engine_android_online(ANativeActivity *activity);
int engine_android_model(ANativeActivity *activity, char *buf, int size);
int engine_android_battery(ANativeActivity *activity, float *level, int *charging);
int engine_android_text_show(ANativeActivity *activity, const unsigned char *text, int len, int caret, int anchor, int limit, int readonly, int multiline, int secret, int auto_indent);
void engine_android_text_hide(ANativeActivity *activity);
void engine_android_text_relay(ANativeActivity *activity, int multiline, int secret);
void engine_android_text_caret(ANativeActivity *activity, int caret, int anchor);
int engine_android_density(ANativeActivity *activity);
int engine_android_keyboard(ANativeActivity *activity);
int engine_android_keyboard_active(ANativeActivity *activity);
void engine_android_text_menu(ANativeActivity *activity, int x, int y, int w, int h);
void engine_android_text_handle(ANativeActivity *activity, int which, unsigned char *buf, int max_w, int max_h, int *size);
void engine_android_text_key(ANativeActivity *activity, int action, int code, int meta);
int engine_android_text_take(ANativeActivity *activity, char *buf, int size, int *edit);
int engine_android_device(ANativeActivity *activity, char *lang, int lang_size, float *out);
int engine_android_notify_allowed(ANativeActivity *activity);
int engine_android_mic_permission(ANativeActivity *activity, int ask);
void engine_android_notify_ask(ANativeActivity *activity);
int engine_android_notify(ANativeActivity *activity, int id, const unsigned char *title, int title_len, const unsigned char *text, int text_len, float seconds);
void engine_android_notify_cancel(ANativeActivity *activity, int id);
int engine_android_pay(ANativeActivity *activity, int op, const unsigned char *arg, int arg_len, int flag, char *out, int out_size);
void engine_android_motion(int on);
void engine_android_watch_gyro(void (*callback)(void));
int engine_android_gyro_rate(int hz);
int engine_android_gyro_samples(float *out, int capacity);
int engine_android_motion_read(float *out);
void engine_android_files(ANativeActivity *activity, int mode, const unsigned char *name, int name_len, const unsigned char *title, int title_len);
int engine_android_pick(ANativeActivity *activity, int mode, const unsigned char *name, int name_len, const unsigned char *title, int title_len, int max_bytes);
#endif
