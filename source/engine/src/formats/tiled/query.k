package tiled

import "std:math"
import "std:strings"
import "collide"

pub fun prop(props: &list[Property], key: &string, fallback: &string = "") -> string {
    for property in &props {
        if property.name == key {
            return (property.value).clone()
        }
    }
    return (fallback).clone()
}

pub fun prop_int(props: &list[Property], key: &string, fallback: int) -> int {
    text := prop(props, key)
    switch result_value in strings.parse_int(&text) {
    case fail:
        failure := result_value

    case ok:
        integer := result_value

        return integer
    }

    value := strings.parse_float(&text) or return fallback
    if !(value >= -9223372036854775808.0 && value < 9223372036854775808.0) {
        return fallback
    }
    return int(value)
}

pub fun prop_float(props: &list[Property], key: &string, fallback: f32) -> f32 {
    value := strings.parse_float(prop(props, key)) or return fallback
    return value >= -3.4028234663852886e38 && value <= 3.4028234663852886e38 ? f32(value) : fallback
}

pub fun prop_bool(props: &list[Property], key: &string, fallback: bool) -> bool {
    text := prop(props, key)
    return text == "" ? fallback : text == "true" || text == "1"
}

pub fun parse_color(text: &string, fallback: &vec4 = {}) -> vec4 {
    s := text.starts("#") ? text[1..] : text
    if s.len != 6 && s.len != 8 {
        return fallback
    }
    value: u32
    for i in 0..s.len {
        c := s[i]
        digit := c >= '0' && c <= '9' ? int(c - '0') : c >= 'a' && c <= 'f' ? int(c - 'a') + 10 : c >= 'A' && c <= 'F' ? int(c - 'A') + 10 : -1
        if digit < 0 {
            return fallback
        }
        value = (value << 4) | u32(digit)
    }
    return {
        f32((value >> 16) & 255) / 255, f32((value >> 8) & 255) / 255, f32(value & 255) / 255, s.len == 8 ? f32((value >> 24) & 255) / 255 : f32(1)
    }
}

pub fun prop_color(props: &list[Property], key: &string, fallback: &vec4 = {}) -> vec4 {
    return parse_color(prop(props, key), fallback)
}

pub fun layer(map: &Map, name: &string) -> int? {
    for i, item in &map.layers {
        if item.name == name {
            return i
        }
    }
    return none
}

pub fun object(map: &Map, name: &string) -> int? {
    for i, item in &map.objects {
        if item.name == name {
            return i
        }
    }
    return none
}

pub fun next_object(map: &Map, class_name: &string, in_layer: &string, cursor: *int) -> int? {
    if cursor < 0 {
        cursor = 0
    }
    for cursor < map.objects.len {
        at := cursor
        cursor += 1
        item := &map.objects[at]
        if class_name != "" && item.class_name != class_name {
            continue
        }
        if in_layer != "" && (item.layer < 0 || item.layer >= map.layers.len || map.layers[item.layer].name != in_layer) {
            continue
        }
        return at
    }
    return none
}

pub fun objects(map: &Map, class_name: &string = "", in_layer: &string = "") -> list[int] {
    result: list[int]
    for id in &next_object(map, class_name, in_layer) {
        result.push(id)
    }
    return result
}

pub fun tileset_of(map: &Map, gid: u32) -> int, int {
    g := int(gid & Gid)
    best := -1
    if g == 0 {
        return -1, 0
    }
    for i, set in &map.tilesets {
        if set.first_gid <= g && (best < 0 || set.first_gid > map.tilesets[best].first_gid) {
            best = i
        }
    }
    return best, best >= 0 ? g - map.tilesets[best].first_gid : 0
}

pub fun tile_info(map: &Map, gid: u32) -> TileRef? {
    set, id := tileset_of(map, gid)
    if set < 0 {
        return none
    }
    if at := map.tilesets[set].tile_of.get(id) {
        return {tileset: set, tile: at}
    }
    return none
}

pub fun tile_props(map: &Map, gid: u32) -> &list[Property] {
    if ref := tile_info(map, gid) {
        return map.tilesets[ref.tileset].tiles[ref.tile].props[..]
    }
    return map.props[0..0]
}

pub fun tile(map: &Map, layer_index, cx, cy: int) -> u32 {
    if layer_index < 0 || layer_index >= map.layers.len {
        return 0
    }
    at := cell_index(map.layers[layer_index], cx, cy) or return 0
    return map.layers[layer_index].data[at]
}

file fun cell_index(item: &Layer, cx, cy: int) -> int? {
    if item.kind != LayerKind.Tiles || item.w <= 0 || item.h <= 0 || item.w > 16777216 || item.h > 16777216 {
        return none
    }
    x, y := (cx as u64) -% (item.x as u64), (cy as u64) -% (item.y as u64)
    if x >= u64(item.w) || y >= u64(item.h) {
        return none
    }
    at := int(y) * item.w + int(x)
    if at >= item.data.len {
        return none
    }
    return at
}

