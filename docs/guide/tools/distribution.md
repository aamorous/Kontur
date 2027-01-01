## Минимальная сборка и Kontur Web

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#distribution)

Полная версия `kontur` собирает приложения, включает движок и инструменты для его ресурсов. У языка и браузерной версии есть отдельные варианты поставки. Ниже команды запускаются из корня рабочего пространства.

### Компилятор для компьютера

Чтобы собрать исполняемый файл только с языком и стандартной библиотекой, выполните следующие команды.

```sh
cc -O2 -pthread kontur.c -lm -o kontur
./kontur self build --cc clang --minimal -o kontur-mini
./kontur-mini check docs/examples/01_hello.k
./kontur-mini run docs/examples/01_hello.k
```

При самосборке проверяется, что полученный компилятор повторно генерирует тот же C. В `kontur-mini` нет движка и сборщика проектов. В этой сборке для запуска программ нужен Clang. Для проверки типов обычного файла на Контуре достаточно самого компилятора.

На Linux x86-64 команда `./kontur self build --minimal --with-tcc` встраивает TinyCC. При первой сборке Контур скачает исходники выбранной версии и проверит SHA-256. Перенесите `kontur-mini` на совместимую машину с glibc и её файлами для разработки. Команды `run` и `build` работают без внешнего компилятора. Для оптимизированного релиза и `#verify` укажите `--release --cc clang`. При работе с чужим кодом изолируйте компиляцию и запуск по отдельности средствами ОС.

### Компилятор для браузера

Для пересборки пакета из исходников нужны Git, make и llvm-ar. Читателю этой книги достаточно браузера.

`Kontur Web` позволяет проверять, форматировать и запускать учебные программы в браузере. В пакет входят компилятор Контура, компилятор C в WebAssembly из проекта XCC, его заголовки и библиотека. Программы работают в отдельном Web Worker. Доступ к нативным библиотекам, движку и обычным TCP-сокетам ограничен возможностями браузерной версии.

```sh
./kontur self web --refresh
./kontur self web -o site
./kontur self web --single -o offline
./kontur self web --xz -o compact
```

| Вариант | Что положить рядом со страницей | Когда выбрать |
|---|---|---|
| По умолчанию | `kontur-web.js` и файл `kontur-web-…bin` | Для сайта. Браузер запросит архив при первой проверке, форматировании или запуске |
| `--single` | Один `kontur-web.js` | Для локального HTML или приложения без сети |
| `--xz` | Загрузчик и более компактный архив | Когда важен объём передачи. Декодирование выполняется в Worker |

Для раздельной поставки разместите оба файла в одной папке на HTTP(S)-сервере. Сначала обновляйте файл с хешем в имени, затем загрузчик. URL архива определяется относительно скрипта. При долговременном кэшировании старых страниц сохраняйте связанные с ними архивы. Варианты `--single` и `--xz` можно сочетать.

Чтобы сделать копию книги без сети, положите `docs/index.html` рядом с файлом из `offline`. Для работы ссылок на справочные Markdown-файлы скопируйте также нужные каталоги документации.

```k run id=web-greeting
import "std:fmt"

fun main() {
    values: list[int] = {4, 8, 15, 16, 23, 42}
    total := 0
    for value in &values {
        total += value
    }
    fmt.println("Сумма {total}")
}
```

