// The built-in single-view loop owns this renderer. Advanced viewports keep
// using their own Renderer. A callback never leaves a borrowed pointer here.
package model

import "engine:internal/gfx"
import "viewport"

implicit_scene: Renderer = empty_renderer()
implicit_scene_busy: bool
implicit_scene_frame: bool
implicit_scene_size: vec3
next_camera: Camera?

// The scene owns these uploads. A texture from an old device or another
// renderer cannot index its replacement, even if the slot is reused.
pub distinct Texture: handle[gfx.Texture]

fun scene_ready() -> bool = !implicit_scene_busy && implicit_scene.active && !implicit_scene.resources_closed

pub fun open_scene(gpu: &gfx.Device, capacity: int = 1024, single_layer: bool = false, compact: bool = false, depth_sky: bool = false) -> void or string {
    if implicit_scene_busy || implicit_scene.gpu != gfx.empty_device() {
        return fail "model.open_scene: сцена уже открыта"
    }
    implicit_scene = open(gpu, capacity, single_layer, compact, depth_sky)?
    implicit_scene.active = true
    implicit_scene_frame = false
    next_camera = none
    return ok
}

pub fun close_scene() {
    if !implicit_scene_busy {
        implicit_scene_frame = false
        close(*implicit_scene)
    }
}

// For setup of lights, fog and other specialised features. Refuse nested
// access through the implicit API while a callback has exclusive access.
pub fun configure(setup: fun(*Renderer)) {
    if scene_ready() {
        implicit_scene_busy = true
        defer {
            implicit_scene_busy = false
        }
        setup(*implicit_scene)
    }
}

pub fun with_scene(callback: fun(*Renderer) -> void or string) -> void or string {
    if !scene_ready() {
        return fail "model.with_scene: сцена не открыта или уже занята"
    }
    implicit_scene_busy = true
    defer {
        implicit_scene_busy = false
    }
    return callback(*implicit_scene)
}

// Only the 3D pass changes size. The UI keeps its original pixel grid.
pub fun set_dynamic_resolution(fps: int, minimum: f32 = 0.625) -> bool {
    return scene_ready() && dynamic_resolution(*implicit_scene, fps, minimum)
}

pub fun scene_scale() -> f32 = scene_ready() ? current_scale(implicit_scene) : f32(1)

pub fun set_scale(value: f32) {
    if scene_ready() && dynamic_resolution(*implicit_scene, 0) {
        implicit_scene.render_scale = value
    }
}

pub fun set_camera(camera: &Camera) {
    if !scene_ready() {
        return
    }
    // A frame has a single camera. Before the first draw, refresh culling
    // and projection together. Later camera changes apply next frame.
    if implicit_scene_frame && implicit_scene.stats.queued > 0 {
        next_camera = camera
        return
    }
    next_camera = none
    implicit_scene.camera = camera
    if implicit_scene_frame {
        update_view(*implicit_scene, implicit_scene_size.x, implicit_scene_size.y, implicit_scene_size.z)
    }
}

pub fun look_at(eye, target: &vec3, fov: f32 = 60, near: f32 = 0.1, far: f32 = 500) {
    set_camera(camera_look(eye, target, fov, near, far))
}

pub fun stats() -> Stats {
    if scene_ready() {
        return implicit_scene.stats
    }
    return {}
}

pub fun last_stats() -> Stats {
    if scene_ready() {
        return implicit_scene.last_stats
    }
    return {}
}

pub fun begin_scene(width, height: f32, pixel_height: f32 = 0) {
    if scene_ready() {
        if pending := next_camera {
            implicit_scene.camera = pending
            next_camera = none
        }
        implicit_scene_size = {width, height, pixel_height}
        begin(*implicit_scene, width, height, pixel_height)
        implicit_scene_frame = true
    }
}

pub fun prepare_scene(v: &viewport.View) -> void or string {
    if !scene_ready() || !implicit_scene_frame {
        return ok
    }
    return prepare(*implicit_scene, v)
}

pub fun scene_depth() -> bool = scene_ready() && implicit_scene_frame && default_depth(*implicit_scene)

pub fun record_scene(v: &viewport.View) -> void or string {
    if !scene_ready() || !implicit_scene_frame {
        return ok
    }
    return record(*implicit_scene, v)
}

