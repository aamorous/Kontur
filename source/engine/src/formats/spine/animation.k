package spine

import "std:json"
import "std:math"
import "assetjson"

file fun timeline_kind(name: &string, bone: bool) -> TimelineKind? {
    if bone {
        switch name {
        case "rotate":
            return TimelineKind.Rotate
        case "translate":
            return TimelineKind.Translate
        case "translatex":
            return TimelineKind.TranslateX
        case "translatey":
            return TimelineKind.TranslateY
        case "scale":
            return TimelineKind.Scale
        case "scalex":
            return TimelineKind.ScaleX
        case "scaley":
            return TimelineKind.ScaleY
        case "shear":
            return TimelineKind.Shear
        case "shearx":
            return TimelineKind.ShearX
        case "sheary":
            return TimelineKind.ShearY
        }
    }
    else {
        switch name {
        case "attachment":
            return TimelineKind.Attachment
        case "color", "rgba":
            return TimelineKind.RGBA
        case "rgb":
            return TimelineKind.RGB
        case "alpha":
            return TimelineKind.Alpha
        }
    }
    return none
}

fun read_animations(d: *Data, animations: &map[string, json.Raw]) -> void or string {
    for name in &assetjson.keys(animations) {
        source := assetjson.object(animations[name].text)?
        an: Animation = {name: name.clone()}
        channels: string[2] = {"bones", "slots"}
        for channel in &channels {
            targets := assetjson.child(&source, channel)
            for target in &assetjson.keys(&targets) {
                index := channel == "bones" ? bone_index(d, target) : slot_index(d, target)
                if index < 0 {
                    continue
                }
                kinds := assetjson.object(targets[target].text)?
                for key in &assetjson.keys(&kinds) {
                    kind := timeline_kind(key, channel == "bones") or continue
                    line := read_timeline(d, kinds[key].text, kind, index)?
                    for k in &line.keys {
                        an.duration = math.max(an.duration, k.time)
                    }
                    an.timelines.push(line)
                }
            }
        }
        d.animations.push(an)
    }
    return ok
}

file fun norm(y, from, delta: f32) -> f32 {
    return math.abs(delta) < 0.000001 ? f32(0) : (y - from) / delta
}

file fun read_timeline(d: &Data, text: &string, kind: &TimelineKind, target: int) -> Timeline or string {
    raw := assetjson.array(text)?
    if raw.len > 1000000 {
        return fail "spine: слишком много ключей"
    }
    line: Timeline = {kind: kind, target: target}
    values: list[map[string, json.Raw]]
    for item in &raw {
        source := assetjson.object(item.text)?
        k: Key = {time: assetjson.number(&source, "time")}
        if k.time < 0 || (line.keys.len > 0 && k.time < line.keys[line.keys.len - 1].time) {
            return fail "spine: ключи должны идти по времени"
        }
        switch kind {
        case TimelineKind.Rotate:
            k.values.x = assetjson.number(&source, "value", assetjson.number(&source, "angle"))
        case TimelineKind.Translate, TimelineKind.Shear:
            k.values.x = assetjson.number(&source, "x")
            k.values.y = assetjson.number(&source, "y")
        case TimelineKind.Scale:
            k.values.x = assetjson.number(&source, "x", 1)
            k.values.y = assetjson.number(&source, "y", 1)
        case TimelineKind.TranslateX, TimelineKind.TranslateY, TimelineKind.ShearX, TimelineKind.ShearY:
            k.values.x = assetjson.number(&source, "value")
        case TimelineKind.ScaleX, TimelineKind.ScaleY, TimelineKind.Alpha:
            k.values.x = assetjson.number(&source, "value", 1)
        case TimelineKind.RGBA, TimelineKind.RGB:
            k.values = color(assetjson.text(&source, "color"))
        case TimelineKind.Attachment:
            k.name = assetjson.text(&source, "name")
        }
        line.keys.push(k)
        values.push(source)
    }
    n := kind == TimelineKind.RGBA ? 4 : kind == TimelineKind.RGB ? 3 : kind == TimelineKind.Translate || kind == TimelineKind.Scale || kind == TimelineKind.Shear ? 2 : 1
    for i in 0..line.keys.len {
        source := &values[i]
        if !source.has("curve") {
            continue
        }
        raw_curve := source["curve"].clone()
        curve_name: string
        switch json.decode(raw_curve.text, *curve_name) {
        case ok:
            if curve_name == "stepped" {
                line.keys[i].curve = Curve.Stepped
                continue
            }
        case fail:
            {}
        }
        if i + 1 >= line.keys.len {
            continue
        }
        a := line.keys[i].clone()
        b := line.keys[i + 1].clone()
        line.keys[i].curve = Curve.Bezier
        cs: list[f32]
        array := false
        switch json.decode(raw_curve.text, *cs) {
        case ok:
            array = true
        case fail:
            {}
        }
        if d.version3 {
            c: vec4 = {assetjson.number(source, "curve"), assetjson.number(source, "c2"), assetjson.number(source, "c3", 1), assetjson.number(source, "c4", 1)}
            if array && cs.len >= 4 {
                c = {cs[0], cs[1], cs[2], cs[3]}
            }
            for j in 0..4 {
                line.keys[i].bezier[j] = c
            }
            continue
        }
        span := math.max(b.time - a.time, f32(0.000001))
        for j in 0..n {
            if cs.len < j * 4 + 4 || math.abs(b.values[j] - a.values[j]) < 0.000001 {
                line.keys[i].bezier[j] = {0, 0, 1, 1}
                continue
            }
            dv := b.values[j] - a.values[j]
            line.keys[i].bezier[j] = { (cs[j * 4] - a.time) / span, norm(cs[j * 4 + 1], a.values[j], dv), (cs[j * 4 + 2] - a.time) / span, norm(cs[j * 4 + 3], a.values[j], dv)}
        }
    }
    return ok line
}

