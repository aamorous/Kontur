// window_android.c — the window on Android: a NativeActivity, the game
// on a thread of its own with a looper (the choreographer paces its frames),
// touches and keys from the input queue (the Back key; a gamepad's events go
// to desc.android_native_event_cb first). Included by window.c. Began as
// sokol_app's (LICENSE). Vulkan or OpenGL ES draws into the ANativeWindow:
// Android may resize it in place or replace it while rotating/resuming.

#include <stdatomic.h>
#include <dlfcn.h>
#include <errno.h>

int wnd_android_set_frame_rate(float hz) {
    ANativeWindow *window = _wnd.android.current.window;
    if (!window)
        return -ENODEV;
    typedef int32_t (*set_rate_fn)(ANativeWindow *, float, int8_t);
    static set_rate_fn set_rate;
    static bool resolved;
    if (!resolved) {
        // API 30 exported this entry point through libnativewindow.
        void *native_window = dlopen("libnativewindow.so", RTLD_NOW | RTLD_LOCAL);
        if (native_window) {
            set_rate = (set_rate_fn)dlsym(native_window, "ANativeWindow_setFrameRate");
            if (!set_rate)
                dlclose(native_window);
        }
        resolved = true;
    }
    // The display scheduler decides which compatible mode it can use.
    return set_rate ? set_rate(window, hz, ANATIVEWINDOW_FRAME_RATE_COMPATIBILITY_DEFAULT) : -ENOSYS;
}

enum { _WND_PANEL_TOUCH_NONE, _WND_PANEL_TOUCH_ACTIVE, _WND_PANEL_TOUCH_RETURNING };
static atomic_int _wnd_android_panel_touch;
static int32_t _wnd_android_mouse_buttons;

void wnd_android_panel_touches(bool active, bool returning_focus) {
    atomic_store_explicit(&_wnd_android_panel_touch,
        active ? _WND_PANEL_TOUCH_ACTIVE : returning_focus ? _WND_PANEL_TOUCH_RETURNING : _WND_PANEL_TOUCH_NONE,
        memory_order_relaxed);
}

_WND_PRIVATE void _wnd_android_app_event(wnd_event_type type) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE bool _wnd_android_has_surface(void) {
    ANativeWindow *window = _wnd.android.current.window;
    return window && ANativeWindow_getWidth(window) > 0 && ANativeWindow_getHeight(window) > 0;
}

_WND_PRIVATE bool _wnd_android_update_dimensions(ANativeWindow *window, bool force_update) {
    if (!window)
        return false;
    const int32_t win_w = ANativeWindow_getWidth(window);
    const int32_t win_h = ANativeWindow_getHeight(window);
    /* A Surface can temporarily be 0x0 while Android relays out the window.
       Keep the last usable viewport and never initialize/render at that size. */
    if (win_w <= 0 || win_h <= 0)
        return false;
    const bool changed = (win_w != _wnd.window_width) || (win_h != _wnd.window_height);
    // (on Android the window's pixels are the framebuffer's: dpi_scale 1)
    _wnd.window_width = win_w;
    _wnd.window_height = win_h;
    _wnd.framebuffer_width = win_w;
    _wnd.framebuffer_height = win_h;
    _wnd.dpi_scale = 1.0f;
    if (changed || force_update) {
        if (!_wnd.first_frame) {
            _wnd_android_app_event(WND_EVENTTYPE_RESIZED);
        }
    }
    return true;
}

_WND_PRIVATE void _wnd_android_cleanup(void) {
    if (_wnd.cleanup_called)
        return;
    if (_wnd.init_called) {
        _wnd_call_cleanup();
    } else {
        _wnd.cleanup_called = true;
        if (_wnd.desc.android_startup_aborted_cb)
            _wnd.desc.android_startup_aborted_cb();
    }
}

_WND_PRIVATE void _wnd_android_shutdown(void) {
    /* try to cleanup while we still have a surface and can call cleanup_cb() */
    _wnd_android_cleanup();
    /* request exit */
    ANativeActivity_finish(_wnd.android.activity);
}

int64_t wnd_frame_vsync_ns(void) {
    return _wnd.android.frame_vsync_ns;
}

_WND_PRIVATE void _wnd_android_frame(int64_t vsync_ns) {
    if (!_wnd_android_update_dimensions(_wnd.android.current.window, false))
        return;
    _wnd.android.frame_vsync_ns = vsync_ns;
    _wnd_timing_update(&_wnd.timing, (double)vsync_ns / 1.0e9);
    _wnd_frame();
}

_WND_PRIVATE void _wnd_android_mouse_event(const AInputEvent *e, int32_t action) {
    const float x = AMotionEvent_getX(e, 0) / _wnd.window_width * _wnd.framebuffer_width;
    const float y = AMotionEvent_getY(e, 0) / _wnd.window_height * _wnd.framebuffer_height;
    _wnd.mouse.dx = x - _wnd.mouse.x;
    _wnd.mouse.dy = y - _wnd.mouse.y;
    _wnd.mouse.x = x;
    _wnd.mouse.y = y;
    if (_wnd.mouse.dx != 0 || _wnd.mouse.dy != 0) {
        _wnd_init_event(WND_EVENTTYPE_MOUSE_MOVE);
        _wnd_call_event(&_wnd.event);
    }
    int32_t buttons = action == AMOTION_EVENT_ACTION_CANCEL ? 0 : AMotionEvent_getButtonState(e);
    const int32_t masks[] = {AMOTION_EVENT_BUTTON_PRIMARY, AMOTION_EVENT_BUTTON_SECONDARY, AMOTION_EVENT_BUTTON_TERTIARY};
    const wnd_mousebutton ids[] = {WND_MOUSEBUTTON_LEFT, WND_MOUSEBUTTON_RIGHT, WND_MOUSEBUTTON_MIDDLE};
    for (int i = 0; i < 3; ++i) {
        if ((buttons ^ _wnd_android_mouse_buttons) & masks[i]) {
            _wnd_init_event((buttons & masks[i]) ? WND_EVENTTYPE_MOUSE_DOWN : WND_EVENTTYPE_MOUSE_UP);
            _wnd.event.mouse_button = ids[i];
            _wnd_call_event(&_wnd.event);
        }
    }
    _wnd_android_mouse_buttons = buttons;
    if (action == AMOTION_EVENT_ACTION_SCROLL) {
        _wnd_init_event(WND_EVENTTYPE_MOUSE_SCROLL);
        _wnd.event.scroll_x = AMotionEvent_getAxisValue(e, AMOTION_EVENT_AXIS_HSCROLL, 0);
        _wnd.event.scroll_y = AMotionEvent_getAxisValue(e, AMOTION_EVENT_AXIS_VSCROLL, 0);
        _wnd_call_event(&_wnd.event);
    }
}

