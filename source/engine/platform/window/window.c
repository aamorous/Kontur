// window.c — the window layer (window.h): what every platform shares (the
// state, the frame timing, events), then the platform's own code
// (window_<platform>.c, included at the end; window_apple.m on macOS and
// iOS, compiled as Objective-C). Compiled into the vendor library on its
// own (the build's c_units).
//
// The platform code began as sokol_app's (floooh/sokol, zlib licence:
// LICENSE beside this file).
#include "window.h"

#include <stdlib.h> // malloc, free
#include <stdio.h> // a fatal diagnostic when the application has no log callback
#include <string.h> // memset, strncmp
#include <stddef.h> // size_t
#include <math.h> // roundf

#define _wnd_def(val, def) (((val) == 0) ? (def) : (val))
#define _wnd_absf(a) (((a) < 0.0f) ? -(a) : (a))

#ifdef __cplusplus
#define _WND_STRUCT(TYPE, NAME) TYPE NAME = {}
#else
#define _WND_STRUCT(TYPE, NAME) TYPE NAME = {0}
#endif

#define _WND_MAX_TITLE_LENGTH (128)
#define _WND_FALLBACK_DEFAULT_WINDOW_WIDTH (640)
#define _WND_FALLBACK_DEFAULT_WINDOW_HEIGHT (480)

#if defined(__APPLE__)
#if !defined(__cplusplus)
#if __has_feature(objc_arc) && !__has_feature(objc_arc_fields)
#error "window.c requires __has_feature(objc_arc_field) if ARC is enabled (use a more recent compiler version)"
#endif
#endif
#define _WND_APPLE (1)
#include <TargetConditionals.h>
#if defined(TARGET_OS_IPHONE) && !TARGET_OS_IPHONE
#define _WND_MACOS (1)
#else
#define _WND_IOS (1)
#endif
#elif defined(__EMSCRIPTEN__)
#define _WND_EMSCRIPTEN (1)
#elif defined(_WIN32)
#define _WND_WIN32 (1)
#elif defined(__ANDROID__)
#define _WND_ANDROID (1)
#elif defined(__linux__) || defined(__unix__)
#define _WND_LINUX (1)
#else
#error "window.c: unknown platform"
#endif

#define WND_API_IMPL
#ifndef WND_ASSERT
#include <assert.h>
#define WND_ASSERT(c) assert(c)
#endif
#ifndef WND_UNREACHABLE
#define WND_UNREACHABLE WND_ASSERT(false)
#endif
#if defined(__GNUC__) || defined(__clang__)
#define _WND_PRIVATE __attribute__((unused)) static
#else
#define _WND_PRIVATE static
#endif
#define _WND_UNUSED(x) (void)(x)

#if defined(_WND_APPLE)
#if defined(_WND_MACOS)
#import <AppKit/AppKit.h>
#elif defined(_WND_IOS)
#import <UIKit/UIKit.h>
#endif
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/CADisplayLink.h>
#include <AvailabilityMacros.h>
#include <mach/mach_time.h>
#elif defined(_WND_EMSCRIPTEN)
#include <emscripten/emscripten.h>
#include <emscripten/html5.h>
#elif defined(_WND_WIN32)
#ifdef _MSC_VER
#pragma warning(push)
#pragma warning(disable : 4201) /* nonstandard extension used: nameless struct/union */
#pragma warning(disable : 4204) /* nonstandard extension used: non-constant aggregate initializer */
#pragma warning(disable : 4054) /* 'type cast': from function pointer */
#pragma warning(disable : 4055) /* 'type cast': from data pointer */
#pragma warning(disable : 4505) /* unreferenced local function has been removed */
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <windowsx.h>
#include <shellapi.h>
#include <stdio.h> /* freopen_s() */
#include <wchar.h> /* wcslen() */
#if defined(_MSC_VER)
#pragma comment(lib, "kernel32")
#pragma comment(lib, "user32")
#pragma comment(lib, "shell32") /* CommandLineToArgvW */
#pragma comment(lib, "gdi32")
#endif
#ifndef WM_MOUSEHWHEEL
#define WM_MOUSEHWHEEL (0x020E)
#endif
#ifndef WM_DPICHANGED
#define WM_DPICHANGED (0x02E0)
#endif
#elif defined(_WND_ANDROID)
#include <pthread.h>
#include <unistd.h>
#include <time.h>
#include <android/native_activity.h>
#include <android/looper.h>
#include "../android/jni.h"
#include <android/choreographer.h>
#elif defined(_WND_LINUX)
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/XKBlib.h>
#include <X11/keysym.h>
#include <X11/Xresource.h>
#include <X11/Xatom.h>
#include <X11/extensions/XInput2.h>
#include <X11/Xmd.h> /* CARD32 */
#include <limits.h> /* LONG_MAX */
#include <pthread.h>
#include <time.h>
#include <poll.h>
#endif

