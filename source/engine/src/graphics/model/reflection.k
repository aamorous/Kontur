// One bounded reflected view. The surface receives its own off-axis
// projection. Reusing the uploaded mesh instances keeps it independent
// of the main field of view without submitting the world a second time.
package model

import "std:math"
import "engine:internal/gfx"

pub struct PlaneView {
    pub eye, normal: vec3
    pub matrix: Matrix
}

// One new capture per frame. Optional additional slots let neighbouring
// panes keep their last image without another view submission.
const MIRROR_SLOTS = 3

struct MirrorTarget {
    color, depth: gfx.Texture
    target: gfx.Target
    allocated: u32
    face: Mesh
    stamp: int
    valid: bool
}

struct Reflection {
    active, ready, water: bool
    plan: PlaneView
    index, slot, frame: int
    pixels: u32
    face: Mesh
    bank: MirrorTarget[MIRROR_SLOTS]
}

fun empty_mirror_target() -> MirrorTarget {
    return {color: gfx.empty_texture(), depth: gfx.empty_texture(), target: gfx.empty_target()}
}

fun empty_reflection() -> Reflection {
    return {bank: {empty_mirror_target(), empty_mirror_target(), empty_mirror_target()}}
}

// across and rise are the half extents pointing right and up as seen
// from the front. Distance beyond the glass, in world units, bounds the
// reflected frustum. The near plane is just in front of the silvering.
pub fun reflected_view(eye, centre, across, rise: &vec3, reach: f32 = 12) -> PlaneView? {
    if !finite(eye) || !finite(centre) || !finite(across) || !finite(rise) || !(reach > 0.01 && reach < 1e6) {
        return none
    }
    w := math.length(across)
    h := math.length(rise)
    if !(w > 0.001 && h > 0.001 && w < 1e5 && h < 1e5) || math.abs(dot(across, rise)) > 0.0001 * w * h {
        return none
    }
    right := -across / w
    up := rise / h
    forward := cross(up, right)
    d := dot(eye - centre, forward)
    if !(d > 0.005 && d < 1e6) {
        return none
    }
    origin := eye - forward * (d * 2)
    // The reflection reverses handedness. Look through the plane from
    // the opposite side, then reverse U when sampling the render target.
    // The projected edges need not be symmetric about the eye's normal.
    dx := right * d + forward * dot(origin - centre, right)
    dy := up * d + forward * dot(origin - centre, up)
    x := dx / w
    y := dy / h
    f := d + reach
    near := d + 0.0025
    z := forward * (f / (f - near))
    m := Matrix{x: {x.x, x.y, x.z, -dot(x, origin)}, y: {y.x, y.y, y.z, -dot(y, origin)}, z: {z.x, z.y, z.z, -dot(z, centre + forward * 0.0025)}, w: {forward.x, forward.y, forward.z, -dot(forward, origin)}}
    return {origin, forward, m}
}

fun mirror_rect(r: &Renderer, n: u32) -> vec4 {
    edge := 0.5 / f32(n)
    flip := gfx.caps(r.gpu).render_target_y_up
    return {1 - edge, flip ? 1 - edge : edge, 2 * edge - 1, flip ? 2 * edge - 1 : 1 - 2 * edge}
}

// Age in rendered frames, or -1 for a slot that doesn't belong to this
// mesh. A failed capture must never be presented as the last good frame.
pub fun mirror_age(r: &Renderer, face: Mesh, slot: int) -> int {
    if slot < 0 || slot >= MIRROR_SLOTS {
        return -1
    }
    t: &MirrorTarget = r.reflection.bank[slot]
    if !t.valid || t.face != face {
        return -1
    }
    return r.reflection.frame - t.stamp
}

// Draw only after scheduling the live mirror. Never sample the current
// render target or echo a cached pane into the reflected view.
pub fun cached_mirror(r: *Renderer, face: Mesh, t: Transform, slot: int, tint: vec4 = {1, 1, 1, 1}, max_age: int = 3) -> void or string {
    if !r.reflection.active || r.reflection.slot == slot || r.shadow_only || r.mirror_only || tint.w <= 0 {
        return ok
    }
    age := mirror_age(r, face, slot)
    if age < 0 || age > max_age {
        return ok
    }
    image := r.reflection.bank[slot]
    rect := mirror_rect(r, image.allocated)
    hidden := r.mirror_hidden
    r.mirror_hidden = true
    defer {
        r.mirror_hidden = hidden
    }
    return draw(*r, face, t, tint, image.color, uv_rect: rect, emission: 1, cast_shadow: false, repeat_uv: false, alpha_emission: false, surface_grid: false)
}

