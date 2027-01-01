// window_web.c — the "window" in a browser: the page's canvas (#canvas,
// shell.html), its html5 events (emscripten), the clipboard, fullscreen,
// pointer lock; frames from requestAnimationFrame. Included by window.c.
// Began as sokol_app's (LICENSE). bgfx makes the canvas's WebGL 2 context.

#if defined(EM_JS_DEPS)
EM_JS_DEPS(engine_window, "$withStackSave,$stringToUTF8OnStack,$findCanvasEventTarget")
#endif

#ifdef __cplusplus
extern "C" {
#endif

EMSCRIPTEN_KEEPALIVE void _wnd_emsc_onpaste(const char *str) {
    if (_wnd.clipboard.enabled) {
        _wnd_strcpy(str, _wnd.clipboard.buffer, (size_t)_wnd.clipboard.buf_size);
        if (_wnd_events_enabled()) {
            _wnd_init_event(WND_EVENTTYPE_CLIPBOARD_PASTED);
            _wnd_call_event(&_wnd.event);
        }
    }
}

// will be called after the request/exitFullscreen promise rejects
// to restore the _wnd.fullscreen flag to the actual fullscreen state
EMSCRIPTEN_KEEPALIVE void _wnd_emsc_set_fullscreen_flag(int f) {
    _wnd.fullscreen = (bool)f;
}

#ifdef __cplusplus
} /* extern "C" */
#endif

EM_JS(void, wnd_js_add_clipboard_listener, (void), {
    Module.wnd_paste = (event) => {
        const pasted_str = event.clipboardData.getData('text');
        withStackSave(() => {
            const cstr = stringToUTF8OnStack(pasted_str);
            __wnd_emsc_onpaste(cstr);
        });
    };
    window.addEventListener('paste', Module.wnd_paste);
})

EM_JS(void, wnd_js_remove_clipboard_listener, (void), { window.removeEventListener('paste', Module.wnd_paste);
})

EM_JS(int, wnd_js_write_clipboard, (const char* c_str), {
    const str = UTF8ToString(Number(c_str));
    const ta = document.createElement('textarea');
    ta.setAttribute('autocomplete', 'off');
    ta.setAttribute('autocorrect', 'off');
    ta.setAttribute('autocapitalize', 'off');
    ta.setAttribute('spellcheck', 'false');
    // Selecting a temporary field must not open the mobile keyboard or
    // scroll the canvas. Some browsers deny copy outside a user gesture.
    ta.readOnly = true;
    ta.style.cssText = 'position:fixed;left:0;top:0;width:1px;height:1px;opacity:0;pointer-events:none';
    ta.value = str;
    const previous = document.activeElement;
    document.body.appendChild(ta);
    try {
        ta.focus({preventScroll: true});
        ta.select();
        ta.setSelectionRange(0, str.length);
        return document.execCommand('copy') ? 1 : 0;
    } catch (err) {
        return 0;
    } finally {
        ta.remove();
        if (previous && previous.isConnected && previous.focus) {
            previous.focus({preventScroll: true});
        }
    }
})

_WND_PRIVATE bool _wnd_emsc_set_clipboard_string(const char *str) {
    return wnd_js_write_clipboard(str) != 0;
}

EM_JS(void, wnd_js_init, (const char* c_str_target_selector, const char* c_str_document_title), {
    if (c_str_document_title !== 0) {
        document.title = UTF8ToString(Number(c_str_document_title));
    }
    const target_selector_str = UTF8ToString(Number(c_str_target_selector));
    if (Module['canvas'] !== undefined) {
        if (typeof Module['canvas'] === 'object') {
            specialHTMLTargets[target_selector_str] = Module['canvas'];
        } else {
            console.warn("window: Module['canvas'] is set but is not an object");
        }
    }
    Module.wnd_emsc_target = findCanvasEventTarget(target_selector_str);
    if (!Module.wnd_emsc_target) {
        console.warn("window: can't find html5_canvas_selector ", target_selector_str);
    }
    if (!Module.wnd_emsc_target.requestPointerLock) {
        console.warn("window: target doesn't support requestPointerLock: ", target_selector_str);
    }
})

_WND_PRIVATE EM_BOOL _wnd_emsc_pointerlockchange_cb(int emsc_type, const EmscriptenPointerlockChangeEvent *emsc_event, void *user_data) {
    _WND_UNUSED(emsc_type);
    _WND_UNUSED(user_data);
    _wnd.mouse.locked = emsc_event->isActive;
    return EM_TRUE;
}

_WND_PRIVATE EM_BOOL _wnd_emsc_pointerlockerror_cb(int emsc_type, const void *reserved, void *user_data) {
    _WND_UNUSED(emsc_type);
    _WND_UNUSED(reserved);
    _WND_UNUSED(user_data);
    _wnd.mouse.locked = false;
    _wnd.emsc.mouse_lock_requested = false;
    return true;
}

EM_JS(void, wnd_js_request_pointerlock, (void), {
    if (Module.wnd_emsc_target) {
        if (Module.wnd_emsc_target.requestPointerLock) {
            Module.wnd_emsc_target.requestPointerLock();
        }
    }
})

