## Куб с материалом

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#mobile-scene)

Перед первой сборкой выполните `kontur setup shaders`, чтобы установить [инструменты для шейдеров](https://aamorous.github.io/Kontur/graphics/SHADERS.html#инструменты-и-форматы). На Linux установите также заголовки X11, OpenGL и ALSA.

Для первого запуска можно выполнить `kontur init --engine cube` и затем `kontur run cube`.
В `cube/main.k` уже есть вращающийся куб. Попробуйте поменять `window.max_fps` с 60 на 30
и включить `window.fps_counter`. Полный шаблон всегда доступен по команде
`kontur init --engine --print`.

Ниже показан отдельный пример с собственным шейдером.

Этот пример рассчитан на полноценную сборку с движком. Сохраните файл как `main.k` и запустите его через `kontur run main.k`. Для проверки типов без открытия окна используйте `kontur check main.k`.

**Нужна нативная сборка**
Нужны графическое устройство и полный компилятор с движком.

```k native id=mobile-cube requires=Нужны графическое устройство и полный компилятор с движком.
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
    return system.run(title: "Куб", init: init, draw: draw, event_driven: true)
}
```

Функция `init` создаёт меш и привязывает материал один раз. `draw` ставит куб в очередь. Движок управляет началом и завершением кадра. Стадия `project` переводит позицию в координаты отсечения, а `paint` умножает цвет вершины на оттенок материала. Поменяйте первый компонент `tint.color`, чтобы добавить красный.

У `Pixel` есть отметка `@shader`, потому что это интерфейс между стадиями. `Paint` остаётся обычной структурой. Параметр `uniform Paint` читает настройки отрисовки. Подробности о текстурах, буферах и вычислениях есть в [справочнике по шейдерам](https://aamorous.github.io/Kontur/graphics/SHADERS.html).

### Как сэкономить заряд

Статичный экран в примере использует `event_driven: true`. Чтобы перерисовать его после изменения данных, вызовите `system.request_frame()`. Для отложенной перерисовки, например при исчезновении подсказки, есть `system.request_frame_after(0.5)`.

### Настройки игры в main.k

Для вращения куба нужен непрерывный цикл. Поместите настройки в `config.game` после импортов. При сборке появится функция `game_window()`. Она передаёт полученные параметры в `system.run`. Второй файл с настройками не нужен.

**Нужна нативная сборка**
Нужны полный компилятор и графическое устройство.

```k native id=mobile-settings requires=Нужны полный компилятор и графическое устройство.
import "engine:config"
import "engine:system"
import "engine:model"

config.game({
    title: "Мобильная сцена",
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

- `max_fps` ограничивает частоту. При 60 кадрах/с на один кадр есть около 16,7 мс. Для чтения или статичного интерфейса используйте `event_driven: true` и запрашивайте перерисовку по мере изменения данных.
- `min_render_scale` позволяет снижать разрешение 3D, когда GPU не успевает. По умолчанию масштаб постоянный (`1`). Поле `thermal_fps` задаёт предел при сильном нагреве на Android 11 и новее. По умолчанию реакция на нагрев выключена (`0`).
- `texture_budget_mib` задаёт бюджет одного сервиса потоковых текстур. По умолчанию это 128 МиБ. Сам куб сервис не открывает. Параметры `resources` ограничивают загрузку за кадр в байтах, операциях и миллисекундах.
- `prewarm_shaders` переносит создание некоторых вариантов материалов и теней на открытие 3D-сцены. По умолчанию они создаются по запросу. В простой сцене их можно оставить выключенными.
- Для замера временно включите `fps_counter` и `profiler`. При наличии клавиатуры панель переключает F3, замеры приостанавливает F4.

Проверьте значения через `kontur project-tool main.k config`. Сводная [таблица настроек](https://aamorous.github.io/Kontur/graphics/tools/builder/MANIFEST.html#управление-производительностью-в-maink) содержит диапазоны и стоимость каждой опции.

### Стабильность кадра при движении

При 120 Гц кадр занимает 8,33 мс. Замерьте на одном и том же участке
время GPU и 95-й процентиль времени кадра (P95). При P95 в 10 мс
примерно один кадр из двадцати занимает больше 10 мс. Среднее значение может скрывать задержки на поворотах камеры.
Подготовьте часто используемые варианты материалов с помощью
[`model.prewarm_step`](https://aamorous.github.io/Kontur/graphics/api/graphics/model/README.html).
Если GPU перегружен, сначала проверьте дальность карт рельефа
и число проб для рассеяния света. Дождитесь нескольких стабильных
замеров перед возвращением эффектов. На Android можно учитывать
[тепловой статус устройства](https://aamorous.github.io/Kontur/graphics/api/core/system/README.html).

### Изменение масштаба из кода

В первом примере для непрерывной анимации уберите `event_driven: true`. В параметрах `system.run` можно указать `max_fps: 60` и ограничить частоту кадров. Отдельно в `init` после настройки камеры можно включить адаптивное разрешение.

```k
if !model.set_dynamic_resolution(60, minimum: 0.75) {
    model.set_scale(1)
}
```

Число 60 задаёт бюджет времени на GPU. Если устройству недоступны асинхронные метки времени, включение вернёт `false`. При длительной нагрузке масштаб трёхмерной сцены постепенно опускается до 75 % по каждой оси. Число пикселей тогда составит около 56 % от исходного. После устойчивого запаса времени масштаб восстанавливается. Отдельный слой интерфейса сохраняет исходную чёткость.

Текущий масштаб показывает `model.scene_scale()`. Установка `model.set_scale(1)` возвращает ручной режим. У [профилирования на устройстве](https://aamorous.github.io/Kontur/graphics/MOBILE_PERF.html) есть отдельная инструкция. Если кадр задерживается на CPU, уменьшение числа пикселей может не помочь.
