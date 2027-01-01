// One selected GPU executor; render.Driver dispatches once per frame.
package stream

import "std:embed"
import "std:build"
import "std:temp"
import "std:time"
import "std:strings"
import "system"
import "engine:internal/gfx"
import "engine:internal/render"
import "viewport"

when build.os == "linux" && (build.renderer == "gl" || build.renderer == "gl2" || build.renderer == "gles" || build.renderer == "gles2" || build.renderer == "native") {
    @c("lib", "EGL")
    @c("flag", "-DKG_ENABLE_EGL_STORAGE=1")
}
// The Linux fallback bridge is also compiled for noop. Its unopened context
// functions still require these symbols in debug and sanitizer builds.
when build.os == "linux" && build.renderer == "noop" {
    @c("lib", "EGL", "GL")
}
when build.os == "android" && (build.renderer == "gles" || build.renderer == "gles2" || build.renderer == "native") {
    @c("lib", "EGL")
    @c("flag", "-DKG_ENABLE_EGL_STORAGE=1")
}
when build.os == "windows" {
    @c("lib", "gdi32")
}
when build.renderer == "native" && (build.os == "linux" || build.os == "android") {
    when build.renderer_vulkan {
        import ks "./native_auto.h"
    } else {
        import ks "./native_gl_fallback.h"
    }
} else when build.renderer == "vulkan" {
    import ks "./native_vulkan.h"
} else when build.renderer == "webgpu" {
    import ks "./native_webgpu.h"
} else when build.renderer == "native" && build.os == "windows" {
    import ks "./native_windows.h"
} else when build.renderer == "metal" || build.renderer == "d3d11" || build.renderer == "d3d12" || (build.renderer == "native" && (build.os == "macos" || build.os == "ios")) {
    import ks "./native_portable.h"
} else when build.renderer == "gl2" || build.renderer == "gles2" || build.renderer == "webgl1" {
    import ks "./native_legacy.h"
} else when build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
    import ks "./native_gl_fallback.h"
} else {
    import ks "./native.h"
}

struct VertexLayout {
    pos: vec2
    uv: vec2
    color: u8[4]
}

struct Camera {
    view: vec4
}

struct Image {
    texture: gfx.Texture
    sampler: gfx.Sampler
    live: bool
    target: gfx.Target
    depth: gfx.Texture
    width, height: int
    initialized: bool
    linear, mipmaps: bool
}

fun empty_image() -> Image {
    return Image{
        texture: gfx.empty_texture(), sampler: gfx.empty_sampler(), target: gfx.empty_target(), depth: gfx.empty_texture()
    }
}

gpu: gfx.Device = gfx.empty_device()
images: list[Image]
available: list[int]
// Canvas always clamps texture coordinates. These four immutable filter/mipmap
// combinations belong to the device, so freeing an image cannot retire a sampler
// still referenced by another image or an in-flight frame.
shared_samplers: gfx.Sampler[4] = {gfx.empty_sampler(), gfx.empty_sampler(), gfx.empty_sampler(), gfx.empty_sampler()}
pipelines: gfx.Pipeline[8] = {gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline()}
vsync := true
profiling_on: bool
wait_ms: f32
submitted: bool
submission_serial: u64

pub fun submissions() -> u64 {
    return submission_serial
}
preferred: gfx.Backend
flight_frames: u32 = 2
pass_budget: u32 = 1
selection_initialized: bool = false

// Optional passes share this frame's flight slot and submit. The callbacks run
// once per frame; mesh draws still record directly into the selected backend.
pub struct Extension {
    pub uniform_bytes, instance_bytes, resources: u32
    // In addition to Canvas geometry. Each extension uploads its own
    // index range while the same flight slot is recording.
    pub index_bytes: u32
    pub open: fun(&gfx.Device) -> void or string
    pub close: fun(&gfx.Device)
    pub prepare: fun(&gfx.Device, &viewport.View) -> void or string
    pub before: fun(&gfx.Device, &viewport.View) -> void or string
    pub composite: fun(&gfx.Device, &viewport.View) -> void or string
    pub depth: (fun() -> bool)?
}

extra: Extension? = none
extra_open: bool
fx: Effects? = none
fx_open: bool
effect_pipelines: gfx.Pipeline[88] = {gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline()}
pending_targets: list[int]

