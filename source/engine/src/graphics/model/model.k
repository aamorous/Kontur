// Packed mesh buffers, generation-checked handles and an allocation-free frame queue.
package model

import "std:math"
import "std:time"
import "engine:internal/gfx"
import "viewport"
import "framebudget"
import "services"

pub struct Vertex {
    pub pos, normal: vec3
    pub uv: vec2
    // Cavity shading ranges from 0 (exposed) to 1. Store it in the unused fourth
    // byte of the packed normal so the shader can attenuate vertex color.
    pub occlusion: f32
}

// Map a UV chart in [0,1]² onto one palette swatch. Keep a 5.5% inset,
// matching the shader's mirrored projection. Signed V survives the half
// float vertex packing without a second vertex attribute or draw call.
pub fun palette_chart(tiles, cell: int, local: vec2) -> vec2 {
    count := math.clamp(tiles, 1, 16384)
    at := math.clamp(cell, 0, count * count - 1)
    u := math.clamp(local.x, 0, 1)
    v := math.clamp(local.y, 0, 1)
    return { (f32(at % count) + 0.055 + 0.89 * u) / f32(count), -(f32(at / count) + 0.055 + 0.89 * v) / f32(count)}
}

struct PackedVertex {
    pos: vec3
    normal: u8[4]
    uv: f16[2]
}

struct Instance {
    m0, m1, m2, n0, n1, n2, uv_rect, tint: vec4
}

struct ShaderLayout {
    pos: vec3
    normal: u8[4]
    uv: f16[2]
    m0, m1, m2, n0, n1, n2, uv_rect, tint: vec4
}

struct CameraBlock {
    v0, v1, v2, v3, sun, light, ambient, shade, eye, fog_color, fog, grid, grid_origin, grid_x, grid_y, grid_z, grid_focus, sun0, sun1, sun2, sun3, shadow: vec4
    point_pos: vec4[8] // point light position and radius
    point_col: vec4[8] // color and intensity
    grade: vec4
    opening, opening_inward, opening_color: vec4[3]
    low_mist: vec4
    primary_sight, secondary_sight: vec4
}

struct QuadVertex {
    pos, uv: vec2
}

struct Background {
    top, bottom, params, destination, grade: vec4
    ray_right, ray_up, ray_forward, source, weather, ink, sky_effects, skirt, terrain: vec4
}

// Opaque surfaces can opt into the same illustration pass independently.
// The Face style preserves painted features inside a continuous skin patch.
pub enum Paint {
    Plain
    Enamel
    Hair
    Face
}

struct Sky {
    top, bottom, grade: vec4
    ray_right, ray_up, ray_forward, source, weather, sky_effects, skirt, terrain: vec4
}

// Optional outdoor background. The application owns the upper-hemisphere
// equirectangular texture (R = cloud cover, G = photographed cloud relief).
pub struct Atmosphere {
    pub enabled: bool
    pub clouds: gfx.Texture
    pub sun: vec3
    pub daylight, twilight, overcast, flash: f32
    pub lunar_light: f32 // 0..1. Clear sky stars and a full moon opposite the sun.
    pub horizon_haze: f32 // 0..1. Blend the low sky into sky_bottom, usually the fog colour.
    pub skyline: vec2 // optional BA horizon bands, (intensity, height in cloud-layer units)
    pub drift: f32 // azimuth, radians
    pub parallax: vec2 // horizontal observer offset in cloud-layer heights
    // Optional local landscape in the cloud sheet's B/A channels. XYZ
    // is eye displacement from the surveyed point in inner radii. W=1
    // selects a wide vertical field with more samples around the horizon.
    // W >= 32 is the texture height when also supplying a directional
    // fog skirt. First blue row encodes 0.5 + 0.625 * sin(elevation).
    // In that mode zero denotes open sky. A band value of at least
    // 0.04 obscures celestial bodies, independently of aerial haze.
    pub terrain: vec4
    pub fog_skirt: bool // Blend the foot of the skyline into the scene's distance fog.
    pub sky_fog: f32 // Zenith opacity inside a fog layer, 0..1. For skies without a skyline.
}

pub struct MeshData {
    vertices, indices: gfx.Buffer
    allocation: handle[Buffers]
    vertex_offset, index_offset: u32
    pub lo, hi: vec3
    count, vertex_count, index_size: u32
    front_base: u32
    key: int
    radius, strand_radius: f32
    // Colour detail uses 0 and 1. The final slot is reserved for a
    // shadow-only mesh. It never enters the colour fallback chain.
    lod: Mesh[3]
    fallback: Mesh
    aspects: handle[Aspects]
    meshlets: handle[Meshlets]
    importance: f32
    // Circular list of views into a single deformable vertex buffer.
    next_dynamic: Mesh
    dynamic, range: bool
    material: handle[Material]
}

pub distinct Mesh: handle[MeshData]

struct Buffers {
    vertices, indices: gfx.Buffer
    references: int
}

struct Queued {
    mesh, shadow_mesh, source: Mesh
    extent, detail_weight: f32
    texture: gfx.Texture
    instance: Instance
    transparent, blend_texture_alpha, single_layer, two_sided, veil: bool
    depth: f32
    mesh_key: int
    visible, caster, lens_excluded, reflected, keep_detail, keep_shadow, displaced: bool
    slot: int
    reflected_z: f32
    surface: u32
}

pub struct Stats {
    pub queued, drawn, culled, triangles, instances, lods, shadow_draws, merged, chunks, skipped: int
    pub mirror_draws, mirror_triangles, shadow_triangles: int
    pub indirect_draws, trimmed_triangles: int
    pub prepare_ms: f32
}

// Projected contact patch in normalised screen coordinates, clockwise or
// counterclockwise. Softness is a fraction of the patch's half extent.
pub struct ContactShadow {
    pub corners: vec2[4]
    pub opacity, softness: f32
    pub round: bool
}

// An optional screen-aligned background plate. The caller owns the texture.
// A dynamic atmosphere takes precedence over both layers. The contact
// shadow can also fall directly on the sky colour without a plate texture.
pub struct Backplate {
    pub texture: gfx.Texture
    pub uv: vec4 // origin.xy, span.zw
    pub opacity: f32
    pub contact: ContactShadow
}

pub struct Renderer {
    gpu: gfx.Device
    surfaces: Surfaces
    textures: pool[gfx.Texture]
    meshes: pool[MeshData]
    aspects: pool[Aspects]
    meshlet_plans: pool[Meshlets]
    primitives: Mesh[5]
    allocations: pool[Buffers]
    pipelines: gfx.Pipeline[8]
    shadow_pipeline: gfx.Pipeline[2]
    shell_pipeline: gfx.Pipeline
    veil_depth: gfx.Pipeline[4]
    veil_needed: int
    both: gfx.Pipeline[8]
    both_shadow: gfx.Pipeline[2]
    // Four surface combinations for each face mode. Record demand when
    // queuing, resolve the final grid and cutout options at prepare().
    sides_needed, front_needed: int
    shadow_casters: int[2]
    shadow_ready: bool
    composite, sky: gfx.Pipeline
    quad: gfx.Buffer
    white: gfx.Texture
    sampler, mip_sampler: gfx.Sampler
    color, depth: gfx.Texture
    target: gfx.Target
    width, height: u32
    direct_pass, depth_sky: bool
    lens: MagnifierState
    reflection: Reflection
    // True for camera-local overlays and other objects outside the reflected scene.
    pub mirror_hidden: bool
    // Reserve a compact silhouette for reflection only. It cannot cast
    // a second shadow or appear through the lens in the main scene.
    pub mirror_only: bool
    shadows_on, glow_on, compact: bool
    // While enabled, model.draw submits meshes only to the shadow pass.
    // For example, a first-person player can cast a shadow without obscuring the camera.
    // Optional secondary atlas for opaque, offline-lit meshes. Owned by caller.
    pub lightmap: gfx.Texture
    pub shadow_only: bool
    pub shadow_size: u32
    // Use a coarser existing mesh if the light resolves fewer pixels
    // than the eye. Caller-supplied shadow meshes always take priority.
    pub shadow_lods: bool
    // Zero skips map sampling. One preserves the full sun shadow.
    pub shadow_strength: f32
    // Zero keeps the compact 3x3 filter; positive values use a soft 5x5 kernel.
    // Negative selects the 4-tap mobile filter. Zero preserves 3x3 PCF.
    pub shadow_softness: f32
    // A cheaper, bilinearly weighted 2x2 PCF filter. The comparison still
    // happens on the decoded depth of each tap before interpolation.
    pub shadow_bilinear: bool
    // An optional minimum radius in world units for outdoor perspective views.
    pub shadow_min_radius: f32
    shadow_color, shadow_depth: gfx.Texture
    shadow_target: gfx.Target
    shadow_sampler: gfx.Sampler
    shadow_width: u32
    shadow_matrix: Matrix
    shadow_radius, shadow_texel: f32
    instance_offset: u32
    capacity, serial: int
    lods_off: bool
    pixel_scale: f32
    dynamic_vertices: list[PackedVertex]
    memory: arena
    queue: list[Queued] in memory
    queue_pending: bool
    retired_meshes: list[Mesh] in memory
    retired_textures: list[gfx.Texture] in memory
    reductions: list[Reduction] in memory
    instances: list[Instance] in memory
    order: list[i32] in memory
    order_tmp: list[i32] in memory
    reflection_order: list[i32] in memory
    cover: list[f32] in memory
    cover_axes: u64
    pub camera: Camera
    low_mist: vec4
    primary_sight, secondary_sight: vec4
    pub sun, light, ambient, shade, fog_color, fog, grid, grid_origin, grid_x, grid_y, grid_z, grid_focus: vec4
    pub sky_top, sky_bottom: vec4
    pub backplate: Backplate
    pub atmosphere: Atmosphere
    pub hemisphere_light: bool
    // Wrap diffuse light around the terminator (0 = Lambert).
    pub light_wrap: f32
    // x controls desaturation and y controls dimming. {0, 0} preserves the original colors.
    pub color_grade: vec2
    // Radial perspective and corner falloff on the 3D image only, both 0..1.
    pub camera_lens: vec2
    // Optional camera controls. Zero keeps the direct, unfiltered path.
    pub lens_bloom, air_scatter, headlamp: f32
    // Contrast-directed edge smoothing in the composite pass, 0 to 1.
    pub edge_smoothing: f32
    // Brush radius in source pixels, strength of interior seams (0..1).
    pub ink: vec2
    // Blend soft sampling with texel snapping in the scene pass only.
    pub pixel_snap: f32
    pub render_scale: f32
    resolution: framebudget.Resolution
    pub offscreen: bool
    point_pos: vec4[8] // point lights for this frame, reset by clear_lights
    point_col: vec4[8]
    point_count: int
    light_focus: LightFocus
    opening, opening_inward, opening_color: vec4[3]
    opening_count: int
    pub stats: Stats
    pub last_stats: Stats
    matrix: Matrix
    depth_axis: vec3
    pub active: bool
    resources_closed: bool
}