Встроенный редактор отправляет код в `KonturWeb.run`, получает сообщения с выводом и завершением. [Инструкция по встраиванию](https://aamorous.github.io/Kontur/web/README.html) описывает загрузку, диагностику, форматирование и отмену.

### Лабиринт с WASD

Нажмите **Запустить**. В окне игры **W** и **S** делают шаг вперёд и назад,
**A** и **D** поворачивают. Справа показана карта. Найдите выход **X**.
Кнопки под экраном работают и на телефоне. **Esc** останавливает пример.

`main` показывает первый кадр. Песочница вызывает
`export fun kontur_on_key(key: i32) -> bool` на каждую символьную клавишу.
`true` оставляет игру открытой, `false` завершает её. Позиция игрока
сохраняется, пока экземпляр WebAssembly ждёт следующий ввод.
Текст из `fmt.print` и `fmt.println` образует кадр.

```k run web id=web-maze
import "std:fmt"

const columns = 49
const rows = 17
const map_width = 13
const map_height = 9

struct Player {
    x, y, heading, steps: int
}

player: Player = {x: 1, y: 1}

fun map_row(y: int) -> string {
    switch y {
    case 1:
        return "#.....#.....#"
    case 2:
        return "#.###.#.###.#"
    case 3:
        return "#...#.#.#...#"
    case 4:
        return "###.#.#.#.#.#"
    case 5:
        return "#...#...#.#X#"
    case 6:
        return "#.#######.#.#"
    case 7:
        return "#...........#"
    default:
        return "#############"
    }
}

fun tile(x, y: int) -> u8 {
    if x < 0 || x >= map_width || y < 0 || y >= map_height {
        return '#'
    }
    row := map_row(y)
    return row[x]
}

fun show() {
    dx: int[4] = {1, 0, -1, 0}
    dy: int[4] = {0, 1, 0, -1}
    arrows := ">v<^"
    dir_x := dx[player.heading]
    dir_y := dy[player.heading]
    half_height: int[columns]
    walls: u8[columns]
    for col in 0..columns {
        camera := (2.0 * f64(col) / f64(columns - 1) - 1.0) * 0.78
        ray_x := f64(dir_x) - f64(dir_y) * camera
        ray_y := f64(dir_y) + f64(dir_x) * camera
        for step in 1..300 {
            distance := f64(step) / 20.0
            x := int(f64(player.x) + 0.5 + ray_x * distance)
            y := int(f64(player.y) + 0.5 + ray_y * distance)
            cell := tile(x, y)
            if cell == '#' || cell == 'X' {
                half_height[col] = int(4.0 / distance)
                if cell == 'X' {
                    walls[col] = 'X'
                }
                else if distance < 1.5 {
                    walls[col] = '#'
                }
                else {
                    walls[col] = distance < 3.5 ? '+' : ':'
                }
                break
            }
        }
    }

    frame: string
    frame.reserve(1200)
    for row in 0..rows {
        from_center := row - rows / 2
        for col in 0..columns {
            if from_center >= -half_height[col] && from_center <= half_height[col] {
                frame.push(walls[col])
            }
            else {
                frame.push(from_center > 0 ? u8('.') : u8(' '))
            }
        }
        if row >= 4 && row < 4 + map_height {
            frame.push("   ")
            y := row - 4
            for x in 0..map_width {
                frame.push(x == player.x && y == player.y ? arrows[player.heading] : tile(x, y))
            }
        }
        frame.push('\n')
    }
    fmt.print(frame)
    fmt.println("Клетка {player.x}, {player.y} · шаги {player.steps} · X — выход")
}

fun main() {
    show()
}

export fun kontur_on_key(key: i32) -> bool {
    switch key {
    case 'a':
        player.heading = (player.heading + 3) % 4
    case 'd':
        player.heading = (player.heading + 1) % 4
    case 'w', 's':
        dx: int[4] = {1, 0, -1, 0}
        dy: int[4] = {0, 1, 0, -1}
        direction := key == 'w' ? 1 : -1
        x := player.x + dx[player.heading] * direction
        y := player.y + dy[player.heading] * direction
        if tile(x, y) != '#' {
            player.x = x
            player.y = y
            player.steps += 1
        }
    default:
        return true
    }
    show()
    if tile(player.x, player.y) == 'X' {
        fmt.println("Выход найден!")
        return false
    }
    return true
}
```

### Подготовка автономного инструмента

Стандартный экспорт берёт актуальный пакет из `docs/kontur-web.js`. Если вы хотите выполнять экспорт на компьютере без репозитория, один раз создайте полный компилятор с вложенной копией пакета.

```sh
./kontur self build --cc clang --with-web --check -o kontur-portable
./kontur-portable self web -o browser
```

После переноса доступны все четыре варианта экспорта. Для `--xz` нужен кодировщик XZ, как для `kontur pack`. Декодер для браузера уже внутри пакета. Экспорт не запускает XCC и не загружает исходники. Пакет фиксируется в момент сборки. Флаги `--minimal` и `--with-web` предназначены для разных поставок.

Разработчикам языка для обновления самого пакета служит `./kontur self web --refresh`. Команда собирает версию для wasm32 и обновляет файл в `docs/`. Для пересборки нужны исходники, Git, Make, компилятор C, `llvm-ar` и закреплённая версия XCC. При первой настройке может потребоваться сеть. При наличии `wasm-opt` сборка дополнительно оптимизирует WebAssembly.
