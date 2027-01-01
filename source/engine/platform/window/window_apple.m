// window_apple.m — the window on macOS (Cocoa) and iOS (UIKit, a scene):
// a view backed by a CAMetalLayer, frames from a CADisplayLink, input, the
// clipboard (macOS), the on-screen keyboard (iOS). Included by window.c,
// compiled as Objective-C with ARC. Began as sokol_app's (LICENSE). bgfx
// draws into the layer (Metal): its device, pixel format and drawables.

#if __has_feature(objc_arc)
#define _WND_OBJC_RELEASE(obj) \
    { obj = nil; }
#define _WND_OBJC_RETAIN(obj) (obj)
#else
#define _WND_OBJC_RELEASE(obj) \
    {                          \
        [obj release];         \
        obj = nil;             \
    }
#define _WND_OBJC_RETAIN(obj) [(obj) retain]
#endif

// ███    ███  █████   ██████  ██████  ███████
// ████  ████ ██   ██ ██      ██    ██ ██
// ██ ████ ██ ███████ ██      ██    ██ ███████
// ██  ██  ██ ██   ██ ██      ██    ██      ██
// ██      ██ ██   ██  ██████  ██████  ███████
//
// >>macos
#if defined(_WND_MACOS)

#define _WND_MACOS_MTL_OBSCURED_FRAME_DURATION_IN_SECONDS (0.0166667)

_WND_PRIVATE NSInteger _wnd_macos_max_fps(void) {
    return [NSScreen.mainScreen maximumFramesPerSecond];
}

_WND_PRIVATE bool _wnd_macos_mtl_display_link_active(void) {
    return (nil != _wnd.mtl.display_link) && (!_wnd.mtl.display_link.paused);
}

_WND_PRIVATE void _wnd_macos_mtl_timing_init(void) {
    _wnd.mtl.timing.timestamp = 0.0;
    _wnd.mtl.timing.frame_duration_sec = 1.0 / _wnd_macos_max_fps();
}

_WND_PRIVATE void _wnd_macos_mtl_timing_update(void) {
    // NOTE: if display link is not active, frame duration will be provided
    // by the regular platform-agnostic timing code
    if (_wnd_macos_mtl_display_link_active()) {
        CFTimeInterval cur_timestamp = _wnd.mtl.display_link.timestamp;
        // skip first frame (frame_duration had been initialized to display refresh rate)
        if (_wnd.mtl.timing.timestamp > 0.0) {
            const double dt = cur_timestamp - _wnd.mtl.timing.timestamp;
            _wnd.mtl.timing.frame_duration_sec = _wnd_timing_clamp(&_wnd.timing, dt);
        } else {
            WND_ASSERT(_wnd.mtl.timing.frame_duration_sec > 0.0);
        }
        _wnd.mtl.timing.timestamp = cur_timestamp;
    }
}

_WND_PRIVATE double _wnd_macos_mtl_timing_frame_duration(void) {
    if (_wnd_macos_mtl_display_link_active()) {
        WND_ASSERT(_wnd.mtl.timing.frame_duration_sec > 0.0);
        return _wnd.mtl.timing.frame_duration_sec;
    } else {
        return _wnd_timing_get(&_wnd.timing);
    }
}

_WND_PRIVATE void _wnd_macos_mtl_start_display_link(void) {
    if (nil != _wnd.mtl.display_link) {
        _wnd.mtl.display_link.paused = false;
        return;
    }
    // NOTE: CADisplayLink is only available since macOS 14.0
    WND_ASSERT(nil == _wnd.mtl.display_link);
    WND_ASSERT(nil == _wnd.mtl.obscured_timer);
    WND_ASSERT(nil != _wnd.macos.view);
    NSInteger max_fps = _wnd_macos_max_fps();
    _wnd.mtl.display_link = _WND_OBJC_RETAIN([_wnd.macos.view displayLinkWithTarget:_wnd.macos.view selector:@selector(displayLinkFired:)]);
    const float preferred_fps = max_fps;
    const CAFrameRateRange frame_rate_range = {preferred_fps, preferred_fps, preferred_fps};
    _wnd.mtl.display_link.preferredFrameRateRange = frame_rate_range;
    [_wnd.mtl.display_link addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSRunLoopCommonModes];
}

_WND_PRIVATE void _wnd_macos_mtl_stop_display_link(void) {
    if (nil != _wnd.mtl.display_link) {
        _wnd.mtl.display_link.paused = true;
    }
}

_WND_PRIVATE bool _wnd_macos_mtl_is_obscured(void) {
    return nil != _wnd.mtl.obscured_timer;
}

_WND_PRIVATE void _wnd_macos_mtl_start_obscured_timer(void) {
    WND_ASSERT(nil == _wnd.mtl.obscured_timer);
    _wnd.mtl.obscured_timer = [NSTimer
        timerWithTimeInterval:_WND_MACOS_MTL_OBSCURED_FRAME_DURATION_IN_SECONDS
                       target:_wnd.macos.view
                     selector:@selector(obscuredTimerFired:)
                     userInfo:nil
                      repeats:YES];
    [[NSRunLoop currentRunLoop] addTimer:_wnd.mtl.obscured_timer forMode:NSRunLoopCommonModes];
}

_WND_PRIVATE void _wnd_macos_mtl_stop_obscured_timer(void) {
    if (nil != _wnd.mtl.obscured_timer) {
        [_wnd.mtl.obscured_timer invalidate];
        _wnd.mtl.obscured_timer = nil;
    }
}

_WND_PRIVATE void _wnd_macos_mtl_transition_to_occluded(void) {
    if (_wnd_macos_mtl_display_link_active()) {
        _wnd_macos_mtl_stop_display_link();
        _wnd_macos_mtl_start_obscured_timer();
    }
}

_WND_PRIVATE void _wnd_macos_mtl_transition_to_visible(void) {
    if (!_wnd_macos_mtl_display_link_active()) {
        _wnd_macos_mtl_stop_obscured_timer();
        _wnd_macos_mtl_start_display_link();
    }
}

_WND_PRIVATE void _wnd_macos_mtl_init(void) {
    _wnd.mtl.layer = _WND_OBJC_RETAIN([CAMetalLayer layer]);
    _wnd.mtl.layer.magnificationFilter = kCAFilterNearest;
    _wnd.mtl.layer.opaque = YES;
    _wnd.macos.view = [[_wnd_macos_view alloc] init];
    [_wnd.macos.view updateTrackingAreas];
    _wnd.macos.view.wantsLayer = YES;
    _wnd.macos.view.layer = _wnd.mtl.layer;
    _wnd_macos_mtl_start_display_link();
    _wnd_macos_mtl_timing_init();
}

_WND_PRIVATE void _wnd_macos_mtl_discard_state(void) {
    _wnd_macos_mtl_stop_display_link();
    [_wnd.mtl.display_link invalidate];
    _WND_OBJC_RELEASE(_wnd.mtl.display_link);
    _wnd_macos_mtl_stop_obscured_timer();
    _WND_OBJC_RELEASE(_wnd.mtl.layer);
}

