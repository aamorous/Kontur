// One owned runtime survives asynchronous browser callbacks. Native run releases
// it after the blocking window loop; browser cleanup releases it after quit.
package system

import "std:math"

@engine_system

when build.hotreload {
    import "hotreload"
}
when build.os == "android" {
    @c("lib", "android", "log")
    @c("flag", "-Wl,--no-undefined", "-Wl,-z,max-page-size=16384")
    import android "../../../platform/android/jni.h"
    import "std:xz" // bootstrap.c owns the Android packed-library loader
}
when build.os == "macos" || build.os == "ios" {
    import "../../network/tls/apple.h" // native provider + exact-directory framework requirements
}

import "std:time"
import "std:fmt"
import "std:temp"
import "std:strings"
import "std:build"
import "assets"
import "font"
import "crash"
import "profile"
import "console"
import "input"
import "gamepad"
import "timer"
import "services"
import "lifecycle"
import "shape"
import "engine:internal/render"
import "viewport"
import boot "../../internal/platform/bootstrap.h"
import text_backend "../../input/textinput/native.h"
import wnd "../../../platform/window/window.h"

pub struct Config {
    pub transparent_window: bool // allow Win32 layered opacity; other platforms retain normal DC setup
    pub can_close: (fun() -> bool)? // OS close guard, e.g. unsaved editor buffers
    pub before_reload: (fun() -> void or string)? // dev watcher: refuse restart if checkpoint fails
    pub before_graphics_restart: (fun() -> void or string)? // checkpoint CPU state before rebuilding graphics/resources
    pub performance: services.Performance
    pub max_fps: int // 0 follows the host/display; positive value is a ceiling
    pub gamepads: bool // opt-in hardware polling; no probes for a GUI-only app
    pub title: string
    pub window_w, window_h: int
    pub screen_w, screen_h: f32
    pub clear: vec4
    pub fixed_dt: f32
    pub event_driven: bool
    pub native_ui: bool
    pub ui_zoom: f32 // 0/1: default; changes logical units, including toolbars/input
    // Round a near-integer viewport scale when it loses at most 10% (Odin).
    pub round_scale: bool
    pub profiler: bool
    pub diagnostic_font_asset: string // bundled OpenType face for the FPS badge, profiler and logs
    pub fps_counter: bool
    pub disable_profiler_keys: bool
    pub console: bool // opt-in in release; development builds always offer F8 / Logs
    // Zero selects defaults: 4 MiB, one upload, and 2 ms per frame.
    pub resource_upload_bytes, resource_uploads: int
    pub resource_upload_ms: f64
    // Optional window-thread observer. Samples remain available to update.
    pub input_ready: (fun(&input.State) -> void)?
    // Compatible compiled code has just been installed between frames.
    // This is never called for failed edits, startup, or a new process.
    pub after_reload: (fun(u64) -> void)?
}

// Built once at startup. Hooks are ordinary compiled procedures; absent hooks
// are skipped and the declaration order is preserved. final runs in reverse.
pub struct Script {
    pub name: string
    pub init: (fun() -> void or string)?
    pub update: (fun(f32, &input.State) -> void or string)?
    pub draw: (fun(*shape.Canvas) -> void or string)?
    pub gui: (fun(*shape.Canvas) -> void or string)?
    pub final: fun()?
    pub lifecycle: fun(bool)?
}

struct Runtime {
    config: Config
    scripts: list[Script]
    started: int
    script_profiles: list[int[3]]
    has_gui: bool
    device: render.Renderer
    canvas: shape.Canvas
    pacer: timer.FramePacer
    when build.os == "android" {
        heat: timer.Thermal
    }
    pads: gamepad.Context
    state: input.State
    pointer_resume: input.PointerResume?
    view: viewport.View
    surface: render.Surface
    driver: render.Driver
    failure: string
    graphics_restart: bool
    initialized: bool
    presented: bool
    report_drawn, fully_drawn: bool
    dirty: bool
    event_fingers: list[input.Finger]
    last: i64
    frames: int
    profiler_face: font.Face
    profiler_atlas: render.Texture
    device_glyphs: DeviceGlyphs
    profiling: bool
    profile_refresh: bool
    profile_ids: int[5]
    arena_growths: int
    fps_area: viewport.Rect?
    fps_origin: vec2?
    fps_app_input: bool
    background: bool
    logs: console.Context
    console_poll: i64
    frame_due: i64
    update_due: i64
}

current: ptr[Runtime]
active: Runtime = empty_runtime()

file fun empty_runtime() -> Runtime {
    return {
        device: render.empty_renderer(), canvas: shape.empty_canvas(), state: input.empty_state(), pacer: timer.empty_frame_pacer(), pads: gamepad.empty_context(), profiler_face: font.empty_face(), logs: console.empty_context()
    }
}

