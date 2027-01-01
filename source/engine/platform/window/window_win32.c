// window_win32.c — the window on Windows: Win32, per-monitor DPI, raw
// input for the mouse locked, the clipboard, fullscreen. Included by
// window.c. Began as sokol_app's (LICENSE). bgfx draws into the HWND
// (OpenGL or Direct3D 11).
_WND_PRIVATE bool _wnd_win32_utf8_to_wide(const char *src, wchar_t *dst, int dst_num_bytes) {
    WND_ASSERT(src && dst && (dst_num_bytes > 1));
    _wnd_clear(dst, (size_t)dst_num_bytes);
    const int dst_chars = dst_num_bytes / (int)sizeof(wchar_t);
    const int dst_needed = MultiByteToWideChar(CP_UTF8, 0, src, -1, 0, 0);
    if ((dst_needed > 0) && (dst_needed < dst_chars)) {
        MultiByteToWideChar(CP_UTF8, 0, src, -1, dst, dst_chars);
        return true;
    } else {
        // input string doesn't fit into destination buffer
        return false;
    }
}

_WND_PRIVATE void _wnd_win32_app_event(wnd_event_type type) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE void _wnd_win32_init_keytable(void) {
    /* same as GLFW */
    _wnd.keycodes[0x00B] = WND_KEYCODE_0;
    _wnd.keycodes[0x002] = WND_KEYCODE_1;
    _wnd.keycodes[0x003] = WND_KEYCODE_2;
    _wnd.keycodes[0x004] = WND_KEYCODE_3;
    _wnd.keycodes[0x005] = WND_KEYCODE_4;
    _wnd.keycodes[0x006] = WND_KEYCODE_5;
    _wnd.keycodes[0x007] = WND_KEYCODE_6;
    _wnd.keycodes[0x008] = WND_KEYCODE_7;
    _wnd.keycodes[0x009] = WND_KEYCODE_8;
    _wnd.keycodes[0x00A] = WND_KEYCODE_9;
    _wnd.keycodes[0x01E] = WND_KEYCODE_A;
    _wnd.keycodes[0x030] = WND_KEYCODE_B;
    _wnd.keycodes[0x02E] = WND_KEYCODE_C;
    _wnd.keycodes[0x020] = WND_KEYCODE_D;
    _wnd.keycodes[0x012] = WND_KEYCODE_E;
    _wnd.keycodes[0x021] = WND_KEYCODE_F;
    _wnd.keycodes[0x022] = WND_KEYCODE_G;
    _wnd.keycodes[0x023] = WND_KEYCODE_H;
    _wnd.keycodes[0x017] = WND_KEYCODE_I;
    _wnd.keycodes[0x024] = WND_KEYCODE_J;
    _wnd.keycodes[0x025] = WND_KEYCODE_K;
    _wnd.keycodes[0x026] = WND_KEYCODE_L;
    _wnd.keycodes[0x032] = WND_KEYCODE_M;
    _wnd.keycodes[0x031] = WND_KEYCODE_N;
    _wnd.keycodes[0x018] = WND_KEYCODE_O;
    _wnd.keycodes[0x019] = WND_KEYCODE_P;
    _wnd.keycodes[0x010] = WND_KEYCODE_Q;
    _wnd.keycodes[0x013] = WND_KEYCODE_R;
    _wnd.keycodes[0x01F] = WND_KEYCODE_S;
    _wnd.keycodes[0x014] = WND_KEYCODE_T;
    _wnd.keycodes[0x016] = WND_KEYCODE_U;
    _wnd.keycodes[0x02F] = WND_KEYCODE_V;
    _wnd.keycodes[0x011] = WND_KEYCODE_W;
    _wnd.keycodes[0x02D] = WND_KEYCODE_X;
    _wnd.keycodes[0x015] = WND_KEYCODE_Y;
    _wnd.keycodes[0x02C] = WND_KEYCODE_Z;
    _wnd.keycodes[0x028] = WND_KEYCODE_APOSTROPHE;
    _wnd.keycodes[0x02B] = WND_KEYCODE_BACKSLASH;
    _wnd.keycodes[0x033] = WND_KEYCODE_COMMA;
    _wnd.keycodes[0x00D] = WND_KEYCODE_EQUAL;
    _wnd.keycodes[0x029] = WND_KEYCODE_GRAVE_ACCENT;
    _wnd.keycodes[0x01A] = WND_KEYCODE_LEFT_BRACKET;
    _wnd.keycodes[0x00C] = WND_KEYCODE_MINUS;
    _wnd.keycodes[0x034] = WND_KEYCODE_PERIOD;
    _wnd.keycodes[0x01B] = WND_KEYCODE_RIGHT_BRACKET;
    _wnd.keycodes[0x027] = WND_KEYCODE_SEMICOLON;
    _wnd.keycodes[0x035] = WND_KEYCODE_SLASH;
    _wnd.keycodes[0x056] = WND_KEYCODE_WORLD_2;
    _wnd.keycodes[0x00E] = WND_KEYCODE_BACKSPACE;
    _wnd.keycodes[0x153] = WND_KEYCODE_DELETE;
    _wnd.keycodes[0x14F] = WND_KEYCODE_END;
    _wnd.keycodes[0x01C] = WND_KEYCODE_ENTER;
    _wnd.keycodes[0x001] = WND_KEYCODE_ESCAPE;
    _wnd.keycodes[0x147] = WND_KEYCODE_HOME;
    _wnd.keycodes[0x152] = WND_KEYCODE_INSERT;
    _wnd.keycodes[0x15D] = WND_KEYCODE_MENU;
    _wnd.keycodes[0x151] = WND_KEYCODE_PAGE_DOWN;
    _wnd.keycodes[0x149] = WND_KEYCODE_PAGE_UP;
    _wnd.keycodes[0x045] = WND_KEYCODE_PAUSE;
    _wnd.keycodes[0x146] = WND_KEYCODE_PAUSE;
    _wnd.keycodes[0x039] = WND_KEYCODE_SPACE;
    _wnd.keycodes[0x00F] = WND_KEYCODE_TAB;
    _wnd.keycodes[0x03A] = WND_KEYCODE_CAPS_LOCK;
    _wnd.keycodes[0x145] = WND_KEYCODE_NUM_LOCK;
    _wnd.keycodes[0x046] = WND_KEYCODE_SCROLL_LOCK;
    _wnd.keycodes[0x03B] = WND_KEYCODE_F1;
    _wnd.keycodes[0x03C] = WND_KEYCODE_F2;
    _wnd.keycodes[0x03D] = WND_KEYCODE_F3;
    _wnd.keycodes[0x03E] = WND_KEYCODE_F4;
    _wnd.keycodes[0x03F] = WND_KEYCODE_F5;
    _wnd.keycodes[0x040] = WND_KEYCODE_F6;
    _wnd.keycodes[0x041] = WND_KEYCODE_F7;
    _wnd.keycodes[0x042] = WND_KEYCODE_F8;
    _wnd.keycodes[0x043] = WND_KEYCODE_F9;
    _wnd.keycodes[0x044] = WND_KEYCODE_F10;
    _wnd.keycodes[0x057] = WND_KEYCODE_F11;
    _wnd.keycodes[0x058] = WND_KEYCODE_F12;
    _wnd.keycodes[0x064] = WND_KEYCODE_F13;
    _wnd.keycodes[0x065] = WND_KEYCODE_F14;
    _wnd.keycodes[0x066] = WND_KEYCODE_F15;
    _wnd.keycodes[0x067] = WND_KEYCODE_F16;
    _wnd.keycodes[0x068] = WND_KEYCODE_F17;
    _wnd.keycodes[0x069] = WND_KEYCODE_F18;
    _wnd.keycodes[0x06A] = WND_KEYCODE_F19;
    _wnd.keycodes[0x06B] = WND_KEYCODE_F20;
    _wnd.keycodes[0x06C] = WND_KEYCODE_F21;
    _wnd.keycodes[0x06D] = WND_KEYCODE_F22;
    _wnd.keycodes[0x06E] = WND_KEYCODE_F23;
    _wnd.keycodes[0x076] = WND_KEYCODE_F24;
    _wnd.keycodes[0x038] = WND_KEYCODE_LEFT_ALT;
    _wnd.keycodes[0x01D] = WND_KEYCODE_LEFT_CONTROL;
    _wnd.keycodes[0x02A] = WND_KEYCODE_LEFT_SHIFT;
    _wnd.keycodes[0x15B] = WND_KEYCODE_LEFT_SUPER;
    _wnd.keycodes[0x137] = WND_KEYCODE_PRINT_SCREEN;
    _wnd.keycodes[0x138] = WND_KEYCODE_RIGHT_ALT;
    _wnd.keycodes[0x11D] = WND_KEYCODE_RIGHT_CONTROL;
    _wnd.keycodes[0x036] = WND_KEYCODE_RIGHT_SHIFT;
    _wnd.keycodes[0x136] = WND_KEYCODE_RIGHT_SHIFT;
    _wnd.keycodes[0x15C] = WND_KEYCODE_RIGHT_SUPER;
    _wnd.keycodes[0x150] = WND_KEYCODE_DOWN;
    _wnd.keycodes[0x14B] = WND_KEYCODE_LEFT;
    _wnd.keycodes[0x14D] = WND_KEYCODE_RIGHT;
    _wnd.keycodes[0x148] = WND_KEYCODE_UP;
    _wnd.keycodes[0x052] = WND_KEYCODE_KP_0;
    _wnd.keycodes[0x04F] = WND_KEYCODE_KP_1;
    _wnd.keycodes[0x050] = WND_KEYCODE_KP_2;
    _wnd.keycodes[0x051] = WND_KEYCODE_KP_3;
    _wnd.keycodes[0x04B] = WND_KEYCODE_KP_4;
    _wnd.keycodes[0x04C] = WND_KEYCODE_KP_5;
    _wnd.keycodes[0x04D] = WND_KEYCODE_KP_6;
    _wnd.keycodes[0x047] = WND_KEYCODE_KP_7;
    _wnd.keycodes[0x048] = WND_KEYCODE_KP_8;
    _wnd.keycodes[0x049] = WND_KEYCODE_KP_9;
    _wnd.keycodes[0x04E] = WND_KEYCODE_KP_ADD;
    _wnd.keycodes[0x053] = WND_KEYCODE_KP_DECIMAL;
    _wnd.keycodes[0x135] = WND_KEYCODE_KP_DIVIDE;
    _wnd.keycodes[0x11C] = WND_KEYCODE_KP_ENTER;
    _wnd.keycodes[0x037] = WND_KEYCODE_KP_MULTIPLY;
    _wnd.keycodes[0x04A] = WND_KEYCODE_KP_SUBTRACT;
}