/* A move can carry several earlier positions and their own pressure/tilt.
 * Emit them in order before the current sample so pen strokes don't cut
 * corners on devices with a pen rate above the display refresh rate. */
_WND_PRIVATE float _wnd_android_touch_axis(const AInputEvent *e, int32_t axis, size_t index,
                                           size_t sample, size_t history) {
    return sample < history ? AMotionEvent_getHistoricalAxisValue(e, axis, index, sample)
                            : AMotionEvent_getAxisValue(e, axis, index);
}

/* The producer only reads the NDK event. Positions remain in window
 * pixels until the game thread has processed preceding resize messages. */
typedef struct {
    wnd_event_type type;
    int64_t time_ns;
    int num_touches;
    wnd_touchpoint touches[WND_MAX_TOUCHPOINTS];
} _wnd_android_touch_t;

_WND_PRIVATE wnd_event_type _wnd_android_touch_type(const AInputEvent *e, int32_t action) {
    wnd_event_type type = WND_EVENTTYPE_INVALID;
    switch (action) {
    case AMOTION_EVENT_ACTION_DOWN:
    case AMOTION_EVENT_ACTION_POINTER_DOWN:
        type = WND_EVENTTYPE_TOUCHES_BEGAN;
        break;
    case AMOTION_EVENT_ACTION_MOVE:
        type = WND_EVENTTYPE_TOUCHES_MOVED;
        break;
    case AMOTION_EVENT_ACTION_UP:
    case AMOTION_EVENT_ACTION_POINTER_UP:
        /* Java MotionEvent.FLAG_CANCELED (API 33) has no r27 NDK enum.
         * A palm may be cancelled without cancelling the drawing stylus. */
        type = (AMotionEvent_getFlags(e) & 0x20) ? WND_EVENTTYPE_TOUCHES_CANCELLED
                                                 : WND_EVENTTYPE_TOUCHES_ENDED;
        break;
    case AMOTION_EVENT_ACTION_CANCEL:
        type = WND_EVENTTYPE_TOUCHES_CANCELLED;
        break;
    default:
        break;
    }
    return type;
}

_WND_PRIVATE void _wnd_android_read_touch(const AInputEvent *e, wnd_event_type type,
                                         size_t sample, size_t history, _wnd_android_touch_t *point) {
    const int32_t action_idx = AMotionEvent_getAction(e);
    const int32_t action = action_idx & AMOTION_EVENT_ACTION_MASK;
    const int32_t idx = action_idx >> AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT;
    size_t count = AMotionEvent_getPointerCount(e);
    if (count > WND_MAX_TOUCHPOINTS) count = WND_MAX_TOUCHPOINTS;
    point->type = type;
    point->time_ns = sample < history ? AMotionEvent_getHistoricalEventTime(e, sample)
                                      : AMotionEvent_getEventTime(e);
    point->num_touches = (int)count;
    for (size_t i = 0; i < count; ++i) {
        wnd_touchpoint *dst = &point->touches[i];
        int32_t tool = AMotionEvent_getToolType(e, i);
        dst->identifier = (uintptr_t)AMotionEvent_getPointerId(e, i);
        dst->pos_x = _wnd_android_touch_axis(e, AMOTION_EVENT_AXIS_X, i, sample, history);
        dst->pos_y = _wnd_android_touch_axis(e, AMOTION_EVENT_AXIS_Y, i, sample, history);
        dst->eraser = tool == AMOTION_EVENT_TOOL_TYPE_ERASER;
        dst->stylus = dst->eraser || tool == AMOTION_EVENT_TOOL_TYPE_STYLUS;
        dst->pressure = _wnd_android_touch_axis(e, AMOTION_EVENT_AXIS_PRESSURE, i, sample, history);
        dst->tilt = _wnd_android_touch_axis(e, AMOTION_EVENT_AXIS_TILT, i, sample, history);
        dst->orientation = _wnd_android_touch_axis(e, AMOTION_EVENT_AXIS_ORIENTATION, i, sample, history);
        dst->changed = (action != AMOTION_EVENT_ACTION_POINTER_DOWN &&
                        action != AMOTION_EVENT_ACTION_POINTER_UP) || (int32_t)i == idx;
    }
}

_WND_PRIVATE bool _wnd_android_can_touch(void) {
    if (!_wnd_events_enabled()) {
        return false;
    }
    /* An opted-in bounded panel keeps Android-targeted underlying touches
       enabled until the owner's focus returns. This never enables keys. */
    if (!_wnd.android.has_resumed || (!_wnd.android.has_focus &&
        atomic_load_explicit(&_wnd_android_panel_touch, memory_order_relaxed) == _WND_PANEL_TOUCH_NONE))
        return false;
    if (!_wnd_android_has_surface() || _wnd.window_width <= 0 || _wnd.window_height <= 0)
        return false;
    return true;
}

