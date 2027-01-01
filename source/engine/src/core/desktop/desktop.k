package desktop

import "std:temp"
import "std:strings"
import "std:os"
import native "./native.h"

when build.os == "windows" {
    @c("lib", "user32", "shell32", "shlwapi", "ole32", "uuid", "comdlg32", "dwmapi", "userenv", "advapi32")
}
when build.os == "linux" {
    @c("lib", "util")
}

pub struct Child {
    pub id: int
}

pub struct Window {
    pub id: u64
    pub title, executable: string
}

pub struct Application {
    pub name, target: string
    pub packaged: bool
}

pub fun attach(window, display: ptr[void], popup: bool = false) {
    unsafe {
        native.kd_attach(window, display, popup ? 1 : 0)
    }
}

pub fun detach() {
    unsafe {
        native.kd_detach()
    }
}

pub fun show(on: bool) {
    unsafe {
        native.kd_show(on ? 1 : 0)
    }
}

pub fun opacity(alpha: f64) {
    unsafe {
        native.kd_opacity(alpha)
    }
}

// A composited backdrop needs an RGBA window cleared to transparent black.
// On success, draw a translucent background and keep foreground text opaque.
// Disable the backdrop before using whole-window opacity.
pub fun backdrop_blur(enabled: bool) -> bool {
    unsafe {
        return native.kd_backdrop_blur(enabled ? 1 : 0) != 0
    }
}

pub fun borderless(maximize: bool = true) {
    unsafe {
        native.kd_borderless(maximize ? 1 : 0)
    }
}

// DWMWA_COLOR_NONE keeps native corners and shadow without the DWM outline.
pub const NO_BORDER: u32 = 0xfffffffe

// Native Win11 corners and optional one-pixel outline, no caption.
// Borderless popups may opt into a region in logical pixels on older compositors.
pub fun frame(rounded: bool = true, active: u32 = 0x45434d, inactive: u32 = 0x2e2a32, fallback_radius: int = 0) {
    unsafe {
        native.kd_frame(rounded ? 1 : 0, active, inactive, i32(fallback_radius))
    }
}

pub fun windowed() {
    unsafe {
        native.kd_windowed()
    }
}

pub fun maximize() {
    unsafe {
        native.kd_maximize()
    }
}

pub fun hotkeys() -> bool {
    unsafe {
        return native.kd_register(1) != 0
    }
}

pub fun hook_mode(on: bool) {
    unsafe {
        native.kd_hook_mode(on ? 1 : 0)
    }
}

pub fun event() -> int {
    unsafe {
        return int(native.kd_event_key())
    }
}

pub fun event_flags() -> int {
    unsafe {
        return int(native.kd_event_flags())
    }
}

pub fun foreground() -> u64 {
    unsafe {
        return u64(native.kd_foreground())
    }
}

pub fun own_window() -> u64 {
    unsafe {
        return u64(native.kd_own_window())
    }
}

pub fun instance(name: &string) -> bool {
    unsafe {
        return native.kd_instance(temp.cstr(name)) != 0
    }
}

pub fun spawn(args: &list[string], cwd: &string = "", terminal: bool = false, cols: int = 100, rows: int = 24) -> Child or string {
    if args.len == 0 || args[0] == "" {
        return fail "empty executable"
    }
    blob: string
    for arg in &args {
        if strings.contains(arg, "\0") {
            return fail "NUL in process argument"
        }
        blob.push(arg)
        blob.push(u8(0))
    }
    unsafe {
        id := native.kd_spawn(ptr[u8](blob), i32(blob.len), temp.cstr(cwd), terminal ? 1 : 0, i32(cols), i32(rows))
        if id == 0 {
            return fail string(native.kd_error()).clone()
        }
        return ok Child{id: int(id)}
    }
}

pub fun read(child: &Child, errors: bool = false) -> string {
    unsafe {
        p := native.kd_read(i32(child.id), errors ? 1 : 0)
        n := int(native.kd_read_size())
        if n > 0 {
            out: string
            out.reserve(n)
            for i in 0..n {
                out.push(u8(p[i]))
            }
            return out
        }
        return ""
    }
}