#if defined(_WND_APPLE)
#define _WND_CLEAR_ARC_STRUCT(type, item) \
    { item = (type){0}; }
#else
#define _WND_CLEAR_ARC_STRUCT(type, item) \
    { _wnd_clear(&item, sizeof(item)); }
#endif

// ---------------------------------------------------------------------------
// Frame timing: the time between frames, smoothed.
// ---------------------------------------------------------------------------

typedef struct {
#if defined(_WND_APPLE)
    struct {
        mach_timebase_info_data_t timebase;
        uint64_t start;
    } mach;
#elif defined(_WND_EMSCRIPTEN)
    int _dummy;
#elif defined(_WND_WIN32)
    struct {
        LARGE_INTEGER freq;
        LARGE_INTEGER start;
    } win;
#else // Linux, Android
    struct {
        uint64_t start;
    } posix;
#endif
} _wnd_timestamp_t;

_WND_PRIVATE int64_t _wnd_int64_muldiv(int64_t value, int64_t numer, int64_t denom) {
    int64_t q = value / denom;
    int64_t r = value % denom;
    return q * numer + r * numer / denom;
}

_WND_PRIVATE void _wnd_timestamp_init(_wnd_timestamp_t *ts) {
#if defined(_WND_APPLE)
    mach_timebase_info(&ts->mach.timebase);
    ts->mach.start = mach_absolute_time();
#elif defined(_WND_EMSCRIPTEN)
    (void)ts;
#elif defined(_WND_WIN32)
    QueryPerformanceFrequency(&ts->win.freq);
    QueryPerformanceCounter(&ts->win.start);
#else
    struct timespec tspec;
    clock_gettime(CLOCK_MONOTONIC, &tspec);
    ts->posix.start = (uint64_t)tspec.tv_sec * 1000000000 + (uint64_t)tspec.tv_nsec;
#endif
}

_WND_PRIVATE double _wnd_timestamp_now(_wnd_timestamp_t *ts) {
#if defined(_WND_APPLE)
    const uint64_t traw = mach_absolute_time() - ts->mach.start;
    const uint64_t now = (uint64_t)_wnd_int64_muldiv((int64_t)traw, (int64_t)ts->mach.timebase.numer, (int64_t)ts->mach.timebase.denom);
    return (double)now / 1000000000.0;
#elif defined(_WND_EMSCRIPTEN)
    (void)ts;
    WND_ASSERT(false);
    return 0.0;
#elif defined(_WND_WIN32)
    LARGE_INTEGER qpc;
    QueryPerformanceCounter(&qpc);
    const uint64_t now = (uint64_t)_wnd_int64_muldiv(qpc.QuadPart - ts->win.start.QuadPart, 1000000000, ts->win.freq.QuadPart);
    return (double)now / 1000000000.0;
#else
    struct timespec tspec;
    clock_gettime(CLOCK_MONOTONIC, &tspec);
    const uint64_t now = ((uint64_t)tspec.tv_sec * 1000000000 + (uint64_t)tspec.tv_nsec) - ts->posix.start;
    return (double)now / 1000000000.0;
#endif
}

typedef struct {
    _wnd_timestamp_t timestamp;
    double dt_min; // min clamp value for unfiltered time delta (seconds)
    double dt_max; // max clamp value for unfiltered time delta (seconds)
    double dt_threshold; // a delta this far off resets the filter
    double alpha; // smoothing constant, lower values smoother
    double last; // last absolute time in seconds
    double dt; // unfiltered frame delta in seconds, clamped
    double ema; // intermediate ema-filter result
    double smooth_dt; // smoothed frame delta in seconds
} _wnd_timing_t;

_WND_PRIVATE void _wnd_timing_init(_wnd_timing_t *t) {
    _wnd_timestamp_init(&t->timestamp);
    t->dt_min = 0.000001;
    t->dt_max = 0.1;
    t->dt_threshold = 0.004;
    t->alpha = 0.025;
    t->dt = 1.0 / 60.0;
    t->ema = t->dt;
    t->smooth_dt = t->dt;
}

_WND_PRIVATE double _wnd_timing_clamp(_wnd_timing_t *t, double dt) {
    if (dt < t->dt_min) {
        return t->dt_min;
    } else if (dt > t->dt_max) {
        return t->dt_max;
    } else {
        return dt;
    }
}

