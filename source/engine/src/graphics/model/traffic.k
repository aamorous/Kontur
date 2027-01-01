package model

import "std:math"

// Diagnostics for asset authors. Charge both passes to the submitted
// object even if their independently selected proxies live elsewhere.
pub struct Work {
    pub triangles, shadows, copies, casters: int
}

// Frame capture tools can associate a single submission with its owner
// without exposing the queue or issuing any additional GPU work.
pub struct DrawWork {
    pub colour, depth, mirror, shadow, key: int
    pub centre: vec3
    pub pixels: f32
    pub original: int
}

pub fun draw_work(r: &Renderer, index: int) -> DrawWork {
    if index < 0 || index >= r.queue.len {
        return {}
    }
    q := &r.queue[index]
    original := &r.meshes[q.source]
    n := int(r.meshes[q.mesh].count) / 3
    return {q.visible ? n : 0, q.visible && (q.veil || q.single_layer) ? n : 0, q.reflected ? n : 0,
        q.caster ? int(r.meshes[q.shadow_mesh].count) / 3 : 0, original.key,
        transformed((original.lo + original.hi) * 0.5, q.instance), q.extent, int(original.count) / 3}
}

pub fun mesh_work(r: &Renderer, mesh: &Mesh) -> Work {
    result: Work
    for q in &r.queue {
        if q.source != mesh {
            continue
        }
        if q.visible {
            result.triangles += int(r.meshes[q.mesh].count) / 3
            result.copies += 1
        }
        if q.caster {
            result.shadows += int(r.meshes[q.shadow_mesh].count) / 3
            result.casters += 1
        }
    }
    return result
}

// Register a non-owning alternative, e.g. another range in a building
// kit. The caller keeps both handles alive. Strictly decreasing index
// counts make cycles impossible. Normal distance LODs remain independent.
pub fun proxy(r: *Renderer, source, alternative: Mesh, importance: f32 = 1) -> bool {
    if !(importance > 0 && importance <= 1024) || !r.meshes.has(source) || !r.meshes.has(alternative) {
        return false
    }
    if r.meshes[source].strand_radius > 0 || r.meshes[alternative].strand_radius > 0 || r.meshes[source].count <= r.meshes[alternative].count {
        return false
    }
    r.meshes[source].fallback = alternative
    r.meshes[source].importance = importance
    return true
}

struct Reduction {
    at: int
    density: f32
}

file fun density(r: &Renderer, at: int, shadow: bool, include_locked: bool = false) -> f32 {
    q := &r.queue[at]
    if !shadow && q.keep_detail && q.visible && !include_locked {
        return 0
    }
    m := &r.meshes[shadow ? q.shadow_mesh : q.mesh]
    if m.fallback == (Mesh{}) || !r.meshes.has(m.fallback) {
        return 0
    }
    // The geometric mean accounts for the error of the next level. A
    // slightly cheaper mesh is preferred to a jump to a tiny silhouette.
    a := f32(m.count)
    b := f32(r.meshes[m.fallback].count)
    d := math.max(q.extent, f32(1))
    value := math.sqrt(a * b) / (d * math.sqrt(d) * m.importance)
    return shadow || q.detail_weight == 0 ? value : value / q.detail_weight
}

// Only sift down: after a replacement the root contains the only
// changed entry. Ties retain deterministic submission order.
file fun better(a, b: Reduction) -> bool = a.density > b.density || a.density == b.density && a.at < b.at

file fun sift(h: *list[Reduction], k: int) {
    x := h[k]
    for k * 2 + 1 < h.len {
        j := k * 2 + 1
        if j + 1 < h.len && better(h[j + 1], h[j]) {
            j += 1
        }
        if !better(h[j], x) {
            break
        }
        h[k] = h[j]
        k = j
    }
    h[k] = x
}

// Transparent single-layer objects replay their depth in the main
// view. A reflection always draws just the colour, with the same mesh.
file fun passes(q: &Queued, shadow, depth, mirror: bool) -> int {
    if shadow {
        return q.caster ? 1 : 0
    }
    camera := !q.visible ? 0 : depth && (q.veil || q.single_layer) ? 2 : 1
    return camera + (mirror && q.reflected ? 1 : 0)
}