_WND_PRIVATE bool _wnd_win32_wide_to_utf8(const wchar_t *src, char *dst, int dst_num_bytes) {
    WND_ASSERT(src && dst && (dst_num_bytes > 1));
    _wnd_clear(dst, (size_t)dst_num_bytes);
    const int bytes_needed = WideCharToMultiByte(CP_UTF8, 0, src, -1, NULL, 0, NULL, NULL);
    if (bytes_needed <= dst_num_bytes) {
        WideCharToMultiByte(CP_UTF8, 0, src, -1, dst, dst_num_bytes, NULL, NULL);
        return true;
    } else {
        return false;
    }
}

/* updates current window and framebuffer size from the window's client rect, returns true if size has changed */
_WND_PRIVATE bool _wnd_win32_update_dimensions(void) {
    RECT rect;
    if (GetClientRect(_wnd.win32.hwnd, &rect)) {
        float window_width = (float)(rect.right - rect.left) / _wnd.win32.dpi.window_scale;
        float window_height = (float)(rect.bottom - rect.top) / _wnd.win32.dpi.window_scale;
        if ((window_width == 0.0f) && (window_height == 0.0f)) {
            // both width and height being zero means the window is minimized, in that
            // case pretend that the size didn't change (this is consistent with other
            // window systems) - also see: https://github.com/floooh/sokol/issues/1465
            return false;
        }
        _wnd.window_width = _wnd_roundf_gzero(window_width);
        _wnd.window_height = _wnd_roundf_gzero(window_height);
        // NOTE: on Vulkan, updating the framebuffer dimensions and firing the resize-event
        // is handled entirely by the swapchain management code
        int fb_width = _wnd_roundf_gzero(window_width * _wnd.win32.dpi.content_scale);
        int fb_height = _wnd_roundf_gzero(window_height * _wnd.win32.dpi.content_scale);
        if ((fb_width != _wnd.framebuffer_width) || (fb_height != _wnd.framebuffer_height)) {
            _wnd.framebuffer_width = fb_width;
            _wnd.framebuffer_height = fb_height;
            return true;
        }
    } else {
        _wnd.window_width = _wnd.window_height = 1;
        _wnd.framebuffer_width = _wnd.framebuffer_height = 1;
    }
    return false;
}