_WND_PRIVATE bool _wnd_macos_mtl_update_framebuffer_dimensions(NSRect view_bounds) {
    _wnd.framebuffer_width = _wnd_roundf_gzero(view_bounds.size.width * _wnd.dpi_scale);
    _wnd.framebuffer_height = _wnd_roundf_gzero(view_bounds.size.height * _wnd.dpi_scale);
    const CGSize cur_fb_size = _wnd.mtl.layer.drawableSize;
    int cur_fb_width = _wnd_roundf_gzero(cur_fb_size.width);
    int cur_fb_height = _wnd_roundf_gzero(cur_fb_size.height);
    bool dim_changed = (_wnd.framebuffer_width != cur_fb_width) || (_wnd.framebuffer_height != cur_fb_height);
    if (dim_changed) {
        const CGSize drawable_size = {(CGFloat)_wnd.framebuffer_width, (CGFloat)_wnd.framebuffer_height};
        _wnd.mtl.layer.drawableSize = drawable_size;
    }
    return dim_changed;
}

_WND_PRIVATE void _wnd_macos_init_keytable(void) {
    _wnd.keycodes[0x1D] = WND_KEYCODE_0;
    _wnd.keycodes[0x12] = WND_KEYCODE_1;
    _wnd.keycodes[0x13] = WND_KEYCODE_2;
    _wnd.keycodes[0x14] = WND_KEYCODE_3;
    _wnd.keycodes[0x15] = WND_KEYCODE_4;
    _wnd.keycodes[0x17] = WND_KEYCODE_5;
    _wnd.keycodes[0x16] = WND_KEYCODE_6;
    _wnd.keycodes[0x1A] = WND_KEYCODE_7;
    _wnd.keycodes[0x1C] = WND_KEYCODE_8;
    _wnd.keycodes[0x19] = WND_KEYCODE_9;
    _wnd.keycodes[0x00] = WND_KEYCODE_A;
    _wnd.keycodes[0x0B] = WND_KEYCODE_B;
    _wnd.keycodes[0x08] = WND_KEYCODE_C;
    _wnd.keycodes[0x02] = WND_KEYCODE_D;
    _wnd.keycodes[0x0E] = WND_KEYCODE_E;
    _wnd.keycodes[0x03] = WND_KEYCODE_F;
    _wnd.keycodes[0x05] = WND_KEYCODE_G;
    _wnd.keycodes[0x04] = WND_KEYCODE_H;
    _wnd.keycodes[0x22] = WND_KEYCODE_I;
    _wnd.keycodes[0x26] = WND_KEYCODE_J;
    _wnd.keycodes[0x28] = WND_KEYCODE_K;
    _wnd.keycodes[0x25] = WND_KEYCODE_L;
    _wnd.keycodes[0x2E] = WND_KEYCODE_M;
    _wnd.keycodes[0x2D] = WND_KEYCODE_N;
    _wnd.keycodes[0x1F] = WND_KEYCODE_O;
    _wnd.keycodes[0x23] = WND_KEYCODE_P;
    _wnd.keycodes[0x0C] = WND_KEYCODE_Q;
    _wnd.keycodes[0x0F] = WND_KEYCODE_R;
    _wnd.keycodes[0x01] = WND_KEYCODE_S;
    _wnd.keycodes[0x11] = WND_KEYCODE_T;
    _wnd.keycodes[0x20] = WND_KEYCODE_U;
    _wnd.keycodes[0x09] = WND_KEYCODE_V;
    _wnd.keycodes[0x0D] = WND_KEYCODE_W;
    _wnd.keycodes[0x07] = WND_KEYCODE_X;
    _wnd.keycodes[0x10] = WND_KEYCODE_Y;
    _wnd.keycodes[0x06] = WND_KEYCODE_Z;
    _wnd.keycodes[0x27] = WND_KEYCODE_APOSTROPHE;
    _wnd.keycodes[0x2A] = WND_KEYCODE_BACKSLASH;
    _wnd.keycodes[0x2B] = WND_KEYCODE_COMMA;
    _wnd.keycodes[0x18] = WND_KEYCODE_EQUAL;
    _wnd.keycodes[0x32] = WND_KEYCODE_GRAVE_ACCENT;
    _wnd.keycodes[0x21] = WND_KEYCODE_LEFT_BRACKET;
    _wnd.keycodes[0x1B] = WND_KEYCODE_MINUS;
    _wnd.keycodes[0x2F] = WND_KEYCODE_PERIOD;
    _wnd.keycodes[0x1E] = WND_KEYCODE_RIGHT_BRACKET;
    _wnd.keycodes[0x29] = WND_KEYCODE_SEMICOLON;
    _wnd.keycodes[0x2C] = WND_KEYCODE_SLASH;
    _wnd.keycodes[0x0A] = WND_KEYCODE_WORLD_1;
    _wnd.keycodes[0x33] = WND_KEYCODE_BACKSPACE;
    _wnd.keycodes[0x39] = WND_KEYCODE_CAPS_LOCK;
    _wnd.keycodes[0x75] = WND_KEYCODE_DELETE;
    _wnd.keycodes[0x7D] = WND_KEYCODE_DOWN;
    _wnd.keycodes[0x77] = WND_KEYCODE_END;
    _wnd.keycodes[0x24] = WND_KEYCODE_ENTER;
    _wnd.keycodes[0x35] = WND_KEYCODE_ESCAPE;
    _wnd.keycodes[0x7A] = WND_KEYCODE_F1;
    _wnd.keycodes[0x78] = WND_KEYCODE_F2;
    _wnd.keycodes[0x63] = WND_KEYCODE_F3;
    _wnd.keycodes[0x76] = WND_KEYCODE_F4;
    _wnd.keycodes[0x60] = WND_KEYCODE_F5;
    _wnd.keycodes[0x61] = WND_KEYCODE_F6;
    _wnd.keycodes[0x62] = WND_KEYCODE_F7;
    _wnd.keycodes[0x64] = WND_KEYCODE_F8;
    _wnd.keycodes[0x65] = WND_KEYCODE_F9;
    _wnd.keycodes[0x6D] = WND_KEYCODE_F10;
    _wnd.keycodes[0x67] = WND_KEYCODE_F11;
    _wnd.keycodes[0x6F] = WND_KEYCODE_F12;
    _wnd.keycodes[0x69] = WND_KEYCODE_F13;
    _wnd.keycodes[0x6B] = WND_KEYCODE_F14;
    _wnd.keycodes[0x71] = WND_KEYCODE_F15;
    _wnd.keycodes[0x6A] = WND_KEYCODE_F16;
    _wnd.keycodes[0x40] = WND_KEYCODE_F17;
    _wnd.keycodes[0x4F] = WND_KEYCODE_F18;
    _wnd.keycodes[0x50] = WND_KEYCODE_F19;
    _wnd.keycodes[0x5A] = WND_KEYCODE_F20;
    _wnd.keycodes[0x73] = WND_KEYCODE_HOME;
    _wnd.keycodes[0x72] = WND_KEYCODE_INSERT;
    _wnd.keycodes[0x7B] = WND_KEYCODE_LEFT;
    _wnd.keycodes[0x3A] = WND_KEYCODE_LEFT_ALT;
    _wnd.keycodes[0x3B] = WND_KEYCODE_LEFT_CONTROL;
    _wnd.keycodes[0x38] = WND_KEYCODE_LEFT_SHIFT;
    _wnd.keycodes[0x37] = WND_KEYCODE_LEFT_SUPER;
    _wnd.keycodes[0x6E] = WND_KEYCODE_MENU;
    _wnd.keycodes[0x47] = WND_KEYCODE_NUM_LOCK;
    _wnd.keycodes[0x79] = WND_KEYCODE_PAGE_DOWN;
    _wnd.keycodes[0x74] = WND_KEYCODE_PAGE_UP;
    _wnd.keycodes[0x7C] = WND_KEYCODE_RIGHT;
    _wnd.keycodes[0x3D] = WND_KEYCODE_RIGHT_ALT;
    _wnd.keycodes[0x3E] = WND_KEYCODE_RIGHT_CONTROL;
    _wnd.keycodes[0x3C] = WND_KEYCODE_RIGHT_SHIFT;
    _wnd.keycodes[0x36] = WND_KEYCODE_RIGHT_SUPER;
    _wnd.keycodes[0x31] = WND_KEYCODE_SPACE;
    _wnd.keycodes[0x30] = WND_KEYCODE_TAB;
    _wnd.keycodes[0x7E] = WND_KEYCODE_UP;
    _wnd.keycodes[0x52] = WND_KEYCODE_KP_0;
    _wnd.keycodes[0x53] = WND_KEYCODE_KP_1;
    _wnd.keycodes[0x54] = WND_KEYCODE_KP_2;
    _wnd.keycodes[0x55] = WND_KEYCODE_KP_3;
    _wnd.keycodes[0x56] = WND_KEYCODE_KP_4;
    _wnd.keycodes[0x57] = WND_KEYCODE_KP_5;
    _wnd.keycodes[0x58] = WND_KEYCODE_KP_6;
    _wnd.keycodes[0x59] = WND_KEYCODE_KP_7;
    _wnd.keycodes[0x5B] = WND_KEYCODE_KP_8;
    _wnd.keycodes[0x5C] = WND_KEYCODE_KP_9;
    _wnd.keycodes[0x45] = WND_KEYCODE_KP_ADD;
    _wnd.keycodes[0x41] = WND_KEYCODE_KP_DECIMAL;
    _wnd.keycodes[0x4B] = WND_KEYCODE_KP_DIVIDE;
    _wnd.keycodes[0x4C] = WND_KEYCODE_KP_ENTER;
    _wnd.keycodes[0x51] = WND_KEYCODE_KP_EQUAL;
    _wnd.keycodes[0x43] = WND_KEYCODE_KP_MULTIPLY;
    _wnd.keycodes[0x4E] = WND_KEYCODE_KP_SUBTRACT;
}