_WND_PRIVATE void _wnd_timing_delta(_wnd_timing_t *t, double dt) {
    dt = _wnd_timing_clamp(t, dt);
    t->dt = dt;
    const double error = fabs(dt - t->smooth_dt);
    if (error > t->dt_threshold) {
        t->ema = dt;
        t->smooth_dt = dt;
    } else {
        t->ema = t->ema + t->alpha * (dt - t->ema);
        t->smooth_dt = _wnd_timing_clamp(t, t->ema);
    }
}

_WND_PRIVATE void _wnd_timing_update(_wnd_timing_t *t, double external_now) {
    double now;
    if (external_now == 0.0) {
        now = _wnd_timestamp_now(&t->timestamp);
    } else {
        now = external_now;
    }
    if (t->last > 0.0) {
        double dt = now - t->last;
        _wnd_timing_delta(t, dt);
    }
    t->last = now;
}

_WND_PRIVATE double _wnd_timing_get(_wnd_timing_t *t) {
    return t->smooth_dt;
}

// ---------------------------------------------------------------------------
// The platforms' state
// ---------------------------------------------------------------------------

#if defined(_WND_APPLE)
// the view's CAMetalLayer (bgfx draws into it) and the display link that
// paces the frames (its timestamps are steady: they're the frame timing)
typedef struct {
    CAMetalLayer *layer;
    CADisplayLink *display_link;

    struct {
        CFTimeInterval timestamp;
        CFTimeInterval frame_duration_sec;
    } timing;
#if defined(_WND_MACOS)
    NSTimer *obscured_timer; // frames while the window is hidden (no display link then)
#endif
} _wnd_mtl_t;
#endif

#if defined(_WND_MACOS)
@interface _wnd_macos_app_delegate : NSObject <NSApplicationDelegate>
@end
@interface _wnd_macos_window : NSWindow
@end
@interface _wnd_macos_window_delegate : NSObject <NSWindowDelegate>
@end
@interface _wnd_macos_view : NSView
- (void)displayLinkFired:(id)sender;
- (void)obscuredTimerFired:(NSTimer *)timer;
@end

typedef struct {
    uint32_t flags_changed_store;
    uint8_t mouse_buttons;
    NSWindow *window;
    NSTrackingArea *tracking_area;
    id keyup_monitor;
    _wnd_macos_app_delegate *app_dlg;
    _wnd_macos_window_delegate *win_dlg;
    _wnd_macos_view *view;
} _wnd_macos_t;
#endif // _WND_MACOS

#if defined(_WND_IOS)
@interface _wnd_scene_delegate : NSObject <UIApplicationDelegate, UIWindowSceneDelegate>
;
@end
@interface _wnd_textfield_dlg : NSObject <UITextFieldDelegate>
- (void)keyboardWasShown:(NSNotification *)notif;
- (void)keyboardWillBeHidden:(NSNotification *)notif;
- (void)keyboardDidChangeFrame:(NSNotification *)notif;
@end
@interface _wnd_ios_view : UIView
- (void)displayLinkFired:(id)sender;
@end

typedef struct {
    UIWindow *window;
    _wnd_ios_view *view;
    UITextField *textfield;
    _wnd_textfield_dlg *textfield_dlg;
    UIViewController *view_ctrl;
    bool suspended;
} _wnd_ios_t;
#endif // _WND_IOS

#if defined(_WND_EMSCRIPTEN)
typedef struct {
    bool mouse_lock_requested;
    uint16_t mouse_buttons;
} _wnd_emsc_t;
#endif // _WND_EMSCRIPTEN

#if defined(_WND_WIN32)
#ifndef DPI_ENUMS_DECLARED
typedef enum PROCESS_DPI_AWARENESS {
    PROCESS_DPI_UNAWARE = 0,
    PROCESS_SYSTEM_DPI_AWARE = 1,
    PROCESS_PER_MONITOR_DPI_AWARE = 2
} PROCESS_DPI_AWARENESS;

typedef enum MONITOR_DPI_TYPE {
    MDT_EFFECTIVE_DPI = 0,
    MDT_ANGULAR_DPI = 1,
    MDT_RAW_DPI = 2,
    MDT_DEFAULT = MDT_EFFECTIVE_DPI
} MONITOR_DPI_TYPE;
#endif // DPI_ENUMS_DECLARED

typedef struct {
    bool aware;
    float content_scale;
    float window_scale;
    float mouse_scale;
} _wnd_win32_dpi_t;

typedef struct {
    HWND hwnd;
    HMONITOR hmonitor;
    HDC dc;
    UINT orig_codepage;
    WCHAR surrogate;
    RECT stored_window_rect; // the window's place before fullscreen
    DWORD stored_window_style; // preserve custom borderless/resizable frames
    bool is_win10_or_greater;
    bool in_create_window;
    bool iconified;
    _wnd_win32_dpi_t dpi;

    struct {
        struct {
            LONG pos_x, pos_y;
            bool pos_valid;
        } lock;

        struct {
            LONG pos_x, pos_y;
            bool pos_valid;
        } raw_input;

        bool requested_lock;
        bool tracked;
        uint8_t capture_mask;
    } mouse;

    struct {
        size_t size;
        void *ptr;
    } raw_input_data;
} _wnd_win32_t;
#endif // _WND_WIN32