EM_JS(void, wnd_js_exit_pointerlock, (void), {
    if (document.exitPointerLock) {
        document.exitPointerLock();
    }
})

_WND_PRIVATE void _wnd_emsc_lock_mouse(bool lock) {
    if (lock) {
        /* request mouse-lock during event handler invocation (see _wnd_emsc_update_mouse_lock_state) */
        _wnd.emsc.mouse_lock_requested = true;
    } else {
        /* NOTE: the _wnd.mouse_locked state will be set in the pointerlockchange callback */
        _wnd.emsc.mouse_lock_requested = false;
        wnd_js_exit_pointerlock();
    }
}

/* called from inside event handlers to check if mouse lock had been requested,
   and if yes, actually enter mouse lock.
*/
_WND_PRIVATE void _wnd_emsc_update_mouse_lock_state(void) {
    if (_wnd.emsc.mouse_lock_requested) {
        _wnd.emsc.mouse_lock_requested = false;
        wnd_js_request_pointerlock();
    }
}

EM_JS(void, wnd_js_set_cursor, (int shown), {
    if (Module.wnd_emsc_target) {
        Module.wnd_emsc_target.style.cursor = shown ? "auto" : "none";
    }
})

_WND_PRIVATE void _wnd_emsc_update_cursor(bool shown) {
    wnd_js_set_cursor(shown ? 1 : 0);
}

// NOTE: this callback is needed to react to the user actively leaving fullscreen mode via Esc
_WND_PRIVATE EM_BOOL _wnd_emsc_fullscreenchange_cb(int emsc_type, const EmscriptenFullscreenChangeEvent *emsc_event, void *user_data) {
    _WND_UNUSED(emsc_type);
    _WND_UNUSED(user_data);
    _wnd.fullscreen = emsc_event->isFullscreen;
    return true;
}

EM_JS(int, wnd_js_can_toggle_fullscreen, (void), {
    const canvas = Module.wnd_emsc_target;
    if (!canvas) return 0;
    if (canvas.requestFullscreen) return document.fullscreenEnabled !== false;
    if (canvas.webkitRequestFullscreen) return document.webkitFullscreenEnabled !== false;
    return !!canvas.mozRequestFullScreen && document.mozFullScreenEnabled !== false;
})

EM_JS(void, wnd_js_toggle_fullscreen, (void), {
    const canvas = Module.wnd_emsc_target;
    if (!canvas) return;
    const active = document.fullscreenElement || document.webkitFullscreenElement || document.mozFullScreenElement;
    const target = active ? document : canvas;
    const change = active ? (document.exitFullscreen || document.webkitExitFullscreen || document.mozCancelFullScreen)
                          : (canvas.requestFullscreen || canvas.webkitRequestFullscreen || canvas.mozRequestFullScreen);
    const failed = () => __wnd_emsc_set_fullscreen_flag(active ? 1 : 0);
    if (!change) { failed(); return; }
    try {
        const pending = change.call(target);
        // Some prefixed implementations signal completion only via fullscreenchange.
        if (pending && pending.catch) pending.catch(failed);
    } catch (error) {
        failed();
    }
})

_WND_PRIVATE void _wnd_emsc_toggle_fullscreen(void) {
    // toggle the fullscreen flag preliminary, this may be undone
    // when requesting/exiting fullscreen mode actually fails
    _wnd.fullscreen = !_wnd.fullscreen;
    wnd_js_toggle_fullscreen();
}

_WND_PRIVATE uint32_t _wnd_emsc_mouse_button_mods(uint16_t buttons) {
    uint32_t m = 0;
    if (0 != (buttons & (1 << 0))) {
        m |= WND_MODIFIER_LMB;
    }
    if (0 != (buttons & (1 << 1))) {
        m |= WND_MODIFIER_RMB;
    } // not a bug
    if (0 != (buttons & (1 << 2))) {
        m |= WND_MODIFIER_MMB;
    } // not a bug
    return m;
}

_WND_PRIVATE uint32_t _wnd_emsc_mouse_event_mods(const EmscriptenMouseEvent *ev) {
    uint32_t m = 0;
    if (ev->ctrlKey) {
        m |= WND_MODIFIER_CTRL;
    }
    if (ev->shiftKey) {
        m |= WND_MODIFIER_SHIFT;
    }
    if (ev->altKey) {
        m |= WND_MODIFIER_ALT;
    }
    if (ev->metaKey) {
        m |= WND_MODIFIER_SUPER;
    }
    m |= _wnd_emsc_mouse_button_mods(_wnd.emsc.mouse_buttons);
    return m;
}

_WND_PRIVATE uint32_t _wnd_emsc_key_event_mods(const EmscriptenKeyboardEvent *ev) {
    uint32_t m = 0;
    if (ev->ctrlKey) {
        m |= WND_MODIFIER_CTRL;
    }
    if (ev->shiftKey) {
        m |= WND_MODIFIER_SHIFT;
    }
    if (ev->altKey) {
        m |= WND_MODIFIER_ALT;
    }
    if (ev->metaKey) {
        m |= WND_MODIFIER_SUPER;
    }
    m |= _wnd_emsc_mouse_button_mods(_wnd.emsc.mouse_buttons);
    return m;
}

