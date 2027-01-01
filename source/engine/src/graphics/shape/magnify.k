package shape

import "std:math"
import "engine:internal/render"
import "viewport"

pub struct Mark {
    batch, index: int
    target: render.Texture
}

pub fun mark(c: &Canvas) -> Mark {
    return {batch: math.max(c.batches.len - 1, 0), index: c.indices.len, target: c.pass.target}
}

// Replay the already drawn vector geometry within a screen-space crop. This
// also includes temporary strokes, wire previews and textured primitives.
pub fun magnify(c: *Canvas, start: Mark, source, target: &viewport.Rect, shade: vec4 = {}) {
    if source.w <= 0 || source.h <= 0 || target.w <= 0 || target.h <= 0 {
        return
    }
    last_batch, last_index := c.batches.len, c.indices.len
    scale := vec2{target.w / source.w, target.h / source.h}
    origin := vec2{target.x, target.y} - vec2{source.x, source.y} * scale
    save(*c)
    defer _ = restore(*c)
    clip(*c, target)
    if shade.w > 0 {
        c.state.transform = {x: {1, 0}, y: {0, 1}}
        c.state.effect = {}
        c.state.material = render.Material.Texture
        c.state.blend = render.Blend.Alpha
        rect(*c, target, shade)
    }
    target_clip := c.state.clip
    current_target := start.target
    for i in start.batch..last_batch {
        b := c.batches[i]
        if pass := b.pass {
            current_target = pass.target
            continue
        }
        if current_target != start.target {
            continue
        }
        visible := b.clipped ? viewport.intersect(b.clip, source) : source
        if visible.w <= 0 || visible.h <= 0 {
            continue
        }
        p := origin + vec2{visible.x, visible.y} * scale
        c.state.clip = viewport.intersect(target_clip, {p.x, p.y, visible.w * scale.x, visible.h * scale.y})
        if c.state.clip.w <= 0 || c.state.clip.h <= 0 {
            continue
        }
        c.state.material = b.material
        c.state.blend = b.blend
        c.state.filter = b.filter
        c.state.effect = b.effect
        k := math.max(b.first, start.index)
        end := math.min(b.first + b.count, last_index)
        for k + 2 < end {
            a := c.vertices[b.vertex_first + int(c.indices[k])]
            d := c.vertices[b.vertex_first + int(c.indices[k + 1])]
            e := c.vertices[b.vertex_first + int(c.indices[k + 2])]
            k += 3
            if math.max(a.pos.x, math.max(d.pos.x, e.pos.x)) < visible.x || math.min(a.pos.x, math.min(d.pos.x, e.pos.x)) > visible.x + visible.w ||
            math.max(a.pos.y, math.max(d.pos.y, e.pos.y)) < visible.y || math.min(a.pos.y, math.min(d.pos.y, e.pos.y)) > visible.y + visible.h {
                continue
            }
            a.pos = origin + a.pos * scale
            d.pos = origin + d.pos * scale
            e.pos = origin + e.pos * scale
            base := batch(*c, b.texture, 3, 3, b.effect_region)
            c.vertices.push(a)
            c.vertices.push(d)
            c.vertices.push(e)
            c.indices.push(u16(base))
            c.indices.push(u16(base + 1))
            c.indices.push(u16(base + 2))
        }
    }
}