_WND_PRIVATE void _wnd_android_emit_touch(const _wnd_android_touch_t *point) {
    _wnd_init_event(point->type);
    _wnd.event.time_ns = point->time_ns;
    _wnd.event.num_touches = point->num_touches;
    for (int i = 0; i < point->num_touches; ++i) {
        wnd_touchpoint *dst = &_wnd.event.touches[i];
        *dst = point->touches[i];
        dst->pos_x = dst->pos_x / _wnd.window_width * _wnd.framebuffer_width;
        dst->pos_y = dst->pos_y / _wnd.window_height * _wnd.framebuffer_height;
    }
    _wnd_call_event(&_wnd.event);
}

_WND_PRIVATE bool _wnd_android_touch_event(const AInputEvent *e) {
    if (AInputEvent_getType(e) != AINPUT_EVENT_TYPE_MOTION || !_wnd_android_can_touch())
        return false;
    const int32_t action = AMotionEvent_getAction(e) & AMOTION_EVENT_ACTION_MASK;
    const int32_t source = AInputEvent_getSource(e);
    if (AMotionEvent_getPointerCount(e) > 0 &&
        ((source & AINPUT_SOURCE_MOUSE) == AINPUT_SOURCE_MOUSE ||
         AMotionEvent_getToolType(e, 0) == AMOTION_EVENT_TOOL_TYPE_MOUSE)) {
        _wnd_android_mouse_event(e, action);
        return true;
    }
    const wnd_event_type type = _wnd_android_touch_type(e, action);
    if (type == WND_EVENTTYPE_INVALID)
        return false;
    const size_t history = action == AMOTION_EVENT_ACTION_MOVE ? AMotionEvent_getHistorySize(e) : 0;
    for (size_t sample = 0; sample <= history; ++sample) {
        _wnd_android_touch_t point = {0};
        _wnd_android_read_touch(e, type, sample, history, &point);
        _wnd_android_emit_touch(&point);
    }
    return true;
}

_WND_PRIVATE bool _wnd_android_key_event(const AInputEvent *e) {
    if (_wnd.cleanup_called || AInputEvent_getType(e) != AINPUT_EVENT_TYPE_KEY) {
        return false;
    }
    if (!_wnd.android.has_resumed || !_wnd.android.has_focus)
        return false;
    if (AKeyEvent_getKeyCode(e) == AKEYCODE_BACK) {
        _wnd_android_shutdown();
        return true;
    }
    return false;
}

_WND_PRIVATE void _wnd_android_msg(_wnd_android_msg_t msg);

_WND_PRIVATE void _wnd_android_dispatch_raw(AInputQueue *queue, AInputEvent *event) {
    bool handled = !_wnd.cleanup_called && _wnd.android.has_resumed && _wnd.android.has_focus &&
                   _wnd.desc.android_native_event_cb && _wnd.desc.android_native_event_cb(event);
    if (!handled && !_wnd.cleanup_called)
        handled = _wnd_android_touch_event(event) || _wnd_android_key_event(event);
    AInputQueue_finishEvent(queue, event, handled);
}

/* A driver stall or a costly first scene must not hold the system's
 * acknowledgement for a finger press. On the Activity looper, copy the
 * contact samples and finish the NDK event immediately. Only the game
 * thread reads window state or invokes application code.
 *
 * A burst uses one message in the existing lifecycle pipe. Focus, surface
 * and input queue changes seal the burst first, so a touch cannot overtake
 * them. Raw keys/mice/gamepads retain ownership until dispatch. The UI
 * synchronizes queue replacement and destruction through this same pipe. */
enum { _WND_ANDROID_CAPACITY = 256 };

typedef struct {
    unsigned span;
    AInputEvent *raw;
    _wnd_android_touch_t point;
} _wnd_android_sample_t;

static pthread_mutex_t _wnd_android_input_lock = PTHREAD_MUTEX_INITIALIZER;
static struct {
    _wnd_android_sample_t samples[_WND_ANDROID_CAPACITY];
    unsigned head, used;
    _wnd_android_sample_t *batch;
    bool cancelled;
} _wnd_android_inbox;

/* Caller holds the inbox lock. Leave the last slot for a cancellation
 * rather than losing an UP and leaving a stuck drag on overload. */
_WND_PRIVATE _wnd_android_sample_t *_wnd_android_reserve(void) {
    unsigned next = (_wnd_android_inbox.head + _wnd_android_inbox.used++) % _WND_ANDROID_CAPACITY;
    _wnd_android_sample_t *slot = &_wnd_android_inbox.samples[next];
    if (!_wnd_android_inbox.batch) {
        _wnd_android_inbox.batch = slot;
        slot->span = 0;
    }
    ++_wnd_android_inbox.batch->span;
    slot->raw = NULL;
    return slot;
}

_WND_PRIVATE void _wnd_android_buffer(AInputQueue *queue, AInputEvent *event) {
    wnd_event_type type = WND_EVENTTYPE_INVALID;
    int32_t action = -1;
    if (AInputEvent_getType(event) == AINPUT_EVENT_TYPE_MOTION &&
        (AInputEvent_getSource(event) & AINPUT_SOURCE_TOUCHSCREEN) == AINPUT_SOURCE_TOUCHSCREEN &&
        AMotionEvent_getPointerCount(event) && AMotionEvent_getToolType(event, 0) != AMOTION_EVENT_TOOL_TYPE_MOUSE) {
        action = AMotionEvent_getAction(event) & AMOTION_EVENT_ACTION_MASK;
        type = _wnd_android_touch_type(event, action);
    }
    const bool touch = type != WND_EVENTTYPE_INVALID;
    bool deferred = false;
    pthread_mutex_lock(&_wnd_android_input_lock);
    const bool start = !_wnd_android_inbox.batch;
    if (!touch) {
        if (_wnd_android_inbox.used < _WND_ANDROID_CAPACITY - 1) {
            _wnd_android_reserve()->raw = event;
            deferred = true;
        }
    } else {
        if (action == AMOTION_EVENT_ACTION_DOWN && _wnd_android_inbox.used < _WND_ANDROID_CAPACITY - 1)
            _wnd_android_inbox.cancelled = false;
        const size_t history = action == AMOTION_EVENT_ACTION_MOVE ? AMotionEvent_getHistorySize(event) : 0;
        for (size_t i = 0; !_wnd_android_inbox.cancelled && i <= history; ++i) {
            _wnd_android_touch_t *point = &_wnd_android_reserve()->point;
            _wnd_android_read_touch(event, type, i, history, point);
            if (_wnd_android_inbox.used == _WND_ANDROID_CAPACITY) {
                point->type = WND_EVENTTYPE_TOUCHES_CANCELLED;
                /* An empty cancel covers every contact, including an
                   earlier pointer missing from this particular sample. */
                point->num_touches = 0;
                _wnd_android_inbox.cancelled = true;
            }
        }
    }
    const bool notify = start && _wnd_android_inbox.batch;
    pthread_mutex_unlock(&_wnd_android_input_lock);
    if (!deferred)
        AInputQueue_finishEvent(queue, event, touch);
    if (notify)
        _wnd_android_msg(_WND_ANDROID_MSG_INPUT_BATCH);
}

