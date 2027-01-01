package effects

import "camera"
import "canvas"
import "engine:internal/render"
import "shape"
import "system"
import "stream"
import "std:math"

pub struct World {
    full, small, soft, pixelated: render.Target
    width, height, pixel_step: int
    blur_buffers, depth, cached, capturing, reuse: bool
    pending: bool
    serial: u64
    cached_frames: int
    settings: camera.Postprocess
    mode: int // 0 none, 1 blur, 2 pixelation
}

@drop
file fun release_world(w: *World) {
    world_close(*w)
}

pub fun world_close(w: *World) {
    targets: render.Target[4] = {w.full, w.small, w.soft, w.pixelated}
    for target in &targets {
        if target.texture != (render.Texture{}) {
            _ = canvas.free(target)
        }
    }
    w.full = {}
    w.small = {}
    w.soft = {}
    w.pixelated = {}
    w.width = 0
    w.height = 0
    w.cached = false
    w.capturing = false
    w.reuse = false
    w.pending = false
}

// Downsample and pixelation are mutually exclusive. Only the blurred
// result (soft) may be reused by a later frame. Keep a single owner and
// select the sampler per draw, never free an aliased texture twice.
fun shares_downsample(step: int, blur: bool) -> bool = step == 4 && blur

fun pixel_target(w: &World) -> render.Target {
    return shares_downsample(w.pixel_step, w.blur_buffers) ? w.small : w.pixelated
}

// Resource creation belongs to loading/resizing/settings changes. Passing the
// same plan every update is a no-op; ordinary begin/end never allocate targets.
pub fun world_prepare(w: *World, width, height: int, settings: &camera.Postprocess, allow_blur: bool = true, depth: bool = false) -> void or string {
    if width < 1 || height < 1 || width > 16384 || height > 16384 {
        return fail "effects.world_prepare: размер 1..16384"
    }
    if settings.pixels < 0 || settings.pixels > 8 {
        return fail "effects.world_prepare: pixels 0..8"
    }
    if allow_blur && !stream.effect_ready(render.EffectKind.Blur) {
        return fail "effects.world_prepare: подготовьте Blur pipeline"
    }
    if settings.pixels >= 2 && settings.grade > 0 && !stream.effect_ready(render.EffectKind.Grade) {
        return fail "effects.world_prepare: подготовьте Grade pipeline"
    }
    if w.width == width && w.height == height && w.pixel_step == settings.pixels && w.blur_buffers == allow_blur && w.depth == depth && system.texture_alive(w.full.texture) {
        return ok
    }
    fresh: World = {width: width, height: height, pixel_step: settings.pixels, blur_buffers: allow_blur, depth: depth}
    fresh.full = canvas.create(width, height, true, depth)?
    if allow_blur {
        fresh.small = canvas.create(math.max(width / 4, 1), math.max(height / 4, 1), true)?
        fresh.soft = canvas.create(math.max(width / 4, 1), math.max(height / 4, 1), true)?
    }
    if settings.pixels >= 2 && !shares_downsample(settings.pixels, allow_blur) {
        fresh.pixelated = canvas.create(math.max(width / settings.pixels, 1), math.max(height / settings.pixels, 1), false)?
    }
    w = fresh
    return ok
}

pub fun world_invalidate(w: *World) {
    w.cached = false
    w.cached_frames = 0
    w.pending = false
}

pub fun world_cached(w: &World) -> bool {
    return w.cached && (!w.pending || stream.submissions() > w.serial)
}

