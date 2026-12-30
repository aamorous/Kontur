import "engine:system"
import "engine:model"
import "engine:shader"

block: model.Mesh

@fragment
fun medal(p: shader.Pixel) -> vec4 {
    light := 0.8 + 0.2 * p.normal.y - 0.25 * p.normal.x
    return vec4{p.color.rgb * light, 1}
}

fun init() -> void or string {
    model.look_at({2.3, 3, 6}, {0, 0.95, 0}, 36)
    cube := model.cube()?
    block = shader.attach(cube, fragment: medal)?
    return model.free(cube)
}

fun step(x, height: f32, color: vec4) -> void or string {
    return model.draw(block, position: {x, height * 0.5, 0},
        scale: {1.2, height, 1.2}, color: color)
}

fun draw() -> void or string {
    step(-1.3, 1.3, {0.70, 0.82, 0.94, 1})?
    step(0, 2, {1, 0.75, 0.18, 1})?
    return step(1.3, 0.85, {0.92, 0.45, 0.24, 1})
}

fun main() -> void or string {
    return system.run(title: "Podium", width: 800, height: 500,
        init: init, draw: draw, event_driven: true)
}