pub fun run(cfg: &Config, scripts: list[Script], driver: &render.Driver) -> void or string {
    when build.os != "linux" && build.os != "web" && build.os != "android" && build.os != "windows" && build.os != "macos" && build.os != "ios" {
        fail "неподдерживаемая платформа окна"
    }
    if current != {} {
        return fail "движок уже запущен"
    }
    if cfg.max_fps < 0 || cfg.max_fps > 1000 {
        return fail "max_fps: 0..1000"
    }
    if !(cfg.ui_zoom == 0 || (cfg.ui_zoom >= 0.5 && cfg.ui_zoom <= 4)) {
        return fail "масштаб интерфейса — от 0,5 до 4"
    }
    if cfg.resource_upload_bytes < 0 || cfg.resource_uploads < 0 || !(cfg.resource_upload_ms >= 0) {
        return fail "resource upload budgets must not be negative"
    }
    services.configure(cfg.resource_upload_bytes > 0 ? cfg.resource_upload_bytes : 4194304,
        cfg.resource_uploads > 0 ? cfg.resource_uploads : 1, cfg.resource_upload_ms > 0 ? cfg.resource_upload_ms : f64(2))?
    if cfg.window_w <= 0 || cfg.window_h <= 0 || cfg.window_w > 65535 || cfg.window_h > 65535 || !(cfg.screen_w > 0 && cfg.screen_h > 0 && cfg.screen_w < 1e9 && cfg.screen_h < 1e9) || !(cfg.fixed_dt >= 0 && cfg.fixed_dt <= 0.25) {
        return fail "неверные размеры окна, экрана или шаг времени"
    }
    profile.reset()
    timer.reset()
    lifecycle.notify(false)
    active = empty_runtime()
    active.dirty = true
    active.config = cfg.clone()
    active.scripts = scripts
    active.driver = driver
    active.state = input.state(focused: true)
    active.view = viewport.fit(cfg.window_w, cfg.window_h, cfg.screen_w, cfg.screen_h, cfg.round_scale)
    timer.pacer_set(*active.pacer, cfg.max_fps)?
    services.configure_performance(cfg.performance, cfg.max_fps)?
    when build.os == "android" {
        if cfg.performance.thermal_fps > 0 {
            unsafe {
                android.engine_android_thermal_start()
            }
        }
    }
    if cfg.console || build.debug {
        active.logs = console.open()
    }
    unsafe {
        current = addr(active)
        desc: wnd.desc
        desc.width = i32(cfg.window_w)
        desc.height = i32(cfg.window_h)
        desc.window_title = temp.cstr(active.config.title)
        desc.high_dpi = true
        desc.transparent_window = cfg.transparent_window
        desc.clipboard_size = 65536
        desc.init_cb = init_callback
        desc.frame_cb = frame_callback
        desc.cleanup_cb = cleanup_callback
        desc.event_cb = event_callback
        desc.window_lost_cb = window_lost_callback
        boot.ke_run(addr(desc))
    }
    when build.os == "web" || build.os == "android" {
        return ok
    } else {
        _ = services.configure_performance({}, 0)
        current = {}
        if active.failure != "" {
            failure := "{active.failure}"
            active = empty_runtime()
            return fail failure
        }
        active = empty_runtime()
        return ok
    }

    return ok
}

// Load SDL overrides during init, before gameplay. First matching line wins.
pub fun gamepad_mappings(text: &string) -> int {
    if current == {} {
        return 0
    }
    unsafe {
        return gamepad.mappings(*current[0].pads, text)
    }
}

pub fun request_frame() {
    if current != {} {
        unsafe {
            current[0].dirty = true
        }
    }
}

// Call once the application has all data needed for its initial view.
// A splash or a busy swapchain must not count as a fully drawn application.
pub fun report_fully_drawn() {
    when build.os == "android" {
        unsafe {
            if current != {} && !current[0].fully_drawn {
                current[0].report_drawn = true
                current[0].dirty = true
            }
        }
    }
}

// Schedule the earliest requested repaint without running a continuous frame
// loop while an otherwise idle UI waits for a toast or tooltip to expire.
pub fun request_frame_after(seconds: f32) {
    if current != {} {
        unsafe {
            current[0].frame_due = timer.wakeup_schedule(current[0].frame_due, time.now(), seconds)
        }
    }
}

// Poll work in an event-driven application without invalidating its surface.
// Update callbacks can call request_frame() if their visible state changed.
pub fun request_update_after(seconds: f32) {
    if current != {} {
        unsafe {
            current[0].update_due = timer.wakeup_schedule(current[0].update_due, time.now(), seconds)
        }
    }
}

pub fun fps_counter_enabled() -> bool {
    if current == {} {
        return false
    }
    unsafe {
        return current[0].config.fps_counter
    }
}

// The compact FPS / draw-call badge is independent of detailed profiling.
pub fun fps_counter(enabled: bool) -> void or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        if enabled {
            ensure_profile_font()?
        }
        if current[0].config.fps_counter != enabled {
            current[0].config.fps_counter = enabled
            current[0].dirty = true
        }
    }
    return ok
}

// Use an application's existing atlas for diagnostics. Its owner keeps the
// texture alive until the graphics session ends.
pub fun use_diagnostic_font(face: &font.Face, atlas: &render.Texture) {
    if current == {} {
        return
    }
    unsafe {
        if current[0].profiler_face.width == 0 {
            metrics := face.clone()
            metrics.pixels = {}
            install_profile_font(metrics, atlas)
        }
    }
}

fun install_profile_font(face: font.Face, atlas: &render.Texture) {
    unsafe {
        r := current
        r[0].profiler_face = face
        r[0].profiler_atlas = atlas.clone()
        shape.reserve(*r[0].canvas, r[0].canvas.vertices.cap + 8192, r[0].canvas.indices.cap + 16384, r[0].canvas.batches.cap + 128)
    }
}