pub fun write(child: &Child, data: &string) -> void or string {
    unsafe {
        at := 0
        for at < data.len {
            count := int(native.kd_write(i32(child.id), ptr[u8](data) + at, i32(data.len - at)))
            if count <= 0 {
                return fail "child input closed"
            }
            at += count
        }
    }
    return ok
}

pub fun resize(child: &Child, cols, rows: int) {
    unsafe {
        _ = native.kd_resize(i32(child.id), i32(cols), i32(rows))
    }
}

pub fun status(child: &Child) -> int {
    unsafe {
        return int(native.kd_status(i32(child.id)))
    }
}

pub fun close(child: *Child) {
    unsafe {
        native.kd_close(i32(child.id))
    }
    child.id = 0
}

pub fun windows() -> list[Window] {
    result: list[Window]
    unsafe {
        n := int(native.kd_window_count())
        for i in 0..n {
            result.push({id: u64(native.kd_window_id(i32(i))), title: string(native.kd_window_title(i32(i))).clone(), executable: string(native.kd_window_exe(i32(i))).clone()})
        }
    }
    return result
}

pub fun activate(id: u64) -> bool {
    unsafe {
        return native.kd_activate(id) != 0
    }
}

pub fun launch(app: &Application) -> bool {
    unsafe {
        return native.kd_launch(temp.cstr(app.target), app.packaged ? 1 : 0) != 0
    }
}

pub fun apps_start() -> bool {
    unsafe {
        return native.kd_apps_start() != 0
    }
}

pub fun apps_state() -> int {
    unsafe {
        return int(native.kd_apps_state())
    }
}

pub fun apps() -> list[Application] {
    result: list[Application]
    unsafe {
        n := int(native.kd_apps_count())
        for i in 0..n {
            result.push({name: string(native.kd_apps_name(i32(i))).clone(), target: string(native.kd_apps_id(i32(i))).clone(), packaged: true})
        }
    }
    return result
}

pub fun start_menu(common: bool = false) -> string {
    unsafe {
        return string(native.kd_start_menu(common ? 1 : 0)).clone()
    }
}

pub fun watch(a, b: &string) {
    unsafe {
        native.kd_watch(temp.cstr(a), temp.cstr(b))
    }
}

pub fun changed() -> bool {
    unsafe {
        return native.kd_watch_changed() != 0
    }
}

pub fun confirm(title, message: &string) -> int {
    unsafe {
        return int(native.kd_confirm(temp.cstr(title), temp.cstr(message)))
    }
}

pub fun pick(folder: bool = false, save: bool = false) -> string {
    unsafe {
        return string(native.kd_pick(folder ? 1 : 0, save ? 1 : 0)).clone()
    }
}

pub fun absolute(path: &string) -> string {
    unsafe {
        return string(native.kd_absolute(temp.cstr(path))).clone()
    }
}

// Resolve links and equivalent names of an existing file or directory.
pub fun canonical(path: &string) -> string? {
    unsafe {
        value := native.kd_canonical(temp.cstr(path))
        if value == {} {
            return none
        }
        return string(value).clone()
    }
}

pub fun trash(path: &string) -> bool {
    unsafe {
        return native.kd_trash(temp.cstr(path)) != 0
    }
}

pub fun font(family: &string) -> string {
    unsafe {
        return string(native.kd_font(temp.cstr(family))).clone()
    }
}

// Read the clipboard image as PNG or return an empty string if none is available.
// Windows accepts PNG or CF_DIB via the native bridge. Linux uses wl-paste on Wayland or xclip on X11.
pub fun clipboard_image() -> string {
    when build.os == "windows" {
        unsafe {
            p := native.kd_clipboard_image()
            n := int(native.kd_clipboard_image_size())
            out: string
            if n <= 0 {
                return out
            }
            out.reserve(n)
            for i in 0..n {
                out.push(u8(p[i]))
            }
            return out
        }
    } else {
        commands: list[list[string]] = {{"wl-paste", "--no-newline", "--type", "image/png"}, {"xclip", "-selection", "clipboard", "-t", "image/png", "-o"}}
        for command in &commands {
            switch result in os.run_list(command) {
            case ok:
                if result.code == 0 && strings.starts(result.stdout, "\x89PNG") {
                    return result.stdout.clone()
                }
            case fail:
            }
        }
        return ""
    }
}

