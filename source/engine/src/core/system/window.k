package system

import "std:temp"
import "timer"
import wnd "../../../platform/window/window.h"

when build.os == "android" {
    import "engine:internal/platform"

    // A hint belongs to one native surface. Leave normal refresh rates to
    // Android and clear our hint when a game drops its high-rate cap.
    fun android_surface_rate(fps: int, previous: int = 0) {
        if fps != previous && (fps > 60 || previous > 60) {
            _ = platform.android_set_frame_rate(fps > 60 ? f32(fps) : f32(0))
        }
    }
}

// Native adapters receive these opaque handles; rendering stays in kengine.
pub fun native_window() -> ptr[void] {
    unsafe {
        return wnd.native_window()
    }
}

pub fun native_display() -> ptr[void] {
    unsafe {
        return wnd.native_display()
    }
}

pub fun can_toggle_fullscreen() -> bool {
    unsafe {
        return wnd.can_toggle_fullscreen()
    }
}

pub fun fullscreen(on: bool) {
    if current == {} {
        return
    }
    when build.os != "android" && build.os != "ios" {
        unsafe {
            if current[0].initialized && wnd.is_fullscreen() != on {
                wnd.toggle_fullscreen()
            }
        }
    }
}

// Use the desktop work area while keeping the OS title bar and restore button.
pub fun maximize() {
    when build.os == "linux" || build.os == "windows" || build.os == "macos" {
        if current != {} {
            unsafe {
                if current[0].initialized {
                    wnd.maximize()
                }
            }
        }
    }
}

pub fun is_fullscreen() -> bool {
    when build.os == "android" || build.os == "ios" {
        return current != {}
    }
    else {
        if current == {} {
            return false
        }
        unsafe {
            return current[0].initialized && wnd.is_fullscreen()
        }
    }
}

pub fun show_cursor(on: bool) {
    if current != {} {
        unsafe {
            if current[0].initialized {
                wnd.show_mouse(on)
            }
        }
    }
}

pub fun lock_cursor(on: bool) {
    if current != {} {
        unsafe {
            if current[0].initialized {
                wnd.lock_mouse(on)
            }
        }
    }
}

// A request can be deferred by the window system or revoked by the user.
pub fun cursor_locked() -> bool {
    if current == {} {
        return false
    }
    unsafe {
        return current[0].initialized && wnd.mouse_locked()
    }
}

pub fun clipboard_set(text: &string) -> void or string {
    if text.len > 65535 {
        return fail "clipboard: не больше 65535 байт"
    }
    for byte in &text {
        if byte == 0 {
            return fail "clipboard: нулевой байт в тексте"
        }
    }
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        if !current[0].initialized {
            return fail "окно не готово"
        }
        if !wnd.try_set_clipboard_string(temp.cstr(text)) {
            return fail "Не удалось скопировать текст в буфер обмена"
        }
    }
    return ok
}

pub fun clipboard_get() -> string {
    if current == {} {
        return ""
    }
    unsafe {
        if !current[0].initialized {
            return ""
        }
        p := wnd.get_clipboard_string()
        if p == {} {
            return ""
        }
        return string(p).clone()
    }
}

pub fun set_fps_limit(fps: int) -> void or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        if fps < 0 || fps > 1000 {
            return fail "fps limit: 0..1000"
        }
        when build.os == "android" {
            previous := timer.pacer_fps(current[0].pacer)
            effective := timer.thermal_limit(current[0].heat, fps, current[0].config.performance.thermal_fps)
            timer.pacer_set(*current[0].pacer, effective)?
            android_surface_rate(effective, previous)
        } else {
            timer.pacer_set(*current[0].pacer, fps)?
        }
        current[0].config.max_fps = fps
        current[0].dirty = true
    }
    return ok
}

pub fun fps_limit() -> int {
    if current == {} {
        return 0
    }
    unsafe {
        return timer.pacer_fps(current[0].pacer)
    }
}