_WND_PRIVATE void _wnd_macos_discard_state(void) {
    // NOTE: it's safe to call [release] on a nil object
    if (_wnd.macos.keyup_monitor != nil) {
        [NSEvent removeMonitor:_wnd.macos.keyup_monitor];
        // NOTE: removeMonitor also releases the object
        _wnd.macos.keyup_monitor = nil;
    }
    _WND_OBJC_RELEASE(_wnd.macos.tracking_area);
    _WND_OBJC_RELEASE(_wnd.macos.app_dlg);
    _WND_OBJC_RELEASE(_wnd.macos.win_dlg);
    _wnd_macos_mtl_discard_state();
    _WND_OBJC_RELEASE(_wnd.macos.view);
    _WND_OBJC_RELEASE(_wnd.macos.window);
}

_WND_PRIVATE void _wnd_macos_run(const wnd_desc *desc) {
    _wnd_init_state(desc);
    _wnd_macos_init_keytable();
    [NSApplication sharedApplication];

    _wnd.macos.app_dlg = [[_wnd_macos_app_delegate alloc] init];
    NSApp.delegate = _wnd.macos.app_dlg;

    // workaround for "no key-up sent while Cmd is pressed" taken from GLFW:
    NSEvent * (^keyup_monitor)(NSEvent *) = ^NSEvent *(NSEvent *event) {
      if ([event modifierFlags] & NSEventModifierFlagCommand) {
          [[NSApp keyWindow] sendEvent:event];
      }
      return event;
    };
    _wnd.macos.keyup_monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyUp handler:keyup_monitor];

    [NSApp run];
    // NOTE: [NSApp run] never returns, instead cleanup code
    // must be put into applicationWillTerminate
}

_WND_PRIVATE uint32_t _wnd_macos_mods(NSEvent *ev) {
    const NSEventModifierFlags f = (ev == nil) ? NSEvent.modifierFlags : ev.modifierFlags;
    const NSUInteger b = NSEvent.pressedMouseButtons;
    uint32_t m = 0;
    if (f & NSEventModifierFlagShift) {
        m |= WND_MODIFIER_SHIFT;
    }
    if (f & NSEventModifierFlagControl) {
        m |= WND_MODIFIER_CTRL;
    }
    if (f & NSEventModifierFlagOption) {
        m |= WND_MODIFIER_ALT;
    }
    if (f & NSEventModifierFlagCommand) {
        m |= WND_MODIFIER_SUPER;
    }
    if (0 != (b & (1 << 0))) {
        m |= WND_MODIFIER_LMB;
    }
    if (0 != (b & (1 << 1))) {
        m |= WND_MODIFIER_RMB;
    }
    if (0 != (b & (1 << 2))) {
        m |= WND_MODIFIER_MMB;
    }
    return m;
}

_WND_PRIVATE void _wnd_macos_mouse_event(wnd_event_type type, wnd_mousebutton btn, uint32_t mod) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd.event.time_ns = (int64_t)(NSApp.currentEvent.timestamp * 1000000000.0);
        _wnd.event.mouse_button = btn;
        _wnd.event.modifiers = mod;
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE void _wnd_macos_key_event(wnd_event_type type, wnd_keycode key, bool repeat, uint32_t mod) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd.event.key_code = key;
        _wnd.event.key_repeat = repeat;
        _wnd.event.modifiers = mod;
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE void _wnd_macos_app_event(wnd_event_type type) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd_call_event(&_wnd.event);
    }
}

// called in applicationDidFinishedLaunching when no window size was provided
_WND_PRIVATE void _wnd_macos_init_default_dimensions(void) {
    if (_wnd.desc.high_dpi) {
        _wnd.dpi_scale = NSScreen.mainScreen.backingScaleFactor;
    } else {
        _wnd.dpi_scale = 1.0f;
    }
    NSRect screen_rect = NSScreen.mainScreen.frame;
    // use 4/5 of screen size as default size
    const float default_widthf = (screen_rect.size.width * 4.0f) / 5.0f;
    const float default_heightf = (screen_rect.size.height * 4.0f) / 5.0f;
    if (_wnd.window_width == 0) {
        _wnd.window_width = _wnd_roundf_gzero(default_widthf);
    }
    if (_wnd.window_height == 0) {
        _wnd.window_height = _wnd_roundf_gzero(default_heightf);
    }
    _wnd.framebuffer_width = _wnd_roundf_gzero(default_widthf * _wnd.dpi_scale);
    _wnd.framebuffer_height = _wnd_roundf_gzero(default_heightf * _wnd.dpi_scale);
}