fun packed_attributes() -> list[gfx.Attr] {
    attrs: list[gfx.Attr] = {{location: 0, components: 3, offset: 0}, {location: 1, components: 4, offset: 12, format: gfx.AttributeFormat.UNorm8}, {location: 2, components: 2, offset: 16, format: gfx.AttributeFormat.Half}}
    for i in 0..8 {
        attrs.push({location: u32(i + 3), components: 4, offset: u32(i * 16), instance: true})
    }
    return attrs
}

file fun surface_pipeline(gpu: &gfx.Device, code: &Code, attrs: &list[gfx.Attr], i: int, culling: gfx.Cull) -> gfx.Pipeline or string {
    return gfx.pipeline(gpu, code.vertex, i >= 4 ? ((i & 2) != 0 ? code.glow_grid : code.glow) : ((i & 2) != 0 ? code.grid : code.lit), u32(size_of(PackedVertex)), attrs,
        {
            instance_stride: u32(size_of(Instance)), blocks: {{name: "Camera", slot: 0}}, bindings: {{name: "SPIRV_Cross_Combinedatlaslinear_sampler", texture_slot: 1, sampler_slot: 2}, {name: "SPIRV_Cross_Combinedshadow_mapshadow_sampler", texture_slot: 3, sampler_slot: 4}, {name: "SPIRV_Cross_Combinedlightmaplightmap_sampler", texture_slot: 5, sampler_slot: 6}},
            blend: (i & 1) == 0 ? gfx.Blend.Opaque : gfx.Blend.Alpha, cull: culling, depth_test: true, depth_write: (i & 1) == 0
    })
}

file fun depth_pipeline(gpu: &gfx.Device, code: &Code, attrs: &list[gfx.Attr], i: int, culling: gfx.Cull, veil: bool = false) -> gfx.Pipeline or string {
    bindings: list[gfx.Binding]
    if i == 1 {
        bindings.push({name: "SPIRV_Cross_Combinedatlaslinear_sampler", texture_slot: 1, sampler_slot: 2})
    }
    return gfx.pipeline(gpu, code.vertex, veil ? (i == 0 ? code.shell : code.peel) : (i == 0 ? code.shadow : code.shadow_cutout), u32(size_of(PackedVertex)), attrs,
        {
            instance_stride: u32(size_of(Instance)), blocks: {{name: "Camera", slot: 0}}, bindings: bindings, blend: veil ? gfx.Blend.Alpha : gfx.Blend.Opaque, depth_test: true, depth_write: true, cull: culling
    })
}

file fun surface_slot(r: &Renderer, transparent, blend: bool) -> int =
(r.grid.x > 0 ? 2 : 0) + (transparent ? 1 : 0) + (r.glow_on && !blend ? 4 : 0)

file fun veil_slot(r: &Renderer, two_sided: bool) -> int =
(two_sided ? 1 : 0) + (r.glow_on ? 2 : 0)

// The two common front-face pipelines are warm at open(). Allocate
// additional passes and variants once, when a frame first needs them.
file fun prepare_variants(r: *Renderer) -> void or string {
    for flag in 0..4 {
        // As with surface_slot, glow can be enabled after submission.
        if flag < 2 && (r.veil_needed & (1 << flag)) != 0 {
            depth := veil_slot(r, flag == 1)
            if r.veil_depth[depth] == gfx.empty_pipeline() {
                face := flag == 0 ? gfx.Cull.Back : gfx.Cull.None
                r.veil_depth[depth] = depth_pipeline(r.gpu, shader_code(r.compact), packed_attributes(), depth >> 1, face, veil: true)?
            }
        }
        bit := 1 << flag
        if ((r.sides_needed | r.front_needed) & bit) == 0 {
            continue
        }
        key := surface_slot(r, (flag & 1) != 0, (flag & 2) != 0)
        if (r.front_needed & bit) != 0 && r.pipelines[key] == gfx.empty_pipeline() {
            r.pipelines[key] = surface_pipeline(r.gpu, shader_code(r.compact), packed_attributes(), key, gfx.Cull.Back)?
        }
        if (r.sides_needed & bit) != 0 && r.both[key] == gfx.empty_pipeline() {
            r.both[key] = surface_pipeline(r.gpu, shader_code(r.compact), packed_attributes(), key, gfx.Cull.None)?
        }
    }
    if r.shadow_ready {
        key := r.glow_on ? 1 : 0
        if r.shadow_casters[0] > 0 && r.shadow_pipeline[key] == gfx.empty_pipeline() {
            r.shadow_pipeline[key] = depth_pipeline(r.gpu, shader_code(r.compact), packed_attributes(), key, gfx.Cull.Back)?
        }
        if r.shadow_casters[1] > 0 && r.both_shadow[key] == gfx.empty_pipeline() {
            r.both_shadow[key] = depth_pipeline(r.gpu, shader_code(r.compact), packed_attributes(), key, gfx.Cull.None)?
        }
    }
    return ok
}

// Compile the common extra variants while the loading screen is visible.
// Each handle goes into its normal cache and is released by close(), even
// after a partially failed warmup. The two front variants already exist.
pub fun prewarm(r: *Renderer) -> void or string {
    if r.resources_closed || r.gpu == gfx.empty_device() {
        return fail "model.prewarm: renderer is closed"
    }
    for i in 0..2 {
        if r.both[i] == gfx.empty_pipeline() {
            r.both[i] = surface_pipeline(r.gpu, shader_code(r.compact), packed_attributes(), i, gfx.Cull.None)?
        }
    }
    if r.shadow_pipeline[0] == gfx.empty_pipeline() {
        r.shadow_pipeline[0] = depth_pipeline(r.gpu, shader_code(r.compact), packed_attributes(), 0, gfx.Cull.Back)?
    }
    if r.both_shadow[0] == gfx.empty_pipeline() {
        r.both_shadow[0] = depth_pipeline(r.gpu, shader_code(r.compact), packed_attributes(), 0, gfx.Cull.None)?
    }
    return ok
}

// compact skips edit-grid, cutout and probe pipelines. It keeps sun,
// point lights, fog, emission, gloss, baked lighting, texture alpha and
// the nearest-layer veil for opaque surfaces using Paint.Plain.
// Opt into depth_sky for a direct scene with a clear depth of 1. The
// full-screen sky then fills gaps left by opaque geometry before alpha.
pub fun open(gpu: &gfx.Device, capacity: int = 1024, single_layer: bool = false, compact: bool = false, depth_sky: bool = false) -> Renderer or string {
    if capacity > 2147483647 {
        return fail "model.open: очередь не помещается в 32-битный индекс"
    }
    r := empty_renderer()
    r.gpu = gpu
    r.depth_sky = depth_sky
    r.capacity = math.max(capacity, 1)
    r.camera = camera_iso({})
    r.sun = {-0.4, -1, -0.6, 0}
    r.light = {1, 1, 1, 1}
    r.ambient = {0.35, 0.35, 0.4, 1}
    r.shade = {0.45, 0.45, 0.25, 1.1}
    r.shadow_strength = 1
    r.render_scale = 1
    r.compact = compact
    when build.model_compact_only {
        r.compact = true
    }
    code := shader_code(r.compact)
    attrs := packed_attributes()
    for i in 0..2 {
        switch p in surface_pipeline(gpu, &code, &attrs, i, gfx.Cull.Back) {
        case ok:
            r.pipelines[i] = p
        case fail:
            close(*r)
            return fail p
        }
    }
    if single_layer {
        switch result in gfx.pipeline(gpu, code.vertex, code.shell, u32(size_of(PackedVertex)), &attrs,
            {
                instance_stride: u32(size_of(Instance)), blocks: {{name: "Camera", slot: 0}},
                blend: gfx.Blend.Alpha, depth_test: true, depth_write: true, cull: gfx.Cull.Back
        }) {
        case ok:
            r.shell_pipeline = result
        case fail:
            close(*r)
            return fail result
        }
    }
    switch result_value_2 in gfx.pipeline(gpu, code.composite_vertex, code.composite_fragment, u32(size_of(QuadVertex)),
        {
            {
                location: 0, components: 2, offset: 0
            }, {location: 1, components: 2, offset: 8}
        },
        {
            blocks: {{name: "Background", slot: 0}}, bindings: {{name: "SPIRV_Cross_Combinedatlaslinear_sampler", texture_slot: 1, sampler_slot: 2}, {name: "SPIRV_Cross_Combinedcloudscloud_sampler", texture_slot: 3, sampler_slot: 4}}
    }) {
    case fail:
        ce := result_value_2

        close(*r)
        return fail ce

    case ok:
        composite := result_value_2

        r.composite = composite
        switch result_value_3 in gfx.pipeline(gpu, code.composite_vertex, code.sky_fragment, u32(size_of(QuadVertex)),
            {
                {
                    location: 0, components: 2, offset: 0
                }, {location: 1, components: 2, offset: 8}
            },
            {
                depth_test: depth_sky, depth_write: false,
                blocks: {{name: "Sky", slot: 0}}, bindings: {{name: "SPIRV_Cross_Combinedcloudscloud_sampler", texture_slot: 3, sampler_slot: 4}}
        }) {
        case fail:
            sky_error := result_value_3

            close(*r)
            return fail sky_error

        case ok:
            sky := result_value_3

            r.sky = sky
            switch result_value_4 in gfx.buffer(gpu, gfx.Stream.Vertex, list[QuadVertex]{{pos: {-1, -1}, uv: {0, 1}}, {pos: {3, -1}, uv: {2, 1}}, {pos: {-1, 3}, uv: {0, -1}}}) {
            case fail:
                qe := result_value_4

                close(*r)
                return fail qe

            case ok:
                quad := result_value_4

                r.quad = quad
                switch result_value_5 in gfx.texture(gpu, 1, 1, gfx.Format.RGBA8, {255, 255, 255, 255}) {
                case fail:
                    we := result_value_5

                    close(*r)
                    return fail we

                case ok:
                    white := result_value_5

                    r.white = white
                    switch result_value_6 in gfx.sampler(gpu) {
                    case fail:
                        se := result_value_6

                        close(*r)
                        return fail se

                    case ok:
                        sampler := result_value_6

                        r.sampler = sampler
                        switch filtered in gfx.sampler(gpu, mipmaps: true) {
                        case fail:
                            close(*r)
                            return fail filtered
                        case ok:
                            r.mip_sampler = filtered
                        }
                        reset_queue(*r)
                        policy := services.performance()
                        if policy.prewarm_shaders {
                            switch error in prewarm(*r) {
                            case fail:
                                close(*r)
                                return fail error
                            case ok:
                            }
                        }
                        if policy.min_render_scale > 0 && policy.min_render_scale < 1 {
                            _ = dynamic_resolution(*r, services.render_fps(), f32(policy.min_render_scale))
                        }
                        return ok r
                    }
                }
            }
        }
    }
}

