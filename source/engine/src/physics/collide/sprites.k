package collide

import "std:math"
import "sprite"

file fun sprite_finite(value: f32) -> bool {
    return value >= -3.4028234e38 && value <= 3.4028234e38
}

file fun checked_sprite_corners(store: &sprite.Store, handle: &sprite.Handle) -> vec2[4], bool {
    w := sprite.world(store, handle) or return {}, false
    return valid_corners(store.items[handle], w)
}

file fun valid_corners(value: &sprite.Sprite, w: &sprite.World) -> vec2[4], bool {
    r := sprite.world_rect(value, w)
    degrees := w.rotation
    pivot := sprite.pivot(value)
    if !sprite_finite(r.x) || !sprite_finite(r.y) || !sprite_finite(r.w) || !sprite_finite(r.h) ||
    !sprite_finite(degrees) || !sprite_finite(pivot.x) || !sprite_finite(pivot.y) || r.w == 0 || r.h == 0 {
        return {}, false
    }
    corners := turned_rect(r, degrees, pivot)
    for i in 0..4 {
        p := corners[i]
        if !sprite_finite(p.x) || !sprite_finite(p.y) {
            return {}, false
        }
        edge := corners[(i + 1) % 4] - p
        length_squared := math.dot(edge, edge)
        if !sprite_finite(length_squared) || length_squared <= 0 {
            return {}, false
        }
    }
    a, b := corners[1] - corners[0], corners[3] - corners[0]
    if f64(a.x) * f64(b.y) - f64(a.y) * f64(b.x) == 0 {
        return {}, false
    }
    return corners, true
}

// World corners in drawing order. Invalid handles/geometry yield four zeroes.
pub fun sprite_corners(store: &sprite.Store, handle: &sprite.Handle) -> vec2[4] {
    corners, _ := checked_sprite_corners(store, handle)
    return corners
}

// This query only needs a separating axis, not the push-out vector. Keep
// both axes when opposite edges differ after floating point transforms.
file fun separated(a, b: &vec2[4]) -> bool {
    for i in 0..4 {
        edge := a[(i + 1) % 4] - a[i]
        if i >= 2 && edge == a[i - 2] - a[i - 1] {
            continue
        }
        axis := vec2{-edge.y, edge.x} / math.length(edge)
        alo, ahi := projection(a[..], axis)
        blo, bhi := projection(b[..], axis)
        if ahi <= blo || bhi <= alo {
            return true
        }
    }
    return false
}

// Visibility does not affect collision, just as in the original sprite helpers.
pub fun sprites(store: &sprite.Store, a, b: &sprite.Handle) -> bool {
    ca, va := checked_sprite_corners(store, a)
    if !va {
        return false
    }
    cb, vb := checked_sprite_corners(store, b)
    if !vb {
        return false
    }
    return !separated(ca, cb) && !separated(cb, ca)
}

file fun finite_ray(from, to: &vec2) -> bool {
    return sprite_finite(from.x) && sprite_finite(from.y) && sprite_finite(to.x) && sprite_finite(to.y) && sprite_finite(math.dot(to - from, to - from))
}

file fun intersect_sprite(from, to: &vec2, store: &sprite.Store, handle: &sprite.Handle) -> f32, bool {
    corners, valid := checked_sprite_corners(store, handle)
    if !valid {
        return 0, false
    }
    // Reject disjoint bounds, leaving endpoints and edge contacts to the
    // polygon test. The four corners can be rotated or reflected.
    if outside_span(from.y, to.y, corners[0].y, corners[1].y, corners[2].y, corners[3].y) ||
    outside_span(from.x, to.x, corners[0].x, corners[1].x, corners[2].x, corners[3].x) {
        return 0, false
    }
    return ray_polygon(from, to, corners[0..4])
}

@inline file fun outside_span(from, to, a, b, c, d: f32) -> bool {
    lo, hi := math.min(from, to), math.max(from, to)
    return (hi < a && hi < b && hi < c && hi < d) || (lo > a && lo > b && lo > c && lo > d)
}

// A finite segment, t in 0..1; an origin inside the sprite returns t = 0.
pub fun ray_sprite(from, to: &vec2, store: &sprite.Store, handle: &sprite.Handle) -> f32, bool {
    if !finite_ray(from, to) {
        return 0, false
    }
    return intersect_sprite(from, to, store, handle)
}

// Index into handles; equal distances keep the first entry. No hit: -1, to.
pub fun ray_first(from, to: &vec2, store: &sprite.Store, handles: &list[sprite.Handle]) -> int, vec2 {
    if !finite_ray(from, to) {
        return -1, to
    }
    index := -1
    best: f32 = 2
    for i, handle in &handles {
        t, hit := intersect_sprite(from, to, store, handle)
        if hit && t < best {
            if t == 0 {
                return i, from
            }
            best = t
            index = i
        }
    }
    return index, index >= 0 ? from + (to - from) * best : to
}
