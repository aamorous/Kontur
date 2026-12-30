// FizzBuzz: цикл по диапазону, условия, строка, которая растёт сама.
package fizzbuzz

import "std:fmt"
import "std:temp"

fun word(i: int) -> string {
    if i % 15 == 0 {
        return "FizzBuzz"
    }
    if i % 3 == 0 {
        return "Fizz"
    }
    if i % 5 == 0 {
        return "Buzz"
    }
    return "{i}"
}

fun main() {
    line: string
    for i in 1..=15 {
        if i > 1 {
            line.push(" ")
        }
        line.push(word(i))
    }
    fmt.println("{line}")
    temp.reset()
}

// Вывод:
// 1 2 Fizz 4 Buzz Fizz 7 8 Fizz Buzz 11 Fizz 13 14 FizzBuzz
