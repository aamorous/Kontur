package sprite

import "std:math"
import "camera"
import "shape"
import "viewport"

// A view's area is in the current target's logical pixels. Reuse the same
// camera in split-screen panels without changing its own screen size or state.
pub fun draw_view(s: *Store, c: *shape.Canvas, cam: &camera.Camera, area: &viewport.Rect) -> void or string {
    if !(math.abs(area.x) < 1e20 && math.abs(area.y) < 1e20 && area.w >= 0 && area.h >= 0 && area.w < 1e9 && area.h < 1e9) {
        return fail "sprite.draw_view: нужны конечные координаты и неотрицательный размер области"
    }
    if area.w == 0 || area.h == 0 {
        return ok
    }
    angle := camera.rotation(cam)
    if !(cam.zoom > 0 && cam.zoom < 1e10 && math.abs(angle) < 1e20 && math.abs(cam.position.x) < 1e20 && math.abs(cam.position.y) < 1e20 && math.abs(cam.screen.x) < 1e20 && math.abs(cam.screen.y) < 1e20) {
        return fail "sprite.draw_view: нужны конечные параметры камеры и положительный zoom"
    }
    angle *= -0.017453292519943295
    co, si := math.cos(angle) * cam.zoom, math.sin(angle) * cam.zoom
    x, y := vec2{co, si}, vec2{-si, co}
    // Projecting the camera centre obtains its current shake without exposing
    // private camera state. The viewport replaces only the screen centre.
    shake := camera.to_screen(cam, cam.position) - cam.screen / 2
    offset := vec2{area.x + area.w / 2, area.y + area.h / 2} + shake - x * cam.position.x - y * cam.position.y
    shape.save(*c)
    defer _ = shape.restore(*c)
    shape.clip(*c, area)
    shape.set_transform(*c, {x: x, y: y, offset: offset})
    draw(*s, *c)
    return ok
}