// Canvas uploads one Camera and has no instance stream. Keep geometry capacities
// while avoiding general-purpose uniform/instance budgets in every flight slot.
pub fun frame_config(frames: u32 = 2) -> gfx.Config {
    c := gfx.config()
    c.frames = frames
    c.uniform_bytes = 256
    c.instance_bytes = 16
    return c
}

// Contexts and pipelines are created during open, never in draw.
pub fun driver(wait_vsync: bool = true, preference: &gfx.Backend = gfx.Backend.Auto, frames: u32 = 2, extension: &Extension? = none, effects: &Effects? = none, passes: u32 = 1) -> render.Driver {
    selection_initialized = false
    vsync = wait_vsync
    preferred = preference
    flight_frames = frames
    extra = extension
    fx = effects
    pass_budget = passes
    recovery: render.Recovery = {available: recoverable, switch_backend: recover}
    when build.renderer == "webgl2" {
        recovery.poll = context_health
    }
    return {
        preparation: render.Preparation{read: gfx.prepare}, recovery: recovery, open: start, close: stop, resize: resize, upload: upload, upload_chunk: upload_chunk, prepare_storage: prepare_storage, target: make_target, destroy: destroy, frame: frame, lost: lost, metrics: render.MetricsReader{read: metrics}, profiling: profiling
    }
}

fun context_health() -> void or string {
    when build.renderer == "webgl2" {
        unsafe {
            if ks.context_lost() != 0 {
                return fail "gfx: WebGL context lost"
            }
        }
    }
    return ok
}

fun start(s: &render.Surface) -> void or string {
    // Configure once per driver, never when reopening after a runtime failure:
    // the dispatcher's monotonic cursor makes a recovered backend stay selected.
    if !selection_initialized {
        gfx.select_chain(build.renderer_chain, preferred)?
        selection_initialized = true
    }
    failures: string = ""
    for {
        selected := gfx.selected_backend()
        switch failure in start_once(s) {
        case fail:

            if !strings.starts("{failure}", "gfx") {
                return fail failure
            }
            attempt := "{selected}: {failure}"
            if failures == "" {
                failures = attempt.clone()
            } else {
                failures = "{failures}; {attempt}"
            }
            stop()
            if !recoverable() || !recover() {
                return fail "gfx fallback exhausted: {failures}"
            }

        case ok:

            return ok
        }
    }

    return ok
}

fun recoverable() -> bool {
    return selection_initialized && gfx.can_fallback()
}

fun recover() -> bool {
    return selection_initialized && gfx.fallback()
}

