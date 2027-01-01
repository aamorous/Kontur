package tiled

import "std:math"
import "shape"
import "engine:internal/render"
import "camera"
import "sprite"
import "viewport"

// Draws are direct Canvas commands. Call under, sprites, over in script order;
// no deferred closure or hidden current camera is installed by this package.
pub fun draw(canvas: *shape.Canvas, map: &Map, view: &camera.Camera, pixel_scale: f32 = 1) -> void or string {
    if !valid_view(view) {
        return fail "tiled: неверная камера"
    }
    shape.save(*canvas)
    camera.apply(view, *canvas)
    shape.material(*canvas, render.Material.Texture)
    defer {
        _ = shape.restore(*canvas)
    }
    for layer in &map.layers {
        if layer.visible {
            draw_layer_at(*canvas, map, layer, view, pixel_scale)?
        }
    }
    return ok
}

pub fun draw_layer(canvas: *shape.Canvas, map: &Map, name: &string, view: &camera.Camera, pixel_scale: f32 = 1) -> void or string {
    index := layer(map, name) or return ok
    if !valid_view(view) {
        return fail "tiled: неверная камера"
    }
    shape.save(*canvas)
    camera.apply(view, *canvas)
    shape.material(*canvas, render.Material.Texture)
    defer {
        _ = shape.restore(*canvas)
    }
    return draw_layer_at(*canvas, map, map.layers[index], view, pixel_scale)
}

pub fun draw_under(canvas: *shape.Canvas, map: &Map, view: &camera.Camera, pixel_scale: f32 = 1) -> void or string {
    return draw_some(*canvas, map, view, false, pixel_scale)
}

pub fun draw_over(canvas: *shape.Canvas, map: &Map, view: &camera.Camera, pixel_scale: f32 = 1) -> void or string {
    return draw_some(*canvas, map, view, true, pixel_scale)
}

file fun draw_some(canvas: *shape.Canvas, map: &Map, view: &camera.Camera, over: bool, pixel_scale: f32) -> void or string {
    if !valid_view(view) {
        return fail "tiled: неверная камера"
    }
    shape.save(*canvas)
    camera.apply(view, *canvas)
    shape.material(*canvas, render.Material.Texture)
    defer {
        _ = shape.restore(*canvas)
    }
    if !over && map.background.w > 0 {
        extent := size(map)
        shape.rect(*canvas, {0, 0, extent.x, extent.y}, map.background)
    }
    for layer in &map.layers {
        if layer.visible && layer.over == over {
            draw_layer_at(*canvas, map, layer, view, pixel_scale)?
        }
    }
    return ok
}

file fun bounds(view: &camera.Camera) -> vec2, vec2 {
    points: vec2[4] = {camera.to_world(view, {}), camera.to_world(view, {view.screen.x, 0}), camera.to_world(view, {0, view.screen.y}), camera.to_world(view, view.screen)}
    lo, hi := points[0], points[0]
    for point in &points {
        lo = {math.min(lo.x, point.x), math.min(lo.y, point.y)}
        hi = {math.max(hi.x, point.x), math.max(hi.y, point.y)}
    }
    return lo, hi
}

file fun uv(tile: &TilePicture, gid: u32) -> viewport.Rect, f32 {
    result := tile.source
    turn := f32(0)
    fx, fy := (gid & FlipH) != 0, (gid & FlipV) != 0
    if (gid & FlipD) != 0 {
        turn = 90
        fx = (gid & FlipV) != 0
        fy = (gid & FlipH) == 0
    }
    if fx {
        result.x += result.w
        result.w = -result.w
    }
    if fy {
        result.y += result.h
        result.h = -result.h
    }
    return {result.x / tile.image.size.x, result.y / tile.image.size.y, result.w / tile.image.size.x, result.h / tile.image.size.y}, turn
}

file fun draw_tile(canvas: *shape.Canvas, tile: &TilePicture, x, y, w, h: f32, gid: u32, color: &vec4, view: &camera.Camera, pixel_scale: f32) {
    source, turn := uv(tile, gid)
    area: viewport.Rect = {x, y, w, h}
    if camera.rotation(view) == 0 {
        scale := pixel_scale > 0 && pixel_scale <= 64 ? pixel_scale : f32(1)
        a, b := camera.to_screen(view, {x, y}), camera.to_screen(view, {x + w, y + h})
        a = {math.round(a.x * scale) / scale, math.round(a.y * scale) / scale}
        b = {math.round(b.x * scale) / scale, math.round(b.y * scale) / scale}
        if b.x <= 0 || b.y <= 0 || a.x >= view.screen.x || a.y >= view.screen.y {
            return
        }
        first, last := camera.to_world(view, a), camera.to_world(view, b)
        area = {first.x, first.y, last.x - first.x, last.y - first.y}
    }
    if turn == 0 {
        shape.image(*canvas, tile.image.texture, area, source, color)
    }
    else {
        a, b, d, e := vec2{source.x, source.y}, vec2{source.x + source.w, source.y}, vec2{source.x + source.w, source.y + source.h}, vec2{source.x, source.y + source.h}
        shape.image_uv(*canvas, tile.image.texture, area, {e, a, b, d}, color)
    }
}

