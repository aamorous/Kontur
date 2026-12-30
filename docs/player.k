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
