import "std:math"
import "std:sort"
import "std:strings"

fun place(x: int) -> int {
    i := 0
    a: int[2]
    i, a[i] = 1, x
    return a[0]
}

const folded = place(7)

@test fun assignments() {
    assert(folded == 7 && place(7) == 7)
}

@test fun integer_math() {
    assert(math.isqrt(9223372036854775807) == 3037000499)
    assert(math.gcd(-9223372036854775808, 1) == 1)
}

@test fun lists_and_strings() {
    scores: list[int] = {3, 1, 2}
    sort.asc(*scores)
    assert(scores[0] == 1 && scores[2] == 3)
    it := strings.empty_lines()
    assert((strings.each_line("one\ntwo", *it) or "") == "one")
}
