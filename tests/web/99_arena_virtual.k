// A filtered fill must wait for a real insertion and respect existing blocks.
fun filtered(n: int, take: int, preallocate: bool) {
    mem: arena
    if preallocate {
        mem.reserve(65536)
    }
    before := mem.reserved()
    values: list[i32] in mem
    for i in 0..n {
        if i < take {
            values.push(i32(i))
        }
    }
    assert(values.len == take)
    if take == 0 || preallocate {
        assert(mem.reserved() == before)
    }
    mem.trim()
    for i in 0..values.len {
        assert(values[i] == i32(i))
    }
    blocks := mem.growths()
    mem.reset()
    mem.trim()
    assert(values.len == 0 && mem.used() == 0)
    if take > 0 {
        values.push(79)
        assert(values[0] == 79 && mem.growths() == blocks)
    }
}

fun main() {
    filtered(300001, 0, false)
    filtered(300001, 32, true)
    filtered(300001, 280003, false)
    mem: arena
    assert(mem.reserve_virtual(0))
    reserved := mem.reserve_virtual(64 * 1024 * 1024)
    if reserved {
        assert(mem.reserved() >= 64 * 1024 * 1024)
    }
    xs: list[int] in mem
    for i in 0..8193 {
        xs.push(i)
    }
    mem.trim()
    assert(xs[8192] == 8192)
    mem.reset()
    assert(xs.len == 0)
    mem.trim()
    for i in 0..4097 {
        xs.push(42)
    }
    assert(xs[4096] == 42)
}
