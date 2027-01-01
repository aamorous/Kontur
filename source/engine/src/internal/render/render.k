// Common renderer interface for triangles, textures, blending and scissor rectangles.
// Higher-level packages remain independent of the graphics API.
package render

import "std:math"
import "viewport"
import "texmip"

pub struct Texture {
    pub index, generation, owner: int
}

pub enum Blend {
    Alpha
    Add
    Multiply
    Light // destination.rgb *= 1 + source.rgb; destination alpha is preserved
}

pub enum Filter {
    Default
    Nearest
    Linear
}

pub enum Material {
    Texture
    DistanceField
}

pub enum Format {
    RGBA8
    R8
}

pub struct Vertex {
    pub pos: vec2
    pub uv: vec2
    pub rgba: u32
}

// RGBA8 in memory on our little-endian mobile/wasm/native targets. UV stays f32
// so atlases and large textures do not lose coordinate precision.
pub fun rgba8(color: &vec4) -> u32 {
    r := u32(math.clamp(color.x, f32(0), f32(1)) * 255 + 0.5)
    g := u32(math.clamp(color.y, f32(0), f32(1)) * 255 + 0.5)
    b := u32(math.clamp(color.z, f32(0), f32(1)) * 255 + 0.5)
    a := u32(math.clamp(color.w, f32(0), f32(1)) * 255 + 0.5)
    return r | (g << 8) | (b << 16) | (a << 24)
}

pub struct Batch {
    pub filter: Filter
    pub pass: Pass?
    pub effect: Effect
    pub effect_region: vec4
    pub first, count: int
    pub vertex_first, vertex_count: int
    pub texture: Texture
    pub blend: Blend
    pub material: Material
    pub clipped: bool
    pub clip: viewport.Rect
}

pub struct Surface {
    pub window, display: ptr[void]
    pub width, height: int
}

pub struct Draw {
    pub filter: Filter
    pub pass: Pass?
    pub effect: Effect
    pub effect_region: vec4
    pub first, count: int
    pub vertex_first, vertex_count: int
    pub texture: int
    pub blend: Blend
    pub material: Material
    pub scissor: int[4]
}

pub struct Driver {
    // Browser adapters may need several event-loop ticks before opening.
    pub preparation: Preparation?
    // Called only after a graphics failure; old resources close before select.
    pub recovery: Recovery?
    // Called once per frame, never per draw. Absent on older/custom backends.
    pub metrics: MetricsReader?
    pub profiling: fun(bool)?
    pub lost: fun()?
    pub open: fun(&Surface) -> void or string
    pub close: fun()
    pub resize: fun(&Surface) -> void or string
    pub target: (fun(int, int, bool, bool) -> (int, bool) or string)?
    pub upload: fun(int, int, &list[u8], bool, &Format, bool) -> int or string
    pub destroy: fun(int)
    pub frame: fun(&list[Vertex], &list[u16], &list[Draw], &viewport.View, &vec4) -> void or string
    // First chunk allocates a texture. Continuations write into the same id.
    pub upload_chunk: (fun(int, int, int, &list[u8], bool, bool, int) -> int or string)?
    pub prepare_storage: (fun(int, int, int, bool, bool) -> (int, bool) or string)?
}

pub struct Preparation {
    pub read: fun() -> bool or string
}

pub struct Recovery {
    pub available: fun() -> bool
    pub switch_backend: fun() -> bool
    pub poll: (fun() -> void or string)? // Detect browser context loss even when an event-driven app is idle.
}

pub struct MetricsReader {
    pub read: fun() -> Metrics
}

pub struct Metrics {
    pub frame, gpu_frame, draws, state_changes, upload_bytes: u64
    pub gpu_ns: i64
    pub wait_ms: f32
    pub busy_frames: u32
    pub submitted, gpu_supported: bool
    pub arena_used, arena_reserved, arena_peak, arena_growths, completed_frame: u64
    pub in_flight, frame_slots: u32
}

pub struct Stats {
    pub vertices, indices, draws, upload_bytes: int
}

struct Slot {
    id, generation: int
    alive: bool
    target, depth: bool
    width, height: int
    next_byte: int
    linear, mipmaps, preparing: bool
}

pub struct Renderer {
    pub stats: Stats
    driver: Driver
    slots: list[Slot]
    available: list[int]
    draws: list[Draw]
    draw_bounds: list[DrawBounds]
    draw_links: list[CompactLink]
    compact_draws: list[Draw]
    compact_indices: list[u16]
    owner: int
    ready: bool
}