_WND_PRIVATE uint32_t _wnd_emsc_touch_event_mods(const EmscriptenTouchEvent *ev) {
    uint32_t m = 0;
    if (ev->ctrlKey) {
        m |= WND_MODIFIER_CTRL;
    }
    if (ev->shiftKey) {
        m |= WND_MODIFIER_SHIFT;
    }
    if (ev->altKey) {
        m |= WND_MODIFIER_ALT;
    }
    if (ev->metaKey) {
        m |= WND_MODIFIER_SUPER;
    }
    m |= _wnd_emsc_mouse_button_mods(_wnd.emsc.mouse_buttons);
    return m;
}

_WND_PRIVATE EM_BOOL _wnd_emsc_size_changed(int event_type, const EmscriptenUiEvent *ui_event, void *user_data) {
    _WND_UNUSED(event_type);
    _WND_UNUSED(user_data);
    double w, h;
    emscripten_get_element_css_size(_wnd.html5_canvas_selector, &w, &h);
    /* The above method might report zero when toggling HTML5 fullscreen,
       in that case use the window's inner width reported by the
       emscripten event. This works ok when toggling *into* fullscreen
       but doesn't properly restore the previous canvas size when switching
       back from fullscreen.

       In general, due to the HTML5's fullscreen API's flaky nature it is
       recommended to use 'soft fullscreen' (stretching the WebGL canvas
       over the browser windows client rect) with a CSS definition like this:

            position: absolute;
            top: 0px;
            left: 0px;
            margin: 0px;
            border: 0;
            width: 100%;
            height: 100%;
            overflow: hidden;
            display: block;
    */
    if (w < 1.0) {
        w = ui_event->windowInnerWidth;
    } else {
        _wnd.window_width = _wnd_roundf_gzero(w);
    }
    if (h < 1.0) {
        h = ui_event->windowInnerHeight;
    } else {
        _wnd.window_height = _wnd_roundf_gzero(h);
    }
    if (_wnd.desc.high_dpi) {
        _wnd.dpi_scale = emscripten_get_device_pixel_ratio();
    }
    _wnd.framebuffer_width = _wnd_roundf_gzero(w * _wnd.dpi_scale);
    _wnd.framebuffer_height = _wnd_roundf_gzero(h * _wnd.dpi_scale);
    emscripten_set_canvas_element_size(_wnd.html5_canvas_selector, _wnd.framebuffer_width, _wnd.framebuffer_height);
    if (_wnd_events_enabled()) {
        _wnd_init_event(WND_EVENTTYPE_RESIZED);
        _wnd_call_event(&_wnd.event);
    }
    return true;
}

_WND_PRIVATE EM_BOOL _wnd_emsc_mouse_cb(int emsc_type, const EmscriptenMouseEvent *emsc_event, void *user_data) {
    _WND_UNUSED(user_data);
    bool consume_event = true;
    _wnd.emsc.mouse_buttons = emsc_event->buttons;
    if (_wnd.mouse.locked) {
        _wnd.mouse.dx = (float)emsc_event->movementX;
        _wnd.mouse.dy = (float)emsc_event->movementY;
    } else {
        float new_x = emsc_event->targetX * _wnd.dpi_scale;
        float new_y = emsc_event->targetY * _wnd.dpi_scale;
        if (_wnd.mouse.pos_valid) {
            _wnd.mouse.dx = new_x - _wnd.mouse.x;
            _wnd.mouse.dy = new_y - _wnd.mouse.y;
        }
        _wnd.mouse.x = new_x;
        _wnd.mouse.y = new_y;
        _wnd.mouse.pos_valid = true;
    }
    if (_wnd_events_enabled() && (emsc_event->button >= 0) && (emsc_event->button < WND_MAX_MOUSEBUTTONS)) {
        wnd_event_type type;
        bool is_button_event = false;
        bool clear_dxdy = false;
        switch (emsc_type) {
        case EMSCRIPTEN_EVENT_MOUSEDOWN:
            type = WND_EVENTTYPE_MOUSE_DOWN;
            is_button_event = true;
            break;
        case EMSCRIPTEN_EVENT_MOUSEUP:
            type = WND_EVENTTYPE_MOUSE_UP;
            is_button_event = true;
            break;
        case EMSCRIPTEN_EVENT_MOUSEMOVE:
            type = WND_EVENTTYPE_MOUSE_MOVE;
            break;
        case EMSCRIPTEN_EVENT_MOUSEENTER:
            type = WND_EVENTTYPE_MOUSE_ENTER;
            clear_dxdy = true;
            break;
        case EMSCRIPTEN_EVENT_MOUSELEAVE:
            type = WND_EVENTTYPE_MOUSE_LEAVE;
            clear_dxdy = true;
            break;
        default:
            type = WND_EVENTTYPE_INVALID;
            break;
        }
        if (clear_dxdy) {
            _wnd.mouse.dx = 0.0f;
            _wnd.mouse.dy = 0.0f;
        }
        if (type != WND_EVENTTYPE_INVALID) {
            _wnd_init_event(type);
            _wnd.event.time_ns = (int64_t)(emsc_event->timestamp * 1000000.0);
            _wnd.event.modifiers = _wnd_emsc_mouse_event_mods(emsc_event);
            if (is_button_event) {
                switch (emsc_event->button) {
                case 0:
                    _wnd.event.mouse_button = WND_MOUSEBUTTON_LEFT;
                    break;
                case 1:
                    _wnd.event.mouse_button = WND_MOUSEBUTTON_MIDDLE;
                    break;
                case 2:
                    _wnd.event.mouse_button = WND_MOUSEBUTTON_RIGHT;
                    break;
                default:
                    _wnd.event.mouse_button = (wnd_mousebutton)emsc_event->button;
                    break;
                }
            } else {
                _wnd.event.mouse_button = WND_MOUSEBUTTON_INVALID;
            }
            consume_event |= _wnd_call_event(&_wnd.event);
        }
        // mouse lock can only be activated in mouse button events (not in move, enter or leave)
        if (is_button_event) {
            _wnd_emsc_update_mouse_lock_state();
        }
    }
    return consume_event;
}

