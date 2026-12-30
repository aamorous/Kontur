const near: f16 = 1.0001
const large = f32(near) > 1
const half: f16 = 2049.5
const rounded = f32(half)
const tie_down: f16 = 2049
const tie_up: f16 = 2051
const smallest: f16 = 5.9604644775390625e-8
const underflow: f16 = 2.98023223876953125e-8

@test fun half_constants() {
    assert(!large && large == (f32(near) > 1))
    assert(rounded == 2050 && rounded == f32(half))
    assert(f32(tie_down) == 2048 && f32(tie_up) == 2052)
    assert(f32(smallest) > 0 && f32(underflow) == 0)
}

fun mix[T](a, b: T) -> int = 1

fun mix(a: int, b: bool) -> int = 2

fun mix__int() -> int = 3

struct Pair__int_2 {
    c: int
}

struct Pair[T] {
    a: T
}

struct Pair__int {
    b: bool
}

@test fun specialization_names() {
    assert(mix[int](1, 2) == 1 && mix(1, true) == 2 && mix__int() == 3)
    assert(mix[int](2, 3) == 1)
    x := Pair[int]{1}
    y := Pair__int{true}
    z := Pair__int_2{3}
    assert(x.a == 1 && y.b && z.c == 3)
    assert(x == Pair[int]{1})
}
