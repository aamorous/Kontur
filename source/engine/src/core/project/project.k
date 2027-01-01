package project

import "std:os"
import "std:strings"

pub struct Renderers {
    pub linux, windows, macos, web, android, ios: list[string]
}

pub struct Targets {
    pub linux, windows, macos, web, android, ios: string
}

pub struct Window {
    pub width, height, screen_width, screen_height: int
    pub clear: f64[4]
    pub event_driven, round_scale, fps_counter, profiler, native_ui, gamepads: bool
    pub max_fps: int
    pub fixed_dt, ui_zoom: f64
}

pub struct Android {
    pub application_id, icon, orientation: string
    pub min_sdk, target_sdk: int
    pub omit_default_permissions, back_navigation, show_system_bars: bool
    pub opens, libs: list[string]
}

pub struct Config {
    pub title, version, bundle_id, tls: string
    pub version_code: int
    pub window: Window
    pub renderers: Renderers
    pub optimize: Targets
    pub assets: list[string]
    pub android: Android
}

file fun quoted(text: &string) -> string {
    value := strings.replace(text, "\\", "\\\\")
    value = strings.replace(&value, "\"", "\\\"")
    value = strings.replace(&value, "\n", "\\n")
    value = strings.replace(&value, "\r", "\\r")
    return "\"{value}\""
}

file fun array(items: &list[string]) -> string {
    parts: list[string]
    for item in &items {
        parts.push(quoted(item))
    }
    return "[{strings.join(&parts, ", ")}]"
}

file fun targets(t: &Targets) -> string {
    return "linux = {quoted(t.linux)}\nwindows = {quoted(t.windows)}\nmacos = {quoted(t.macos)}\nweb = {quoted(t.web)}\nandroid = {quoted(t.android)}\nios = {quoted(t.ios)}\n"
}

file fun chain(names: &list[string]) -> string {
    return names.len == 1 ? quoted(names[0]) : array(names)
}

file fun renderers(t: &Renderers) -> string {
    return "linux = {chain(t.linux)}\nwindows = {chain(t.windows)}\nmacos = {chain(t.macos)}\nweb = {chain(t.web)}\nandroid = {chain(t.android)}\nios = {chain(t.ios)}\n"
}

pub fun manifest(c: &Config) -> string {
    text := "[game]\ntitle = {quoted(c.title)}\nversion = {quoted(c.version)}\nversion_code = {c.version_code}\n"
    text.push("[window]\nwidth = {c.window.width}\nheight = {c.window.height}\nscreen_width = {c.window.screen_width}\nscreen_height = {c.window.screen_height}\n")
    text.push("clear = [{c.window.clear[0]}, {c.window.clear[1]}, {c.window.clear[2]}, {c.window.clear[3]}]\n")
    text.push("event_driven = {c.window.event_driven}\nround_scale = {c.window.round_scale}\nfps_counter = {c.window.fps_counter}\nprofiler = {c.window.profiler}\nnative_ui = {c.window.native_ui}\n")
    text.push("max_fps = {c.window.max_fps}\nfixed_dt = {c.window.fixed_dt}\nui_zoom = {c.window.ui_zoom}\ngamepads = {c.window.gamepads}\n")
    text.push("[renderers]\n{renderers(c.renderers)}[optimize]\n{targets(c.optimize)}")
    text.push("[assets]\ninclude = {array(c.assets)}\n")
    text.push("[android]\napplication_id = {quoted(c.android.application_id)}\nmin_sdk = {c.android.min_sdk}\ntarget_sdk = {c.android.target_sdk}\nicon = {quoted(c.android.icon)}\n")
    text.push("opens = {array(c.android.opens)}\nlibs = {array(c.android.libs)}\norientation = {quoted(c.android.orientation)}\n")
    if c.android.omit_default_permissions {
        text.push("default_permissions = false\n")
    }
    if c.android.back_navigation {
        text.push("back_navigation = true\n")
    }
    if c.android.show_system_bars {
        text.push("show_system_bars = true\n")
    }
    text.push("[apple]\nbundle_id = {quoted(c.bundle_id)}\n[network]\ntls = {quoted(c.tls)}\n")
    return text
}

pub fun configure(config: &Config) -> void or string {
    folder := os.env("KONTUR_PROJECT_PREPARE") or return fail "use kontur build <project>"
    return os.write_file("{folder}/project.manifest", manifest(config))
}
