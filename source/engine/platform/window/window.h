// window.h — the engine's window, input and main loop on every platform:
// Windows (Win32), Linux (X11), macOS (Cocoa), iOS (UIKit), Android
// (NativeActivity) and the browser (Emscripten's html5 events on #canvas).
// It makes the window and reports what happens to it; it draws nothing:
// kengine's gfx backends draw into the surface exposed by this adapter.
//
// Its platform code began as sokol_app's (floooh/sokol, zlib licence, see
// LICENSE beside this file), cut down to the window and its input: no
// graphics API, no icons, cursors or dropped files, and extended for the
// engine (wnd_native_window, Android's native event hook).
//
// Kontur uses this C boundary through engine:system and engine:platform.
#ifndef WND_INCLUDED
#define WND_INCLUDED
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    WND_MAX_TOUCHPOINTS = 8,
    WND_MAX_MOUSEBUTTONS = 3,
    WND_MAX_KEYCODES = 512,
};

typedef enum wnd_event_type {
    WND_EVENTTYPE_INVALID,
    WND_EVENTTYPE_KEY_DOWN,
    WND_EVENTTYPE_KEY_UP,
    WND_EVENTTYPE_CHAR,
    WND_EVENTTYPE_MOUSE_DOWN,
    WND_EVENTTYPE_MOUSE_UP,
    WND_EVENTTYPE_MOUSE_SCROLL,
    WND_EVENTTYPE_MOUSE_MOVE,
    WND_EVENTTYPE_MOUSE_ENTER,
    WND_EVENTTYPE_MOUSE_LEAVE,
    WND_EVENTTYPE_TOUCHES_BEGAN,
    WND_EVENTTYPE_TOUCHES_MOVED,
    WND_EVENTTYPE_TOUCHES_ENDED,
    WND_EVENTTYPE_TOUCHES_CANCELLED,
    WND_EVENTTYPE_RESIZED,
    WND_EVENTTYPE_ICONIFIED,
    WND_EVENTTYPE_RESTORED,
    WND_EVENTTYPE_FOCUSED,
    WND_EVENTTYPE_UNFOCUSED,
    WND_EVENTTYPE_SUSPENDED,
    WND_EVENTTYPE_RESUMED,
    WND_EVENTTYPE_QUIT_REQUESTED,
    WND_EVENTTYPE_CLIPBOARD_PASTED,
    WND_EVENTTYPE_LOW_MEMORY,
    _WND_EVENTTYPE_NUM,
    _WND_EVENTTYPE_FORCE_U32 = 0x7FFFFFFF,
} wnd_event_type;