/* NOTE: unlike the iOS version of this function, the macOS version
    can dynamically update the DPI scaling factor when a window is moved
    between HighDPI / LowDPI screens.
*/
_WND_PRIVATE void _wnd_macos_update_dimensions(void) {
    if (_wnd.desc.high_dpi) {
        _wnd.dpi_scale = [_wnd.macos.window screen].backingScaleFactor;
    } else {
        _wnd.dpi_scale = 1.0f;
    }
    // NOTE: needed because we set layerContentsPlacement to a non-scaling value in windowWillStartLiveResize.
    _wnd.macos.view.layer.contentsScale = _wnd.dpi_scale;
    const NSRect bounds = [_wnd.macos.view bounds];
    _wnd.window_width = _wnd_roundf_gzero(bounds.size.width);
    _wnd.window_height = _wnd_roundf_gzero(bounds.size.height);
    bool dim_changed = _wnd_macos_mtl_update_framebuffer_dimensions(bounds);
    if (dim_changed && !_wnd.first_frame) {
        _wnd_macos_app_event(WND_EVENTTYPE_RESIZED);
    }
}

_WND_PRIVATE void _wnd_macos_toggle_fullscreen(void) {
    /* NOTE: the _wnd.fullscreen flag is also notified by the
       windowDidEnterFullscreen / windowDidExitFullscreen
       event handlers
    */
    _wnd.fullscreen = !_wnd.fullscreen;
    [_wnd.macos.window toggleFullScreen:nil];
}

_WND_PRIVATE void _wnd_macos_set_clipboard_string(const char *str) {
    @autoreleasepool {
        NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
        [pasteboard declareTypes:@[ NSPasteboardTypeString ] owner:nil];
        [pasteboard setString:@(str) forType:NSPasteboardTypeString];
    }
}

_WND_PRIVATE const char *_wnd_macos_get_clipboard_string(void) {
    WND_ASSERT(_wnd.clipboard.buffer);
    @autoreleasepool {
        _wnd.clipboard.buffer[0] = 0;
        NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
        if (![[pasteboard types] containsObject:NSPasteboardTypeString]) {
            return _wnd.clipboard.buffer;
        }
        NSString *str = [pasteboard stringForType:NSPasteboardTypeString];
        if (!str) {
            return _wnd.clipboard.buffer;
        }
        _wnd_strcpy([str UTF8String], _wnd.clipboard.buffer, (size_t)_wnd.clipboard.buf_size);
    }
    return _wnd.clipboard.buffer;
}

_WND_PRIVATE void _wnd_macos_update_window_title(void) {
    [_wnd.macos.window setTitle:[NSString stringWithUTF8String:_wnd.window_title]];
}

_WND_PRIVATE void _wnd_macos_mouse_update_from_nspoint(NSPoint mouse_pos, bool clear_dxdy) {
    if (!_wnd.mouse.locked) {
        float new_x = mouse_pos.x * _wnd.dpi_scale;
        float new_y = _wnd.framebuffer_height - (mouse_pos.y * _wnd.dpi_scale) - 1;
        if (clear_dxdy) {
            _wnd.mouse.dx = 0.0f;
            _wnd.mouse.dy = 0.0f;
        } else if (_wnd.mouse.pos_valid) {
            // don't update dx/dy in the very first update
            _wnd.mouse.dx = new_x - _wnd.mouse.x;
            _wnd.mouse.dy = new_y - _wnd.mouse.y;
        }
        _wnd.mouse.x = new_x;
        _wnd.mouse.y = new_y;
        _wnd.mouse.pos_valid = true;
    }
}

_WND_PRIVATE void _wnd_macos_mouse_update_from_nsevent(NSEvent *event, bool clear_dxdy) {
    _wnd_macos_mouse_update_from_nspoint(event.locationInWindow, clear_dxdy);
}

_WND_PRIVATE void _wnd_macos_lock_mouse(bool lock) {
    if (lock == _wnd.mouse.locked) {
        return;
    }
    _wnd.mouse.dx = 0.0f;
    _wnd.mouse.dy = 0.0f;
    _wnd.mouse.locked = lock;
    /*
        NOTE that this code doesn't warp the mouse cursor to the window
        center as everybody else does it. This lead to a spike in the
        *second* mouse-moved event after the warp happened. The
        mouse centering doesn't seem to be required (mouse-moved events
        are reported correctly even when the cursor is at an edge of the screen).

        NOTE also that the hide/show of the mouse cursor should properly
        stack with calls to wnd_show_mouse()
    */
    if (_wnd.mouse.locked) {
        CGAssociateMouseAndMouseCursorPosition(NO);
        [NSCursor hide];
    } else {
        [NSCursor unhide];
        CGAssociateMouseAndMouseCursorPosition(YES);
    }
}

// ([NSCursor hide] stacks: only when it changes)
_WND_PRIVATE void _wnd_macos_update_cursor(bool shown) {
    if (shown != _wnd.mouse.shown) {
        if (shown) {
            [NSCursor unhide];
        } else {
            [NSCursor hide];
        }
    }
    [[NSCursor arrowCursor] set];
}

_WND_PRIVATE void _wnd_macos_frame(void) {
    _wnd_timing_update(&_wnd.timing, 0.0);
    _wnd_macos_mtl_timing_update();
    @autoreleasepool {
        _wnd_frame();
    }
    if (_wnd.quit_requested || _wnd.quit_ordered) {
        [_wnd.macos.window performClose:nil];
    }
}

@implementation _wnd_macos_app_delegate

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    _WND_UNUSED(aNotification);
    // (the activation policy before the window is made)
    NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
    if ((_wnd.window_width == 0) || (_wnd.window_height == 0)) {
        _wnd_macos_init_default_dimensions();
    }
    const NSUInteger style =
        NSWindowStyleMaskTitled |
        NSWindowStyleMaskClosable |
        NSWindowStyleMaskMiniaturizable |
        NSWindowStyleMaskResizable;
    NSRect window_rect = NSMakeRect(0, 0, _wnd.window_width, _wnd.window_height);
    _wnd.macos.window = [[_wnd_macos_window alloc]
        initWithContentRect:window_rect
                  styleMask:style
                    backing:NSBackingStoreBuffered
                      defer:NO];
    _wnd.macos.window.releasedWhenClosed = NO; // this is necessary for proper cleanup in applicationWillTerminate
    _wnd.macos.window.title = [NSString stringWithUTF8String:_wnd.window_title];
    _wnd.macos.window.acceptsMouseMovedEvents = YES;
    _wnd.macos.window.restorable = YES;
    _wnd.macos.win_dlg = [[_wnd_macos_window_delegate alloc] init];
    _wnd.macos.window.delegate = _wnd.macos.win_dlg;
    _wnd_macos_mtl_init();
    _wnd.macos.window.contentView = _wnd.macos.view;
    [_wnd.macos.window makeFirstResponder:_wnd.macos.view];
    [_wnd.macos.window center];
    _wnd.valid = true;
    if (_wnd.fullscreen) {
        [_wnd.macos.window toggleFullScreen:self];
    }
    [NSApp activateIgnoringOtherApps:YES];
    [_wnd.macos.window makeKeyAndOrderFront:nil];
    _wnd_macos_update_dimensions();

    // workaround for window not being focused during a long init callback
    // also see: https://gitlab.gnome.org/GNOME/gtk/-/issues/2342
    NSEvent *focusevent = [NSEvent otherEventWithType:NSEventTypeAppKitDefined
                                             location:NSZeroPoint
                                        modifierFlags:0x40
                                            timestamp:0
                                         windowNumber:0
                                              context:nil
                                              subtype:NSEventSubtypeApplicationActivated
                                                data1:0
                                                data2:0];
    [NSApp postEvent:focusevent atStart:YES];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    _WND_UNUSED(sender);
    return YES;
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    _WND_UNUSED(notification);
    _wnd_call_cleanup();
    _wnd_macos_discard_state();
    _wnd_discard_state();
}

