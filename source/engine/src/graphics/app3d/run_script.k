// The ordinary window loop supplies the device, the current camera view,
// recovery and asynchronous teardown. Only callbacks are retained here.
package app3d

import "engine:system"
import "engine:input"
import "engine:shape"
import "engine:model"
import "engine:internal/gfx"
import "backends:stream"

scene_capacity: int
scene_open: bool
scene_update: fun(f32)?
scene_draw: (fun() -> void or string)?

file fun open_scene(gpu: &gfx.Device) -> void or string {
    model.open_scene(gpu, scene_capacity)?
    scene_open = true
    return ok
}

file fun close_scene(gpu: &gfx.Device) {
    if scene_open {
        model.close_scene()
        scene_open = false
    }
}

file fun step(dt: f32, state: &input.State) -> void or string {
    if update := scene_update {
        update(dt)
    }
    return ok
}

file fun frame(canvas: *shape.Canvas) -> void or string {
    v := system.screen()
    model.begin_scene(v.width, v.height, f32(v.pixels_h))
    if draw := scene_draw {
        return draw()
    }
    return ok
}

pub fun run(title: &string = "Kontur", width: int = 1280, height: int = 720,
    init: (fun() -> void or string)? = none, update: fun(f32)? = none, draw: (fun() -> void or string)? = none,
    final: fun()? = none, capacity: int = 1024, uniform_bytes: u32 = 262144, resources: u32 = 512, after_reload: fun(u64)? = none,
    before_reload, before_graphics_restart: (fun() -> void or string)? = none,
    event_driven: bool = false, max_fps: int = 0, settings: system.Config? = none) -> void or string {
    if system.running() {
        return fail "system.run: движок уже запущен"
    }
    if capacity < 1 || capacity > 1048576 || uniform_bytes < 4096 || resources < 32 {
        return fail "system.run: проверьте ёмкость сцены и буферов"
    }
    scene_capacity = capacity
    scene_draw = draw
    scene_update = update
    hooks := extension(open_scene, close_scene, u32(capacity * 128), uniform_bytes, resources)
    cfg := settings or system.Config{
        title: title.clone(), window_w: width, window_h: height, screen_w: f32(width), screen_h: f32(height),
        event_driven: event_driven, max_fps: max_fps
    }
    if after_reload != none {
        cfg.after_reload = after_reload
    }
    if before_reload != none {
        cfg.before_reload = before_reload
    }
    if before_graphics_restart != none {
        cfg.before_graphics_restart = before_graphics_restart
    }
    return system.run(&cfg,
        {
            {
                init: init, update: step, draw: frame, final: final
            }
        }, stream.driver(extension: hooks))
}