// Call after begin and before drawing the objects to be reflected. The
// supplied face may have a curved outline. Its UVs span [0,1] from top
// left to bottom right in the rectangle defined by across and rise.
pub fun mirror(r: *Renderer, face: Mesh, t: Transform, centre, across, rise: vec3, tint: vec4 = {1, 1, 1, 1}, reach: f32 = 12, pixels: u32 = 192, slot: int = 0) -> void or string {
    if slot < 0 || slot >= MIRROR_SLOTS {
        return fail "model.mirror: недопустимый номер отражения"
    }
    if r.reflection.active || r.camera.fov == 0 || r.shadow_only || r.mirror_only || tint.w <= 0 {
        return ok
    }
    plan := reflected_view(r.camera.eye, centre, across, rise, reach) or return ok
    index := r.queue.len
    dim := math.clamp(pixels, u32(48), u32(512))
    rect := mirror_rect(r, dim)
    draw(*r, face, t, tint, uv_rect: rect, emission: 1, cast_shadow: false, repeat_uv: false, alpha_emission: false, surface_grid: false)?
    if r.queue.len > index {
        r.reflection.slot = slot
        r.reflection.face = face
        r.reflection.water = false
        r.reflection.plan = plan
        r.reflection.index = index
        r.reflection.pixels = dim
        r.reflection.active = true
    }
    return ok
}

// A horizontal reflector uses a reflected camera with a slightly larger
// field of view, not UVs stretched between the four corners of a rectangle.
// The third row clips geometry at the waterline and is monotone along every
// ray from the virtual eye. Invert X to preserve the camera's handedness.
fun reflect_horizontal(row: vec4, level: f32) -> vec4 {
    return {row.x, -row.y, row.z, row.w + 2 * level * row.y}
}

const REFLECTION_CROP: f32 = 0.916

pub fun water_view(camera: &Matrix, eye: vec3, level: f32) -> PlaneView? {
    if !finite(eye) || !(level < eye.y - 0.008 && level > -1e6) || !(dot(camera.w.xyz, camera.w.xyz) > 0.98) {
        return none
    }
    right := camera.x.xyz
    up := camera.y.xyz
    // Largest upward slope of an unprojected corner, including full
    // roll. Use the full 16-bit depth range even for a shallow camera.
    max_slope := -camera.w.y + (math.abs(right.y) / math.max(dot(right, right), f32(1e-8)) +
        math.abs(up.y) / math.max(dot(up, up), f32(1e-8))) / REFLECTION_CROP
    if !(max_slope > 0.001) {
        return none
    }
    k := 0.998 / max_slope
    m := Matrix{x: -reflect_horizontal(camera.x, level) * REFLECTION_CROP,
        y: reflect_horizontal(camera.y, level) * REFLECTION_CROP,
        z: {0, k, 0, -(level + 0.002) * k}, w: reflect_horizontal(camera.w, level)}
    return {{eye.x, 2 * level - eye.y, eye.z}, m.w.xyz, m}
}

// Call before reflected draws, like mirror. A zero pixel budget, another
// active mirror or a submerged eye leaves the environment probe in place.
// The face can be an entire river. Only one render target is ever needed.
pub fun water_plane(r: *Renderer, face: Mesh, t: Transform, level: f32, tint: vec4, probe: gfx.Texture, flow: vec3, pixels: u32 = 320) -> void or string {
    if r.mirror_only {
        return ok
    }
    if probe == gfx.empty_texture() || !(flow.z > 0) {
        return fail "model.water_plane: нужны окружение и положительная сила волн"
    }
    index := r.queue.len
    draw(*r, face, t, tint, probe, environment_map: true, cast_shadow: false, magnified: false, water_flow: flow)?
    if pixels == 0 || r.reflection.active || r.shadow_only || r.queue.len == index {
        return ok
    }
    plan := water_view(r.matrix, r.camera.eye, level) or return ok
    // The vertical extent of a reflection replaces the probe roughness
    // only on this instance. No change to regular surface/texture bindings.
    r.queue[index].instance.uv_rect.y = -REFLECTION_CROP
    r.reflection.plan = plan
    r.reflection.index = index
    r.reflection.pixels = math.clamp(pixels, u32(48), u32(512))
    r.reflection.slot = 0
    r.reflection.water = true
    r.reflection.active = true
    return ok
}