@end

@implementation _wnd_macos_window_delegate

- (BOOL)windowShouldClose:(id)sender {
    _WND_UNUSED(sender);
    // only give user-code a chance to intervene when wnd_quit() wasn't already called
    if (!_wnd.quit_ordered) {
        // if window should be closed and event handling is enabled, give user code
        //  a chance to intervene via wnd_cancel_quit()
        _wnd.quit_requested = true;
        _wnd_macos_app_event(WND_EVENTTYPE_QUIT_REQUESTED);
        /* user code hasn't intervened, quit the app */
        if (_wnd.quit_requested) {
            _wnd.quit_ordered = true;
        }
    }
    if (_wnd.quit_ordered) {
        return YES;
    } else {
        return NO;
    }
}

- (void)windowWillStartLiveResize:(NSNotification *)notification {
    // the layer anchored to the corner opposite the one being dragged: the
    // picture doesn't stretch back and forth while the window resizes
    bool resizing_from_left = _wnd.mouse.x < _wnd.window_width / 2;
    bool resizing_from_top = _wnd.mouse.y < _wnd.window_height / 2;
    NSViewLayerContentsPlacement placement;
    if (resizing_from_left) {
        placement = resizing_from_top ? NSViewLayerContentsPlacementBottomRight : NSViewLayerContentsPlacementTopRight;
    } else {
        placement = resizing_from_top ? NSViewLayerContentsPlacementBottomLeft : NSViewLayerContentsPlacementTopLeft;
    }
    _wnd.macos.view.layerContentsPlacement = placement;
}

- (void)windowDidResize:(NSNotification *)notification {
    _WND_UNUSED(notification);
    _wnd_macos_update_dimensions();
}

- (void)windowDidChangeScreen:(NSNotification *)notification {
    _WND_UNUSED(notification);
    _wnd_macos_update_dimensions();
}

- (void)windowDidMiniaturize:(NSNotification *)notification {
    _WND_UNUSED(notification);
    _wnd_macos_mtl_transition_to_occluded();
    _wnd_macos_app_event(WND_EVENTTYPE_ICONIFIED);
}

- (void)windowDidDeminiaturize:(NSNotification *)notification {
    _WND_UNUSED(notification);
    _wnd_macos_mtl_transition_to_visible();
    _wnd_macos_app_event(WND_EVENTTYPE_RESTORED);
}

- (void)windowDidChangeOcclusionState:(NSNotification *)notification {
    if (_wnd.macos.window.occlusionState & NSWindowOcclusionStateVisible) {
        _wnd_macos_mtl_transition_to_visible();
    } else {
        _wnd_macos_mtl_transition_to_occluded();
    }
}

- (void)windowDidBecomeKey:(NSNotification *)notification {
    _WND_UNUSED(notification);
    _wnd_macos_app_event(WND_EVENTTYPE_FOCUSED);
}

- (void)windowDidResignKey:(NSNotification *)notification {
    _WND_UNUSED(notification);
    _wnd_macos_app_event(WND_EVENTTYPE_UNFOCUSED);
}

- (void)windowDidEnterFullScreen:(NSNotification *)notification {
    _WND_UNUSED(notification);
    _wnd.fullscreen = true;
}

- (void)windowDidExitFullScreen:(NSNotification *)notification {
    _WND_UNUSED(notification);
    _wnd.fullscreen = false;
}

@end

@implementation _wnd_macos_window
@end

@implementation _wnd_macos_view

- (void)displayLinkFired:(id)sender {
    _WND_UNUSED(sender);
    if (!_wnd_macos_mtl_is_obscured()) {
        _wnd_macos_frame();
    }
}

- (void)obscuredTimerFired:(NSTimer *)timer {
    _WND_UNUSED(timer);
    if (_wnd_macos_mtl_is_obscured()) {
        _wnd_macos_frame();
    }
}

- (BOOL)isOpaque {
    return YES;
}

- (BOOL)canBecomeKeyView {
    return YES;
}

- (BOOL)acceptsFirstResponder {
    return YES;
}

- (void)updateTrackingAreas {
    if (_wnd.macos.tracking_area != nil) {
        [self removeTrackingArea:_wnd.macos.tracking_area];
        _WND_OBJC_RELEASE(_wnd.macos.tracking_area);
    }
    const NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited |
                                          NSTrackingActiveInKeyWindow |
                                          NSTrackingEnabledDuringMouseDrag |
                                          NSTrackingCursorUpdate |
                                          NSTrackingInVisibleRect |
                                          NSTrackingAssumeInside;
    _wnd.macos.tracking_area = [[NSTrackingArea alloc] initWithRect:[self bounds] options:options owner:self userInfo:nil];
    [self addTrackingArea:_wnd.macos.tracking_area];
    [super updateTrackingAreas];
}

- (void)mouseEntered:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, true);
    /* don't send mouse enter/leave while dragging (so that it behaves the same as
       on Windows while SetCapture is active
    */
    if (0 == _wnd.macos.mouse_buttons) {
        _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_ENTER, WND_MOUSEBUTTON_INVALID, _wnd_macos_mods(event));
    }
}

- (void)mouseExited:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, true);
    if (0 == _wnd.macos.mouse_buttons) {
        _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_LEAVE, WND_MOUSEBUTTON_INVALID, _wnd_macos_mods(event));
    }
}

- (void)mouseDown:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, false);
    _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_DOWN, WND_MOUSEBUTTON_LEFT, _wnd_macos_mods(event));
    _wnd.macos.mouse_buttons |= (1 << WND_MOUSEBUTTON_LEFT);
}

- (void)mouseUp:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, false);
    _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_UP, WND_MOUSEBUTTON_LEFT, _wnd_macos_mods(event));
    _wnd.macos.mouse_buttons &= ~(1 << WND_MOUSEBUTTON_LEFT);
}

- (void)rightMouseDown:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, false);
    _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_DOWN, WND_MOUSEBUTTON_RIGHT, _wnd_macos_mods(event));
    _wnd.macos.mouse_buttons |= (1 << WND_MOUSEBUTTON_RIGHT);
}

- (void)rightMouseUp:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, false);
    _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_UP, WND_MOUSEBUTTON_RIGHT, _wnd_macos_mods(event));
    _wnd.macos.mouse_buttons &= ~(1 << WND_MOUSEBUTTON_RIGHT);
}

