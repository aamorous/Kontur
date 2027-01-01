// Fixed pools + a frame command stream. A bundled backend is chosen at startup;
// draw records POD commands and submit calls its executor once for the frame.
package gfx

import kg "./native.h"
import "std:temp"
import "std:build"
import "std:strings"

when (build.os == "linux" || build.os == "android") && (build.renderer == "gl" || build.renderer == "gles" || build.renderer == "native") {
    import storage "./storage.h"
}

// Native graphics dependencies belong to the backend, including audio-free GUIs.
when build.os == "linux" && (build.renderer == "gl" || build.renderer == "gl2" || build.renderer == "native") {
    @c("lib", "GL")
}
when build.os == "linux" && (build.renderer == "gles" || build.renderer == "gles2") {
    @c("lib", "GLESv2")
}
when build.os == "android" && (build.renderer == "gles" || build.renderer == "native") {
    @c("lib", "GLESv3")
}
when build.os == "android" && build.renderer == "gles2" {
    @c("lib", "GLESv2")
}
when build.os == "web" && build.renderer == "webgl2" {
    @c("flag", "-sMAX_WEBGL_VERSION=2")
}
when build.os == "windows" && (build.renderer == "gl" || build.renderer == "gl2" || build.renderer == "native") {
    @c("lib", "opengl32")
}
when build.os == "windows" && (build.renderer == "native" || build.renderer == "d3d11") {
    @c("lib", "d3d11")
}
// D3D12 itself is loaded at runtime so native can fall back on older drivers.
when build.os == "windows" && (build.renderer == "native" || build.renderer == "d3d11" || build.renderer == "d3d12") {
    @c("lib", "dxgi", "dxguid")
}
when build.renderer == "vulkan" || (build.renderer == "native" && build.renderer_vulkan && (build.os == "linux" || build.os == "android")) {
    import "std:embed"
    @c("include", "../../../vendor/vulkan/include")
}

when build.renderer == "noop" {
    import "./noop.c"
} else when build.renderer == "gl2" {
    import "./gl2.c"
} else when build.renderer == "gles2" || build.renderer == "webgl1" {
    import "./gles2.c"
} else when build.renderer == "gl" {
    import "./gl_dispatch.c"
    import "./gl2_dispatch.c"
    import choose "./selection.h"
    import "./dispatch_gl_only.c"
} else when build.renderer == "gles" || build.renderer == "webgl2" {
    import "./gles_dispatch.c"
    import "./gles2_dispatch.c"
    import choose "./selection.h"
    import "./dispatch_gles_only.c"
} else when build.renderer == "vulkan" {
    @c("flag", "-DKG_VK_DYNAMIC=1")
    import "./vulkan.c"
} else when build.renderer == "metal" || (build.renderer == "native" && (build.os == "macos" || build.os == "ios")) {
    import "./metal.m"
} else when build.renderer == "d3d12" {
    import "./d3d12.c"
} else when build.renderer == "d3d11" {
    import "./d3d11.c"
} else when build.renderer == "webgpu" {
    import web "./webgpu.h"
    import "./webgpu.c"
} else when build.renderer == "native" && build.os == "windows" {
    import "./d3d12_dispatch.c"
    import "./d3d11_dispatch.c"
    import "./gl_dispatch.c"
    import "./gl2_dispatch.c"
    import choose "./selection.h"
    import "./dispatch_windows.c"
} else when build.renderer == "native" {
    when build.os == "android" {
        import "./gles_dispatch.c"
        import "./gles2_dispatch.c"
    } else {
        import "./gl_dispatch.c"
        import "./gl2_dispatch.c"
    }
    import choose "./selection.h"
    when build.renderer_vulkan {
        import "./vulkan_dispatch.c"
        import "./dispatch.c"
    } else when build.os == "android" {
        import "./dispatch_gles_only.c"
    } else {
        import "./dispatch_gl_only.c"
    }
} else {
    renderer_must_be_gl_gl2_gles_gles2_webgl1_webgl2_vulkan_metal_d3d11_d3d12_webgpu_or_noop: UnsupportedRenderer
}

