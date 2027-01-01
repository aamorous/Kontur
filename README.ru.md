<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/kontur-logo-cream.png">
    <img src="docs/assets/kontur-logo-ink.png" width="196" alt="Kontur">
  </picture>

  **Язык для приложений, игр и серверов. Компилируется в C. Без сборщика мусора.**

  [Попробовать](https://aamorous.github.io/Kontur/ru.html#web-maze) · [Книга](https://aamorous.github.io/Kontur/ru.html) · [Установка](docs/install.ru.md) · [Примеры](examples/README.ru.md) · [Замеры](benchmarks/tasks/) · [English](README.md)
</div>

## Зачем Контур?

- **C и C++.** Импортируйте заголовочные файлы напрямую. Для поддерживаемых функций компилятор создаст обёртки.
- **Безопасность памяти.** Проверка владения и заимствований, автоматическое освобождение ресурсов. Время жизни указывать не нужно.
- **Встроенный движок.** Горячая перезагрузка игровой логики. Вершинные, фрагментные и вычислительные шейдеры на Контуре.
- **Параллельность.** Лёгкие задачи, типизированные каналы и планировщик, который перераспределяет работу между потоками.
- **Встроенная база данных.** Структуры задают схему. Запросы с проверкой типов, индексы и транзакции. Можно обойтись без ORM.
- **Сеть.** Передача структур по TCP, встроенные RPC, HTTP и WebSocket.
- **Низкоуровневый код.** Арены, SIMD и ассемблерные вставки.
- **Проверка свойств.** [`#verify`](https://aamorous.github.io/Kontur/toolchain/VERIFY.html) сверяет исходник, оптимизированный MIR и машинный код для поддерживаемых функций.
- **Платформы.** Linux, Windows, macOS, Android, iOS и WebAssembly.

## Как выглядит код

### Запрос к таблице лидеров

```k
call := rpc.receive(conn, max_bytes: 64)?
query: Top = rpc.decode(&call)?
if query.limit < 1 || query.limit > 100 {
    return rpc.reject(call, "Limit must be between 1 and 100")
}

rows := game.players
    .order_by_desc(p -> p.score)
    .limit(query.limit)
    .all()?
return rpc.reply(call, &rows)
```

### Получаем тройку лидеров по TCP

```k
conn := rpc.dial(&address)?

top: list[Player] = rpc.request(conn, Top{limit: 3})?
for i, player in &top {
    fmt.println("{i + 1}. {player.name} — {player.score}")
}
```

Соединение закроется, когда из области видимости выйдет последний владелец. Это работает и при раннем выходе через `?`.

[Клиент и сервер целиком](examples/leaderboard_rpc/main.k) · [База данных](https://aamorous.github.io/Kontur/reference/DATABASE.html)

### Шейдер для пьедестала

```k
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
```

Один меш рисуем три раза. Вершинный шейдер берём из движка.

<img src="docs/assets/podium.png" width="460" alt="Золотая ступень пьедестала между серебряной и бронзовой">

[Вся сцена](examples/podium/main.k) · [Шейдеры](https://aamorous.github.io/Kontur/graphics/SHADERS.html) · [Настройка графики](docs/install.ru.md#проект-с-движком)

## Две задачи

```k
import "std:fmt"

fun square(n: int) -> int = n * n

fun main() {
    left := task square(3)
    right := task square(4)
    fmt.println(left.wait() + right.wait())
}
```

[Запустить в браузере](https://aamorous.github.io/Kontur/ru.html#task-example)

## 100 000 задач

В первом тесте запускаем 100 000 задач и получаем по одному ответу от каждой. Во втором две задачи по очереди пересылают друг другу число.

| Язык | 100 000 задач | 100 000 обменов | Пик RSS |
| --- | ---: | ---: | ---: |
| Kontur | **34,2 мс** | 58,4 мс | **2,47 МиБ** |
| Rust (Tokio) | 94,6 мс | **50,5 мс** | 4,50 МиБ |
| Go | 61,7 мс | 68,1 мс | 13,49 МиБ |
| Java 21 | 207,7 мс | 347,3 мс | 200,43 МиБ |

*Linux, четыре логических процессора. Для времени показаны медианы 15 замеров на тест, для памяти — медиана пяти пиков RSS всего процесса. В Java использованы виртуальные потоки.*

[Все результаты, включая Elixir и Gleam](benchmarks/tasks/) · [Как повторить](benchmarks/tasks/#reproduce)

## Первый запуск

В Linux и macOS для начала достаточно Clang и [одного файла](https://raw.githubusercontent.com/aamorous/Kontur/main/kontur.c). Чтобы запустить примеры, клонируйте репозиторий.

```sh
git clone https://github.com/aamorous/Kontur.git
cd Kontur
clang -O2 -pthread kontur.c -lm -o kontur
./kontur --lang ru run examples/tasks.k
```

При первом запуске Контур соберёт рабочую версию компилятора и сохранит её в кеше. Пример напечатает `25`. Оставьте `kontur.c` рядом с загрузочным компилятором.

На Linux x86-64 команда `./kontur self build --minimal --with-tcc` соберёт [один файл со встроенным TinyCC](docs/install.ru.md#kontur-mini-со-встроенным-tinycc-для-linux-x86-64). На машине с файлами для разработки glibc запустите `./kontur-mini run examples/tasks.k`.

Для сообщений на русском во всех следующих запусках задайте `KONTUR_LANG=ru`.

[Компилятор](source/compiler/) · [Стандартная библиотека](source/std/) · [Движок](source/engine/) · [Карта исходников](docs/source.md) · [Главы на GitHub](docs/doc.md) · [Apache 2.0](LICENSE) · [Сторонние компоненты](third_party/)