file fun restrict_pass(r: *Renderer, limit: int, shadow: bool, depth: bool = false, mirror: bool = false, first: int = 0, include_locked: bool = false) -> int {
    if limit <= 0 {
        return 0
    }
    count := 0
    r.reductions.clear()
    for i in first..r.queue.len {
        q := r.queue[i]
        cost := passes(q, shadow, depth, mirror)
        if cost == 0 {
            continue
        }
        mesh := shadow ? q.shadow_mesh : q.mesh
        if !shadow {
            mesh = seen_from(r, q, mesh)
            if mesh != q.mesh {
                r.queue[i].mesh = mesh
                r.queue[i].mesh_key = r.meshes[mesh].key
            }
        }
        count += int(r.meshes[mesh].count) / 3 * cost
        if value := density(r, i, shadow, include_locked); value > 0 {
            r.reductions.push({at: i, density: value})
        }
    }
    if count <= limit {
        return count
    }
    k := r.reductions.len / 2
    for k > 0 {
        k -= 1
        sift(*r.reductions, k)
    }
    for count > limit && r.reductions.len > 0 {
        at := r.reductions[0].at
        now := shadow ? r.queue[at].shadow_mesh : r.queue[at].mesh
        next := r.meshes[now].fallback
        if !shadow {
            next = seen_from(r, r.queue[at], next)
        }
        count -= (int(r.meshes[now].count) - int(r.meshes[next].count)) / 3 * passes(r.queue[at], shadow, depth, mirror)
        if shadow {
            r.queue[at].shadow_mesh = next
        } else {
            if now == r.queue[at].source {
                r.stats.lods += 1
            }
            r.queue[at].mesh = next
            r.queue[at].mesh_key = r.meshes[next].key
        }
        score := density(r, at, shadow, include_locked)
        if score > 0 {
            r.reductions[0].density = score
        } else {
            last := r.reductions[r.reductions.len - 1]
            _ = r.reductions.pop()
            if r.reductions.len == 0 {
                break
            }
            r.reductions[0] = last
        }
        sift(*r.reductions, 0)
    }
    return count
}

// A cursor is valid until the next begin(). A logical model can contain
// several materials, independently moving parts, and repeated instances.
pub fun queue_mark(r: &Renderer) -> int = r.queue.len

// Choose from authored LODs for the visible geometry since first. Charge
// each part once. Depth, mirror and shadow costs belong to frame_budget.
// Overrides are local to this request: keep_detail still protects the
// selected level during a subsequent global reduction. Never drop a part.
pub fun object_budget(r: *Renderer, first, triangles: int, include_locked: bool = false) {
    if triangles <= 0 || r.lods_off || first < 0 || first >= r.queue.len {
        return
    }
    // Most objects already fit. Avoid building a heap or testing detail
    // weights for these, especially in a street of small props.
    left := triangles
    for i in first..r.queue.len {
        q := &r.queue[i]
        if q.visible {
            left -= int(r.meshes[q.mesh].count) / 3
            if left < 0 {
                _ = restrict_pass(*r, triangles, false, first: first, include_locked: include_locked)
                return
            }
        }
    }
}

// Call once after submitting the scene and before prepare. The budgets
// are soft: never discard a draw or caster just to hit a number. Zero
// leaves that pass untouched. Scratch is shared between both passes.
// If shared, reserve the actual shadow cost first. An irreducible shadow
// caster can borrow from the main pass. Never raise either individual
// target and never discard the last silhouette of an object.
pub fun budget(r: *Renderer, triangles, shadows: int, shared: bool = false) {
    if r.lods_off || r.queue.len == 0 {
        return
    }
    r.reductions.reserve(r.queue.len)
    cost := restrict_pass(*r, shadows, true)
    take := shared && triangles > 0 ? math.max(0, cost - shadows) : 0
    _ = restrict_pass(*r, take > 0 ? math.max(1, triangles - take) : triangles, false)
}