pub fun composite_scene(v: &viewport.View) -> void or string {
    if !scene_ready() || !implicit_scene_frame {
        return ok
    }
    implicit_scene_frame = false
    return composite(*implicit_scene, v)
}

pub fun primitive(kind: &Primitive) -> Mesh or string {
    if !scene_ready() {
        return fail "model.primitive: сцена не открыта или уже занята"
    }
    return primitive(*implicit_scene, kind)
}

pub fun cube() -> Mesh or string = primitive(Primitive.Cube)

pub fun plane() -> Mesh or string = primitive(Primitive.Plane)

pub fun sphere() -> Mesh or string = primitive(Primitive.Sphere)

pub fun cylinder() -> Mesh or string = primitive(Primitive.Cylinder)

pub fun cone() -> Mesh or string = primitive(Primitive.Cone)

pub fun mesh(vertices: &list[Vertex], indices: &list[u32]) -> Mesh or string {
    if !scene_ready() {
        return fail "model.mesh: сцена не открыта или уже занята"
    }
    return mesh(*implicit_scene, vertices, indices)
}

pub fun meshlets(vertices: &list[Vertex], indices: &list[u32], triangles: int = 128, gpu: bool = true) -> Mesh or string {
    if !scene_ready() {
        return fail "model.meshlets: сцена не открыта или уже занята"
    }
    return meshlets(*implicit_scene, vertices, indices, triangles, gpu)
}

pub fun load_meshlets(data: &string, gpu: bool = true, max_bytes: int = 134217728) -> Mesh or string {
    if !scene_ready() {
        return fail "model.load_meshlets: сцена не открыта или уже занята"
    }
    return load_meshlets(*implicit_scene, data, gpu, max_bytes)
}

pub fun free(mesh: &Mesh) -> void or string {
    if !scene_ready() {
        return fail "model.free: сцена не открыта или уже занята"
    }
    return release_mesh(*implicit_scene, mesh)
}

pub fun texture(width, height: int, pixels: &list[u8], mipmaps: bool = false) -> Texture or string {
    if !scene_ready() {
        return fail "model.texture: сцена не открыта или уже занята"
    }
    limit := int(gfx.caps(implicit_scene.gpu).max_texture_size)
    if width < 1 || height < 1 || width > limit || height > limit || width > 536870911 / height {
        return fail "model.texture: недопустимый размер текстуры"
    }
    if pixels.len != width * height * 4 {
        return fail "model.texture: нужен массив RGBA8 по 4 байта на пиксель"
    }
    image := gfx.texture(implicit_scene.gpu, u32(width), u32(height), gfx.Format.RGBA8, pixels, mipmaps)?
    return ok Texture(implicit_scene.textures.add(image))
}

pub fun free(texture: &Texture) -> void or string {
    return release_texture(texture)
}

fun release_texture(texture: &Texture) -> void or string {
    if !scene_ready() || !implicit_scene.textures.has(texture) {
        return fail "model.free: устаревшая или чужая текстура"
    }
    image := implicit_scene.textures[texture]
    if implicit_scene.queue_pending && queued_texture(&implicit_scene, image) {
        return fail "model.free: текстура ещё используется в текущем кадре"
    }
    gfx.free_texture(implicit_scene.gpu, image)?
    implicit_scene.textures.remove(texture)
    return ok
}

pub fun draw(mesh: &Mesh, transform: &Transform = identity(), color: &vec4 = {1, 1, 1, 1},
    texture: &Texture = {}, uv_rect: &vec4 = {0, 0, 1, 1},
    cast_shadow: bool = true, two_sided: bool = false, blend_texture_alpha: bool = false,
    position, rotation, scale: vec3? = none) -> void or string {
    if !scene_ready() || !implicit_scene_frame {
        return fail "model.draw: вызов вне отрисовки сцены"
    }
    image := gfx.empty_texture()
    if texture != (Texture{}) {
        if !implicit_scene.textures.has(texture) {
            return fail "model.draw: устаревшая или чужая текстура"
        }
        image = implicit_scene.textures[texture]
    }
    return draw(*implicit_scene, mesh, transform, color, image, uv_rect, cast_shadow: cast_shadow,
        two_sided: two_sided, blend_texture_alpha: blend_texture_alpha, position: position, rotation: rotation, scale: scale)
}