_WND_PRIVATE void _wnd_win32_set_fullscreen(bool fullscreen, UINT swp_flags) {
    HMONITOR monitor = MonitorFromWindow(_wnd.win32.hwnd, MONITOR_DEFAULTTONEAREST);
    _WND_STRUCT(MONITORINFO, minfo);
    minfo.cbSize = sizeof(MONITORINFO);
    GetMonitorInfo(monitor, &minfo);
    const RECT mr = minfo.rcMonitor;
    const int monitor_w = mr.right - mr.left;
    const int monitor_h = mr.bottom - mr.top;

    const DWORD win_ex_style = WS_EX_APPWINDOW | WS_EX_WINDOWEDGE;
    DWORD win_style;
    RECT rect = {0, 0, 0, 0};

    _wnd.fullscreen = fullscreen;
    if (!_wnd.fullscreen) {
        win_style = _wnd.win32.stored_window_style;
        rect = _wnd.win32.stored_window_rect;
    } else {
        _wnd.win32.stored_window_style = (DWORD)GetWindowLongPtrW(_wnd.win32.hwnd, GWL_STYLE);
        GetWindowRect(_wnd.win32.hwnd, &_wnd.win32.stored_window_rect);
        win_style = WS_POPUP | WS_SYSMENU | WS_VISIBLE;
        rect.left = mr.left;
        rect.top = mr.top;
        rect.right = rect.left + monitor_w;
        rect.bottom = rect.top + monitor_h;
        AdjustWindowRectEx(&rect, win_style, FALSE, win_ex_style);
    }
    const int win_w = rect.right - rect.left;
    const int win_h = rect.bottom - rect.top;
    const int win_x = rect.left;
    const int win_y = rect.top;
    SetWindowLongPtr(_wnd.win32.hwnd, GWL_STYLE, win_style);
    SetWindowPos(_wnd.win32.hwnd, HWND_TOP, win_x, win_y, win_w, win_h, swp_flags | SWP_FRAMECHANGED);
}

_WND_PRIVATE void _wnd_win32_toggle_fullscreen(void) {
    _wnd_win32_set_fullscreen(!_wnd.fullscreen, SWP_SHOWWINDOW);
}

_WND_PRIVATE bool _wnd_win32_cursor_in_content_area(void) {
    POINT pos;
    if (!GetCursorPos(&pos)) {
        return false;
    }
    if (WindowFromPoint(pos) != _wnd.win32.hwnd) {
        return false;
    }
    RECT area;
    GetClientRect(_wnd.win32.hwnd, &area);
    ClientToScreen(_wnd.win32.hwnd, (POINT *)&area.left);
    ClientToScreen(_wnd.win32.hwnd, (POINT *)&area.right);
    return PtInRect(&area, pos) == TRUE;
}

_WND_PRIVATE void _wnd_win32_update_cursor(bool shown, bool skip_area_test) {
    // (from WM_SETCURSOR the area test would be redundant)
    if (!skip_area_test) {
        if (!_wnd_win32_cursor_in_content_area()) {
            return;
        }
    }
    SetCursor(shown ? LoadCursorW(NULL, MAKEINTRESOURCEW(32512)) : NULL); // (IDC_ARROW)
}

_WND_PRIVATE void _wnd_win32_capture_mouse(uint8_t btn_mask) {
    if (0 == _wnd.win32.mouse.capture_mask) {
        SetCapture(_wnd.win32.hwnd);
    }
    _wnd.win32.mouse.capture_mask |= btn_mask;
}

_WND_PRIVATE void _wnd_win32_release_mouse(uint8_t btn_mask) {
    if (0 != _wnd.win32.mouse.capture_mask) {
        _wnd.win32.mouse.capture_mask &= ~btn_mask;
        if (0 == _wnd.win32.mouse.capture_mask) {
            ReleaseCapture();
        }
    }
}

_WND_PRIVATE bool _wnd_win32_is_foreground_window(void) {
    return _wnd.win32.hwnd == GetForegroundWindow();
}

_WND_PRIVATE void _wnd_win32_lock_mouse(bool lock) {
    _wnd.win32.mouse.requested_lock = lock;
}

_WND_PRIVATE void _wnd_win32_free_raw_input_data(void) {
    if (_wnd.win32.raw_input_data.ptr) {
        _wnd_free(_wnd.win32.raw_input_data.ptr);
        _wnd.win32.raw_input_data.ptr = 0;
        _wnd.win32.raw_input_data.size = 0;
    }
}

_WND_PRIVATE void _wnd_win32_alloc_raw_input_data(size_t size) {
    WND_ASSERT(!_wnd.win32.raw_input_data.ptr);
    WND_ASSERT(size > 0);
    _wnd.win32.raw_input_data.ptr = _wnd_malloc(size);
    _wnd.win32.raw_input_data.size = size;
    WND_ASSERT(_wnd.win32.raw_input_data.ptr);
}

_WND_PRIVATE void *_wnd_win32_ensure_raw_input_data(size_t required_size) {
    if (required_size > _wnd.win32.raw_input_data.size) {
        _wnd_win32_free_raw_input_data();
        _wnd_win32_alloc_raw_input_data(required_size);
    }
    // we expect that malloc() returns at least 8-byte aligned memory
    WND_ASSERT((((uintptr_t)_wnd.win32.raw_input_data.ptr) & 7) == 0);
    return _wnd.win32.raw_input_data.ptr;
}

_WND_PRIVATE void _wnd_win32_do_lock_mouse(void) {
    _wnd.mouse.locked = true;

    // hide mouse cursor (NOTE: this maintains a hidden counter, but since
    // only mouse-lock uses ShowCursor this doesn't matter)
    ShowCursor(FALSE);

    // reset dx/dy and release any active mouse capture
    _wnd.mouse.dx = 0.0f;
    _wnd.mouse.dy = 0.0f;
    _wnd_win32_release_mouse(0xFF);

    // store current mouse position so that it can be restored when unlocked
    POINT pos;
    if (GetCursorPos(&pos)) {
        _wnd.win32.mouse.lock.pos_valid = true;
        _wnd.win32.mouse.lock.pos_x = pos.x;
        _wnd.win32.mouse.lock.pos_y = pos.y;
    } else {
        _wnd.win32.mouse.lock.pos_valid = false;
    }

    // while mouse is locked, restrict cursor movement to the client
    // rectangle so that we don't loose any mouse movement events
    RECT client_rect;
    GetClientRect(_wnd.win32.hwnd, &client_rect);
    POINT mid_point;
    mid_point.x = (client_rect.right - client_rect.left) / 2;
    mid_point.y = (client_rect.bottom - client_rect.top) / 2;
    ClientToScreen(_wnd.win32.hwnd, &mid_point);
    RECT clip_rect;
    clip_rect.left = clip_rect.right = mid_point.x;
    clip_rect.top = clip_rect.bottom = mid_point.y;
    ClipCursor(&clip_rect);

    // enable raw input for mouse, starts sending WM_INPUT messages to WinProc (see GLFW)
    const RAWINPUTDEVICE rid = {
        0x01, // usUsagePage: HID_USAGE_PAGE_GENERIC
        0x02, // usUsage: HID_USAGE_GENERIC_MOUSE
        0, // dwFlags
        _wnd.win32.hwnd // hwndTarget
    };
    if (!RegisterRawInputDevices(&rid, 1, sizeof(rid))) {
        _WND_ERROR(WIN32_REGISTER_RAW_INPUT_DEVICES_FAILED_MOUSE_LOCK);
    }
    // in case the raw mouse device only supports absolute position reporting,
    // we need to skip the dx/dy compution for the first WM_INPUT event
    _wnd.win32.mouse.raw_input.pos_valid = false;
}

