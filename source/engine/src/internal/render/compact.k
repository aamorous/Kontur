package render

import "std:math"
import "viewport"

// The CPU only schedules nearby, independent geometry. A pass, shader effect,
// overlapping draw, or non-finite position stops the search. The fixed window
// bounds work even for deliberately alternating input from application scripts.
const COMPACT_WINDOW = 16
const COMPACT_VERTICES = 256
const COMPACT_INDICES = 768

struct DrawBounds {
    lo, hi: vec2
    valid: bool
}

// Each link stores the bounds of its group up to this draw. Recent members can
// be checked individually when a group's enclosing box spans empty space.
struct CompactLink {
    previous, next, tail: int
    bounds: DrawBounds
}

fun compact_independent(r: &Renderer, bounds: &DrawBounds, member: int) -> bool {
    for _ in 0..COMPACT_WINDOW {
        link := &r.draw_links[member]
        if compact_disjoint(bounds, link.bounds) {
            return true
        }
        if !compact_disjoint(bounds, r.draw_bounds[member]) {
            return false
        }
        member = link.previous
        if member < 0 {
            return true
        }
    }
    return false
}

// A scissor can be removed only if every covered sample survives it. Compare
// against the actual pixel scissor and the projected axes of the current pass.
// Leave a pixel at internal edges for rasterizer subpixel rounding.
fun inside_scissor(bounds: &DrawBounds, clip: &int[4], v: &viewport.View) -> bool {
    right, bottom := clip[0] + clip[2], clip[1] + clip[3]
    sx, sy := f32(v.pixels_w) / v.width, f32(v.pixels_h) / v.height
    return (clip[0] == 0 || bounds.lo.x * sx >= f32(clip[0] + 1)) &&
    (clip[1] == 0 || bounds.lo.y * sy >= f32(clip[1] + 1)) &&
    (right == v.pixels_w || bounds.hi.x * sx <= f32(right - 1)) &&
    (bottom == v.pixels_h || bounds.hi.y * sy <= f32(bottom - 1))
}

fun shared_scissor(a, b: &Draw, bounds_a, bounds_b: &DrawBounds, v: &viewport.View) -> int[4]? {
    free_b := inside_scissor(bounds_b, b.scissor, v)
    if free_b && inside_scissor(bounds_b, a.scissor, v) {
        return a.scissor
    }
    free_a := inside_scissor(bounds_a, a.scissor, v)
    if free_a && inside_scissor(bounds_a, b.scissor, v) {
        return b.scissor
    }
    if free_a && free_b {
        return int[4]{0, 0, v.pixels_w, v.pixels_h}
    }
    return none
}

fun compact_state(a, b: &Draw) -> bool {
    return a.pass == none && b.pass == none && a.effect.kind == EffectKind.None && b.effect.kind == EffectKind.None && a.texture == b.texture && a.blend == b.blend && a.material == b.material && a.filter == b.filter
}

fun compact_span(a, b: &Draw) -> bool {
    start := math.min(a.vertex_first, b.vertex_first)
    end := math.max(a.vertex_first + a.vertex_count, b.vertex_first + b.vertex_count)
    // WebGL2 reserves 0xffff for primitive restart even for triangle lists.
    return end - start <= 65535
}

fun compact_disjoint(a, b: &DrawBounds) -> bool {
    return a.valid && b.valid && (a.hi.x <= b.lo.x || b.hi.x <= a.lo.x || a.hi.y <= b.lo.y || b.hi.y <= a.lo.y)
}