fun start_once(s: &render.Surface) -> void or string {
    submission_serial = 0
    if pass_budget < 1 || pass_budget > 64 {
        return fail "stream.driver: passes 1..64"
    }
    if effect := fx {
        if effect.max_batches < 1 || effect.max_batches > 8192 || effect.resources > 4096 {
            return fail "stream.effects: неверный budget"
        }
    }
    when build.renderer == "gles" || build.renderer == "gles2" || build.renderer == "webgl1" || build.renderer == "webgl2" || build.os == "android" {
        es := 1
    } else {
        es := 0
    }
    unsafe {
        if ks.open(s.window, s.display, es, vsync ? 1 : 0, s.width, s.height) == 0 {
            return fail "gfx context: {string(ks.error())}"
        }
    }
    config := frame_config(flight_frames)
    if e := extra {
        config.uniform_bytes = config.uniform_bytes > e.uniform_bytes ? config.uniform_bytes : e.uniform_bytes
        config.instance_bytes = config.instance_bytes > e.instance_bytes ? config.instance_bytes : e.instance_bytes
        if e.index_bytes > 0xffffffff - config.index_bytes {
            return fail "stream: index ring is too large"
        }
        config.index_bytes += e.index_bytes
        config.resources = config.resources > e.resources ? config.resources : e.resources
    }
    config.uniform_bytes += (pass_budget - 1) * 256
    if effect := fx {
        config.uniform_bytes += effect.max_batches * 256
        config.resources += effect.resources
    }
    switch result_value in gfx.open(config) {
    case fail:
        failure := result_value

        unsafe {
            ks.close()
        }
        return fail failure

    case ok:
        gpu := result_value

        install(gpu)
        when build.renderer == "webgpu" || build.renderer == "metal" || build.renderer == "d3d11" || build.renderer == "d3d12" || (build.renderer == "native" && (build.os == "windows" || build.os == "macos" || build.os == "ios")) {
            unsafe {
                if ks.attach(gfx.native_handle(gpu)) == 0 {
                    e := "gfx surface: {string(ks.error())}"
                    stop()
                    return fail e
                }
            }
        }
        profiling(false)
        assert(size_of(render.Vertex) == size_of(VertexLayout))
        assert(offset_of(render.Vertex, rgba) == offset_of(VertexLayout, color))
        code := canvas_code()
        vertex, texture := (code.vertex).clone(), (code.texture).clone()
        sdf, sdf_multiply, sdf_light := (code.sdf).clone(), (code.sdf_multiply).clone(), (code.sdf_light).clone()
        attrs: list[gfx.Attr] = {{location: 0, components: 2, offset: u32(offset_of(VertexLayout, pos))}, {location: 1, components: 2, offset: u32(offset_of(VertexLayout, uv))}, {location: 2, components: 4, offset: u32(offset_of(VertexLayout, color)), format: gfx.AttributeFormat.UNorm8}}
        for material in 0..2 {
            for blend in 0..4 {
                options: gfx.PipelineOptions = {blend: blend == 0 ? gfx.Blend.Alpha : blend == 1 ? gfx.Blend.Add : blend == 2 ? gfx.Blend.Multiply : gfx.Blend.Light,
                    blocks: {{name: "Camera", slot: 0}}, bindings: {{name: "SPIRV_Cross_Combinedatlaslinear_sampler", texture_slot: 1, sampler_slot: 2}}}
                switch result_value_1 in gfx.pipeline(gpu, &vertex, material == 0 ? texture : blend == 2 ? sdf_multiply : blend == 3 ? sdf_light : sdf, u32(size_of(VertexLayout)), &attrs, &options) {
                case fail:
                    e := result_value_1

                    stop()
                    return fail e

                case ok:
                    p := result_value_1

                    pipelines[material * 4 + blend] = p
                }
            }
        }
        if effect := fx {
            fx_open = true
            switch failure in effect.open(gpu, effect.selection) {
            case fail:

                stop()
                return fail failure

            case ok:
            }
        }
        if e := extra {
            extra_open = true
            switch failure in e.open(gpu) {
            case fail:

                stop()
                return fail failure

            case ok:
            }
        }
        return ok
    }

    return ok
}

fun install(d: &gfx.Device) {
    gpu = d
    for i in 0..4 {
        shared_samplers[i] = gfx.empty_sampler()
    }
}

fun stop() {
    if fx_open {
        fx_open = false
        if effect := fx {
            effect.close(gpu)
        }
    }
    for pipeline in *effect_pipelines {
        pipeline = gfx.empty_pipeline()
    }
    pending_targets.clear()
    if extra_open {
        extra_open = false
        if e := extra {
            e.close(gpu)
        }
    }
    gfx.close(gpu)
    gpu = gfx.empty_device()
    for i in 0..4 {
        shared_samplers[i] = gfx.empty_sampler()
    }
    images.clear()
    available.clear()
    unsafe {
        ks.close()
    }
}

fun lost() {
    unsafe {
        ks.detach()
    }
}

fun resize(s: &render.Surface) -> void or string {
    unsafe {
        if ks.set_window(s.window) == 0 {
            return fail "gfx surface: {string(ks.error())}"
        }
        if ks.resize(s.width, s.height) == 0 {
            return fail "gfx resize: {string(ks.error())}"
        }
    }
    return ok
}

fun upload(w: int, h: int, pixels: &list[u8], linear: bool, format: &render.Format, mipmaps: bool) -> int or string {
    t := gfx.texture(gpu, u32(w), u32(h), format == render.Format.R8 ? gfx.Format.R8 : gfx.Format.RGBA8, pixels, mipmaps)?
    return remember_texture(t, w, h, linear, mipmaps)
}