// Key codes: GLFW's values.
typedef enum wnd_keycode {
    WND_KEYCODE_INVALID = 0,
    WND_KEYCODE_SPACE = 32,
    WND_KEYCODE_APOSTROPHE = 39, /* ' */
    WND_KEYCODE_COMMA = 44, /* , */
    WND_KEYCODE_MINUS = 45, /* - */
    WND_KEYCODE_PERIOD = 46, /* . */
    WND_KEYCODE_SLASH = 47, /* / */
    WND_KEYCODE_0 = 48,
    WND_KEYCODE_1 = 49,
    WND_KEYCODE_2 = 50,
    WND_KEYCODE_3 = 51,
    WND_KEYCODE_4 = 52,
    WND_KEYCODE_5 = 53,
    WND_KEYCODE_6 = 54,
    WND_KEYCODE_7 = 55,
    WND_KEYCODE_8 = 56,
    WND_KEYCODE_9 = 57,
    WND_KEYCODE_SEMICOLON = 59, /* ; */
    WND_KEYCODE_EQUAL = 61, /* = */
    WND_KEYCODE_A = 65,
    WND_KEYCODE_B = 66,
    WND_KEYCODE_C = 67,
    WND_KEYCODE_D = 68,
    WND_KEYCODE_E = 69,
    WND_KEYCODE_F = 70,
    WND_KEYCODE_G = 71,
    WND_KEYCODE_H = 72,
    WND_KEYCODE_I = 73,
    WND_KEYCODE_J = 74,
    WND_KEYCODE_K = 75,
    WND_KEYCODE_L = 76,
    WND_KEYCODE_M = 77,
    WND_KEYCODE_N = 78,
    WND_KEYCODE_O = 79,
    WND_KEYCODE_P = 80,
    WND_KEYCODE_Q = 81,
    WND_KEYCODE_R = 82,
    WND_KEYCODE_S = 83,
    WND_KEYCODE_T = 84,
    WND_KEYCODE_U = 85,
    WND_KEYCODE_V = 86,
    WND_KEYCODE_W = 87,
    WND_KEYCODE_X = 88,
    WND_KEYCODE_Y = 89,
    WND_KEYCODE_Z = 90,
    WND_KEYCODE_LEFT_BRACKET = 91, /* [ */
    WND_KEYCODE_BACKSLASH = 92, /* \ */
    WND_KEYCODE_RIGHT_BRACKET = 93, /* ] */
    WND_KEYCODE_GRAVE_ACCENT = 96, /* ` */
    WND_KEYCODE_WORLD_1 = 161, /* non-US #1 */
    WND_KEYCODE_WORLD_2 = 162, /* non-US #2 */
    WND_KEYCODE_ESCAPE = 256,
    WND_KEYCODE_ENTER = 257,
    WND_KEYCODE_TAB = 258,
    WND_KEYCODE_BACKSPACE = 259,
    WND_KEYCODE_INSERT = 260,
    WND_KEYCODE_DELETE = 261,
    WND_KEYCODE_RIGHT = 262,
    WND_KEYCODE_LEFT = 263,
    WND_KEYCODE_DOWN = 264,
    WND_KEYCODE_UP = 265,
    WND_KEYCODE_PAGE_UP = 266,
    WND_KEYCODE_PAGE_DOWN = 267,
    WND_KEYCODE_HOME = 268,
    WND_KEYCODE_END = 269,
    WND_KEYCODE_CAPS_LOCK = 280,
    WND_KEYCODE_SCROLL_LOCK = 281,
    WND_KEYCODE_NUM_LOCK = 282,
    WND_KEYCODE_PRINT_SCREEN = 283,
    WND_KEYCODE_PAUSE = 284,
    WND_KEYCODE_F1 = 290,
    WND_KEYCODE_F2 = 291,
    WND_KEYCODE_F3 = 292,
    WND_KEYCODE_F4 = 293,
    WND_KEYCODE_F5 = 294,
    WND_KEYCODE_F6 = 295,
    WND_KEYCODE_F7 = 296,
    WND_KEYCODE_F8 = 297,
    WND_KEYCODE_F9 = 298,
    WND_KEYCODE_F10 = 299,
    WND_KEYCODE_F11 = 300,
    WND_KEYCODE_F12 = 301,
    WND_KEYCODE_F13 = 302,
    WND_KEYCODE_F14 = 303,
    WND_KEYCODE_F15 = 304,
    WND_KEYCODE_F16 = 305,
    WND_KEYCODE_F17 = 306,
    WND_KEYCODE_F18 = 307,
    WND_KEYCODE_F19 = 308,
    WND_KEYCODE_F20 = 309,
    WND_KEYCODE_F21 = 310,
    WND_KEYCODE_F22 = 311,
    WND_KEYCODE_F23 = 312,
    WND_KEYCODE_F24 = 313,
    WND_KEYCODE_F25 = 314,
    WND_KEYCODE_KP_0 = 320,
    WND_KEYCODE_KP_1 = 321,
    WND_KEYCODE_KP_2 = 322,
    WND_KEYCODE_KP_3 = 323,
    WND_KEYCODE_KP_4 = 324,
    WND_KEYCODE_KP_5 = 325,
    WND_KEYCODE_KP_6 = 326,
    WND_KEYCODE_KP_7 = 327,
    WND_KEYCODE_KP_8 = 328,
    WND_KEYCODE_KP_9 = 329,
    WND_KEYCODE_KP_DECIMAL = 330,
    WND_KEYCODE_KP_DIVIDE = 331,
    WND_KEYCODE_KP_MULTIPLY = 332,
    WND_KEYCODE_KP_SUBTRACT = 333,
    WND_KEYCODE_KP_ADD = 334,
    WND_KEYCODE_KP_ENTER = 335,
    WND_KEYCODE_KP_EQUAL = 336,
    WND_KEYCODE_LEFT_SHIFT = 340,
    WND_KEYCODE_LEFT_CONTROL = 341,
    WND_KEYCODE_LEFT_ALT = 342,
    WND_KEYCODE_LEFT_SUPER = 343,
    WND_KEYCODE_RIGHT_SHIFT = 344,
    WND_KEYCODE_RIGHT_CONTROL = 345,
    WND_KEYCODE_RIGHT_ALT = 346,
    WND_KEYCODE_RIGHT_SUPER = 347,
    WND_KEYCODE_MENU = 348,
    _WND_KEYCODE_FORCE_U32 = 0x7FFFFFFF,
} wnd_keycode;

// One finger of a touch event: every one on the screen is listed, `changed`
// the ones the event is about. Positions in framebuffer pixels.
typedef struct wnd_touchpoint {
    uintptr_t identifier;
    float pos_x;
    float pos_y;
    bool changed;
    bool stylus;
    bool eraser;
    float pressure;
    float tilt;
    float orientation;
} wnd_touchpoint;

typedef enum wnd_mousebutton {
    WND_MOUSEBUTTON_LEFT = 0x0,
    WND_MOUSEBUTTON_RIGHT = 0x1,
    WND_MOUSEBUTTON_MIDDLE = 0x2,
    WND_MOUSEBUTTON_INVALID = 0x100,
    _WND_MOUSEBUTTON_FORCE_U32 = 0x7FFFFFFF,
} wnd_mousebutton;

enum {
    WND_MODIFIER_SHIFT = 0x1,
    WND_MODIFIER_CTRL = 0x2,
    WND_MODIFIER_ALT = 0x4,
    WND_MODIFIER_SUPER = 0x8,
    WND_MODIFIER_LMB = 0x100,
    WND_MODIFIER_RMB = 0x200,
    WND_MODIFIER_MMB = 0x400,
};