fun ensure_profile_font() -> void or string {
    unsafe {
        r := current
        if r[0].profiler_face.width == 0 {
            face: font.Face
            if r[0].config.diagnostic_font_asset == "" {
                when build.external_diagnostic_font {
                    // The application registers its atlas during script initialization.
                    return ok
                } else {
                    face = font.diagnostic()
                }
            } else {
                data := assets.read(r[0].config.diagnostic_font_asset, 1048576)?
                face = font.bake_data(&data, 64, outlines: false)?
            }
            atlas := render.texture_r8(*r[0].device, face.width, face.height, face.pixels)?
            install_profile_font(face, atlas)
        }
    }
    return ok
}

// Keep the compact counter inside the application's content area, clear of toolbars.
pub fun fps_area(area: &viewport.Rect, origin: vec2? = none, app_input: bool = false) {
    if current != {} {
        unsafe {
            current[0].fps_area = area
            current[0].fps_origin = origin
            current[0].fps_app_input = app_input
            console.content_area(*current[0].logs, area)
        }
    }
}

// Profiler units follow UI density even when the application's virtual viewport
// is zoomed/scaled. Input, geometry and badge probes share this conversion.
fun profile_scale() -> f32 {
    unsafe {
        density := boot.ke_ui_scale()
        if !(density > 0 && density <= 8) {
            density = 1
        }
        return current[0].view.scale > 0 ? density / current[0].view.scale : f32(1)
    }
}

pub fun fps_badge() -> viewport.Rect {
    if current == {} {
        return {}
    }
    unsafe {
        return profile.badge(current[0].fps_area or viewport.Rect{0, 0, current[0].view.width, current[0].view.height},
            profile_scale(), current[0].fps_origin)
    }
}

// Closing the detailed panel leaves the inexpensive FPS counter visible.
pub fun profiler(enabled: bool) -> void or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        r := current
        if profile.on() == enabled && (!enabled || r[0].profiler_face.width > 0) {
            return ok
        }
        if enabled {
            ensure_profile_font()?
        }
        profile.set_enabled(enabled)
        if enabled {
            profile.start_frame()
        }
        r[0].profile_refresh = enabled
        r[0].dirty = true
    }
    return ok
}

pub fun quit() {
    if current == {} {
        return
    }
    unsafe {
        wnd.quit()
    }
}

// Capture only logical pointer continuity. The next host samples physical
// buttons before resuming; stale held state can never stick a mouse button.
pub fun input_snapshot() -> input.PointerResume {
    if current == {} {
        return {}
    }
    unsafe {
        return input.snapshot_pointer(current[0].state)
    }
}

pub fun restore_input(saved: &input.PointerResume) {
    if current == {} || !input.resume_pending(saved) {
        return
    }
    unsafe {
        current[0].pointer_resume = saved
        current[0].dirty = true
    }
}

fun reconcile_input(r: ptr[Runtime]) {
    unsafe {
        if saved := r[0].pointer_resume {
            x, y: f32
            flags := boot.ke_pointer_state(addr(x), addr(y))
            actual: bool[3] = { (flags & 1) != 0, (flags & 2) != 0, (flags & 4) != 0}
            available := flags >= 0
            focused := available && (flags & 8) != 0
            pos := available ? viewport.point(r[0].view, {x, y}) : saved.pos
            if input.resume_pointer(*r[0].state, saved, available ? actual : bool[3]{}, pos, focused) {
                r[0].pointer_resume = none
                r[0].dirty = true
            }
        }
    }
}

// Check before installing a new driver. Its callback table belongs to the
// current session, including asynchronous Android and browser sessions.
pub fun running() -> bool = current != {}

pub fun screen() -> viewport.View {
    if current == {} {
        return {}
    }
    unsafe {
        return current[0].view
    }
}

pub fun ui_zoom(value: f32) -> void or string {
    if current == {} || !(value >= 0.5 && value <= 4) {
        return fail "ui_zoom: движок должен быть запущен; масштаб — от 0,5 до 4"
    }
    unsafe {
        r := current
        old := r[0].view.scale
        r[0].config.ui_zoom = value
        r[0].view = fit_view(r[0].config, r[0].surface)
        if old > 0 && r[0].view.scale > 0 {
            input.rescale(*r[0].state, old / r[0].view.scale)
        }
        r[0].dirty = true
    }
    return ok
}

pub fun frame_count() -> int {
    if current == {} {
        return 0
    }
    unsafe {
        return current[0].frames
    }
}

// Last backend submission, including timestamp availability and upload bytes.
pub fun metrics() -> render.Metrics {
    if current != {} {
        unsafe {
            if reader := current[0].driver.metrics {
                return reader.read()
            }
        }
    }
    return {
        gpu_ns: -1
    }
}

pub fun texture(w: int, h: int, pixels: &list[u8], linear: bool = true, mipmaps: bool = false) -> render.Texture or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        return render.texture(*current[0].device, w, h, pixels, linear, mipmaps)
    }
}

pub fun prepare_storage(previous: &render.Texture, w, h: int, linear, mipmaps: bool) -> (render.Texture, bool) or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        return render.prepare_storage(*current[0].device, previous, w, h, linear, mipmaps)
    }
}

pub fun texture_chunk(previous: &render.Texture, w, h: int, linear, mipmaps: bool, offset: int, pixels: &list[u8]) -> render.Texture or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        return render.texture_chunk(*current[0].device, previous, w, h, linear, mipmaps, offset, pixels)
    }
}

pub fun texture_alive(t: &render.Texture) -> bool {
    if current == {} {
        return false
    }
    unsafe {
        return render.valid_texture(current[0].device, t)
    }
}