pub fun refresh_bounds(map: *Map) {
    result: vec2
    for set in &map.tilesets {
        w, h := f32(set.tile_w), f32(set.tile_h)
        for tile in &set.tiles {
            size := tile.size
            if tile.image > 0 && tile.image <= map.images.len {
                size = {math.max(size.x, map.images[tile.image - 1].image.size.x), math.max(size.y, map.images[tile.image - 1].image.size.y)}
            }
            w = math.max(w, size.x)
            h = math.max(h, size.y)
        }
        result = {math.max(result.x, w + math.abs(set.offset.x)), math.max(result.y, h + math.abs(set.offset.y))}
    }
    map.pad = result
}

file fun valid_view(view: &camera.Camera) -> bool {
    return view.zoom >= 1e-6 && view.zoom < 1e9 && view.screen.x > 0 && view.screen.x <= 1e7 && view.screen.y > 0 && view.screen.y <= 1e7 &&
    math.abs(view.position.x) < 1e30 && math.abs(view.position.y) < 1e30 && math.abs(camera.rotation(view)) < 1e10
}

file fun reaches(map: &Map, layer: &Layer, origin, lo, hi: &vec2) -> bool {
    tw, th := f32(map.tile_w), f32(map.tile_h)
    first, last := origin + vec2{f32(layer.x) * tw, f32(layer.y) * th}, origin + vec2{f32(layer.x + layer.w) * tw, f32(layer.y + layer.h) * th}
    if map.orientation == Orientation.Isometric {
        points: vec2[4] = {cell_center(map, layer.x, layer.y), cell_center(map, layer.x + layer.w, layer.y), cell_center(map, layer.x, layer.y + layer.h), cell_center(map, layer.x + layer.w, layer.y + layer.h)}
        first = points[0] + origin
        last = first
        for point in &points {
            first = {math.min(first.x, point.x + origin.x), math.min(first.y, point.y + origin.y)}
            last = {math.max(last.x, point.x + origin.x), math.max(last.y, point.y + origin.y)}
        }
    }
    return hi.x >= first.x - map.pad.x && hi.y >= first.y - map.pad.y && lo.x <= last.x + map.pad.x && lo.y <= last.y + map.pad.y
}

file fun draw_layer_at(canvas: *shape.Canvas, map: &Map, layer: &Layer, view: &camera.Camera, pixel_scale: f32) -> void or string {
    if layer.color.w <= 0 || !(view.zoom > 0 && view.zoom < 1e9) {
        return ok
    }
    origin := layer.offset + (view.position - map.parallax_origin) * (vec2{1, 1} - layer.parallax)
    switch layer.kind {
    case Image:
        image := picture(map, layer.image) or return ok
        if !layer.repeat_x && !layer.repeat_y {
            shape.image(*canvas, image.texture, {origin.x, origin.y, image.size.x, image.size.y}, {0, 0, 1, 1}, layer.color)
            return ok
        }
        lo, hi := bounds(view)
        x, y, w, h := origin.x, origin.y, image.size.x, image.size.y
        if layer.repeat_x {
            x = lo.x
            w = hi.x - lo.x
        }
        if layer.repeat_y {
            y = lo.y
            h = hi.y - lo.y
        }
        return sprite.draw_tiled(*canvas, image, {x, y, w, h}, {x - origin.x, y - origin.y}, 1, layer.color)
    case Objects:
        end := math.min(layer.first + layer.count, map.objects.len)
        for i in math.max(layer.first, 0)..end {
            item := &map.objects[i]
            if item.shape != Shape.Tile || !item.visible || item.spawned != {} {
                continue
            }
            tile := tile_picture(map, item.gid) or continue
            w, h := item.w > 0 ? item.w : tile.source.w, item.h > 0 ? item.h : tile.source.h
            at := to_world(map, item.x, item.y) - layer.offset + origin
            pivot := map.orientation == Orientation.Isometric ? f32(0.5) : f32(0)
            source, unused := uv(tile, item.gid & ~FlipD)
            shape.save(*canvas)
            shape.translate(*canvas, at)
            shape.rotate(*canvas, item.rotation * 0.017453292519943295)
            shape.image(*canvas, tile.image.texture, {-w * pivot, -h, w, h}, source, layer.color)
            _ = shape.restore(*canvas)
        }
    case Tiles:
        if layer.w <= 0 || layer.h <= 0 || map.tile_w <= 0 || map.tile_h <= 0 {
            return ok
        }
        if map.orientation == Orientation.Orthogonal {
            draw_ortho(*canvas, map, layer, origin, view, pixel_scale)
        }
        else if map.orientation == Orientation.Isometric {
            draw_iso(*canvas, map, layer, origin, view, pixel_scale)
        }
    }
    return ok
}