file fun curve_at(a, b, t: f32) -> f32 {
    r := 1 - t
    return 3 * r * r * t * a + 3 * r * t * t * b + t * t * t
}

pub fun bezier(c: &vec4, p: f32) -> f32 {
    lo, hi: f32 = 0, 1
    for i in 0..16 {
        mid := (lo + hi) / 2
        if curve_at(c.x, c.z, mid) < p {
            lo = mid
        } else {
            hi = mid
        }
    }
    return curve_at(c.y, c.w, (lo + hi) / 2)
}

pub fun create(d: &Data, x: f32 = 0, y: f32 = 0) -> Skeleton {
    s: Skeleton = {skin: -1, x: x, y: y, scale: 1, speed: 1, color: {1, 1, 1, 1}, animation: -1, loop: true}
    for b in &d.bones {
        s.bones.push({})
    }
    for slot in &d.slots {
        s.slots.push({})
    }
    limit := 0
    for a in &d.attachments {
        limit = math.max(limit, a.uvs.len)
    }
    s.scratch.reserve(limit)
    setup_pose(*s, d)
    world(*s, d)
    return s
}

file fun find_attachment(d: &Data, skin, slot: int, name: &string) -> int {
    if name == "" || slot < 0 || slot >= d.slots.len {
        return -1
    }
    if skin >= 0 && skin < d.skins.len {
        if index := d.skins[skin].table[slot].get(name) {
            return index
        }
    }
    if d.default_skin >= 0 {
        if index := d.skins[d.default_skin].table[slot].get(name) {
            return index
        }
    }
    return -1
}

pub fun skin(s: *Skeleton, d: &Data, name: &string) -> void or string {
    for i, skin in &d.skins {
        if skin.name == name {
            s.skin = i
            setup_pose(*s, d)
            return ok
        }
    }
    return fail "spine: нет skin {name}"
}

pub fun attach(s: *Skeleton, d: &Data, slot, name: &string) -> void or string {
    index := slot_index(d, slot)
    if index < 0 || index >= s.slots.len {
        return fail "spine: нет slot {slot}"
    }
    value := find_attachment(d, s.skin, index, name)
    if value < 0 && name != "" {
        return fail "spine: нет attachment {name}"
    }
    s.slots[index].attachment = value
    return ok
}

pub fun play(s: *Skeleton, d: &Data, name: &string, loop: bool = true) -> void or string {
    index := -1
    for i, a in &d.animations {
        if a.name == name {
            index = i
        }
    }
    if index < 0 && name != "" {
        return fail "spine: нет animation {name}"
    }
    if s.animation == index && s.loop == loop {
        return ok
    }
    s.animation = index
    s.time = 0
    s.loop = loop
    return ok
}

pub fun done(s: &Skeleton, d: &Data) -> bool {
    return s.animation >= 0 && s.animation < d.animations.len && !s.loop && s.time >= f64(d.animations[s.animation].duration)
}

file fun setup_pose(s: *Skeleton, d: &Data) {
    for i in 0..s.bones.len {
        b := (d.bones[i]).clone()
        s.bones[i] = {x: b.x, y: b.y, rotation: b.rotation, scale_x: b.scale_x, scale_y: b.scale_y, shear_x: b.shear_x, shear_y: b.shear_y}
    }
    for i in 0..s.slots.len {
        s.slots[i] = {color: d.slots[i].color, attachment: find_attachment(d, s.skin, i, d.slots[i].attachment)}
    }
}