- (void)otherMouseDown:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, false);
    if (2 == event.buttonNumber) {
        _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_DOWN, WND_MOUSEBUTTON_MIDDLE, _wnd_macos_mods(event));
        _wnd.macos.mouse_buttons |= (1 << WND_MOUSEBUTTON_MIDDLE);
    }
}

- (void)otherMouseUp:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, false);
    if (2 == event.buttonNumber) {
        _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_UP, WND_MOUSEBUTTON_MIDDLE, _wnd_macos_mods(event));
        _wnd.macos.mouse_buttons &= ~(1 << WND_MOUSEBUTTON_MIDDLE);
    }
}

- (void)otherMouseDragged:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, false);
    if (2 == event.buttonNumber) {
        if (_wnd.mouse.locked) {
            _wnd.mouse.dx = [event deltaX];
            _wnd.mouse.dy = [event deltaY];
        }
        _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_MOVE, WND_MOUSEBUTTON_INVALID, _wnd_macos_mods(event));
    }
}

- (void)mouseMoved:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, false);
    if (_wnd.mouse.locked) {
        _wnd.mouse.dx = [event deltaX];
        _wnd.mouse.dy = [event deltaY];
    }
    _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_MOVE, WND_MOUSEBUTTON_INVALID, _wnd_macos_mods(event));
}

- (void)mouseDragged:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, false);
    if (_wnd.mouse.locked) {
        _wnd.mouse.dx = [event deltaX];
        _wnd.mouse.dy = [event deltaY];
    }
    _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_MOVE, WND_MOUSEBUTTON_INVALID, _wnd_macos_mods(event));
}

- (void)rightMouseDragged:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, false);
    if (_wnd.mouse.locked) {
        _wnd.mouse.dx = [event deltaX];
        _wnd.mouse.dy = [event deltaY];
    }
    _wnd_macos_mouse_event(WND_EVENTTYPE_MOUSE_MOVE, WND_MOUSEBUTTON_INVALID, _wnd_macos_mods(event));
}

- (void)scrollWheel:(NSEvent *)event {
    _wnd_macos_mouse_update_from_nsevent(event, true);
    if (_wnd_events_enabled()) {
        float dx = (float)event.scrollingDeltaX;
        float dy = (float)event.scrollingDeltaY;
        if (event.hasPreciseScrollingDeltas) {
            dx *= 0.1;
            dy *= 0.1;
        }
        if ((_wnd_absf(dx) > 0.0f) || (_wnd_absf(dy) > 0.0f)) {
            _wnd_init_event(WND_EVENTTYPE_MOUSE_SCROLL);
            _wnd.event.modifiers = _wnd_macos_mods(event);
            _wnd.event.scroll_x = dx;
            _wnd.event.scroll_y = dy;
            _wnd_call_event(&_wnd.event);
        }
    }
}

- (void)keyDown:(NSEvent *)event {
    if (_wnd_events_enabled()) {
        const uint32_t mods = _wnd_macos_mods(event);
        const wnd_keycode key_code = _wnd_translate_key(event.keyCode);
        _wnd_macos_key_event(WND_EVENTTYPE_KEY_DOWN, key_code, event.isARepeat, mods);
        const NSString *chars = event.characters;
        const NSUInteger len = chars.length;
        if (len > 0) {
            _wnd_init_event(WND_EVENTTYPE_CHAR);
            _wnd.event.modifiers = mods;
            for (NSUInteger i = 0; i < len; i++) {
                const unichar codepoint = [chars characterAtIndex:i];
                if ((codepoint & 0xFF00) == 0xF700) {
                    continue;
                }
                _wnd.event.char_code = codepoint;
                _wnd.event.key_repeat = event.isARepeat;
                _wnd_call_event(&_wnd.event);
            }
        }
        /* if this is a Cmd+V (paste), also send a CLIPBOARD_PASTE event */
        if (_wnd.clipboard.enabled && (mods == WND_MODIFIER_SUPER) && (key_code == WND_KEYCODE_V)) {
            _wnd_init_event(WND_EVENTTYPE_CLIPBOARD_PASTED);
            _wnd_call_event(&_wnd.event);
        }
    }
}

- (BOOL)performKeyEquivalent:(NSEvent *)event {
    // fixes Ctrl-Tab keydown not triggering a keyDown event
    //
    // NOTE: it seems that Ctrl-F1 cannot be intercepted the same way, but since
    // this enabled critical accessibility features that's probably a good thing.
    switch (_wnd_translate_key(event.keyCode)) {
    case WND_KEYCODE_TAB:
        [_wnd.macos.view keyDown:event];
        return YES;
    default:
        return NO;
    }
}

- (void)keyUp:(NSEvent *)event {
    _wnd_macos_key_event(WND_EVENTTYPE_KEY_UP,
                         _wnd_translate_key(event.keyCode),
                         event.isARepeat,
                         _wnd_macos_mods(event));
}

- (void)flagsChanged:(NSEvent *)event {
    const uint32_t old_f = _wnd.macos.flags_changed_store;
    const uint32_t new_f = (uint32_t)event.modifierFlags;
    _wnd.macos.flags_changed_store = new_f;
    wnd_keycode key_code = WND_KEYCODE_INVALID;
    bool down = false;
    if ((new_f ^ old_f) & NSEventModifierFlagShift) {
        key_code = WND_KEYCODE_LEFT_SHIFT;
        down = 0 != (new_f & NSEventModifierFlagShift);
    }
    if ((new_f ^ old_f) & NSEventModifierFlagControl) {
        key_code = WND_KEYCODE_LEFT_CONTROL;
        down = 0 != (new_f & NSEventModifierFlagControl);
    }
    if ((new_f ^ old_f) & NSEventModifierFlagOption) {
        key_code = WND_KEYCODE_LEFT_ALT;
        down = 0 != (new_f & NSEventModifierFlagOption);
    }
    if ((new_f ^ old_f) & NSEventModifierFlagCommand) {
        key_code = WND_KEYCODE_LEFT_SUPER;
        down = 0 != (new_f & NSEventModifierFlagCommand);
    }
    if (key_code != WND_KEYCODE_INVALID) {
        _wnd_macos_key_event(down ? WND_EVENTTYPE_KEY_DOWN : WND_EVENTTYPE_KEY_UP,
                             key_code,
                             false,
                             _wnd_macos_mods(event));
    }
}

- (void)cursorUpdate:(NSEvent *)event {
    _wnd_macos_update_cursor(_wnd.mouse.shown);
}

@end

#endif // macOS

// ██  ██████  ███████
// ██ ██    ██ ██
// ██ ██    ██ ███████
// ██ ██    ██      ██
// ██  ██████  ███████
//
// >>ios
#if defined(_WND_IOS)

_WND_PRIVATE NSInteger _wnd_ios_max_fps(void) {
    return _wnd.ios.window.windowScene.screen.maximumFramesPerSecond;
}

_WND_PRIVATE void _wnd_ios_mtl_timing_init(void) {
    _wnd.mtl.timing.timestamp = 0.0;
    _wnd.mtl.timing.frame_duration_sec = 1.0 / _wnd_ios_max_fps();
}

