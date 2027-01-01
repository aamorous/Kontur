package sprite

import "image"
import "system"
import "engine:internal/render"
import "shape"
import "viewport"
import "std:math"

// Load at initialization; repeated paths reuse the same GPU texture.
pub fun load(s: *Store, path: &string, linear: bool = true, mipmaps: bool = false) -> Image or string {
    if cached := s.images.get(path) {
        return ok cached
    }
    bitmap := image.load(path)?
    return remember(*s, path, &bitmap, linear, mipmaps)
}

pub fun load_data(s: *Store, key: &string, data: &string, linear: bool = true, mipmaps: bool = false) -> Image or string {
    if key == "" {
        return fail "sprite.load_data: непустое имя ресурса"
    }
    if cached := s.images.get(key) {
        return ok cached
    }
    bitmap := image.decode(data)?
    return remember(*s, key, &bitmap, linear, mipmaps)
}

file fun remember(s: *Store, key: &string, bitmap: &image.Bitmap, linear, mipmaps: bool) -> Image or string {
    texture := image.upload(bitmap, linear, mipmaps)?
    result: Image = {texture: texture, size: {f32(bitmap.width), f32(bitmap.height)}}
    s.images[key] = result
    return ok result
}

file fun release_images(s: *Store) -> void or string {
    failure: string? = none
    for _, bitmap in &s.images {
        switch reason in system.texture_free(bitmap.texture) {
        case ok:
            {}
        case fail:
            if failure == none {
                failure = reason
            }
        }
    }
    s.images = {}
    if reason := failure {
        return fail reason
    }
    return ok
}

// Drop also prevents cloning the pool together with its internal handle lists.
@drop
file fun release(s: *Store) {
    _ = release_images(*s)
}

pub fun close(s: *Store) -> void or string {
    failure := release_images(*s)
    s.items = {}
    s.order = {}
    s.scratch = {}
    s.sorted = {}
    s.layers = {}
    s.extra = {}
    s.texts = {}
    s.first_free_text = 0
    s.active_texts = 0
    s.capacity = 0
    s.now = 0
    s.stamp = 0
    s.sorting_on = false
    return failure
}

pub fun size(picture: &Image) -> vec2 {
    return picture.size
}

pub fun draw_image(c: *shape.Canvas, picture: &Image, area: &viewport.Rect, color: &vec4 = {1, 1, 1, 1}) {
    draw_region(*c, picture, area, {0, 0, 1, 1}, color)
}

// Metadata belongs to this Image value. Existing cached images and other
// copies are unchanged; copying the configured Image copies its slicing.
pub fun set_slice9(picture: *Image, borders: &vec4, scale: f32 = 1, tile: bool = false) -> void or string {
    for i in 0..4 {
        if !(borders[i] >= 0 && borders[i] <= 1e8) {
            return fail "sprite.set_slice9: конечные неотрицательные границы"
        }
    }
    if !(scale >= 0 && scale <= 1e8) {
        return fail "sprite.set_slice9: конечный неотрицательный масштаб"
    }
    if borders == vec4 {} {
        picture.slice = none
        return ok
    }
    if !(picture.size.x > 0 && picture.size.x <= 1e8 && picture.size.y > 0 && picture.size.y <= 1e8 && borders.x + borders.z <= picture.size.x && borders.y + borders.w <= picture.size.y) {
        return fail "sprite.set_slice9: границы выходят за изображение"
    }
    picture.slice = Slice9{borders: borders, scale: math.max(scale, f32(1)), tile: tile}
    return ok
}

fun draw_region(c: *shape.Canvas, picture: &Image, area, uv: &viewport.Rect, color: &vec4, flip_x: bool = false, flip_y: bool = false) {
    if slicing := picture.slice {
        source := uv
        destination := area
        if flip_x || flip_y {
            // Reflect the complete repeated pattern, including the cropped
            // last copy, rather than reversing each tile independently.
            shape.save(*c)
            shape.translate(*c, {area.x + (flip_x ? area.w : f32(0)), area.y + (flip_y ? area.h : f32(0))})
            shape.scale(*c, {flip_x ? f32(-1) : f32(1), flip_y ? f32(-1) : f32(1)})
            destination = {0, 0, area.w, area.h}
            if flip_x {
                source.x += source.w
                source.w = -source.w
            }
            if flip_y {
                source.y += source.h
                source.h = -source.h
            }
        }
        shape.nine_slice(*c, {texture: picture.texture, size: {picture.size.x * math.abs(source.w), picture.size.y * math.abs(source.h)}, borders: slicing.borders, uv: source, scale: slicing.scale, tile: slicing.tile}, destination, color, snap: false)
        if flip_x || flip_y {
            _ = shape.restore(*c)
        }
    } else {
        shape.image(*c, picture.texture, area, uv, color)
    }
}