#if defined(_WND_ANDROID)
typedef enum {
    _WND_ANDROID_MSG_CREATE,
    _WND_ANDROID_MSG_RESUME,
    _WND_ANDROID_MSG_PAUSE,
    _WND_ANDROID_MSG_FOCUS,
    _WND_ANDROID_MSG_NO_FOCUS,
    _WND_ANDROID_MSG_SET_NATIVE_WINDOW,
    _WND_ANDROID_MSG_SET_INPUT_QUEUE,
    _WND_ANDROID_MSG_INPUT_BATCH,
    _WND_ANDROID_MSG_RESIZE,
    _WND_ANDROID_MSG_LOW_MEMORY,
    _WND_ANDROID_MSG_DESTROY,
} _wnd_android_msg_t;

typedef struct {
    pthread_t thread;
    pthread_mutex_t mutex;
    pthread_cond_t cond;
    int read_from_main_fd;
    int write_from_main_fd;
} _wnd_android_pt_t;

typedef struct {
    ANativeWindow *window;
    AInputQueue *input;
} _wnd_android_resources_t;

typedef struct {
    ANativeActivity *activity;
    _wnd_android_pt_t pt;
    _wnd_android_resources_t pending;
    _wnd_android_resources_t current;
    ALooper *looper;
    ALooper *input_looper;
    bool is_thread_started;
    bool is_thread_stopping;
    bool is_thread_stopped;
    bool has_created;
    bool has_resumed;
    bool has_focus;
    int64_t frame_vsync_ns;
    int64_t pending_vsync_ns;
    AChoreographer *choreographer;
    bool frame_callback_in_flight;
    bool frame_ready;
} _wnd_android_t;
#endif // _WND_ANDROID

#if defined(_WND_LINUX)
#define _WND_X11_MAX_X11_KEYCODES (256)

typedef struct {
    bool available;
    int major_opcode;
    int event_base;
    int error_base;
    int major;
    int minor;
} _wnd_xi_t;

typedef struct {
    uint8_t mouse_buttons;
    Display *display;
    int screen;
    Window root;
    Colormap colormap;
    Window window;
    bool window_focused;
    Cursor hidden_cursor;
    int window_state;
    float dpi;
    bool requested_mouse_lock;
    unsigned char error_code;
    Atom UTF8_STRING;
    Atom CLIPBOARD;
    Atom TARGETS;
    Atom WM_PROTOCOLS;
    Atom WM_DELETE_WINDOW;
    Atom WM_STATE;
    Atom NET_WM_NAME;
    Atom NET_WM_ICON_NAME;
    Atom NET_WM_STATE;
    Atom NET_WM_STATE_FULLSCREEN;
    _wnd_xi_t xi;
    // keycodes are in [8, 255]
    bool key_repeat[_WND_X11_MAX_X11_KEYCODES];
} _wnd_x11_t;
#endif // _WND_LINUX

typedef struct {
    bool enabled;
    int buf_size;
    char *buffer;
} _wnd_clipboard_t;

typedef struct {
    float x, y;
    float dx, dy;
    bool shown;
    bool locked;
    bool pos_valid;
} _wnd_mouse_t;

typedef struct {
    wnd_desc desc;
    bool valid;
    bool fullscreen; // the current fullscreen state
    bool first_frame;
    bool init_called;
    bool cleanup_called;
    bool quit_requested;
    bool quit_ordered;
    bool onscreen_keyboard_shown;
    int window_width;
    int window_height;
    int framebuffer_width;
    int framebuffer_height;
    float dpi_scale;
    uint64_t frame_count;
    wnd_event event;
    _wnd_mouse_t mouse;
    _wnd_clipboard_t clipboard;
    _wnd_timing_t timing;
#if defined(_WND_APPLE)
    _wnd_mtl_t mtl;
#endif
#if defined(_WND_MACOS)
    _wnd_macos_t macos;
#elif defined(_WND_IOS)
    _wnd_ios_t ios;
#elif defined(_WND_EMSCRIPTEN)
    _wnd_emsc_t emsc;
#elif defined(_WND_WIN32)
    _wnd_win32_t win32;
#elif defined(_WND_ANDROID)
    _wnd_android_t android;
#elif defined(_WND_LINUX)
    _wnd_x11_t x11;
#endif
    char html5_canvas_selector[_WND_MAX_TITLE_LENGTH];
    char window_title[_WND_MAX_TITLE_LENGTH]; // UTF-8
    wchar_t window_title_wide[_WND_MAX_TITLE_LENGTH]; // UTF-32 or UCS-2
    wnd_keycode keycodes[WND_MAX_KEYCODES];
} _wnd_t;

