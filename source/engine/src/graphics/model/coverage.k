// Conservative occlusion for solid architecture. Depth is reciprocal
// distance along the camera axis. Zero is clear. Each entry is valid for
// its entire rectangular tile, including the four edges, not a sample.
package model

import "std:math"

file const COLS = 40
file const ROWS = 24
file const STEP = 4
file const WIDTH = COLS / STEP
file const BASE = COLS * ROWS
file const SCREEN = BASE + WIDTH * (ROWS / STEP)
file const CELLS = SCREEN + 1

// A plane through the eye becomes a linear function of the tile indices.
// Take its smallest value over the whole footprint, including a guard
// band. This also clips a panel crossing the near plane or spanning the eye.
file fun limit(n, origin, dx, dy: vec3, constant: f32 = 0) -> vec3 {
    x, y := dot(n, dx), dot(n, dy)
    return {x, y, dot(n, origin) + constant + math.min(x, f32(0)) + math.min(y, f32(0)) - (math.abs(x) + math.abs(y)) * 0.002}
}

// Column and row occupancy fit in one 64-bit word (40 + 24). A gap
// along either axis suffices to keep an object, never to discard one.
file fun span_bits(first, last: int) -> u64 {
    return ((u64(1) << (last - first + 1)) - 1) << first
}

// Register an opaque parallelogram before drawing anything behind it.
// The corners are centre ± u ± v, in world coordinates. Call only for
// solid surfaces rendered this frame. Shadows stay independent. Reset
// by begin(), unused by default and ignored for orthographic cameras.
pub fun occluder(r: *Renderer, centre, u, v: vec3) {
    if r.camera.fov == 0 || !finite(centre) || !finite(u) || !finite(v) {
        return
    }
    p := centre - r.camera.eye
    f := r.matrix.w.xyz
    if dot(f, p) + math.abs(dot(f, u)) + math.abs(dot(f, v)) <= r.camera.near {
        return
    }
    n := cross(u, v)
    area2 := dot(n, n)
    d := dot(p, n)
    if !(area2 > 1e-12 && area2 < 1e16 && d * d > area2 * 0.000001) {
        return
    }
    a := cross(v, n) / area2
    b := cross(n, u) / area2
    k := n / d
    // For ray q, k.q is the inverse depth of the plane intersection.
    // Its first local coordinate is (a.q)/(k.q) - a.p and must be
    // inside [-1,1]. The other coordinate follows the same inequality.
    x := r.matrix.x.xyz / dot(r.matrix.x.xyz, r.matrix.x.xyz)
    y := r.matrix.y.xyz / dot(r.matrix.y.xyz, r.matrix.y.xyz)
    origin, dx, dy := f - x - y, x * (2 / f32(COLS)), y * (2 / f32(ROWS))
    far := limit(k, origin, dx, dy)
    bounds := vec3[6]{
        limit(a + k * (1 - dot(a, p)), origin, dx, dy),
        limit(k * (1 + dot(a, p)) - a, origin, dx, dy),
        limit(b + k * (1 - dot(b, p)), origin, dx, dy),
        limit(k * (1 + dot(b, p)) - b, origin, dx, dy),
        far, limit(-k, origin, dx, dy, 1 / (r.camera.near + 0.0003))
    }
    // A row through a convex polygon has at most one contiguous span.
    // Reject planes outside the viewport before walking any of the rows.
    for e in &bounds {
        if !(e.z + math.max(e.x, f32(0)) * f32(COLS - 1) + math.max(e.y, f32(0)) * f32(ROWS - 1) > 0.00001) {
            return
        }
    }
    // The tail of the same arena allocation stores 10 x 6 depth bounds.
    // A panel can increase a bound only if it covered all four spans of
    // a complete block. Gaps and partial overlaps keep the fine test.
    rows, left, right: int
    floor: f32
    for j in 0..ROWS {
        if j % STEP == 0 {
            rows = 0
            left, right = 0, COLS - 1
        }
        y0 := f32(j)
        lo, hi := f32(0), f32(COLS - 1)
        for e in &bounds {
            base := e.z + e.y * y0 - 0.00001
            if e.x > 0 {
                lo = math.max(lo, -base / e.x)
            } else if e.x < 0 {
                hi = math.min(hi, -base / e.x)
            } else if base <= 0 {
                hi = -1
            }
            if lo > hi {
                break
            }
        }
        if lo > hi {
            continue
        }
        first, last := int(math.ceil(lo)), int(hi)
        if first > last {
            continue
        }
        if r.cover.len == 0 {
            r.cover_axes = 0
            r.cover.reserve(CELLS)
            for q in 0..CELLS {
                r.cover.push(0)
            }
        }
        r.cover_axes |= span_bits(first, last) | (u64(1) << (COLS + j))
        base := far.z + far.y * y0
        for i in first..last + 1 {
            at := j * COLS + i
            r.cover[at] = math.max(r.cover[at], base + far.x * f32(i))
        }
        // An affine function reaches its minimum at one end of a row.
        // Keep a rounding guard for nearly edge-on planes.
        slope := far.x * f32(far.x < 0 ? last : first)
        minimum := (base + slope) - (math.abs(base) + math.abs(slope)) * 0.000002
        floor = rows == 0 ? minimum : math.min(floor, minimum)
        rows += 1
        left, right = math.max(left, first), math.min(right, last)
        if rows == STEP && floor > 0 && right - left + 1 >= STEP {
            offset := BASE + (j / STEP) * WIDTH
            for x in (left + STEP - 1) / STEP..(right + 1) / STEP {
                r.cover[offset + x] = math.max(r.cover[offset + x], floor)
            }
        }
    }
    // Blocks only get nearer during the frame. As soon as one is still
    // empty or unchanged at the old minimum the root cannot improve.
    if r.cover.len != 0 {
        previous := r.cover[SCREEN]
        minimum := r.cover[BASE]
        for cell in BASE..SCREEN {
            z := r.cover[cell]
            if !(z > previous) {
                return
            }
            minimum = math.min(minimum, z)
        }
        r.cover[SCREEN] = minimum
    }
}

