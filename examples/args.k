import "std:fmt"

fun main(args: list[string]) {
    if args.len > 1 {
        fmt.println("Привет, {args[1]}!")
    }
    else {
        fmt.println("Привет, мир!")
    }
}
