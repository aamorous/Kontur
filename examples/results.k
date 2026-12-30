import "std:fmt"

fun divide(a, b: int) -> int or string {
    if b == 0 {
        return fail "division by zero"
    }
    return ok a / b
}

fun main() {
    for divisor in 0..3 {
        switch value in divide(12, divisor) {
        case ok:
            fmt.println("Result {value}")
        case fail:
            fmt.println("Error: {value}")
        }
    }
}