_WND_PRIVATE void _wnd_win32_do_unlock_mouse(void) {
    _wnd.mouse.locked = false;

    // make mouse cursor visible
    ShowCursor(TRUE);

    // reset dx/dy and release any active mouse capture
    _wnd.mouse.dx = 0.0f;
    _wnd.mouse.dy = 0.0f;
    _wnd_win32_release_mouse(0xFF);

    // disable raw input for mouse
    const RAWINPUTDEVICE rid = {0x01, 0x02, RIDEV_REMOVE, NULL};
    if (!RegisterRawInputDevices(&rid, 1, sizeof(rid))) {
        _WND_ERROR(WIN32_REGISTER_RAW_INPUT_DEVICES_FAILED_MOUSE_UNLOCK);
    }

    // unrestrict mouse movement
    ClipCursor(NULL);

    // restore the 'pre-locked' mouse position
    if (_wnd.win32.mouse.lock.pos_valid) {
        SetCursorPos(_wnd.win32.mouse.lock.pos_x, _wnd.win32.mouse.lock.pos_y);
        _wnd.win32.mouse.lock.pos_valid = false;
    }
}

_WND_PRIVATE void _wnd_win32_update_mouse_lock(void) {
    // mouse lock can only be active when we're the active window
    if (!_wnd_win32_is_foreground_window()) {
        // unlock mouse if currently locked
        if (_wnd.mouse.locked) {
            _wnd_win32_do_unlock_mouse();
        }
        return;
    }

    // nothing to do if requested lock state matches current lock state
    const bool lock = _wnd.win32.mouse.requested_lock;
    if (lock == _wnd.mouse.locked) {
        return;
    }

    // otherwise change into desired state
    if (lock) {
        _wnd_win32_do_lock_mouse();
    } else {
        _wnd_win32_do_unlock_mouse();
    }
}

_WND_PRIVATE bool _wnd_win32_update_monitor(void) {
    const HMONITOR cur_monitor = MonitorFromWindow(_wnd.win32.hwnd, MONITOR_DEFAULTTONULL);
    if (cur_monitor != _wnd.win32.hmonitor) {
        _wnd.win32.hmonitor = cur_monitor;
        return true;
    } else {
        return false;
    }
}

_WND_PRIVATE uint32_t _wnd_win32_mods(void) {
    uint32_t mods = 0;
    if (GetKeyState(VK_SHIFT) & (1 << 15)) {
        mods |= WND_MODIFIER_SHIFT;
    }
    if (GetKeyState(VK_CONTROL) & (1 << 15)) {
        mods |= WND_MODIFIER_CTRL;
    }
    if (GetKeyState(VK_MENU) & (1 << 15)) {
        mods |= WND_MODIFIER_ALT;
    }
    if ((GetKeyState(VK_LWIN) | GetKeyState(VK_RWIN)) & (1 << 15)) {
        mods |= WND_MODIFIER_SUPER;
    }
    const bool swapped = (TRUE == GetSystemMetrics(SM_SWAPBUTTON));
    if (GetAsyncKeyState(VK_LBUTTON)) {
        mods |= swapped ? WND_MODIFIER_RMB : WND_MODIFIER_LMB;
    }
    if (GetAsyncKeyState(VK_RBUTTON)) {
        mods |= swapped ? WND_MODIFIER_LMB : WND_MODIFIER_RMB;
    }
    if (GetAsyncKeyState(VK_MBUTTON)) {
        mods |= WND_MODIFIER_MMB;
    }
    return mods;
}

_WND_PRIVATE void _wnd_win32_mouse_update(LPARAM lParam) {
    if (!_wnd.mouse.locked) {
        const float new_x = (float)GET_X_LPARAM(lParam) * _wnd.win32.dpi.mouse_scale;
        const float new_y = (float)GET_Y_LPARAM(lParam) * _wnd.win32.dpi.mouse_scale;
        if (_wnd.mouse.pos_valid) {
            // don't update dx/dy in the very first event
            _wnd.mouse.dx = new_x - _wnd.mouse.x;
            _wnd.mouse.dy = new_y - _wnd.mouse.y;
        }
        _wnd.mouse.x = new_x;
        _wnd.mouse.y = new_y;
        _wnd.mouse.pos_valid = true;
    }
}

_WND_PRIVATE void _wnd_win32_mouse_event(wnd_event_type type, wnd_mousebutton btn) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd.event.time_ns = (int64_t)(uint32_t)GetMessageTime() * 1000000;
        _wnd.event.modifiers = _wnd_win32_mods();
        _wnd.event.mouse_button = btn;
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE void _wnd_win32_scroll_event(float x, float y) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(WND_EVENTTYPE_MOUSE_SCROLL);
        _wnd.event.modifiers = _wnd_win32_mods();
        _wnd.event.scroll_x = x;
        _wnd.event.scroll_y = y;
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE void _wnd_win32_key_event(wnd_event_type type, int vk, bool repeat) {
    if (_wnd_events_enabled() && (vk < WND_MAX_KEYCODES)) {
        _wnd_init_event(type);
        _wnd.event.modifiers = _wnd_win32_mods();
        _wnd.event.key_code = _wnd.keycodes[vk];
        _wnd.event.key_repeat = repeat;
        _wnd_call_event(&_wnd.event);
        /* check if a CLIPBOARD_PASTED event must be sent too */
        if (_wnd.clipboard.enabled &&
            (type == WND_EVENTTYPE_KEY_DOWN) &&
            (_wnd.event.modifiers == WND_MODIFIER_CTRL) &&
            (_wnd.event.key_code == WND_KEYCODE_V)) {
            _wnd_init_event(WND_EVENTTYPE_CLIPBOARD_PASTED);
            _wnd_call_event(&_wnd.event);
        }
    }
}

_WND_PRIVATE void _wnd_win32_char_event(uint32_t c, bool repeat) {
    if (_wnd_events_enabled() && (c >= 32)) {
        if (c >= 0xD800 && c <= 0xDBFF) {
            _wnd.win32.surrogate = (WCHAR)c - 0xD800;
        } else {
            if (c > 0xDC00 && c <= 0xDFFF) {
                c = (uint32_t)(_wnd.win32.surrogate) << 10 | (c - 0xDC00);
                c += 0x10000;
                _wnd.win32.surrogate = 0;
            }
            _wnd_init_event(WND_EVENTTYPE_CHAR);
            _wnd.event.modifiers = _wnd_win32_mods();
            _wnd.event.char_code = c;
            _wnd.event.key_repeat = repeat;
            _wnd_call_event(&_wnd.event);
        }
    }
}