// If the cheaper silhouettes did not fit, rank remaining casters by
// their cost per screen area. Keep every colour and reflection draw,
// and honour explicit detail locks. Reuse the LOD heap and its storage.
file fun trim_casters(r: *Renderer, triangles, allowed: int) {
    if triangles <= allowed {
        return
    }
    r.reductions.clear()
    for i, q in &r.queue {
        if !q.caster || q.keep_detail || q.visible && q.keep_shadow {
            continue
        }
        span := math.max(f32(1), q.extent)
        faces := f32(r.meshes[q.shadow_mesh].count)
        importance := q.visible ? f32(1.2) : f32(1)
        value := math.sqrt(faces) / (span * importance)
        r.reductions.push({at: i, density: value})
    }
    k := r.reductions.len / 2
    for k > 0 {
        k -= 1
        sift(*r.reductions, k)
    }
    cost := triangles
    for cost > allowed && r.reductions.len > 0 {
        i := r.reductions[0].at
        n := int(r.meshes[r.queue[i].shadow_mesh].count) / 3
        if cost - n >= allowed * 4 / 5 {
            r.queue[i].caster = false
            r.shadow_casters[r.queue[i].two_sided ? 1 : 0] -= 1
            cost -= n
        }
        last := r.reductions[r.reductions.len - 1]
        _ = r.reductions.pop()
        if r.reductions.len == 0 {
            break
        }
        r.reductions[0] = last
        sift(*r.reductions, 0)
    }
}

// One target for the primary view (including repeated depth draws) and
// its directional shadow. The last silhouette always wins. Include the
// mirror's work in the same pool when requested. Lenses are separate.
//
// An optional peak >= total lets an irreducible view borrow more of the
// secondary shadow budget. Prefer smaller shadows to an absent caster.
// Reuse the exact colour tally, including depth replays and mirror-only
// instances, without another walk over the queue in ordinary frames.
pub fun frame_budget(r: *Renderer, total, shadow_target: int, mirror: bool = false, secondary_shadows: bool = false, peak: int = 0) {
    if r.lods_off || r.queue.len == 0 || total <= 0 {
        return
    }
    r.reductions.reserve(r.queue.len)
    target := math.clamp(shadow_target, 1, total)
    sun := restrict_pass(*r, target, true)
    lighter := r.reductions.len > 0
    reserve := secondary_shadows ? math.min(sun, target) : sun
    colour := restrict_pass(*r, math.max(1, total - reserve), false, depth: true, mirror: mirror)
    if !secondary_shadows || sun <= total - colour {
        return
    }
    allowed := math.max(total - colour, reserve * 3 / 5)
    if peak >= total {
        // In a dense street leave one fifth of the normal reserve for
        // contact shadows. Explicitly protected casters can exceed this.
        allowed = math.min(allowed, math.max(peak - colour, reserve / 5))
        if lighter && allowed > 0 && sun > allowed {
            sun = restrict_pass(*r, allowed, true)
        }
    }
    trim_casters(*r, sun, allowed)
}

// Culling and LOD choice have finished. Adjacent index ranges of the same
// object may now form one indexed draw. Do not reintroduce a hidden gap,
// reuse the first instance on a different transform or change blend order.
// Only the local descriptor is enlarged. Source handles keep their bounds.
fun contiguous(r: &Renderer, item: *MeshData, index: int, q: &Queued, shadow: bool) -> int {
    if item.dynamic || q.transparent || q.veil || q.single_layer {
        return 1
    }
    n := 1
    for index + n < r.order.len {
        next := &r.queue[r.order[index + n]]
        if next.surface != q.surface || next.transparent || next.veil || next.single_layer || next.texture != q.texture || next.two_sided != q.two_sided || next.blend_texture_alpha != q.blend_texture_alpha || (shadow ? !next.caster : !next.visible) {
            break
        }
        part := &r.meshes[shadow ? next.shadow_mesh : next.mesh]
        if !part.range || part.dynamic || part.allocation != item.allocation || part.vertex_offset != item.vertex_offset || part.vertex_count != item.vertex_count || part.index_size != item.index_size ||
        item.index_offset + item.count * item.index_size != part.index_offset || q.instance != next.instance {
            break
        }
        item.count += part.count
        n += 1
    }
    return n
}