pub fun reflecting_water(r: &Renderer) -> bool = r.reflection.active && r.reflection.water

pub fun reflecting(r: &Renderer) -> bool = r.reflection.active

fun release_reflection(r: *Renderer) {
    for t in &r.reflection.bank {
        if t.target != gfx.empty_target() {
            _ = gfx.free_target(r.gpu, t.target)
        }
        if t.depth != gfx.empty_texture() {
            _ = gfx.free_texture(r.gpu, t.depth)
        }
        if t.color != gfx.empty_texture() {
            _ = gfx.free_texture(r.gpu, t.color)
        }
    }
    r.reflection = empty_reflection()
}

fun prepare_reflection(r: *Renderer) -> void or string {
    if !r.reflection.active {
        return ok
    }
    t := *r.reflection.bank[r.reflection.slot]
    n := r.reflection.pixels
    if t.allocated != n {
        color := gfx.texture(r.gpu, n, n, gfx.Format.RGBA8, {})?
        switch value in create_depth_target(r, color, n, n, gfx.Format.Depth16) {
        case fail:
            _ = gfx.free_texture(r.gpu, color)
            return fail value
        case ok:
            depth, target := value
            if t.allocated != 0 {
                _ = gfx.free_target(r.gpu, t.target)
                _ = gfx.free_texture(r.gpu, t.depth)
                _ = gfx.free_texture(r.gpu, t.color)
            }
            t.target = target
            t.depth = depth
            t.color = color
            t.allocated = n
        }
    }
    r.queue[r.reflection.index].texture = t.color
    t.valid = false
    r.reflection.ready = true
    return ok
}

// An address into the shared instance stream. The second pass can have a
// different set of visible meshes and a different alpha order.
fun batch_index(r: &Renderer, i: int, mirror_pass: bool) -> int {
    return int(mirror_pass ? r.reflection_order[i] : r.order[i])
}

fun reflected_sky(r: *Renderer) -> void or string {
    if !r.reflection.water && !r.atmosphere.enabled {
        return ok
    }
    n := i32(r.reflection.bank[r.reflection.slot].allocated)
    sky := projected_sky(r, r.reflection.plan.matrix)
    // Grading happens once in the parent view.
    sky.grade.x = 0
    sky.grade.y = 0
    command := gfx.empty_draw()
    command.pipeline = r.sky
    command.vertices = r.quad
    command.vertex_count = 3
    command.count = 3
    command.scissor = {0, 0, n, n}
    command.uniforms[0] = gfx.uniform(r.gpu, sky)?
    bind_sky(r, *command)
    return gfx.draw(r.gpu, command)
}

fun record_reflection(r: *Renderer) -> void or string {
    if !r.reflection.active || !r.reflection.ready {
        return ok
    }
    r.reflection_order.clear()
    for index in &r.order {
        if r.queue[index].reflected {
            r.reflection_order.push(i32(index))
        }
    }
    sort_indices(*r.reflection_order, *r.order_tmp, r.queue, true)
    image := r.reflection.bank[r.reflection.slot]
    n := image.allocated
    clear := r.fog_color
    clear.w = 1
    gfx.begin_pass(r.gpu, {target: image.target, width: n, height: n, color_load: gfx.Load.Clear, color_store: gfx.Store.Store, color: clear, depth_load: gfx.Load.Clear, depth_store: gfx.Store.Discard, depth: 1})?
    switch problem in reflected_sky(*r) {
    case fail:
        _ = gfx.end_pass(r.gpu)
        return fail problem
    case ok:
    }
    switch why in record_meshes(*r, mirror_pass: true) {
    case fail:
        _ = gfx.end_pass(r.gpu)
        return fail why
    case ok:
        gfx.end_pass(r.gpu)?
        t := *r.reflection.bank[r.reflection.slot]
        t.valid = !r.reflection.water
        t.face = r.reflection.face
        t.stamp = r.reflection.frame
        return ok
    }
}
