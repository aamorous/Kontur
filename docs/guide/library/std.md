## Стандартная библиотека

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#std)

`fmt`, `temp`, `thread`, `json`, `embed`, `reflect` встроены в компилятор. Читаемые исходники
обычных пакетов находятся в `std/` и включены в конец `kontur.c` (часть 16):
компилятор носит библиотеку в себе. Основная логика файловых API, бинарных
форматов, SHA-256, URL/glob и очередей написана на Kontur; ОС и низкоуровневые
примитивы обслуживает C-runtime. C++ не требуется. В программу попадает только
то, что вызвано. [Контракты новых API](https://aamorous.github.io/Kontur/stdlib/README.html).

| пакет | что в нём |
|---|---|
| `std:fmt` | `print`, `println` — `{x}` прямо в строке |
| `std:math` | `sqrt sin cos atan2 pow exp log floor ceil round` …, `min max abs clamp lerp smoothstep`, векторы и матрицы; у каждой — вид для `f32` и `f64` |
| `std:strings` | `index contains starts ends count`, `trim …` (вид, без копии), `split fields lines join replace repeat to_upper to_lower`, `parse_int parse_float`, `compare_ru valid_utf8` |
| `std:sort` | `asc desc by reverse is_sorted search swap` |
| `std:heap` | `build push pop is_valid`: очередь с приоритетом поверх `list[T]` |
| `std:binary` | Чтение и запись чисел в `_le` и `_be`, структуры и коллекции через `encode decode encode_compact decode_compact` |
| `std:url` | `parse compose query_parse query_encode`, `encode_component encode_path decode_percent` — URL, относительные ссылки и query |
| `std:csv` | `parse encode` — CSV/TSV с кавычками, многострочными полями и лимитами |
| `std:args` | `option positional parse usage`, типы Bool/String/Int и повторяемые аргументы |
| `std:datetime` | `parse_rfc3339 parse_iso8601`, форматирование, Gregorian/UTC-смещения и Unix-время |
| `std:tar` | `read write extract safe_name` — ограниченные USTAR/v7 без файловых побочных эффектов |
| `std:xml` | `parse write`, дерево и редактирование UTF-8 XML 1.0 с сохранением исходного написания |
| `std:cbor` | `Value`, `encode decode`, детерминированный режим RFC8949 |
| `std:jsonstream` | `create feed next finish` — ограниченный SAX-разбор JSON по частям |
| `std:markdown` | `render inline` — подмножество Markdown в HTML с экранированием |
| `std:glob` | `match match_segment`: `* ? [a-z]`, отдельный сегмент `**` |
| `std:rand` | `range float chance shuffle seed`; `rand.make(seed)` — свой генератор (PCG32) |
| `std:time` | `now since sleep unix` |
| `std:os` | владеющий `File`, `open read write seek flush close`; `read_file(limit: 0) write_file append_file write_atomic copy_file rename`; `remove exists is_dir env exit`, `run run_list`, `list_dir make_dir path_join path_base path_dir path_ext` |
| `std:process` | типизированный `Handle`, `start poll wait signal close` — дочерние процессы без shell |
| `std:json` | `encode pretty decode`, `Raw` — структуры и отложенный разбор JSON-фрагментов |
| `std:regex` | `compile`, `r.find find_all has full replace split`, `escape` — время всегда линейное |
| `std:xz` | ограниченная распаковка `decode`, CRC32/CRC64 и BCJ |
| `std:zip` | `deflate inflate gzip gunzip zlib unzlib`, архивы `read read_tree write`, `crc32` |
| `std:crypto` | `sha256 sha256_new sha256_update sha256_sum sha256_file`, `sha1 md5 hmac_sha256 pbkdf2_sha256`, `base64 unbase64 base64url unbase64url hex unhex random` |
| `std:net` | `dial listen udp` — TCP (и TLS), UDP, в фоне, без ожидания |
| `std:db` | Типизированные таблицы, транзакции, индексы, запросы и бинарный файл |
| `std:rpc` | `dial listen port accept is_open close`, обмен значениями `send recv`, вызовы `request receive decode reply reject`, готовые байты `request_bytes payload reply_bytes` и локальный вызов `local` |
| `std:http`, `std:ws` | клиенты HTTP/WebSocket на desktop/mobile/web; серверы на POSIX |
| `std:embed` | `embed.file("data.bin")` встраивает байты. `embed.program(project, paint)` связывает шейдеры на Контуре. `embed.shader("shaders/sprite.k", name: "paint", target: "wgsl")` собирает одну стадию. [Инструменты и ограничения](https://aamorous.github.io/Kontur/graphics/SHADERS.html) |
| `std:reflect` | постоянные `fields[T]()`, `name[T]()`, `size[T]()`, `align[T]()` |
| `std:thread`, `std:temp`, `std:build` | потоки, память кадра, платформа |

### Бинарные данные, URL и шаблоны

`binary` считает смещения в байтах и проверяет границы до чтения. Запись
добавляет байты в строку, включая нули и значения больше 127. URL-кодек
сохраняет `/` только в `encode_path`; `decode_percent` не заменяет `+` пробелом
без `plus_as_space: true` и не нормализует пути. Для текстового результата
можно вызвать `strings.valid_utf8`.

```k run
import "std:binary"
import "std:crypto"
import "std:glob"
import "std:url"
import "std:strings"
import "std:fmt"

fun main() -> void or string {
    packet: string
    binary.write_u32_le(*packet, 0x12345678)
    binary.write_u16_be(*packet, 0xcafe)
    assert(binary.read_u32_le(&packet, 0)? == 0x12345678)
    assert(binary.read_u16_be(&packet, 4)? == 0xcafe)
    token := crypto.base64url(&packet)
    assert(crypto.unbase64url(&token)? == packet)
    encoded := url.encode_component("карта 1")
    decoded := url.decode_percent(&encoded)?
    assert(decoded == "карта 1" && strings.valid_utf8(&decoded))
    assert(glob.match("assets/**/*.png", "assets/terrain/grass.png"))
    fmt.println("{crypto.hex(&packet)} {token}")
    return ok
}
```

### CSV и TSV

`csv.parse` возвращает `list[list[string]] or string`, `csv.encode` —
`string or string`. Разделитель — один байт, для TSV передайте `separator: '\t'`.
Кавычки защищают разделители и переводы строк; `""` внутри поля означает одну
кавычку. При разборе допустимы CRLF, LF и CR, при записи используется CRLF.
Байты, пробелы и NUL сохраняются, заголовок и типы полей не угадываются.

Пустой вход — список без записей, пустая запись — список без полей,
а `""` — запись с одним пустым полем. Заканчивающий перевод строки не создаёт
лишней записи. Незакрытая/неуместная кавычка и текст после неё возвращают
ошибку. По умолчанию вход/выход ограничен 16 МиБ, число записей — 100000,
общее число полей — 1000000, одно поле — 1 МиБ. Лимиты задаются именованными
`max_input`, `max_output`, `max_rows`, `max_cells`, `max_cell` и положительны.

```k run
import "std:csv"
import "std:fmt"

fun main() -> void or string {
    table := csv.parse("name\tnote\r\nAda\t\"line 1\nline 2\"\r\n", separator: '\t')?
    assert(table[1][1] == "line 1\nline 2")
    text := csv.encode(&table)?
    assert(csv.parse(&text)? == table)
    fmt.print(text)
    return ok
}
```

### Аргументы по схеме

`args.parse(argv, specs)` принимает аргументы без имени программы. В схеме
`option` задаёт длинную опцию, `positional` — позиционный аргумент;
`kind` бывает `Kind.Bool`, `Kind.String`, `Kind.Int`. Поддержаны `--name=value`,
`--name value` и `--` для окончания опций. Bool использует `--flag` либо
`--flag=true/false`, не забирая следующий аргумент. Значение с начальным `--`
передают через `=`. Отрицательный позиционный Int принимается до `--`.

Повторения разрешает только `repeated: true`. Неизвестное имя, пропуск,
неверный тип, переполнение int или NUL дают ошибку. Позиционный bool запрещён;
обязательные позиционные идут перед необязательными, повторяемый — последним.
`get_bool/get_int/get_string` дают первое значение или `none`, `get_all` — все
текстовые значения по порядку. `usage` строит подсказку из той же схемы.
По умолчанию: 4096 аргументов, 1 МиБ их байтов, не больше 256 записей схемы.
Парсер не вызывает shell и не подставляет переменные.

```k run
import "std:args"
import "std:fmt"

fun main() -> void or string {
    specs: list[args.Spec] = {
        args.option("verbose", args.Kind.Bool),
        args.option("jobs", args.Kind.Int),
        args.option("include", repeated: true),
        args.positional("file")
    }
    argv: list[string] = {"--jobs=4", "--include=a", "--include=b", "input.csv"}
    parsed := args.parse(&argv, &specs)?
    jobs := args.get_int(&parsed, "jobs") or 1
    assert(args.get_all(&parsed, "include") == list[string]{"a", "b"})
    fmt.println("{jobs} jobs, {args.get_string(&parsed, "file") or ""}")
    return ok
}
```

### RFC3339, ISO8601 и UTC

`datetime.DateTime` хранит григорианские дату/время лет `0001..9999`,
наносекунды и фиксированное смещение в минутах. `parse_rfc3339` требует
секунды и `Z/z` либо `±HH:MM`; разделитель — `T/t`, дробь — 1–9 цифр.
`parse_iso8601` также принимает отдельную дату, пробел вместо `T`, время
`HH:MM`, десятичную запятую в дробных секундах и смещения `±HH`, `±HHMM`.
Невалидная дата, лишние дробные цифры, `24:00`, високосные секунды,
недельные/порядковые даты и именованные зоны отвергаются.

`has_offset` отличает местное время без смещения: его нельзя превратить в
Unix-время или RFC3339. `offset_unknown` сохраняет RFC3339 `-00:00`;
оно обозначает известное время UTC при неизвестном местном смещении и
преобразуется как UTC. `unix_seconds` считает целые секунды, наносекунды
остаются в отдельном поле; до эпохи используется floor, например `-1` и
`500000000` для половины секунды до 1970-01-01. `from_unix` принимает явные
`nanosecond` и `offset_minutes`; локальную зону и летнее время не угадывает.

```k run
import "std:datetime"
import "std:fmt"

fun main() -> void or string {
    stamp := datetime.parse_rfc3339("2024-02-29T23:00:00.125+02:00")?
    seconds := datetime.unix_seconds(stamp)?
    utc := datetime.from_unix(seconds, nanosecond: stamp.nanosecond)?
    assert(datetime.leap_year(stamp.year))
    fmt.println(datetime.format_rfc3339(utc)?)
    return ok
}
```

### URL и query

`url.parse` разбирает абсолютный URL или относительную ссылку в `Url`,
`compose` собирает проверенные части обратно. Сохраняются исходные
закодированные байты схемы, userinfo, host, порта, пути, query и fragment.
Флаги `has_authority/has_userinfo/has_port/has_query/has_fragment` отличают
отсутствие части от пустой части. Host IPv6 хранится без скобок с `ipv6: true`.
Percent-escape и IPv6 проверяются, непустой порт — десятичный `0..65535`;
сырой пробел, управляющий байт или обратная косая черта возвращают ошибку.
IPv6 zone/IPvFuture, IDNA, разрешение относительных путей и нормализация
не выполняются. Выбор схемы и проверка пути после декодирования — задача
вызывающего кода. Вход и выход по умолчанию ограничены 1 МиБ.

`query_parse` даёт упорядоченный список `Pair{key, value, has_equals}`:
повторы и пустые ключи сохраняются, `a` отличается от `a=`. Разделитель — `&`.
`query_encode` кодирует исходные значения, не готовые escape. `+` означает
пробел только с `form: true`; без этого он буквальный. Пустая строка даёт
пустой список. Декодированные значения могут содержать NUL и произвольные
байты; для текста доступна `strings.valid_utf8`.

```k run
import "std:url"
import "std:fmt"

fun main() -> void or string {
    address := url.parse("https://user:pass@[::1]:443/a%20b?q=a+b&q=two#top")?
    pairs := url.query_parse(address.query, form: true)?
    assert(pairs[0].value == "a b" && pairs[1].key == "q")
    pairs.push({key: "page", value: "2", has_equals: true})
    address.query = url.query_encode(&pairs, form: true)?
    fmt.println(url.compose(&address)?)
    return ok
}
```

### TAR в памяти

`tar.read` проверяет несжатый USTAR/v7, `write` создаёт детерминированный
USTAR, `extract` возвращает точные байты выбранной записи. Метаданные
`mode/uid/gid/mtime` задаются явно, по умолчанию равны нулю. `Archive` владеет
исходными байтами и списком `Entry`; извлечение не создаёт файлы на диске.
Имена — переносимые относительные пути. Проверяются заголовок, checksum,
octal, диапазоны, нулевой padding и два завершающих блока. Ссылки, устройства,
sparse, GNU/PAX и base-256 отвергаются.

`limits := tar.default_limits()` можно изменить перед `read/write`.
По умолчанию архив/сумма данных — 64 МиБ, запись — 16 МиБ, записей — 4096,
имя — 255 байт. `safe_name` не проверяет существующее дерево назначения:
приложение само выбирает доверенный каталог и способ записи без перехода
по файловым ссылкам. [Подробный контракт](https://aamorous.github.io/Kontur/stdlib/TAR.html).

```k run
import "std:tar"
import "std:fmt"

fun main() -> void or string {
    files: list[tar.File] = {
        {
            name: "assets/", is_dir: true, mode: 493
        },
        {
            name: "assets/data.bin", data: "A\0B", mode: 420
        }
    }
    bytes := tar.write(&files)?
    archive := tar.read(&bytes)?
    payload := tar.extract(&archive, 1)?
    assert(payload == "A\0B")
    fmt.println("{archive.entries[1].name}: {payload.len} bytes")
    return ok
}
```

### XML с сохранением написания

`xml.parse` читает один документ UTF-8 XML 1.0. `Doc` хранит узлы с целыми
индексами, `root`, дочерние связи и атрибуты. `write` точно сохраняет
неизменённые части: пробелы, BOM, кавычки и порядок атрибутов, написание
entity, парные пустые теги, комментарии, CDATA и PI. Чтение `attr/node_text`
возвращает раскодированные значения с XML-нормализацией переводов строк.
Используйте `set_attr/set_text/append_element` и другие помощники для
обновления лексических кэшей при редактировании.

Разрешены стандартные и числовые ссылки; DTD, custom/external entity,
XML 1.1 и другие кодировки возвращают ошибку. Двоеточия и `xmlns` хранятся
буквально, без разрешения URI и проверки связей префиксов. Лимиты по умолчанию:
64 МиБ входа и раскодированного текста, 2 млн узлов и атрибутов,
глубина 256, 1 млн ссылок. Они применяются к разбору; допустимость последующих
изменений контролирует приложение. [Полный API](https://aamorous.github.io/Kontur/stdlib/XML.html).

```k run
import "std:xml"
import "std:fmt"

fun main() -> void or string {
    source := "<root title='A &amp; B'><!--keep--><item>old</item></root>"
    doc := xml.parse(source)?
    assert(xml.write(&doc) == source)
    assert(xml.attr(&doc, doc.root, "title") == "A & B")
    item := xml.child(&doc, doc.root, "item")
    xml.set_text(*doc, item, "one < two")
    xml.set_attr(*doc, doc.root, "title", "ready")
    fmt.println(xml.write(&doc))
    return ok
}
```

### CBOR без потери целых

`cbor.Value` содержит варианты `Unsigned`, `Negative`, `Bytes`, `Text`,
`Array`, `Map`, `Bool`, `Null`, `Float`. Байты и текст различаются; Text
проверяется как UTF-8. `Unsigned.value` — u64, `Negative.value` кодирует
`-1-value`, сохраняя полный диапазон CBOR без float. `integer/as_integer`
упрощают работу в диапазоне int. Map хранит список `Entry{key, value}` с
произвольными ключами, порядком и повторами в обычном режиме.

`encode/decode` работают с одним полным значением; поддержаны определённые
длины. Теги, неопределённые длины, undefined и другие simple values запрещены.
С `canonical: true` действует core deterministic encoding RFC8949:
кратчайшие числа/float, единый NaN, сортировка закодированных ключей по байтам
и запрет повторных ключей. Декодер проверяет этот режим. Ширина исходного
float и NaN payload не сохраняются. По умолчанию: глубина 128, до 1048576
значений с учётом контейнеров/ключей, вход/выход до 16 МиБ.

```k run
import "std:cbor"
import "std:crypto"
import "std:fmt"

fun main() -> void or string {
    value: cbor.Value = cbor.Array{items: {
        cbor.integer(-7), cbor.Text{value: "hello"}, cbor.Bytes{value: "A\0B"}
    }}
    wire := cbor.encode(&value, canonical: true)?
    back := cbor.decode(&wire, canonical: true)?
    assert(cbor.encode(&back, canonical: true)? == wire)
    fmt.println(crypto.hex(&wire))
    return ok
}
```

### JSON по частям

`jsonstream` возвращает SAX-события без дерева или очереди всех токенов.
После `feed` вызывайте `next` до `Kind.NeedInput`; после последней части —
`finish` и `next` до `Kind.End`. Только End подтверждает полное единственное
значение без лишнего суффикса. Повторная подача непрочитанной части и подача
после finish запрещены. Ошибки разбора сохраняются для следующих вызовов.

`Event.kind` описывает начало/конец Object/Array, Key, String, Number, Bool,
Null, NeedInput или End. `text` — раскодированный Key/String либо точная
лексема Number без преобразования через float; `boolean` — значение Bool.
UTF-8, escape и пары суррогатов проверяются и могут пересекать границу частей.
По умолчанию глубина ограничена 128, один токен — 1 МиБ, часть — 64 КиБ.
`create` позволяет менять лимиты. `depth` показывает глубину вложенности.
`buffered_bytes` складывает непрочитанные байты части и байты текущего токена.
После обработки части читатель может сохранить её буфер для следующего `feed`.

```k run
import "std:jsonstream"
import "std:fmt"

fun main() -> void or string {
    reader := jsonstream.create()?
    chunks: list[string] = {"[12345678901234567890,", "\"\\uD83E\\uDD94\"]"}
    for chunk in &chunks {
        jsonstream.feed(*reader, chunk)?
        for {
            event := jsonstream.next(*reader)?
            if event.kind == jsonstream.Kind.NeedInput {
                break
            }
            if event.kind == jsonstream.Kind.Number || event.kind == jsonstream.Kind.String {
                fmt.println(event.text)
            }
        }
    }
    jsonstream.finish(*reader)?
    assert((jsonstream.next(*reader)?).kind == jsonstream.Kind.End)
    return ok
}
```

Вместо списка `chunks` можно читать `os.read(*file, 65536)?` до пустой строки.
Потребление памяти определяется лимитами части, токена и стека, а не размером
всего документа. Для проверки документа нужно прочитать события до End,
даже если интересующее поле уже получено.

### Markdown в HTML

`markdown.render` создаёт блочный HTML, `inline` — HTML без обёртки.
Поддержаны заголовки ATX/setext, абзацы, переносы, fenced/indented и inline
code, emphasis/strong, вложенные списки, цитаты, линии и inline-ссылки/картинки
с необязательным title. Это ограниченное подмножество CommonMark: reference
links, entity, autolink, таблицы GFM и полный алгоритм разделителей не входят.

Сырой HTML экранируется, entity остаются буквальным текстом. Относительные
и HTTP/HTTPS назначения разрешены; mailto — только для ссылок. Другие схемы,
ASCII-пробелы и ASCII-управляющие символы исключают ссылку, оставляя её подпись. Вход
должен быть UTF-8, NUL заменяется на U+FFFD. По умолчанию: вход 16 МиБ,
выход 64 МиБ, глубина 64; пределы задаются `max_input/max_output/max_depth`.

```k run
import "std:markdown"
import "std:fmt"

fun main() -> void or string {
    assert(markdown.inline("<tag>")? == "&lt;tag&gt;")
    assert(markdown.inline("[blocked](javascript:alert)")? == "blocked")
    html := markdown.render("# Title\n\n**bold** [site](https://example.com)")?
    fmt.print(html)
    return ok
}
```

### Очередь с приоритетом

`heap` работает с обычным списком и перемещает элементы. Для минимального
элемента первым компаратор возвращает `a < b`, для максимального — `a > b`.
`build` занимает O(n), `push` и `pop` — O(log n), кроме возможного роста списка.
После прямого изменения элементов вызывают `build` снова. Порядок равных
элементов не сохраняется.

```k run
import "std:heap"
import "std:fmt"

fun earlier(a, b: &int) -> bool {
    return a < b
}

fun main() {
    queue: list[int] = {4, 1, 3}
    heap.build(*queue, earlier)
    heap.push(*queue, 2, earlier)
    assert(heap.is_valid(&queue, earlier))
    for {
        value := heap.pop(*queue, earlier) or break
        fmt.println(value)
    }
}
```

### Файлы и потоковый SHA-256

`os.File` владеет открытым файлом и закрывается при выходе из области.
Чтение и запись принимают `*File`; явный `close` позволяет проверить ошибку
буферизованной записи. `read` по умолчанию читает до 64 КиБ и возвращает пустую
строку при EOF. У `read_file` положительный `limit` проверяется во время
чтения, `limit: 0` не задаёт ограничения.

`write_atomic` и `copy_file` сначала создают соседний временный файл, затем
заменяют цель. На Windows `write_atomic(durable: true)` заменяет цель через
`MoveFileExW(MOVEFILE_WRITE_THROUGH)`, которая возвращается после записи
переименования на диск; в web такой вызов возвращает ошибку до публикации. На POSIX ошибка синхронизации каталога после замены означает,
что новые байты уже опубликованы, но подтверждение их сохранности не получено.
В Kontur Web на базе XCC и WASI `seek` и создание исключительного временного
файла недоступны: эти операции возвращают явную ошибку.

`crypto.sha256_sum` возвращает 32 байта и сохраняет состояние для следующих
`sha256_update`; скопированное состояние позволяет продолжить хеш в другой
ветви. `sha256_file` читает файл блоками без загрузки целиком.

Нативная файловая система с эксклюзивным созданием файла для атомарной записи.

```k run native requires=Нативная файловая система с эксклюзивным созданием файла для атомарной записи.
import "std:os"
import "std:crypto"
import "std:fmt"

fun main() -> void or string {
    source := "std-demo-source.bin"
    target := "std-demo-copy.bin"
    defer {
        _ = os.remove(source)
        _ = os.remove(target)
    }
    os.write_atomic(source, "abc")?
    os.copy_file(source, target, limit: 1024)?
    file := os.open(target)?
    first := os.read(*file, 1)?
    assert(first == "a")
    _ = os.seek(*file, 0)?
    text := os.read(*file, 1024)?
    os.close(*file)?
    assert(os.read_file(target, limit: 1024)? == text)
    state := crypto.sha256_new()
    crypto.sha256_update(*state, &first)
    crypto.sha256_update(*state, "bc")
    digest := crypto.sha256_sum(state)
    assert(digest == crypto.sha256_file(target)?)
    fmt.println(crypto.hex(&digest))
    return ok
}
```

### Управление процессами

`process.start(args, cwd: "", log: "", output_limit: 0)` запускает процесс
сразу и возвращает `Handle or string`. Аргументы передаются напрямую, без
shell. `poll` возвращает `-1`, пока процесс работает, `-2` для недопустимого
handle, иначе код завершения. `wait(timeout: 0)` ждёт без лимита; положительный
тайм-аут возвращает `-1` и не завершает процесс. `signal` просит завершиться;
`force: true` требует немедленного завершения, `checkpoint: true` передаёт
сигнал контрольной точки. На POSIX сигнал завершения кодируется как
`128 + номер сигнала`.

Сохраняйте `process.Handle`, пока нужен дочерний процесс. Когда исчезает последняя копия, Контур завершает работающий процесс и дожидается его остановки. Чтобы дать ему закончить работу, вызовите `process.wait(child)`. Для досрочного закрытия всех копий есть `process.close(child)`. Повторное закрытие безопасно. Пустое значение создаёт `process.empty()`. Преобразовать дескриптор в число нельзя.
На Windows положительный `output_limit` возвращает ошибку. В браузере дочерние процессы недоступны. Для запуска с ожиданием и сбором `stdout` и `stderr` используйте `os.run_list`.

Полный пример запускает эту же программу в режиме дочернего процесса: отдельно
показывает сбор stdout/stderr и ожидание с ограничением времени.

Нативный запуск дочерних процессов; Kontur Web не создаёт процессы ОС.

```k run native id=process-self requires=Нативный запуск дочерних процессов; Kontur Web не создаёт процессы ОС.
import "std:fmt"
import "std:os"
import "std:process"
import "std:strings"

fun main(args: list[string]) -> void or string {
    if args.len > 1 && args[1] == "--child-output" {
        fmt.println("готово")
        debug("сообщение ребёнка")
        return ok
    }
    if args.len > 1 && args[1] == "--child-quiet" {
        return ok
    }

    switch result_value in os.run_list({args[0].clone(), "--child-output"}) {
    case fail:
        error := result_value
        return fail error.message.clone()
    case ok:
        output := result_value
        assert(output.code == 0 && output.stdout == "готово\n")
        assert(strings.contains(output.stderr, "сообщение ребёнка"))
        fmt.println("код {output.code}; stdout: {strings.trim(output.stdout)}; stderr получен")
    }

    child := process.start({args[0].clone(), "--child-quiet"})?
    status := process.wait(child, timeout: 2)
    if status == -1 {
        return fail "ребёнок не завершился за 2 секунды"
    }
    assert(status == 0 && process.poll(child) == 0)
    fmt.println("wait: {status}")
    return ok
}
```

`embed.program(project, paint)` связывает функции `@vertex` и `@fragment`.
Для отдельного файла подходит `embed.program("shaders/sprite.k", name: "paint")`.
Компилятор проверяет интерфейсы и строит `embed.Program` со статическими байтами
стадий `vertex`, `fragment` и `compute`. В движке `shader.attach(mesh, fragment: paint)?`
создаёт меш с материалом, а `model.draw(mesh)?` ставит его в очередь на отрисовку.
Команда `kontur shader shaders/sprite.k --check` выводит диагностику и список стадий.
[Шейдеры и встроенные типы движка](https://aamorous.github.io/Kontur/graphics/SHADERS.html).

### strings, sort, rand

Процедуры `std:strings` зовутся и через точку у самой строки: `roster.lines()` — то же, что `strings.lines(roster)`, `line.split(";")`, `s.trim()`, `parts[1].parse_int() or 1`. `for c in &s` идёт по буквам, `for line in s.lines()` — по строкам (списком), `for line in s.each_line()` — по строкам прямо в `s`, без списка.

`strings.parse_int` проверяет всю строку: знак `+`/`-` необязателен, далее нужны
десятичные цифры без пробелов. Диапазон — от `-9223372036854775808` до
`9223372036854775807`; лишняя цифра или буква после предела возвращает ошибку.

```k run
import "std:fmt"
import "std:strings"
import "std:sort"
import "std:rand"

fun main() -> void or string {
    line := "  лис, волк , ёж  "
    parts := strings.split(strings.trim(line), ",")
    names: list[string]
    for p in &parts {
        names.push((strings.trim(p)).clone())
    }
    sort.asc(*names)
    fmt.println("{strings.join(&names, " | ")}")
    fmt.println("{strings.to_upper("ёжик")} {strings.contains(line, "волк")} {strings.count(line, ",")}")
    n := strings.parse_int("42")?   // int or string: ошибка — наверх
    r := rand.make(7)                        // своё зерно — один и тот же ряд
    a := rand.range(*r, 1, 7)
    b := rand.range(*r, 1, 7)
    fmt.println("{n + 1} {a >= 1 && a < 7} {b >= 1 && b < 7}")

    return ok
}
```

### os и json

```k run
import "std:fmt"
import "std:os"
import "std:json"

enum Kind {
    Melee
    Ranged
}

struct Save {
    level: int
    hero: string
    kind: Kind
    items: list[string]
    best: f64?
    secret: string `json:"-"`
}

fun main() -> void or string {
    s: Save = {level: 3, hero: "Аня", kind: Kind.Ranged}
    s.items.push("лук")
    text := json.encode(s)
    fmt.println("{text}")
    os.write_file("save.json", &text)?
    data := os.read_file("save.json")?
    back: Save
    json.decode(data, *back)?
    fmt.println("{back.hero} {back.level} {back.kind} {back.items.len}")
    switch reason in json.decode("{{\"level\": \"три\"}}", *back) {
    case ok:
        fmt.println("неожиданный успех")
    case fail:
        fmt.println(reason)
    }

    return ok
}
```

- Перечисления — по имени, `T?` — `null`, теги полей — в обратных кавычках, как в Go: `` `json:"name,omitempty"` ``, `` `json:"-"` ``.
- Тип, которого в json не бывает (`pool`, `map[int, V]`), — ошибка компиляции, а не запуска.
- Числа проверяются строго: `0`, `-12`, `1.5`, `1e+2` допустимы; `+1`, `01`, `1.`,
  `1e` и `1e+` возвращают ошибку. Проверка действует и в неизвестных полях, и в `json.Raw`.

```k run
import "std:fmt"
import "std:json"

struct Item {
    id: int
}

fun main() {
    item: Item
    switch reason in json.decode("{{\"ignored\":1e,\"id\":42}}", *item) {
    case ok:
        fmt.println("неожиданный успех")
    case fail:
        fmt.println("неверный JSON отклонён")
    }
}
```

При ошибке `json.decode` уже прочитанные поля могут остаться изменёнными.
Если настройки нужно обновить целиком, сначала разберите JSON в копию,
затем присвойте её исходному объекту. Для полей, пропущенных во входном
документе, сохранятся прежние значения.

```k run
import (
    "std:fmt"
    "std:json"
)

struct Settings {
    size: int
    name: string
}

fun update(text: &string, settings: *Settings) -> void or string {
    candidate := settings.clone()
    json.decode(text, *candidate)?
    settings = candidate
    return ok
}

fun main() -> void or string {
    settings := Settings{size: 1, name: "old"}
    _ = update("{{\"size\":9,\"name\":12}}", *settings)
    assert(settings.size == 1 && settings.name == "old")
    update("{{\"size\":9}}", *settings)?
    fmt.println("{settings.size} {settings.name}")
    return ok
}
// Вывод:
// 9 old
```

Вход `json.decode` не должен смотреть на память результата: декодер может её
освободить, пока ещё читает JSON. Пересечение проверяется при сборке, как у
обычной процедуры с параметрами `string` и `*T`. Когда это одно значение, снимите
явную копию; обычный вызов с отдельным источником не получает скрытую копию:

```k run
import "std:fmt"
import "std:json"

fun main() -> void or string {
    text := "\"привет\"  ".clone()
    json.decode(text.clone(), *text)?
    fmt.println(text)
    return ok
}
```

`json.Raw` владеет текстом одного проверенного JSON-значения. Он полезен, когда
тип поля зависит от соседнего поля: у карты Tiled данные бывают массивом чисел
или строкой base64. Общая структура разбирается сейчас, содержимое — позже тем
же `json.decode`, без отдельного универсального дерева JSON:

```k run
import "std:fmt"
import "std:json"

struct Packet {
    encoding: string
    data: json.Raw
}

fun main() -> void or string {
    packet: Packet
    json.decode("{{\"encoding\":\"csv\",\"data\":[1,2,3]}}", *packet)?
    tiles: list[int]
    json.decode(packet.data.text, *tiles)?
    fmt.println("{packet.encoding} {tiles.len}")
    fmt.println(json.encode(packet))
    return ok
}
```

`Raw.text` — собственная строка: источник можно освободить или сбросить его
арену. При кодировании фрагмент вставляется значением, без дополнительных
кавычек; запись чисел, пробелы внутри и escape-последовательности сохраняются,
в том числе при `pretty`. Пустое значение `json.Raw{}` кодируется как `null`.
Если присваивать `.text` вручную, она должна содержать ровно одно JSON-значение;
кодировщик проверяет это и паникует на неверном фрагменте. Для внешних данных
используйте `json.decode(..., *raw)`, который возвращает ошибку. Коллекции
`list[json.Raw]` и `map[string, json.Raw]` позволяют откладывать разбор отдельных частей.

**Ctrl+C и `kill` — корректное завершение.** С первого вызова `os.stopping()` Ctrl+C (SIGINT) и `kill` (SIGTERM) не обрывают программу, а только делают `os.stopping()` равным `true`: программа сама доделывает — сохраняет, закрывает соединения — и выходит. Второй Ctrl+C — выход сразу (код 130), если программа зависла. До первого вызова — как в C: сразу.

**Только проверка**
Нативный терминал и Ctrl+C; путь для сохранения можно передать первым аргументом.

```k check native id=graceful-stop requires=Нативный терминал и Ctrl+C; путь для сохранения можно передать первым аргументом.
import "std:fmt"
import "std:os"
import "std:time"
import "std:build"

struct Game {
    frames: int
}

fun frame(game: *Game) {
    game.frames += 1
    time.sleep(0.02)
}

fun save_game(path: &string, game: &Game) -> void or string {
    os.write_atomic(path, "frames={game.frames}\n")?
    return ok
}

fun main(args: list[string]) -> void or string {
    directory := os.env("TMPDIR") or (os.env("TEMP") or (build.os == "windows" ? "." : "/tmp"))
    path := args.len > 1 ? args[1].clone() : os.path_join(&directory, "kontur-autosave.dat")
    game: Game
    _ = os.stopping()
    fmt.println("Нажмите Ctrl+C — затем сохраню {path}")
    for !os.stopping() {
        frame(*game)
    }
    save_game(&path, game)?
    fmt.println("сохранено")
    return ok
}
```

Ждущие каналы и `task` при этом работают как обычно: цикл проверки — в `main` или в задаче, которая раздаёт работу.

### regex, zip, crypto

```k run
import "std:fmt"
import "std:regex"
import "std:strings"
import "std:zip"
import "std:crypto"

fun main() -> void or string {
    r := regex.compile("(\\d+)-(\\d+)")?
    if m := regex.find(&r, "код 12-34") {
        fmt.println("{m.groups[1]} и {m.groups[2]}")
    }
    fmt.println("{regex.replace(&r, "1-2, 30-40", "$2-$1")}")
    pairs := "5-6, 70-80".clone()
    for m in regex.each(&r, &pairs) {
        fmt.print("{m.text} ")
    }
    fmt.println("")
    text := strings.repeat("привет, ", 100)
    packed := zip.gzip(&text)
    back := zip.gunzip(&packed, limit: 1024 * 1024)?
    fmt.println("{text.len} → {packed.len} → {back.len}")
    files: list[zip.File] = {{name: "resources.arsc", data: (text).clone()}}
    archive := zip.write(&files, stored: {"resources.arsc"})
    decoded := zip.read(&archive)?
    assert(decoded[0].data == text)
    fmt.println("{crypto.hex(crypto.sha256("abc"))}")

    return ok
}
```

`regex.each(&r, &text)` даёт совпадения по одному. В цикле `for` компилятор создаёт `regex.Matches` для хранения позиции. Если создаёте `it: regex.Matches` сами, вызывайте `r.each(text, *it)`. Функция меняет позицию, поэтому ей нужен исключительный доступ к итератору.

`zip.write(files, stored: {"resources.arsc"})` сохраняет перечисленные файлы
без сжатия. Это нужно для таблицы ресурсов APK и данных, которые читаются
через mmap. Остальные файлы сжимаются, если результат меньше исходного.

`zip.inflate`, `zip.gunzip` и `zip.unzlib` принимают `limit` — максимальную
длину распакованного результата в байтах. Для внешних файлов задавай его явно:
`zip.unzlib(data, limit: 64 * 1024 * 1024)`. Предел проверяется до добавления
литерала, копирования несжатого блока или разворачивания ссылки назад; сумма
учитывает все блоки. `0` означает отсутствие предела, отрицательное значение —
ошибку. Ёмкость буфера может быть больше длины результата.

### XZ

`std:xz` распаковывает XZ без запуска внешней программы и без liblzma.
Декодер находится в компиляторе и добавляется в C только при импорте пакета.
Результат — собственные бинарные байты в `string`. `limit` ограничивает результат,
`dictionary_limit` — словарь (по умолчанию оба 64 МиБ). Ошибочный поток,
превышение предела и неподдерживаемая проверка дают `fail message`, частичный результат
не публикуется. Декодирование выполняют при загрузке, оно выделяет память.

```k run
import "std:xz"
import "std:fmt"

fun main() -> void or string {
    packed := ("\xfd\x37\x7a\x58\x5a\x00\x00\x04\xe6\xd6\xb4\x46\x02\x00\x21\x01").clone()
    packed.push("\x16\x00\x00\x00\x74\x2f\xe5\xa3\x01\x00\x0b\xd0\x9a\xd0\xbe\xd0")
    packed.push("\xbd\xd1\x82\xd1\x83\xd1\x80\x00\x20\x43\xea\x02\x3d\xa0\xa4\x0b")
    packed.push("\x00\x01\x24\x0c\xa6\x18\xd8\xd8\x1f\xb6\xf3\x7d\x01\x00\x00\x00")
    packed.push("\x00\x04\x59\x5a")
    data := xz.decode(&packed, limit: 1024)?
    fmt.println(data)
    return ok
}
```

Поддержаны LZMA2, BCJ, CRC32/CRC64/None, несколько последовательных XZ-потоков
и нулевой padding, кратный четырём. SHA256-check и неизвестные фильтры
отклоняются. Сжатие не добавлено; сборщик по-прежнему может использовать `xz -9e`.
CRC-таблицы неизменяемые: разные задачи могут распаковывать независимо.

### Сеть и база — в фоне

TCP-соединения, слушатели и UDP-сокеты закрываются, когда из области видимости выходит последний владелец. Это работает и при выходе через `return` или `?`. Копия в задаче или в `rpc.Call` сохраняет соединение открытым. Чтобы закрыть его раньше для всех владельцев, вызовите `rpc.close(conn)` или `net.close(conn)`.

Сетевые пакеты ничего не ждут: запрос уходит сразу, ответ спрашивают каждый кадр — или ждут в задаче (ждёт только она).

Клиенты HTTP и WebSocket доступны на Linux, macOS, Android, iOS, Windows и web.
Windows использует WinHTTP, браузер — Fetch и WebSocket. Серверы `listen` работают
на POSIX; на Windows и web возвращается явная ошибка недоступности сервера.
Сырые сокеты `std:net` под Windows и web пока недоступны.

На POSIX клиент может записать `user: protocol.User = rpc.request(conn, protocol.GetUser{id: 42})?`.
Сервер получает кадр через `call := rpc.receive(conn)?`, выбирает операцию через
`switch call.operation`, читает её поля с помощью `rpc.decode(call)?` и отвечает
через `rpc.reply(call, user)?`. Схема полей и числовые коды операций находятся
в общем пакете приложения. [Формат кадров и запуск клиента и сервера](https://aamorous.github.io/Kontur/reference/NETWORKING.html#rpc-поверх-tcp)

Для нескольких независимых запросов одной операции есть
`users: list[protocol.User] = rpc.pipeline(conn, queries)?`. Клиент посылает
обычные кадры подряд и получает ответы в том же порядке. Сервер может брать
готовые вызовы через `rpc.receive_ready` и отвечать через `rpc.reply_many`.
При ошибке конвейера после отправки запросов соединение закрывается.
Часть запросов могла выполниться. [Лимиты и пример](https://aamorous.github.io/Kontur/reference/NETWORKING.html#конвейер-rpc)

Для локальной проверки протокола без сокетов есть `rpc.local`. Он работает
и в браузере. [Пример игры с записью результата в таблицу](https://aamorous.github.io/Kontur/ru.html#game-rpc-db)

Kontur Web проверяет типы HTTP/WS-примеров, но используемый XCC/WASI
исполнитель не содержит сетевого транспорта. При запуске он явно сообщает,
что нужен браузерный runtime Emscripten. Обычная сборка `--os web --cc emcc`
подключает рабочий Fetch/WebSocket-транспорт; это отдельная среда исполнения.

**Только проверка**
Нативный HTTP-сервер и сеть; слушает локальный порт 8080.

```k check native requires=Нативный HTTP-сервер и сеть; слушает локальный порт 8080.
import "std:http"
import "std:fmt"

// Вызывать каждый кадр; запрос хранится в состоянии приложения.
fun poll_request(req: *http.Request) {
    if completed := http.done(*req) {
        switch result_value in completed {
        case ok:
            response := result_value
            fmt.println("HTTP {response.status}: {response.body}")
        case fail:
            reason := result_value
            fmt.println("загрузка: {reason}")
        }
    }
    received, total := http.progress(req)
    fmt.println("получено {received} из {total}")
}

// Альтернатива покадровому опросу — ожидание внутри задачи.
fun download() -> void or string {
    headers: map[string, string]
    headers["Authorization"] = "Bearer example-token"
    headers["X-Trace"] = "load-top"
    req := http.get("https://example.com/top", headers: &headers,
        timeout: 15, max_bytes: 8 * 1024 * 1024)
    r := http.wait(*req)?
    fmt.println("HTTP {r.status}: {r.body}")
    return ok
}

fun stop_request(req: *http.Request) {
    http.cancel(*req)
}

fun main() -> void or string {
    srv := http.listen(":8080")?
    for q in http.poll(*srv) {                      // один опрос без ожидания
        body := "путь {q.path}"
        http.respond(&q, 200, &body)
    }
    return ok
}
```

`http.done(*req)` возвращает `(Response or string)?`: `none`, пока запрос не
завершён, затем один результат `ok response` или `fail message`. Повторно
уже выданный результат не возвращается. Выберите `done` для
покадрового опроса или `wait` для задачи; после получения ответа повторно
ждать этот же запрос не нужно: повторный `wait` вернёт ошибку уже выданного
ответа, а `done` останется `none`. Ошибка сети или разбора находится в ветви
`fail message`. У успешного ответа `Response.status` — код HTTP,
`Response.body` — полученные байты. `http.wait` возвращает `Response or string`.
Ответы 4xx и 5xx сами по себе не являются транспортной ошибкой: проверяйте `status`.

Тело ответа клиента по умолчанию ограничено **16 МиБ**.
У `request`, `get` и `post` одинаковые дополнительные параметры:
`headers: map[string, string]`, `timeout: f64 = 30`, `max_bytes: int = 16777216`,
`credentials: bool = false`. Лимит ответа не ограничивает размер отправляемого
тела; для него отдельный предел 256 МиБ. Нативный разбор дополнительно ограничивает
сырые заголовки и framing-бюджет: не более `max_bytes + 128 КиБ` полученных байт.
`http.set_limit(*req, bytes)` задаёт лимит от 0 до 268435456 байт; превышение
даёт ошибку и закрывает соединение. Задавайте лимит перед первым опросом.
`http.set_timeout(*req, seconds)` задаёт новый срок **от текущего момента**;
допустимо конечное число в `(0, 600]` секунд. Начальный `timeout` ограничивает
весь запрос, а не время между соседними порциями ответа. Ожидание прерывается
и у сервера, который молчит или присылает байты понемногу.

`http.progress(req)` возвращает полученные байты тела и ожидаемую длину;
второе число — 0, если она неизвестна. На POSIX это wire-body и Content-Length:
первое число обновляется при `done`, у chunked включает framing. Fetch получает
раскодированный браузером поток; при Content-Encoding общая длина может быть
неизвестна. После завершения последние счётчики сохраняются.

`http.cancel(*req)` сразу отменяет запрос и начинает закрытие соединения; следующий `done` или `wait`
возвращает ошибку отмены. Повторная отмена безопасна. Запрос владеет своим
соединением: при выходе из области оно закрывается автоматически, в том числе
при раннем возврате. Копировать такой владеющий запрос для независимой загрузки
не нужно — создайте новый через `get`, `post` или `request`.

Имена своих заголовков — ASCII HTTP-token; значения допускают табуляцию, но
отклоняют CR/LF/NUL и остальные управляющие байты. Два ключа, отличающиеся только
регистром, — ошибка. `Authorization` и `X-*` передаются как заданы.
`Content-Type` в карте заменяет аргумент/тип по умолчанию и выводится один раз.
`Host`, `Content-Length`, `Connection`, `Transfer-Encoding`, `Accept-Encoding`
и другие поля framing задаёт транспорт; вручную переопределять их нельзя.
Fragment после `#` в запрос не отправляется; query и существующие `%XX`
сохраняются, пробелы и UTF-8 кодируются по байтам. Поддержаны bracketed IPv6 и
Host с нестандартным портом. URL userinfo не поддержан; задавайте Authorization.

Браузерные правила остаются в силе: CORS, preflight, forbidden headers и
ограничения метода/тела. Неподдерживаемый заголовок даёт ошибку, а не исчезает
молча. `credentials: false` у Fetch означает same-origin, `true` — include;
доставка cookies всё равно зависит от SameSite и настроек браузера.
Это не создаёт общий cookie jar для всех платформ. Перенаправления браузерного
клиента явно отклоняются; автоматический переход не скрывает смену origin.
Браузерный транспорт допускает до 64 одновременных HTTP-запросов. Уже отменённый
запрос учитывается в этом пределе, пока завершается его асинхронная операция:
быстрый цикл создания и отмены не создаёт неограниченную очередь.

Сервер защищается сам: заголовки — до 64 КБ, тело — до 64 МБ, запрос, который не пришёл целиком за 30 с, закрывается (408); испорченный (`Content-Length: -5`, не HTTP) — ответ 400, без паники. Клиент не пустит перевод строки из адреса в заголовки: путь уходит через `%XX` (`?q={ввод}` безопасно), а тип тела или метод с переводом строки — ошибка `fail message` в результате запроса.

### WebSocket

**Только проверка**
WebSocket-соединение с внешним сервером; требуется сеть и доступный адрес.

```k check native requires=WebSocket-соединение с внешним сервером; требуется сеть и доступный адрес.
import "std:ws"
import "std:fmt"

fun update_socket(socket: *ws.Socket) {
    for message in ws.receive(*socket) {
        fmt.println("binary={message.binary}: {message.text.len} байт")
    }
    if ws.state(*socket) == ws.State.Failed {
        if reason := ws.error(*socket) {
            fmt.println(reason)
        }
    }
}

fun main() {
    socket := ws.connect("wss://example.com/chat", protocols: {"game.v1"},
        message_limit: 1024 * 1024, queued_limit: 4 * 1024 * 1024, timeout: 15)
    defer ws.close(*socket)
    update_socket(*socket)                 // в приложении — каждый кадр
}
```

`ws.connect` начинает подключение, `ws.state(*socket)` возвращает
Connecting/Open/Closed/Failed. `ws.protocol(*socket)` — согласованный subprotocol.
`ws.send(*socket, text)` отправляет UTF-8, `ws.send_binary(*socket, bytes)` —
бинарную строку, включая NUL и пустое сообщение. Результат `true` означает,
что транспорт принял данные в очередь; `false` при backpressure позволяет
повторить отправку после уменьшения `ws.buffered(*socket)`. Также проверяйте
state: oversized message или неверный UTF-8 переводит сокет в Failed.
`ws.receive(*socket)` отдаёт накопленные целые сообщения, `ws.poll(*socket)`
обслуживает состояние, `ws.wait(*socket)` ждёт изменения внутри задачи.

По умолчанию `message_limit` и `queued_limit` — 16 МиБ каждый, до 256 МиБ;
`timeout` — 30 секунд на handshake, до 600 секунд. Лимит сообщений учитывает
фрагменты; лимит очереди ограничивает невыданные входящие и ожидающие отправки
байты. Автоматически обрабатываются ping/pong и close. `ws.close(*socket,
code: 1000, reason: "готово")` начинает закрытие; владеющий Socket отпускает
ресурс при выходе из области. Дескрипторы с поколениями защищают новые
соединения от запоздалых callbacks старого сокета.

В браузере одновременно допускается до 32 клиентских сокетов, включая ещё
закрывающиеся. Входящая очередь дополнительно ограничена 256 сообщениями,
в том числе пустыми. Браузер сам собирает фрагменты до передачи сообщения
приложению; его внутренние буферы этим API ограничить нельзя. Лимиты транспорта
проверяются при получении целого сообщения и перед отправкой.

У браузерного исходящего `close` дополнительное ограничение WebSocket API:
разрешён код 1000 или диапазон 3000..4999. Другой код даёт Failed с диагностикой,
даже если он допустим в сообщении close от сервера.

На POSIX и Windows `headers: map[string, string]` задаёт пользовательские поля
handshake с такой же проверкой token/control/case-duplicate. Браузерный
WebSocket API **не позволяет свои заголовки**: непустая карта возвращает
явную ошибку. Используйте разрешённые браузером cookies и `protocols`, с
проверкой origin и авторизации на сервере. CORS HTTP и правила WebSocket
origin не являются разрешением обойти политику cookies.

`ws.listen`/`ws.accept` доступны только на POSIX. На Windows/web `listen`
возвращает ошибку; клиентские connect/send/receive при этом работают.

### Встроенные таблицы и рейтинг

Пока живёт таблица или запрос, сессия базы остаётся открытой. Когда у неё не остаётся владельцев, Контур закрывает файл и снимает блокировку. Вызовите `game.close()?`, чтобы закрыть базу для всех копий раньше или проверить ошибку записи.

Пакет `std:db` работает с обычными структурами. Обязательный ключ строки
называется `id` и имеет тип `int`. Рейтинг с индексом по очкам обновляется
вместе со строкой в рамках той же транзакции. При равных очках выше игрок
с меньшим `id`.

В примере таблица живёт в памяти одного запуска. Транзакция прибавляет
30 очков первому игроку. На экране появится `1 160`. Уменьшите `bonus` до 10,
и первым станет второй игрок с результатом `2 150`. Сборка этого примера
в редакторе Kontur Lab может занять больше времени, чем работа со списками.

```k run id=db-ranking
import (
    "std:db"
    "std:fmt"
)

struct Player {
    id: int
    score: int
}

struct Game {
    players: db.Table[Player]
}

fun main() -> void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    game.players.index(p -> p.score)?
    rows: list[Player] = {{id: 1, score: 130}, {id: 2, score: 150}}
    game.players.insert_all(&rows)?
    bonus := 30
    game.transaction(tx -> {
        tx.players.update(1, p -> p.score += bonus)?
    })?
    leader := game.players.order_by_desc(p -> p.score).first()?
    fmt.println("{leader.id} {leader.score}")
    game.close()?
    return ok
}
```

Для сохранения на диске замените строку открытия на
`game: Game = db.open("game.db", cache_mb: 16)?`.
Вызов `game.players.get(1)?` сам заполнит кэш при чтении из файла.
Вариант `db.open_config("game.conf")` выносит настройки в файл.
Для группы начислений `game.players.update_many(ids, p -> p.score += 1)?`
применяет функцию в порядке ключей и фиксирует всю группу за один раз.
Если ключ встречается дважды, игрок получает два начисления.

Разным задачам передавайте `game.clone()`. Дескрипторы используют общую базу.
Чтение одного игрока, группы ключей или рейтинга может идти параллельно
с другими чтениями. Запись и транзакция получают исключительный доступ.
Если вычисление долгое, `saved := game.players.try_update(1, p -> p.score += 10)?`
вычислит изменение вне блокировки. При конфликте вернётся `false`, и результат
этого вызова не будет записан. [Конфликты и повтор](https://aamorous.github.io/Kontur/reference/DATABASE.html#concurrency)

### Игра «Маяк» с RPC и таблицей игроков

Зажгите маяк за восемь ходов. Каждый `+` добавляет единицу заряда до трёх.
Выстрел `!` даёт квадрат заряда в очках и обнуляет заряд. Для победы
нужно хотя бы 12 очков. Запустите пример и замените `+++!+++!` на
`+!+!+!+!`. Два сильных выстрела дают 18 очков, четыре слабых дают 4.

```k run id=game-rpc-db
import (
    "std:db"
    "std:fmt"
    "std:rpc"
)

fun main() -> void or string {
    // За 8 ходов набери 12 очков. + даёт заряд, ! стреляет.
    moves := Moves{first: 1, keys: "+++!+++!"}
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    game.players.insert(Player{id: 1})?
    // В редакторе клиент и сервер работают без сокетов.
    hero: Player = rpc
        .local(&moves, m -> play(game, 1, m), max_bytes: 96, max_alloc: 64)?
    fmt.println("Ходов {hero.turn} · заряд {hero.charge} · очков {hero.score}")
    if hero.turn <= 8 && hero.score >= 12 {
        fmt.println("Маяк спасён!")
    } else {
        fmt.println("Маяк погас")
    }
    return ok
}

// Клиент сообщает первый номер хода и нажатия. Номер игрока выбирает сервер.
struct Moves {
    first: int
    keys: string
}

struct Player {
    id, turn, charge, score: int
}

struct Game {
    players: db.Table[Player]
}

fun rpc_code(request: &Moves) -> u8 = 1

fun advance(p: *Player, moves: &Moves) -> void or string {
    if moves.first != p.turn + 1 {
        return fail "Нарушен порядок ходов"
    }
    if moves.keys.len < 1 || moves.keys.len > 16 {
        return fail "Нужно от 1 до 16 ходов"
    }
    for key in &moves.keys {
        if key == '+' {
            if p.charge < 3 {
                p.charge += 1
            }
        } else if key == '!' {
            p.score += p.charge * p.charge
            p.charge = 0
        } else {
            return fail "Допустимы + и !"
        }
        p.turn += 1
    }
    return ok
}

fun play(game: &Game, id: int, moves: &Moves) -> Player or string {
    return game.players
        .update_returning(id, p -> advance(*p, moves))
}
```

В редакторе `rpc.local` кодирует и читает команду, вызывает обработчик и
так же передаёт ответ в памяти. Для каждого запуска создаётся новая таблица.
На сервере номер игрока берётся из сеанса. Клиент присылает номер первого
хода и от 1 до 16 нажатий. Сервер сам начисляет очки. Повторный или пропущенный
ход и неизвестная команда отклоняют весь пакет. Попробуйте заменить последний
символ на `?`.

`update_returning` проверяет и сохраняет строку под одной блокировкой.
Ответ уже содержит состояние игрока после записи. Сокращается число чтений,
и параллельный ход не подменит результат. Внутри `transaction` окончательная
фиксация происходит при успешном завершении всей транзакции.

В Lab откройте **Замеры → Игра → Маяк**. В этом тесте отдельные задачи
клиента и сервера используют `rpc.request`, `rpc.receive`, `rpc.decode` и
`rpc.reply` через TCP на устройстве. Для управления в реальном времени отправляйте
ход сразу. Для повтора партии можно посылать до 16 готовых ходов вместе.
У клиента будет один ответ на всю группу.

### Условия, уникальные значения и группы

Условия объединяются через `&&`, `||`, `!` и скобки. Значения справа
от сравнения запоминаются при создании запроса. Индекс не исключает строки
из другой ветви `||`. В примере две строки соответствуют условию,
а группировка разделяет игроков по состоянию `online`.

```k run id=db-groups
import (
    "std:db"
    "std:fmt"
)

struct Player { id: int; score: int; online: bool }
struct Game { players: db.Table[Player] }

fun main() -> void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    game.players.insert_all({{id: 1, score: 20, online: true}, {id: 2, score: 5}, {id: 3, score: 30, online: true}})?
    count := game.players
        .where(p -> p.online && (p.score >= 10 || p.id == 2))
        .count()?
    states := game.players
        .select(p -> p.online)
        .distinct()
        .all()?
    groups := game.players
        .group_by(p -> p.online)
        .count()?
    fmt.println("{count} {states.len} {groups.len}")
    game.close()?
    return ok
}
```

Фильтры, сортировка, `offset` и `limit` выбирают строки до `distinct`
и группировки. В `db.Group[V]` доступны поля `key` и `count`.

SQLite и PostgreSQL удалены из компилятора и стандартной библиотеки.
Актуальные операции с таблицами описаны в [справочнике базы данных](https://aamorous.github.io/Kontur/reference/DATABASE.html).
