import "std:fmt"

position: int

fun draw() {
    fmt.println("Position {position}")
}

fun main() {
    draw()
}

export fun kontur_on_key(key: i32) -> bool {
    switch key {
    case 'w':
        position += 1
    case 's':
        position -= 1
    }
    draw()
    return true
}