pub enum Backend {
    Auto
    OpenGL
    Vulkan
    Metal
    D3D11
    WebGPU
    D3D12
    OpenGL2
}

fun renderer_included(name: &string) -> bool {
    switch name {
    case "gl":
        return build.renderer_gl
    case "gl2":
        return build.renderer_gl2
    case "gles":
        return build.renderer_gles
    case "gles2":
        return build.renderer_gles2
    case "vulkan":
        return build.renderer_vulkan
    case "d3d11":
        return build.renderer_d3d11
    case "d3d12":
        return build.renderer_d3d12
    case "metal":
        return build.renderer_metal
    case "webgl1":
        return build.renderer_webgl1
    case "webgl2":
        return build.renderer_webgl2
    case "webgpu":
        return build.renderer_webgpu
    case "noop":
        return build.renderer_noop
    }
    return false
}

// Configure once per driver session. Device close/reopen never rewinds the chain.
pub fun select_chain(chain: &string, preference: &Backend = Backend.Auto) -> void or string {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        selected := chain.clone()
        if preference == Backend.OpenGL || preference == Backend.OpenGL2 {
            when build.renderer == "webgl2" {
                modern, legacy := "webgl2", "webgl1"
            } else when build.os == "android" || build.renderer == "gles" {
                modern, legacy := "gles", "gles2"
            } else {
                modern, legacy := "gl", "gl2"
            }
            selected = ""
            if preference == Backend.OpenGL && renderer_included(modern) {
                selected = modern.clone()
            }
            if renderer_included(legacy) {
                if selected == "" {
                    selected = legacy.clone()
                } else {
                    selected = "{selected},{legacy}"
                }
            }
        } else if preference != Backend.Auto {
            selected = preference == Backend.Vulkan ? "vulkan" : preference == Backend.D3D11 ? "d3d11" : preference == Backend.D3D12 ? "d3d12" : ""
        }
        if selected == "" {
            return fail "gfx: requested renderer is not included in this build"
        }
        for name in &strings.split(&selected, ",") {
            if !renderer_included(name) {
                return fail "gfx: renderer {name} is not included in this build"
            }
        }
        unsafe {
            ok := choose.kg_set_backend_chain(temp.cstr(selected))
            if ok == 0 {
                return fail "gfx: invalid or unavailable renderer chain {chain}"
            }
        }
        return ok
    } else {
        return select_renderer(preference)
    }

    return ok
}

pub fun can_fallback() -> bool {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        unsafe {
            return choose.kg_can_next_backend() != 0
        }
    } else {
        return false
    }
}

pub fun fallback() -> bool {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        unsafe {
            return choose.kg_next_backend() != 0
        }
    } else {
        return false
    }
}

pub fun selected_backend() -> Backend {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        unsafe {
            return Backend(choose.kg_current_backend())
        }
    } else {
        return legacy_gl() ? Backend.OpenGL2 : backend()
    }
}

// false means the asynchronous browser adapter is still being prepared.
pub fun prepare() -> bool or string {
    when build.renderer == "webgpu" {
        unsafe {
            status := web.kg_webgpu_prepare()
            if status < 0 {
                return fail last_error({})
            }
            return ok status == 1
        }
    } else {
        return ok true
    }
}

pub fun select_renderer(choice: &Backend) -> void or string {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        return select_chain(build.renderer_chain, choice)
    } else {
        if choice != Backend.Auto && choice != backend() && choice != selected_backend() {
            return fail "запрошенный renderer не включён в эту сборку"
        }
    }
    return ok
}

// Version is selected only while opening; shader factories query it once.
pub fun legacy_gl() -> bool {
    when build.renderer == "gl2" || build.renderer == "gles2" || build.renderer == "webgl1" {
        return true
    } else when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        unsafe {
            return choose.kg_legacy_gl() != 0
        }
    } else {
        return false
    }
}