file fun extent(n, half: vec3, i: &Instance) -> f32 {
    m := i.m0.xyz * n.x + i.m1.xyz * n.y + i.m2.xyz * n.z
    return dot(vec3{math.abs(m.x), math.abs(m.y), math.abs(m.z)}, half)
}

file fun interval(axis, c, half: vec3, i: &Instance, inv_near, inv_far: f32, count: int) -> (int, int) {
    mid := dot(c, axis)
    radius := extent(axis, half, i)
    a, b := mid - radius, mid + radius
    low := a * (a < 0 ? inv_near : inv_far)
    high := b * (b < 0 ? inv_far : inv_near)
    scale := 0.5 * f32(count)
    return int(math.clamp((1 + low) * scale - 0.001, f32(0), f32(count - 1))), int(math.clamp((1 + high) * scale + 0.001, f32(0), f32(count - 1)))
}

fun covered(r: &Renderer, center, half: vec3, i: &Instance) -> bool {
    c := center - r.camera.eye
    mid := dot(c, r.matrix.w.xyz)
    radius := extent(r.matrix.w.xyz, half, i)
    near, far := mid - radius - 0.002, mid + radius + 0.002
    if !(near > r.camera.near) || !finite(c) {
        return false
    }
    inv_near := 1 / near
    depth := inv_near + 0.00002
    // If even the furthest covered block is closer than this box,
    // neither projection nor tile iteration can change the answer.
    if r.cover[SCREEN] > depth {
        return true
    }
    inv_far := 1 / far
    x0, x1 := interval(r.matrix.x.xyz, c, half, i, inv_near, inv_far, COLS)
    columns := span_bits(x0, x1)
    if (r.cover_axes & columns) != columns {
        return false
    }
    y0, y1 := interval(r.matrix.y.xyz, c, half, i, inv_near, inv_far, ROWS)
    rows := span_bits(y0, y1) << COLS
    if (r.cover_axes & rows) != rows {
        return false
    }
    return behind_tiles(r.cover, x0, x1, y0, y1, depth)
}

fun behind_tiles(tiles: &list[f32], x0, x1, y0, y1: int, depth: f32) -> bool {
    if (x1 - x0 + 1) * (y1 - y0 + 1) < 32 {
        return behind_cells(tiles, x0, x1, y0, y1, depth)
    }
    for y in y0 / STEP..y1 / STEP + 1 {
        offset := BASE + y * WIDTH
        for x in x0 / STEP..x1 / STEP + 1 {
            if tiles[offset + x] > depth {
                continue
            }
            // Resolve only the intersection with the unproven block. A gap
            // never rescans the blocks already accepted, and cells outside
            // this object's projection cannot affect its visibility.
            left, top := x * STEP, y * STEP
            if !behind_cells(tiles, math.max(x0, left), math.min(x1, left + STEP - 1),
                math.max(y0, top), math.min(y1, top + STEP - 1), depth) {
                return false
            }
        }
    }
    return true
}

file fun behind_cells(tiles: &list[f32], x0, x1, y0, y1: int, depth: f32) -> bool {
    for y in y0..y1 + 1 {
        for x in x0..x1 + 1 {
            if !(tiles[y * COLS + x] > depth) {
                return false
            }
        }
    }
    return true
}