fun prepare_storage(id, w, h: int, linear, mipmaps: bool) -> (int, bool) or string {
    if id < 0 || id > images.len || (id > 0 && !images[id - 1].live) {
        return fail "stream: missing storage reservation"
    }
    previous := id > 0 ? images[id - 1].texture : gfx.empty_texture()
    t, ready := gfx.prepare_storage(gpu, previous, u32(w), u32(h), mipmaps)?
    if id == 0 && t != gfx.empty_texture() {
        return ok (remember_texture(t, w, h, linear, mipmaps)?, ready)
    }
    return ok (id, ready)
}

fun upload_chunk(id, w, h: int, pixels: &list[u8], linear, mipmaps: bool, offset: int) -> int or string {
    if id < 0 || id > images.len || (id > 0 && !images[id - 1].live) {
        return fail "stream: missing upload destination"
    }
    previous := id > 0 ? images[id - 1].texture : gfx.empty_texture()
    t := gfx.texture_chunk(gpu, previous, u32(w), u32(h), mipmaps, offset, pixels)?
    if id > 0 {
        return ok id
    }
    return remember_texture(t, w, h, linear, mipmaps)
}

fun remember_texture(t: &gfx.Texture, w, h: int, linear, mipmaps: bool) -> int or string {
    filter := (linear ? 1 : 0) + (mipmaps ? 2 : 0)
    switch failure in prepare_samplers(mipmaps) {
    case fail:

        _ = gfx.free_texture(gpu, t)
        return fail failure

    case ok:
    }

    s := shared_samplers[filter]
    slot := available.pop() or images.len
    if slot == images.len {
        images.push(empty_image())
    }
    images[slot] = {texture: t, sampler: s, target: gfx.empty_target(), depth: gfx.empty_texture(), live: true, width: w, height: h, initialized: true, linear: linear, mipmaps: mipmaps}
    return ok slot + 1
}

fun destroy(id: int) {
    if id <= 0 || id > images.len || !images[id - 1].live {
        return
    }
    item := images[id - 1]
    if item.target != (gfx.empty_target()) {
        _ = gfx.free_target(gpu, item.target)
    }
    if item.depth != (gfx.empty_texture()) {
        _ = gfx.free_texture(gpu, item.depth)
    }
    _ = gfx.free_texture(gpu, item.texture)
    images[id - 1].live = false
    available.push(id - 1)
}

// Borrow a Canvas image for the current extension. The renderer retains
// ownership. Do not free the result, or sample the active render target.
pub fun borrow_texture(t: &render.Texture) -> gfx.Texture or string {
    id := system.driver_texture(t)?
    if id <= 0 || id > images.len || !images[id - 1].live {
        return fail "stream: текстура недоступна"
    }
    return ok images[id - 1].texture
}

// Render a secondary view into an existing Canvas target in Extension.before.
// Like borrow_texture, the result is a frame-local borrow. Canvas retains
// ownership of the framebuffer and both attachments. A texture id alone
// must not grant write access to an image of a different kind or extent.
pub fun borrow_target(t: &render.Target) -> gfx.Target or string {
    id := system.driver_texture(t.texture)?
    if id <= 0 || id > images.len {
        return fail "stream: недоступный холст"
    }
    entry := &images[id - 1]
    if !entry.live || entry.target == gfx.empty_target() || entry.width != t.width || entry.height != t.height ||
    (entry.depth != gfx.empty_texture()) != t.depth {
        return fail "stream: неверный холст"
    }
    return ok entry.target
}

// A LOAD/STORE marker between two targets has no color work. This is
// common for nested canvases on tile GPUs. Preserve world, clear and
// discard passes, and let begin_color_pass validate stale target handles.
fun empty_resume(draws: &list[render.Draw], index: int, pass: &render.Pass, defer_screen: bool) -> bool {
    if pass.load != render.Load.Load || pass.store != render.Store.Store || pass.skip_world || pass.world ||
    index + 1 == draws.len || draws[index + 1].pass == none {
        return false
    }
    id := draws[index].texture
    // Preserve the first implicit clear unless a subsequent target is
    // responsible for compositing the world before any screen draw.
    return (id == 0 && defer_screen) || (id > 0 && id <= images.len && images[id - 1].live && images[id - 1].target != gfx.empty_target())
}