static _wnd_t _wnd;

// ---------------------------------------------------------------------------
// Messages: the item's name (and a text, where there is one) to desc.log_cb
// ---------------------------------------------------------------------------

#define _WND_PANIC(code) _wnd_log(0, #code, 0, __LINE__)
#define _WND_ERROR(code) _wnd_log(1, #code, 0, __LINE__)
#define _WND_WARN(code) _wnd_log(2, #code, 0, __LINE__)
#define _WND_INFO(code) _wnd_log(3, #code, 0, __LINE__)
#define _WND_PANIC_MSG(code, msg) _wnd_log(0, #code, msg, __LINE__)
#define _WND_ERROR_MSG(code, msg) _wnd_log(1, #code, msg, __LINE__)
#define _WND_WARN_MSG(code, msg) _wnd_log(2, #code, msg, __LINE__)
#define _WND_INFO_MSG(code, msg) _wnd_log(3, #code, msg, __LINE__)

static void _wnd_log(uint32_t log_level, const char *item, const char *msg, uint32_t line_nr) {
    if (_wnd.desc.log_cb) {
        if (msg) {
            char buf[256];
            size_t n = strlen(item);
            if (n > 120)
                n = 120;
            memcpy(buf, item, n);
            buf[n++] = ':';
            buf[n++] = ' ';
            size_t m = strlen(msg);
            if (m > sizeof(buf) - n - 1)
                m = sizeof(buf) - n - 1;
            memcpy(buf + n, msg, m);
            buf[n + m] = 0;
            _wnd.desc.log_cb(log_level, buf, line_nr);
        } else {
            _wnd.desc.log_cb(log_level, item, line_nr);
        }
    } else if (log_level == 0) {
        fprintf(stderr, "window: %s%s%s (line %u)\n", item, msg ? ": " : "", msg ? msg : "", line_nr);
    }
    if (log_level == 0) {
        abort(); // a panic: going on would be undefined behaviour
    }
}

// ---------------------------------------------------------------------------
// Memory and helpers
// ---------------------------------------------------------------------------

_WND_PRIVATE void _wnd_clear(void *ptr, size_t size) {
    WND_ASSERT(ptr && (size > 0));
    memset(ptr, 0, size);
}

_WND_PRIVATE void *_wnd_malloc(size_t size) {
    WND_ASSERT(size > 0);
    void *ptr = malloc(size);
    if (0 == ptr) {
        _WND_PANIC(MALLOC_FAILED);
    }
    return ptr;
}

_WND_PRIVATE void *_wnd_malloc_clear(size_t size) {
    void *ptr = _wnd_malloc(size);
    _wnd_clear(ptr, size);
    return ptr;
}

_WND_PRIVATE void _wnd_free(void *ptr) {
    free(ptr);
}

// round float to int and at least 1
_WND_PRIVATE int _wnd_roundf_gzero(float f) {
    int val = (int)roundf(f);
    if (val <= 0) {
        val = 1;
    }
    return val;
}

_WND_PRIVATE void _wnd_call_init(void) {
    if (_wnd.desc.init_cb) {
        _wnd.desc.init_cb();
    }
    _wnd.init_called = true;
}

_WND_PRIVATE void _wnd_call_frame(void) {
    if (_wnd.init_called && !_wnd.cleanup_called) {
        if (_wnd.desc.frame_cb) {
            _wnd.desc.frame_cb();
        }
    }
}

_WND_PRIVATE void _wnd_call_cleanup(void) {
    if (!_wnd.cleanup_called) {
        if (_wnd.desc.cleanup_cb) {
            _wnd.desc.cleanup_cb();
        }
        _wnd.cleanup_called = true;
    }
}

// (always false: the engine handles every event it's given, and a browser
// event goes on to the page either way)
_WND_PRIVATE bool _wnd_call_event(const wnd_event *e) {
    if (!_wnd.cleanup_called) {
        if (_wnd.desc.event_cb) {
            _wnd.desc.event_cb(e);
        }
    }
    return false;
}