_WND_PRIVATE void _wnd_android_dispatch_batch(void) {
    pthread_mutex_lock(&_wnd_android_input_lock);
    const unsigned first = _wnd_android_inbox.head;
    const unsigned count = _wnd_android_inbox.samples[first].span;
    if (_wnd_android_inbox.batch == &_wnd_android_inbox.samples[first])
        _wnd_android_inbox.batch = NULL;
    pthread_mutex_unlock(&_wnd_android_input_lock);

    /* This span stays reserved until all callbacks have returned. The UI
       can append to the remaining slots without waiting on game code. */
    for (unsigned i = 0; i < count; ++i) {
        _wnd_android_sample_t *slot = &_wnd_android_inbox.samples[(first + i) % _WND_ANDROID_CAPACITY];
        if (slot->raw)
            _wnd_android_dispatch_raw(_wnd.android.current.input, slot->raw);
        else if (_wnd_android_can_touch())
            _wnd_android_emit_touch(&slot->point);
    }
    pthread_mutex_lock(&_wnd_android_input_lock);
    _wnd_android_inbox.head = (first + count) % _WND_ANDROID_CAPACITY;
    _wnd_android_inbox.used -= count;
    pthread_mutex_unlock(&_wnd_android_input_lock);
}

_WND_PRIVATE int _wnd_android_input_cb(int fd, int events, void *data) {
    _WND_UNUSED(fd);
    if ((events & ALOOPER_EVENT_INPUT) == 0) {
        _WND_ERROR(ANDROID_UNSUPPORTED_INPUT_EVENT_INPUT_CB);
        return 1;
    }
    AInputQueue *queue = data ? (AInputQueue *)data : _wnd.android.current.input;
    WND_ASSERT(queue);
    AInputEvent *event = NULL;
    while (AInputQueue_getEvent(queue, &event) >= 0) {
        if (AInputQueue_preDispatchEvent(queue, event) != 0)
            continue;
        if (data)
            _wnd_android_buffer(queue, event);
        else
            _wnd_android_dispatch_raw(queue, event);
    }
    return 1;
}