fun captures_world(draws: &list[render.Draw]) -> bool {
    inside := false
    for index, d in &draws {
        if pass := d.pass {
            // end_target restores the screen with a LOAD. Look past that
            // marker only between offscreen passes, never past a screen draw.
            if empty_resume(draws, index, pass, inside) {
                continue
            }
            if d.texture <= 0 {
                return false
            }
            if pass.world {
                return true
            }
            inside = true
        } else if !inside {
            return false
        }
    }
    return false
}

fun frame(vertices: &list[render.Vertex], indices: &list[u16], draws: &list[render.Draw], view: &viewport.View, clear: &vec4) -> void or string {
    submitted = false
    wait_ms = 0
    skip_world := false
    if draws.len > 0 {
        if pass := draws[0].pass {
            skip_world = pass.skip_world
        }
    }
    if !skip_world {
        if extension := extra {
            extension.prepare(gpu, view)?
        }
    }
    // A rare large Canvas frame can exceed the fixed geometry ring even if
    // each individual batch is valid. Give only the oversized stream a separate
    // buffer, retired by the device after its last submission completes.
    capacity := frame_config(flight_frames)
    vertex_buffer, index_buffer := gfx.empty_buffer(), gfx.empty_buffer()
    defer {
        if vertex_buffer != gfx.empty_buffer() {
            _ = gfx.free_buffer(gpu, vertex_buffer)
        }
        if index_buffer != gfx.empty_buffer() {
            _ = gfx.free_buffer(gpu, index_buffer)
        }
    }
    if vertices.len > int(capacity.vertex_bytes) / size_of(render.Vertex) {
        vertex_buffer = gfx.buffer(gpu, gfx.Stream.Vertex, vertices)?
    }
    if indices.len > int(capacity.index_bytes) / size_of(u16) {
        index_buffer = gfx.buffer(gpu, gfx.Stream.Index, indices)?
    }
    ready := gfx.begin_frame(gpu)?
    if !ready {
        system.request_frame()
        return ok
    }
    defer gfx.cancel_frame(gpu)
    initialize_targets(draws)?
    if !skip_world {
        if extension := extra {
            extension.before(gpu, view)?
        }
    }
    vo := vertex_buffer == gfx.empty_buffer() ? gfx.upload(gpu, gfx.Stream.Vertex, vertices)? : u32(0)
    io := index_buffer == gfx.empty_buffer() ? gfx.upload(gpu, gfx.Stream.Index, indices)? : u32(0)
    camera := gfx.uniform(gpu, Camera{view: {view.width, view.height, 0, 0}})?
    state: PassState = {view: view, camera: camera, composited: skip_world}
    // A texture such as a live instrument panel can be drawn before the
    // first world capture. Retain the legacy order for ordinary screens.
    capture_pending := extra != none && !skip_world && captures_world(draws)
    if extra != none && !skip_world && !capture_pending {
        begin_color_pass(*state, none, 0, view, camera, clear)?
    }
    last_effect: render.Effect
    last_region: vec4
    last_texture := 0
    effect_range: gfx.Range
    effect_valid := false
    effect_count: u32
    for command_index, d in &draws {
        if pass := d.pass {
            // Avoid a framebuffer round trip to an empty parent pass.
            if empty_resume(draws, command_index, pass, state.screen_started || (capture_pending && !state.composited)) {
                continue
            }
            begin_color_pass(*state, pass, d.texture, view, camera, clear)?
            effect_valid = false
            continue
        }
        if !state.open {
            begin_color_pass(*state, none, 0, view, camera, clear)?
        }
        if d.texture <= 0 || d.texture > images.len || !images[d.texture - 1].live {
            return fail "gfx: текстура уже закрыта"
        }
        if d.texture == state.target && state.target > 0 {
            return fail "canvas: нельзя читать текущую render target"
        }
        image := images[d.texture - 1]
        sampler := image.sampler
        linear := image.linear
        if d.filter != render.Filter.Default {
            linear = d.filter == render.Filter.Linear
            filter_index := (linear ? 1 : 0) + (image.mipmaps ? 2 : 0)
            sampler = shared_samplers[filter_index]
            if sampler == (gfx.empty_sampler()) {
                return fail "gfx: sampler не подготовлен"
            }
        }
        pipeline := pipelines[int(d.material) * 4 + int(d.blend)]
        uniform := state.camera
        if d.effect.kind != render.EffectKind.None {
            index := int(d.effect.kind) * 8 + int(d.material) * 4 + int(d.blend)
            if d.effect.kind == render.EffectKind.Blur && linear {
                index = 80 + int(d.material) * 4 + int(d.blend)
            }
            pipeline = effect_pipelines[index]
            if pipeline == (gfx.empty_pipeline()) {
                return fail "gfx: эффект {d.effect.kind} не подготовлен при загрузке"
            }
            if !effect_valid || last_effect != d.effect || last_region != d.effect_region || last_texture != d.texture {
                provider := fx or return fail "gfx: нет effects provider"
                if effect_count >= provider.max_batches {
                    return fail "gfx: превышен uniform budget эффектов"
                }
                effect_count += 1
                effect_range = gfx.uniform(gpu, EffectBlock{view: {state.view.width, state.view.height, 0, 0}, parameters: {d.effect.amount, d.effect.seconds, d.effect.density, 0}, color: d.effect.color, region: d.effect_region, texel: {1 / f32(image.width), 1 / f32(image.height), f32(state.view.pixels_w), f32(state.view.pixels_h)}})?
                last_effect = d.effect
                last_region = d.effect_region
                last_texture = d.texture
                effect_valid = true
            }
            uniform = effect_range
        }
        cmd := gfx.empty_draw()
        cmd.pipeline = pipeline
        cmd.vertices = vertex_buffer
        cmd.indices = index_buffer
        cmd.vertex_offset = vo + u32(d.vertex_first * size_of(render.Vertex))
        cmd.index_offset = io + u32(d.first * 2)
        cmd.count = u32(d.count)
        cmd.vertex_count = u32(d.vertex_count)
        cmd.index_size = 2
        cmd.scissor = {i32(d.scissor[0]), i32(state.view.pixels_h - d.scissor[1] - d.scissor[3]), i32(d.scissor[2]), i32(d.scissor[3])}
        cmd.textures[1] = image.texture
        cmd.samplers[2] = sampler
        cmd.uniforms[0] = uniform
        gfx.draw(gpu, cmd)?
    }
    if state.open {
        gfx.end_pass(gpu)?
        state.open = false
    }
    if !state.screen_started {
        begin_color_pass(*state, none, 0, view, camera, clear)?
        gfx.end_pass(gpu)?
    }
    gfx.submit(gpu)?
    for slot in &pending_targets {
        if slot >= 0 && slot < images.len && images[slot].live {
            images[slot].initialized = true
        }
    }
    pending_targets.clear()
    submitted = true
    submission_serial += 1
    start := profiling_on ? time.now() : i64(0)
    unsafe {
        if ks.present() == 0 {
            return fail "gfx present: {string(ks.error())}"
        }
    }
    if profiling_on {
        wait_ms = f32(time.since(start) * 1000)
    }
    return ok
}