_WND_PRIVATE void _wnd_ios_mtl_timing_update(void) {
    const CFTimeInterval cur_timestamp = _wnd.mtl.display_link.timestamp;
    // skip first frame (frame_duration had been initialized to display refresh rate)
    if (_wnd.mtl.timing.timestamp > 0.0) {
        const double dt = cur_timestamp - _wnd.mtl.timing.timestamp;
        _wnd.mtl.timing.frame_duration_sec = _wnd_timing_clamp(&_wnd.timing, dt);
    } else {
        WND_ASSERT(_wnd.mtl.timing.frame_duration_sec > 0.0);
    }
    _wnd.mtl.timing.timestamp = cur_timestamp;
}

_WND_PRIVATE double _wnd_ios_mtl_timing_frame_duration(void) {
    WND_ASSERT(_wnd.mtl.timing.frame_duration_sec > 0.0);
    return _wnd.mtl.timing.frame_duration_sec;
}

_WND_PRIVATE void _wnd_ios_mtl_start_display_link(void) {
    WND_ASSERT(nil == _wnd.mtl.display_link);
    WND_ASSERT(nil != _wnd.ios.view);
    _wnd.mtl.display_link = _WND_OBJC_RETAIN([CADisplayLink displayLinkWithTarget:_wnd.ios.view selector:@selector(displayLinkFired:)]);
    const float preferred_fps = _wnd_ios_max_fps();
    const CAFrameRateRange frame_rate_range = {preferred_fps, preferred_fps, preferred_fps};
    _wnd.mtl.display_link.preferredFrameRateRange = frame_rate_range;
    [_wnd.mtl.display_link addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSRunLoopCommonModes];
}

_WND_PRIVATE void _wnd_ios_mtl_stop_display_link(void) {
    if (nil != _wnd.mtl.display_link) {
        [_wnd.mtl.display_link invalidate];
        // Drop the owned reference after the run-loop releases its reference.
        _WND_OBJC_RELEASE(_wnd.mtl.display_link);
    }
}

_WND_PRIVATE void _wnd_ios_mtl_init(UIWindowScene *windowScene) {
    _wnd.ios.view = [[_wnd_ios_view alloc] initWithFrame:windowScene.screen.bounds];
    _wnd.ios.view.userInteractionEnabled = YES;
    _wnd.ios.view.multipleTouchEnabled = YES;

    _wnd.mtl.layer = _WND_OBJC_RETAIN([CAMetalLayer layer]);
    _wnd.mtl.layer.opaque = YES;
    _wnd.mtl.layer.frame = _wnd.ios.view.layer.frame;
    [_wnd.ios.view.layer addSublayer:_wnd.mtl.layer];

    _wnd.ios.view_ctrl = [[UIViewController alloc] init];
    _wnd.ios.view_ctrl.modalPresentationStyle = UIModalPresentationFullScreen;
    _wnd.ios.view_ctrl.view = _wnd.ios.view;
    _wnd.ios.window.rootViewController = _wnd.ios.view_ctrl;

    _wnd_ios_mtl_start_display_link();
    _wnd_ios_mtl_timing_init();
}

_WND_PRIVATE void _wnd_ios_mtl_discard_state(void) {
    _wnd_ios_mtl_stop_display_link();
    _WND_OBJC_RELEASE(_wnd.mtl.layer);
    _WND_OBJC_RELEASE(_wnd.ios.view_ctrl);
}

_WND_PRIVATE bool _wnd_ios_mtl_update_framebuffer_dimensions(CGRect screen_rect) {
    // the screen's size: the layer's drawable size follows it
    _wnd.framebuffer_width = _wnd_roundf_gzero(screen_rect.size.width * _wnd.dpi_scale);
    _wnd.framebuffer_height = _wnd_roundf_gzero(screen_rect.size.height * _wnd.dpi_scale);
    const CGSize cur_size = _wnd.mtl.layer.drawableSize;
    const int cur_width = _wnd_roundf_gzero(cur_size.width);
    const int cur_height = _wnd_roundf_gzero(cur_size.height);
    const bool dim_changed = (_wnd.framebuffer_width != cur_width) || (_wnd.framebuffer_height != cur_height);
    if (dim_changed) {
        const CGSize drawable_size = {(CGFloat)_wnd.framebuffer_width, (CGFloat)_wnd.framebuffer_height};
        _wnd.mtl.layer.drawableSize = drawable_size;
        _wnd.mtl.layer.frame = screen_rect;
    }
    return dim_changed;
}

_WND_PRIVATE void _wnd_ios_discard_state(void) {
    // NOTE: it's safe to call [release] on a nil object
    _WND_OBJC_RELEASE(_wnd.ios.textfield_dlg);
    _WND_OBJC_RELEASE(_wnd.ios.textfield);
    _wnd_ios_mtl_discard_state();
    _WND_OBJC_RELEASE(_wnd.ios.view);
    _WND_OBJC_RELEASE(_wnd.ios.window);
}

_WND_PRIVATE void _wnd_ios_run(const wnd_desc *desc) {
    _wnd_init_state(desc);
    static int argc = 1;
    static char *argv[] = {(char *)"engine"};
    UIApplicationMain(argc, argv, nil, NSStringFromClass([_wnd_scene_delegate class]));
}

_WND_PRIVATE void _wnd_ios_app_event(wnd_event_type type) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE void _wnd_ios_touch_event(wnd_event_type type, NSSet<UITouch *> *touches, UIEvent *event) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd.event.time_ns = (int64_t)(event.timestamp * 1000000000.0);
        NSEnumerator *enumerator = event.allTouches.objectEnumerator;
        UITouch *ios_touch;
        while ((ios_touch = [enumerator nextObject])) {
            if ((_wnd.event.num_touches + 1) < WND_MAX_TOUCHPOINTS) {
                CGPoint ios_pos = [ios_touch locationInView:_wnd.ios.view];
                wnd_touchpoint *cur_point = &_wnd.event.touches[_wnd.event.num_touches++];
                cur_point->identifier = (uintptr_t)ios_touch;
                cur_point->pos_x = ios_pos.x * _wnd.dpi_scale;
                cur_point->pos_y = ios_pos.y * _wnd.dpi_scale;
                cur_point->changed = [touches containsObject:ios_touch];
            }
        }
        if (_wnd.event.num_touches > 0) {
            _wnd_call_event(&_wnd.event);
        }
    }
}

_WND_PRIVATE void _wnd_ios_update_dimensions(void) {
    CGRect screen_rect = _wnd.ios.window.windowScene.screen.bounds;
    _wnd.window_width = _wnd_roundf_gzero(screen_rect.size.width);
    _wnd.window_height = _wnd_roundf_gzero(screen_rect.size.height);
    bool dim_changed = _wnd_ios_mtl_update_framebuffer_dimensions(screen_rect);
    if (dim_changed && !_wnd.first_frame) {
        _wnd_ios_app_event(WND_EVENTTYPE_RESIZED);
    }
}

_WND_PRIVATE void _wnd_ios_frame(void) {
    _wnd_timing_update(&_wnd.timing, 0.0);
    _wnd_ios_mtl_timing_update();
    @autoreleasepool {
        _wnd_ios_update_dimensions();
        _wnd_frame();
    }
}