_WND_PRIVATE int _wnd_android_main_cb(int fd, int events, void *data) {
    _WND_UNUSED(data);
    if ((events & ALOOPER_EVENT_INPUT) == 0) {
        _WND_ERROR(ANDROID_UNSUPPORTED_INPUT_EVENT_MAIN_CB);
        return 1;
    }

    _wnd_android_msg_t msg;
    ssize_t received;
    do {
        received = read(fd, &msg, sizeof(msg));
    } while (received == -1 && errno == EINTR);
    if (received != sizeof(msg)) {
        _WND_ERROR(ANDROID_READ_MSG_FAILED);
        return 1;
    }

    if (msg == _WND_ANDROID_MSG_INPUT_BATCH) {
        _wnd_android_dispatch_batch();
        return 1;
    }

    /* Logging can also be supplied by the application. */
    switch (msg) {
    case _WND_ANDROID_MSG_CREATE:
        _WND_INFO(ANDROID_MSG_CREATE);
        break;
    case _WND_ANDROID_MSG_RESUME:
        _WND_INFO(ANDROID_MSG_RESUME);
        break;
    case _WND_ANDROID_MSG_PAUSE:
        _WND_INFO(ANDROID_MSG_PAUSE);
        break;
    case _WND_ANDROID_MSG_FOCUS:
        _WND_INFO(ANDROID_MSG_FOCUS);
        break;
    case _WND_ANDROID_MSG_NO_FOCUS:
        _WND_INFO(ANDROID_MSG_NO_FOCUS);
        break;
    case _WND_ANDROID_MSG_SET_NATIVE_WINDOW:
        _WND_INFO(ANDROID_MSG_SET_NATIVE_WINDOW);
        break;
    case _WND_ANDROID_MSG_SET_INPUT_QUEUE:
        _WND_INFO(ANDROID_MSG_SET_INPUT_QUEUE);
        break;
    case _WND_ANDROID_MSG_RESIZE:
    case _WND_ANDROID_MSG_LOW_MEMORY:
        break;
    case _WND_ANDROID_MSG_DESTROY:
        _WND_INFO(ANDROID_MSG_DESTROY);
        break;
    default:
        _WND_WARN(ANDROID_UNKNOWN_MSG);
        break;
    }

    pthread_mutex_lock(&_wnd.android.pt.mutex);
    switch (msg) {
    case _WND_ANDROID_MSG_CREATE: {
        WND_ASSERT(!_wnd.valid);
        _wnd.valid = true;
        _wnd.android.has_created = true;
    } break;
    case _WND_ANDROID_MSG_RESUME:
        _wnd.android.has_resumed = true;
        pthread_mutex_unlock(&_wnd.android.pt.mutex);
        _wnd_android_app_event(WND_EVENTTYPE_RESUMED);
        pthread_mutex_lock(&_wnd.android.pt.mutex);
        break;
    case _WND_ANDROID_MSG_PAUSE:
        _wnd_android_mouse_buttons = 0;
        _wnd.android.has_resumed = false;
        wnd_android_panel_touches(false, false);
        pthread_mutex_unlock(&_wnd.android.pt.mutex);
        _wnd_android_app_event(WND_EVENTTYPE_SUSPENDED);
        pthread_mutex_lock(&_wnd.android.pt.mutex);
        break;
    case _WND_ANDROID_MSG_FOCUS: {
        int returning = _WND_PANEL_TOUCH_RETURNING;
        atomic_compare_exchange_strong_explicit(&_wnd_android_panel_touch, &returning,
            _WND_PANEL_TOUCH_NONE, memory_order_relaxed, memory_order_relaxed);
        if (_wnd.android.has_focus)
            break;
        _wnd.android.has_focus = true;
        pthread_mutex_unlock(&_wnd.android.pt.mutex);
        _wnd_android_app_event(WND_EVENTTYPE_FOCUSED);
        pthread_mutex_lock(&_wnd.android.pt.mutex);
        break;
    }
    case _WND_ANDROID_MSG_NO_FOCUS:
        _wnd_android_mouse_buttons = 0;
        _wnd.android.has_focus = false;
        pthread_mutex_unlock(&_wnd.android.pt.mutex);
        _wnd_android_app_event(WND_EVENTTYPE_UNFOCUSED);
        pthread_mutex_lock(&_wnd.android.pt.mutex);
        break;
    case _WND_ANDROID_MSG_SET_NATIVE_WINDOW: {
        ANativeWindow *next = _wnd.android.pending.window;
        /* The UI waits for current.window to be published below. Keep the
             * old window alive through lost/resize, but never hold our mutex
             * while application code may wait for a Kontur task. */
        pthread_mutex_unlock(&_wnd.android.pt.mutex);
        // (nil while the app is away: no frames then; the program finds
        // the next one in wnd_native_window and draws into that)
        if (_wnd.init_called && !_wnd.cleanup_called && _wnd.android.current.window != NULL && _wnd.android.current.window != next && _wnd.desc.window_lost_cb) {
            _wnd.desc.window_lost_cb();
        }
        pthread_mutex_lock(&_wnd.android.pt.mutex);
        _wnd.android.current.window = next;
        pthread_cond_broadcast(&_wnd.android.pt.cond);
        pthread_mutex_unlock(&_wnd.android.pt.mutex);
        /* The old renderer has detached and the UI can return from the surface
           callback. Resize and resume listeners only run on the engine thread. */
        _wnd_android_update_dimensions(next, true);
        /* A configuration change may replace only the Surface, without an
           Activity pause/resume pair. window_lost_cb suspended the renderer;
           explicitly resume it when the Activity is still in the foreground. */
        if (next && _wnd.android.has_resumed)
            _wnd_android_app_event(WND_EVENTTYPE_RESUMED);
        pthread_mutex_lock(&_wnd.android.pt.mutex);
        break;
    }
    case _WND_ANDROID_MSG_RESIZE:
        pthread_mutex_unlock(&_wnd.android.pt.mutex);
        _wnd_android_update_dimensions(_wnd.android.current.window, true);
        pthread_mutex_lock(&_wnd.android.pt.mutex);
        break;
    case _WND_ANDROID_MSG_LOW_MEMORY:
        pthread_mutex_unlock(&_wnd.android.pt.mutex);
        _wnd_android_app_event(WND_EVENTTYPE_LOW_MEMORY);
        pthread_mutex_lock(&_wnd.android.pt.mutex);
        break;
    case _WND_ANDROID_MSG_SET_INPUT_QUEUE:
        if (_wnd.android.current.input != _wnd.android.pending.input) {
            if (_wnd.android.current.input != NULL) {
                AInputQueue_detachLooper(_wnd.android.current.input);
            }
            if (_wnd.android.pending.input != NULL) {
                AInputQueue_attachLooper(
                    _wnd.android.pending.input,
                    _wnd.android.input_looper ? _wnd.android.input_looper : _wnd.android.looper,
                    ALOOPER_POLL_CALLBACK,
                    _wnd_android_input_cb,
                    _wnd.android.input_looper ? _wnd.android.pending.input : NULL);
            }
        }
        _wnd.android.current.input = _wnd.android.pending.input;
        break;
    case _WND_ANDROID_MSG_DESTROY:
        pthread_mutex_unlock(&_wnd.android.pt.mutex);
        _wnd_android_cleanup();
        pthread_mutex_lock(&_wnd.android.pt.mutex);
        _wnd.valid = false;
        _wnd.android.is_thread_stopping = true;
        break;
    default:
        break;
    }
    pthread_cond_broadcast(&_wnd.android.pt.cond); /* signal "received" */
    pthread_mutex_unlock(&_wnd.android.pt.mutex);
    return 1;
}

_WND_PRIVATE bool _wnd_android_should_update(void) {
    /* A native editor Dialog owns input focus while the Activity remains
       visible. After background/surface loss, no FOCUS event need return to
       NativeActivity until that editor closes. Render the resumed surface;
       focus events separately cancel input so no gesture leaks behind it. */
    bool is_in_front = _wnd.android.has_resumed;
    bool has_surface = _wnd_android_has_surface();
    return is_in_front && has_surface && !_wnd.cleanup_called;
}

#if __ANDROID_API__ >= 29
typedef int64_t _wnd_android_frame_time_t;
#define _WND_ANDROID_POST_FRAME AChoreographer_postFrameCallback64
#else
/* The API 24 callback already uses a 64-bit long on both supported Android ABIs. */
typedef long _wnd_android_frame_time_t;
#define _WND_ANDROID_POST_FRAME AChoreographer_postFrameCallback
#endif