_WND_PRIVATE void _wnd_win32_dpi_changed(HWND hWnd, LPRECT proposed_win_rect) {
    if (!_wnd.win32.dpi.aware) {
        return;
    }
    HINSTANCE user32 = LoadLibraryA("user32.dll");
    if (!user32) {
        return;
    }
    typedef UINT(WINAPI * GETDPIFORWINDOW_T)(HWND hwnd);
    GETDPIFORWINDOW_T fn_getdpiforwindow = (GETDPIFORWINDOW_T)(void *)GetProcAddress(user32, "GetDpiForWindow");
    if (fn_getdpiforwindow) {
        UINT dpix = fn_getdpiforwindow(_wnd.win32.hwnd);
        _wnd.win32.dpi.window_scale = (float)dpix / 96.0f;
        if (_wnd.desc.high_dpi) {
            _wnd.win32.dpi.content_scale = _wnd.win32.dpi.window_scale;
            _wnd.win32.dpi.mouse_scale = 1.0f;
        } else {
            _wnd.win32.dpi.content_scale = 1.0f;
            _wnd.win32.dpi.mouse_scale = 1.0f / _wnd.win32.dpi.window_scale;
        }
        _wnd.dpi_scale = _wnd.win32.dpi.content_scale;
        SetWindowPos(hWnd, 0,
                     proposed_win_rect->left,
                     proposed_win_rect->top,
                     proposed_win_rect->right - proposed_win_rect->left,
                     proposed_win_rect->bottom - proposed_win_rect->top,
                     SWP_NOZORDER | SWP_NOACTIVATE);
    }
    FreeLibrary(user32);
}

_WND_PRIVATE void _wnd_win32_frame(bool from_winproc) {
    _wnd_frame();
    if (!from_winproc) {
        if (IsIconic(_wnd.win32.hwnd)) {
            Sleep(16);
        }
    }
}

