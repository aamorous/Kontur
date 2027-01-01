package tiled

import "std:math"
import "sprite"
import "viewport"

pub fun bind_image(map: *Map, path: &string, image: &sprite.Image) -> bool {
    at := map.image_of.get(path) or return false
    if !(image.size.x > 0 && image.size.y > 0) {
        return false
    }
    map.images[at - 1].image = image
    refresh_bounds(*map)
    return true
}

pub fun set_time(map: *Map, seconds: f64) {
    time := seconds >= 0 && seconds < 1e30 ? seconds : f64(0)
    for ref in &map.animated {
        total := map.tilesets[ref.tileset].tiles[ref.tile].duration
        if !(total > 0) {
            map.tilesets[ref.tileset].tiles[ref.tile].current = map.tilesets[ref.tileset].tiles[ref.tile].frames[0].tile
            continue
        }
        phase := math.mod(f32(time), total)
        picked := map.tilesets[ref.tileset].tiles[ref.tile].frames[0].tile
        for frame in &map.tilesets[ref.tileset].tiles[ref.tile].frames {
            picked = frame.tile
            if phase < frame.duration {
                break
            }
            phase -= frame.duration
        }
        map.tilesets[ref.tileset].tiles[ref.tile].current = picked
    }
}

fun picture(map: &Map, id: int) -> sprite.Image? {
    if id < 1 || id > map.images.len {
        return none
    }
    result := map.images[id - 1].image
    if result.size.x <= 0 || result.size.y <= 0 {
        return none
    }
    return result
}

pub fun tile_picture(map: &Map, gid: u32) -> TilePicture? {
    set_index, original := tileset_of(map, gid)
    if set_index < 0 {
        return none
    }
    id := original
    if at := map.tilesets[set_index].tile_of.get(id) {
        if map.tilesets[set_index].tiles[at].frames.len > 0 {
            id = map.tilesets[set_index].tiles[at].current
        }
    }
    if id < 0 || id >= map.tilesets[set_index].count {
        return none
    }
    if map.tilesets[set_index].image == 0 {
        at := map.tilesets[set_index].tile_of.get(id) or return none
        image := picture(map, map.tilesets[set_index].tiles[at].image) or return none
        size := map.tilesets[set_index].tiles[at].size
        if size.x <= 0 {
            size.x = image.size.x
        }
        if size.y <= 0 {
            size.y = image.size.y
        }
        return {image: image, source: {0, 0, size.x, size.y}}
    }
    image := picture(map, map.tilesets[set_index].image) or return none
    columns := math.max(map.tilesets[set_index].columns, 1)
    width, height := map.tilesets[set_index].tile_w, map.tilesets[set_index].tile_h
    x := map.tilesets[set_index].margin + (id % columns) * (width + map.tilesets[set_index].spacing)
    y := map.tilesets[set_index].margin + (id / columns) * (height + map.tilesets[set_index].spacing)
    if width <= 0 || height <= 0 || f32(x + width) > image.size.x || f32(y + height) > image.size.y {
        return none
    }
    return {
        image: image, source: {f32(x), f32(y), f32(width), f32(height)}
    }
}

pub fun spawn(map: *Map, sprites: *sprite.Store, index: int, z: int = 0) -> sprite.Handle or string {
    if index < 0 || index >= map.objects.len {
        return fail "tiled.spawn: нет объекта"
    }
    center := center(map, map.objects[index])
    handle := sprite.create(*sprites, {}, center.x, center.y)?
    sprites.items[handle].z = z
    if map.objects[index].shape == Shape.Tile {
        if tile := tile_picture(map, map.objects[index].gid) {
            sprites.items[handle].image = tile.image
            sprites.items[handle].src = tile.source
            sprites.items[handle].w = map.objects[index].w > 0 ? map.objects[index].w : tile.source.w
            sprites.items[handle].h = map.objects[index].h > 0 ? map.objects[index].h : tile.source.h
            sprites.items[handle].flip_x = (map.objects[index].gid & FlipH) != 0
            sprites.items[handle].flip_y = (map.objects[index].gid & FlipV) != 0
            offset := object_offset(map, map.objects[index])
            at := to_world(map, map.objects[index].x, map.objects[index].y) + offset
            sprites.items[handle].x = at.x
            sprites.items[handle].y = at.y
            sprites.items[handle].pivot_x = map.orientation == Orientation.Isometric ? f32(0.5) : f32(0)
            sprites.items[handle].pivot_y = 1
            sprites.items[handle].rotation = map.objects[index].rotation
            sprites.items[handle].visible = map.objects[index].visible
            layer := map.objects[index].layer
            if layer >= 0 && layer < map.layers.len {
                sprites.items[handle].visible = sprites.items[handle].visible && map.layers[layer].visible
                sprites.items[handle].color = map.layers[layer].color
            }
        }
    }
    map.objects[index].spawned = handle
    return ok handle
}

pub fun unspawn(map: *Map, index: int) {
    if index >= 0 && index < map.objects.len {
        map.objects[index].spawned = {}
    }
}