_WND_PRIVATE void _wnd_ios_show_keyboard(bool shown) {
    /* if not happened yet, create an invisible text field */
    if (nil == _wnd.ios.textfield) {
        _wnd.ios.textfield_dlg = [[_wnd_textfield_dlg alloc] init];
        _wnd.ios.textfield = [[UITextField alloc] initWithFrame:CGRectMake(10, 10, 100, 50)];
        _wnd.ios.textfield.keyboardType = UIKeyboardTypeDefault;
        _wnd.ios.textfield.returnKeyType = UIReturnKeyDefault;
        _wnd.ios.textfield.autocapitalizationType = UITextAutocapitalizationTypeNone;
        _wnd.ios.textfield.autocorrectionType = UITextAutocorrectionTypeNo;
        _wnd.ios.textfield.spellCheckingType = UITextSpellCheckingTypeNo;
        _wnd.ios.textfield.hidden = YES;
        _wnd.ios.textfield.text = @"x";
        _wnd.ios.textfield.delegate = _wnd.ios.textfield_dlg;
        [_wnd.ios.view_ctrl.view addSubview:_wnd.ios.textfield];

        [[NSNotificationCenter defaultCenter] addObserver:_wnd.ios.textfield_dlg
                                                 selector:@selector(keyboardWasShown:)
                                                     name:UIKeyboardDidShowNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:_wnd.ios.textfield_dlg
                                                 selector:@selector(keyboardWillBeHidden:)
                                                     name:UIKeyboardWillHideNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:_wnd.ios.textfield_dlg
                                                 selector:@selector(keyboardDidChangeFrame:)
                                                     name:UIKeyboardDidChangeFrameNotification
                                                   object:nil];
    }
    if (shown) {
        // setting the text field as first responder brings up the onscreen keyboard
        [_wnd.ios.textfield becomeFirstResponder];
    } else {
        [_wnd.ios.textfield resignFirstResponder];
    }
}

@implementation _wnd_scene_delegate

- (UISceneConfiguration *)application:(UIApplication *)application
    configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession
                                   options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *config = [[UISceneConfiguration alloc] initWithName:@"EngineSceneConfiguration" sessionRole:connectingSceneSession.role];
    config.delegateClass = [_wnd_scene_delegate class];
#if __has_feature(objc_arc)
    return config;
#else
    return [config autorelease];
#endif
}

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    UIWindowScene *windowScene = (UIWindowScene *)scene;
    CGRect screen_rect = windowScene.screen.bounds;
    _wnd.ios.window = [[UIWindow alloc] initWithWindowScene:windowScene];
    _wnd.window_width = _wnd_roundf_gzero(screen_rect.size.width);
    _wnd.window_height = _wnd_roundf_gzero(screen_rect.size.height);
    if (_wnd.desc.high_dpi) {
        _wnd.dpi_scale = (float)windowScene.screen.nativeScale;
    } else {
        _wnd.dpi_scale = 1.0f;
    }
    _wnd.framebuffer_width = _wnd_roundf_gzero(_wnd.window_width * _wnd.dpi_scale);
    _wnd.framebuffer_height = _wnd_roundf_gzero(_wnd.window_height * _wnd.dpi_scale);
    _wnd_ios_mtl_init(windowScene);
    [_wnd.ios.window makeKeyAndVisible];
    _wnd.valid = true;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    return YES;
}

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application {
    _WND_UNUSED(application);
    _wnd_ios_app_event(WND_EVENTTYPE_LOW_MEMORY);
}

- (void)sceneWillResignActive:(UIScene *)scene {
    if (!_wnd.ios.suspended) {
        _wnd.ios.suspended = true;
        if (nil != _wnd.mtl.display_link) {
            _wnd.mtl.display_link.paused = YES;
        }
        _wnd_ios_app_event(WND_EVENTTYPE_SUSPENDED);
    }
}

- (void)sceneDidBecomeActive:(UIScene *)scene {
    if (_wnd.ios.suspended) {
        _wnd.ios.suspended = false;
        if (nil != _wnd.mtl.display_link) {
            _wnd.mtl.display_link.paused = NO;
        }
        _wnd_ios_app_event(WND_EVENTTYPE_RESUMED);
    }
}

/* NOTE: this method will rarely ever be called, iOS application
    which are terminated by the user are usually killed via signal 9
    by the operating system.
*/
- (void)applicationWillTerminate:(UIApplication *)application {
    _WND_UNUSED(application);
    _wnd_call_cleanup();
    _wnd_ios_discard_state();
    _wnd_discard_state();
}

@end

@implementation _wnd_textfield_dlg

- (void)keyboardWasShown:(NSNotification *)notif {
    _wnd.onscreen_keyboard_shown = true;
}

- (void)keyboardWillBeHidden:(NSNotification *)notif {
    _wnd.onscreen_keyboard_shown = false;
}

- (void)keyboardDidChangeFrame:(NSNotification *)notif {
}

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    if (_wnd_events_enabled()) {
        const NSUInteger len = string.length;
        if (len > 0) {
            for (NSUInteger i = 0; i < len; i++) {
                unichar c = [string characterAtIndex:i];
                if (c >= 32) {
                    /* ignore surrogates for now */
                    if ((c < 0xD800) || (c > 0xDFFF)) {
                        _wnd_init_event(WND_EVENTTYPE_CHAR);
                        _wnd.event.char_code = c;
                        _wnd_call_event(&_wnd.event);
                    }
                }
                if (c <= 32) {
                    wnd_keycode k = WND_KEYCODE_INVALID;
                    switch (c) {
                    case 10:
                        k = WND_KEYCODE_ENTER;
                        break;
                    case 32:
                        k = WND_KEYCODE_SPACE;
                        break;
                    default:
                        break;
                    }
                    if (k != WND_KEYCODE_INVALID) {
                        _wnd_init_event(WND_EVENTTYPE_KEY_DOWN);
                        _wnd.event.key_code = k;
                        _wnd_call_event(&_wnd.event);
                        _wnd_init_event(WND_EVENTTYPE_KEY_UP);
                        _wnd.event.key_code = k;
                        _wnd_call_event(&_wnd.event);
                    }
                }
            }
        } else {
            // this was a backspace
            _wnd_init_event(WND_EVENTTYPE_KEY_DOWN);
            _wnd.event.key_code = WND_KEYCODE_BACKSPACE;
            _wnd_call_event(&_wnd.event);
            _wnd_init_event(WND_EVENTTYPE_KEY_UP);
            _wnd.event.key_code = WND_KEYCODE_BACKSPACE;
            _wnd_call_event(&_wnd.event);
        }
    }
    return NO;
}

@end

@implementation _wnd_ios_view

- (void)displayLinkFired:(id)sender {
    _WND_UNUSED(sender);
    _wnd_ios_frame();
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _wnd_ios_touch_event(WND_EVENTTYPE_TOUCHES_BEGAN, touches, event);
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _wnd_ios_touch_event(WND_EVENTTYPE_TOUCHES_MOVED, touches, event);
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _wnd_ios_touch_event(WND_EVENTTYPE_TOUCHES_ENDED, touches, event);
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _wnd_ios_touch_event(WND_EVENTTYPE_TOUCHES_CANCELLED, touches, event);
}

@end
#endif /* _WND_IOS */