_WND_PRIVATE EM_BOOL _wnd_emsc_wheel_cb(int emsc_type, const EmscriptenWheelEvent *emsc_event, void *user_data) {
    _WND_UNUSED(emsc_type);
    _WND_UNUSED(user_data);
    bool consume_event = true;
    _wnd.emsc.mouse_buttons = emsc_event->mouse.buttons;
    if (_wnd_events_enabled()) {
        _wnd_init_event(WND_EVENTTYPE_MOUSE_SCROLL);
        _wnd.event.modifiers = _wnd_emsc_mouse_event_mods(&emsc_event->mouse);

        float scale;
        switch (emsc_event->deltaMode) {
        case DOM_DELTA_PIXEL:
            scale = -0.01f;
            break;
        case DOM_DELTA_LINE:
            scale = -1.33f;
            break;
        case DOM_DELTA_PAGE:
            scale = -10.0f;
            break; // FIXME: this is a guess
        default:
            scale = -0.1f;
            break; // shouldn't happen
        }
        _wnd.event.scroll_x = scale * (float)emsc_event->deltaX;
        _wnd.event.scroll_y = scale * (float)emsc_event->deltaY;
        consume_event |= _wnd_call_event(&_wnd.event);
    }
    _wnd_emsc_update_mouse_lock_state();
    return consume_event;
}

