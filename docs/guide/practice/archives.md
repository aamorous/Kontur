## Архивы и сжатие

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#archives)

Выберите ZIP для нескольких файлов и каталогов. Для одного файла подходят gzip и XZ. gzip удобно быстро распаковывать в браузере. XZ имеет смысл, если выигрыш в размере покроет время распаковки на целевом устройстве.

### Архив в памяти

В этом примере список файлов превращается в один ZIP. После чтения проверяем содержимое, затем сжимаем строку отдельно в gzip. Все размеры указаны в байтах.

```k run id=archive-roundtrip
import "std:fmt"
import "std:zip"

fun main() -> void or string {
    files: list[zip.File] = {
        {name: "map/title.txt", data: "Остров"},
        {name: "map/tiles.bin", data: "\x00\x01\x02"},
    }
    archive := zip.write(&files)
    restored := zip.read_tree(&archive, limit: 4096)?
    assert(restored.len == files.len)
    for i, file in &restored {
        assert(file.data == files[i].data)
        fmt.println("{file.name} — {file.data.len} байт")
    }
    packed := zip.gzip(restored[0].data)
    title := zip.gunzip(&packed, limit: 64)?
    fmt.println(title)
    return ok
}
```

`zip.read` возвращает файлы. `zip.read_tree` сохраняет также записи каталогов, проверяет метаданные и по умолчанию ограничивает суммарный размер распакованных данных 64 МиБ. При собственной записи на диск дополнительно проверяйте пути. Для извлечения архива на диск есть готовая команда. Чтение XZ в программе показано в [разделе std:xz](https://aamorous.github.io/Kontur/ru.html#std-xz).

### Сжатие из командной строки

Из корня рабочего пространства упакуйте папку готовых примеров и проверьте отдельный файл. Имя после `-o` должно быть свободно. Родительская папка должна существовать.

```sh
./lang/kontur pack lang/docs/examples -o examples.zip
./lang/kontur unpack examples.zip -o restored
./lang/kontur pack restored/01_hello.k -o hello.gz
./lang/kontur unpack hello.gz -o hello.k --limit 1048576
./lang/kontur run hello.k
./lang/kontur pack hello.k -o hello.xz
./lang/kontur unpack hello.xz -o copy.k
```

ZIP хранит содержимое исходной папки относительно её корня. Команды отказываются перезаписывать файлы, переходить по архивным ссылкам или извлекать пути с `..`. Распаковка ZIP сначала создаёт временную папку. Готовая папка появляется по выбранному пути после всех проверок.

По умолчанию допускается 64 МиБ исходных или распакованных данных. `--limit` принимает число байт от 1 до 536870912. При выборе предела учитывайте, что сжатый архив и распакованные файлы могут одновременно находиться в памяти. Для создания XZ полный компилятор вызывает внешний кодировщик `xz`. Чтение XZ, ZIP и gzip встроено. Эти команды есть в полной сборке.