pub fun can_fallback_gl() -> bool {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        unsafe {
            return choose.kg_can_legacy_gl() != 0
        }
    } else {
        return false
    }
}

pub fun fallback_gl() -> bool {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        unsafe {
            return choose.kg_use_legacy_gl() != 0
        }
    } else {
        return false
    }
}

pub fun backend() -> Backend {
    when build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows") {
        unsafe {
            return Backend(choose.kg_backend())
        }
    } else when build.renderer == "vulkan" {
        return Backend.Vulkan
    } else when build.renderer == "metal" || (build.renderer == "native" && (build.os == "macos" || build.os == "ios")) {
        return Backend.Metal
    } else when build.renderer == "d3d11" {
        return Backend.D3D11
    } else when build.renderer == "d3d12" {
        return Backend.D3D12
    } else when build.renderer == "webgpu" {
        return Backend.WebGPU
    } else {
        return Backend.OpenGL
    }
}

pub struct Device {
    id: u64
}

// Opaque generation-checked token for C surface adapters, never a pointer.
pub fun native_handle(d: &Device) -> u64 {
    return d.id
}

pub struct Buffer {
    id: u64
}

pub struct Texture {
    id: u64
    mipmapped: bool
}

// Stable pool handle key for caller-side batching; it is never a GPU pointer.
pub fun texture_key(texture: &Texture) -> u64 {
    return texture.id
}

// A complete generated mip chain can be sampled on all backends.
pub fun texture_mipmapped(texture: &Texture) -> bool = texture.mipmapped

pub struct Sampler {
    id: u64
}

pub struct Pipeline {
    id: u64
}

pub struct Target {
    id: u64
}

// Closed handles can be stored before open/create and compared without exposing IDs.
pub fun empty_device() -> Device {
    return {}
}

pub fun empty_buffer() -> Buffer {
    return {}
}

pub fun empty_texture() -> Texture {
    return {}
}

pub fun empty_sampler() -> Sampler {
    return {}
}

pub fun empty_pipeline() -> Pipeline {
    return {}
}

pub fun empty_target() -> Target {
    return {}
}

pub enum Stream {
    Vertex
    Index
    Uniform
    Instance
}

pub enum Format {
    RGBA8
    R8
    SRGBA8
    Depth16
    ASTC4
    ASTC6
    ASTC8
    ETC2RGBA
    BC3
    BC7
    Depth24 // Depth attachment, without initial pixels or mipmaps.
}

pub enum AttributeFormat {
    Float
    Half
    UNorm8
    UInt32
}

pub enum Load {
    Load
    Clear
    DontCare
}

pub enum Store {
    Store
    Discard
}

pub enum Blend {
    Opaque
    Alpha
    Add
    Multiply
    Light
}

pub struct Config {
    pub frames, resources, commands: u32
    pub vertex_bytes, index_bytes, uniform_bytes, instance_bytes: u32
}

pub fun config() -> Config {
    return {
        frames: 3, resources: 256, commands: 4096, vertex_bytes: 4 * 1024 * 1024, index_bytes: 1024 * 1024, uniform_bytes: 256 * 1024, instance_bytes: 1024 * 1024
    }
}

pub struct Attr {
    pub location, components, offset: u32
    pub format: AttributeFormat
    pub instance: bool
}

pub struct Block {
    pub name: string
    pub slot: u32
}

pub struct Binding {
    pub name: string
    pub texture_slot, sampler_slot: u32
}

pub enum Cull {
    None
    Back
    Front
}

pub struct PipelineOptions {
    pub instance_stride: u32
    pub blocks: list[Block]
    pub bindings: list[Binding]
    pub blend: Blend
    pub cull: Cull
    pub depth_test, depth_write: bool
}

pub struct Pass {
    pub target: Target
    pub width, height: u32
    pub color_load, depth_load: Load
    pub color_store, depth_store: Store
    pub color: vec4
    pub depth: f32
}