next_owner := 0

// A closed renderer owns no backend resources and can be replaced by open().
pub fun empty_renderer() -> Renderer {
    return {}
}

pub fun open(driver: &Driver, surface: &Surface) -> Renderer or string {
    r: Renderer = {driver: driver}
    driver.open(surface)?
    white: list[u8] = {255, 255, 255, 255}
    switch result_value in driver.upload(1, 1, &white, false, Format.RGBA8, false) {
    case fail:
        e := result_value

        driver.close()
        return fail e

    case ok:
        id := result_value

        next_owner += 1
        r.owner = next_owner
        r.ready = true
        r.slots.push({id: id, generation: 1, alive: true})
        return ok r
    }
}

pub fun texture(r: *Renderer, width: int, height: int, pixels: &list[u8], linear: bool = true, mipmaps: bool = false) -> Texture or string {
    return create_texture(*r, width, height, pixels, linear, Format.RGBA8, mipmaps)
}

pub fun texture_r8(r: *Renderer, width: int, height: int, pixels: &list[u8], linear: bool = true, mipmaps: bool = false) -> Texture or string {
    return create_texture(*r, width, height, pixels, linear, Format.R8, mipmaps)
}

// Replace only after a successful upload. Public handles keep their identity;
// the backend retires the old GPU object using its normal frame lifetime.
pub fun texture_update(r: *Renderer, t: &Texture, width: int, height: int, pixels: &list[u8], linear: bool = true, mipmaps: bool = false, format: &Format = Format.RGBA8) -> void or string {
    if (t == Texture{}) {
        return fail "белая текстура принадлежит движку"
    }
    previous := resolve(r, t)?
    if r.slots[t.index].target {
        return fail "render.texture_update: canvas обновляется через pass"
    }
    channels := format == Format.R8 ? 1 : 4
    if width <= 0 || height <= 0 || width > 16384 || height > 16384 || pixels.len != width * height * channels {
        return fail "неверный размер текстуры {format}"
    }
    replacement := r.driver.upload(width, height, pixels, linear, format, mipmaps)?
    r.slots[t.index].id = replacement
    r.driver.destroy(previous)
    return ok
}

fun create_texture(r: *Renderer, width: int, height: int, pixels: &list[u8], linear: bool, format: &Format, mipmaps: bool) -> Texture or string {
    if !r.ready {
        return fail "рендерер закрыт"
    }
    channels := format == Format.R8 ? 1 : 4
    if width <= 0 || height <= 0 || width > 16384 || height > 16384 || pixels.len != width * height * channels {
        return fail "неверный размер текстуры {format}"
    }
    id := r.driver.upload(width, height, pixels, linear, format, mipmaps)?
    return ok register_texture(*r, id, width, height)
}

file fun register_texture(r: *Renderer, id, width, height: int) -> Texture {
    at := r.available.pop() or r.slots.len
    if at == r.slots.len {
        r.slots.push({generation: 1})
    }
    generation := r.slots[at].generation
    r.slots[at] = {id: id, generation: generation, width: width, height: height, alive: true}
    return {at, generation, r.owner}
}

file fun upload_id(r: &Renderer, previous: &Texture, width, height: int, linear, mipmaps: bool, cursor: int) -> int or string {
    if previous == (Texture{}) {
        if cursor > 0 {
            return fail "render: missing upload destination"
        }
        return ok 0
    }
    id := lookup(r, previous)?
    slot := r.slots[previous.index]
    if slot.next_byte != cursor || slot.width != width || slot.height != height || slot.linear != linear || slot.mipmaps != mipmaps {
        return fail "render: incompatible upload continuation"
    }
    return ok id
}

// next_byte -1 reserves a slot without making even the first pixel drawable.
pub fun prepare_storage(r: *Renderer, previous: &Texture, width, height: int, linear, mipmaps: bool) -> (Texture, bool) or string {
    if !r.ready || texmip.byte_count(width, height, false) == 0 {
        return fail "render.prepare_storage: invalid dimensions or renderer"
    }
    id := upload_id(r, previous, width, height, linear, mipmaps, -1)?
    if r.driver.upload_chunk == none {
        return ok (previous, true)
    }
    reserve := r.driver.prepare_storage or return ok (previous, true)
    reserved, ready := reserve(id, width, height, linear, mipmaps)?
    if reserved < 0 || (id > 0 && reserved != id) || (reserved == 0 && !ready) {
        return fail "render.prepare_storage: invalid reservation"
    }
    if reserved == id {
        if id != 0 {
            r.slots[previous.index].preparing = !ready
        }
        return ok (previous, ready)
    }
    t := register_texture(*r, reserved, width, height)
    r.slots[t.index].linear = linear
    r.slots[t.index].mipmaps = mipmaps
    r.slots[t.index].next_byte = -1
    r.slots[t.index].preparing = !ready
    return ok (t, ready)
}

