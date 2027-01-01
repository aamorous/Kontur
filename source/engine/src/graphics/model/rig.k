// Hierarchical rigid animation. All pivots are measured in the assembly's
// bind pose. Keep orientation as orthonormal rows up to the instance upload,
// so an elbow can follow a rotated shoulder without any Euler decomposition.
package model

import "std:math"
import "engine:internal/gfx"

pub struct Basis {
    a, b, c: vec3
    ready: bool
}

pub struct Joint {
    pub origin: vec3
    pub size: f32
    pub basis: Basis
}

// Instance data holds rows, while Kontur matrices hold columns. Accept
// an orthonormal rotation directly from IK or a sampled skeleton.
pub fun rotation_basis(rotation: &mat3) -> Basis {
    rows := math.transpose(rotation)
    return Basis{rows.x, rows.y, rows.z, true}
}

pub fun root_joint(at, degrees: vec3, size: f32 = 1) -> Joint {
    x, y, z := rotation_rows(degrees)
    return {at, size, {x, y, z, true}}
}

pub fun joint_point(j: &Joint, p: vec3) -> vec3 {
    return j.origin + vec3{math.dot(j.basis.a, p), math.dot(j.basis.b, p), math.dot(j.basis.c, p)} * j.size
}

file fun row_product(row, x, y, z: vec3) -> vec3 = x * row.x + y * row.y + z * row.z

pub fun joint(parent: &Joint, pivot, degrees: vec3, slide: vec3 = {}) -> Joint {
    x, y, z := rotation_rows(degrees)
    b := &parent.basis
    child := Joint{size: parent.size, basis: {
        row_product(b.a, x, y, z), row_product(b.b, x, y, z), row_product(b.c, x, y, z), true
    }}
    child.origin = joint_point(parent, pivot + slide) - joint_point(child, pivot)
    return child
}

pub fun draw_joint(r: *Renderer, section: &Section, a: &Assembly, j: &Joint, tint: &vec4 = {1, 1, 1, 1}, glow: f32 = 0, shadows: bool = true, palette: &gfx.Texture = gfx.empty_texture(), paint: Paint = Paint.Plain, coarse_shadow: bool = false) -> void or string {
    t := Transform{position: j.origin, scale: {j.size, j.size, j.size}}
    // Reuse the joint's smallest LOD for the depth pass. Both passes
    // have the same pivot, basis and original culling bounds.
    proxy: Mesh
    if coarse_shadow && shadows && r.shadows_on && !r.lods_off && r.meshes.has(section.mesh) {
        levels := r.meshes[section.mesh].lod
        proxy = levels[1] == (Mesh{}) ? levels[0] : levels[1]
    }
    return draw(*r, section.mesh, t, tint, gfx.texture_key(palette) != 0 ? palette : a.palette, emission: glow, cast_shadow: shadows, repeat_uv: false, alpha_emission: false, surface_gloss: true, palette_tiles: a.tiles, palette_density: a.density, basis: j.basis, paint: paint, shadow_mesh: proxy)
}
