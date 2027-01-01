// Compiled scene scripts. Registration and requests may allocate; dispatch does
// not. SceneState owns descriptors, never raw pointers to user script state.
package scene

import "std:math"
import "system"
import "input"
import "shape"
import "profile"
import "engine:internal/render"

pub union Value {
    int
    f64
    bool
    string
}

pub struct Arg {
    pub key: string
    pub value: Value
}

pub struct Definition {
    pub name: string
    pub scripts: list[string]
}

struct Entry {
    script: system.Script
    global, running: bool
    profiles: int[3]
}

struct Level {
    name: string
    scripts: list[int]
}

struct SceneState {
    entries: list[Entry]
    levels: list[Level]
    globals, order, desired: list[int]
    arguments, pending_arguments: list[Arg]
    before_enter: (fun(&string) -> void or string)?
    current, pending: int
    seconds, alpha: f32
    direction: int
    live, busy, stopping: bool
}

@drop
file fun release(context: *SceneState) {
    if context.busy {
        panic("scene.Context нельзя заменить внутри callback; вызовите scene.close")
    }
    state_close(*context)
}

file fun register(context: *SceneState, script: system.Script) -> void or string {
    if script.name == "" || script.name.len > 256 {
        return fail "scene: скрипту нужно имя до 256 байт"
    }
    for entry in &context.entries {
        if entry.script.name == script.name {
            return fail "scene: повтор имени скрипта: {script.name}"
        }
    }
    if context.entries.len >= 1024 {
        return fail "scene: больше 1024 скриптов"
    }
    context.entries.push({script: script, profiles: {-1, -1, -1}})
    return ok
}

file fun script_id(context: &SceneState, name: &string) -> int or string {
    for i, entry in &context.entries {
        if entry.script.name == name {
            return ok i
        }
    }
    return fail "scene: не зарегистрирован скрипт {name}"
}

file fun includes(ids: &list[int], id: int) -> bool {
    for value in &ids {
        if value == id {
            return true
        }
    }
    return false
}

// All names are resolved here. Dispatch uses prepared integer indices.
fun state_open(definitions: list[Definition], scripts: list[system.Script], globals: list[string] = {}, before_enter: &(fun(&string) -> void or string)? = none) -> SceneState or string {
    context: SceneState = {current: -1, pending: -1, seconds: 0.25, before_enter: before_enter}
    if definitions.len < 1 || definitions.len > 256 {
        return fail "scene.open: нужно от 1 до 256 сцен"
    }
    for script in &scripts {
        register(*context, script.clone())?
    }
    for name in &globals {
        id := script_id(&context, name)?
        context.entries[id].global = true
        if !includes(context.globals, id) {
            context.globals.push(id)
        }
    }
    for definition in &definitions {
        if definition.name == "" || definition.name.len > 256 {
            return fail "scene: сцене нужно имя до 256 байт"
        }
        for level in &context.levels {
            if level.name == definition.name {
                return fail "scene: повтор имени сцены: {definition.name}"
            }
        }
        level: Level = {name: definition.name.clone()}
        for name in &definition.scripts {
            id := script_id(&context, name)?
            if !includes(level.scripts, id) && !includes(context.globals, id) {
                level.scripts.push(id)
            }
        }
        context.levels.push(level)
    }
    context.order.reserve(context.entries.len)
    context.desired.reserve(context.entries.len)
    return ok context
}

file fun find(context: &SceneState, name: &string) -> int {
    for i, level in &context.levels {
        if level.name == name {
            return i
        }
    }
    return -1
}

file fun check_args(arguments: &list[Arg]) -> void or string {
    if arguments.len > 256 {
        return fail "scene: больше 256 аргументов"
    }
    for i, arg in &arguments {
        if arg.key == "" || arg.key.len > 256 {
            return fail "scene: пустое или слишком длинное имя аргумента"
        }
        for j in 0..i {
            if arguments[j].key == arg.key {
                return fail "scene: повтор аргумента: {arg.key}"
            }
        }
        if n := arg.value.get(f64) {
            if !(n >= -1.7976931348623157e308 && n <= 1.7976931348623157e308) {
                return fail "scene: аргумент не конечное число"
            }
        }
    }
    return ok
}

file fun finish(context: *SceneState) {
    context.busy = false
    if context.stopping {
        state_close(*context)
    }
}