fun release_target(r: *Renderer) {
    _ = gfx.free_target(r.gpu, r.target)
    _ = gfx.free_texture(r.gpu, r.depth)
    _ = gfx.free_texture(r.gpu, r.color)
    r.target = gfx.empty_target()
    r.depth = gfx.empty_texture()
    r.color = gfx.empty_texture()
    r.width = 0
    r.height = 0
}

file fun release_resources(r: *Renderer) {
    if r.resources_closed || r.gpu == gfx.empty_device() {
        return
    }
    if framebudget.dynamic(r.resolution) {
        _ = dynamic_resolution(*r, 0)
    }
    r.resources_closed = true
    finish_retirements(*r)
    close_surfaces(r.gpu, *r.surfaces)
    for _, texture in &r.textures {
        _ = gfx.free_texture(r.gpu, texture)
    }
    r.textures.clear()
    for h, buffers in &r.allocations {
        _ = gfx.free_buffer(r.gpu, buffers.vertices)
        _ = gfx.free_buffer(r.gpu, buffers.indices)
    }
    r.allocations.clear()
    r.meshes.clear()
    r.aspects.clear()
    r.meshlet_plans.clear()
    release_target(*r)
    release_shadow(*r)
    release_magnifier(*r)
    if r.shell_pipeline != gfx.empty_pipeline() {
        _ = gfx.free_pipeline(r.gpu, r.shell_pipeline)
    }
    release_reflection(*r)
    for p in &r.veil_depth {
        if p != gfx.empty_pipeline() {
            _ = gfx.free_pipeline(r.gpu, p)
        }
    }
    for p in &r.both {
        if p != gfx.empty_pipeline() {
            _ = gfx.free_pipeline(r.gpu, p)
        }
    }
    for p in &r.both_shadow {
        if p != gfx.empty_pipeline() {
            _ = gfx.free_pipeline(r.gpu, p)
        }
    }
    for p in &r.shadow_pipeline {
        if p != gfx.empty_pipeline() {
            _ = gfx.free_pipeline(r.gpu, p)
        }
    }
    for pipeline in &r.pipelines {
        if pipeline != gfx.empty_pipeline() {
            _ = gfx.free_pipeline(r.gpu, pipeline)
        }
    }
    _ = gfx.free_pipeline(r.gpu, r.sky)
    _ = gfx.free_pipeline(r.gpu, r.composite)
    _ = gfx.free_buffer(r.gpu, r.quad)
    _ = gfx.free_texture(r.gpu, r.white)
    _ = gfx.free_sampler(r.gpu, r.sampler)
    _ = gfx.free_sampler(r.gpu, r.mip_sampler)
}

@drop
file fun release(r: *Renderer) {
    release_resources(*r)
}

pub fun close(r: *Renderer) {
    release_resources(*r)
    r = empty_renderer()
}

fun finite(v: &vec3) -> bool {
    return math.abs(v.x) <= 3.402823466e38 && math.abs(v.y) <= 3.402823466e38 && math.abs(v.z) <= 3.402823466e38
}

fun packed_normal(v: f32) -> u8 {
    return u8(math.clamp(v, f32(-1), f32(1)) * 127 + 128.5)
}

// 255 for an exposed vertex, lower values for cavities.
fun packed_occlusion(v: f32) -> u8 {
    return u8(255.5 - math.clamp(v, f32(0), f32(1)) * 255)
}

pub fun mesh(r: *Renderer, vertices: &list[Vertex], indices: &list[u32]) -> Mesh or string {
    builder: MeshBuilder
    append(*builder, vertices, indices)?
    handles := upload(*r, &builder)?
    return ok handles[0]
}

pub fun free(r: *Renderer, mesh: &Mesh) -> void or string {
    return release_mesh(*r, mesh)
}

// Check the entire owned tree before removing any child. An independently
// selected range can be queued as a shadow mesh for a different object.
fun mesh_pending(r: &Renderer, mesh: &Mesh) -> bool {
    if !r.queue_pending || !r.meshes.has(mesh) {
        return false
    }
    for q in &r.queue {
        if q.source == mesh || q.mesh == mesh || (q.caster && q.shadow_mesh == mesh) {
            return true
        }
    }
    children := r.meshes[mesh].lod
    for child in &children {
        if child != (Mesh{}) && mesh_pending(r, child) {
            return true
        }
    }
    side := r.meshes[mesh].aspects
    if r.aspects.has(side) {
        views := r.aspects[side].child
        for child in &views {
            if child != (Mesh{}) && mesh_pending(r, child) {
                return true
            }
        }
    }
    return false
}

fun can_release_mesh(r: &Renderer, mesh: &Mesh) -> void or string {
    if !r.meshes.has(mesh) {
        return fail "model.free: устаревшая или чужая ручка"
    }
    if mesh_pending(r, mesh) {
        return fail "model.free: сетка ещё используется в текущем кадре"
    }
    return ok
}

// Asset and assembly destructors consume the owner even when called
// between draw and record. Retain those handles needed by the queue
// until the next reset, including reset on an abandoned frame or close.
fun retire_mesh(r: *Renderer, mesh: &Mesh) {
    if mesh_pending(&r, mesh) {
        r.retired_meshes.push(mesh)
    } else if r.meshes.has(mesh) {
        _ = release_idle_mesh(*r, mesh)
    }
}

fun queued_texture(r: &Renderer, texture: &gfx.Texture) -> bool {
    for q in &r.queue {
        if q.texture == texture {
            return true
        }
    }
    return false
}

fun retire_texture(r: *Renderer, texture: gfx.Texture) {
    if r.queue_pending && queued_texture(r, texture) {
        r.retired_textures.push(texture)
    } else {
        _ = gfx.free_texture(r.gpu, texture)
    }
}

fun finish_retirements(r: *Renderer) {
    for i in 0..r.retired_meshes.len {
        mesh := r.retired_meshes[i]
        if r.meshes.has(mesh) {
            _ = release_idle_mesh(*r, mesh)
        }
    }
    r.retired_meshes.clear()
    for texture in &r.retired_textures {
        _ = gfx.free_texture(r.gpu, texture)
    }
    r.retired_textures.clear()
}

fun release_mesh(r: *Renderer, mesh: &Mesh) -> void or string {
    can_release_mesh(&r, mesh)?
    return release_idle_mesh(*r, mesh)
}

fun release_idle_mesh(r: *Renderer, mesh: &Mesh) -> void or string {
    material := r.meshes[mesh].material
    children := r.meshes[mesh].lod
    for child in &children {
        if child != (Mesh{}) && r.meshes.has(child) {
            release_idle_mesh(*r, child)?
        }
    }
    side := r.meshes[mesh].aspects
    if r.aspects.has(side) {
        children_by_view := r.aspects[side].child
        for alt in &children_by_view {
            if alt != (Mesh{}) && r.meshes.has(alt) {
                release_idle_mesh(*r, alt)?
            }
        }
        r.aspects.remove(side)
    }
    allocation := r.meshes[mesh].allocation
    if r.allocations[allocation].references == 1 {
        buffers := r.allocations[allocation]
        gfx.free_buffer(r.gpu, buffers.vertices)?
        gfx.free_buffer(r.gpu, buffers.indices)?
        r.allocations.remove(allocation)
    } else {
        if r.meshes[mesh].dynamic {
            // Ranges and LOD children may outlive the original in any order.
            previous := r.meshes[mesh].next_dynamic
            for r.meshes[previous].next_dynamic != mesh {
                previous = r.meshes[previous].next_dynamic
            }
            r.meshes[previous].next_dynamic = r.meshes[mesh].next_dynamic
        }
        r.allocations[allocation].references -= 1
    }
    if material != {} {
        drop_material(r.gpu, *r.surfaces, material)
    }
    clusters := r.meshes[mesh].meshlets
    if r.meshlet_plans.has(clusters) {
        r.meshlet_plans.remove(clusters)
    }
    r.meshes.remove(mesh)
    return ok
}

pub fun bounds(r: &Renderer, mesh: &Mesh) -> (vec3, vec3) or string {
    if item := r.meshes.get(mesh) {
        return ok {item.lo, item.hi}
    }
    return fail "model.bounds: устаревшая или чужая ручка"
}

// A 32-bit index covers the entire queue. The index and merge space
// together occupy at most six bytes per instance in the frame arena.
fun reset_queue(r: *Renderer) {
    r.queue_pending = false
    finish_retirements(*r)
    r.front_needed, r.sides_needed, r.veil_needed = 0, 0, 0
    r.shadow_ready = false
    r.shadow_casters = {}
    reset_surfaces(*r.surfaces)
    r.memory.reset()
    r.queue.reserve(r.capacity)
    r.instances.reserve(r.capacity)
    r.order.reserve(r.capacity)
    r.order_tmp.reserve(r.capacity / 2)
}

pub fun reserve(r: *Renderer, capacity: int) -> void or string {
    if capacity < 1 || capacity > 1048576 {
        return fail "model.reserve: capacity от 1 до 1048576"
    }
    if capacity > r.capacity {
        r.capacity = capacity
        reset_queue(*r)
    }
    return ok
}