// A string into a fixed size buffer, always zero-terminated (src_len 0:
// zero-terminated src). False if it was cut short.
_WND_PRIVATE bool _wnd_strcpy_range(const char *src, size_t src_len, char *dst, size_t dst_buf_len) {
    WND_ASSERT(src && dst && (dst_buf_len > 0));
    if (0 == src_len) {
        src_len = dst_buf_len;
    }
    char *const end = &(dst[dst_buf_len - 1]);
    char c = 0;
    for (size_t i = 0; i < dst_buf_len; i++) {
        c = *src;
        if (i >= src_len) {
            c = 0;
        }
        if (c != 0) {
            src++;
        }
        *dst++ = c;
    }
    if (c != 0) {
        *end = 0;
        return false;
    } else {
        return true;
    }
}

_WND_PRIVATE bool _wnd_strcpy(const char *src, char *dst, size_t dst_buf_len) {
    return _wnd_strcpy_range(src, 0, dst, dst_buf_len);
}

_WND_PRIVATE wnd_desc _wnd_desc_defaults(const wnd_desc *desc) {
    wnd_desc res = *desc;
    res.html5_canvas_selector = _wnd_def(res.html5_canvas_selector, "#canvas");
    res.window_title = _wnd_def(res.window_title, "engine");
    return res;
}

_WND_PRIVATE void _wnd_init_state(const wnd_desc *desc) {
    WND_ASSERT(desc);
    WND_ASSERT(desc->width >= 0);
    WND_ASSERT(desc->height >= 0);
    WND_ASSERT(desc->clipboard_size >= 0);
    _WND_CLEAR_ARC_STRUCT(_wnd_t, _wnd);
    _wnd.desc = _wnd_desc_defaults(desc);
    _wnd.first_frame = true;
    // (desc.width/height may be 0: the platforms pick a size then)
    _wnd.window_width = _wnd.desc.width;
    _wnd.window_height = _wnd.desc.height;
    _wnd.framebuffer_width = _wnd.window_width;
    _wnd.framebuffer_height = _wnd.window_height;
    _wnd_strcpy(_wnd.desc.html5_canvas_selector, _wnd.html5_canvas_selector, sizeof(_wnd.html5_canvas_selector));
    _wnd.desc.html5_canvas_selector = _wnd.html5_canvas_selector;
    _wnd.clipboard.enabled = _wnd.desc.clipboard_size > 0;
    if (_wnd.clipboard.enabled) {
        _wnd.clipboard.buf_size = _wnd.desc.clipboard_size;
        _wnd.clipboard.buffer = (char *)_wnd_malloc_clear((size_t)_wnd.clipboard.buf_size);
    }
    _wnd_strcpy(_wnd.desc.window_title, _wnd.window_title, sizeof(_wnd.window_title));
    _wnd.desc.window_title = _wnd.window_title;
    _wnd.dpi_scale = 1.0f;
    _wnd.fullscreen = _wnd.desc.fullscreen;
    _wnd.mouse.shown = true;
    _wnd_timing_init(&_wnd.timing);
}

_WND_PRIVATE void _wnd_discard_state(void) {
    if (_wnd.clipboard.enabled) {
        WND_ASSERT(_wnd.clipboard.buffer);
        _wnd_free((void *)_wnd.clipboard.buffer);
    }
    _WND_CLEAR_ARC_STRUCT(_wnd_t, _wnd);
}

_WND_PRIVATE void _wnd_init_event(wnd_event_type type) {
    _wnd_clear(&_wnd.event, sizeof(_wnd.event));
    _wnd.event.type = type;
    _wnd.event.frame_count = _wnd.frame_count;
    _wnd.event.mouse_button = WND_MOUSEBUTTON_INVALID;
    _wnd.event.window_width = _wnd.window_width;
    _wnd.event.window_height = _wnd.window_height;
    _wnd.event.framebuffer_width = _wnd.framebuffer_width;
    _wnd.event.framebuffer_height = _wnd.framebuffer_height;
    _wnd.event.mouse_x = _wnd.mouse.x;
    _wnd.event.mouse_y = _wnd.mouse.y;
    _wnd.event.mouse_dx = _wnd.mouse.dx;
    _wnd.event.mouse_dy = _wnd.mouse.dy;
}

// events only once there's an event callback and init has run
_WND_PRIVATE bool _wnd_events_enabled(void) {
    return _wnd.desc.event_cb && _wnd.init_called && !_wnd.cleanup_called;
}

_WND_PRIVATE wnd_keycode _wnd_translate_key(int scan_code) {
    if ((scan_code >= 0) && (scan_code < WND_MAX_KEYCODES)) {
        return _wnd.keycodes[scan_code];
    } else {
        return WND_KEYCODE_INVALID;
    }
}

_WND_PRIVATE void _wnd_frame(void) {
    if (_wnd.first_frame) {
        _wnd.first_frame = false;
        _wnd_call_init();
    }
    _wnd_call_frame();
    _wnd.frame_count++;
}

// ---------------------------------------------------------------------------
// The platform
// ---------------------------------------------------------------------------