file fun apply(s: *Skeleton, d: &Data, line: &Timeline, t: f32) {
    if line.keys.len == 0 || t < line.keys[0].time {
        return
    }
    i := line.keys.len - 1
    for k in 1..line.keys.len {
        if line.keys[k].time > t {
            i = k - 1
            break
        }
    }
    a := (line.keys[i]).clone()
    if line.kind == TimelineKind.Attachment {
        s.slots[line.target].attachment = find_attachment(d, s.skin, line.target, a.name)
        return
    }
    v := a.values
    if i + 1 < line.keys.len && a.curve != Curve.Stepped {
        b := (line.keys[i + 1]).clone()
        p := (t - a.time) / math.max(b.time - a.time, f32(0.000001))
        for c in 0..4 {
            q := a.curve == Curve.Bezier ? bezier(a.bezier[c], p) : p
            to := b.values[c]
            if line.kind == TimelineKind.Rotate && d.version3 {
                dr := to - a.values[c]
                dr -= math.round(dr / 360) * 360
                to = a.values[c] + dr
            }
            v[c] = a.values[c] + (to - a.values[c]) * q
        }
    }
    target := line.target
    switch line.kind {
    case TimelineKind.Rotate:
        s.bones[target].rotation = d.bones[target].rotation + v.x
    case TimelineKind.Translate:
        s.bones[target].x = d.bones[target].x + v.x
        s.bones[target].y = d.bones[target].y + v.y
    case TimelineKind.TranslateX:
        s.bones[target].x = d.bones[target].x + v.x
    case TimelineKind.TranslateY:
        s.bones[target].y = d.bones[target].y + v.x
    case TimelineKind.Scale:
        s.bones[target].scale_x = d.bones[target].scale_x * v.x
        s.bones[target].scale_y = d.bones[target].scale_y * v.y
    case TimelineKind.ScaleX:
        s.bones[target].scale_x = d.bones[target].scale_x * v.x
    case TimelineKind.ScaleY:
        s.bones[target].scale_y = d.bones[target].scale_y * v.x
    case TimelineKind.Shear:
        s.bones[target].shear_x = d.bones[target].shear_x + v.x
        s.bones[target].shear_y = d.bones[target].shear_y + v.y
    case TimelineKind.ShearX:
        s.bones[target].shear_x = d.bones[target].shear_x + v.x
    case TimelineKind.ShearY:
        s.bones[target].shear_y = d.bones[target].shear_y + v.x
    case TimelineKind.RGBA:
        s.slots[target].color = v
    case TimelineKind.RGB:
        s.slots[target].color.r = v.r
        s.slots[target].color.g = v.g
        s.slots[target].color.b = v.b
    case TimelineKind.Alpha:
        s.slots[target].color.a = v.x
    case TimelineKind.Attachment:
    }
}

file fun world(s: *Skeleton, d: &Data) {
    for i in 0..s.bones.len {
        b := s.bones[i]
        r := f32(math.PI / 180)
        la := math.cos((b.rotation + b.shear_x) * r) * b.scale_x
        lb := math.cos((b.rotation + 90 + b.shear_y) * r) * b.scale_y
        lc := math.sin((b.rotation + b.shear_x) * r) * b.scale_x
        ld := math.sin((b.rotation + 90 + b.shear_y) * r) * b.scale_y
        parent := d.bones[i].parent
        if parent < 0 {
            b.a = la
            b.b = lb
            b.c = lc
            b.d = ld
            b.wx = b.x
            b.wy = b.y
        }
        else {
            p := s.bones[parent]
            b.a = p.a * la + p.b * lc
            b.b = p.a * lb + p.b * ld
            b.c = p.c * la + p.d * lc
            b.d = p.c * lb + p.d * ld
            b.wx = p.a * b.x + p.b * b.y + p.wx
            b.wy = p.c * b.x + p.d * b.y + p.wy
        }
        s.bones[i] = b
    }
}

pub fun update(s: *Skeleton, d: &Data, dt: f32) -> void or string {
    if s.bones.len != d.bones.len || s.slots.len != d.slots.len || s.animation >= d.animations.len {
        return fail "spine: Skeleton не соответствует Data"
    }
    if !(dt >= 0 && dt < 1e9 && s.speed >= 0 && s.speed < 1e9) {
        return fail "spine: неверный dt/speed"
    }
    s.time += f64(dt) * f64(s.speed)
    setup_pose(*s, d)
    if s.animation >= 0 {
        a := &d.animations[s.animation]
        t := s.time
        if a.duration > 0 {
            t = s.loop ? t - math.floor(t / f64(a.duration)) * f64(a.duration) : math.min(t, f64(a.duration))
        }
        for line in &a.timelines {
            apply(*s, d, line, f32(t))
        }
    }
    world(*s, d)
    return ok
}

fun to_world(s: &Skeleton, p: &vec2) -> vec2 {
    return {
        s.x + (s.flip_x ? -p.x : p.x) * s.scale, s.y - p.y * s.scale
    }
}

pub fun bone(s: &Skeleton, d: &Data, name: &string) -> vec2 {
    index := math.max(bone_index(d, name), 0)
    if index >= s.bones.len {
        return {s.x, s.y}
    }
    b := s.bones[index]
    return to_world(s, {b.wx, b.wy})
}

pub fun bone_rotation(s: &Skeleton, d: &Data, name: &string) -> f32 {
    index := math.max(bone_index(d, name), 0)
    if index >= s.bones.len {
        return 0
    }
    b := s.bones[index]
    a := math.atan2(b.c, b.a) * f32(180 / math.PI)
    return s.flip_x ? a - 180 : -a
}