// The source streams remain immutable. Repack indices only after proving that
// at least one draw disappears; keep the original vertex stream and u16 format.
// All scratch belongs to the renderer and is reused after the first warm frame.
fun compact(r: *Renderer, indices: &list[u16], screen: &viewport.View) -> bool {
    if r.draws.len < 2 {
        return false
    }
    r.draw_links.clear()
    r.draw_links.reserve(r.draws.len)
    r.compact_draws.clear()
    r.compact_draws.reserve(r.draws.len)
    merged := false
    // A negative lookup is exact. Hash collisions merely keep the usual
    // local search. Only pay for a longer walk when an older draw actually
    // has the same texture and there is still work left in the frame budget.
    recent: int[64]
    extra := r.draws.len * 4
    active_view := screen
    for i in 0..r.draws.len {
        r.draw_links.push({previous: -1, next: -1, tail: i, bounds: r.draw_bounds[i]})
        draw := r.draws[i]
        if p := draw.pass {
            active_view = draw.texture == 0 ? screen : target_view(p)
        }
        previous := r.compact_draws.len - 1
        limit := math.max(0, previous - COMPACT_WINDOW + 1)
        joined := false
        bucket := draw.texture & 63
        last := recent[bucket] - 1
        if draw.pass == none && draw.effect.kind == EffectKind.None && last >= 0 {
            if last < limit {
                if previous - last >= 48 || extra < limit - last || r.compact_draws[last].texture != draw.texture {
                    limit = previous + 1
                } else {
                    extra -= limit - last
                    limit = last
                }
            }
            for previous >= limit {
                candidate := r.compact_draws[previous]
                head := candidate.first
                if candidate.pass != none || candidate.effect.kind != EffectKind.None {
                    break
                }
                tail := r.draw_links[head].tail
                bounded := r.draw_links[tail].bounds.valid && r.draw_bounds[i].valid
                if !bounded && previous != r.compact_draws.len - 1 {
                    break
                }
                scissor: int[4]?
                if compact_state(candidate, draw) && compact_span(candidate, draw) {
                    if candidate.scissor == draw.scissor {
                        scissor = draw.scissor
                    } else if bounded {
                        scissor = shared_scissor(candidate, draw, r.draw_links[tail].bounds, r.draw_bounds[i], active_view)
                    }
                }
                if clip := scissor {
                    r.compact_draws[previous].scissor = clip
                    first := math.min(candidate.vertex_first, draw.vertex_first)
                    end := math.max(candidate.vertex_first + candidate.vertex_count, draw.vertex_first + draw.vertex_count)
                    r.compact_draws[previous].vertex_first = first
                    r.compact_draws[previous].vertex_count = end - first
                    r.compact_draws[previous].count += draw.count
                    accumulated := r.draw_links[tail].bounds
                    added := r.draw_bounds[i]
                    r.draw_links[i].previous = tail
                    r.draw_links[tail].next = i
                    r.draw_links[head].tail = i
                    r.draw_links[i].bounds.valid = bounded
                    r.draw_links[i].bounds.lo = {math.min(accumulated.lo.x, added.lo.x), math.min(accumulated.lo.y, added.lo.y)}
                    r.draw_links[i].bounds.hi = {math.max(accumulated.hi.x, added.hi.x), math.max(accumulated.hi.y, added.hi.y)}
                    merged = true
                    joined = true
                    break
                }
                if !bounded || !compact_independent(r, r.draw_bounds[i], r.draw_links[head].tail) {
                    break
                }
                previous -= 1
            }
        }
        if !joined {
            planned := draw
            planned.first = i // Until packing, this is the group's source-chain head.
            r.compact_draws.push(planned)
            recent[bucket] = r.compact_draws.len
        }
    }
    if !merged {
        return false
    }
    r.compact_indices.clear()
    r.compact_indices.reserve(indices.len)
    for draw in *r.compact_draws {
        if draw.pass != none {
            draw.first = 0
            continue
        }
        source := draw.first
        draw.first = r.compact_indices.len
        for source >= 0 {
            original := r.draws[source]
            offset := original.vertex_first - draw.vertex_first
            for i in original.first..original.first + original.count {
                r.compact_indices.push(u16(int(indices[i]) + offset))
            }
            source = r.draw_links[source].next
        }
    }
    return true
}
