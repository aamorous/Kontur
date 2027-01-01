// A camera is an owned value, so separate views and render targets do not share state.
package camera

import "std:math"
import "std:rand"
import "input"
import "shape"

pub struct Camera {
    pub post: Postprocess
    pub position, target, screen: vec2
    pub zoom: f32
    rotation, lag: f32
    limited: bool
    bounds: vec4
    drag_from, drag_camera: vec2
    zoom_goal: f32
    shake_time, shake_length, shake_strength: f32
    shake_offset: vec2
    rng: rand.Rand?
}

pub fun make(width, height: f32) -> Camera {
    return {
        position: {width / 2, height / 2}, target: {width / 2, height / 2}, screen: {width, height}, zoom: 1, zoom_goal: 1, post: postprocess()
    }
}

fun clamp_value(value, lo, hi: f32) -> f32 {
    return lo > hi ? (lo + hi) / 2 : math.clamp(value, lo, hi)
}

fun clamp_camera(c: *Camera) {
    if !c.limited {
        return
    }
    half := c.screen / (2 * c.zoom)
    c.position.x = clamp_value(c.position.x, c.bounds.x + half.x, c.bounds.z - half.x)
    c.position.y = clamp_value(c.position.y, c.bounds.y + half.y, c.bounds.w - half.y)
}

pub fun set(c: *Camera, x, y: f32) {
    c.position = {x, y}
    c.target = c.position
    clamp_camera(*c)
}

pub fun follow(c: *Camera, x, y: f32, lag: f32 = 0) {
    c.target = {x, y}
    c.lag = lag
}

pub fun update(c: *Camera, dt: f32) {
    if c.lag > 0 {
        c.position += (c.target - c.position) * (1 - math.exp(-math.max(dt, f32(0)) / c.lag))
    }
    else {
        c.position = c.target
    }
    clamp_camera(*c)
    c.shake_offset = {}
    if c.shake_time > 0 {
        c.shake_time = math.max(c.shake_time - math.max(dt, f32(0)), f32(0))
        if c.shake_time > 0 {
            strength := c.shake_strength * c.shake_time / c.shake_length
            rng := c.rng.take()?
            c.shake_offset = {f32(rand.float_range(*rng, -f64(strength), f64(strength))), f32(rand.float_range(*rng, -f64(strength), f64(strength)))}
            c.rng = rng
        }
    }
}

pub fun shake(c: *Camera, seconds, strength: f32, seed: u64 = 1) -> void or string {
    if !(seconds >= 0 && seconds < 1e10 && strength >= 0 && strength < 1e10) {
        return fail "camera.shake: конечные неотрицательные время и сила"
    }
    c.shake_time = seconds
    c.shake_length = seconds
    c.shake_strength = strength
    c.shake_offset = {}
    c.rng = rand.make(seed)
    return ok
}

pub fun set_zoom(c: *Camera, zoom: f32) {
    if zoom > 0.01 {
        c.zoom = zoom
        c.zoom_goal = zoom
    }
    clamp_camera(*c)
}

pub fun set_rotation(c: *Camera, degrees: f32) {
    c.rotation = degrees
}

pub fun rotation(c: &Camera) -> f32 {
    return c.rotation
}

pub fun limit(c: *Camera, min_x, min_y, max_x, max_y: f32) {
    c.limited = true
    c.bounds = {min_x, min_y, max_x, max_y}
    clamp_camera(*c)
}

pub fun no_limit(c: *Camera) {
    c.limited = false
}

pub fun reset(c: *Camera) {
    c = make(c.screen.x, c.screen.y)
}

file fun rotate_point(point: &vec2, degrees: f32) -> vec2 {
    angle := degrees * f32(math.PI / 180)
    co, si := math.cos(angle), math.sin(angle)
    return {
        point.x * co - point.y * si, point.x * si + point.y * co
    }
}

pub fun to_world(c: &Camera, point: &vec2) -> vec2 {
    return rotate_point(point - c.screen / 2 - c.shake_offset, c.rotation) / c.zoom + c.position
}

pub fun to_screen(c: &Camera, point: &vec2) -> vec2 {
    return rotate_point((point - c.position) * c.zoom, -c.rotation) + c.screen / 2 + c.shake_offset
}

pub fun apply(c: &Camera, canvas: *shape.Canvas) {
    angle := -c.rotation * 0.017453292519943295
    co, si := math.cos(angle) * c.zoom, math.sin(angle) * c.zoom
    x, y := vec2{co, si}, vec2{-si, co}
    shape.set_transform(*canvas, {x: x, y: y, offset: c.screen / 2 + c.shake_offset - x * c.position.x - y * c.position.y})
}

pub fun controls(c: *Camera, state: &input.State, dt, min_zoom, max_zoom: f32, drag: bool = true, zoom: bool = true) {
    if !state.focused || state.suspended {
        return
    }
    if state.pointer.pressed || state.touches.len >= 2 {
        c.drag_from = state.pointer.pressed ? state.press_pos : state.pos
        c.drag_camera = c.position
    }
    if drag && (state.pointer.down || state.pointer.released) && state.touches.len < 2 {
        d := rotate_point(state.pos - c.drag_from, c.rotation)
        set(*c, c.drag_camera.x - d.x / c.zoom, c.drag_camera.y - d.y / c.zoom)
    }
    if zoom {
        c.zoom_goal *= input.pinch(state)
        if state.wheel.y != 0 {
            c.zoom_goal *= state.wheel.y > 0 ? f32(1.12) : f32(1 / 1.12)
        }
    }
    c.zoom_goal = math.clamp(c.zoom_goal, math.max(min_zoom, f32(0.011)), math.max(max_zoom, math.max(min_zoom, f32(0.011))))
    c.zoom += (c.zoom_goal - c.zoom) * math.clamp(dt * 10, f32(0), f32(1))
    clamp_camera(*c)
}