pub fun set_tile(map: *Map, layer_index, cx, cy: int, gid: u32) {
    if layer_index < 0 || layer_index >= map.layers.len {
        return
    }
    at := cell_index(map.layers[layer_index], cx, cy)?
    map.layers[layer_index].data[at] = gid
}

pub fun cell(map: &Map, wx, wy: f32) -> int, int {
    tw, th := f32(math.max(map.tile_w, 1)), f32(math.max(map.tile_h, 1))
    if map.orientation == Orientation.Isometric {
        x, y := (wx - f32(map.height) * tw / 2) / (tw / 2), wy / (th / 2)
        return int(math.floor((x + y) / 2)), int(math.floor((y - x) / 2))
    }
    return int(math.floor(wx / tw)), int(math.floor(wy / th))
}

pub fun tile_at(map: &Map, layer_name: &string, wx, wy: f32) -> u32 {
    at := layer(map, layer_name) or return 0
    x, y := cell(map, wx - map.layers[at].offset.x, wy - map.layers[at].offset.y)
    return tile(map, at, x, y) & Gid
}

pub fun cell_center(map: &Map, cx, cy: int) -> vec2 {
    tw, th := f32(map.tile_w), f32(map.tile_h)
    if map.orientation == Orientation.Isometric {
        return { (f32(cx) - f32(cy)) * tw / 2 + f32(map.height) * tw / 2, (f32(cx) + f32(cy) + 1) * th / 2}
    }
    return {
        (f32(cx) + 0.5) * tw, (f32(cy) + 0.5) * th
    }
}

pub fun size(map: &Map) -> vec2 {
    if map.orientation == Orientation.Isometric {
        return { (f32(map.width) + f32(map.height)) * f32(map.tile_w) / 2, (f32(map.width) + f32(map.height)) * f32(map.tile_h) / 2}
    }
    return {
        f32(map.width) * f32(map.tile_w), f32(map.height) * f32(map.tile_h)
    }
}

pub fun to_world(map: &Map, x, y: f32) -> vec2 {
    if map.orientation != Orientation.Isometric {
        return {x, y}
    }
    tx, ty := x / f32(math.max(map.tile_h, 1)), y / f32(math.max(map.tile_h, 1))
    return {
        (tx - ty) * f32(map.tile_w) / 2 + f32(map.height) * f32(map.tile_w) / 2, (tx + ty) * f32(map.tile_h) / 2
    }
}

fun object_offset(map: &Map, item: &Object) -> vec2 {
    return item.layer >= 0 && item.layer < map.layers.len ? map.layers[item.layer].offset : vec2{}
}

pub fun center(map: &Map, item: &Object) -> vec2 {
    offset := object_offset(map, item)
    switch item.shape {
    case Point:
        return to_world(map, item.x, item.y) + offset
    case Polygon, Polyline:
        point: vec2
        for p in &item.points {
            point += p
        }
        if item.points.len > 0 {
            point /= f32(item.points.len)
        }
        return to_world(map, item.x + point.x, item.y + point.y) + offset
    case Tile:
        at := to_world(map, item.x, item.y) + offset
        return at + (map.orientation == Orientation.Isometric ? vec2{0, -item.h / 2} : collide.turn({item.w / 2, -item.h / 2}, item.rotation))
    default:
        if map.orientation == Orientation.Isometric {
            return to_world(map, item.x + item.w / 2, item.y + item.h / 2) + offset
        }
        return vec2{item.x, item.y} + collide.turn({item.w / 2, item.h / 2}, item.rotation) + offset
    }
}

pub fun contains(map: &Map, item: &Object, wx, wy: f32) -> bool {
    offset := object_offset(map, item)
    point := collide.turn(vec2{wx, wy} - offset - vec2{item.x, item.y}, -item.rotation)
    switch item.shape {
    case Rectangle, Text:
        return point.x >= 0 && point.y >= 0 && point.x < item.w && point.y < item.h
    case Tile:
        return point.x >= 0 && point.y >= -item.h && point.x < item.w && point.y < 0
    case Ellipse:
        if item.w <= 0 || item.h <= 0 {
            return false
        }
        d := (point - vec2{item.w / 2, item.h / 2}) / vec2{item.w / 2, item.h / 2}
        return math.dot(d, d) <= 1
    case Polygon:
        inside := false
        previous := item.points.len - 1
        for i, a in &item.points {
            b := item.points[previous]
            if (a.y > point.y) != (b.y > point.y) && point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x {
                inside = !inside
            }
            previous = i
        }
        return inside
    default:
        return false
    }
}