pub struct Range {
    pub offset, size: u32
}

pub struct Draw {
    pub pipeline: Pipeline
    pub vertices, indices, instances: Buffer
    pub textures: Texture[8]
    pub samplers: Sampler[8]
    pub vertex_offset, index_offset, instance_offset: u32
    pub count, vertex_count, instance_count, index_size: u32
    pub uniforms: Range[4]
    pub scissor: i32[4]
    pub sort_key: u64
    pub reorderable: bool
    // Opt in only when the shader ignores vertex, instance, base and
    // draw IDs. Reorderable indexed ranges may share one native call.
    pub independent_ids: bool
}

pub struct Stats {
    pub frame, draw_calls, state_changes, upload_bytes, gpu_frame: u64
    pub gpu_ns: i64
    pub busy_frames, uniform_alignment, pipeline_cache_hits: u32
    pub arena_used, arena_reserved, arena_peak, arena_growths, completed_frame: u64
    pub in_flight, frame_slots: u32
    // All accepted triangle lists since begin_frame, including instancing,
    // UI, depth, shadows, reflections and post-processing.
    pub triangles: u64
}

fun last_error(d: &Device) -> string {
    unsafe {
        return "gfx: {string(kg.error(d.id))}"
    }
}

pub fun open(c: &Config) -> Device or string {
    unsafe {
        id := kg.open({frames: c.frames, resources: c.resources, commands: c.commands, vertex_bytes: c.vertex_bytes, index_bytes: c.index_bytes, uniform_bytes: c.uniform_bytes, instance_bytes: c.instance_bytes})
        d: Device = {id: id}
        if id == 0 {
            return fail last_error(d)
        }
        return ok d
    }
}

pub fun close(d: &Device) {
    unsafe {
        kg.close(d.id)
    }
}

pub fun stats(d: &Device) -> Stats {
    unsafe {
        s := kg.get_stats(d.id)
        return {frame: s.frame, draw_calls: s.draw_calls, state_changes: s.state_changes, upload_bytes: s.upload_bytes, gpu_ns: s.gpu_ns, gpu_frame: s.gpu_frame, busy_frames: s.busy_frames, uniform_alignment: s.uniform_alignment, pipeline_cache_hits: s.pipeline_cache_hits,
            arena_used: s.arena_used, arena_reserved: s.arena_reserved, arena_peak: s.arena_peak, arena_growths: s.arena_growths, completed_frame: s.completed_frame, in_flight: s.in_flight, frame_slots: s.frame_slots, triangles: s.triangles}
    }
}

pub fun buffer[T](d: &Device, kind: &Stream, values: &list[T]) -> Buffer or string {
    unsafe {
        id := kg.buffer(d.id, u32(kind), ptr[T](values), values.len * size_of(T))
        if id == 0 {
            return fail last_error(d)
        }
        return ok {id: id}
    }
}

// Mutable vertex storage. Updates are byte ranges and preserve size/handles.
pub fun dynamic_buffer[T](d: &Device, values: &list[T]) -> Buffer or string {
    if values.len == 0 || values.len > 2147483647 / size_of(T) {
        return fail "gfx: invalid dynamic vertex buffer size"
    }
    unsafe {
        id := kg.dynamic_buffer(d.id, ptr[T](values), u32(values.len * size_of(T)))
        if id == 0 {
            return fail last_error(d)
        }
        return ok {id: id}
    }
}

pub fun write_buffer[T](d: &Device, buffer: &Buffer, offset: u32, values: &list[T]) -> void or string {
    if values.len > 2147483647 / size_of(T) {
        return fail "gfx: dynamic vertex write is too large"
    }
    unsafe {
        if kg.write_buffer(d.id, buffer.id, offset, ptr[T](values), u32(values.len * size_of(T))) == 0 {
            return fail last_error(d)
        }
    }
    return ok
}