pub struct Rect {
    pub x, y, w, h: int
}

// After kd_show, keep the window hidden via DWM until the first fresh frame is ready.
pub fun reveal() {
    unsafe {
        native.kd_reveal()
    }
}

// Global window manager shortcuts. event() returns 8192 + id.
// Modifier bits are 1 for Alt, 2 for Shift, 4 for Ctrl and 8 for Win. vk is a Windows virtual key code.
pub fun bind_clear() {
    unsafe {
        native.kd_bind_clear()
    }
}

pub fun bind(vk, mods, id: int) -> bool {
    unsafe {
        return native.kd_bind(i32(vk), i32(mods), i32(id)) != 0
    }
}

fun stored_rect() -> Rect {
    unsafe {
        return {x: int(native.kd_rect(0)), y: int(native.kd_rect(1)), w: int(native.kd_rect(2)), h: int(native.kd_rect(3))}
    }
}

// Return the work area under the pointer or on the primary monitor. Return an empty Rect if unavailable.
pub fun work_area(primary: bool = false) -> Rect {
    unsafe {
        if native.kd_work_area(primary ? 1 : 0) == 0 {
            return {}
        }
    }
    return stored_rect()
}

// Visible window bounds excluding DWM shadows.
pub fun window_rect(id: u64) -> Rect {
    unsafe {
        if native.kd_window_rect(id) == 0 {
            return {}
        }
    }
    return stored_rect()
}

pub fun place(id: u64, r: &Rect) -> bool {
    unsafe {
        return native.kd_place(id, i32(r.x), i32(r.y), i32(r.w), i32(r.h)) != 0
    }
}

pub enum Command {
    Minimize
    Restore
    Maximize
    Close
    Hide
    Show
    Topmost
    NotTopmost
}

pub fun command(id: u64, what: Command) -> bool {
    unsafe {
        return native.kd_window_command(id, i32(int(what))) != 0
    }
}

pub const ALIVE = 1
pub const VISIBLE = 2
pub const MINIMIZED = 4
pub const MAXIMIZED = 8

pub fun window_flags(id: u64) -> int {
    unsafe {
        return int(native.kd_window_flags(id))
    }
}

pub fun thumbnails_clear() {
    unsafe {
        native.kd_thumbnails_clear()
    }
}

// Show a live preview of window id in client-area pixels, preserving its aspect ratio.
pub fun thumbnail(slot: int, id: u64, r: &Rect) -> bool {
    unsafe {
        return native.kd_thumbnail(i32(slot), id, i32(r.x), i32(r.y), i32(r.w), i32(r.h)) != 0
    }
}

// Check for a named instance without acquiring the instance lock.
pub fun instance_exists(name: &string) -> bool {
    unsafe {
        return native.kd_instance_exists(temp.cstr(name)) != 0
    }
}

// Launch an independent process that outlives this one. spawn keeps children in the parent's job.
pub fun start(path: &string, args: &string = "") -> bool {
    unsafe {
        return native.kd_start(temp.cstr(path), temp.cstr(args)) != 0
    }
}

// Absolute path to this executable.
pub fun self_path() -> string {
    unsafe {
        return string(native.kd_self()).clone()
    }
}

// Active window keyboard layout, e.g. "RU", "EN" or "UA". Empty outside Windows.
pub fun keyboard_language() -> string {
    code: int
    unsafe {
        code = int(native.kd_keyboard_language())
    }
    switch code {
    case 0:
        return ""
    case 0x19:
        return "RU"
    case 0x09:
        return "EN"
    case 0x22:
        return "UA"
    }
    return "{code}"
}