static struct {
    const char *str;
    wnd_keycode code;
} _wnd_emsc_keymap[] = {
    {"Backspace", WND_KEYCODE_BACKSPACE},
    {"Tab", WND_KEYCODE_TAB},
    {"Enter", WND_KEYCODE_ENTER},
    {"ShiftLeft", WND_KEYCODE_LEFT_SHIFT},
    {"ShiftRight", WND_KEYCODE_RIGHT_SHIFT},
    {"ControlLeft", WND_KEYCODE_LEFT_CONTROL},
    {"ControlRight", WND_KEYCODE_RIGHT_CONTROL},
    {"AltLeft", WND_KEYCODE_LEFT_ALT},
    {"AltRight", WND_KEYCODE_RIGHT_ALT},
    {"Pause", WND_KEYCODE_PAUSE},
    {"CapsLock", WND_KEYCODE_CAPS_LOCK},
    {"Escape", WND_KEYCODE_ESCAPE},
    {"Space", WND_KEYCODE_SPACE},
    {"PageUp", WND_KEYCODE_PAGE_UP},
    {"PageDown", WND_KEYCODE_PAGE_DOWN},
    {"End", WND_KEYCODE_END},
    {"Home", WND_KEYCODE_HOME},
    {"ArrowLeft", WND_KEYCODE_LEFT},
    {"ArrowUp", WND_KEYCODE_UP},
    {"ArrowRight", WND_KEYCODE_RIGHT},
    {"ArrowDown", WND_KEYCODE_DOWN},
    {"PrintScreen", WND_KEYCODE_PRINT_SCREEN},
    {"Insert", WND_KEYCODE_INSERT},
    {"Delete", WND_KEYCODE_DELETE},
    {"Digit0", WND_KEYCODE_0},
    {"Digit1", WND_KEYCODE_1},
    {"Digit2", WND_KEYCODE_2},
    {"Digit3", WND_KEYCODE_3},
    {"Digit4", WND_KEYCODE_4},
    {"Digit5", WND_KEYCODE_5},
    {"Digit6", WND_KEYCODE_6},
    {"Digit7", WND_KEYCODE_7},
    {"Digit8", WND_KEYCODE_8},
    {"Digit9", WND_KEYCODE_9},
    {"KeyA", WND_KEYCODE_A},
    {"KeyB", WND_KEYCODE_B},
    {"KeyC", WND_KEYCODE_C},
    {"KeyD", WND_KEYCODE_D},
    {"KeyE", WND_KEYCODE_E},
    {"KeyF", WND_KEYCODE_F},
    {"KeyG", WND_KEYCODE_G},
    {"KeyH", WND_KEYCODE_H},
    {"KeyI", WND_KEYCODE_I},
    {"KeyJ", WND_KEYCODE_J},
    {"KeyK", WND_KEYCODE_K},
    {"KeyL", WND_KEYCODE_L},
    {"KeyM", WND_KEYCODE_M},
    {"KeyN", WND_KEYCODE_N},
    {"KeyO", WND_KEYCODE_O},
    {"KeyP", WND_KEYCODE_P},
    {"KeyQ", WND_KEYCODE_Q},
    {"KeyR", WND_KEYCODE_R},
    {"KeyS", WND_KEYCODE_S},
    {"KeyT", WND_KEYCODE_T},
    {"KeyU", WND_KEYCODE_U},
    {"KeyV", WND_KEYCODE_V},
    {"KeyW", WND_KEYCODE_W},
    {"KeyX", WND_KEYCODE_X},
    {"KeyY", WND_KEYCODE_Y},
    {"KeyZ", WND_KEYCODE_Z},
    {"MetaLeft", WND_KEYCODE_LEFT_SUPER},
    {"MetaRight", WND_KEYCODE_RIGHT_SUPER},
    {"Numpad0", WND_KEYCODE_KP_0},
    {"Numpad1", WND_KEYCODE_KP_1},
    {"Numpad2", WND_KEYCODE_KP_2},
    {"Numpad3", WND_KEYCODE_KP_3},
    {"Numpad4", WND_KEYCODE_KP_4},
    {"Numpad5", WND_KEYCODE_KP_5},
    {"Numpad6", WND_KEYCODE_KP_6},
    {"Numpad7", WND_KEYCODE_KP_7},
    {"Numpad8", WND_KEYCODE_KP_8},
    {"Numpad9", WND_KEYCODE_KP_9},
    {"NumpadMultiply", WND_KEYCODE_KP_MULTIPLY},
    {"NumpadAdd", WND_KEYCODE_KP_ADD},
    {"NumpadSubtract", WND_KEYCODE_KP_SUBTRACT},
    {"NumpadDecimal", WND_KEYCODE_KP_DECIMAL},
    {"NumpadDivide", WND_KEYCODE_KP_DIVIDE},
    {"F1", WND_KEYCODE_F1},
    {"F2", WND_KEYCODE_F2},
    {"F3", WND_KEYCODE_F3},
    {"F4", WND_KEYCODE_F4},
    {"F5", WND_KEYCODE_F5},
    {"F6", WND_KEYCODE_F6},
    {"F7", WND_KEYCODE_F7},
    {"F8", WND_KEYCODE_F8},
    {"F9", WND_KEYCODE_F9},
    {"F10", WND_KEYCODE_F10},
    {"F11", WND_KEYCODE_F11},
    {"F12", WND_KEYCODE_F12},
    {"NumLock", WND_KEYCODE_NUM_LOCK},
    {"ScrollLock", WND_KEYCODE_SCROLL_LOCK},
    {"Semicolon", WND_KEYCODE_SEMICOLON},
    {"Equal", WND_KEYCODE_EQUAL},
    {"Comma", WND_KEYCODE_COMMA},
    {"Minus", WND_KEYCODE_MINUS},
    {"Period", WND_KEYCODE_PERIOD},
    {"Slash", WND_KEYCODE_SLASH},
    {"Backquote", WND_KEYCODE_GRAVE_ACCENT},
    {"BracketLeft", WND_KEYCODE_LEFT_BRACKET},
    {"Backslash", WND_KEYCODE_BACKSLASH},
    {"BracketRight", WND_KEYCODE_RIGHT_BRACKET},
    {"Quote", WND_KEYCODE_GRAVE_ACCENT}, // FIXME: ???
    {0, WND_KEYCODE_INVALID},
};

_WND_PRIVATE wnd_keycode _wnd_emsc_translate_key(const char *str) {
    int i = 0;
    const char *keystr;
    while ((keystr = _wnd_emsc_keymap[i].str)) {
        if (0 == strcmp(str, keystr)) {
            return _wnd_emsc_keymap[i].code;
        }
        i += 1;
    }
    return WND_KEYCODE_INVALID;
}

// returns true if the key code is a 'character key', this is used to decide
// if a key event needs to bubble up to create a char event
_WND_PRIVATE bool _wnd_emsc_is_char_key(wnd_keycode key_code) {
    return key_code < WND_KEYCODE_WORLD_1;
}

// A game canvas may explicitly reserve unmodified keys such as Tab or F1.
// Keep the browser's own shortcuts and normal navigation outside the canvas.
EM_JS(int, wnd_js_capture_key, (const char* code), {
    const t = Module.wnd_emsc_target;
    if (!t || !t.getAttribute || (document.activeElement !== t && document.pointerLockElement !== t)) return 0;
    const keys = t.getAttribute("data-wnd-keys");
    return keys && keys.split(" ").includes(UTF8ToString(Number(code))) ? 1 : 0;
})