#if defined(_WND_APPLE)
#include "window_apple.m"
#elif defined(_WND_EMSCRIPTEN)
#include "window_web.c"
#elif defined(_WND_WIN32)
#include "window_win32.c"
#elif defined(_WND_ANDROID)
#include "window_android.c"
#elif defined(_WND_LINUX)
#include "window_linux.c"
#endif

// ---------------------------------------------------------------------------
// window.h
// ---------------------------------------------------------------------------

WND_API_IMPL void wnd_run(const wnd_desc *desc) {
    WND_ASSERT(desc);
#if defined(_WND_MACOS)
    _wnd_macos_run(desc);
#elif defined(_WND_IOS)
    _wnd_ios_run(desc);
#elif defined(_WND_EMSCRIPTEN)
    _wnd_emsc_run(desc);
#elif defined(_WND_WIN32)
    _wnd_win32_run(desc);
#elif defined(_WND_LINUX)
    _wnd_linux_run(desc);
#else
    (void)desc; // Android: the activity runs it (window_android.c)
#endif
}

WND_API_IMPL uint64_t wnd_frame_count(void) {
    return _wnd.frame_count;
}

WND_API_IMPL double wnd_frame_duration(void) {
#if defined(_WND_MACOS)
    return _wnd_macos_mtl_timing_frame_duration();
#elif defined(_WND_IOS)
    return _wnd_ios_mtl_timing_frame_duration();
#else
    return _wnd_timing_get(&_wnd.timing);
#endif
}

WND_API_IMPL int wnd_width(void) {
    return (_wnd.framebuffer_width > 0) ? _wnd.framebuffer_width : 1;
}

WND_API_IMPL int wnd_height(void) {
    return (_wnd.framebuffer_height > 0) ? _wnd.framebuffer_height : 1;
}

WND_API_IMPL float wnd_dpi_scale(void) {
    return _wnd.dpi_scale;
}

WND_API_IMPL void wnd_show_keyboard(bool show) {
#if defined(_WND_IOS)
    _wnd_ios_show_keyboard(show);
#else
    _WND_UNUSED(show);
#endif
}

WND_API_IMPL bool wnd_can_toggle_fullscreen(void) {
#if defined(_WND_EMSCRIPTEN)
    return wnd_js_can_toggle_fullscreen();
#elif defined(_WND_MACOS) || defined(_WND_WIN32) || defined(_WND_LINUX)
    return true;
#else
    return false;
#endif
}

WND_API_IMPL bool wnd_is_fullscreen(void) {
    return _wnd.fullscreen;
}

WND_API_IMPL void wnd_toggle_fullscreen(void) {
#if defined(_WND_MACOS)
    _wnd_macos_toggle_fullscreen();
#elif defined(_WND_WIN32)
    _wnd_win32_toggle_fullscreen();
#elif defined(_WND_LINUX)
    _wnd_x11_toggle_fullscreen();
#elif defined(_WND_EMSCRIPTEN)
    _wnd_emsc_toggle_fullscreen();
#endif
}

WND_API_IMPL void wnd_maximize(void) {
#if defined(_WND_WIN32)
    if (_wnd.win32.hwnd && !_wnd.fullscreen) ShowWindow(_wnd.win32.hwnd, SW_MAXIMIZE);
#elif defined(_WND_MACOS)
    if (_wnd.macos.window && !_wnd.fullscreen && ![_wnd.macos.window isZoomed]) [_wnd.macos.window zoom:nil];
#elif defined(_WND_LINUX)
    if (_wnd.x11.display && _wnd.x11.window && !_wnd.fullscreen) {
        Atom state = XInternAtom(_wnd.x11.display, "_NET_WM_STATE", False);
        Atom vertical = XInternAtom(_wnd.x11.display, "_NET_WM_STATE_MAXIMIZED_VERT", False);
        Atom horizontal = XInternAtom(_wnd.x11.display, "_NET_WM_STATE_MAXIMIZED_HORZ", False);
        _wnd_x11_send_event(state, 1, vertical, horizontal, 1, 0);
        XFlush(_wnd.x11.display);
    }
#endif
}

// (doesn't "stack" like the Win32 or macOS calls do)
WND_API_IMPL void wnd_show_mouse(bool show) {
    if (_wnd.mouse.shown != show) {
#if defined(_WND_MACOS)
        _wnd_macos_update_cursor(show);
#elif defined(_WND_WIN32)
        _wnd_win32_update_cursor(show, false);
#elif defined(_WND_LINUX)
        _wnd_x11_update_cursor(show);
#elif defined(_WND_EMSCRIPTEN)
        _wnd_emsc_update_cursor(show);
#endif
        _wnd.mouse.shown = show;
    }
}

