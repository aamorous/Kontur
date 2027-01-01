package level

import "std:json"
import "std:os"
import "std:strings"
import "std:math"
import "assets"
import "sprite"
import "model"

pub const Max = 512

pub enum Kind {
    Sprite
    Model
}

pub struct Object {
    pub kind: Kind
    pub asset, tag, props: string
    pub pos: vec3
    pub rotation, scale: f32
    pub layer: int
    pub color: vec4
    pub flip: bool
    pub sprite: sprite.Handle
    model: int
    bounds: vec3
}

pub struct Level {
    pub objects: list[Object]
    pub name: string
    pub selected: int
    models: list[model.Asset]
    model_names: list[string]
}

struct JObject {
    kind, asset, tag, props: string
    x, y, z, rot: f32
    scale: f32?
    layer: int
    color: f32[4]?
    flip: bool
}

struct JLevel {
    objects: list[JObject]
}

pub fun decode(text: &string, name: &string = "") -> Level or string {
    if text.len > 16777216 {
        return fail "level: JSON больше 16 МиБ"
    }
    source: JLevel
    json.decode(text, *source)?
    if source.objects.len > Max {
        return fail "level: больше {Max} объектов"
    }
    lv: Level = {name: name.clone(), selected: -1}
    lv.objects.reserve(Max)
    for source in &source.objects {
        if source.kind != "" && source.kind != "sprite" && source.kind != "model" {
            return fail "level: неизвестный kind {source.kind}"
        }
        tint := source.color or f32[4]{1, 1, 1, 1}
        kind := source.kind == "model" ? Kind.Model : Kind.Sprite
        o: Object = {kind: kind, asset: source.asset.clone(), tag: source.tag.clone(), props: source.props.clone(), pos: {source.x, source.y, source.z}, rotation: source.rot, scale: source.scale or 1, layer: source.layer, color: {tint[0], tint[1], tint[2], tint[3]}, flip: source.flip, model: -1}
        if !valid(&o) {
            return fail "level: неверные поля объекта {o.asset}"
        }
        lv.objects.push(o)
    }
    return ok lv
}

file fun valid(o: &Object) -> bool {
    return o.asset != "" && math.abs(o.pos.x) < 1e20 && math.abs(o.pos.y) < 1e20 && math.abs(o.pos.z) < 1e20 && math.abs(o.scale) < 1e10 && math.abs(o.rotation) < 1e20 && math.abs(o.color.x) < 1e20 && math.abs(o.color.y) < 1e20 && math.abs(o.color.z) < 1e20 && math.abs(o.color.w) < 1e20
}

pub fun encode(lv: &Level) -> string or string {
    source: JLevel
    for o in &lv.objects {
        if !valid(o) {
            return fail "level: неверные поля объекта"
        }
        source.objects.push({kind: o.kind == Kind.Model ? "model" : "sprite", asset: o.asset.clone(), tag: o.tag.clone(), props: o.props.clone(), x: o.pos.x, y: o.pos.y, z: o.pos.z, rot: o.rotation, scale: o.scale, layer: o.layer, color: f32[4]{o.color.r, o.color.g, o.color.b, o.color.a}, flip: o.flip})
    }
    return ok json.encode(source)
}

file fun file_name(name: &string) -> string {
    return "levels/{name}.json"
}

pub fun load(name: &string, device_dir: &string = "") -> Level or string {
    data: string
    if device_dir != "" {
        switch result_value_1 in os.read_file(os.path_join(device_dir, "level_{name}.json")) {
        case fail:
            e := result_value_1

        case ok:
            text := result_value_1

            data = text.take()
        }
    }
    if data == "" {
        data = assets.read(file_name(name))?
    }
    return decode(&data, name)
}