file fun end_script(context: *SceneState, id: int) {
    // Clear before calling user code: even a reentrant close cannot finalize twice.
    context.entries[id].running = false
    if hook := context.entries[id].script.final {
        hook()
    }
}

file fun enter(context: *SceneState, next: int) -> void or string {
    restart := context.current == next
    context.desired.clear()
    for id in &context.globals {
        context.desired.push(id)
    }
    for id in &context.levels[next].scripts {
        context.desired.push(id)
    }
    i := context.order.len
    for i > 0 {
        i -= 1
        id := context.order[i]
        if context.entries[id].running && !context.entries[id].global && (restart || !includes(context.desired, id)) {
            end_script(*context, id)
        }
    }
    if context.stopping {
        return ok
    }
    context.order.clear()
    for id in &context.desired {
        context.order.push(id)
    }
    context.current = next
    if hook := context.before_enter {
        switch failure in hook(context.levels[next].name) {
        case fail:

            context.stopping = true
            return fail failure

        case ok:
        }

        if context.stopping {
            return ok
        }
    }
    for id in &context.order {
        if context.entries[id].running {
            continue
        }
        context.entries[id].running = true
        if hook := context.entries[id].script.init {
            switch failure in hook() {
            case fail:

                context.stopping = true
                return fail failure

            case ok:
            }
        }
        if context.stopping {
            break
        }
    }
    return ok
}

fun state_start(context: *SceneState, name: &string, arguments: list[Arg] = {}) -> void or string {
    if context.busy || context.live || context.levels.len == 0 {
        return fail "scene.start: контекст уже запущен, занят или закрыт"
    }
    next := find(context, name)
    if next < 0 {
        return fail "scene.start: нет сцены {name}"
    }
    check_args(&arguments)?
    context.busy = true
    context.live = true
    context.stopping = false
    defer finish(*context)
    context.arguments = arguments
    for entry in *context.entries {
        if entry.script.update != none {
            entry.profiles[0] = profile.register("{entry.script.name}: update")
        }
        if entry.script.draw != none {
            entry.profiles[1] = profile.register("{entry.script.name}: draw")
        }
        if entry.script.gui != none {
            entry.profiles[2] = profile.register("{entry.script.name}: gui")
        }
    }
    return enter(*context, next)
}

// Requests are deferred until the following state_update (or the fade-out midpoint).
// A later request replaces target and args together. init may request another scene.
fun state_go(context: *SceneState, name: &string, arguments: list[Arg] = {}) -> void or string {
    if !context.live || context.stopping {
        return fail "scene.go: сцены не запущены"
    }
    next := find(context, name)
    if next < 0 {
        return fail "scene.go: нет сцены {name}"
    }
    check_args(&arguments)?
    context.pending_arguments = arguments
    context.pending = next
    if context.seconds > 0 {
        context.direction = 1
    } else {
        context.direction = 0
        context.alpha = 0
    }
    return ok
}

fun state_set_fade(context: *SceneState, seconds: f32) -> void or string {
    if !(seconds >= 0 && seconds <= 3600) {
        return fail "scene.set_fade: время от 0 до 3600 секунд"
    }
    context.seconds = seconds
    if seconds == 0 {
        context.alpha = 0
        context.direction = 0
    }
    return ok
}

fun state_current(context: &SceneState) -> string {
    return context.live && context.current >= 0 ? (context.levels[context.current].name).clone() : ""
}

fun state_is(context: &SceneState, name: &string) -> bool {
    return state_current(context) == name
}

fun state_fading(context: &SceneState) -> bool {
    return context.direction != 0
}

fun state_fade_alpha(context: &SceneState) -> f32 {
    return context.alpha
}

fun state_arg_int(context: &SceneState, key: &string, fallback: int = 0) -> int {
    for arg in &context.arguments {
        if arg.key == key {
            return arg.value.get(int) or fallback
        }
    }
    return fallback
}

fun state_arg_float(context: &SceneState, key: &string, fallback: f64 = 0) -> f64 {
    for arg in &context.arguments {
        if arg.key == key {
            if value := arg.value.get(f64) {
                return value
            }
            if value := arg.value.get(int) {
                return f64(value)
            }
        }
    }
    return fallback
}

fun state_arg_bool(context: &SceneState, key: &string, fallback: bool = false) -> bool {
    for arg in &context.arguments {
        if arg.key == key {
            return arg.value.get(bool) or fallback
        }
    }
    return fallback
}