file fun draw_ortho(canvas: *shape.Canvas, map: &Map, layer: &Layer, origin: &vec2, view: &camera.Camera, pixel_scale: f32) {
    tw, th := f32(map.tile_w), f32(map.tile_h)
    lo, hi := bounds(view)
    pad := map.pad
    if !reaches(map, layer, origin, lo, hi) {
        return
    }
    x0 := math.max(int(math.floor((lo.x - origin.x - pad.x) / tw)), layer.x)
    y0 := math.max(int(math.floor((lo.y - origin.y - pad.y) / th)), layer.y)
    x1 := math.min(int(math.floor((hi.x - origin.x + pad.x) / tw)) + 1, layer.x + layer.w)
    y1 := math.min(int(math.floor((hi.y - origin.y + pad.y) / th)) + 1, layer.y + layer.h)
    for cy in y0..y1 {
        for cx in x0..x1 {
            at := (cy - layer.y) * layer.w + cx - layer.x
            if at < 0 || at >= layer.data.len {
                continue
            }
            gid := layer.data[at]
            set, id := tileset_of(map, gid)
            if set < 0 {
                continue
            }
            tile := tile_picture(map, gid) or continue
            x := origin.x + f32(cx) * tw + map.tilesets[set].offset.x
            y := origin.y + f32(cy + 1) * th - tile.source.h + map.tilesets[set].offset.y
            draw_tile(*canvas, tile, x, y, tile.source.w, tile.source.h, gid, layer.color, view, pixel_scale)
        }
    }
}

file fun draw_iso(canvas: *shape.Canvas, map: &Map, layer: &Layer, origin: &vec2, view: &camera.Camera, pixel_scale: f32) {
    tw, th := f32(map.tile_w), f32(map.tile_h)
    lo, hi := bounds(view)
    pad := map.pad
    if !reaches(map, layer, origin, lo, hi) {
        return
    }
    corners: vec2[4] = {lo - origin - pad, {hi.x + pad.x, lo.y - pad.y} - origin, {lo.x - pad.x, hi.y + pad.y} - origin, hi + pad - origin}
    x0, y0, x1, y1 := 9223372036854775807, 9223372036854775807, -9223372036854775808, -9223372036854775808
    for corner in &corners {
        x, y := cell(map, corner.x, corner.y)
        x0 = math.min(x0, x)
        y0 = math.min(y0, y)
        x1 = math.max(x1, x)
        y1 = math.max(y1, y)
    }
    x0 = math.max(x0 - 1, layer.x)
    y0 = math.max(y0 - 1, layer.y)
    x1 = math.min(x1 + 1, layer.x + layer.w - 1)
    y1 = math.min(y1 + 1, layer.y + layer.h - 1)
    if x0 > x1 || y0 > y1 {
        return
    }
    for sum in x0 + y0..=x1 + y1 {
        for cx in math.max(x0, sum - y1)..=math.min(x1, sum - y0) {
            cy := sum - cx
            at := (cy - layer.y) * layer.w + cx - layer.x
            if at < 0 || at >= layer.data.len {
                continue
            }
            gid := layer.data[at]
            set, id := tileset_of(map, gid)
            if set < 0 {
                continue
            }
            tile := tile_picture(map, gid) or continue
            top := vec2{f32(cx - cy) * tw / 2 + f32(map.height) * tw / 2, f32(cx + cy) * th / 2}
            x := origin.x + top.x - tile.source.w / 2 + map.tilesets[set].offset.x
            y := origin.y + top.y + th - tile.source.h + map.tilesets[set].offset.y
            draw_tile(*canvas, tile, x, y, tile.source.w, tile.source.h, gid, layer.color, view, pixel_scale)
        }
    }
}