// Incomplete textures have ordinary lifetime and ownership but cannot be
// sampled. Only the final chunk publishes a drawable handle.
pub fun texture_chunk(r: *Renderer, previous: &Texture, width, height: int, linear, mipmaps: bool, offset: int, pixels: &list[u8]) -> Texture or string {
    size := texmip.byte_count(width, height, mipmaps)
    if !r.ready || offset < 0 || offset % 4 != 0 || pixels.len < 4 || pixels.len % 4 != 0 ||
    pixels.len > size - offset {
        return fail "render.texture_chunk: invalid dimensions, handle or byte range"
    }
    id := upload_id(r, previous, width, height, linear, mipmaps, offset == 0 ? -1 : offset)?
    if id != 0 && r.slots[previous.index].preparing {
        return fail "render.texture_chunk: storage is not ready"
    }
    if id == 0 && r.driver.upload_chunk == none && pixels.len == size {
        return texture(*r, width, height, pixels[0..width * height * 4], linear, mipmaps)
    }
    write := r.driver.upload_chunk or return fail "render.texture_chunk: backend does not support partial uploads"
    uploaded := write(id, width, height, pixels, linear, mipmaps, offset)?
    if uploaded <= 0 || (id != 0 && uploaded != id) {
        return fail "render.texture_chunk: driver changed the destination"
    }
    current := previous
    if id == 0 {
        current = register_texture(*r, uploaded, width, height)
        r.slots[current.index].linear = linear
        r.slots[current.index].mipmaps = mipmaps
    }
    end := offset + pixels.len
    r.slots[current.index].next_byte = end == size ? 0 : end
    return ok current
}

pub fun valid_texture(r: &Renderer, t: &Texture) -> bool {
    if !r.ready {
        return false
    }
    if t == (Texture{}) {
        return true
    }
    return t.owner == r.owner && t.index > 0 && t.index < r.slots.len && r.slots[t.index].alive && r.slots[t.index].generation == t.generation && r.slots[t.index].next_byte == 0
}

// Return the driver-local identifier only after checking ownership and
// generation. The caller still borrows the resource from this renderer.
pub fun resolve(r: &Renderer, t: &Texture) -> int or string {
    id := lookup(r, t)?
    if r.slots[t.index].next_byte != 0 {
        return fail "render: texture upload is incomplete"
    }
    return ok id
}

file fun lookup(r: &Renderer, t: &Texture) -> int or string {
    if !r.ready {
        return fail "рендерер закрыт"
    }
    if (t == Texture{}) {
        return ok r.slots[0].id
    }
    if t.owner != r.owner || t.index <= 0 || t.index >= r.slots.len {
        return fail "текстура другого рендерера"
    }
    slot := r.slots[t.index]
    if !slot.alive || slot.generation != t.generation {
        return fail "текстура уже освобождена"
    }
    return ok slot.id
}

pub fun destroy(r: *Renderer, t: &Texture) -> void or string {
    if (t == Texture{}) {
        return fail "белая текстура принадлежит движку"
    }
    id := lookup(r, t)?
    r.driver.destroy(id)
    r.slots[t.index].next_byte = 0
    r.slots[t.index].alive = false
    r.slots[t.index].generation += 1
    r.available.push(t.index)
    return ok
}

pub fun resize(r: *Renderer, surface: &Surface) -> void or string {
    if !r.ready {
        return fail "рендерер закрыт"
    }
    return r.driver.resize(surface)
}