// For the active graphics backend. An id may be reused after texture_free.
pub fun driver_texture(t: &render.Texture) -> int or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        return render.resolve(current[0].device, t)
    }
}

pub fun texture_free(t: &render.Texture) -> void or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        return render.destroy(*current[0].device, t)
    }

    return ok
}

pub fun texture_update(t: &render.Texture, w: int, h: int, pixels: &list[u8], linear: bool = true, mipmaps: bool = false) -> void or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        return render.texture_update(*current[0].device, t, w, h, pixels, linear, mipmaps)
    }

    return ok
}

pub fun target(width, height: int, linear: bool = true, depth: bool = false) -> render.Target or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        return render.target(*current[0].device, width, height, linear, depth)
    }
}

pub fun texture_r8(w: int, h: int, pixels: &list[u8], linear: bool = true, mipmaps: bool = false) -> render.Texture or string {
    if current == {} {
        return fail "движок не запущен"
    }
    unsafe {
        return render.texture_r8(*current[0].device, w, h, pixels, linear, mipmaps)
    }
}

fun fit_view(c: &Config, s: &render.Surface) -> viewport.View {
    if c.native_ui {
        scale := f32(1)
        unsafe {
            scale = boot.ke_ui_scale()
        }
        if !(scale > 0 && scale <= 8) {
            scale = 1
        }
        return viewport.zoom({width: f32(s.width) / scale, height: f32(s.height) / scale,
            pixels_w: s.width, pixels_h: s.height, scale: scale}, c.ui_zoom > 0 ? c.ui_zoom : f32(1))
    }
    return viewport.zoom(viewport.fit(s.width, s.height, c.screen_w, c.screen_h, c.round_scale), c.ui_zoom > 0 ? c.ui_zoom : f32(1))
}

fun get_surface() -> render.Surface {
    unsafe {
        return {window: wnd.native_window(), display: wnd.native_display(), width: int(wnd.width()), height: int(wnd.height())}
    }
}

fun handle_error(e: &string) {
    message := &e
    unsafe {
        if current[0].graphics_restart {
            return
        }
        if strings.starts(message, "gfx") {
            if recovery := current[0].driver.recovery {
                if recovery.available() {
                    current[0].failure = message.clone()
                    current[0].graphics_restart = true
                    return
                }
            }
        }
    }
    handle_permanent_error(e)
}

fun handle_permanent_error(e: &string) {
    crash.record(e)
    when build.os == "android" || build.os == "web" {
        unsafe {
            boot.ke_report_error(temp.cstr(e))
        }
    }
    unsafe {
        current[0].failure = e.clone()
    }
    when build.os != "android" {
        quit()
    }
}

fun handle_failure(result: void or string) {
    switch reason in result {
    case ok:
        {}
    case fail:
        handle_error(&reason)
    }
}

fun init_callback() {
    unsafe {
        r := current
        if r[0].initialized || r[0].failure != "" {
            return
        }
        if preparation := r[0].driver.preparation {
            switch result_value in preparation.read() {
            case fail:
                e := result_value

                handle_error(&e)
                return

            case ok:
                ready := result_value

                if !ready {
                    return
                }
            }
        }
        r[0].surface = get_surface()
        r[0].view = fit_view(r[0].config, r[0].surface)
        boot.ke_startup_stage(temp.cstr("Opening graphics"))
        switch result_value_1 in render.open(r[0].driver, r[0].surface) {
        case fail:
            e := result_value_1

            handle_error(&e)
            return

        case ok:
            result := result_value_1

            boot.ke_startup_stage(temp.cstr("Graphics ready"))
            temp.reset()
            temp.reserve(65536)
            r[0].event_fingers.reserve(8)
            input.reserve(*r[0].state)
            shape.reserve(*r[0].canvas)
            r[0].device = result
            r[0].initialized = true
            when build.os == "android" {
                if _ := r[0].config.input_ready {
                    android.engine_android_watch_gyro(input_ready)
                }
                android_surface_rate(timer.pacer_fps(r[0].pacer))
            }
            r[0].last = time.now()
            r[0].profile_ids = {profile.register("update"), profile.register("draw"), profile.register("profiler UI"), profile.register("submit (incl. swap)"), -1}
            if r[0].config.fps_counter {
                boot.ke_startup_stage(temp.cstr("Preparing profiler font"))
                handle_failure(ensure_profile_font())
            }
            if r[0].config.profiler {
                handle_failure(profiler(true))
            }
            if r[0].failure != "" {
                return
            }
            r[0].script_profiles.reserve(r[0].scripts.len)
            for i, script in &r[0].scripts {
                name := script.name != "" ? script.name : "script {i + 1}"
                ids: int[3] = {-1, -1, -1}
                if hook := script.update {
                    ids[0] = profile.register("{name}: update")
                }
                if hook := script.draw {
                    ids[1] = profile.register("{name}: draw")
                }
                if hook := script.gui {
                    if !r[0].has_gui {
                        r[0].profile_ids[4] = profile.register("gui")
                        r[0].has_gui = true
                    }
                    ids[2] = profile.register("{name}: gui")
                }
                r[0].script_profiles.push(ids)
            }
            for i, script in &r[0].scripts {
                // A partially initialized script also gets final; later scripts do not.
                r[0].started = i + 1
                if hook := script.init {
                    handle_failure(hook())
                    if r[0].failure != "" {
                        break
                    }
                }
            }
        }
    }
}

