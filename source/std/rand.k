// std:rand provides PCG32 pseudorandom numbers for simulations. Never use them for passwords.
// The default generator seeds itself at startup. rand.range(1, 7) rolls a six-sided die.
// A local generator reproduces the same sequence for each seed.
// Use it for level replays, repeatable tests or independent per-thread streams.
//   r := rand.make(42)
//   x := rand.range(*r, 0, 100)
package rand

import "std:math"

pub struct Rand {
    state, inc: u64
}

// Create a generator with the given seed.
pub fun make(seed: u64) -> Rand {
    r: Rand = {state: 0, inc: 1442695040888963407}
    _ = next(*r)
    r.state += seed
    _ = next(*r)
    return r
}

// Return the next 32-bit number.
pub fun next(r: *Rand) -> u32 {
    old := r.state
    r.state = old * 6364136223846793005 + r.inc
    x := u32((((old >> 18) ^ old) >> 27) & 0xFFFFFFFF)
    rot := u32(old >> 59)
    return (x >> rot) | (x << ((32 - rot) & 31))
}

// Integer in [lo, hi). For example, range(1, 7) yields 1 through 6.
pub fun range(r: *Rand, lo: int, hi: int) -> int {
    if hi <= lo {
        return lo
    }
    // The full signed interval can be wider than INT_MAX.
    n := (hi as u64) -% (lo as u64)
    v := (u64(next(*r)) << 32) | u64(next(*r))
    return ((lo as u64) +% (v % n)) as int
}

// Floating-point number in [0, 1).
pub fun float(r: *Rand) -> f64 {
    v := ((u64(next(*r)) << 32) | u64(next(*r))) >> 11
    return f64(v) / 9007199254740992.0
}

// Floating-point number between lo and hi.
pub fun float_range(r: *Rand, lo: f64, hi: f64) -> f64 {
    return math.lerp(lo, hi, float(*r))
}

// Return true with probability p, e.g. 0.25 for one chance in four.
pub fun chance(r: *Rand, p: f64) -> bool {
    return float(*r) < p
}

// Shuffle a list.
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

// Default generator. Use rand.make to give each thread its own generator.

shared: Rand
shared_ready: bool

fun ready() {
    if !shared_ready {
        shared = make(k_rand_entropy())
        shared_ready = true
    }
}

// Seed the default generator to replay a sequence.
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