WND_API_IMPL void wnd_lock_mouse(bool lock) {
#if defined(_WND_MACOS)
    _wnd_macos_lock_mouse(lock);
#elif defined(_WND_EMSCRIPTEN)
    _wnd_emsc_lock_mouse(lock);
#elif defined(_WND_WIN32)
    _wnd_win32_lock_mouse(lock);
#elif defined(_WND_LINUX)
    _wnd_x11_lock_mouse(lock);
#else
    _wnd.mouse.locked = lock;
#endif
}

WND_API_IMPL bool wnd_mouse_locked(void) {
    return _wnd.mouse.locked;
}

WND_API_IMPL void wnd_quit(void) {
    _wnd.quit_ordered = true;
}

WND_API_IMPL void wnd_cancel_quit(void) {
    _wnd.quit_requested = false;
}

// (in a browser only from inside an event handler)
WND_API_IMPL bool wnd_try_set_clipboard_string(const char *str) {
    if (!_wnd.clipboard.enabled) {
        return false;
    }
    WND_ASSERT(str);
#if defined(_WND_ANDROID)
    size_t len = strlen(str);
    if (len >= (size_t)_wnd.clipboard.buf_size) {
        _WND_ERROR(CLIPBOARD_STRING_TOO_BIG);
        return false;
    }
    return engine_android_set_clipboard(_wnd.android.activity, str, (int)len) != 0;
#else
#if defined(_WND_MACOS)
    _wnd_macos_set_clipboard_string(str);
#elif defined(_WND_EMSCRIPTEN)
    if (!_wnd_emsc_set_clipboard_string(str)) {
        return false;
    }
#elif defined(_WND_WIN32)
    _wnd_win32_set_clipboard_string(str);
#elif defined(_WND_LINUX)
    _wnd_x11_set_clipboard_string(str);
#endif
    _wnd_strcpy(str, _wnd.clipboard.buffer, (size_t)_wnd.clipboard.buf_size);
    return true;
#endif
}

WND_API_IMPL void wnd_set_clipboard_string(const char *str) {
    (void)wnd_try_set_clipboard_string(str);
}

WND_API_IMPL const char *wnd_get_clipboard_string(void) {
    if (!_wnd.clipboard.enabled) {
        return "";
    }
#if defined(_WND_MACOS)
    return _wnd_macos_get_clipboard_string();
#elif defined(_WND_WIN32)
    return _wnd_win32_get_clipboard_string();
#elif defined(_WND_LINUX)
    return _wnd_x11_get_clipboard_string();
#elif defined(_WND_ANDROID)
    engine_android_get_clipboard(_wnd.android.activity, _wnd.clipboard.buffer, _wnd.clipboard.buf_size);
#endif
    return _wnd.clipboard.buffer;
}

WND_API_IMPL void *wnd_native_window(void) {
#if defined(_WND_APPLE)
    return (__bridge void *)_wnd.mtl.layer;
#elif defined(_WND_EMSCRIPTEN)
    return (void *)_wnd.html5_canvas_selector;
#elif defined(_WND_WIN32)
    return (void *)_wnd.win32.hwnd;
#elif defined(_WND_ANDROID)
    return (void *)_wnd.android.current.window;
#elif defined(_WND_LINUX)
    return (void *)(uintptr_t)_wnd.x11.window;
#endif
}

WND_API_IMPL void *wnd_native_display(void) {
#if defined(_WND_LINUX)
    return (void *)_wnd.x11.display;
#else
    return 0;
#endif
}

WND_API_IMPL void wnd_screen_edges(float *out) {
    if (!out)
        return;
    memset(out, 0, 24 * sizeof *out);
#if defined(_WND_IOS)
    out[6] = 1;
    if (_wnd.ios.view) {
        UIEdgeInsets safe = _wnd.ios.view.safeAreaInsets;
        float scale = _wnd.dpi_scale > 0 ? _wnd.dpi_scale : 1;
        out[0] = safe.top * scale;
        out[1] = safe.right * scale;
        out[2] = safe.bottom * scale;
        out[3] = safe.left * scale;
        if (safe.top > 0) {
            /* UIKit exposes safe insets, not the camera outline. */
            float width = fminf(210, _wnd.window_width * 0.55f);
            out[5] = 1;
            out[8] = (_wnd.window_width - width) * scale / 2;
            out[9] = 0;
            out[10] = width * scale;
            out[11] = safe.top * scale;
        }
    }
#endif
}

// (callable from wnd_main already)
WND_API_IMPL const void *wnd_android_get_native_activity(void) {
#if defined(_WND_ANDROID)
    return (void *)_wnd.android.activity;
#else
    return 0;
#endif
}