file fun update_script_hooks(r: ptr[Runtime], dt: f32) {
    unsafe {
        for i in 0..r[0].started {
            if hook := r[0].scripts[i].update {
                profile.begin_id(r[0].script_profiles[i][0])
                handle_failure(hook(dt, r[0].state))
                profile.end()
                if r[0].failure != "" || r[0].state.suspended {
                    break
                }
            }
        }
    }
}

file fun update_scripts(r: ptr[Runtime], dt: f32) {
    unsafe {
        if !r[0].logs.visible {
            update_script_hooks(r, dt)
            return
        }
        keys := r[0].state.keys
        text := r[0].state.text.take()
        keyboard := r[0].state.keyboard.take()
        r[0].state.keys = input.empty_keys()
        update_script_hooks(r, dt)
        r[0].state.keys = keys
        r[0].state.text = text.take()
        r[0].state.keyboard = keyboard.take()
    }
}

fun frame_callback() {
    unsafe {
        r := current
        when build.hotreload {
            if hotreload.engine_frame() {
                r[0].dirty = true
                if changed := r[0].config.after_reload {
                    changed(hotreload.generation())
                }
            }
        }
        if r[0].graphics_restart {
            recover_graphics()
            return
        }
        // Dev watcher requests a normal lifecycle/save/cleanup on this thread.
        // The signal handler itself only flips a sig_atomic_t flag.
        when build.debug && build.os == "linux" {
            if boot.ke_take_dev_reload() != 0 {
                if guard := r[0].config.before_reload {
                    switch failure in guard() {
                    case fail:

                        boot.ke_report_error(temp.cstr("hotreload: {failure}"))
                        return

                    case ok:
                    }
                }
                notify_lifecycle(true)
                wnd.quit()
                return
            }
        }
        if !r[0].initialized && r[0].failure == "" {
            init_callback()
        }
        if !r[0].initialized || r[0].failure != "" {
            return
        }
        reconcile_input(r)
        if services.pump_frame(r[0].frames) {
            r[0].dirty = true
        }
        if recovery := r[0].driver.recovery {
            if poll := recovery.poll {
                switch failure in poll() {
                case fail:

                    handle_error(&failure)
                    return

                case ok:
                }
            }
        }
        now := time.now()
        when build.os == "android" {
            if r[0].config.performance.thermal_fps > 0 && !r[0].background && now >= r[0].heat.next_check {
                fps := timer.thermal_sample(*r[0].heat, int(android.engine_android_thermal_status()), now,
                    r[0].config.max_fps, r[0].config.performance.thermal_fps)
                previous := timer.pacer_fps(r[0].pacer)
                if previous != fps {
                    _ = timer.pacer_set(*r[0].pacer, fps)
                    android_surface_rate(fps, previous)
                }
            }
        }
        if timer.wakeup_due(r[0].frame_due, now) {
            r[0].frame_due = 0
            r[0].dirty = true
        }
        if console.monitoring(r[0].logs) && now >= r[0].console_poll {
            if console.refresh(*r[0].logs) {
                r[0].dirty = true
            }
            r[0].console_poll = now + 100000000
        }
        surface := get_surface()
        resized := surface.window != r[0].surface.window || surface.width != r[0].surface.width || surface.height != r[0].surface.height
        if resized {
            r[0].dirty = true
            when build.os == "android" {
                if surface.window != {} && surface.window != r[0].surface.window {
                    android_surface_rate(timer.pacer_fps(r[0].pacer))
                }
            }
            r[0].surface = surface
            r[0].view = fit_view(r[0].config, surface)
            if surface.width > 0 && surface.height > 0 && surface.window != {} {
                handle_failure(render.resize(*r[0].device, surface))
            }
        }
        if r[0].config.gamepads {
            if !r[0].background && r[0].state.focused {
                if gamepad.poll(*r[0].pads, *r[0].state, true) {
                    r[0].dirty = true
                }
            } else {
                for i in 0..4 {
                    if gamepad.sample(*r[0].state.gamepads[i], {}, true) {
                        r[0].dirty = true
                    }
                }
            }
        }
        if boot.ke_pending_events() != 0 {
            r[0].dirty = true
        }
        if r[0].config.fps_counter && !r[0].state.suspended && profile.fps_expired(now) {
            r[0].dirty = true
        }
        // Deadlines use actual delivery time. Pace and advance animations
        // on the same display timeline, including update-only callbacks.
        frame_clock := now
        when build.os == "android" {
            frame_clock = timer.frame_clock(r[0].last, now, wnd.frame_vsync_ns())
        }
        update_due := timer.wakeup_due(r[0].update_due, now)
        if r[0].config.event_driven && !r[0].dirty {
            if update_due {
                r[0].update_due = 0
                if !r[0].state.suspended && surface.window != {} && r[0].failure == "" {
                    elapsed := f32(f64(frame_clock - r[0].last) / 1000000000)
                    update_scripts(r, math.clamp(elapsed, 0, 0.25))
                }
            }
            r[0].last = timer.wakeup_clock(r[0].last, frame_clock, r[0].frame_due, r[0].update_due, update_due)
            input.next_frame(*r[0].state)
            temp.reset()
            if r[0].dirty {
                return
            }
            idle_ms := r[0].config.gamepads && !r[0].background ? 16 : 1000
            if services.pending() && idle_ms > 16 {
                idle_ms = 16
            }
            if console.monitoring(r[0].logs) && idle_ms > 100 {
                idle_ms = 100
            }
            when build.hotreload {
                if idle_ms > 100 {
                    idle_ms = 100
                }
            }
            paint_wait := timer.wakeup_wait(r[0].frame_due, now, idle_ms)
            boot.ke_idle_wait(timer.wakeup_wait(r[0].update_due, now, paint_wait))
            return
        }
        wait := timer.pacer_wait(r[0].pacer, frame_clock)
        if wait > 0 && !resized {
            temp.reset()
            when build.os == "linux" || build.os == "windows" {
                idle_ms := (wait + 999999) / 1000000
                when build.hotreload {
                    if idle_ms > 100 {
                        idle_ms = 100
                    }
                }
                boot.ke_idle_wait(idle_ms)
            }
            return
        }
        dt := f32(f64(frame_clock - r[0].last) / 1000000000)
        r[0].last = frame_clock
        if r[0].config.fixed_dt > 0 {
            dt = r[0].config.fixed_dt
        }
        if dt > 0.25 {
            dt = 0.25
        }
        if dt < 0 {
            dt = 0
        }
        if update_due {
            r[0].update_due = 0
        }
        if !r[0].config.disable_profiler_keys {
            if input.pressed(r[0].state, input.Key.F3) {
                handle_failure(profiler(!profile.on()))
                r[0].state.keys[int(input.Key.F3)].pressed = false
            }
            if profile.on() && input.pressed(r[0].state, input.Key.F4) {
                profile.pause(!profile.paused())
                r[0].state.keys[int(input.Key.F4)].pressed = false
            }
        }
        badge_area: viewport.Rect? = none
        if r[0].config.fps_counter && !r[0].fps_app_input {
            badge_area = r[0].fps_area or viewport.Rect{0, 0, r[0].view.width, r[0].view.height}
        }
        was_open := profile.on()
        handled := console.interact(*r[0].logs, r[0].state, r[0].view.width, r[0].view.height, profile_scale(), profile.on() || r[0].config.fps_counter)
        if input.pressed(r[0].state, input.Key.F8) && console.available(r[0].logs) {
            r[0].state.keys[int(input.Key.F8)].pressed = false
        }
        if handled {
            r[0].dirty = true
        }
        else {
            handled = profile.interact(r[0].state, r[0].view.width, r[0].view.height, badge_area, profile_scale(), r[0].fps_origin)
        }
        if r[0].logs.visible {
            if console.refresh(*r[0].logs, false) {
                r[0].dirty = true
            }
        }
        if profile.on() != was_open {
            r[0].profile_refresh = true
        }
        r[0].dirty = false
        if r[0].profile_refresh {
            r[0].profile_refresh = false
            r[0].dirty = true
        }
        if !r[0].state.suspended && surface.window != {} && r[0].view.scale > 0 && r[0].failure == "" {
            timer.advance(dt)
            game_dt := timer.dt()
            profile.start_frame()
            profile.begin_id(r[0].profile_ids[0])
            if handled {
                // Restore input after the callback to preserve physical hold and release events.
                pointer := r[0].state.pointer
                mouse := r[0].state.mouse
                pos := r[0].state.pos
                delta := r[0].state.delta
                wheel := r[0].state.wheel
                touches := r[0].state.touches.take()
                r[0].state.pointer = input.empty_button()
                r[0].state.mouse = input.empty_mouse()
                r[0].state.pos = {-1, -1}
                r[0].state.delta = {}
                r[0].state.wheel = {}
                update_scripts(r, game_dt)
                r[0].state.pointer = pointer
                r[0].state.mouse = mouse
                r[0].state.pos = pos
                r[0].state.delta = delta
                r[0].state.wheel = wheel
                r[0].state.touches = touches.take()
                // A native picker may synchronously blur/suspend the window in script update.
                if !r[0].state.focused || r[0].state.suspended {
                    input.apply(*r[0].state, {kind: r[0].state.suspended ? input.Kind.Suspend : input.Kind.Unfocus}, r[0].view)
                }
            } else {
                update_scripts(r, game_dt)
            }
            profile.end()
            if profile.on() && r[0].profiler_face.width == 0 {
                handle_failure(profiler(true))
            }
            if (r[0].logs.visible || (console.available(r[0].logs) && (profile.on() || r[0].config.fps_counter))) && r[0].profiler_face.width == 0 {
                handle_failure(ensure_profile_font())
            }
            if r[0].profiling != profile.recording() {
                r[0].profiling = profile.recording()
                if hook := r[0].driver.profiling {
                    hook(r[0].profiling)
                }
            }
            if r[0].failure == "" {
                if profile.recording() {
                    r[0].arena_growths = shape.memory(r[0].canvas).growths + profile.memory().growths
                }
                shape.begin_frame(*r[0].canvas, r[0].view.width, r[0].view.height, r[0].view.scale)
                profile.begin_id(r[0].profile_ids[1])
                for i in 0..r[0].started {
                    if hook := r[0].scripts[i].draw {
                        profile.begin_id(r[0].script_profiles[i][1])
                        handle_failure(hook(*r[0].canvas))
                        profile.end()
                        if r[0].failure != "" {
                            break
                        }
                    }
                }
                profile.end()
                if r[0].has_gui && r[0].failure == "" {
                    profile.begin_id(r[0].profile_ids[4])
                    for i in 0..r[0].started {
                        if hook := r[0].scripts[i].gui {
                            shape.save(*r[0].canvas)
                            shape.screen_space(*r[0].canvas)
                            profile.begin_id(r[0].script_profiles[i][2])
                            handle_failure(hook(*r[0].canvas))
                            profile.end()
                            handle_failure(shape.restore(*r[0].canvas))
                            if r[0].failure != "" {
                                break
                            }
                        }
                    }
                    profile.end()
                }
                if (profile.on() || r[0].config.fps_counter) && r[0].failure == "" {
                    badge_area = none
                    if r[0].config.fps_counter {
                        badge_area = r[0].fps_area or viewport.Rect{0, 0, r[0].view.width, r[0].view.height}
                    }
                    profile.begin_id(r[0].profile_ids[2])
                    handle_failure(profile.paint(*r[0].canvas, r[0].profiler_face, r[0].profiler_atlas, r[0].view.width, r[0].view.height,
                        badge_area, profile_scale(), r[0].fps_origin))
                    profile.end()
                }
                if console.available(r[0].logs) && r[0].failure == "" {
                    handle_failure(console.draw(r[0].logs, *r[0].canvas, r[0].profiler_face, r[0].profiler_atlas,
                        r[0].view.width, r[0].view.height, profile_scale(), profile.on() || r[0].config.fps_counter))
                }
                if r[0].failure == "" {
                    profile.begin_id(r[0].profile_ids[3])
                    handle_failure(render.present(*r[0].device, r[0].canvas.vertices, r[0].canvas.indices, r[0].canvas.batches, r[0].view, r[0].config.clear))
                    profile.end()
                    when build.os == "android" {
                        // The native window can report the rotated size while
                        // EGL still owns a back buffer of the old size. The
                        // first swap acquires a matching buffer. Repaint once
                        // before an event-driven window goes back to sleep.
                        if resized && r[0].config.event_driven && r[0].failure == "" {
                            r[0].dirty = true
                        }
                    }
                    metrics: render.Metrics = {gpu_ns: -1, submitted: true}
                    if r[0].config.fps_counter || profile.recording() || !r[0].presented || r[0].report_drawn {
                        draws := r[0].device.stats.draws
                        if hook := r[0].driver.metrics {
                            metrics = hook.read()
                            draws = int(metrics.draws)
                        }
                        if metrics.submitted && r[0].failure == "" {
                            profile.presented(time.now(), draws)
                            if !r[0].presented {
                                r[0].presented = true
                                boot.ke_first_frame()
                                // The first badge was painted before any draw statistics existed.
                                if r[0].config.fps_counter {
                                    r[0].dirty = true
                                }
                            }
                            if r[0].report_drawn {
                                r[0].report_drawn = false
                                r[0].fully_drawn = true
                                boot.ke_report_fully_drawn()
                            }
                        } else if r[0].report_drawn {
                            r[0].dirty = true
                        }
                    }
                    if profile.recording() {
                        stats := r[0].device.stats
                        f: profile.Frame = {number: u64(r[0].frames + 1), submitted: true, vertices: stats.vertices, indices: stats.indices, draws: stats.draws,
                            queue_bytes: r[0].canvas.vertices.cap * size_of(render.Vertex) + r[0].canvas.indices.cap * 2 + r[0].canvas.batches.cap * size_of(render.Batch)}
                        memory := shape.memory(r[0].canvas)
                        labels := profile.memory()
                        memory.used += labels.used
                        memory.reserved += labels.reserved
                        memory.peak += labels.peak
                        memory.growths += labels.growths
                        f.cpu_arena_used = memory.used
                        f.cpu_arena_reserved = memory.reserved
                        f.cpu_arena_peak = memory.peak
                        f.cpu_arena_growths = memory.growths
                        f.cpu_arena_growths_frame = memory.growths - r[0].arena_growths
                        r[0].arena_growths = memory.growths
                        if hook := r[0].driver.metrics {
                            f.backend_stats = true
                            f.gpu_supported = metrics.gpu_supported
                            f.gfx_frame = metrics.frame
                            f.submitted = metrics.submitted
                            f.draws = int(metrics.draws)
                            f.state_changes = int(metrics.state_changes)
                            f.upload_bytes = int(metrics.upload_bytes)
                            f.wait_ms = metrics.wait_ms
                            f.busy_frames = metrics.busy_frames
                            f.flight_arena_used = metrics.arena_used
                            f.flight_arena_reserved = metrics.arena_reserved
                            f.flight_arena_peak = metrics.arena_peak
                            f.flight_arena_growths = metrics.arena_growths
                            f.completed_frame = metrics.completed_frame
                            f.in_flight = metrics.in_flight
                            f.frame_slots = metrics.frame_slots
                        }
                        profile.finish_frame(f)
                        if f.backend_stats {
                            profile.gpu_result(metrics.gpu_frame, metrics.gpu_ns)
                        }
                    }
                }
            }
        }
        timer.pacer_done(*r[0].pacer, frame_clock, resized)
        input.next_frame(*r[0].state)
        r[0].frames += 1
    }
    temp.reset()
}

