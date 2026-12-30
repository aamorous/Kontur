## Потоки и parallel for

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#threads)

`parallel for` делит круги цикла между ядрами. Менять можно только своё: `nums[i]`
(где `i` — переменная цикла), `x` цикла `for *x` и сборки `+=`,
`lo = math.min(lo, x)`, `hi = math.max(hi, x)`. У каждого ядра своя часть,
результаты объединяются после цикла. Для min/max начальное значение участвует
в результате; пустой цикл его сохраняет. Аргументы min/max можно переставить,
но нельзя читать накопитель в другом выражении или смешивать для него разные сборки.

```k run
import "std:fmt"

fun heavy(i: int) -> int {
    t := 0
    for k in 0..100 {
        t += (i * k) % 7
    }
    return t
}

fun main() {
    nums: list[int]
    for i in 0..10000 {
        nums.push(0)
    }
    parallel for i in 0..nums.len {
        nums[i] = heavy(i)
    }
    total := 0
    parallel for x in &nums {
        total += x
    }
    fmt.println("{total}")
}
```

**Ожидается ошибка компиляции**

```k error
fun main() {
    nums: list[int] = {1, 2, 3}
    parallel for i in 1..nums.len {
        nums[i] = nums[i - 1]
    }
}
```

Отдельный поток системы — `thread f(x)`, как `task f(x)`: `t.wait()` — его результат. Поток, которого не дождались, дожидается сам, когда освобождается.

```k run
import "std:fmt"
import "std:thread"

fun part_sum(nums: list[int]) -> int {
    t := 0
    for x in &nums {
        t += x
    }
    return t
}

fun main() {
    ts: list[thread[int]]
    for k in 0..4 {
        chunk: list[int]
        for i in 0..100 {
            chunk.push(k * 100 + i)
        }
        ts.push(thread part_sum(chunk))   // chunk ушёл в поток
    }
    total := 0
    for t in *ts {
        total += t.wait()
    }
    fmt.println("{total}")
}
```
