import "std:fmt"

fun main() {
    sum := 0
    for n in 1..11 {
        if n % 2 == 0 {
            sum += n
        }
    }
    fmt.println("Сумма чётных чисел от 1 до 10: {sum}")
}