pub fun draw_part(c: *shape.Canvas, picture: &Image, area, pixels: &viewport.Rect, color: &vec4 = {1, 1, 1, 1}) {
    if picture.size.x <= 0 || picture.size.y <= 0 {
        return
    }
    shape.image(*c, picture.texture, area, {pixels.x / picture.size.x, pixels.y / picture.size.y, pixels.w / picture.size.x, pixels.h / picture.size.y}, color)
}

pub fun draw_rotated(c: *shape.Canvas, picture: &Image, area: &viewport.Rect, degrees: f32, color: &vec4 = {1, 1, 1, 1}) {
    shape.save(*c)
    shape.translate(*c, {area.x + area.w / 2, area.y + area.h / 2})
    shape.rotate(*c, degrees * 0.017453292519943295)
    draw_image(*c, picture, {-area.w / 2, -area.h / 2, area.w, area.h}, color)
    switch failure in shape.restore(*c) {
    case fail:

        panic("sprite transform stack")

    case ok:
    }
}

// Crop edge tiles in CPU geometry. This also works for clamped textures and
// atlas regions; relying on sampler REPEAT would wrap the whole atlas.
pub fun draw_tiled(c: *shape.Canvas, picture: &Image, area: &viewport.Rect, offset: &vec2 = {}, scale: f32 = 1, color: &vec4 = {1, 1, 1, 1}) -> void or string {
    if area.w <= 0 || area.h <= 0 {
        return ok
    }
    w, h := picture.size.x * scale, picture.size.y * scale
    if !(w > 0 && w < 1e30 && h > 0 && h < 1e30 && area.w < 1e8 && area.h < 1e8 && math.abs(area.x) < 1e8 && math.abs(area.y) < 1e8 && math.abs(offset.x) < 1e12 && math.abs(offset.y) < 1e12) {
        return fail "sprite.draw_tiled: неверный размер, смещение или масштаб"
    }
    ox := offset.x - math.floor(offset.x / w) * w
    oy := offset.y - math.floor(offset.y / h) * h
    columns, rows := math.ceil((area.w + ox) / w), math.ceil((area.h + oy) / h)
    if !(columns >= 1 && rows >= 1 && columns * rows <= 65536) {
        return fail "sprite.draw_tiled: больше 65536 плиток"
    }
    for row in 0..int(rows) {
        for column in 0..int(columns) {
            x, y := area.x - ox + f32(column) * w, area.y - oy + f32(row) * h
            left, top := math.max(x, area.x), math.max(y, area.y)
            right, bottom := math.min(x + w, area.x + area.w), math.min(y + h, area.y + area.h)
            if right <= left || bottom <= top {
                continue
            }
            shape.image(*c, picture.texture, {left, top, right - left, bottom - top}, { (left - x) / w, (top - y) / h, (right - left) / w, (bottom - top) / h}, color)
        }
    }
    return ok
}

pub fun slice9(picture: &Image, borders: &vec4, scale: f32 = 1, tile: bool = false) -> shape.NineSlice {
    return {
        texture: picture.texture, size: picture.size, borders: borders, scale: scale, tile: tile
    }
}

pub fun anim_load(s: *Store, path: &string, frames: int, fps: f32, loop: bool = true) -> Anim or string {
    picture := load(*s, path)?
    return ok animation(picture, frames, fps, loop)
}

pub struct SheetRow {
    pub frames: int
    pub fps: f32
    pub loop: bool
}

pub fun sheet_load(s: *Store, path: &string, frame_w, frame_h: f32, rows: &list[SheetRow]) -> list[Anim] or string {
    picture := load(*s, path)?
    animations: list[Anim]
    animations.reserve(rows.len)
    for i, row in &rows {
        animations.push(sheet_row(picture, frame_w, frame_h, i, row.frames, row.fps, row.loop))
    }
    return ok animations
}