// Optional diagnostics, sampled between draw calls before prepare.
// Return the new end cursor plus visible and shadow triangle counts
// since the previous cursor. A new frame starts at zero. This examines
// only the requested part of the queue and never forces a batch break.
// With depth, include veil and single-layer replays as in frame_budget.
// Charge an optional, already culled mesh as submitted by record_front.
pub fun queue_cost(r: &Renderer, first: int = 0, depth: bool = false, front: &Front = {}) -> int, int, int {
    visible, shadows := 0, 0
    filtered := visible_faces(front)
    if r.direct_pass || r.shadows_on && r.shadow_strength > 0 || r.reflection.active {
        filtered = 0
    }
    for i in math.clamp(first, 0, r.queue.len)..r.queue.len {
        q := &r.queue[i]
        if q.visible {
            faces := filtered > 0 && q.mesh == front.mesh ? filtered : int(r.meshes[q.mesh].count) / 3
            visible += faces * (depth && (q.veil || q.single_layer) ? 2 : 1)
        }
        if q.caster {
            shadows += int(r.meshes[q.shadow_mesh].count) / 3
        }
    }
    return r.queue.len, visible, shadows
}

pub fun lods(r: *Renderer, on: bool) {
    r.lods_off = !on
}

pub fun begin(r: *Renderer, width, height: f32, pixel_height: f32 = 0) {
    if framebudget.dynamic(r.resolution) {
        adjust_resolution(*r)
    }
    reset_queue(*r)
    r.stats = {}
    r.primary_sight, r.secondary_sight = {}, {}
    r.reflection.frame += 1
    r.reflection.active = false
    r.reflection.ready = false
    r.mirror_hidden = false
    r.mirror_only = false
    update_view(*r, width, height, pixel_height)
}

fun update_view(r: *Renderer, width, height, pixel_height: f32) {
    r.matrix = view_projection(r.camera, width, height)
    r.depth_axis = normalized(r.camera.target - r.camera.eye)
    r.shadow_matrix, r.shadow_radius, r.shadow_texel = sun_view(r.camera, r.sun.xyz, width, height, r.shadow_size > 0 ? r.shadow_size : 1024, r.shadow_min_radius)
    pixels := pixel_height > 0 ? pixel_height : height
    r.pixel_scale = r.camera.fov == 0 ? pixels / r.camera.size : pixels / (2 * math.tan(radians(r.camera.fov) / 2))
}

// Apparent diameter used by the automatic mesh LODs after begin().
pub fun projected_size(r: &Renderer, diameter, distance: f32) -> f32 {
    return diameter * r.pixel_scale / (r.camera.fov == 0 ? f32(1) : math.max(distance, f32(0.0001)))
}

// Diameter of an object in the current directional shadow map. The
// light camera is orthographic, so the answer does not depend on depth.
pub fun shadow_pixels(r: &Renderer, diameter: f32) -> f32 {
    return r.shadows_on && r.shadow_texel > 0 ? diameter / r.shadow_texel : 0
}

fun detail_level(pixels: f32) -> int = pixels < 18 ? 2 : pixels < 48 ? 1 : 0

fun mesh_at(r: &Renderer, item: &MeshData, fallback: Mesh, level: int) -> Mesh {
    for level > 0 {
        level -= 1
        if item.lod[level] != (Mesh{}) && r.meshes.has(item.lod[level]) {
            return item.lod[level]
        }
    }
    return fallback
}

file fun drawable(t: &Transform) -> bool {
    return finite(t.position) && finite(t.rotation) && finite(t.scale) && t.scale.x != 0 && t.scale.y != 0 && t.scale.z != 0
}

file fun world_bounds(item: &MeshData, transform: &Transform, i: &Instance) -> (vec3, f32) {
    center := transformed((item.lo + item.hi) / 2, i)
    radius := item.radius * math.max(math.abs(transform.scale.x), math.max(math.abs(transform.scale.y), math.abs(transform.scale.z)))
    return center, radius
}

// Physical pixels after begin(), using the same transformed sphere and
// frustum as draw(). Invisible instances do not request texture detail.
pub fun projected_mesh_size(r: &Renderer, mesh: &Mesh, transform: &Transform) -> f32 {
    if r.shadow_only || r.pixel_scale <= 0 || !drawable(transform) {
        return 0
    }
    if item := r.meshes.get(mesh) {
        inst := instance(transform, {}, {})
        center, radius := world_bounds(item, transform, inst)
        if visible(r.matrix, center, (item.hi - item.lo) * 0.5, inst) {
            return projected_size(r, 2 * radius, math.length(center - r.camera.eye))
        }
    }
    return 0
}

pub fun light(r: *Renderer, direction: &vec3, color: &vec4 = {1, 1, 1, 1}, ambient: &vec4 = {0.35, 0.35, 0.4, 1}) {
    d := normalized(direction)
    r.sun = {d.x, d.y, d.z, 0}
    r.light = color
    r.ambient = ambient
}

pub fun grid(r: *Renderer, cell: f32, bold: f32 = 10, dark: f32 = 1, coordinate: bool = false, origin: vec3 = {}, x: vec3 = {1, 0, 0}, y: vec3 = {0, 1, 0}, z: vec3 = {0, 0, 1}, focus: vec4 = {0, 0, 0, -1}) {
    r.grid = {math.max(cell, f32(0)), math.max(bold, f32(1)), math.clamp(dark, f32(0), f32(1)), coordinate ? f32(1) : f32(0)}
    // A single explicit frame for this renderer. Preserve the old world-zero
    // grid by default and clear the frame when leaving coordinate-grid mode.
    r.grid_origin = coordinate ? vec4{origin.x, origin.y, origin.z, 0} : vec4{}
    r.grid_x = coordinate ? vec4{x.x, x.y, x.z, 0} : vec4{1, 0, 0, 0}
    r.grid_y = coordinate ? vec4{y.x, y.y, y.z, 0} : vec4{0, 1, 0, 0}
    r.grid_z = coordinate ? vec4{z.x, z.y, z.z, 0} : vec4{0, 0, 1, 0}
    r.grid_focus = coordinate ? focus : vec4{0, 0, 0, -1}
}

// Add up to eight point lights for this frame. Light fades to zero at radius.
pub fun point_light(r: *Renderer, at: &vec3, color: &vec3, radius: f32, strength: f32 = 1) {
    if radius <= 0 {
        return
    }
    slot := light_slot(*r, at, radius, strength)
    if slot < 0 {
        return
    }
    r.point_pos[slot] = {at.x, at.y, at.z, radius}
    r.point_col[slot] = {color.x, color.y, color.z, strength}
}

// A soft contact shadow from a capsule in world coordinates. Coincident
// endpoints give a sphere. Shares the eight local light slots and has no
// effect on coverage, unlit materials or surfaces facing away from it.
pub fun capsule_shadow(r: *Renderer, a, b: &vec3, radius: f32, strength: f32 = 0.65) {
    if r.point_count >= 8 || radius <= 0 || strength <= 0 {
        return
    }
    d := b - a
    r.point_pos[r.point_count] = {a.x, a.y, a.z, -radius}
    r.point_col[r.point_count] = {d.x, d.y, d.z, math.min(strength, f32(1))}
    r.point_count += 1
}

// Up to three one-sided vertical windows add diffuse sky fill and soft
// reflections to nearby materials. size is the full width and height.
// Register after clear_lights(). No extra render pass or shadow texture.
pub fun window_light(r: *Renderer, centre: vec3, inward: vec2, size: vec2, tint: vec3, reach: f32, room_depth: f32 = 0) {
    if r.opening_count >= 3 || !(size.x > 0 && size.y > 0 && reach > 0.01 && math.dot(inward, inward) > 0.0001) || !finite(centre) || !finite(tint) {
        return
    }
    i := r.opening_count
    n := math.normalize(inward)
    r.opening[i] = {centre.x, centre.y, centre.z, reach}
    r.opening_inward[i] = {n.x, n.y, size.x * 0.5, size.y * 0.5}
    r.opening_color[i] = {tint.x, tint.y, tint.z, room_depth > 0.01 ? room_depth : reach}
    r.opening_count += 1
}

// Clear local lights at the start of the frame.
pub fun clear_lights(r: *Renderer) {
    r.point_pos = {}
    r.point_col = {}
    r.point_count = 0
    r.light_focus = {}
    r.opening = {}
    r.opening_inward = {}
    r.opening_color = {}
    r.opening_count = 0
}

// A shallow layer of fog. Height starts at the given world-space
// elevation. Reach is the distance past the near plane of the regular
// fog at which the layer attains its full opacity.
pub struct Mist {
    pub base, height, reach, opacity: f32
}

pub fun fog(r: *Renderer, color: &vec4, near: f32 = 20, far: f32 = 60, mist: Mist = {}) {
    r.low_mist = {}
    if mist.height > 0.001 && mist.reach > 0.001 && mist.opacity > 0 {
        r.low_mist = {mist.base + mist.height, 1 / mist.height, 1 / mist.reach, math.min(mist.opacity, f32(1))}
    }
    r.fog_color = color
    r.fog = {near, math.max(far, near + 0.01), 0, 0}
}

fun instance(t: &Transform, color, uv_rect: &vec4, basis: &Basis = {}) -> Instance {
    a, b, c := basis.a, basis.b, basis.c
    if !basis.ready {
        a, b, c = rotation_rows(t.rotation)
    }
    // n0.w is zero for alpha blending. Opaque instances store
    // 1 + 8 * aperture + 2 * paint style + camera dissolve.
    // Pair uses the next 255 blocks of eight for its second weight.
    normal_scale: vec3 = {1 / t.scale.x, 1 / t.scale.y, 1 / t.scale.z}
    return {
        m0: {a.x * t.scale.x, a.y * t.scale.y, a.z * t.scale.z, t.position.x},
        m1: {b.x * t.scale.x, b.y * t.scale.y, b.z * t.scale.z, t.position.y}, m2: {c.x * t.scale.x, c.y * t.scale.y, c.z * t.scale.z, t.position.z},
        n0: {a.x * normal_scale.x, a.y * normal_scale.y, a.z * normal_scale.z, color.w < 0.999 ? 0 : 1}, n1: {b.x * normal_scale.x, b.y * normal_scale.y, b.z * normal_scale.z, 0}, n2: {c.x * normal_scale.x, c.y * normal_scale.y, c.z * normal_scale.z, 0}, uv_rect: uv_rect, tint: color
    }
}

fun transformed(p: &vec3, i: &Instance) -> vec3 {
    v: vec4 = {p.x, p.y, p.z, 1}
    return {
        math.dot(i.m0, v), math.dot(i.m1, v), math.dot(i.m2, v)
    }
}