pub fun stats() -> gfx.Stats {
    return gfx.stats(gpu)
}

pub fun capture() {
    unsafe {
        ks.capture()
    }
}

pub fun pixel(x: int, y: int) -> u8[4]? {
    result: u8[4]
    unsafe {
        if ks.pixel(x, y, addr(result[0])) == 0 {
            return none
        }
    }
    return result
}

pub fun capture_write(path: &string) -> void or string {
    unsafe {
        if ks.capture_write(temp.cstr(path)) == 0 {
            return fail "снимок ещё не готов или файл не записался"
        }
    }
    return ok
}

fun profiling(on: bool) {
    profiling_on = on
    _ = gfx.profiling(gpu, on)
}

fun metrics() -> render.Metrics {
    s := gfx.stats(gpu)
    caps := gfx.caps(gpu)
    return {
        gpu_supported: caps.timestamp_queries, frame: s.frame, gpu_frame: s.gpu_frame, gpu_ns: s.gpu_ns, draws: submitted ? s.draw_calls : 0, state_changes: submitted ? s.state_changes : 0, upload_bytes: submitted ? s.upload_bytes : 0,
        wait_ms: wait_ms, busy_frames: s.busy_frames, submitted: submitted,
        arena_used: s.arena_used, arena_reserved: s.arena_reserved, arena_peak: s.arena_peak, arena_growths: s.arena_growths,
        completed_frame: s.completed_frame, in_flight: s.in_flight, frame_slots: s.frame_slots
    }
}
