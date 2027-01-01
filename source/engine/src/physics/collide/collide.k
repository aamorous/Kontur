package collide

import "std:math"
import "viewport"

pub fun point_in_rect(px, py: f32, r: &viewport.Rect) -> bool {
    return px >= r.x && px < r.x + r.w && py >= r.y && py < r.y + r.h
}

pub fun point_in_circle(px, py, cx, cy, radius: f32) -> bool {
    dx, dy := px - cx, py - cy
    return dx * dx + dy * dy <= radius * radius
}

pub fun rects(a, b: &viewport.Rect) -> bool {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
}

pub fun circles(ax, ay, ar, bx, by, br: f32) -> bool {
    dx, dy, r := ax - bx, ay - by, ar + br
    return dx * dx + dy * dy <= r * r
}

pub fun circle_rect(cx, cy, radius: f32, r: &viewport.Rect) -> bool {
    return point_in_circle(math.clamp(cx, r.x, r.x + r.w), math.clamp(cy, r.y, r.y + r.h), cx, cy, radius)
}

pub fun push_out(a, b: &viewport.Rect) -> vec2 {
    if !rects(a, b) {
        return {}
    }
    left, right := b.x - a.x - a.w, b.x + b.w - a.x
    up, down := b.y - a.y - a.h, b.y + b.h - a.y
    dx, dy := -left < right ? left : right, -up < down ? up : down
    return math.abs(dx) < math.abs(dy) ? vec2{dx, 0} : vec2{0, dy}
}

pub fun distance(ax, ay, bx, by: f32) -> f32 {
    return math.length(vec2{bx - ax, by - ay})
}

pub fun turn(p: &vec2, degrees: f32) -> vec2 {
    a := degrees * f32(math.PI / 180)
    c, s := math.cos(a), math.sin(a)
    return {
        p.x * c - p.y * s, p.x * s + p.y * c
    }
}

pub fun turned_rect(r: &viewport.Rect, degrees: f32, pivot: &vec2 = {0.5, 0.5}) -> vec2[4] {
    corners: vec2[4] = {{r.x, r.y}, {r.x + r.w, r.y}, {r.x + r.w, r.y + r.h}, {r.x, r.y + r.h}}
    if degrees == 0 {
        return corners
    }
    p := vec2{r.x + pivot.x * r.w, r.y + pivot.y * r.h}
    a := degrees * f32(math.PI / 180)
    c, s := math.cos(a), math.sin(a)
    for q in *corners {
        d := q - p
        q = p + vec2{d.x * c - d.y * s, d.x * s + d.y * c}
    }
    return corners
}

fun projection(poly: &list[vec2], axis: &vec2) -> f32, f32 {
    lo, hi: f32 = 3.4028234e38, -3.4028234e38
    for p in &poly {
        d := math.dot(p, axis)
        lo = math.min(lo, d)
        hi = math.max(hi, d)
    }
    return lo, hi
}

pub fun polygons(a, b: &list[vec2]) -> vec2, bool {
    if a.len < 3 || b.len < 3 {
        return {}, false
    }
    best: f32 = 3.4028234e38
    push: vec2
    for pass in 0..2 {
        poly := pass == 0 ? a[0..a.len] : b[0..b.len]
        for i in 0..poly.len {
            e := poly[(i + 1) % poly.len] - poly[i]
            length := math.length(e)
            if length == 0 {
                continue
            }
            axis := vec2{-e.y, e.x} / length
            alo, ahi := projection(a, axis)
            blo, bhi := projection(b, axis)
            if ahi <= blo || bhi <= alo {
                return {}, false
            }
            back, forward := ahi - blo, bhi - alo
            if back < best {
                best = back
                push = -axis * back
            }
            if forward < best {
                best = forward
                push = axis * forward
            }
        }
    }
    return push, best < f32(3.4028234e38)
}

pub fun point_in_polygon(px, py: f32, poly: &list[vec2]) -> bool {
    inside := false
    j := poly.len - 1
    for i in 0..poly.len {
        a, b := poly[i], poly[j]
        if (a.y > py) != (b.y > py) && px < a.x + (py - a.y) * (b.x - a.x) / (b.y - a.y) {
            inside = !inside
        }
        j = i
    }
    return inside
}

pub fun circle_polygon(cx, cy, radius: f32, poly: &list[vec2]) -> bool {
    if point_in_polygon(cx, cy, poly) {
        return true
    }
    for i in 0..poly.len {
        a, b := poly[i], poly[(i + 1) % poly.len]
        e := b - a
        t := math.clamp(math.dot(vec2{cx, cy} - a, e) / math.max(math.dot(e, e), f32(1e-9)), f32(0), f32(1))
        if point_in_circle(a.x + e.x * t, a.y + e.y * t, cx, cy, radius) {
            return true
        }
    }
    return false
}

// Retain the parameter itself. Reprojecting a rounded intersection loses
// precision and a minimum squared length biases very short segments.
@inline fun segment_fraction(a1, d1, b1, b2: &vec2) -> f32, bool {
    d2, w := b2 - b1, b1 - a1
    den := d1.x * d2.y - d1.y * d2.x
    if den == 0 {
        return 0, false
    }
    t, u := (w.x * d2.y - w.y * d2.x) / den, (w.x * d1.y - w.y * d1.x) / den
    return t, t >= 0 && t <= 1 && u >= 0 && u <= 1
}

pub fun segments(a1, a2, b1, b2: &vec2) -> vec2, bool {
    d1 := a2 - a1
    t, hit := segment_fraction(a1, d1, b1, b2)
    if !hit {
        return {}, false
    }
    return a1 + d1 * t, true
}

pub fun ray_rect(from, to: &vec2, r: &viewport.Rect) -> f32, bool {
    d := to - from
    lo, hi: f32 = 0, 1
    for axis in 0..2 {
        o, v := axis == 0 ? from.x : from.y, axis == 0 ? d.x : d.y
        a, b := axis == 0 ? r.x : r.y, axis == 0 ? r.x + r.w : r.y + r.h
        if v == 0 {
            if o < a || o > b {
                return 0, false
            }
            continue
        }
        t1, t2 := (a - o) / v, (b - o) / v
        if t1 > t2 {
            t1, t2 = t2, t1
        }
        lo = math.max(lo, t1)
        hi = math.min(hi, t2)
        if lo > hi {
            return 0, false
        }
    }
    return lo, true
}

pub fun ray_circle(from, to: &vec2, cx, cy, radius: f32) -> f32, bool {
    m, d := from - vec2{cx, cy}, to - from
    c := math.dot(m, m) - radius * radius
    if c <= 0 {
        return 0, true
    }
    a := math.dot(d, d)
    if a <= 0 {
        return 0, false
    }
    b := math.dot(m, d)
    disc := b * b - a * c
    if disc < 0 {
        return 0, false
    }
    t := (-b - math.sqrt(disc)) / a
    return t >= 0 && t <= 1 ? t : f32(0), t >= 0 && t <= 1
}

pub fun ray_polygon(from, to: &vec2, poly: &list[vec2]) -> f32, bool {
    if point_in_polygon(from.x, from.y, poly) {
        return 0, true
    }
    best: f32 = 2
    d := to - from
    for i in 0..poly.len {
        t, hit := segment_fraction(from, d, poly[i], poly[(i + 1) % poly.len])
        if hit {
            best = math.min(best, t)
        }
    }
    return best <= 1 ? best : f32(0), best <= 1
}