// Test the support point of the transformed local bounds along each
// frustum plane. A sphere the length of a railway, roof or floor includes
// many rooms behind the eye. Keep the old radius for on-screen LOD size.
fun visible(m: &Matrix, center, half: &vec3, i: &Instance) -> bool {
    planes: vec4[6] = {m.w + m.x, m.w - m.x, m.w + m.y, m.w - m.y, m.z, m.w - m.z}
    for p in &planes {
        offset := dot(p.xyz, center) + p.w
        if offset >= 0 {
            continue
        }
        // Transpose the linear part, not the inverse. This also works
        // with unequal or negative scales and rotated instances.
        n := i.m0.xyz * p.x + i.m1.xyz * p.y + i.m2.xyz * p.z
        reach := dot(vec3{math.abs(n.x), math.abs(n.y), math.abs(n.z)}, half)
        if offset + reach < -0.0001 {
            return false
        }
    }
    return true
}

// Conservative bounds for a batch, in world space after begin(). The
// main view only. Do not use this to discard off-screen shadow casters.
pub fun in_frustum(r: &Renderer, center, half: vec3) -> bool {
    return visible(r.matrix, center, half, {m0: {1, 0, 0, 0}, m1: {0, 1, 0, 0}, m2: {0, 0, 1, 0}})
}

// Three bending weights in the sign bits of a leaf chart. Keeps UV
// precision and vertex stride unchanged. Use with draw(sway: ...) and
// non-repeating UVs in [0,1]. The stem is fixed at weight zero.
pub fun flexible_uv(uv: vec2, weight: f32) -> vec2 {
    if weight < 0.25 {
        return uv
    }
    if weight < 0.75 {
        return {-math.max(f32(0.0001), uv.x), uv.y}
    }
    return {uv.x, -math.max(f32(0.0001), uv.y)}
}