_WND_PRIVATE EM_BOOL _wnd_emsc_key_cb(int emsc_type, const EmscriptenKeyboardEvent *emsc_event, void *user_data) {
    _WND_UNUSED(user_data);
    bool consume_event = false;
    if (_wnd_events_enabled()) {
        wnd_event_type type;
        switch (emsc_type) {
        case EMSCRIPTEN_EVENT_KEYDOWN:
            type = WND_EVENTTYPE_KEY_DOWN;
            break;
        case EMSCRIPTEN_EVENT_KEYUP:
            type = WND_EVENTTYPE_KEY_UP;
            break;
        case EMSCRIPTEN_EVENT_KEYPRESS:
            type = WND_EVENTTYPE_CHAR;
            break;
        default:
            type = WND_EVENTTYPE_INVALID;
            break;
        }
        if (type != WND_EVENTTYPE_INVALID) {
            bool send_keyup_followup = false;
            _wnd_init_event(type);
            _wnd.event.key_repeat = emsc_event->repeat;
            _wnd.event.modifiers = _wnd_emsc_key_event_mods(emsc_event);
            if (type == WND_EVENTTYPE_CHAR) {
                // NOTE: charCode doesn't appear to be supported on Android Chrome
                _wnd.event.char_code = emsc_event->charCode;
                // (typed characters also reach the page: the phone keyboard's
                // hidden <input>, engine.js)
            } else {
                if (0 != emsc_event->code[0]) {
                    // This code path is for desktop browsers which send untranslated 'physical' key code strings
                    // (which is what we actually want for key events)
                    _wnd.event.key_code = _wnd_emsc_translate_key(emsc_event->code);
                } else {
                    // This code path is for mobile browsers which only send localized key code
                    // strings. Note that the translation will only work for a small subset
                    // of localization-agnostic keys (like Enter, arrow keys, etc...), but
                    // regular alpha-numeric keys will all result in an WND_KEYCODE_INVALID)
                    _wnd.event.key_code = _wnd_emsc_translate_key(emsc_event->key);
                }

                // Special hack for macOS: if the Super key is pressed, macOS doesn't
                //  send keyUp events. As a workaround, to prevent keys from
                //  "sticking", we'll send a keyup event following a keydown
                //  when the SUPER key is pressed
                if ((type == WND_EVENTTYPE_KEY_DOWN) &&
                    (_wnd.event.key_code != WND_KEYCODE_LEFT_SUPER) &&
                    (_wnd.event.key_code != WND_KEYCODE_RIGHT_SUPER) &&
                    (_wnd.event.modifiers & WND_MODIFIER_SUPER)) {
                    send_keyup_followup = true;
                }

                if (type == WND_EVENTTYPE_KEY_DOWN &&
                    !(_wnd.event.modifiers & (WND_MODIFIER_CTRL | WND_MODIFIER_SHIFT | WND_MODIFIER_ALT | WND_MODIFIER_SUPER))) {
                    consume_event |= wnd_js_capture_key(emsc_event->code[0] ? emsc_event->code : emsc_event->key);
                }
            }
            consume_event |= _wnd_call_event(&_wnd.event);
            if (send_keyup_followup) {
                _wnd.event.type = WND_EVENTTYPE_KEY_UP;
                consume_event |= _wnd_call_event(&_wnd.event);
            }
        }
    }
    _wnd_emsc_update_mouse_lock_state();
    return consume_event;
}

_WND_PRIVATE EM_BOOL _wnd_emsc_touch_cb(int emsc_type, const EmscriptenTouchEvent *emsc_event, void *user_data) {
    _WND_UNUSED(user_data);
    bool consume_event = true;
    if (_wnd_events_enabled()) {
        wnd_event_type type;
        switch (emsc_type) {
        case EMSCRIPTEN_EVENT_TOUCHSTART:
            type = WND_EVENTTYPE_TOUCHES_BEGAN;
            break;
        case EMSCRIPTEN_EVENT_TOUCHMOVE:
            type = WND_EVENTTYPE_TOUCHES_MOVED;
            break;
        case EMSCRIPTEN_EVENT_TOUCHEND:
            type = WND_EVENTTYPE_TOUCHES_ENDED;
            break;
        case EMSCRIPTEN_EVENT_TOUCHCANCEL:
            type = WND_EVENTTYPE_TOUCHES_CANCELLED;
            break;
        default:
            type = WND_EVENTTYPE_INVALID;
            break;
        }
        if (type != WND_EVENTTYPE_INVALID) {
            _wnd_init_event(type);
            _wnd.event.time_ns = (int64_t)(emsc_event->timestamp * 1000000.0);
            _wnd.event.modifiers = _wnd_emsc_touch_event_mods(emsc_event);
            _wnd.event.num_touches = emsc_event->numTouches;
            if (_wnd.event.num_touches > WND_MAX_TOUCHPOINTS) {
                _wnd.event.num_touches = WND_MAX_TOUCHPOINTS;
            }
            for (int i = 0; i < _wnd.event.num_touches; i++) {
                const EmscriptenTouchPoint *src = &emsc_event->touches[i];
                wnd_touchpoint *dst = &_wnd.event.touches[i];
                dst->identifier = (uintptr_t)src->identifier;
                dst->pos_x = src->targetX * _wnd.dpi_scale;
                dst->pos_y = src->targetY * _wnd.dpi_scale;
                dst->changed = src->isChanged;
            }
            consume_event |= _wnd_call_event(&_wnd.event);
        }
    }
    return consume_event;
}

