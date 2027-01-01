package model

import "std:math"

// UVs on a rectangular opening for a painted parallel wall behind it.
// across and rise are the two full, perpendicular edge vectors in world
// space. Their cross product points out. backing gives wall dimensions
// in multiples of the opening. UV (0,0) is bottom left in this basis.
//
// The distance along the plane normal is constant across the opening,
// so a ray/plane intersection is affine in UV, even in perspective.
// At a grazing angle limit the depth, never sample an adjacent atlas tile.
pub fun recess_uv(cam: &Camera, centre, across, rise: vec3, depth: f32, backing: vec2) -> vec4? {
    w2, h2 := math.length_squared(across), math.length_squared(rise)
    if !(w2 > 0.00000001 && h2 > 0.00000001 && depth >= 0 && backing.x >= 1 && backing.y >= 1) || !finite({depth, backing.x, backing.y}) {
        return none
    }
    if math.abs(math.dot(across, rise)) > 0.0001 * math.sqrt(w2 * h2) {
        return none
    }
    normal := math.normalize(math.cross(across, rise))
    axis := cam.fov == 0 ? cam.eye - cam.target : cam.eye - centre
    facing := math.dot(axis, normal)
    if !(facing > 0.00001) {
        return none
    }
    sx := math.dot(axis, across) / w2
    sy := math.dot(axis, rise) / h2
    spread := cam.fov == 0 ? f32(0) : f32(1)
    factor := depth / facing
    left := 2 * math.abs(sx) + spread
    up := 2 * math.abs(sy) + spread
    if left > 0 {
        factor = math.min(factor, (backing.x - 1) / left)
    }
    if up > 0 {
        factor = math.min(factor, (backing.y - 1) / up)
    }
    scale := 1 + spread * factor
    offset := vec2{0.5 * (backing.x - scale) - factor * sx, 0.5 * (backing.y - scale) - factor * sy}
    uv := vec4{offset.x / backing.x, offset.y / backing.y, scale / backing.x, scale / backing.y}
    if !finite({uv.x, uv.y, scale}) {
        return none
    }
    return uv
}