_WND_PRIVATE LRESULT CALLBACK _wnd_win32_wndproc(HWND hWnd, UINT uMsg, WPARAM wParam, LPARAM lParam) {
    if (!_wnd.win32.in_create_window) {
        switch (uMsg) {
        case WM_CLOSE:
            /* only give user a chance to intervene when wnd_quit() wasn't already called */
            if (!_wnd.quit_ordered) {
                /* if window should be closed and event handling is enabled, give user code
                        a change to intervene via wnd_cancel_quit()
                    */
                _wnd.quit_requested = true;
                _wnd_win32_app_event(WND_EVENTTYPE_QUIT_REQUESTED);
                /* if user code hasn't intervened, quit the app */
                if (_wnd.quit_requested) {
                    _wnd.quit_ordered = true;
                }
            }
            if (_wnd.quit_ordered) {
                PostQuitMessage(0);
            }
            return 0;
        case WM_SYSCOMMAND:
            switch (wParam & 0xFFF0) {
            case SC_SCREENSAVE:
            case SC_MONITORPOWER:
                if (_wnd.fullscreen) {
                    /* disable screen saver and blanking in fullscreen mode */
                    return 0;
                }
                break;
            case SC_KEYMENU:
                /* user trying to access menu via ALT */
                return 0;
            }
            break;
        case WM_ERASEBKGND:
            return 1;
        case WM_SIZE: {
            const bool iconified = wParam == SIZE_MINIMIZED;
            if (iconified != _wnd.win32.iconified) {
                _wnd.win32.iconified = iconified;
                if (iconified) {
                    _wnd_win32_app_event(WND_EVENTTYPE_ICONIFIED);
                } else {
                    _wnd_win32_app_event(WND_EVENTTYPE_RESTORED);
                }
            }
        } break;
        case WM_SETFOCUS:
            _wnd_win32_app_event(WND_EVENTTYPE_FOCUSED);
            break;
        case WM_KILLFOCUS:
            _wnd_win32_app_event(WND_EVENTTYPE_UNFOCUSED);
            break;
        case WM_SETCURSOR:
            if (LOWORD(lParam) == HTCLIENT) {
                _wnd_win32_update_cursor(_wnd.mouse.shown, true);
                return TRUE;
            }
            break;
        case WM_DPICHANGED: {
            /* Update window's DPI and size if its moved to another monitor with a different DPI
                   Only sent if DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 is used.
                */
            _wnd_win32_dpi_changed(hWnd, (LPRECT)lParam);
            break;
        }
        case WM_LBUTTONDOWN:
            _wnd_win32_mouse_update(lParam);
            _wnd_win32_mouse_event(WND_EVENTTYPE_MOUSE_DOWN, WND_MOUSEBUTTON_LEFT);
            _wnd_win32_capture_mouse(1 << WND_MOUSEBUTTON_LEFT);
            break;
        case WM_RBUTTONDOWN:
            _wnd_win32_mouse_update(lParam);
            _wnd_win32_mouse_event(WND_EVENTTYPE_MOUSE_DOWN, WND_MOUSEBUTTON_RIGHT);
            _wnd_win32_capture_mouse(1 << WND_MOUSEBUTTON_RIGHT);
            break;
        case WM_MBUTTONDOWN:
            _wnd_win32_mouse_update(lParam);
            _wnd_win32_mouse_event(WND_EVENTTYPE_MOUSE_DOWN, WND_MOUSEBUTTON_MIDDLE);
            _wnd_win32_capture_mouse(1 << WND_MOUSEBUTTON_MIDDLE);
            break;
        case WM_LBUTTONUP:
            _wnd_win32_mouse_update(lParam);
            _wnd_win32_mouse_event(WND_EVENTTYPE_MOUSE_UP, WND_MOUSEBUTTON_LEFT);
            _wnd_win32_release_mouse(1 << WND_MOUSEBUTTON_LEFT);
            break;
        case WM_RBUTTONUP:
            _wnd_win32_mouse_update(lParam);
            _wnd_win32_mouse_event(WND_EVENTTYPE_MOUSE_UP, WND_MOUSEBUTTON_RIGHT);
            _wnd_win32_release_mouse(1 << WND_MOUSEBUTTON_RIGHT);
            break;
        case WM_MBUTTONUP:
            _wnd_win32_mouse_update(lParam);
            _wnd_win32_mouse_event(WND_EVENTTYPE_MOUSE_UP, WND_MOUSEBUTTON_MIDDLE);
            _wnd_win32_release_mouse(1 << WND_MOUSEBUTTON_MIDDLE);
            break;
        case WM_MOUSEMOVE:
            if (!_wnd.mouse.locked) {
                _wnd_win32_mouse_update(lParam);
                if (!_wnd.win32.mouse.tracked) {
                    _wnd.win32.mouse.tracked = true;
                    _WND_STRUCT(TRACKMOUSEEVENT, tme);
                    tme.cbSize = sizeof(tme);
                    tme.dwFlags = TME_LEAVE;
                    tme.hwndTrack = _wnd.win32.hwnd;
                    TrackMouseEvent(&tme);
                    _wnd.mouse.dx = 0.0f;
                    _wnd.mouse.dy = 0.0f;
                    _wnd_win32_mouse_event(WND_EVENTTYPE_MOUSE_ENTER, WND_MOUSEBUTTON_INVALID);
                }
                _wnd_win32_mouse_event(WND_EVENTTYPE_MOUSE_MOVE, WND_MOUSEBUTTON_INVALID);
            }
            break;
        case WM_INPUT:
            /* raw mouse input during mouse-lock */
            if (_wnd.mouse.locked) {
                HRAWINPUT ri = (HRAWINPUT)lParam;
                // see: https://docs.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getrawinputdata
                // also see: https://github.com/glfw/glfw/blob/e7ea71be039836da3a98cea55ae5569cb5eb885c/src/win32_window.c#L912-L924

                // first poll for required size to alloc/grow input buffer, then get the actual data
                UINT size = 0;
                GetRawInputData(ri, RID_INPUT, NULL, &size, sizeof(RAWINPUTHEADER));
                void *raw_input_data_ptr = _wnd_win32_ensure_raw_input_data(size);
                if ((UINT)-1 == GetRawInputData(ri, RID_INPUT, raw_input_data_ptr, &size, sizeof(RAWINPUTHEADER))) {
                    _WND_ERROR(WIN32_GET_RAW_INPUT_DATA_FAILED);
                    break;
                }
                const RAWINPUT *raw_mouse_data = (const RAWINPUT *)raw_input_data_ptr;
                if (raw_mouse_data->data.mouse.usFlags & MOUSE_MOVE_ABSOLUTE) {
                    /* mouse only reports absolute position
                           NOTE: This code is untested and will most likely behave wrong in Remote Desktop sessions.
                           (such remote desktop sessions are setting the MOUSE_MOVE_ABSOLUTE flag).
                           See: https://github.com/floooh/sokol/issues/806 and
                           https://github.com/microsoft/DirectXTK/commit/ef56b63f3739381e451f7a5a5bd2c9779d2a7555)
                        */
                    LONG new_x = raw_mouse_data->data.mouse.lLastX;
                    LONG new_y = raw_mouse_data->data.mouse.lLastY;
                    if (_wnd.win32.mouse.raw_input.pos_valid) {
                        _wnd.mouse.dx = (float)(new_x - _wnd.win32.mouse.raw_input.pos_x);
                        _wnd.mouse.dy = (float)(new_y - _wnd.win32.mouse.raw_input.pos_y);
                    }
                    _wnd.win32.mouse.raw_input.pos_x = new_x;
                    _wnd.win32.mouse.raw_input.pos_y = new_y;
                    _wnd.win32.mouse.raw_input.pos_valid = true;
                } else {
                    /* mouse reports movement delta (this seems to be the common case) */
                    _wnd.mouse.dx = (float)raw_mouse_data->data.mouse.lLastX;
                    _wnd.mouse.dy = (float)raw_mouse_data->data.mouse.lLastY;
                }
                _wnd_win32_mouse_event(WND_EVENTTYPE_MOUSE_MOVE, WND_MOUSEBUTTON_INVALID);
            }
            break;

        case WM_MOUSELEAVE:
            if (!_wnd.mouse.locked) {
                _wnd.mouse.dx = 0.0f;
                _wnd.mouse.dy = 0.0f;
                _wnd.win32.mouse.tracked = false;
                _wnd_win32_mouse_event(WND_EVENTTYPE_MOUSE_LEAVE, WND_MOUSEBUTTON_INVALID);
            }
            break;
        case WM_MOUSEWHEEL:
            _wnd_win32_scroll_event(0.0f, (float)GET_WHEEL_DELTA_WPARAM(wParam) / (float)WHEEL_DELTA);
            break;
        case WM_MOUSEHWHEEL:
            _wnd_win32_scroll_event(-(float)GET_WHEEL_DELTA_WPARAM(wParam) / (float)WHEEL_DELTA, 0.0f);
            break;
        case WM_CHAR:
            _wnd_win32_char_event((uint32_t)wParam, !!(lParam & 0x40000000));
            break;
        case WM_KEYDOWN:
        case WM_SYSKEYDOWN:
            _wnd_win32_key_event(WND_EVENTTYPE_KEY_DOWN, (int)(HIWORD(lParam) & 0x1FF), !!(lParam & 0x40000000));
            break;
        case WM_KEYUP:
        case WM_SYSKEYUP:
            _wnd_win32_key_event(WND_EVENTTYPE_KEY_UP, (int)(HIWORD(lParam) & 0x1FF), false);
            break;
        case WM_ENTERSIZEMOVE:
            SetTimer(_wnd.win32.hwnd, 1, USER_TIMER_MINIMUM, NULL);
            break;
        case WM_EXITSIZEMOVE:
            KillTimer(_wnd.win32.hwnd, 1);
            break;
        case WM_TIMER:
            _wnd_timing_update(&_wnd.timing, 0.0);
            _wnd_win32_frame(true);
            // (the size is checked after the frame, in the run loop: here
            // each frame would make the swap chain again)
            break;
        case WM_NCLBUTTONDOWN:
            /* workaround for half-second pause when starting to move window
                    see: https://gamedev.net/forums/topic/672094-keeping-things-moving-during-win32-moveresize-events/5254386/
                */
            if (SendMessage(_wnd.win32.hwnd, WM_NCHITTEST, wParam, lParam) == HTCAPTION) {
                POINT point = {0, 0};
                if (GetCursorPos(&point)) {
                    ScreenToClient(_wnd.win32.hwnd, &point);
                    PostMessage(_wnd.win32.hwnd, WM_MOUSEMOVE, 0, ((uint32_t)point.x) | (((uint32_t)point.y) << 16));
                }
            }
            break;

        default:
            break;
        }
    }
    return DefWindowProcW(hWnd, uMsg, wParam, lParam);
}

static int _wnd_win32_cloak_frames;
_WND_PRIVATE void _wnd_win32_cloak(bool on) {
    typedef HRESULT(WINAPI * set_attribute_t)(HWND, DWORD, LPCVOID, DWORD);
    static set_attribute_t set_attribute;
    static bool loaded;
    if (!loaded) {
        loaded = true;
        HMODULE dwm = LoadLibraryW(L"dwmapi.dll");
        set_attribute = dwm ? (set_attribute_t)(void *)GetProcAddress(dwm, "DwmSetWindowAttribute") : NULL;
    }
    _wnd_win32_cloak_frames = on ? 2 : 0;
    if (set_attribute && _wnd.win32.hwnd) {
        BOOL value = on ? TRUE : FALSE;
        set_attribute(_wnd.win32.hwnd, 13 /* DWMWA_CLOAK */, &value, sizeof value);
    }
}