// emission blends lit material toward its own colour (0..1), without changing
// the scene's lighting. surface_grid controls this instance's edit grid.
// Reference overlays can be excluded from the magnified view.
// Use repeat_uv: false for atlas charts whose outer edges meet another mesh.
// For terrain detail, terrain_chart = {west X, north Z, side in metres}
// projects a square map and its fine detail in world space over instances.
// With the default chart, mesh UVs and model-space detail are preserved.
// With mirror_tiles, uv_rect.xy sets offset and .zw sets the repeat count.
// With water_time, sheltered_water uses short, broken wavelets for
// quiet inlets. Texture alpha can fade reflections into the gravel bed
// near a bank. 1 is open water and 0.31 is the contact line. Alpha is
// independent of coverage. Calm water uses only the RGB depth colours.
// With glow enabled, alpha_emission: false keeps filtered cutout edges lit by the scene.
// sway.xy is the peak displacement in world XZ metres, sway.z the clock
// in seconds. Animated foliage charts use the whole texture. A positive
// foliage_range thins cutouts near the edge of a streamed grass patch.
// The range is measured from the eye in world units, independently of the
// mesh pivot, so two adjacent tiles never show a seam. For non-emissive
// cutouts foliage_start can fade in a second layer between 58% and 100%
// of that distance. Give its outer edge with foliage_range. For canopies
// foliage_clearance instead clears leaves in front of a following camera
// in the colour pass, preserving the shade cast by the branches.
// dissolve is a screen-door fade for opaque occluders. 1 hides an object
// from the camera while preserving its contribution to the shadow map.
// Veil resolves overlapping occluders in a shared depth pass. Primary and
// Secondary keep the silhouette outside the sight line intact, even at 1.
// Pair uses dissolve and secondary_dissolve for the two lines. Overlap
// takes the clearer of the two, never two coats of blended foreground.
// An unset sight line leaves the object visible. Illustrated paint
// retains screen-door coverage so the line guide survives.
// solid_studio adds softbox reflections to untextured metal/roughness
// materials. Their tint is supplied in the usual display colour space.
// solid_weave is the optional thread pitch in local model units on flat
// composite faces. The default zero keeps a homogeneous surface.
// detail_weight biases only the frame budget's visible mesh choice.
// A high weight can still step down when there is no cheaper way to fit.
// keep_shadow preserves a visible subject's caster during the optional
// shadow trim. It still allows independent colour and shadow LODs.
pub fun draw(r: *Renderer, mesh: &Mesh, transform: &Transform = identity(), color: &vec4 = {1, 1, 1, 1}, texture: &gfx.Texture = gfx.empty_texture(), uv_rect: &vec4 = {0, 0, 1, 1}, emission: f32 = 0, surface_grid: bool = true, magnified: bool = true, cast_shadow: bool = true, repeat_uv: bool = true, alpha_emission: bool = true, palette_tiles: int = 0, terrain_detail_meters: f32 = 0, surface_gloss: bool = false, solid_metalness: f32 = -1, solid_roughness: f32 = 0.5, blend_texture_alpha: bool = false, environment_map: bool = false, single_layer: bool = false, translucent_sheen: bool = false, anisotropic: bool = false, water_time: f32 = -1, calm_water: bool = false, snow_cover: bool = false, dissolve: f32 = 0, mirror_tiles: bool = false, lightmapped: bool = false, palette_density: f32 = 1, basis: &Basis = {}, paint: Paint = Paint.Plain, skin_diffuse: bool = false, water_flow: vec3 = {}, terrain_wetness: f32 = 0, palette_scale: bool = false, sway: vec3 = {}, foliage_range: f32 = 0, terrain_layers: bool = false, foliage_clearance: f32 = 0, shadow_mesh: Mesh = {}, two_sided: bool = false, miter: &Miter = {}, shoreline: bool = false, solid_studio: bool = false, aperture: Aperture = Aperture.Whole, terrain_chart: vec3 = {}, secondary_dissolve: f32 = 0, sheltered_water: bool = false, axial_radius: f32 = 0, coastal_ground: bool = false, keep_detail: bool = false, detail_weight: f32 = 1, terrain_macro_meters: f32 = 0, foliage_start: f32 = 0, solid_weave: f32 = 0, position, rotation, scale: vec3? = none, keep_shadow: bool = false) -> void or string {
    // A complete transform remains accepted for existing scene code.
    // Individual overrides are useful when only a position or angle changes.
    pose := Transform{position: position or transform.position, rotation: rotation or transform.rotation, scale: scale or transform.scale}
    if !(detail_weight > 0 && detail_weight < 3.4e38) {
        return fail "model.draw: вес детализации должен быть положительным конечным числом"
    }
    // A two-material terrain intersecting an open water plane at world Y=0.
    // No extra uniform, sampler or alternate shader pipeline is needed.
    if terrain_macro_meters != 0 && (!terrain_layers || terrain_chart != vec3{} || !(terrain_macro_meters > terrain_detail_meters && terrain_macro_meters >= 0.01 && terrain_macro_meters < 3.4e38)) {
        return fail "model.draw: крупный рисунок требует слоистой карты без проекции и шага больше детального"
    }
    if coastal_ground && (terrain_layers || palette_tiles != 0 || lightmapped || terrain_chart != vec3{} || !(terrain_detail_meters > 0 && terrain_detail_meters < 3.4e38) || texture == gfx.empty_texture()) {
        return fail "model.draw: укажите двухслойную текстуру берега и шаг рельефа"
    }
    if aperture == Aperture.Pair {
        // Passing only one weight must behave just like a single ray.
        dissolve, aperture, secondary_dissolve = sight_fade(dissolve, secondary_dissolve)
    } else if secondary_dissolve != 0 {
        return fail "model.draw: второй коэффициент прозрачности применяется только с Aperture.Pair"
    }
    if terrain_chart != vec3 {} && (!finite(terrain_chart) || terrain_chart.z < 0.00001 || !(terrain_detail_meters > 0 && terrain_detail_meters < 3.4e38) || palette_tiles != 0 || lightmapped || texture == gfx.empty_texture()) {
        return fail "model.draw: для проекции рельефа нужны карта, размер участка и шаг материала"
    }
    if sheltered_water && (water_time < 0 || shoreline || palette_tiles > 0 || terrain_detail_meters > 0 || lightmapped || mirror_tiles || sway != vec3{}) {
        return fail "model.draw: для тихой воды нужна горизонтальная поверхность с прямыми UV"
    }
    if shoreline && (water_time < 0 || palette_tiles > 0 || terrain_detail_meters > 0 || lightmapped || uv_rect != vec4{0, 0, 1, 1}) {
        return fail "model.draw: для береговой зоны нужна вода с прямыми UV без световой карты"
    }
    // Compact materials can blend the nearest opaque veil, but never
    // discard individual fragments to simulate a screen-door fade.
    screen_door := dissolve > 0 && (aperture == Aperture.Whole || paint != Paint.Plain)
    if r.compact && (r.glow_on || r.grid.x > 0 || environment_map || solid_metalness >= 0 || translucent_sheen || skin_diffuse || r.air_scatter > 0 || r.headlamp > 0 || water_time >= 0 || terrain_layers || sway != vec3{} || foliage_range > 0 || foliage_clearance > 0 || snow_cover || screen_door) {
        return fail "model.draw: выбранному материалу или освещению нужен полный набор шейдеров"
    }
    if two_sided && single_layer {
        return fail "model.draw: single_layer требует отсечения обратных граней"
    }
    if single_layer && r.shell_pipeline == gfx.empty_pipeline() {
        return fail "model.draw: включите single_layer в model.open"
    }
    if item := r.meshes.get(mesh) {
        external_vertex := false
        if item.material != {} {
            p := &r.surfaces.programs[r.surfaces.materials[item.material].program]
            external_vertex = p.custom_vertex
            if p.textured != (texture != gfx.empty_texture()) {
                return fail "model.draw: набор текстур не совпадает с программой шейдера"
            }
            if external_vertex && r.shadows_on && cast_shadow && shadow_mesh == (Mesh{}) {
                return fail "model.draw: для своей вершинной стадии укажите shadow_mesh или cast_shadow: false"
            }
            if single_layer || dissolve != 0 || sway != (vec3{}) || axial_radius != 0 || water_time >= 0 ||
            miter != (Miter{}) || lightmapped || palette_tiles != 0 || terrain_detail_meters != 0 ||
            foliage_range != 0 || foliage_clearance != 0 || foliage_start != 0 || terrain_layers || mirror_tiles ||
            environment_map || solid_metalness >= 0 || surface_gloss || translucent_sheen || anisotropic || snow_cover ||
            skin_diffuse || emission != 0 || paint != Paint.Plain {
                return fail "model.draw: параметры встроенного материала несовместимы с пользовательской программой"
            }
        }
        r.stats.queued += 1
        if !drawable(pose) {
            // Skip the individual object if its transform contains NaN or its scale is zero.
            r.stats.skipped += 1
            return ok
        }
        i := instance(pose, color, uv_rect, basis)
        if blend_texture_alpha {
            i.n0.w = 0
        } else if i.n0.w > 0 && r.ink.x > 0 {
            i.n0.w += 2 * f32(int(paint))
        }
        // A custom program owns its UV rectangle and tint. Skip the stock
        // material flags and texture-specific encoding in this case.
        if item.material == {} {
            i.n1.w = emission > 0 ? math.min(emission, f32(1)) : f32(0)
            i.n2.w = (surface_grid ? f32(0) : f32(1)) + (repeat_uv ? f32(0) : f32(2)) + (alpha_emission ? f32(0) : f32(4))
            // A palette mesh stores a material index at each UV cell centre. The
            // fragment shader maps its cell in model space, including on rotating parts.
            if terrain_layers && (palette_tiles != 0 || !(terrain_detail_meters > 0 && terrain_detail_meters < 3.4e38) || texture == gfx.empty_texture()) {
                return fail "model.draw: задайте размер и текстуру слоёв рельефа"
            }
            if palette_tiles > 0 {
                i.uv_rect.x = palette_scale ? f32(-1) : math.clamp(palette_density, f32(0.001), f32(1024))
                i.uv_rect.w = f32(palette_tiles)
                i.n2.w += 8
            } else if terrain_detail_meters > 0 {
                // Macro albedo in RGB, tileable ground and exposed rock detail
                // in the left and right halves of alpha respectively.
                i.uv_rect.y = math.clamp(terrain_wetness, f32(0), f32(1)) + (coastal_ground ? 2 : 0)
                // The seven-layer chart uses the outer row and column of
                // a 4x4 atlas. Keep the two-layer layout for older materials.
                i.uv_rect.w = terrain_layers ? -terrain_detail_meters : terrain_detail_meters
                if terrain_layers {
                    // The layered path uses world coordinates in the fragment
                    // stage. Reserve X for an optional second, coarser scale.
                    i.uv_rect.x = terrain_macro_meters > 0 ? 1 / terrain_macro_meters : f32(0)
                }
                i.n2.w += 16
                if terrain_chart.z > 0 {
                    // The rectangle now holds X, negative scale, Z and period.
                    // Keep wetness below the lowest flag in the float instance.
                    // The vertex shader separates it before interpolation.
                    i.n2.w += 0.25 * i.uv_rect.y
                    i.uv_rect.x = terrain_chart.x
                    i.uv_rect.z = terrain_chart.y
                    i.uv_rect.y = -1 / terrain_chart.z
                }
            } else if mirror_tiles && !environment_map && solid_metalness < 0 {
                // Select the fourth mutually exclusive UV layout. Keep the low
                // three flags intact. The rectangle now describes a texture period.
                i.n2.w += 24
            }
            // In gloss atlases alpha controls highlight breadth and strength.
            // Terrain already owns its alpha channel for repeating ground detail.
            // Untextured materials carry reflectance parameters in the unused UV rectangle.
            // The bottom five bits hold coordinates, cutout and grid flags.
            // 256..287 is dielectric sheen, 288..319 water, 320..351 snow,
            // 352..383 diffuse skin, 384..391 deforming foliage,
            // 416..447 skin with local gloss, 448..479 blended banks,
            // 480..511 sheltered water. Sampling flags start at 512.
            // A horizontal water surface samples its bathymetric colour map with
            // the ordinary UV rectangle. Keep the wave phase bounded so mobile
            // mediump varyings do not quantise it progressively over a long game.
            if water_time >= 0 && palette_tiles == 0 && terrain_detail_meters <= 0 {
                // Shoreline vertices reuse the cavity byte for the dry fraction.
                // The default UV offset carries the matching land emission, so
                // the lake and land can meet on a single row of triangles.
                i.n2.w += shoreline ? 448 : sheltered_water ? 480 : 288
                if shoreline {
                    i.uv_rect.x = math.clamp(emission, f32(0), f32(1))
                }
                i.n1.w = calm_water ? -1 : math.mod(water_time, f32(32)) * 0.19634954085
            } else if skin_diffuse && palette_tiles == 0 && terrain_detail_meters <= 0 {
                i.n2.w += surface_gloss && texture != gfx.empty_texture() ? 416 : 352
            } else if translucent_sheen && palette_tiles == 0 && terrain_detail_meters <= 0 {
                i.n2.w += 256
            } else if environment_map && texture != gfx.empty_texture() && palette_tiles == 0 && terrain_detail_meters <= 0 {
                // An equirectangular probe occupies the regular texture slot.
                // No extra sampler or binding for ordinary game materials.
                // Flow is measured in metres in XZ. A positive third component
                // selects water and controls wind strength. Static probes use 0.
                i.uv_rect = {water_flow.x, math.clamp(solid_roughness, f32(0), f32(1)), water_flow.y, math.clamp(water_flow.z, f32(0), f32(1))}
                i.n2.w += 128
            } else if solid_metalness >= 0 && texture == gfx.empty_texture() && palette_tiles == 0 && terrain_detail_meters <= 0 {
                i.uv_rect.x = math.clamp(solid_metalness, f32(0), f32(1))
                i.uv_rect.y = math.clamp(solid_roughness, f32(0.14), f32(1))
                i.uv_rect.z = solid_studio ? f32(1) : f32(0)
                i.uv_rect.w = solid_weave > 0 ? -1 / math.max(f32(0.000001), solid_weave) : f32(0)
                i.n2.w += 64
            } else if surface_gloss && terrain_detail_meters <= 0 {
                i.n2.w += 32
            }
            // Settled snow is opt-in for matte solids, cutouts and terrain. Never
            // reinterpret a water phase, environment probe or gloss parameter.
            if snow_cover && i.n2.w < 32 {
                i.n2.w += 320
            }
            // Elongated sampling is opt-in. The vertex stage removes this bit
            // before the material crosses a mediump varying.
            if !r.compact && anisotropic && gfx.texture_mipmapped(texture) && !environment_map && palette_tiles == 0 {
                i.n2.w += 512
            }
            // Lightmapped meshes carry chart UVs in the compact vertex and project
            // their tiling albedo in world space. The old instance layout is unchanged.
            if lightmapped {
                if !mirror_tiles || r.lightmap == gfx.empty_texture() || palette_tiles != 0 || terrain_detail_meters > 0 || environment_map || solid_metalness >= 0 {
                    return fail "model.draw: для запечённого света требуется атлас и зеркальная развёртка"
                }
                i.n2.w += 1024
            }
        }
        fit: vec2
        if miter.length != 0 || miter.start != 0 || miter.end != 0 || miter.rise != 0 {
            if palette_tiles <= 0 || item.strand_radius > 0 || lightmapped {
                return fail "model.draw: для стыков нужен профиль с палитрой"
            }
            fit = set_miter(*i, miter, item.lo, item.hi)?
        }
        center, radius := world_bounds(item, pose, i)
        veil := false
        if dissolve > 0 && i.n0.w > 0.5 {
            veil = aperture != Aperture.Whole && i.n0.w < 2.5
            i.n0.w += math.min(f32(1), dissolve) + 8 * f32(int(aperture))
            if aperture == Aperture.Pair {
                i.n0.w += 8 * math.round(255 * math.saturate(secondary_dissolve))
            }
        }
        half := (item.hi - item.lo) * 0.5
        if fit.x > 0 || fit.y > 0 {
            // The box follows the linear rise. A lateral miter moves along
            // the flat axis, so cancel its vertical travel in the bound.
            radius += fit.x * math.abs(pose.scale.z) + half.z * fit.y * math.abs(pose.scale.y)
            half.y += fit.x * fit.y
            half.z += fit.x
        }
        if foliage_start != 0 && !(foliage_start > 0 && foliage_start < foliage_range && emission == 0) {
            return fail "model.draw: ближняя граница травы требует большей дальности и материала без свечения"
        }
        if sway != vec3 {} || foliage_range != 0 || foliage_clearance != 0 {
            if !(foliage_clearance >= 0 && foliage_clearance < 3.4e38) || foliage_clearance != 0 && foliage_range != 0 {
                return fail "model.draw: задайте одну положительную дистанцию для листвы"
            }
            if !(foliage_range >= 0 && foliage_range < 3.4e38) || (foliage_range > 0 || foliage_clearance > 0) && (alpha_emission || blend_texture_alpha || i.n0.w < 0.5 || texture == gfx.empty_texture()) {
                return fail "model.draw: дальность листвы требует непрозрачного атласа с вырезами"
            }
            if !finite(sway) || item.strand_radius > 0 || i.n2.w >= 8 || uv_rect != vec4 {
                0, 0, 1, 1
            } || repeat_uv{
                return fail "model.draw: для изгиба нужна плоская карта UV без повтора"
            }
            // Clip an expanded box even under rotated, non-uniform scale.
            margin := math.length(sway.xy)
            half += vec3{margin, margin, margin} / vec3{math.abs(pose.scale.x), math.abs(pose.scale.y), math.abs(pose.scale.z)}
            radius += margin
            i.uv_rect = {sway.x, sway.y, sway.z, foliage_range - foliage_clearance}
            if foliage_start > 0 {
                i.n1.w = -foliage_start
            }
            i.n2.w += 384
        }
        if axial_radius != 0 {
            extent := axial_radius * pose.scale.x
            if !(axial_radius > 0 && extent > 0 && extent < 1.0e30) || i.n2.w != 7 || item.strand_radius > 0 || pose.rotation != vec3 {} || pose.scale.x != pose.scale.z || pose.scale.y <= 0 || basis != (Basis{}) || texture == gfx.empty_texture() || uv_rect != (vec4{0, 0, 1, 1}) {
                return fail "model.draw: для билбордов нужны атлас с вырезами, положительный радиус и одинаковый масштаб по X и Z без поворота"
            }
            i.n2.w = -64
            i.uv_rect = axial_instance(r.depth_axis, extent)
        }
        if item.strand_radius > 0 {
            if texture != gfx.empty_texture() {
                return fail "model.draw: для линий доступен однотонный цвет"
            }
            half += strand_instance(r, *i, pose.scale, center, radius, item.strand_radius)
        }
        // A custom vertex may move triangles beyond the source bounds.
        on_screen := !r.mirror_only && !r.shadow_only && !((aperture == Aperture.Whole || aperture == Aperture.Veil) && dissolve >= 1 && i.n0.w > 0.5) && (external_vertex || visible(r.matrix, center, half, i) && (r.cover.len == 0 || !covered(r, center, half, i)))
        caster := !r.mirror_only && item.strand_radius <= 0 && cast_shadow && r.shadows_on && r.shadow_strength > 0 && color.w > 0 && radius >= r.shadow_texel && visible(r.shadow_matrix, center, half, i)
        reflected := r.reflection.active && !r.mirror_hidden && (external_vertex || visible(r.reflection.plan.matrix, center, half, i))
        if caster && !on_screen && !reflected {
            // A caster outside the camera still matters if its shadow
            // reaches any visible receiver. Include the reflected frustum.
            pad := r.shadow_texel * (2.3 + 1.5 * math.clamp(r.shadow_softness, f32(0), f32(4)))
            caster = shadow_reaches(r.matrix, r.sun.xyz, center, half, i, pad) ||
            r.reflection.active && shadow_reaches(r.reflection.plan.matrix, r.sun.xyz, center, half, i, pad)
        }
        if !on_screen {
            if !r.mirror_only {
                r.stats.culled += 1
            }
            if !caster && !reflected {
                return ok
            }
        }
        if r.queue.len >= r.capacity {
            return fail "model.draw: очередь заполнена; увеличь capacity при загрузке"
        }
        chosen := mesh
        level := 0
        distance := r.camera.fov == 0 ? f32(0) : math.length(center - r.camera.eye)
        if !external_vertex && !r.lods_off && !keep_detail && (r.camera.fov == 0 || distance > radius) {
            level = detail_level(projected_size(r, 2 * radius, distance))
            if level > 0 {
                chosen = mesh_at(r, item, mesh, level)
                if on_screen && chosen != mesh {
                    r.stats.lods += 1
                }
            }
        }
        // Alpha composition follows the view direction. Radial distance can
        // put a nearby off-axis surface behind an overlapping farther one.
        silhouette := chosen
        if caster && shadow_mesh != (Mesh{}) {
            if !r.meshes.has(shadow_mesh) || r.meshes[shadow_mesh].strand_radius > 0 {
                return fail "model.draw: неверная сетка тени"
            }
            silhouette = shadow_mesh
        } else if caster && r.shadow_lods && !r.lods_off && level < 2 {
            shadow_level := detail_level(shadow_pixels(r, 2 * radius))
            if shadow_level > level {
                silhouette = mesh_at(r, item, chosen, shadow_level)
            }
        }
        if item.material == {} && (on_screen || reflected) {
            flags := blend_texture_alpha || item.strand_radius > 0 ? 2 : 0
            mask := 1 << (flags + (i.n0.w < 0.5 ? 1 : 0))
            if veil && on_screen {
                r.veil_needed |= two_sided ? 2 : 1
                // The mirror still uses the original, opaque surface.
                mask = (reflected ? mask : 0) | (2 << flags)
            }
            if two_sided {
                r.sides_needed |= mask
            } else {
                r.front_needed |= mask
            }
        }
        if caster {
            r.shadow_casters[two_sided ? 1 : 0] += 1
        }
        displaced := axial_radius != 0 || item.strand_radius > 0 || sway != vec3{} || foliage_range != 0 ||
        foliage_clearance != 0 || water_time >= 0 || miter.length != 0 || miter.start != 0 || miter.end != 0 || miter.rise != 0
        version := u32(0)
        if item.material != {} {
            version = capture_surface(*r.surfaces, item.material, i.n0.w < 0.5, two_sided)?
        }
        r.queue_pending = true
        r.queue.push({mesh: chosen, surface: version, source: mesh, keep_detail: keep_detail || external_vertex, keep_shadow: keep_shadow, detail_weight: detail_weight, displaced: displaced || external_vertex, extent: projected_size(r, 2 * radius, distance), veil: veil, single_layer: single_layer && i.n0.w < 0.5, two_sided: two_sided, shadow_mesh: silhouette, instance: i, texture: texture, transparent: i.n0.w < 0.5, blend_texture_alpha: blend_texture_alpha || item.strand_radius > 0, depth: dot(center - r.camera.eye, r.depth_axis), mesh_key: r.meshes[chosen].key, visible: on_screen, caster: caster, lens_excluded: !magnified, reflected: reflected, reflected_z: reflected ? dot(center - r.reflection.plan.eye, r.reflection.plan.normal) : 0})
        return ok
    }
    return fail "model.draw: устаревшая или чужая ручка"
}