// What happened; which fields mean something depends on the type. Mouse
// and window sizes in framebuffer pixels.
typedef struct wnd_event {
    uint64_t frame_count;
    wnd_event_type type;
    wnd_keycode key_code; // KEY_DOWN, KEY_UP
    uint32_t char_code; // CHAR: UTF-32
    bool key_repeat;
    uint32_t modifiers;
    wnd_mousebutton mouse_button; // MOUSE_DOWN, MOUSE_UP
    float mouse_x;
    float mouse_y;
    float mouse_dx; // moved since the last event (also while locked)
    float mouse_dy;
    float scroll_x; // MOUSE_SCROLL
    float scroll_y;
    int num_touches;
    wnd_touchpoint touches[WND_MAX_TOUCHPOINTS];
    int window_width;
    int window_height;
    int framebuffer_width;
    int framebuffer_height;
    // Source clock of a pointer sample. Only intervals are meaningful. Zero if unavailable.
    int64_t time_ns;
} wnd_event;

typedef struct wnd_desc {
    void (*init_cb)(void); // the window is there (and on Android its surface)
    void (*frame_cb)(void); // once a frame
    void (*cleanup_cb)(void); // the window is closing
    void (*event_cb)(const wnd_event *);
    int width; // the window's size (0: a default)
    int height;
    bool high_dpi; // the screen's real pixels, not scaled up by the system
    bool fullscreen;
    bool transparent_window; // Win32: permit layered opacity (no CS_OWNDC/CS_CLASSDC)
    int clipboard_size; // the clipboard's room in bytes (0: none)
    const char *window_title;
    const char *html5_canvas_selector; // the browser's canvas ("#canvas")
    // Android: every input event first goes here; true = handled (a gamepad's)
    bool (*android_native_event_cb)(const void *native_event);
    // the window layer's own messages (errors, warnings): level 0 panic,
    // 1 error, 2 warning, 3 info
    void (*log_cb)(uint32_t level, const char *message, uint32_t line);
    // Android: the native window is being removed/replaced (background or rotation):
    // called before the system is told it may, so whatever draws into it
    // stops first (a render thread: engine_render_pause)
    void (*window_lost_cb)(void);
#if defined(__ANDROID__)
    // The Activity ended before the first init_cb. Release ownership acquired
    // by wnd_main even when no drawable surface was ever available.
    void (*android_startup_aborted_cb)(void);
    // Finish touchscreen input independently of rendering. The native
    // filter still sees keys, mice and gamepads, but not these touches.
    // Touch events always reach event_cb on the window thread.
    bool android_buffer_touches;
#endif
} wnd_desc;

// Runs the window until it's closed (in a browser: returns at once and the
// page's frames drive it). On Android there's no wnd_run: the activity
// starts the app and asks for its wnd_desc with wnd_main.
void wnd_run(const wnd_desc *desc);
#if defined(__ANDROID__)
wnd_desc wnd_main(int argc, char *argv[]); // the program's, called by the window layer
#endif

int wnd_width(void); // framebuffer pixels
int wnd_height(void);
float wnd_dpi_scale(void); // framebuffer pixels per window point
double wnd_frame_duration(void); // seconds, smoothed
#if defined(__ANDROID__)
int64_t wnd_frame_vsync_ns(void); // display timestamp, or 0 without a Choreographer
#endif
uint64_t wnd_frame_count(void);
bool wnd_can_toggle_fullscreen(void);
bool wnd_is_fullscreen(void);
void wnd_toggle_fullscreen(void);
void wnd_maximize(void); // desktop work area, retaining the normal window frame
void wnd_show_mouse(bool show);
void wnd_lock_mouse(bool lock);
bool wnd_mouse_locked(void);
void wnd_set_clipboard_string(const char *str);
bool wnd_try_set_clipboard_string(const char *str);
const char *wnd_get_clipboard_string(void);
void wnd_show_keyboard(bool show); // iOS's on-screen keyboard
void wnd_quit(void);
void wnd_cancel_quit(void); // refuse an OS close request from its event callback

// What bgfx draws into: the HWND (Windows), the X11 Window (Linux), the
// CAMetalLayer (macOS, iOS), the ANativeWindow (Android: another one after
// the app comes back from the background, nil while it's away), the
// canvas's selector (the browser).
void *wnd_native_window(void);
// The X11 Display* on Linux, else nil.
void *wnd_native_display(void);
/* UIKit safe insets in physical pixels; other hosts use their own provider. */
void wnd_screen_edges(float *out);
#if defined(__EMSCRIPTEN__)
/* Replace a canvas whose context type cannot change, preserving engine input. */
int wnd_recreate_canvas(void);
#endif
// Android's ANativeActivity*, else nil.
const void *wnd_android_get_native_activity(void);
#if defined(__ANDROID__)
// Engine thread. Zero clears the preferred Android surface rate.
int wnd_android_set_frame_rate(float hz);
#endif

#ifdef __cplusplus
}
#endif
#endif // WND_INCLUDED