_WND_PRIVATE void _wnd_win32_create_window(void) {
    _WND_STRUCT(WNDCLASSW, wndclassw);
    // Layered windows cannot use CS_OWNDC/CS_CLASSDC. WGL retains its GetDC
    // handle until the graphics context closes, including with a common DC.
    wndclassw.style = CS_HREDRAW | CS_VREDRAW | (_wnd.desc.transparent_window ? 0 : CS_OWNDC);
    wndclassw.lpfnWndProc = (WNDPROC)_wnd_win32_wndproc;
    wndclassw.hInstance = GetModuleHandleW(NULL);
    wndclassw.hCursor = LoadCursor(NULL, IDC_ARROW);
    wndclassw.hIcon = LoadIcon(NULL, IDI_WINLOGO);
    wndclassw.lpszClassName = L"ENGINEWINDOW";
    RegisterClassW(&wndclassw);

    /* NOTE: regardless whether fullscreen is requested or not, a regular
       windowed-mode window will always be created first (however in hidden
       mode, so that no windowed-mode window pops up before the fullscreen window)
    */
    const DWORD win_ex_style = WS_EX_APPWINDOW | WS_EX_WINDOWEDGE;
    RECT rect = {0, 0, 0, 0};
    DWORD win_style = WS_CLIPSIBLINGS | WS_CLIPCHILDREN | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SIZEBOX;
    rect.right = (int)((float)_wnd.window_width * _wnd.win32.dpi.window_scale);
    rect.bottom = (int)((float)_wnd.window_height * _wnd.win32.dpi.window_scale);
    const bool use_default_width = 0 == _wnd.window_width;
    const bool use_default_height = 0 == _wnd.window_height;
    AdjustWindowRectEx(&rect, win_style, FALSE, win_ex_style);
    const int win_width = rect.right - rect.left;
    const int win_height = rect.bottom - rect.top;
    _wnd.win32.in_create_window = true;
    _wnd.win32.surrogate = 0;
    _wnd.win32.hwnd = CreateWindowExW(
        win_ex_style, // dwExStyle
        L"ENGINEWINDOW", // lpClassName
        _wnd.window_title_wide, // lpWindowName
        win_style, // dwStyle
        CW_USEDEFAULT, // X
        SW_HIDE, // Y (NOTE: CW_USEDEFAULT is not used for position here, but internally calls ShowWindow!
        use_default_width ? CW_USEDEFAULT : win_width, // nWidth
        use_default_height ? CW_USEDEFAULT : win_height, // nHeight (NOTE: if width is CW_USEDEFAULT, height is actually ignored)
        NULL, // hWndParent
        NULL, // hMenu
        GetModuleHandle(NULL), // hInstance
        NULL); // lParam
    _wnd.win32.in_create_window = false;
    _wnd.win32.dc = GetDC(_wnd.win32.hwnd);
    _wnd.win32.hmonitor = MonitorFromWindow(_wnd.win32.hwnd, MONITOR_DEFAULTTONULL);
    WND_ASSERT(_wnd.win32.dc);

    /* this will get the actual windowed-mode window size, if fullscreen
       is requested, the set_fullscreen function will then capture the
       current window rectangle, which then might be used later to
       restore the window position when switching back to windowed
    */
    _wnd_win32_update_dimensions();
    if (_wnd.fullscreen) {
        _wnd_win32_set_fullscreen(_wnd.fullscreen, SWP_HIDEWINDOW);
        _wnd_win32_update_dimensions();
    }
    /* The application styles its window (borderless, popup) in init, after creation:
       keep the window cloaked until two frames are presented, so the default
       caption and an empty client area never appear on screen. */
    _wnd_win32_cloak(true);
    ShowWindow(_wnd.win32.hwnd, SW_SHOW);
}

_WND_PRIVATE void _wnd_win32_destroy_window(void) {
    if (_wnd.win32.dc) { ReleaseDC(_wnd.win32.hwnd, _wnd.win32.dc); _wnd.win32.dc = NULL; }
    DestroyWindow(_wnd.win32.hwnd);
    _wnd.win32.hwnd = 0;
    UnregisterClassW(L"ENGINEWINDOW", GetModuleHandleW(NULL));
}

_WND_PRIVATE void _wnd_win32_init_dpi(void) {

    DECLARE_HANDLE(DPI_AWARENESS_CONTEXT_T);
    typedef BOOL(WINAPI * SETPROCESSDPIAWARE_T)(void);
    typedef bool(WINAPI * SETPROCESSDPIAWARENESSCONTEXT_T)(DPI_AWARENESS_CONTEXT_T); // since Windows 10, version 1703
    typedef HRESULT(WINAPI * SETPROCESSDPIAWARENESS_T)(PROCESS_DPI_AWARENESS);
    typedef HRESULT(WINAPI * GETDPIFORMONITOR_T)(HMONITOR, MONITOR_DPI_TYPE, UINT *, UINT *);

    SETPROCESSDPIAWARE_T fn_setprocessdpiaware = 0;
    SETPROCESSDPIAWARENESS_T fn_setprocessdpiawareness = 0;
    GETDPIFORMONITOR_T fn_getdpiformonitor = 0;
    SETPROCESSDPIAWARENESSCONTEXT_T fn_setprocessdpiawarenesscontext = 0;

    HINSTANCE user32 = LoadLibraryA("user32.dll");
    if (user32) {
        fn_setprocessdpiaware = (SETPROCESSDPIAWARE_T)(void *)GetProcAddress(user32, "SetProcessDPIAware");
        fn_setprocessdpiawarenesscontext = (SETPROCESSDPIAWARENESSCONTEXT_T)(void *)GetProcAddress(user32, "SetProcessDpiAwarenessContext");
    }
    HINSTANCE shcore = LoadLibraryA("shcore.dll");
    if (shcore) {
        fn_setprocessdpiawareness = (SETPROCESSDPIAWARENESS_T)(void *)GetProcAddress(shcore, "SetProcessDpiAwareness");
        fn_getdpiformonitor = (GETDPIFORMONITOR_T)(void *)GetProcAddress(shcore, "GetDpiForMonitor");
    }
    /*
        NOTE on SetProcessDpiAware() vs SetProcessDpiAwareness() vs SetProcessDpiAwarenessContext():

        These are different attempts to get DPI handling on Windows right, from oldest
        to newest. SetProcessDpiAwarenessContext() is required for the new
        DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 method.
    */
    bool init_dpi_awareness = true;
    // no high_dpi: the process DPI-unaware, Windows scales the window up
    if (!_wnd.desc.high_dpi) {
        _wnd.win32.dpi.aware = false;
        if (fn_setprocessdpiawareness) {
            fn_setprocessdpiawareness(PROCESS_DPI_UNAWARE);
        }
        init_dpi_awareness = false;
    }
    if (init_dpi_awareness) {
        if (fn_setprocessdpiawareness) {
            // first try the Win10 Creator Update per-monitor-dpi awareness, if that fails, fall back to system-dpi-awareness
            // NOTE: if DPI awareness had already been set otherwise (e.g. via manifest.xml) both calls will fail
            _wnd.win32.dpi.aware = true;
            DPI_AWARENESS_CONTEXT_T per_monitor_aware_v2 = (DPI_AWARENESS_CONTEXT_T)-4;
            if (!(fn_setprocessdpiawarenesscontext && fn_setprocessdpiawarenesscontext(per_monitor_aware_v2))) {
                // fallback to system-dpi-aware
                fn_setprocessdpiawareness(PROCESS_SYSTEM_DPI_AWARE);
            }
        } else if (fn_setprocessdpiaware) {
            // fallback for Windows 7
            _wnd.win32.dpi.aware = true;
            fn_setprocessdpiaware();
        }
    }
    // get dpi scale factor for main monitor
    if (fn_getdpiformonitor && _wnd.win32.dpi.aware) {
        POINT pt = {1, 1};
        HMONITOR hm = MonitorFromPoint(pt, MONITOR_DEFAULTTONEAREST);
        UINT dpix, dpiy;
        HRESULT hr = fn_getdpiformonitor(hm, MDT_EFFECTIVE_DPI, &dpix, &dpiy);
        _WND_UNUSED(hr);
        WND_ASSERT(SUCCEEDED(hr));
        // clamp window scale to an integer factor
        _wnd.win32.dpi.window_scale = (float)dpix / 96.0f;
    } else {
        _wnd.win32.dpi.window_scale = 1.0f;
    }
    if (_wnd.desc.high_dpi) {
        _wnd.win32.dpi.content_scale = _wnd.win32.dpi.window_scale;
        _wnd.win32.dpi.mouse_scale = 1.0f;
    } else {
        _wnd.win32.dpi.content_scale = 1.0f;
        _wnd.win32.dpi.mouse_scale = 1.0f / _wnd.win32.dpi.window_scale;
    }
    _wnd.dpi_scale = _wnd.win32.dpi.content_scale;
    if (user32) {
        FreeLibrary(user32);
    }
    if (shcore) {
        FreeLibrary(shcore);
    }
}

