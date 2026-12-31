## A cube with a material

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#mobile-scene) · [All chapters](../../doc.md)

Run `kontur setup shaders` once to build the [shader tools](https://aamorous.github.io/Kontur/en/graphics/SHADERS.html#tools) for this project. On Linux, also install the system development headers for X11, OpenGL and ALSA.

Run `kontur init --engine cube` followed by `kontur run cube` to start with a rotating cube. Open `cube/main.k`, change `window.max_fps` from 60 to 30 and enable `window.fps_counter`. You can inspect the complete template with `kontur init --engine --print`.

This standalone example uses a custom shader.

Save the code as `main.k` and use `kontur run main.k` with the full compiler. To check types without opening a window, run `kontur check main.k`.

**Requires a native build**
A graphics device and the full compiler with the engine.

```k native id=mobile-cube requires=A graphics device and the full compiler with the engine.
import "engine:system"
import "engine:model"
import "engine:shader"

struct Paint {
    color: vec4
}

@shader
struct Pixel {
    position: vec4
    color: vec4
}

@vertex
fun project(v: shader.Vertex, camera: uniform shader.Camera) -> Pixel {
    return Pixel{position: camera.mvp * vec4{v.pos, 1}, color: v.color}
}

@fragment
fun paint(p: Pixel, settings: uniform Paint) -> vec4 {
    return p.color * settings.color
}

cube: model.Mesh

fun init() -> void or string {
    model.look_at({2, 2, 4}, {}, 50)
    base := model.cube()?
    tint := Paint{color: {0.3, 0.85, 0.8, 1}}
    cube = shader.attach(base, vertex: project, fragment: paint, params: tint)?
    return model.free(base)
}

fun draw() -> void or string {
    return model.draw(cube)
}

fun main() -> void or string {
    return system.run(title: "Cube", init: init, draw: draw, event_driven: true)
}
```

`init` creates the mesh and binds a material once. `draw` queues the cube for rendering. The engine begins and ends the frame. The `project` stage transforms positions to clip space. The `paint` stage multiplies the vertex color by the material tint. Change the first component of `tint.color` to add red.

The `@shader` annotation marks `Pixel` as the interface between stages. `Paint` is an ordinary structure. A `uniform Paint` parameter reads the drawing settings. For textures, buffers and compute stages, see the [shader reference](https://aamorous.github.io/Kontur/en/graphics/SHADERS.html).

### Saving battery power

The static example uses `event_driven: true`. Call `system.request_frame()` to redraw after data changes. Use `system.request_frame_after(0.5)` to schedule a redraw, for example when a tooltip disappears.

### Game settings in main.k

A rotating cube needs a continuous loop. Put settings in `config.game` after the imports. The compiler generates `game_window()` to pass them to `system.run`. One source file is enough.

**Requires a native build**
The full compiler and a graphics device.

```k native id=mobile-settings requires=The full compiler and a graphics device.
import "engine:config"
import "engine:system"
import "engine:model"

config.game({
    title: "Mobile scene",
    window: {
        width: 960, height: 540, clear: {0.035, 0.045, 0.06, 1},
        max_fps: 60, fps_counter: false, profiler: false
    },
    performance: {
        min_render_scale: 0.75,
        texture_budget_mib: 96,
        thermal_fps: 30,
        prewarm_shaders: true
    },
    resources: {upload_bytes: 4194304, uploads: 1, upload_ms: 2},
    renderers: {android: {"native"}, linux: {"gl"}},
    android: {application_id: "org.example.kontur.mobile", min_sdk: 26}
})

cube: model.Mesh
angle: f32

fun setup_scene() -> void or string {
    cube = model.cube()?
    model.look_at({2, 1.5, 3}, {})
    return ok
}

fun rotate_cube(dt: f32) {
    angle += 40 * dt
    if angle >= 360 {
        angle -= 360
    }
}

fun paint_scene() -> void or string {
    return model.draw(cube, rotation: vec3{0, angle, 0}, color: {0.12, 0.72, 0.62, 1})
}

fun main() -> void or string {
    return system.run(init: setup_scene, update: rotate_cube, draw: paint_scene, settings: game_window())
}
```

- `max_fps` caps the frame rate. At 60 FPS the budget is about 16.7 ms per frame. For reading or static UI, use `event_driven: true` and request a redraw only when data changes.
- `min_render_scale` lets the engine reduce 3D resolution when the GPU falls behind. The default scale is fixed at `1`. On Android 11 and newer, `thermal_fps` caps the frame rate under severe thermal stress. The default of `0` disables that response.
- `texture_budget_mib` sets the budget for one texture streaming service. It defaults to 128 MiB. The cube itself starts no service. Use `resources` to limit loading per frame in bytes, operations and milliseconds.
- `prewarm_shaders` prepares selected material and shadow variants when the 3D scene opens. By default the engine creates them on demand. Simple scenes can leave prewarming off.
- Enable `fps_counter` and `profiler` while measuring. With a keyboard, press F3 to toggle the panel and F4 to pause measurements.

Check the values with `kontur project-tool main.k config`. The [settings table](https://aamorous.github.io/Kontur/en/graphics/tools/builder/MANIFEST.html#performance) lists the ranges and costs of each option.

### Frame pacing during motion

At 120 Hz you have 8.33 ms per frame. Measure GPU time and the 95th percentile of frame time (P95) along the same route. With a P95 of 10 ms, about one frame in twenty takes longer than 10 ms. An average can hide hitches during camera turns.

Prepare frequently used material variants with [`model.prewarm_step`](https://aamorous.github.io/Kontur/en/graphics/api/graphics/model/README.html). When GPU time is high, check the range of terrain maps and the sample count for light scattering first. Wait for several stable measurements before re-enabling effects. On Android, you can also monitor [thermal status](https://aamorous.github.io/Kontur/en/graphics/api/core/system/README.html).

### Changing the scale in code

For continuous animation, remove `event_driven: true` from the first example. Set `max_fps: 60` in `system.run` for a frame cap. To enable adaptive resolution, add the following code to `init` after setting up the camera.

```k
if !model.set_dynamic_resolution(60, minimum: 0.75) {
    model.set_scale(1)
}
```

The target of 60 FPS sets the GPU time budget. If the device lacks asynchronous timestamps, the call returns `false`. Under sustained load the 3D scale gradually drops to 75% on each axis, about 56% of the original pixel count. The engine raises it again after a sustained period under budget. A separate UI layer stays sharp.

Read the current scale with `model.scene_scale()`. Call `model.set_scale(1)` to return to manual mode. See [profiling on a device](https://aamorous.github.io/Kontur/en/graphics/MOBILE_PERF.html). Reducing pixel count may have little effect when the CPU limits the frame rate.
