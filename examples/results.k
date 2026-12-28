import "std:fmt"

fun divide(a, b: int) -> int or string {
    if b == 0 {
        return fail "деление на ноль"
    }
    return ok a / b
}

fun main() {
    for divisor in 0..3 {
        switch value in divide(12, divisor) {
        case ok:
            fmt.println("Результат {value}")
        case fail:
            fmt.println("Ошибка: {value}")
        }
    }
}