fun create_depth_target(r: &Renderer, color: gfx.Texture, width, height: u32, format: gfx.Format) -> (gfx.Texture, gfx.Target) or string {
    depth := gfx.texture(r.gpu, width, height, format, {})?
    switch result in gfx.target(r.gpu, color, depth) {
    case ok:
        return ok {depth, result}
    case fail:
        _ = gfx.free_texture(r.gpu, depth)
        return fail result
    }
}

fun resize(r: *Renderer, width, height: u32) -> void or string {
    if r.target != (gfx.empty_target()) && r.width == width && r.height == height {
        return ok
    }
    // Keep the old target live until both attachments form a complete replacement.
    color := gfx.texture(r.gpu, width, height, gfx.Format.RGBA8, {})?
    formats: gfx.Format[2] = {gfx.Format.Depth24, gfx.Format.Depth16}
    last_error := "".clone()
    for format in &formats {
        switch result in create_depth_target(r, color, width, height, format) {
        case ok:
            depth, target := result
            release_target(*r)
            r.color, r.depth, r.target = color, depth, target
            r.width, r.height = width, height
            return ok
        case fail:
            last_error = result
        }
    }
    _ = gfx.free_texture(r.gpu, color)
    return fail last_error
}

pub fun prepare(r: *Renderer, view: &viewport.View) -> void or string {
    if !r.active {
        return ok
    }
    // A 2x target resolves four samples through the linear composite sampler.
    scale := math.clamp(current_scale(r), f32(0.1), f32(2))
    if scale != scale {
        return fail "model.prepare: render_scale должен быть конечным"
    }
    if r.compact && (r.glow_on || r.grid.x > 0) {
        return fail "model.prepare: сетка и маска прозрачности недоступны при compact"
    }
    // Only stock surfaces sample the map. A retained target from an
    // earlier frame is never a reason to render or sample it again.
    r.shadow_ready = r.shadows_on && r.shadow_strength > 0 && (r.front_needed | r.sides_needed) != 0 &&
    (r.shadow_casters[0] > 0 || r.shadow_casters[1] > 0)
    if r.shadow_ready {
        prepare_shadow(*r)?
    }
    if r.shadow_ready || r.sides_needed != 0 || r.veil_needed != 0 || r.grid.x > 0 || r.glow_on {
        prepare_variants(*r)?
    }
    if r.surfaces.versions.len > 0 {
        prepare_surfaces(r.gpu, *r.surfaces)?
    }
    prepare_magnifier(*r, view)?
    prepare_reflection(*r)?
    can_direct := !r.offscreen && grade_component(r.camera_lens.x) == 0 && grade_component(r.camera_lens.y) == 0 && grade_component(r.lens_bloom) == 0 && grade_component(r.pixel_snap) == 0 && grade_component(r.edge_smoothing) == 0 && !(r.ink.x > 0)
    r.direct_pass = can_direct && scale == 1
    if r.direct_pass {
        if r.target != (gfx.empty_target()) {
            release_target(*r)
        }
        r.width = u32(view.pixels_w)
        r.height = u32(view.pixels_h)
        return ok
    }
    width, height := u32(math.max(f32(view.pixels_w) * scale, f32(1))), u32(math.max(f32(view.pixels_h) * scale, f32(1)))
    if scale > 1 {
        // An optional high-resolution pass must not prevent rendering on
        // devices with small textures or a limited attachment budget.
        switch resize(*r, width, height) {
        case ok:
            return ok
        case fail:
            width, height = u32(view.pixels_w), u32(view.pixels_h)
        }
    }
    if scale < 1 && framebudget.dynamic(r.resolution) {
        switch result in resize(*r, width, height) {
        case ok:
            return ok
        case fail:
            // An optional change must not lose the last complete view. Stop
            // sampling instead of retrying the failed allocation every frame.
            _ = dynamic_resolution(*r, 0)
            if can_direct {
                release_target(*r)
                r.direct_pass = true
                r.width, r.height = u32(view.pixels_w), u32(view.pixels_h)
                r.render_scale = 1
                return ok
            }
            if r.target == gfx.empty_target() {
                return fail result
            }
            r.render_scale = f32(r.width) / math.max(f32(view.pixels_w), f32(1))
            return ok
        }
    }
    resize(*r, width, height)?
    return ok
}

// Ask after prepare: only the direct path needs the default pass depth attachment.
pub fun default_depth(r: *Renderer) -> bool {
    return r.active && r.direct_pass
}

pub fun record(r: *Renderer, view: &viewport.View) -> void or string {
    if !r.active {
        return ok
    }
    started := time.now()
    defer {
        r.stats.prepare_ms = f32(time.since(started) * 1000)
    }
    order(*r, live_only: true)
    r.instances.clear()
    for index in &r.order {
        r.queue[index].slot = r.instances.len
        r.instances.push(r.queue[index].instance)
    }
    r.instance_offset = gfx.upload(r.gpu, gfx.Stream.Instance, r.instances)?
    if r.surfaces.versions.len > 0 {
        upload_surfaces(r.gpu, *r.surfaces)?
    }
    if r.shadow_ready {
        record_shadow(*r)?
    }
    record_reflection(*r)?
    record_magnifier(*r, view)?
    if r.direct_pass {
        return ok
    }
    gfx.begin_pass(r.gpu, {target: r.target, width: r.width, height: r.height, color_load: gfx.Load.Clear, color_store: gfx.Store.Store, depth_load: gfx.Load.Clear, depth_store: gfx.Store.Discard, depth: 1})?
    // Start with an opaque sky when alpha is used for the line guide.
    // Transparent objects retain their ordinary source-over compositing.
    if r.ink.x > 0 {
        record_sky(r, r.width, r.height)?
    }
    record_meshes(*r)?
    gfx.end_pass(r.gpu)?
    r.queue_pending = false
    return ok
}

// Clamp before sending uniforms, including NaN (treated as zero).
fun grade_component(value: f32) -> f32 {
    return value >= 0 ? (value <= 1 ? value : f32(1)) : f32(0)
}

