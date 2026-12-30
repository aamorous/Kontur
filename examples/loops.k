import "std:fmt"

fun main() {
    sum := 0
    for n in 1..11 {
        if n % 2 == 0 {
            sum += n
        }
    }
    fmt.println("Sum of even numbers from 1 to 10: {sum}")
}
