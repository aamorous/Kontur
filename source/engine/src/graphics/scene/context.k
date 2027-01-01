package scene

import "system"
import "input"
import "shape"

// Callback dispatch holds a stable state allocation. close() may request a
// deferred shutdown without moving the public owner or invalidating that state.
pub struct Context {
    memory: list[SceneState]
}

file fun state(context: &Context) -> ptr[SceneState] {
    if context.memory.len == 0 {
        return {}
    }
    unsafe {
        return addr(context.memory[0])
    }
}

pub fun open(definitions: list[Definition], scripts: list[system.Script], globals: list[string] = {}, before_enter: &(fun(&string) -> void or string)? = none) -> Context or string {
    value := state_open(definitions, scripts, globals, before_enter)?
    context: Context
    context.memory.push(value)
    return ok context
}

pub fun start(context: *Context, name: &string, arguments: list[Arg] = {}) -> void or string {
    p := state(context)
    if p == {} {
        return fail "scene.start: контекст закрыт"
    }
    unsafe {
        return state_start(*p[0], name, arguments)
    }

    return ok
}

pub fun go(context: *Context, name: &string, arguments: list[Arg] = {}) -> void or string {
    p := state(context)
    if p == {} {
        return fail "scene.go: контекст закрыт"
    }
    unsafe {
        return state_go(*p[0], name, arguments)
    }

    return ok
}

pub fun set_fade(context: *Context, seconds: f32) -> void or string {
    p := state(context)
    if p == {} {
        return fail "scene.set_fade: контекст закрыт"
    }
    unsafe {
        return state_set_fade(*p[0], seconds)
    }

    return ok
}

pub fun current(context: &Context) -> string {
    p := state(context)
    if p == {} {
        return ""
    }
    unsafe {
        return state_current(p[0])
    }
}

pub fun is(context: &Context, name: &string) -> bool {
    return current(context) == name
}

pub fun fading(context: &Context) -> bool {
    p := state(context)
    if p == {} {
        return false
    }
    unsafe {
        return state_fading(p[0])
    }
}

pub fun fade_alpha(context: &Context) -> f32 {
    p := state(context)
    if p == {} {
        return 0
    }
    unsafe {
        return state_fade_alpha(p[0])
    }
}

pub fun arg_int(context: &Context, key: &string, fallback: int = 0) -> int {
    p := state(context)
    if p == {} {
        return fallback
    }
    unsafe {
        return state_arg_int(p[0], key, fallback)
    }
}

pub fun arg_float(context: &Context, key: &string, fallback: f64 = 0) -> f64 {
    p := state(context)
    if p == {} {
        return fallback
    }
    unsafe {
        return state_arg_float(p[0], key, fallback)
    }
}

pub fun arg_bool(context: &Context, key: &string, fallback: bool = false) -> bool {
    p := state(context)
    if p == {} {
        return fallback
    }
    unsafe {
        return state_arg_bool(p[0], key, fallback)
    }
}

pub fun arg_string(context: &Context, key: &string, fallback: &string = "") -> string {
    p := state(context)
    if p == {} {
        return fallback.clone()
    }
    unsafe {
        return state_arg_string(p[0], key, fallback)
    }
}

pub fun update(context: *Context, dt: f32, controls: &input.State, real_dt: f32 = -1) -> void or string {
    p := state(context)
    if p == {} {
        return fail "scene.update: контекст закрыт"
    }
    unsafe {
        return state_update(*p[0], dt, controls, real_dt)
    }

    return ok
}

pub fun draw(context: *Context, canvas: *shape.Canvas) -> void or string {
    p := state(context)
    if p == {} {
        return fail "scene.draw: контекст закрыт"
    }
    unsafe {
        return state_draw(*p[0], *canvas)
    }

    return ok
}

pub fun gui(context: *Context, canvas: *shape.Canvas, width, height: f32) -> void or string {
    p := state(context)
    if p == {} {
        return fail "scene.gui: контекст закрыт"
    }
    unsafe {
        return state_gui(*p[0], *canvas, width, height)
    }

    return ok
}

pub fun lifecycle(context: *Context, background: bool) {
    p := state(context)
    if p == {} {
        return
    }
    unsafe {
        state_lifecycle(*p[0], background)
    }
}

pub fun close(context: *Context) {
    p := state(context)
    if p == {} {
        return
    }
    unsafe {
        state_close(*p[0])
    }
}
