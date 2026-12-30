enum Byte u8 {
    One = 1
    Three = 3
}

enum Signed i8 {
    Negative = -1
    Zero = 0
}

enum Wide u64 {
    Large = 18446744073709551615
    Small = 1
}

fun signed_single(n: int) -> f32 = f32(n)

fun unsigned_single(n: u64) -> f32 = f32(n)

fun byte(n: int) -> Byte = Byte(n)

fun signed(n: int) -> Signed = Signed(n)

fun wide(n: u64) -> Wide = Wide(n)

// One above the halfway point. Rounding to f64 first would lose the low bit.
const SINGLE = signed_single(4611686293305294849)
const NEGATIVE = signed_single(-4611686293305294849)
const LARGE = unsigned_single(9223372586610589697)
const LITERAL: f32 = 4611686293305294849
const SINGLE_BYTE = byte(3)
const SIGN = signed(-1)
const MAXIMUM = wide(18446744073709551615)

@test fun integer_to_single_rounds_once() {
    x: int = 4611686293305294849
    y: u64 = 9223372586610589697
    assert(int(SINGLE) == 4611686568183201792)
    assert(int(NEGATIVE) == -4611686568183201792)
    assert(u64(LARGE) == 9223373136366403584)
    assert(SINGLE == signed_single(x) && NEGATIVE == signed_single(-x))
    assert(LARGE == unsigned_single(y) && LITERAL == SINGLE)
    assert(signed_single(4611686293305294848) == 4611686018427387904.0)
}

fun scale(value, factor: f64, steps: int) -> f64 {
    result := value
    for _ in 0..steps {
        result *= factor
    }
    return result
}

const TINY = scale(1.0, 0.5, 1074)
const HUGE = scale(1.0, 2.0, 1023)
const NEXT = 1.0 + scale(1.0, 0.5, 52)

@test fun exact_real_constants() {
    assert(TINY > 0.0 && scale(TINY, 2.0, 1074) == 1.0)
    assert(scale(HUGE, 0.5, 1023) == 1.0)
    assert(NEXT > 1.0 && scale(NEXT - 1.0, 2.0, 52) == 1.0)
}

@test fun enum_conversions_and_parsing_agree() {
    assert(SINGLE_BYTE == Byte.Three && SIGN == Signed.Negative)
    assert(MAXIMUM == Wide.Large && u64(MAXIMUM) == 18446744073709551615)
    assert(Wide.parse(-1) == none && Signed.parse(u64(18446744073709551615)) == none)
    assert((Wide.parse(u64(18446744073709551615)) or Wide.Small) == MAXIMUM)
    assert((Signed.parse(-1) or Signed.Zero) == SIGN)
}

fun arithmetic(x: i8, n: int) -> int {
    y := x
    y >>= n
    return int(y) + int((x << 1) ^ i8(5))
}

const BITS = arithmetic(-7, 2)

@test fun signed_shift_and_wrapped_widths() {
    assert(BITS == -11)
    high: u64 = 18446744073709551615
    switch high {
    case 9223372036854775807..=18446744073709551615:
        assert(true)
    default:
        assert(false)
    }
}