_WND_PRIVATE void _wnd_android_frame_callback(_wnd_android_frame_time_t frame_time_nanos, void *data) {
    _WND_UNUSED(data);
    _wnd.android.frame_callback_in_flight = false;
    if (_wnd.android.is_thread_stopping) {
        return;
    }
    // The looper may still owe callbacks for input or a surface change in
    // this same poll. A slow GPU frame here would prevent Android from
    // receiving their acknowledgements until after the next presentation.
    _wnd.android.pending_vsync_ns = frame_time_nanos;
    _wnd.android.frame_ready = true;
}

_WND_PRIVATE void *_wnd_android_loop(void *arg) {
    _WND_UNUSED(arg);
    _WND_INFO(ANDROID_LOOP_THREAD_STARTED);

    _wnd.android.looper = ALooper_prepare(0 /* or ALOOPER_PREPARE_ALLOW_NON_CALLBACKS*/);
    ALooper_addFd(_wnd.android.looper,
                  _wnd.android.pt.read_from_main_fd,
                  ALOOPER_POLL_CALLBACK,
                  ALOOPER_EVENT_INPUT,
                  _wnd_android_main_cb,
                  NULL); /* data */

    _wnd.android.choreographer = AChoreographer_getInstance();
    if (_wnd.android.choreographer != NULL) {
        _WND_INFO(ANDROID_CHOREOGRAPHER_ENABLED);
    } else {
        _WND_INFO(ANDROID_CHOREOGRAPHER_UNAVAILABLE);
    }

    /* signal start to main thread */
    pthread_mutex_lock(&_wnd.android.pt.mutex);
    _wnd.android.is_thread_started = true;
    pthread_cond_broadcast(&_wnd.android.pt.cond);
    pthread_mutex_unlock(&_wnd.android.pt.mutex);

    /* main loop */
    EngineAndroidLoop jni = {0};
    while (!_wnd.android.is_thread_stopping) {
        engine_android_begin_turn(_wnd.android.activity, &jni);
        // The frame/input callback has returned. Cleanup must never run inside
        // wnd_quit(): its caller may still use the application for this frame.
        if (_wnd.quit_ordered && !_wnd.cleanup_called) {
            _wnd_android_shutdown();
        }
        if (_wnd.android.choreographer != NULL) {
            // Posts _wnd_android_frame_callback with the choreographer to start our frame
            // loop (for example, on first run or when resuming). When we have a choreographer,
            // we'll get frame callbacks via _wnd_android_frame_callback.
            if (!_wnd.android.frame_callback_in_flight && _wnd_android_should_update()) {
                _WND_ANDROID_POST_FRAME(_wnd.android.choreographer, _wnd_android_frame_callback, NULL);
                _wnd.android.frame_callback_in_flight = true;
            }
            ALooper_pollOnce(-1, NULL, NULL, NULL);
            if (_wnd.android.frame_ready) {
                _wnd.android.frame_ready = false;
                // Finish events which arrived during the previous frame before
                // scheduling another vsync. The bound keeps continuous input
                // from starving rendering. A pause, quit or surface replacement
                // during this drain must take effect before drawing.
                // A final vsync can arrive after finish(), before DESTROY.
                // Drain the pending callbacks then too, without rendering.
                for (int i = 0; i < 8 && !_wnd.android.is_thread_stopping && !(_wnd.quit_ordered && !_wnd.cleanup_called); ++i) {
                    if (ALooper_pollOnce(0, NULL, NULL, NULL) != ALOOPER_POLL_CALLBACK)
                        break;
                }
                if (!_wnd.android.is_thread_stopping && !_wnd.quit_ordered && _wnd_android_should_update()) {
                    _WND_ANDROID_POST_FRAME(_wnd.android.choreographer, _wnd_android_frame_callback, NULL);
                    _wnd.android.frame_callback_in_flight = true;
                    _wnd_android_frame(_wnd.android.pending_vsync_ns);
                }
            }
            continue;
        }
        // no choreographer: frames from this loop
        if (_wnd_android_should_update()) {
            _wnd_android_frame(0);
        }

        /* process all events (or stop early if app is requested to quit) */
        bool process_events = true;
        /* Defer a newly requested quit until its callback returns, then keep
           consuming lifecycle messages: finish() still delivers DESTROY. */
        while (process_events && !_wnd.android.is_thread_stopping && !(_wnd.quit_ordered && !_wnd.cleanup_called)) {
            bool block_until_event = !_wnd.android.is_thread_stopping && !_wnd_android_should_update();
            process_events = ALooper_pollOnce(block_until_event ? -1 : 0, NULL, NULL, NULL) == ALOOPER_POLL_CALLBACK;
        }
    }

    /* cleanup thread */
    if (_wnd.android.current.input != NULL) {
        AInputQueue_detachLooper(_wnd.android.current.input);
    }

    ALooper_removeFd(_wnd.android.looper, _wnd.android.pt.read_from_main_fd);
    engine_android_end_loop(_wnd.android.activity, &jni);

    /* signal "destroyed" */
    pthread_mutex_lock(&_wnd.android.pt.mutex);
    _wnd.android.is_thread_stopped = true;
    pthread_cond_broadcast(&_wnd.android.pt.cond);
    pthread_mutex_unlock(&_wnd.android.pt.mutex);

    _WND_INFO(ANDROID_LOOP_THREAD_DONE);
    return NULL;
}

/* android main/ui thread */
_WND_PRIVATE void _wnd_android_msg(_wnd_android_msg_t msg) {
    if (_wnd.android.input_looper && msg != _WND_ANDROID_MSG_INPUT_BATCH) {
        pthread_mutex_lock(&_wnd_android_input_lock);
        _wnd_android_inbox.batch = NULL;
        pthread_mutex_unlock(&_wnd_android_input_lock);
    }
    ssize_t written;
    do {
        written = write(_wnd.android.pt.write_from_main_fd, &msg, sizeof(msg));
    } while (written == -1 && errno == EINTR);
    if (written != sizeof(msg)) {
        _WND_ERROR(ANDROID_WRITE_MSG_FAILED);
    }
}

