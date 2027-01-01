package spine

import "shape"
import "engine:internal/render"

file fun transformed(b: &Bone, p: &vec2) -> vec2 {
    return {
        b.a * p.x + b.b * p.y + b.wx, b.c * p.x + b.d * p.y + b.wy
    }
}

pub fun draw(s: *Skeleton, d: &Data, c: *shape.Canvas) -> void or string {
    if s.bones.len != d.bones.len || s.slots.len != d.slots.len {
        return fail "spine.draw: Skeleton не соответствует Data"
    }
    shape.save(*c)
    defer {
        _ = shape.restore(*c)
    }
    for i in 0..s.slots.len {
        slot := s.slots[i]
        if slot.attachment < 0 {
            continue
        }
        if slot.attachment >= d.attachments.len {
            return fail "spine: attachment вне Data"
        }
        a := &d.attachments[slot.attachment]
        sd := (d.slots[i]).clone()
        b := s.bones[sd.bone]
        page := d.pages[a.page].image
        if page.size.x <= 0 || page.size.y <= 0 {
            continue
        }
        tint := s.color * slot.color * a.color
        if tint.a <= 0 {
            continue
        }
        shape.blend(*c, sd.blend)
        if shape.effect_kind(c) != render.EffectKind.None {
            region := a.region
            shape.effect_region(*c, vec4{region.x / page.size.x, region.y / page.size.y, region.z / page.size.x, region.w / page.size.y})?
        }
        if a.kind == AttachmentKind.Region {
            points: vec2[4]
            for k in 0..4 {
                points[k] = to_world(s, transformed(b, a.corners[k]))
            }
            order: int[6] = {0, 1, 2, 2, 3, 0}
            for tri in 0..2 {
                positions, uv: vec2[3]
                for k in 0..3 {
                    j := order[tri * 3 + k]
                    positions[k] = points[j]
                    uv[k] = a.uv4[j] / page.size
                }
                shape.triangle_image(*c, page.texture, positions, uv, tint)
            }
        } else {
            s.scratch.clear()
            if !a.weighted {
                for k in 0..a.vertices.len / 2 {
                    s.scratch.push(transformed(b, {a.vertices[k * 2], a.vertices[k * 2 + 1]}))
                }
            }
            else {
                at := 0
                for at < a.vertices.len {
                    n := int(a.vertices[at])
                    at += 1
                    p: vec2
                    for j in 0..n {
                        bb := s.bones[int(a.vertices[at])]
                        p += transformed(bb, {a.vertices[at + 1], a.vertices[at + 2]}) * a.vertices[at + 3]
                        at += 4
                    }
                    s.scratch.push(p)
                }
            }
            for tri in 0..a.triangles.len / 3 {
                positions, uv: vec2[3]
                for k in 0..3 {
                    j := int(a.triangles[tri * 3 + k])
                    positions[k] = to_world(s, s.scratch[j])
                    uv[k] = a.uvs[j] / page.size
                }
                shape.triangle_image(*c, page.texture, positions, uv, tint)
            }
        }
    }
    return ok
}
