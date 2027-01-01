package spine

import "std:json"
import "std:os"
import "assets"
import "std:math"
import "std:strings"
import "assetjson"
import "sprite"
import "engine:internal/render"

fun color(s: &string, fallback: &vec4 = {1, 1, 1, 1}) -> vec4 {
    if s.len != 6 && s.len != 8 {
        return fallback
    }
    n: u32
    for b in &s {
        v := b >= 48 && b <= 57 ? int(b) - 48 : b >= 65 && b <= 70 ? int(b) - 55 : b >= 97 && b <= 102 ? int(b) - 87 : -1
        if v < 0 {
            return fallback
        }
        n = (n << 4) | u32(v)
    }
    if s.len == 6 {
        return {f32((n >> 16) & 255) / 255, f32((n >> 8) & 255) / 255, f32(n & 255) / 255, 1}
    }
    return {
        f32((n >> 24) & 255) / 255, f32((n >> 16) & 255) / 255, f32((n >> 8) & 255) / 255, f32(n & 255) / 255
    }
}

fun bone_index(d: &Data, name: &string) -> int {
    for i, b in &d.bones {
        if b.name == name && name != "" {
            return i
        }
    }
    return -1
}

fun slot_index(d: &Data, name: &string) -> int {
    for i, s in &d.slots {
        if s.name == name {
            return i
        }
    }
    return -1
}

pub fun decode(text, atlas: &string, file_name: &string = "") -> Data or string {
    if text.len > 67108864 || atlas.len > 16777216 {
        return fail "spine: слишком большой JSON/atlas"
    }
    root := assetjson.object(text)?
    header := assetjson.child(&root, "skeleton")
    d: Data = {file_name: file_name.clone(), version3: strings.starts(assetjson.text(&header, "spine"), "3."), default_skin: -1}
    read_atlas(*d, atlas, file_name)?
    bones := assetjson.items(&root, "bones")
    slots := assetjson.items(&root, "slots")
    if bones.len == 0 || bones.len > 4096 || slots.len > 8192 {
        return fail "spine: неверное число bones/slots"
    }
    for raw in &bones {
        b := assetjson.object(raw.text)?
        name := assetjson.text(&b, "name")
        parent := assetjson.text(&b, "parent")
        pi := bone_index(&d, &parent)
        if name == "" || bone_index(&d, &name) >= 0 || (parent != "" && pi < 0) {
            return fail "spine: повтор/нет имени bone или parent идёт позже ребёнка"
        }
        mode := assetjson.text(&b, "inherit", assetjson.text(&b, "transform", "normal"))
        if mode != "normal" {
            d.warnings.push("spine: bone {name} inherit {mode} читается как normal")
        }
        d.bones.push({name: name, parent: pi, length: assetjson.number(&b, "length"), x: assetjson.number(&b, "x"), y: assetjson.number(&b, "y"), rotation: assetjson.number(&b, "rotation"), scale_x: assetjson.number(&b, "scaleX", 1), scale_y: assetjson.number(&b, "scaleY", 1), shear_x: assetjson.number(&b, "shearX"), shear_y: assetjson.number(&b, "shearY")})
    }
    for raw in &slots {
        s := assetjson.object(raw.text)?
        name := assetjson.text(&s, "name")
        bi := bone_index(&d, assetjson.text(&s, "bone"))
        if bi < 0 || slot_index(&d, &name) >= 0 {
            return fail "spine: неверная bone/повтор имени slot"
        }
        blend: render.Blend
        switch assetjson.text(&s, "blend") {
        case "additive", "screen":
            blend = render.Blend.Add
        case "multiply":
            blend = render.Blend.Multiply
        }
        d.slots.push({name: name, bone: bi, color: color(assetjson.text(&s, "color")), attachment: assetjson.text(&s, "attachment"), blend: blend})
    }
    if !root.has("skins") {
        return fail "spine: нет skins"
    }
    skins := root["skins"].clone()
    if skins.text.len > 0 && skins.text[0] == 91 {
        skin_items := assetjson.array(skins.text)?
        for raw in &skin_items {
            s := assetjson.object(raw.text)?
            read_skin(*d, assetjson.text(&s, "name"), assetjson.child(&s, "attachments"))?
        }
    }
    else {
        values := assetjson.object(skins.text)?
        for name in &assetjson.keys(&values) {
            read_skin(*d, name, assetjson.object(values[name].text)?)?
        }
    }
    if d.skins.len > 1024 || d.attachments.len > 65536 {
        return fail "spine: слишком много skins/attachments"
    }
    read_animations(*d, assetjson.child(&root, "animations"))?
    return ok d
}

pub fun load(store: *sprite.Store, path: &string, atlas_path: &string = "") -> Data or string {
    source := assets.read(path)?
    atlas_name: string = (atlas_path).clone()
    if atlas_name == "" {
        ext := os.path_ext(path)
        atlas_name = "{path[0..path.len-ext.len]}.atlas"
    }
    atlas := assets.read(&atlas_name)?
    d := decode(&source, &atlas, &atlas_name)?
    d.file_name = path.clone()
    for i in 0..d.pages.len {
        d.pages[i].image = sprite.load(*store, d.pages[i].path)?
    }
    return ok d
}