pub fun save(lv: &Level, device_dir: &string = "") -> string or string {
    data := encode(lv)?
    file := os.path_join("assets", file_name(lv.name))
    switch e in os.write_file(&file, &data) {
    case fail:

        if device_dir == "" {
            return fail e
        }
        file = os.path_join(device_dir, "level_{lv.name}.json")
        os.write_file(&file, &data)?
        return ok file

    case ok:

        return ok file
    }
}

pub fun prop_text(o: &Object, key: &string, fallback: &string = "") -> string {
    at := 0
    for at < o.props.len {
        for at < o.props.len && (o.props[at] == 32 || o.props[at] == 9 || o.props[at] == 10 || o.props[at] == 13) {
            at += 1
        }
        start := at
        eq := -1
        for at < o.props.len && o.props[at] != 32 && o.props[at] != 9 && o.props[at] != 10 && o.props[at] != 13 {
            if eq < 0 && o.props[at] == 61 {
                eq = at
            }
            at += 1
        }
        if eq > start && o.props[start..eq] == key {
            return (o.props[eq + 1..at]).clone()
        }
    }
    return (fallback).clone()
}

pub fun prop_float(o: &Object, key: &string, fallback: f32 = 0) -> f32 {
    return f32(strings.parse_float(prop_text(o, key)) or f64(fallback))
}

pub fun prop_int(o: &Object, key: &string, fallback: int = 0) -> int {
    return strings.parse_int(prop_text(o, key)) or fallback
}

pub fun prop_bool(o: &Object, key: &string, fallback: bool = false) -> bool {
    t := prop_text(o, key)
    return t == "" ? fallback : t == "1" || t == "true" || t == "yes"
}

pub fun find(lv: &Level, tag: &string) -> int? {
    for i, o in &lv.objects {
        if o.tag == tag {
            return i
        }
    }
    return none
}

pub fun tagged(lv: &Level, tag: &string, cursor: *int) -> int, bool {
    for cursor < lv.objects.len {
        index := cursor
        cursor += 1
        if index >= 0 && lv.objects[index].tag == tag {
            return index, true
        }
    }
    return 0, false
}

pub fun tagged_into(lv: &Level, tag: &string, out: *list[int]) {
    out.clear()
    for i, o in &lv.objects {
        if o.tag == tag {
            out.push(i)
        }
    }
}

pub fun add(lv: *Level, asset: &string, pos: &vec3) -> int or string {
    if lv.objects.len >= Max {
        return fail "level: больше {Max} объектов"
    }
    path := strings.to_lower(asset)
    kind := strings.ends(&path, ".gltf") || strings.ends(&path, ".glb") || strings.ends(&path, ".obj") || strings.ends(&path, ".stl") ? Kind.Model : Kind.Sprite
    o: Object = {kind: kind, asset: asset.clone(), pos: pos, scale: 1, color: {1, 1, 1, 1}, model: -1}
    if !valid(&o) {
        return fail "level.add: неверные поля"
    }
    index := lv.objects.len
    lv.objects.push(o)
    return ok index
}

pub fun apply(lv: *Level, index: int, store: *sprite.Store) -> void or string {
    if index < 0 || index >= lv.objects.len {
        return fail "level.apply: индекс вне уровня"
    }
    o := (lv.objects[index]).clone()
    if o.kind != Kind.Sprite {
        return ok
    }
    if !store.items.has(o.sprite) {
        return fail "level.apply: sprite не создан"
    }
    store.items[o.sprite].x = o.pos.x
    store.items[o.sprite].y = o.pos.y
    store.items[o.sprite].rotation = o.rotation
    store.items[o.sprite].scale = o.scale
    store.items[o.sprite].z = o.layer
    store.items[o.sprite].color = o.color
    store.items[o.sprite].flip_x = o.flip
    return ok
}