pub fun texture(d: &Device, w: u32, h: u32, format: &Format, pixels: &list[u8], mipmaps: bool = false) -> Texture or string {
    unsafe {
        id := kg.texture(d.id, w, h, u32(format), ptr[u8](pixels), pixels.len, mipmaps ? 1 : 0)
        if id == 0 {
            return fail last_error(d)
        }
        return ok {id: id, mipmapped: mipmaps}
    }
}

// Submit contiguous RGBA8 pixels before begin_frame. Start with an empty
// handle, then pass the same handle and the next byte offset. Mip levels run
// from largest to 1x1. An incomplete handle can only be continued or freed.
pub fun texture_chunk(d: &Device, previous: &Texture, w: u32, h: u32, mipmaps: bool, offset: int, pixels: &list[u8]) -> Texture or string {
    if offset < 0 || offset > 2147483647 || pixels.len > 2147483647 - offset {
        return fail "gfx: texture upload too large"
    }
    unsafe {
        id := kg.texture_chunk(d.id, previous.id, w, h, mipmaps ? 1 : 0, u32(offset), ptr[u8](pixels), u32(pixels.len))
        if id == 0 {
            return fail last_error(d)
        }
        return ok {id: id, mipmapped: mipmaps}
    }
}

// Optional storage reservation for a future chunk at offset zero. The caller
// must free any nonempty handle even if the transfer is canceled while waiting.
pub fun prepare_storage(d: &Device, previous: &Texture, w, h: u32, mipmaps: bool) -> (Texture, bool) or string {
    when (build.os == "linux" || build.os == "android") && (build.renderer == "gl" || build.renderer == "gles" || build.renderer == "native") {
        if selected_backend() == Backend.OpenGL {
            unsafe {
                ready: i32
                id := storage.kg_gl_prepare_storage(d.id, previous.id, w, h, mipmaps ? 1 : 0, addr(ready))
                if ready < 0 {
                    return fail last_error(d)
                }
                if id != 0 {
                    return ok (Texture{id: id, mipmapped: mipmaps}, ready > 0)
                }
            }
        }
    }
    return ok (empty_texture(), true)
}

pub fun sampler(d: &Device, linear: bool = true, repeat: bool = false, mipmaps: bool = false) -> Sampler or string {
    unsafe {
        id := kg.sampler(d.id, linear ? 1 : 0, repeat ? 1 : 0, mipmaps ? 1 : 0)
        if id == 0 {
            return fail last_error(d)
        }
        return ok {id: id}
    }
}

pub fun pipeline(d: &Device, vertex: &string, fragment: &string, stride: u32, attrs: &list[Attr], options: &PipelineOptions = {}) -> Pipeline or string {
    if attrs.len > 16 || options.blocks.len > 4 || options.bindings.len > 8 {
        return fail "gfx: слишком много полей или привязок pipeline"
    }
    unsafe {
        desc: kg.pipeline_desc = {vertex: ptr[u8](vertex), fragment: ptr[u8](fragment), vertex_len: u32(vertex.len), fragment_len: u32(fragment.len), stride: stride, instance_stride: options.instance_stride, attr_count: u32(attrs.len), block_count: u32(options.blocks.len), binding_count: u32(options.bindings.len), blend: u32(options.blend), cull: u32(options.cull), depth_test: options.depth_test ? 1 : 0, depth_write: options.depth_write ? 1 : 0}
        for i, a in &attrs {
            desc.attrs[i] = {location: a.location, components: a.components, format: u32(a.format), offset: a.offset, instance: a.instance ? 1 : 0}
        }
        for i, b in &options.blocks {
            desc.blocks[i] = {name: temp.cstr(b.name), slot: b.slot}
        }
        for i, b in &options.bindings {
            desc.bindings[i] = {name: temp.cstr(b.name), texture_slot: b.texture_slot, sampler_slot: b.sampler_slot}
        }
        id := kg.pipeline(d.id, addr(desc))
        if id == 0 {
            return fail last_error(d)
        }
        return ok {id: id}
    }
}

