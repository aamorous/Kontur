package shape

import "engine:internal/render"
import "viewport"

struct TargetState {
    state: State
    bounds: viewport.Rect
    bounded: bool
    pass: render.Pass
}

// Completed offscreen passes may supply textures to a world capture.
// Only a top-level capture before the first screen draw is supported.
fun can_capture(c: &Canvas) -> bool {
    if c.targets.len != 0 {
        return false
    }
    offscreen := false
    for batch in &c.batches {
        if pass := batch.pass {
            if pass.world || pass.skip_world {
                return false
            }
            offscreen = pass.target != (render.Texture{})
            if !offscreen && pass.load != render.Load.Load {
                return false
            }
        } else if !offscreen {
            return false
        }
    }
    return true
}

// Explicit nested passes restore transforms/clip/effects and resume the parent
// with LOAD. No pointer to renderer-owned data is retained by the command queue.
pub fun begin_target(c: *Canvas, target: &render.Target, load: &render.Load = render.Load.Clear, color: &vec4 = {}, store: &render.Store = render.Store.Store, world: bool = false, view: &vec2 = {}) -> void or string {
    if target.width < 1 || target.height < 1 || target.texture == (render.Texture{}) {
        return fail "shape.begin_target: нужна ручка canvas"
    }
    if world && !can_capture(c) {
        return fail "shape.begin_target: захват мира нужен один раз до рисования на экран"
    }
    if c.targets.len >= 32 {
        return fail "shape.begin_target: не больше 32 вложенных canvas"
    }
    if c.targets.len > 0 && c.pass.store == render.Store.Discard {
        return fail "shape.begin_target: вложенный canvas требует Store родителя"
    }
    logical := view == vec2{} ? vec2{f32(target.width), f32(target.height)} : view
    if !(logical.x > 0 && logical.y > 0 && logical.x < 1e9 && logical.y < 1e9) {
        return fail "shape.begin_target: неверный logical размер"
    }
    c.targets.push({state: c.state, bounds: c.bounds, bounded: c.bounded, pass: c.pass})
    c.pass = {target: target.texture, width: target.width, height: target.height, depth: target.depth, view: logical, color: color, load: load, store: store, world: world}
    c.batches.push({pass: c.pass})
    c.state = {transform: {x: {1, 0}, y: {0, 1}}}
    c.bounds = {0, 0, logical.x, logical.y}
    c.bounded = true
    return ok
}

pub fun end_target(c: *Canvas) -> void or string {
    previous := c.targets.pop() or return fail "shape.end_target без begin_target"
    c.state = previous.state
    c.bounds = previous.bounds
    c.bounded = previous.bounded
    c.pass = previous.pass
    resume := c.pass
    resume.load = render.Load.Load
    resume.world = false
    c.batches.push({pass: resume})
    return ok
}

pub fun target_depth(c: &Canvas) -> int {
    return c.targets.len
}

pub fun skip_world(c: *Canvas) -> void or string {
    if c.batches.len != 0 || c.targets.len != 0 {
        return fail "shape.skip_world: должен быть первым pass кадра"
    }
    c.batches.push({pass: render.Pass{load: render.Load.Load, skip_world: true}})
    return ok
}