fun close_graphics() {
    unsafe {
        r := current
        if r[0].initialized {
            count := r[0].started
            r[0].started = 0
            for i in 0..count {
                if hook := r[0].scripts[count - i - 1].final {
                    hook()
                }
            }
            if r[0].config.gamepads {
                gamepad.close(*r[0].pads)
            }
            services.shutdown()
            render.close(*r[0].device)
            r[0].device_glyphs = {}
            r[0].profiler_face = font.empty_face()
            profile.reset()
            r[0].initialized = false
        } else {
            services.shutdown()
        }
    }
}

fun recover_graphics() {
    unsafe {
        r := current
        surface := get_surface()
        if surface.window == {} || surface.width <= 0 || surface.height <= 0 {
            return
        }
        r[0].graphics_restart = false
        reason := r[0].failure.clone()
        if r[0].initialized {
            if checkpoint := r[0].config.before_graphics_restart {
                switch failure in checkpoint() {
                case fail:

                    handle_permanent_error("{reason}; graphics checkpoint: {failure}")
                    return

                case ok:
                }
            }
        }
        keep_profiler := profile.on()
        close_graphics()
        if recovery := r[0].driver.recovery {
            if recovery.switch_backend() {
                when build.os == "android" {
                    // NativeActivity has no stdout. Keep the cause visible in
                    // logcat even when switching drivers recovers the frame.
                    boot.ke_startup_stage(temp.cstr("Graphics restart: {reason}"))
                }
                fmt.println("graphics: {reason}; restarting graphics with next configured backend")
                r[0].failure = ""
                r[0].canvas = shape.empty_canvas()
                r[0].device = render.empty_renderer()
                r[0].script_profiles.clear()
                r[0].has_gui = false
                r[0].profiling = false
                r[0].profile_refresh = false
                r[0].profiler_atlas = {}
                r[0].presented = false
                r[0].dirty = true
                r[0].config.profiler = keep_profiler
                r[0].state = input.state(focused: r[0].state.focused, suspended: r[0].state.suspended)
                init_callback()
                return
            }
        }
        handle_permanent_error("{reason}; configured graphics backends exhausted")
    }
}