file fun read_skin(d: *Data, name: &string, slots: &map[string, json.Raw]) -> void or string {
    skin: Skin = {name: name.clone()}
    for i in 0..d.slots.len {
        skin.table.push({})
    }
    for slot_name in &assetjson.keys(slots) {
        slot := slot_index(d, slot_name)
        if slot < 0 {
            continue
        }
        atts := assetjson.object(slots[slot_name].text)?
        for name in &assetjson.keys(&atts) {
            source := assetjson.object(atts[name].text)?
            kind := assetjson.text(&source, "type", "region")
            if kind != "region" && kind != "mesh" {
                d.warnings.push("spine: attachment {name} типа {kind} не поддержан оригинальным runtime")
                continue
            }
            att := read_attachment(d, &source, name)?
            id := d.attachments.len
            d.attachments.push(att)
            skin.entries.push({slot: slot, name: name.clone(), attachment: id})
            skin.table[slot][name] = id
        }
    }
    if name == "default" {
        d.default_skin = d.skins.len
    }
    d.skins.push(skin)
    return ok
}

file fun turn(x, y, c, s, ax, ay: f32) -> vec2 {
    return {
        x * c - y * s + ax, x * s + y * c + ay
    }
}

file fun read_attachment(d: &Data, a: &map[string, json.Raw], name: &string) -> Attachment or string {
    path := assetjson.text(a, "path", assetjson.text(a, "name", name))
    region := -1
    for i, r in &d.regions {
        if r.name == path {
            region = i
        }
    }
    if region < 0 {
        return fail "spine: нет region {path}"
    }
    r := (d.regions[region]).clone()
    att: Attachment = {name: name.clone(), page: r.page, color: color(assetjson.text(a, "color"))}
    pw := r.rotate ? r.h : r.w
    ph := r.rotate ? r.w : r.h
    att.region = {r.x, r.y, r.x + pw, r.y + ph}
    if assetjson.text(a, "type", "region") == "region" {
        w := assetjson.number(a, "width", r.orig_w)
        h := assetjson.number(a, "height", r.orig_h)
        sx := assetjson.number(a, "scaleX", 1)
        sy := assetjson.number(a, "scaleY", 1)
        angle := assetjson.number(a, "rotation") * f32(math.PI / 180)
        ax := assetjson.number(a, "x")
        ay := assetjson.number(a, "y")
        rsx := w / math.max(r.orig_w, f32(1)) * sx
        rsy := h / math.max(r.orig_h, f32(1)) * sy
        lx := -w / 2 * sx + r.off_x * rsx
        ly := -h / 2 * sy + r.off_y * rsy
        lx2 := lx + r.w * rsx
        ly2 := ly + r.h * rsy
        c := math.cos(angle)
        s := math.sin(angle)
        att.corners = {turn(lx, ly, c, s, ax, ay), turn(lx, ly2, c, s, ax, ay), turn(lx2, ly2, c, s, ax, ay), turn(lx2, ly, c, s, ax, ay)}
        u := r.x
        v := r.y
        u2 := r.x + pw
        v2 := r.y + ph
        att.uv4 = r.rotate ? vec2[4]{{u2, v2}, {u, v2}, {u, v}, {u2, v}} : vec2[4]{{u, v2}, {u, v}, {u2, v}, {u2, v2}}
        return ok att
    }
    att.kind = AttachmentKind.Mesh
    uvs: list[f32]
    if !a.has("uvs") {
        return fail "spine: mesh без uvs"
    }
    vs := a["uvs"].clone()
    json.decode(vs.text, *uvs)?
    if uvs.len % 2 != 0 || uvs.len == 0 || uvs.len > 131072 {
        return fail "spine: неверные uvs"
    }
    for i in 0..uvs.len / 2 {
        u := uvs[i * 2]
        v := uvs[i * 2 + 1]
        if r.rotate {
            att.uvs.push({r.x - (r.orig_h - r.off_y - r.h) + v * r.orig_h, r.y - (r.orig_w - r.off_x - r.w) + (1 - u) * r.orig_w})
        }
        else {
            att.uvs.push({r.x - r.off_x + u * r.orig_w, r.y - (r.orig_h - r.off_y - r.h) + v * r.orig_h})
        }
    }
    if !a.has("triangles") {
        return fail "spine: mesh без triangles"
    }
    tris := a["triangles"].clone()
    json.decode(tris.text, *att.triangles)?
    if !a.has("vertices") {
        return fail "spine: mesh без vertices"
    }
    vertices := a["vertices"].clone()
    json.decode(vertices.text, *att.vertices)?
    if att.triangles.len % 3 != 0 {
        return fail "spine: triangles не кратны трём"
    }
    for index in &att.triangles {
        if int(index) >= att.uvs.len {
            return fail "spine: triangle вне vertices"
        }
    }
    att.weighted = att.vertices.len != uvs.len
    if att.weighted {
        at := 0
        count := 0
        for at < att.vertices.len {
            n := att.vertices[at]
            if !(n >= 1 && n <= f32(d.bones.len) && math.floor(n) == n) {
                return fail "spine: неверный весовой vertex"
            }
            at += 1
            if int(n) > (att.vertices.len - at) / 4 {
                return fail "spine: обрезанные weights"
            }
            for j in 0..int(n) {
                bi := att.vertices[at]
                if !(bi >= 0 && bi < f32(d.bones.len) && math.floor(bi) == bi && att.vertices[at + 3] >= 0) {
                    return fail "spine: неверная bone/weight"
                }
                at += 4
            }
            count += 1
        }
        if count != att.uvs.len {
            return fail "spine: число weighted vertices не совпадает с uvs"
        }
    }
    return ok att
}