fun grade_uniform(r: &Renderer) -> vec4 {
    return {
        grade_component(r.color_grade.x), grade_component(r.color_grade.y), r.hemisphere_light ? f32(1) : f32(0), grade_component(r.light_wrap)
    }
}

file fun stock_camera(r: &Renderer, mirror_pass: bool) -> gfx.Range or string {
    m := r.matrix
    e := r.camera.eye
    eye_mode := f32(1)
    if mirror_pass {
        m = r.reflection.plan.matrix
        e = r.reflection.plan.eye
    } else if r.camera.fov > 0 {
        m = local_perspective(m, r.camera.near, r.camera.far)
        eye_mode = 2
    }
    shadow_opacity := r.shadow_ready ? grade_component(r.shadow_strength) : f32(0)
    grade := grade_uniform(r)
    if mirror_pass && r.reflection.water {
        grade.x, grade.y = 0, 0
        // Sub-pixel motion in a soft reflection needs no large PCF kernel.
        shadow_opacity *= 0.87
    }
    return gfx.uniform(r.gpu, CameraBlock{v0: m.x, v1: m.y, v2: m.z, v3: m.w, sun: r.sun, light: r.light, ambient: r.ambient, shade: r.shade, eye: {e.x, e.y, e.z, eye_mode}, fog_color: r.fog_color, fog: {r.fog.x, r.fog.y, grade_component(r.air_scatter), grade_component(r.headlamp)}, grid: r.grid, grid_origin: r.grid_origin, grid_x: r.grid_x, grid_y: r.grid_y, grid_z: r.grid_z, grid_focus: r.grid_focus, sun0: r.shadow_matrix.x, sun1: r.shadow_matrix.y, sun2: r.shadow_matrix.z, sun3: r.shadow_matrix.w, shadow: {shadow_opacity, 1 / f32(r.shadow_ready ? r.shadow_width : u32(1)), gfx.caps(r.gpu).render_target_y_up ? f32(1) : f32(0), r.shadow_bilinear ? f32(-2) : r.shadow_softness < 0 ? f32(-1) : r.shadow_softness > 0 && (!mirror_pass || !r.reflection.water) ? math.min(r.shadow_softness, f32(4)) : f32(0)}, point_pos: r.point_pos, point_col: light_colors(r), grade: grade, opening: r.opening, opening_inward: r.opening_inward, opening_color: r.opening_color, low_mist: r.low_mist, primary_sight: mirror_pass ? vec4{} : r.primary_sight, secondary_sight: mirror_pass ? vec4{} : r.secondary_sight})
}

fun record_meshes(r: *Renderer, lens: bool = false, mirror_pass: bool = false, fill_sky: bool = false) -> void or string {
    width, height := r.width, r.height
    count := r.order.len
    if mirror_pass {
        width = r.reflection.bank[r.reflection.slot].allocated
        height = width
        count = r.reflection_order.len
    }
    // Skip the stock light and camera block for custom-only passes.
    uniform: gfx.Range
    custom_camera: gfx.Range
    offset := r.instance_offset
    index := 0
    // All occluding batches share one depth resolve. Replay just that
    // contiguous range in colour, reusing the same uploaded instances.
    // Splitting the passes per tree would darken an overlapping grove.
    prepass := !mirror_pass
    first_veil := -1
    pending_sky := fill_sky
    for index < count || first_veil >= 0 {
        if first_veil >= 0 && (index == count || !r.queue[batch_index(r, index, mirror_pass)].veil) {
            index = first_veil
            first_veil = -1
            prepass = false
        }
        q := &r.queue[batch_index(r, index, mirror_pass)]
        if (!mirror_pass && !q.visible) || (lens && q.lens_excluded) {
            index += 1
            continue
        }
        // The sort puts ordinary opaque receivers before the first veil
        // or blend. Resolve the sky once, before either the optional
        // occluder depth pass or a transparent surface can touch it.
        if pending_sky && (q.veil || q.transparent) {
            record_sky(r, width, height)?
            pending_sky = false
        }
        if prepass && q.veil && first_veil < 0 {
            first_veil = index
        }
        run := 1
        for index + run < count {
            next := &r.queue[batch_index(r, index + run, mirror_pass)]
            if (mirror_pass && next.slot != q.slot + run) || next.surface != q.surface || next.single_layer != q.single_layer || next.mesh != q.mesh || next.texture != q.texture || next.transparent != q.transparent || next.veil != q.veil || next.two_sided != q.two_sided || next.blend_texture_alpha != q.blend_texture_alpha || (!mirror_pass && !next.visible) || (lens && next.lens_excluded) {
                break
            }
            run += 1
        }
        item := r.meshes[q.mesh]
        advance := run
        if run == 1 && item.range && !mirror_pass && !lens {
            advance = contiguous(r, *item, index, q, false)
        }
        command := gfx.empty_draw()
        if q.surface != 0 {
            custom_draw(r, q, mirror_pass, *custom_camera, *command)?
        } else if prepass && q.veil {
            command.pipeline = r.veil_depth[veil_slot(r, q.two_sided)]
        } else {
            key := surface_slot(r, q.transparent || q.veil && !mirror_pass, q.blend_texture_alpha)
            command.pipeline = q.two_sided ? r.both[key] : r.pipelines[key]
        }
        command.vertices = item.vertices
        command.indices = item.indices
        command.vertex_offset = item.vertex_offset
        command.index_offset = item.index_offset
        command.instance_offset = offset + u32(q.slot * size_of(Instance))
        command.instance_count = u32(run)
        command.count = item.count
        command.vertex_count = item.vertex_count
        command.index_size = item.index_size
        command.scissor = {0, 0, i32(width), i32(height)}
        command.sort_key = u64(q.mesh_key)
        command.reorderable = !q.transparent && !q.veil
        command.independent_ids = q.surface == 0
        if q.surface == 0 {
            if uniform.size == 0 {
                uniform = stock_camera(r, mirror_pass)?
            }
            command.uniforms[0] = uniform
            command.textures[1] = q.texture == gfx.empty_texture() ? r.white : q.texture
            command.samplers[2] = gfx.texture_mipmapped(q.texture) ? r.mip_sampler : r.sampler
            command.textures[3] = r.shadow_ready ? r.shadow_color : r.white
            command.samplers[4] = r.shadow_ready ? r.shadow_sampler : r.sampler
            command.textures[5] = r.lightmap == gfx.empty_texture() ? r.white : r.lightmap
            command.samplers[6] = r.sampler
        }
        if q.single_layer {
            // Resolve only this instance, in the transparent back-to-front
            // order, with the same vertex shader. Equal depth then blends
            // the nearest surface once even where a limb crosses itself.
            surface := command.pipeline
            shells := item.front_base == 0 ? 1 : 2
            for i in 0..shells {
                start := i == 0 ? u32(0) : item.front_base
                end := i + 1 == shells ? item.count : item.front_base
                command.index_offset = item.index_offset + start * item.index_size
                command.count = end - start
                command.pipeline = r.shell_pipeline
                gfx.draw(r.gpu, command)?
                command.pipeline = surface
                gfx.draw(r.gpu, command)?
            }
            r.stats.drawn += shells * 2 - 1
            r.stats.triangles += int(item.count) / 3
        } else if item.meshlets != {} && run == 1 && !mirror_pass && !lens && !q.displaced &&
        !q.transparent && !q.veil && q.surface == 0 {
            plan := &r.meshlet_plans[item.meshlets]
            indirect := false
            if plan.gpu && r.cover.len == 0 {
                indirect = gfx.draw_meshlets(r.gpu, command, meshlet_planes(r.matrix, q.instance))?
            }
            if indirect {
                r.stats.indirect_draws += 1
            } else {
                first, remaining := meshlet_range(r, q.instance, plan, int(item.count))
                r.stats.trimmed_triangles += (int(item.count) - remaining) / 3
                if remaining == 0 {
                    index += advance
                    continue
                }
                command.index_offset += u32(first) * item.index_size
                item.count = u32(remaining)
                command.count = item.count
                gfx.draw(r.gpu, command)?
            }
        } else {
            gfx.draw(r.gpu, command)?
        }
        if mirror_pass {
            r.stats.mirror_draws += 1
            r.stats.mirror_triangles += int(item.count) / 3 * run
        }
        r.stats.drawn += 1
        r.stats.triangles += int(item.count) / 3 * run
        if !prepass || !q.veil {
            r.stats.instances += run
        }
        index += advance
    }
    if pending_sky {
        record_sky(r, width, height)?
    }
    return ok
}

// Composite a second, direct camera over the colour of a previously
// composited offscreen scene. Its own depth range is independent of the
// far camera, so small nearby surfaces retain precision.
pub fun composite_foreground(r: *Renderer) -> void or string {
    if !r.active {
        return ok
    }
    if !r.direct_pass {
        return fail "model.composite_foreground: нужен прямой проход без оптических эффектов"
    }
    record_meshes(*r)?
    r.queue_pending = false
    r.last_stats = r.stats
    return ok
}

fun record_sky(r: &Renderer, width, height: u32) -> void or string {
    sky := gfx.uniform(r.gpu, sky_frame(r))?
    command := gfx.empty_draw()
    command.pipeline = r.sky
    command.vertices = r.quad
    command.vertex_count = 3
    command.count = 3
    command.scissor = {0, 0, i32(width), i32(height)}
    command.uniforms[0] = sky
    bind_sky(r, *command)
    return gfx.draw(r.gpu, command)
}

pub fun composite(r: *Renderer, view: &viewport.View) -> void or string {
    if !r.active {
        return ok
    }
    if r.direct_pass {
        if !r.depth_sky {
            record_sky(r, u32(view.pixels_w), u32(view.pixels_h))?
        }
        record_meshes(*r, fill_sky: r.depth_sky)?
        r.queue_pending = false
        composite_magnifier(*r, view)?
        r.last_stats = r.stats
        return ok
    }
    background := gfx.uniform(r.gpu, backdrop(r, {0, 0, 1, 1}, {0, 0, 1, 1}, {}))?
    command := gfx.empty_draw()
    command.pipeline = r.composite
    command.vertices = r.quad
    command.vertex_count = 3
    command.count = 3
    command.scissor = {0, 0, i32(view.pixels_w), i32(view.pixels_h)}
    command.uniforms[0] = background
    command.textures[1] = r.color
    command.samplers[2] = r.sampler
    bind_sky(r, *command)
    gfx.draw(r.gpu, command)?
    composite_magnifier(*r, view)?
    r.last_stats = r.stats
    return ok
}