pub fun spawn_object(lv: *Level, index: int, store: *sprite.Store) -> void or string {
    if index < 0 || index >= lv.objects.len {
        return fail "level.spawn_object: индекс вне уровня"
    }
    if lv.objects[index].kind != Kind.Sprite {
        return ok
    }
    bitmap := sprite.load(*store, lv.objects[index].asset)?
    if store.items.has(lv.objects[index].sprite) {
        _ = sprite.destroy(*store, lv.objects[index].sprite)
    }
    h := sprite.create(*store, bitmap)?
    lv.objects[index].sprite = h
    n := prop_int(lv.objects[index], "frames")
    if n > 1 {
        sprite.anim_play(*store, h, sprite.animation(bitmap, n, prop_float(lv.objects[index], "fps")))?
    }
    return apply(*lv, index, *store)
}

pub fun spawn(lv: *Level, store: *sprite.Store) -> void or string {
    for i in 0..lv.objects.len {
        spawn_object(*lv, i, *store)?
    }
    return ok
}

pub fun remove(lv: *Level, index: int, store: *sprite.Store) -> bool {
    if index < 0 || index >= lv.objects.len {
        return false
    }
    _ = sprite.destroy(*store, lv.objects[index].sprite)
    last := lv.objects.len - 1
    lv.objects.swap_remove(index)
    if lv.selected == last && index != last {
        lv.selected = index
    } else if lv.selected == index {
        lv.selected = -1
    }
    return true
}

pub fun clear(lv: *Level, store: *sprite.Store) {
    for o in &lv.objects {
        _ = sprite.destroy(*store, o.sprite)
    }
    lv.objects.clear()
    lv.selected = -1
}

pub fun free_models(lv: *Level, r: *model.Renderer) {
    for i in 0..lv.models.len {
        model.free_asset(*r, *lv.models[i])
    }
    lv.models.clear()
    lv.model_names.clear()
    for i in 0..lv.objects.len {
        lv.objects[i].model = -1
    }
}

pub fun prepare_models(lv: *Level, r: *model.Renderer) -> void or string {
    for i in 0..lv.objects.len {
        if lv.objects[i].kind != Kind.Model {
            continue
        }
        name := (lv.objects[i].asset).clone()
        index := -1
        for n, path in &lv.model_names {
            if path == name {
                index = n
            }
        }
        if index < 0 {
            if lv.models.len >= Max {
                return fail "level: кэш моделей заполнен"
            }
            asset := model.load(*r, &name)?
            index = lv.models.len
            lv.models.push(asset)
            lv.model_names.push(name)
        }
        lv.objects[i].model = index
        lo, hi: vec3
        first := true
        for part in &lv.models[index].parts {
            switch result_values in model.bounds(r, part.mesh) {
            case fail:
                e := result_values

                return fail e

            case ok:
                a, b := result_values

                if first {
                    lo = a
                    hi = b
                    first = false
                } else {
                    lo = {math.min(lo.x, a.x), math.min(lo.y, a.y), math.min(lo.z, a.z)}
                    hi = {math.max(hi.x, b.x), math.max(hi.y, b.y), math.max(hi.z, b.z)}
                }
            }
        }
        lv.objects[i].bounds = hi - lo
    }
    return ok
}

pub fun draw(lv: &Level, r: *model.Renderer) -> void or string {
    for i, o in &lv.objects {
        if o.kind != Kind.Model || o.scale == 0 {
            continue
        }
        if o.model < 0 || o.model >= lv.models.len {
            return fail "level.draw: сначала prepare_models"
        }
        color := o.color
        if i == lv.selected {
            color.r *= 1.25
            color.g *= 1.2
            color.b *= 0.85
        }
        model.draw_asset(*r, lv.models[o.model], {position: o.pos, rotation: {0, o.rotation, 0}, scale: {o.scale, o.scale, o.scale}}, color)?
    }
    return ok
}

pub fun restore(lv: *Level, store: *sprite.Store, objects: &list[Object]) -> void or string {
    if objects.len > Max {
        return fail "level.restore: больше {Max} объектов"
    }
    clear(*lv, *store)
    for o in &objects {
        copy := o.clone()
        copy.sprite = {}
        lv.objects.push(copy)
    }
    return spawn(*lv, *store)
}
