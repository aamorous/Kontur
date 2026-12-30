## Рефлексия при компиляции

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#std-reflect)

`reflect.fields[T]()` даёт постоянный массив описаний полей структуры в порядке
объявления. У описания есть `name`, `type_name`, `offset`, `size`, `align`.
Чужие приватные поля скрыты. Строки описаний живут всё время работы программы;
описания неизменяемы и не содержат собственной памяти.

```k run
import "std:reflect"
import "std:fmt"

struct Player {
    health: int
    speed: f32
}

const FIELDS = reflect.fields[Player]()

fun main() {
    for field in &FIELDS {
        fmt.println("{field.name}: {field.type_name}, offset={field.offset}")
    }
    fmt.println("{reflect.size[Player]()} {reflect.align[Player]()}")
}
```

`reflect.name[T]()` возвращает имя типа, `size` и `align` — размер и выравнивание
выбранной цели, включая `@packed`/`@align`. Для структуры без доступных полей
массив пуст. Это специальный результат intrinsic; пользовательские массивы
нулевого размера не добавлены. Доступа к произвольному полю по строке и
автоматической генерации пользовательских объявлений пока нет.