pub fun target(d: &Device, color: &Texture, depth: &Texture = {}) -> Target or string {
    unsafe {
        id := kg.target(d.id, color.id, depth.id)
        if id == 0 {
            return fail last_error(d)
        }
        return ok {id: id}
    }
}

fun free_resource(d: &Device, id: u64) -> void or string {
    unsafe {
        if kg.destroy(d.id, id) == 0 {
            return fail last_error(d)
        }
    }
    return ok
}

pub fun free_buffer(d: &Device, b: &Buffer) -> void or string {
    return free_resource(d, b.id)
}

// Free all targets referencing this attachment first. Native objects remain
// retained until their GPU work completes; freeing never waits for that work.
pub fun free_texture(d: &Device, t: &Texture) -> void or string {
    return free_resource(d, t.id)
}

pub fun free_sampler(d: &Device, s: &Sampler) -> void or string {
    return free_resource(d, s.id)
}

pub fun free_pipeline(d: &Device, p: &Pipeline) -> void or string {
    return free_resource(d, p.id)
}

pub fun free_target(d: &Device, t: &Target) -> void or string {
    return free_resource(d, t.id)
}

// false means all slots are still in flight. Skip/reschedule; the CPU never waits here.
pub fun begin_frame(d: &Device) -> bool or string {
    unsafe {
        status := kg.begin_frame(d.id)
        if status < 0 {
            return fail last_error(d)
        }
        return ok status == 1
    }
}

pub fun upload[T](d: &Device, kind: &Stream, values: &list[T]) -> u32 or string {
    unsafe {
        offset := kg.upload(d.id, u32(kind), ptr[T](values), values.len * size_of(T))
        if offset == 0xffffffff {
            return fail last_error(d)
        }
        return ok u32(offset)
    }
}

pub fun begin_pass(d: &Device, p: &Pass) -> void or string {
    unsafe {
        desc: kg.pass = {target: p.target.id, width: p.width, height: p.height, color_load: u32(p.color_load), color_store: u32(p.color_store), depth_load: u32(p.depth_load), depth_store: u32(p.depth_store), color: {p.color.x, p.color.y, p.color.z, p.color.w}, depth: p.depth}
        if kg.begin_pass(d.id, addr(desc)) == 0 {
            return fail last_error(d)
        }
    }
    return ok
}

file fun encoded_draw(draw: &Draw) -> kg.draw {
    unsafe {
        desc: kg.draw = {pipeline: draw.pipeline.id, vertices: draw.vertices.id, indices: draw.indices.id, instances: draw.instances.id, vertex_offset: draw.vertex_offset, index_offset: draw.index_offset, instance_offset: draw.instance_offset, count: draw.count, vertex_count: draw.vertex_count, instance_count: draw.instance_count, index_size: draw.index_size, scissor: {draw.scissor[0], draw.scissor[1], draw.scissor[2], draw.scissor[3]}, sort_key: draw.sort_key, reorderable: draw.reorderable ? 1 : 0, independent_ids: draw.independent_ids ? 1 : 0}
        for i in 0..8 {
            desc.textures[i] = draw.textures[i].id
            desc.samplers[i] = draw.samplers[i].id
        }
        for i in 0..4 {
            desc.uniform_offsets[i] = draw.uniforms[i].offset
            desc.uniform_sizes[i] = draw.uniforms[i].size
        }
        return desc
    }
}

pub fun draw(d: &Device, draw: &Draw) -> void or string {
    unsafe {
        desc := encoded_draw(draw)
        if kg.draw_command(d.id, addr(desc)) == 0 {
            return fail last_error(d)
        }
    }
    return ok
}

// Storage setup is reachable only for programs opting into static meshlets.
// The native bridge always receives this compiler-checked, fixed ABI kernel.
pub struct MeshletBounds {
    pub center, extent: vec4
}