fun state_arg_string(context: &SceneState, key: &string, fallback: &string = "") -> string {
    for arg in &context.arguments {
        if arg.key == key {
            return (arg.value.get(string) or fallback).clone()
        }
    }
    return (fallback).clone()
}

fun state_update(context: *SceneState, dt: f32, controls: &input.State, real_dt: f32 = -1) -> void or string {
    if context.busy || !context.live {
        return fail "scene.update: контекст занят или не запущен"
    }
    elapsed := real_dt == -1 ? dt : real_dt
    if !(dt >= 0 && dt <= 1e10 && elapsed >= 0 && elapsed <= 1e10) {
        return fail "scene.update: неверный шаг времени"
    }
    context.busy = true
    defer finish(*context)
    if context.direction != 0 {
        step := context.seconds > 0 ? math.min(elapsed, f32(1) / 30) / context.seconds : f32(1)
        context.alpha = math.clamp(context.alpha + step * f32(context.direction), f32(0), f32(1))
        if context.direction > 0 && context.alpha >= 1 {
            context.direction = -1
        }
        else if context.direction < 0 && context.alpha <= 0 {
            context.direction = 0
        }
    }
    if context.pending >= 0 && (context.direction == 0 || context.direction < 0) {
        next := context.pending
        context.pending = -1
        context.arguments = context.pending_arguments.take()
        enter(*context, next)?
    }
    if context.stopping {
        return ok
    }
    for id in &context.order {
        if hook := context.entries[id].script.update {
            profile.begin_id(context.entries[id].profiles[0])
            failure := hook(dt, controls)
            profile.end()
            switch reason in failure {
            case ok:
                {}
            case fail:
                context.stopping = true
                return fail reason
            }
        }
        if context.stopping {
            break
        }
    }
    return ok
}

fun state_draw(context: *SceneState, canvas: *shape.Canvas) -> void or string {
    if context.busy || !context.live {
        return fail "scene.draw: контекст занят или не запущен"
    }
    context.busy = true
    defer finish(*context)
    for id in &context.order {
        if hook := context.entries[id].script.draw {
            profile.begin_id(context.entries[id].profiles[1])
            failure := hook(*canvas)
            profile.end()
            switch reason in failure {
            case ok:
                {}
            case fail:
                context.stopping = true
                return fail reason
            }
        }
        if context.stopping {
            break
        }
    }
    return ok
}

fun state_gui(context: *SceneState, canvas: *shape.Canvas, width, height: f32) -> void or string {
    if context.busy || !context.live {
        return fail "scene.gui: контекст занят или не запущен"
    }
    if !(width > 0 && height > 0 && width < 1e10 && height < 1e10) {
        return fail "scene.gui: неверный размер экрана"
    }
    context.busy = true
    defer finish(*context)
    for id in &context.order {
        if hook := context.entries[id].script.gui {
            shape.save(*canvas)
            shape.screen_space(*canvas)
            profile.begin_id(context.entries[id].profiles[2])
            failure := hook(*canvas)
            profile.end()
            _ = shape.restore(*canvas)
            switch reason in failure {
            case ok:
                {}
            case fail:
                context.stopping = true
                return fail reason
            }
        }
        if context.stopping {
            return ok
        }
    }
    if context.alpha > 0 {
        shape.save(*canvas)
        shape.screen_space(*canvas)
        shape.blend(*canvas, render.Blend.Alpha)
        shape.rect(*canvas, {0, 0, width, height}, {0, 0, 0, context.alpha})
        _ = shape.restore(*canvas)
    }
    return ok
}

fun state_lifecycle(context: *SceneState, background: bool) {
    if context.busy || !context.live {
        return
    }
    context.busy = true
    defer finish(*context)
    for id in &context.order {
        if hook := context.entries[id].script.lifecycle {
            hook(background)
        }
        if context.stopping {
            break
        }
    }
}

fun state_close(context: *SceneState) {
    if context.busy {
        context.stopping = true
        return
    }
    context.busy = true
    i := context.order.len
    for i > 0 {
        i -= 1
        id := context.order[i]
        if context.entries[id].running {
            end_script(*context, id)
        }
    }
    context.live = false
    context.current = -1
    context.pending = -1
    context.alpha = 0
    context.direction = 0
    context.arguments = {}
    context.pending_arguments = {}
    context.order.clear()
    context.desired.clear()
    context.stopping = false
    context.busy = false
}