fun cleanup_callback() {
    close_graphics()
    when build.os == "android" {
        if active.config.performance.thermal_fps > 0 {
            unsafe {
                android.engine_android_thermal_stop()
            }
        }
    }
    _ = services.configure_performance({}, 0)
    unsafe {
        console.close(*current[0].logs)
    }
    when build.os == "web" || build.os == "android" {
        current = {}
        active = empty_runtime()
    }
}

fun window_lost_callback() {
    notify_lifecycle(true)
    unsafe {
        if detach := current[0].driver.lost {
            detach()
        }
        current[0].surface.window = {}
        current[0].state.suspended = true
    }
}

fun notify_lifecycle(background: bool) {
    unsafe {
        if current == {} || !current[0].initialized || current[0].background == background {
            return
        }
        current[0].background = background
        lifecycle.notify(background)
        // No background wall time may leak into the first resumed game update.
        current[0].last = time.now()
        fps := timer.pacer_fps(current[0].pacer)
        current[0].pacer = timer.empty_frame_pacer()
        _ = timer.pacer_set(*current[0].pacer, fps)
        for i in 0..current[0].started {
            if hook := current[0].scripts[i].lifecycle {
                hook(background)
            }
        }
    }
}

// Called by the window and Android sensor loopers on the same thread as
// update. An app may queue input immediately, without waiting for vsync.
fun input_ready() {
    if current == {} {
        return
    }
    unsafe {
        r := current
        if !r[0].initialized || r[0].failure != "" || r[0].background || r[0].logs.visible || profile.on() {
            return
        }
        if hook := r[0].config.input_ready {
            hook(r[0].state)
        }
    }
}