_WND_PRIVATE bool _wnd_win32_set_clipboard_string(const char *str) {
    WND_ASSERT(str);
    WND_ASSERT(_wnd.win32.hwnd);
    WND_ASSERT(_wnd.clipboard.enabled && (_wnd.clipboard.buf_size > 0));

    if (!OpenClipboard(_wnd.win32.hwnd)) {
        return false;
    }

    HANDLE object = 0;
    wchar_t *wchar_buf = 0;

    const SIZE_T wchar_buf_size = (SIZE_T)_wnd.clipboard.buf_size * sizeof(wchar_t);
    object = GlobalAlloc(GMEM_MOVEABLE, wchar_buf_size);
    if (NULL == object) {
        goto error;
    }
    wchar_buf = (wchar_t *)GlobalLock(object);
    if (NULL == wchar_buf) {
        goto error;
    }
    if (!_wnd_win32_utf8_to_wide(str, wchar_buf, (int)wchar_buf_size)) {
        goto error;
    }
    GlobalUnlock(object);
    wchar_buf = 0;
    EmptyClipboard();
    // NOTE: when successful, SetClipboardData() takes ownership of memory object!
    if (NULL == SetClipboardData(CF_UNICODETEXT, object)) {
        goto error;
    }
    CloseClipboard();
    return true;

error:
    if (wchar_buf) {
        GlobalUnlock(object);
    }
    if (object) {
        GlobalFree(object);
    }
    CloseClipboard();
    return false;
}

_WND_PRIVATE const char *_wnd_win32_get_clipboard_string(void) {
    WND_ASSERT(_wnd.clipboard.enabled && _wnd.clipboard.buffer);
    WND_ASSERT(_wnd.win32.hwnd);
    if (!OpenClipboard(_wnd.win32.hwnd)) {
        /* silently ignore any errors and just return the current
           content of the local clipboard buffer
        */
        return _wnd.clipboard.buffer;
    }
    HANDLE object = GetClipboardData(CF_UNICODETEXT);
    if (!object) {
        CloseClipboard();
        return _wnd.clipboard.buffer;
    }
    const wchar_t *wchar_buf = (const wchar_t *)GlobalLock(object);
    if (!wchar_buf) {
        CloseClipboard();
        return _wnd.clipboard.buffer;
    }
    if (!_wnd_win32_wide_to_utf8(wchar_buf, _wnd.clipboard.buffer, _wnd.clipboard.buf_size)) {
        _WND_ERROR(CLIPBOARD_STRING_TOO_BIG);
    }
    GlobalUnlock(object);
    CloseClipboard();
    return _wnd.clipboard.buffer;
}

_WND_PRIVATE void _wnd_win32_update_window_title(void) {
    _wnd_win32_utf8_to_wide(_wnd.window_title, _wnd.window_title_wide, sizeof(_wnd.window_title_wide));
    SetWindowTextW(_wnd.win32.hwnd, _wnd.window_title_wide);
}

/* don't laugh, but this seems to be the easiest and most robust
   way to check if we're running on Win10

   From: https://github.com/videolan/vlc/blob/232fb13b0d6110c4d1b683cde24cf9a7f2c5c2ea/modules/video_output/win32/d3d11_swapchain.c#L263
*/
_WND_PRIVATE bool _wnd_win32_is_win10_or_greater(void) {
    HMODULE h = GetModuleHandleW(L"kernel32.dll");
    if (NULL != h) {
        return (NULL != GetProcAddress(h, "GetSystemCpuSetInformation"));
    } else {
        return false;
    }
}

_WND_PRIVATE void _wnd_win32_run(const wnd_desc *desc) {
    _wnd_init_state(desc);
    _wnd.win32.is_win10_or_greater = _wnd_win32_is_win10_or_greater();
    _wnd_win32_init_keytable();
    _wnd_win32_utf8_to_wide(_wnd.window_title, _wnd.window_title_wide, sizeof(_wnd.window_title_wide));
    _wnd_win32_init_dpi();
    _wnd_win32_create_window();
    _wnd.valid = true;

    bool done = false;
    while (!(done || _wnd.quit_ordered)) {
        _wnd_timing_update(&_wnd.timing, 0.0);
        MSG msg;
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
            if (WM_QUIT == msg.message) {
                done = true;
                continue;
            } else {
                TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
        }
        _wnd_win32_frame(false);
        if (_wnd_win32_cloak_frames > 0 && --_wnd_win32_cloak_frames == 0) {
            _wnd_win32_cloak(false);
        }
        // the window resized: checked here, not in WM_SIZE (each step of a
        // drag would make the swap chain again)
        if (_wnd_win32_update_dimensions()) {
            _wnd_win32_app_event(WND_EVENTTYPE_RESIZED);
        }
        if (_wnd.quit_requested) {
            PostMessage(_wnd.win32.hwnd, WM_CLOSE, 0, 0);
        }
        // update mouse-lock state
        _wnd_win32_update_mouse_lock();
    }
    _wnd_call_cleanup();

    _wnd_win32_destroy_window();
    _wnd_win32_free_raw_input_data();
    _wnd_discard_state();
}

#ifdef _MSC_VER
#pragma warning(pop)
#endif
