import "std:fmt"

distinct Px: f32
distinct Angle: f64

fun equal_width(x: Px) -> bool = x == 0.1

const WIDTH: Px = 0.1
const SAME = equal_width(0.1)

fun main() {
    x := WIDTH
    y: Px = 0.1
    angle: Angle = 0.1
    assert(SAME && equal_width(0.1) && equal_width(y))
    assert(x == WIDTH && x == y && x == 0.1 && 0.1 == x)
    assert(angle == 0.1)
    fmt.println("{WIDTH} {x} {angle}")
}

// output:
// 0.1 0.1 0.1
