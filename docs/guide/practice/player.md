## Игрок и управление

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#player)

За секунду игрок проходит пять единиц. Время одного шага `dt` измеряется в секундах. Поменяйте направление с `{1, 0}` на `{1, 1}`. Нормализация сохраняет скорость на диагонали. Нулевое направление оставляет игрока на месте.

```k run id=player-motion
import "std:fmt"
import "std:math"

fun main() {
    pos := vec2{0, 0}
    dir := vec2{1, 0}
    dt: f32 = 0.5
    pos += math.normalize(dir) * 5 * dt
    fmt.println("Позиция {pos}")
}
```

### WASD и цвет куба

Сохраните весь пример в `main.k` и запустите `kontur run main.k` на компьютере. Клавиши A и D меняют координату X, S и W — Y. Во время движения куб оранжевый, в покое голубой.

Здесь у `update` два аргумента. Движок передаёт ей время шага и состояние клавиатуры через `system.Script`. В [коротком варианте запуска](https://aamorous.github.io/Kontur/ru.html#mobile-scene) функция получает только время. Функция `paint` выполняется на GPU и читает цвет из `uniform Paint`.

**Нужна нативная сборка**
Нужны полный компилятор с движком, графическое устройство и клавиатура.

```k native id=player-wasd requires=Нужны полный компилятор с движком, графическое устройство и клавиатура.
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

Геометрия и материал создаются при открытии сцены. `shader.update` передаёт материалу новые параметры. `draw` рисует модель в рассчитанной позиции. В начале кадра сцена получает текущие размеры окна, а при закрытии освобождает ресурсы.