pub struct ClipPlanes {
    pub plane, reach: vec4[6]
}

pub fun prepare_meshlets(d: &Device, indices: &Buffer, stride, step: u32, bounds: &list[MeshletBounds]) -> bool {
    when build.renderer == "vulkan" || (build.renderer == "native" && build.renderer_vulkan && (build.os == "linux" || build.os == "android")) {
        if backend() != Backend.Vulkan || bounds.len == 0 || bounds.len > 65535 || size_of(MeshletBounds) != 32 || size_of(ClipPlanes) != 192 {
            return false
        }
        shader := embed.program("../../../assets/shaders/model/visibility.k", name: "visible", target: "spirv", uniform: ClipPlanes)
        unsafe {
            return kg.vk_meshlets(d.id, indices.id, stride, step, ptr[MeshletBounds](bounds), u32(bounds.len),
                ptr[u8](shader.compute), u32(shader.compute.len)) != 0
        }
    }
    return false
}

pub fun draw_meshlets(d: &Device, draw: &Draw, clip: &ClipPlanes) -> bool or string {
    when build.renderer == "vulkan" || (build.renderer == "native" && build.renderer_vulkan && (build.os == "linux" || build.os == "android")) {
        if backend() == Backend.Vulkan {
            unsafe {
                desc := encoded_draw(draw)
                planes := clip
                result := kg.vk_draw_meshlets(d.id, addr(desc), addr(planes), u32(size_of(ClipPlanes)))
                if result == 0 {
                    return fail last_error(d)
                }
                return ok result > 0
            }
        }
    }
    return ok false
}

pub fun end_pass(d: &Device) -> void or string {
    unsafe {
        if kg.end_pass(d.id) == 0 {
            return fail last_error(d)
        }
    }
    return ok
}

pub fun submit(d: &Device) -> void or string {
    unsafe {
        if kg.submit(d.id) == 0 {
            return fail last_error(d)
        }
    }
    return ok
}

// Upload one uniform value from the stack: no temporary list or arena allocation.
pub fun uniform[T](d: &Device, value: &T) -> Range or string {
    copy := value
    unsafe {
        offset := kg.upload(d.id, u32(Stream.Uniform), addr(copy), size_of(T))
        if offset == 0xffffffff {
            return fail last_error(d)
        }
        return ok {offset: u32(offset), size: u32(size_of(T))}
    }
}

pub fun cancel_frame(d: &Device) {
    unsafe {
        kg.cancel_frame(d.id)
    }
}

pub struct Caps {
    pub render_target_y_up, timestamp_queries, program_binary: bool
    pub compressed_formats, max_texture_size: u32
}

pub fun caps(d: &Device) -> Caps {
    unsafe {
        c := kg.get_caps(d.id)
        return {render_target_y_up: c.render_target_y_up != 0, timestamp_queries: c.timestamp_queries != 0, program_binary: c.program_binary != 0, compressed_formats: c.compressed_formats, max_texture_size: c.max_texture_size}
    }
}

pub fun compressed_texture(d: &Device, w: u32, h: u32, format: &Format, pixels: &list[u8], levels: u32 = 1) -> Texture or string {
    unsafe {
        id := kg.compressed_texture(d.id, w, h, u32(format), ptr[u8](pixels), pixels.len, levels)
        if id == 0 {
            return fail last_error(d)
        }
        return ok {id: id}
    }
}

// A renderer that needs asynchronous timestamps should retain its own
// subscription. Toggling the developer overlay cannot cancel that request.
pub fun timing(d: &Device, acquire: bool) -> bool {
    unsafe {
        return kg.set_profiling(d.id, acquire ? 2 : -2) != 0
    }
}

pub fun profiling(d: &Device, enabled: bool) -> void or string {
    unsafe {
        if kg.set_profiling(d.id, enabled ? 1 : 0) == 0 {
            return fail "менять GPU profiling можно только между кадрами"
        }
    }
    return ok
}
