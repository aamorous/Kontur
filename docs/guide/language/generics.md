## Обобщения

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#generics)

`[T]` после имени: `fun zeros[T](n: int) -> list[T]`, `struct Stack[T] { items: list[T] }`. На каждый набор типов — свой экземпляр, без затрат, как шаблоны C++. Интерфейсов нет: тело проверяется для каждого типа, с которым процедуру вызвали; что у типа должно быть, можно сказать в объявлении — `[T: has area]`.

Параметр `const N: int` принимает постоянное число. Например, размер буфера
становится частью типа: `Buffer[f32, 16]` и `Buffer[f32, 32]` различаются.

```k run
import "std:fmt"

struct Buffer[T, const N: int] {
    items: T[N]
}

fun extent[T, const N: int](items: T[N]) -> int {
    return N
}

fun main() {
    buffer: Buffer[f32, 16]
    fmt.println("{extent(buffer.items)} {size_of(Buffer[f32, 32])}")
}
```

Сейчас константные параметры имеют только тип `int`. Прямой размер `T[N]`
выводится из аргумента; для `T[N + 1]` задайте `N` явно или свяжите его другим
аргументом. Компилятор не решает уравнения размеров. Размер обычного массива
по-прежнему положительный.

Перегрузка выбирается по первому параметру. Два обобщённых шаблона с одним
именем не должны пересекаться: ограничения `has`, типы следующих параметров и
порядок объявлений не разрешают неоднозначность. Шаблоны `list[T]` и `pool[T]`
не пересекаются и допустимы. Конкретная перегрузка выбирается перед обобщённой.

**Ожидается ошибка компиляции**

```k error
fun kind[T](value: &T) -> int {
    return 1
}

fun kind[U](value: &list[U]) -> int {
    return 2
}

fun main() {}
```

Тип можно указать при вызове: `zeros[int](2)`. Если он не выводится из аргументов,
компилятор использует ожидаемый тип результата, включая вложенные типы.

```k run
import "std:fmt"

fun zeros[T](n: int) -> list[T] {
    xs: list[T]
    for i in 0..n {
        z: T
        xs.push(z)
    }
    return xs
}

fun main() {
    a := zeros[int](2)
    b: list[f32] = zeros(3)
    fmt.println("{a.len} {b.len} {b[0]}")
}
```

```k run
import "std:fmt"

struct Stack[T] {
    items: list[T]
}

fun push[T](s: *Stack[T], x: T) {
    s.items.push(x)
}

fun pop[T](s: *Stack[T]) -> T? {
    return s.items.pop()
}

fun biggest[T](a, b: &T) -> T {
    return a > b ? a : b
}

fun main() {
    s: Stack[string]
    push(*s, "а")
    push(*s, "б")
    top := pop(*s) or "-"
    fmt.println("{top} {biggest(3, 8)} {biggest(2.5, 1.5)}")
}
```

`[T: has area]` — что у `T` должно быть: поле `area` или процедура `area(x: T)` (`has len` — и у
списка, строки, map). Несколько — `[T: has name, has area]`. Это не интерфейс: тело всё так же
проверяется для каждого `T`, а `has` — обещание, видное в объявлении. Не подошёл тип — одна
ошибка там, где зовут, без разбора тела: «total: T = Point, а у Point нет area — ни поля, ни
процедуры area(x: Point)».

```k run
import "std:fmt"

struct Circle {
    r: f64
}

fun area(c: &Circle) -> f64 {
    return 3.0 * c.r * c.r
}

fun total[T: has area](shapes: &list[T]) -> f64 {
    sum := 0.0
    for s in &shapes {
        sum += area(s)
    }
    return sum
}

fun main() {
    cs: list[Circle] = {{r: 1.0}, {r: 2.0}}
    fmt.println("{total(&cs)}")                   // 15.0
}
```

Без `has` — ошибка сначала на месте вызова, потом место в теле:

**Ожидается ошибка компиляции**

```k error
struct Line {
    len: int
}

struct Square {
    side: int
}

fun area(s: &Square) -> int {
    return s.side * s.side
}

fun total[T](items: &list[T]) -> int {
    t := 0
    for x in &items {
        t += area(x)
    }
    return t
}

fun main() {
    ls: list[Line]
    x := total(&ls)
}
```
