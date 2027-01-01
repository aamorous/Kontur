// Static pruning at bake time. Removed faces still participate in ray tests.
// No visibility queries, clipping or extra textures are needed at runtime.
package lightbake

import "std:math"
import "model"
import "scenery"
import f "lightfield"

// Skip back faces only when the complete set of possible camera positions
// is known. Zero extents disable this optimisation, including for interiors.
pub struct ViewVolume {
    pub center, half: vec3
}

pub struct Lamp {
    pub at, color: vec3
    pub radius: f32
}

struct Solid {
    index: int
    at, half, x, y, z: vec3
}

fun solids(set: &scenery.Set) -> list[Solid] {
    result: list[Solid]
    for i, p in &set.pieces {
        if p.form != model.Primitive.Cube || !f.eligible(p) || p.cutoff > 0 {
            continue
        }
        v := p.pose.scale
        if v.x * v.y * v.z < 0.045 {
            continue
        }
        // Each column of the orthogonal rotation maps one local axis to world.
        a, b, c := model.rotation_rows(p.pose.rotation)
        result.push({i, p.pose.position, 0.5 * v, {a.x, b.x, c.x}, {a.y, b.y, c.y}, {a.z, b.z, c.z}})
    }
    return result
}

file fun inside(center, half_x, half_y, axis: vec3, extent: f32) -> bool {
    projection := math.abs(math.dot(center, axis)) + math.abs(math.dot(half_x, axis)) + math.abs(math.dot(half_y, axis))
    return projection < extent - 0.0004
}

fun hidden(face: &f.Face, index: int, boxes: &list[Solid], volume: &ViewVolume) -> bool {
    x, y := face.across * 0.5, face.down * 0.5
    center := face.at + x + y
    h := volume.half
    if h.x > 0 && h.y > 0 && h.z > 0 {
        n := face.normal
        visible := math.dot(volume.center - center, n) + math.abs(n.x) * h.x + math.abs(n.y) * h.y + math.abs(n.z) * h.z
        if visible < -0.001 {
            return true
        }
    }
    for b in &boxes {
        if b.index == index {
            continue
        }
        delta := center - b.at
        if inside(delta, x, y, b.x, b.half.x) && inside(delta, x, y, b.y, b.half.y) && inside(delta, x, y, b.z, b.half.z) {
            return true
        }
    }
    return false
}