// First world draw hook. False means the cached full blur replaces world draws;
// update and GUI still run. Call world_end in either case.
pub fun world_begin(w: *World, c: *shape.Canvas, settings: &camera.Postprocess, dirty: bool = false) -> bool or string {
    if w.capturing {
        return fail "effects.world_begin без world_end"
    }
    if settings.pixels < 0 || settings.pixels > 8 || !(settings.blur >= 0 && settings.blur <= 1 && settings.grade >= 0 && settings.grade <= 1) || settings.refresh < 0 || settings.refresh > 120 {
        return fail "effects: неверные параметры камеры"
    }
    color := settings.tint
    if !(color.x >= 0 && color.x <= 1 && color.y >= 0 && color.y <= 1 && color.z >= 0 && color.z <= 1 && color.w >= 0 && color.w <= 1) {
        return fail "effects: tint 0..1"
    }
    if w.pending {
        if stream.submissions() == w.serial {
            world_invalidate(*w)
        }
        w.pending = false
    }
    screen := system.screen()
    w.settings = settings
    w.reuse = false
    w.mode = settings.blur_allowed && settings.blur > 0 ? 1 : settings.pixels >= 2 ? 2 : 0
    if w.mode == 0 && w.full.texture != (render.Texture{}) && (w.width != screen.pixels_w || w.height != screen.pixels_h) {
        w.mode = 3
    }
    if dirty {
        world_invalidate(*w)
    }
    if w.mode == 0 {
        w.cached = false
        return ok true
    }
    if w.full.texture == (render.Texture{}) {
        return fail "effects: сначала world_prepare"
    }
    if w.mode == 1 && !w.blur_buffers {
        return fail "effects: подготовьте blur buffers"
    }
    if w.mode == 2 && (w.pixel_step != settings.pixels || pixel_target(w).texture == (render.Texture{})) {
        return fail "effects: после изменения pixels вызовите world_prepare"
    }
    if w.mode == 1 && settings.blur >= 1 && w.cached {
        w.cached_frames += 1
        refresh := settings.refresh == 0 ? 4 : settings.refresh
        if w.cached_frames < refresh {
            shape.skip_world(*c)?
            w.reuse = true
            return ok false
        }
    }
    w.cached = false
    shape.begin_target(*c, w.full, render.Load.Clear, {0.05, 0.05, 0.08, 1}, world: true, view: {screen.width, screen.height})?
    w.capturing = true
    return ok true
}

pub fun world_end(w: *World, c: *shape.Canvas) -> void or string {
    if w.mode == 0 {
        return ok
    }
    screen := system.screen()
    area: vec2 = {screen.width, screen.height}
    if w.reuse {
        w.reuse = false
        shape.save(*c)
        defer {
            _ = shape.restore(*c)
        }
        shape.screen_space(*c)
        canvas.draw(*c, w.soft, {0, 0, area.x, area.y}, {w.settings.tint.x, w.settings.tint.y, w.settings.tint.z, 1})
        return ok
    }
    if !w.capturing {
        return fail "effects.world_end без world_begin"
    }
    if shape.target_depth(c) != 1 {
        return fail "effects.world_end: сначала закройте вложенный canvas"
    }
    shape.end_target(*c)?
    w.capturing = false
    shape.save(*c)
    defer {
        _ = shape.restore(*c)
    }
    shape.screen_space(*c)
    if w.mode == 3 {
        canvas.draw(*c, w.full, {0, 0, area.x, area.y})
        return ok
    }
    if w.mode == 2 {
        pixels := pixel_target(w)
        canvas.begin(*c, pixels, true, {0.05, 0.05, 0.08, 1})?
        canvas.draw(*c, w.full, {0, 0, f32(pixels.width), f32(pixels.height)}, filter: render.Filter.Nearest)
        canvas.end(*c)?
        if w.settings.grade > 0 {
            shape.effect(*c, render.EffectKind.Grade, w.settings.grade)?
        }
        canvas.draw(*c, pixels, {0, 0, area.x, area.y}, filter: render.Filter.Nearest)
        return ok
    }
    canvas.begin(*c, w.small, true, {0.05, 0.05, 0.08, 1})?
    shape.effect(*c, render.EffectKind.Blur, 1)?
    canvas.draw(*c, w.full, {0, 0, f32(w.small.width), f32(w.small.height)})
    canvas.end(*c)?
    canvas.begin(*c, w.soft, true, {0.05, 0.05, 0.08, 1})?
    shape.effect(*c, render.EffectKind.Blur, 0.25)?
    canvas.draw(*c, w.small, {0, 0, f32(w.soft.width), f32(w.soft.height)})
    canvas.end(*c)?
    amount := w.settings.blur * w.settings.blur * (3 - 2 * w.settings.blur)
    tint := w.settings.tint
    if amount < 1 {
        canvas.draw(*c, w.full, {0, 0, area.x, area.y}, {tint.x, tint.y, tint.z, 1})
    }
    canvas.draw(*c, w.soft, {0, 0, area.x, area.y}, {tint.x, tint.y, tint.z, amount})
    w.cached = amount >= 1
    w.pending = w.cached
    w.serial = stream.submissions()
    w.cached_frames = 0
    return ok
}

pub fun world_prepare_screen(w: *World, settings: &camera.Postprocess, scale: f32 = 1, allow_blur: bool = true, depth: bool = false) -> void or string {
    if !(scale >= 0.1 && scale <= 1) {
        return fail "effects.world_prepare_screen: scale 0.1..1"
    }
    screen := system.screen()
    return world_prepare(*w, math.max(int(f32(screen.pixels_w) * scale), 1), math.max(int(f32(screen.pixels_h) * scale), 1), settings, allow_blur, depth)
}