fun event_callback(raw: ptr[wnd.event]) {
    unsafe {
        r := current
        e := raw[0]
        r[0].dirty = true
        if e.type == wnd.EVENTTYPE_LOW_MEMORY {
            lifecycle.notify_memory_pressure()
            return
        }
        if e.type < 0 || e.type > 22 {
            return
        }
        event: input.Event = {fingers: r[0].event_fingers.take(), kind: input.Kind(e.type), time_ns: e.time_ns, key: input.from_window(int(e.key_code)), repeat: e.key_repeat,
            character: e.char_code, button: int(e.mouse_button), pos: {e.mouse_x, e.mouse_y},
            delta: {e.mouse_dx, e.mouse_dy}, scroll: {e.scroll_x, e.scroll_y}}
        event.fingers.clear()
        count := int(e.num_touches)
        if count > 8 {
            count = 8
        }
        for i in 0..count {
            f := e.touches[i]
            event.fingers.push({id: u64(f.identifier), pos: {f.pos_x, f.pos_y}, changed: f.changed,
                stylus: f.stylus, eraser: f.eraser, pressure: f.pressure, tilt: f.tilt, orientation: f.orientation})
        }
        if event.kind == input.Kind.Resize {
            r[0].view = fit_view(r[0].config, {width: int(e.framebuffer_width), height: int(e.framebuffer_height)})
        }
        before := r[0].state.samples.len
        input.apply(*r[0].state, &event, r[0].view)
        r[0].event_fingers = event.fingers.take()
        if r[0].state.samples.len > before || event.kind == input.Kind.Unfocus {
            input_ready()
        }
        if event.kind == input.Kind.Suspend || event.kind == input.Kind.Iconify {
            notify_lifecycle(true)
        }
        else if event.kind == input.Kind.Resume || event.kind == input.Kind.Restore {
            notify_lifecycle(false)
        }
        if r[0].state.quit {
            allow := true
            if guard := r[0].config.can_close {
                allow = guard()
            }
            if allow {
                quit()
            }
            else {
                r[0].state.quit = false
                wnd.cancel_quit()
            }
        }
    }
}