_WND_PRIVATE void _wnd_android_on_start(ANativeActivity *activity) {
    _WND_UNUSED(activity);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONSTART);
}

_WND_PRIVATE void _wnd_android_on_resume(ANativeActivity *activity) {
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONRESUME);
    _wnd_android_msg(_WND_ANDROID_MSG_RESUME);
    // A configuration change can recreate NativeActivity while retaining
    // its already focused window. No new focus transition is guaranteed.
    if (engine_android_ui_window_focus(activity))
        _wnd_android_msg(_WND_ANDROID_MSG_FOCUS);
}

_WND_PRIVATE void *_wnd_android_on_save_instance_state(ANativeActivity *activity, size_t *out_size) {
    _WND_UNUSED(activity);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONSAVEINSTANCESTATE);
    *out_size = 0;
    return NULL;
}

_WND_PRIVATE void _wnd_android_on_window_focus_changed(ANativeActivity *activity, int has_focus) {
    _WND_UNUSED(activity);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONWINDOWFOCUSCHANGED);
    if (has_focus) {
        _wnd_android_msg(_WND_ANDROID_MSG_FOCUS);
    } else {
        _wnd_android_msg(_WND_ANDROID_MSG_NO_FOCUS);
    }
}

_WND_PRIVATE void _wnd_android_on_pause(ANativeActivity *activity) {
    _WND_UNUSED(activity);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONPAUSE);
    _wnd_android_msg(_WND_ANDROID_MSG_PAUSE);
}

_WND_PRIVATE void _wnd_android_on_stop(ANativeActivity *activity) {
    _WND_UNUSED(activity);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONSTOP);
}

_WND_PRIVATE void _wnd_android_msg_set_native_window(ANativeWindow *window) {
    pthread_mutex_lock(&_wnd.android.pt.mutex);
    _wnd.android.pending.window = window;
    _wnd_android_msg(_WND_ANDROID_MSG_SET_NATIVE_WINDOW);
    while (_wnd.android.current.window != window) {
        pthread_cond_wait(&_wnd.android.pt.cond, &_wnd.android.pt.mutex);
    }
    pthread_mutex_unlock(&_wnd.android.pt.mutex);
}

_WND_PRIVATE void _wnd_android_on_native_window_created(ANativeActivity *activity, ANativeWindow *window) {
    _WND_UNUSED(activity);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONNATIVEWINDOWCREATED);
    _wnd_android_msg_set_native_window(window);
}

_WND_PRIVATE void _wnd_android_on_native_window_destroyed(ANativeActivity *activity, ANativeWindow *window) {
    _WND_UNUSED(activity);
    _WND_UNUSED(window);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONNATIVEWINDOWDESTROYED);
    _wnd_android_msg_set_native_window(NULL);
}

_WND_PRIVATE void _wnd_android_on_native_window_resized(ANativeActivity *activity, ANativeWindow *window) {
    _WND_UNUSED(activity);
    _WND_UNUSED(window);
    _wnd_android_msg(_WND_ANDROID_MSG_RESIZE);
}

_WND_PRIVATE void _wnd_android_on_content_rect_changed(ANativeActivity *activity, const ARect *rect) {
    _WND_UNUSED(activity);
    _WND_UNUSED(rect);
    _wnd_android_msg(_WND_ANDROID_MSG_RESIZE);
}

_WND_PRIVATE void _wnd_android_msg_set_input_queue(AInputQueue *input) {
    pthread_mutex_lock(&_wnd.android.pt.mutex);
    _wnd.android.pending.input = input;
    _wnd_android_msg(_WND_ANDROID_MSG_SET_INPUT_QUEUE);
    while (_wnd.android.current.input != input) {
        pthread_cond_wait(&_wnd.android.pt.cond, &_wnd.android.pt.mutex);
    }
    pthread_mutex_unlock(&_wnd.android.pt.mutex);
}

_WND_PRIVATE void _wnd_android_on_input_queue_created(ANativeActivity *activity, AInputQueue *queue) {
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONINPUTQUEUECREATED);
    _wnd_android_msg_set_input_queue(queue);
    // The retained window may be attached only after onResume returns.
    if (engine_android_ui_window_focus(activity))
        _wnd_android_msg(_WND_ANDROID_MSG_FOCUS);
}

_WND_PRIVATE void _wnd_android_on_input_queue_destroyed(ANativeActivity *activity, AInputQueue *queue) {
    _WND_UNUSED(activity);
    _WND_UNUSED(queue);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONINPUTQUEUEDESTROYED);
    _wnd_android_msg_set_input_queue(NULL);
}

_WND_PRIVATE void _wnd_android_on_config_changed(ANativeActivity *activity) {
    _WND_UNUSED(activity);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONCONFIGURATIONCHANGED);
    _wnd_android_msg(_WND_ANDROID_MSG_RESIZE);
}

_WND_PRIVATE void _wnd_android_on_low_memory(ANativeActivity *activity) {
    _WND_UNUSED(activity);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONLOWMEMORY);
    _wnd_android_msg(_WND_ANDROID_MSG_LOW_MEMORY);
}

