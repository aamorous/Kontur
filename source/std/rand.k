// std:rand — случайные числа (PCG32: быстрые, хорошего качества; не для паролей).
// Общий генератор — с зерном от времени запуска: rand.range(1, 7) — кубик.
// Свой — с зерном: одно зерно — одна и та же последовательность (повтор уровня,
// проверка, у каждого потока свой):
//   r := rand.make(42)
//   x := r.range(0, 100)
package rand

pub struct Rand {
    state, inc: u64
}

// Свой генератор с этим зерном.
pub fun make(seed: u64) -> Rand {
    r: Rand = {state: 0, inc: 1442695040888963407}
    _ = next(*r)
    r.state += seed
    _ = next(*r)
    return r
}

// Следующее 32-битное число.
pub fun next(r: *Rand) -> u32 {
    old := r.state
    r.state = old * 6364136223846793005 + r.inc
    x := u32((((old >> 18) ^ old) >> 27) & 0xFFFFFFFF)
    rot := u32(old >> 59)
    return (x >> rot) | (x << ((32 - rot) & 31))
}

// Целое от lo до hi, hi не входит: range(1, 7) — от 1 до 6.
pub fun range(r: *Rand, lo: int, hi: int) -> int {
    if hi <= lo {
        return lo
    }
    n := u64(hi - lo)
    v := (u64(next(*r)) << 32) | u64(next(*r))
    return lo + int(v % n)
}

// Дробное от 0 до 1 (1 не входит).
pub fun float(r: *Rand) -> f64 {
    v := ((u64(next(*r)) << 32) | u64(next(*r))) >> 11
    return f64(v) / 9007199254740992.0
}

// Дробное от lo до hi.
pub fun float_range(r: *Rand, lo: f64, hi: f64) -> f64 {
    return lo + (hi - lo) * float(*r)
}

// true с вероятностью p (0.25 — в четверти случаев).
pub fun chance(r: *Rand, p: f64) -> bool {
    return float(*r) < p
}

// Перемешать список.
pub fun shuffle[T](r: *Rand, xs: *list[T]) {
    i := xs.len - 1
    for i > 0 {
        j := range(*r, 0, i + 1)
        t := xs[i].take()
        xs[i] = xs[j].take()
        xs[j] = t
        i -= 1
    }
}

// --- общий генератор (в потоках — свой: rand.make) ---

shared: Rand
shared_ready: bool

fun ready() {
    if !shared_ready {
        shared = make(k_rand_entropy())
        shared_ready = true
    }
}

// Задать зерно общему генератору (повторить последовательность).
pub fun seed(n: u64) {
    shared = make(n)
    shared_ready = true
}

pub fun range(lo: int, hi: int) -> int {
    ready()
    return range(*shared, lo, hi)
}

pub fun float() -> f64 {
    ready()
    return float(*shared)
}

pub fun float_range(lo: f64, hi: f64) -> f64 {
    ready()
    return float_range(*shared, lo, hi)
}

pub fun chance(p: f64) -> bool {
    ready()
    return chance(*shared, p)
}

pub fun shuffle[T](xs: *list[T]) {
    ready()
    shuffle(*shared, *xs)
}

@safe extern fun k_rand_entropy() -> u64
