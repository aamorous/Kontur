## Player controls

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#player) · [All chapters](../../doc.md)

The player moves five units per second. The time step `dt` is measured in seconds. Change the direction from `{1, 0}` to `{1, 1}`. Normalizing the direction keeps the speed constant on diagonals. A zero direction keeps the player still.

```k run id=player-motion
import "std:fmt"
import "std:math"

fun main() {
    pos := vec2{0, 0}
    dir := vec2{1, 0}
    dt: f32 = 0.5
    pos += math.normalize(dir) * 5 * dt
    fmt.println("Position {pos}")
}
```

### WASD and cube color

Save the complete example as `main.k` and run `kontur run main.k` on your computer. A and D move the cube along X. S and W move it along Y. The cube turns orange while moving and light blue at rest.

Here `update` takes two arguments. The engine supplies the time step and keyboard state through `system.Script`. In the [shorter example](https://aamorous.github.io/Kontur/en.html#mobile-scene), it passes only the time step. The GPU runs `paint`, which reads the color from `uniform Paint`.

**Requires a native build**
The full compiler with the engine, a graphics device and a keyboard.

```k native id=player-wasd requires=The full compiler with the engine, a graphics device and a keyboard.
import "engine:system"
import "engine:app3d"
import "engine:shape"
import "engine:internal/gfx"
import "backends:stream"
import "std:math"
import "engine:input"
import "engine:model"
import "engine:shader"

player: model.Mesh
pos: vec2

struct Paint {
    color: vec4
}

@fragment
fun paint(p: shader.Pixel, tint: uniform Paint) -> vec4 {
    return p.color * tint.color
}

fun update(dt: f32, keys: &input.State) -> void or string {
    x := input.axis(keys, input.Key.A, input.Key.D)
    y := input.axis(keys, input.Key.S, input.Key.W)
    dir := math.normalize(vec2{x, y})
    pos += dir * 5 * dt

    moving := x != 0 || y != 0
    color := moving ? vec4{1, 0.5, 0, 1} : vec4{0, 0.8, 1, 1}
    return shader.update(player, Paint{color: color})
}

fun open_scene(gpu: &gfx.Device) -> void or string {
    model.open_scene(gpu, 16)?
    model.look_at({0, 0, 6}, {})
    cube := model.cube()?
    player = shader.attach(cube, fragment: paint, params: Paint{color: {0, 0.8, 1, 1}})?
    return model.free(cube)
}

fun close_scene(gpu: &gfx.Device) {
    model.close_scene()
}

fun draw(canvas: *shape.Canvas) -> void or string {
    view := system.screen()
    model.begin_scene(view.width, view.height, f32(view.pixels_h))
    return model.draw(player, position: {pos.x, pos.y, 0})
}

fun main() -> void or string {
    cfg := system.Config{
        title: "Player", window_w: 960, window_h: 540,
        screen_w: 960, screen_h: 540, max_fps: 60
    }
    scene := app3d.extension(open_scene, close_scene, 2048)
    return system.run(&cfg, {{update: update, draw: draw}}, stream.driver(extension: scene))
}
```

The scene creates geometry and a material once on startup. `shader.update` changes the material parameters. `draw` renders the model at the calculated position. Each frame starts with the current window size. The scene releases its resources when it closes.