_WND_PRIVATE EM_BOOL _wnd_emsc_focus_cb(int emsc_type, const EmscriptenFocusEvent *emsc_event, void *user_data) {
    _WND_UNUSED(emsc_type);
    _WND_UNUSED(emsc_event);
    _WND_UNUSED(user_data);
    if (_wnd_events_enabled()) {
        _wnd_init_event(WND_EVENTTYPE_FOCUSED);
        _wnd_call_event(&_wnd.event);
    }
    return true;
}

_WND_PRIVATE EM_BOOL _wnd_emsc_blur_cb(int emsc_type, const EmscriptenFocusEvent *emsc_event, void *user_data) {
    _WND_UNUSED(emsc_type);
    _WND_UNUSED(emsc_event);
    _WND_UNUSED(user_data);
    if (_wnd_events_enabled()) {
        _wnd_init_event(WND_EVENTTYPE_UNFOCUSED);
        _wnd_call_event(&_wnd.event);
    }
    return true;
}

// Browser animation callbacks may stop completely in a hidden tab. Dispatch
// lifecycle now so the application can snapshot before that happens.
_WND_PRIVATE EM_BOOL _wnd_emsc_visibility_cb(int event_type, const EmscriptenVisibilityChangeEvent *event, void *user_data) {
    _WND_UNUSED(event_type);
    _WND_UNUSED(user_data);
    if (_wnd_events_enabled()) {
        _wnd_init_event(event->hidden ? WND_EVENTTYPE_SUSPENDED : WND_EVENTTYPE_RESUMED);
        _wnd_call_event(&_wnd.event);
    }
    return true;
}

_WND_PRIVATE void _wnd_emsc_register_eventhandlers(void) {
    // NOTE: HTML canvas doesn't receive input focus, this is why key event handlers are added
    // to the window object (this could be worked around by adding a "tab index" to the
    // canvas)
    emscripten_set_mousedown_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_mouse_cb);
    emscripten_set_mouseup_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_mouse_cb);
    emscripten_set_mousemove_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_mouse_cb);
    emscripten_set_mouseenter_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_mouse_cb);
    emscripten_set_mouseleave_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_mouse_cb);
    emscripten_set_wheel_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_wheel_cb);
    emscripten_set_keydown_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, _wnd_emsc_key_cb);
    emscripten_set_keyup_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, _wnd_emsc_key_cb);
    emscripten_set_keypress_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, _wnd_emsc_key_cb);
    emscripten_set_touchstart_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_touch_cb);
    emscripten_set_touchmove_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_touch_cb);
    emscripten_set_touchend_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_touch_cb);
    emscripten_set_touchcancel_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_touch_cb);
    emscripten_set_pointerlockchange_callback(EMSCRIPTEN_EVENT_TARGET_DOCUMENT, 0, true, _wnd_emsc_pointerlockchange_cb);
    emscripten_set_pointerlockerror_callback(EMSCRIPTEN_EVENT_TARGET_DOCUMENT, 0, true, _wnd_emsc_pointerlockerror_cb);
    emscripten_set_focus_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, _wnd_emsc_focus_cb);
    emscripten_set_blur_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, _wnd_emsc_blur_cb);
    emscripten_set_visibilitychange_callback(0, true, _wnd_emsc_visibility_cb);
    emscripten_set_fullscreenchange_callback(_wnd.html5_canvas_selector, 0, true, _wnd_emsc_fullscreenchange_cb);
    if (_wnd.clipboard.enabled) {
        wnd_js_add_clipboard_listener();
    }
}

_WND_PRIVATE void _wnd_emsc_unregister_eventhandlers(void) {
    emscripten_set_mousedown_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_mouseup_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_mousemove_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_mouseenter_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_mouseleave_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_wheel_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_keydown_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, 0);
    emscripten_set_keyup_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, 0);
    emscripten_set_keypress_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, 0);
    emscripten_set_touchstart_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_touchmove_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_touchend_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_touchcancel_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_pointerlockchange_callback(EMSCRIPTEN_EVENT_TARGET_DOCUMENT, 0, true, 0);
    emscripten_set_pointerlockerror_callback(EMSCRIPTEN_EVENT_TARGET_DOCUMENT, 0, true, 0);
    emscripten_set_focus_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, 0);
    emscripten_set_blur_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, 0);
    emscripten_set_visibilitychange_callback(0, true, 0);
    emscripten_set_fullscreenchange_callback(_wnd.html5_canvas_selector, 0, true, 0);
    emscripten_set_resize_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, true, 0);
    if (_wnd.clipboard.enabled) {
        wnd_js_remove_clipboard_listener();
    }
}