pub fun present(r: *Renderer, vertices: &list[Vertex], indices: &list[u16], batches: &list[Batch], view: &viewport.View, clear: &vec4) -> void or string {
    if !r.ready {
        return fail "рендерер закрыт"
    }
    if view.scale <= 0 {
        return ok
    }
    r.draws.clear()
    r.draw_bounds.clear()
    bound_draws := batches.len > 1
    offscreen := false
    pass_view := view
    draw_count := 0
    for b in &batches {
        if p := b.pass {
            if int(p.load) > 2 || int(p.store) > 1 {
                return fail "render: неверный load/store"
            }
            id := 0
            if p.target != (Texture{}) {
                id = resolve(r, p.target)?
                slot := r.slots[p.target.index]
                if !slot.target || p.width != slot.width || p.height != slot.height || p.depth != slot.depth {
                    return fail "render: неверная ручка canvas или размер pass"
                }
                logical := p.view == vec2{} ? vec2{f32(p.width), f32(p.height)} : p.view
                if !(logical.x > 0 && logical.y > 0 && logical.x < 1e9 && logical.y < 1e9) {
                    return fail "render: неверный logical размер pass"
                }
                pass_view = target_view(p)
            } else {
                pass_view = view
            }
            offscreen = id > 0
            r.draws.push({pass: p, texture: id})
            if bound_draws {
                r.draw_bounds.push({})
            }
            continue
        }
        if int(b.filter) > 2 {
            return fail "render: неверный sampler filter"
        }
        if !valid_effect(b.effect) {
            return fail "render: неверные параметры эффекта"
        }

        if b.first < 0 || b.count < 0 || b.first > indices.len || b.count > indices.len - b.first || b.count % 3 != 0 {
            return fail "неверный диапазон треугольников"
        }
        // Portable u16 batches cannot use the fixed restart index 0xffff.
        if b.vertex_first < 0 || b.vertex_count < 0 || b.vertex_count > 65535 || b.vertex_first > vertices.len || b.vertex_count > vertices.len - b.vertex_first {
            return fail "неверный диапазон вершин"
        }
        bounds: DrawBounds = {valid: bound_draws && b.effect.kind == EffectKind.None && b.vertex_count <= COMPACT_VERTICES && b.count <= COMPACT_INDICES}
        if bounds.valid {
            for i in b.first..b.first + b.count {
                if int(indices[i]) >= b.vertex_count {
                    return fail "индекс за границей команды"
                }
                if !bounds.valid {
                    continue
                }
                point := vertices[b.vertex_first + int(indices[i])].pos
                // NaN/Inf geometry remains a scheduling barrier, without changing
                // the driver's existing validation or rasterization behavior.
                if !(point.x - point.x == 0 && point.y - point.y == 0) {
                    bounds.valid = false
                } else if i == b.first {
                    bounds.lo = point
                    bounds.hi = point
                } else {
                    bounds.lo = {math.min(bounds.lo.x, point.x), math.min(bounds.lo.y, point.y)}
                    bounds.hi = {math.max(bounds.hi.x, point.x), math.max(bounds.hi.y, point.y)}
                }
            }
        } else {
            // Keep the common single-batch validation loop vectorizable.
            for i in b.first..b.first + b.count {
                if int(indices[i]) >= b.vertex_count {
                    return fail "индекс за границей команды"
                }
            }
        }
        id := resolve(r, b.texture)?
        clip := b.clipped ? (offscreen ? target_scissor(pass_view, b.clip) : viewport.scissor(pass_view, b.clip)) : int[4]{0, 0, pass_view.pixels_w, pass_view.pixels_h}
        if clip[2] == 0 || clip[3] == 0 || b.count == 0 {
            continue
        }
        draw_count += 1
        r.draws.push({first: b.first, count: b.count, vertex_first: b.vertex_first, vertex_count: b.vertex_count, texture: id, blend: b.blend, material: b.material, filter: b.filter, scissor: clip, effect: b.effect, effect_region: b.effect_region})
        if bound_draws {
            r.draw_bounds.push(bounds)
        }
    }
    if r.draws.len == 0 {
        r.driver.frame({}, {}, r.draws, view, clear)?
        r.stats = {}
        return ok
    }
    index_count := indices.len
    if compact(*r, indices, view) {
        draw_count = 0
        for draw in &r.compact_draws {
            if draw.pass == none {
                draw_count += 1
            }
        }
        index_count = r.compact_indices.len
        r.driver.frame(vertices, r.compact_indices, r.compact_draws, view, clear)?
    } else {
        r.driver.frame(vertices, indices, r.draws, view, clear)?
    }
    r.stats = {vertices: vertices.len, indices: index_count, draws: draw_count, upload_bytes: vertices.len * size_of(Vertex) + index_count * 2}
    return ok
}

pub fun close(r: *Renderer) {
    if !r.ready {
        return
    }
    for slot in *r.slots {
        if slot.alive {
            r.driver.destroy(slot.id)
            slot.alive = false
        }
    }
    r.driver.close()
    r.ready = false
    r.slots.clear()
    r.available.clear()
    r.draws.clear()
    r.draw_bounds.clear()
    r.draw_links.clear()
    r.compact_draws.clear()
    r.compact_indices.clear()
}