_WND_PRIVATE void _wnd_android_on_destroy(ANativeActivity *activity) {
    _WND_UNUSED(activity);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONDESTROY);

    /* send destroy msg */
    pthread_mutex_lock(&_wnd.android.pt.mutex);
    _wnd_android_msg(_WND_ANDROID_MSG_DESTROY);
    while (!_wnd.android.is_thread_stopped) {
        pthread_cond_wait(&_wnd.android.pt.cond, &_wnd.android.pt.mutex);
    }
    pthread_mutex_unlock(&_wnd.android.pt.mutex);

    /* The old renderer and every frame callback must be gone before another
       NativeActivity can initialize the process-global window state. */
    pthread_join(_wnd.android.pt.thread, NULL);

    /* clean up main thread */
    pthread_cond_destroy(&_wnd.android.pt.cond);
    pthread_mutex_destroy(&_wnd.android.pt.mutex);

    close(_wnd.android.pt.read_from_main_fd);
    close(_wnd.android.pt.write_from_main_fd);

    _WND_INFO(ANDROID_NATIVE_ACTIVITY_DONE);

    wnd_android_panel_touches(false, false);
    _wnd_discard_state();
}

JNIEXPORT
void ANativeActivity_onCreate(ANativeActivity *activity, void *saved_state, size_t saved_state_size) {
    _WND_UNUSED(saved_state);
    _WND_UNUSED(saved_state_size);
    _WND_INFO(ANDROID_NATIVE_ACTIVITY_ONCREATE);

    /* Overview can keep the outgoing Activity alive until the next one has
       drawn. The window and renderer are process-wide. On the UI thread,
       unhook the old callbacks before its delayed surface/input destruction
       can reach the replacement, and join the old loop while it still owns
       its window, input queue and runtime. */
    ANativeActivity *previous = _wnd.android.activity;
    if (previous) {
        _wnd_clear(previous->callbacks, sizeof *previous->callbacks);
        _wnd_android_on_destroy(previous);
        ANativeActivity_finish(previous);
    }

    // the activity is there for wnd_main already; _wnd_init_state clears it,
    // so it's set again after
    _wnd_clear(&_wnd, sizeof(_wnd));
    _wnd.android.activity = activity;
    wnd_desc desc = wnd_main(0, NULL);
    _wnd_init_state(&desc);
    _wnd.android.activity = activity;
    _wnd.android.input_looper = desc.android_buffer_touches ? ALooper_forThread() : NULL;
    _wnd_clear(&_wnd_android_inbox, sizeof _wnd_android_inbox);

    int pipe_fd[2];
    if (pipe(pipe_fd) != 0) {
        _WND_ERROR(ANDROID_CREATE_THREAD_PIPE_FAILED);
        _wnd_android_cleanup();
        _wnd_discard_state();
        return;
    }
    _wnd.android.pt.read_from_main_fd = pipe_fd[0];
    _wnd.android.pt.write_from_main_fd = pipe_fd[1];

    pthread_mutex_init(&_wnd.android.pt.mutex, NULL);
    pthread_cond_init(&_wnd.android.pt.cond, NULL);

    pthread_attr_t attr;
    pthread_attr_init(&attr);
    int thread_error = pthread_create(&_wnd.android.pt.thread, &attr, _wnd_android_loop, 0);
    pthread_attr_destroy(&attr);
    if (thread_error) {
        _WND_ERROR(ANDROID_CREATE_THREAD_FAILED);
        pthread_cond_destroy(&_wnd.android.pt.cond);
        pthread_mutex_destroy(&_wnd.android.pt.mutex);
        close(pipe_fd[0]);
        close(pipe_fd[1]);
        _wnd_android_cleanup();
        _wnd_discard_state();
        return;
    }

    /* wait until main loop has started */
    pthread_mutex_lock(&_wnd.android.pt.mutex);
    while (!_wnd.android.is_thread_started) {
        pthread_cond_wait(&_wnd.android.pt.cond, &_wnd.android.pt.mutex);
    }
    pthread_mutex_unlock(&_wnd.android.pt.mutex);

    /* send create msg */
    pthread_mutex_lock(&_wnd.android.pt.mutex);
    _wnd_android_msg(_WND_ANDROID_MSG_CREATE);
    while (!_wnd.android.has_created) {
        pthread_cond_wait(&_wnd.android.pt.cond, &_wnd.android.pt.mutex);
    }
    pthread_mutex_unlock(&_wnd.android.pt.mutex);

    /* register for callbacks */
    activity->callbacks->onStart = _wnd_android_on_start;
    activity->callbacks->onResume = _wnd_android_on_resume;
    activity->callbacks->onSaveInstanceState = _wnd_android_on_save_instance_state;
    activity->callbacks->onWindowFocusChanged = _wnd_android_on_window_focus_changed;
    activity->callbacks->onPause = _wnd_android_on_pause;
    activity->callbacks->onStop = _wnd_android_on_stop;
    activity->callbacks->onDestroy = _wnd_android_on_destroy;
    activity->callbacks->onNativeWindowCreated = _wnd_android_on_native_window_created;
    activity->callbacks->onNativeWindowResized = _wnd_android_on_native_window_resized;
    /* activity->callbacks->onNativeWindowRedrawNeeded = _wnd_android_on_native_window_redraw_needed; */
    activity->callbacks->onNativeWindowDestroyed = _wnd_android_on_native_window_destroyed;
    activity->callbacks->onInputQueueCreated = _wnd_android_on_input_queue_created;
    activity->callbacks->onInputQueueDestroyed = _wnd_android_on_input_queue_destroyed;
    activity->callbacks->onContentRectChanged = _wnd_android_on_content_rect_changed;
    activity->callbacks->onConfigurationChanged = _wnd_android_on_config_changed;
    activity->callbacks->onLowMemory = _wnd_android_on_low_memory;

    _WND_INFO(ANDROID_NATIVE_ACTIVITY_CREATE_SUCCESS);

    /* NOT A BUG: do NOT call wnd_discard_state() */
}

// ██      ██ ███    ██ ██    ██ ██   ██
// ██      ██ ████   ██ ██    ██  ██ ██
// ██      ██ ██ ██  ██ ██    ██   ███
// ██      ██ ██  ██ ██ ██    ██  ██ ██
// ███████ ██ ██   ████  ██████  ██   ██
//