EM_JS(int, wnd_js_recreate_canvas, (const char *selector), {
    const key = UTF8ToString(selector);
    const old = Module.wnd_emsc_target || Module.canvas || document.querySelector(key);
    if (!old || !old.parentNode) return 0;
    const focused = document.activeElement === old;
    const next = old.cloneNode(false);
    old.parentNode.replaceChild(next, old);
    Module.canvas = next;
    Module.wnd_emsc_target = next;
    specialHTMLTargets[key] = next;
    if (focused) next.focus();
    Promise.resolve().then(() => window.dispatchEvent(new CustomEvent('konturcanvasreplaced', {detail: {oldCanvas: old, canvas: next}})));
    return 1;
})

int wnd_recreate_canvas(void) {
    _wnd_emsc_unregister_eventhandlers();
    int result = wnd_js_recreate_canvas(_wnd.html5_canvas_selector);
    wnd_js_init(_wnd.html5_canvas_selector, 0);
    _wnd_emsc_register_eventhandlers();
    emscripten_set_resize_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, false, _wnd_emsc_size_changed);
    return result;
}

_WND_PRIVATE int _wnd_emsc_raf_id;
_WND_PRIVATE unsigned _wnd_emsc_raf_generation;
_WND_PRIVATE bool _wnd_emsc_raf_active;

_WND_PRIVATE EM_BOOL _wnd_emsc_frame_animation_loop(double time, void *userData) {
    if (!_wnd.valid || userData != (void *)(uintptr_t)_wnd_emsc_raf_generation) {
        return EM_FALSE;
    }
    _wnd_emsc_raf_id = 0;
    /* A fiber swap can unwind this C callback before its return value reaches
       JavaScript. Emscripten's animation_frame_loop then sees false and stops.
       Queue the one-shot successor before user code can enter Asyncify. */
    _wnd_emsc_raf_id = emscripten_request_animation_frame(_wnd_emsc_frame_animation_loop, userData);
    if (_wnd_emsc_raf_active) {
        return EM_FALSE;
    }
    _wnd_emsc_raf_active = true;
    _wnd_timing_update(&_wnd.timing, time / 1000.0);
    _wnd_frame();
    _wnd_emsc_raf_active = false;

    // quit-handling
    if (_wnd.quit_requested) {
        _wnd_init_event(WND_EVENTTYPE_QUIT_REQUESTED);
        _wnd_call_event(&_wnd.event);
        if (_wnd.quit_requested) {
            _wnd.quit_ordered = true;
        }
    }
    if (_wnd.quit_ordered) {
        if (_wnd_emsc_raf_id) {
            emscripten_cancel_animation_frame(_wnd_emsc_raf_id);
            _wnd_emsc_raf_id = 0;
        }
        _wnd_emsc_unregister_eventhandlers();
        _wnd_call_cleanup();
        _wnd_discard_state();
        return EM_FALSE;
    }
    return EM_FALSE; /* one-shot request: the successor is already queued */
}

_WND_PRIVATE void _wnd_emsc_run(const wnd_desc *desc) {
    _wnd_init_state(desc);
    _wnd.fullscreen = false; // (a page can't start in fullscreen)
    wnd_js_init(_wnd.html5_canvas_selector, 0);
    // the canvas's size comes from the page's CSS; its pixels from that
    double w, h;
    emscripten_get_element_css_size(_wnd.html5_canvas_selector, &w, &h);
    emscripten_set_resize_callback(EMSCRIPTEN_EVENT_TARGET_WINDOW, 0, false, _wnd_emsc_size_changed);
    if (_wnd.desc.high_dpi) {
        _wnd.dpi_scale = emscripten_get_device_pixel_ratio();
    }
    _wnd.window_width = _wnd_roundf_gzero(w);
    _wnd.window_height = _wnd_roundf_gzero(h);
    _wnd.framebuffer_width = _wnd_roundf_gzero(w * _wnd.dpi_scale);
    _wnd.framebuffer_height = _wnd_roundf_gzero(h * _wnd.dpi_scale);
    emscripten_set_canvas_element_size(_wnd.html5_canvas_selector, _wnd.framebuffer_width, _wnd.framebuffer_height);
    _wnd.valid = true;
    _wnd_emsc_register_eventhandlers();
    if (_wnd_emsc_raf_id) {
        emscripten_cancel_animation_frame(_wnd_emsc_raf_id);
    }
    _wnd_emsc_raf_active = false;
    if (++_wnd_emsc_raf_generation == 0)
        ++_wnd_emsc_raf_generation;
    _wnd_emsc_raf_id = emscripten_request_animation_frame(_wnd_emsc_frame_animation_loop, (void *)(uintptr_t)_wnd_emsc_raf_generation);
    // (the state stays: the page's frames go on after this returns; it's let
    // go in the frame loop once quit)
}
